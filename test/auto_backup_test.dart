import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/db.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:gtd_plus/logic/auto_backup_service.dart';
import 'package:gtd_plus/logic/backup_service.dart';
import 'package:gtd_plus/logic/onedrive_service.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'backup_test.dart' show FakePaths;
import 'helpers.dart';

/// Executa a mesma função que o Android chama com o app fechado, com banco e
/// arquivos de verdade. Só o OneDrive e o relógio são simulados.
void main() {
  late Directory root;
  late GtdRepository app; // o banco como o app aberto o vê
  late DateTime now;
  late List<String> cloud; // nomes, do mais antigo ao mais novo
  late List<String> alerts;
  late bool offline, loginExpired;
  late int uploads, tokenRequests;
  var run = 0;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = Directory.systemTemp.createTempSync('notas_auto');
  });

  tearDownAll(() => root.deleteSync(recursive: true));

  Map<String, Object> login({required bool valid}) => {
        'onedrive_access_token': 'antigo',
        'onedrive_refresh_token': 'renovar',
        'onedrive_token_expiry': DateTime.now()
            .add(Duration(hours: valid ? 1 : -1))
            .millisecondsSinceEpoch,
      };

  void prefs(Map<String, Object> extra) =>
      SharedPreferences.setMockInitialValues({
        'auto_backup_enabled': true,
        'auto_backup_frequency': 'daily',
        'auto_backup_time': 120,
        ...login(valid: true),
        ...extra,
      });

  setUp(() async {
    final dir = Directory('${root.path}/${run++}')..createSync();
    PathProviderPlatform.instance = FakePaths(dir);
    await databaseFactory.setDatabasesPath(dir.path);
    final path = '${dir.path}/${DatabaseHelper.databaseName}';
    await (await DatabaseHelper.instance.createAt(path)).close();
    app = GtdRepository.fromPath(path);
    now = DateTime(2026, 12, 28, 14);
    cloud = [];
    alerts = [];
    offline = loginExpired = false;
    uploads = tokenRequests = 0;
    prefs({});
    await app.create(note(1, 'primeira'));
  });

  final client = MockClient((request) async {
    if (offline) throw const SocketException('sem internet');
    final path = request.url.path;
    if (path.endsWith('/token')) {
      tokenRequests++;
      return loginExpired
          ? http.Response('{"error":"invalid_grant"}', 400)
          : http.Response(
              '{"access_token":"novo","refresh_token":"outro","expires_in":3600}',
              200);
    }
    if (request.method == 'PUT') {
      uploads++;
      // O nome usa milissegundos; garante nomes diferentes no teste rápido
      await Future.delayed(const Duration(milliseconds: 2));
      cloud.add(RegExp(r'backup_\d+\.zip').stringMatch(path)!);
      return http.Response(jsonEncode({'size': request.bodyBytes.length}), 201);
    }
    if (request.method == 'DELETE') {
      cloud.remove(path.split('/').last);
      return http.Response('', 204);
    }
    if (path == '/v1.0/me') return http.Response('{"mail":"a@b.c"}', 200);
    return http.Response(
        jsonEncode({
          'value': [
            for (final name in cloud)
              {
                'name': name,
                'size': 1,
                'createdDateTime': '2026-12-28T18:00:00Z',
                '@microsoft.graph.downloadUrl': 'https://download.test/$name',
              }
          ]
        }),
        200);
  });

  /// A tarefa horária do Android, com tudo recriado do zero a cada vez.
  Future<void> background() => http.runWithClient(
      () => runBackgroundBackup((title, body) async => alerts.add(body),
          now: () => now),
      () => client);

  var edits = 0;
  Future<void> edit() => app.create(note(100 + edits++, 'edição'));

  test('faz o primeiro backup e depois respeita o dia e o horário', () async {
    await background();
    expect(uploads, 1);

    await edit();
    for (final time in [
      DateTime(2026, 12, 28, 15),
      DateTime(2026, 12, 28, 23, 59),
      DateTime(2026, 12, 29, 1, 59),
    ]) {
      now = time;
      await background();
    }
    expect(uploads, 1);

    // O Android só chamou às 9h: atrasado, mas faz
    now = DateTime(2026, 12, 29, 9);
    await background();
    expect(uploads, 2);
    expect((await SettingsService().getBackupStatus()).time, now);
    expect(alerts, isEmpty);
  });

  test('horários de cada frequência', () {
    final monday = DateTime(2026, 12, 28, 14);
    expect(BackupFrequency.daily.nextAfter(monday, 120),
        DateTime(2026, 12, 29, 2));
    expect(BackupFrequency.daily.nextAfter(monday, 20 * 60 + 30),
        DateTime(2026, 12, 28, 20, 30));
    expect(BackupFrequency.daily.nextAfter(DateTime(2026, 12, 28, 2), 120),
        DateTime(2026, 12, 29, 2));
    expect(BackupFrequency.weekly.nextAfter(monday, 120),
        DateTime(2027, 1, 4, 2));
    expect(BackupFrequency.monthly.nextAfter(monday, 120),
        DateTime(2027, 1, 27, 2));
  });

  test('sem mudanças não envia de novo, mas confere se a cópia existe',
      () async {
    await background();
    now = now.add(const Duration(days: 1));
    await background();
    expect(uploads, 1);
    final status = await SettingsService().getBackupStatus();
    expect(status.checked, now);
    expect(status.time, isNot(now));

    cloud.clear(); // apagada no OneDrive
    now = now.add(const Duration(days: 1));
    await background();
    expect(uploads, 2);
  });

  test('desligado, sem conta ou sem notas: não faz nem avisa', () async {
    prefs({'auto_backup_enabled': false});
    await background();

    SharedPreferences.setMockInitialValues({'auto_backup_enabled': true});
    await background();

    prefs({});
    await app.clearAndInsert([]);
    now = now.add(const Duration(days: 9));
    await background();
    expect(uploads, 0);
    expect(alerts, isEmpty);
  });

  test('renova o acesso vencido com o app fechado e o guarda', () async {
    prefs(login(valid: false));
    await background();
    expect(uploads, 1);
    expect(tokenRequests, 1);
    final saved = await SharedPreferences.getInstance();
    expect(saved.getString('onedrive_access_token'), 'novo');
    expect(saved.getString('onedrive_refresh_token'), 'outro');
  });

  test('login recusado avisa uma vez por dia, até entrar de novo', () async {
    prefs(login(valid: false));
    loginExpired = true;
    await background();
    for (var i = 0; i < 5; i++) {
      now = now.add(const Duration(hours: 1));
      await background();
    }
    expect(alerts, ['Abra o app e entre no OneDrive de novo.']);
    expect((await SettingsService().getBackupStatus()).error, isNotNull);

    now = now.add(const Duration(days: 1));
    await background();
    expect(alerts, hasLength(2));

    loginExpired = false;
    await background();
    expect(uploads, 1);
    expect((await SettingsService().getBackupStatus()).error, isNull);
  });

  test('sem internet tenta de novo e só avisa depois de dois dias', () async {
    for (final expired in [true, false]) {
      prefs(login(valid: !expired));
      alerts.clear();
      offline = true;
      await background();
      now = now.add(const Duration(hours: 47));
      await background();
      expect(alerts, isEmpty);
      now = now.add(const Duration(hours: 2));
      await background();
      await background();
      expect(alerts, hasLength(1));
      offline = false;
      await background();
      expect((await SettingsService().getBackupStatus()).error, isNull);
    }
    expect(uploads, 2);
  });

  test('mantém só os mais novos, sem tocar nos de antes de formatar',
      () async {
    prefs({'max_backups': 3});
    cloud = ['backup_1.zip', 'backup_2.zip'];
    for (var i = 0; i < 6; i++) {
      await edit();
      await background();
      now = now.add(const Duration(days: 1));
    }
    expect(uploads, 6);
    expect(cloud, hasLength(5));
    expect(cloud.take(2), ['backup_1.zip', 'backup_2.zip']);
    expect(await SettingsService().getOwnBackups(), cloud.skip(2));
  });

  test('não atrapalha o app aberto usando o mesmo banco', () async {
    for (var day = 0; day < 5; day++) {
      var done = false;
      final task = background().whenComplete(() => done = true);
      while (!done) {
        await edit(); // falharia se o backup travasse o banco
      }
      await task;
      now = now.add(const Duration(days: 1));
    }
    expect(uploads, 5);
    await edit(); // a conexão do app continua aberta
    expect((await app.getAll()).length, greaterThan(6));
  });

  test('app aberto mostra o que foi feito em segundo plano, sem repetir',
      () async {
    await http.runWithClient(() async {
      final settings = SettingsService();
      final oneDrive = OneDriveService();
      final service = AutoBackupService(
          settings,
          BackupService(oneDrive, app, settings: settings, now: () => now),
          oneDrive,
          (_, body) async => alerts.add(body),
          now: () => now);
      await oneDrive.ready;
      await background();
      expect(service.lastBackupTime, isNull);
      await service.onAppOpened();
      expect(service.lastBackupTime, now);
      expect(uploads, 1);
      expect(await service.getNextBackupInfo(), contains('29/12/2026 02:00'));

      // Vários gatilhos ao mesmo tempo fazem um backup só
      await edit();
      now = now.add(const Duration(days: 1));
      await Future.wait([service.runIfDue(), service.runIfDue()]);
      expect(uploads, 2);

      await oneDrive.logout();
      await service.onAppOpened();
      expect(service.lastBackupTime, isNull);
      expect(uploads, 2);
      service.dispose();
    }, () => client);
  });

  test('banco ausente ou de outra versão fica para o app, sem mudar nada',
      () async {
    final path = await DatabaseHelper.instance.databasePath;
    final db = await databaseFactory.openDatabase(path,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.setVersion(12);
    await background();
    expect(uploads, 0);
    expect(await db.getVersion(), 12);
    await db.close();

    await databaseFactory.setDatabasesPath('${root.path}/vazio');
    await background();
    expect(uploads, 0);
    expect(File('${root.path}/vazio/${DatabaseHelper.databaseName}')
        .existsSync(), isFalse);
  });

  test('relógio atrasado não impede o backup', () async {
    await background();
    await edit();
    now = DateTime(2026, 12, 20);
    await background();
    expect(uploads, 2);
  });
}
