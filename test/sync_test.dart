import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/db.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:gtd_plus/logic/conflict_copy.dart';
import 'package:gtd_plus/logic/pc_discovery.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/logic/sync_address.dart';
import 'package:gtd_plus/logic/unified_sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// PC que demora para responder, para dar tempo de editar no celular.
class SlowRepository extends GtdRepository {
  SlowRepository(super.path) : super.fromPath();

  Duration delay = Duration.zero;

  @override
  Future<List<Entity>> getAll() async {
    await Future.delayed(delay);
    return super.getAll();
  }
}

/// Intervalo disparado pelo teste, para não esperar minutos de verdade.
class ManualTimer implements Timer {
  ManualTimer(this.duration, this._callback);

  final Duration duration;
  final void Function(Timer) _callback;

  @override
  bool isActive = true;
  @override
  int tick = 0;

  void fire() {
    if (isActive) _callback(this);
  }

  @override
  void cancel() => isActive = false;
}

/// Sincroniza dois bancos SQLite de verdade por HTTP, dentro deste computador.
void main() {
  late Directory dir;
  late SlowRepository pc;
  late GtdRepository phone;
  late UnifiedSyncService server, client;
  late Directory pcImages, phoneImages;
  final finder =
      PcFinder(port: 47971, targets: [InternetAddress.loopbackIPv4]);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = Directory.systemTemp.createTempSync('notas_sync');
    await databaseFactory.setDatabasesPath(dir.path);
    await DatabaseHelper.instance.database; // cria um banco vazio como modelo
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'last_used_port': 18085,
      'auto_sync_on_save': false,
      'sync_interval_minutes': 0,
    });
    final run = dir.createTempSync('teste');
    final base = File('${dir.path}/${DatabaseHelper.databaseName}');
    base.copySync('${run.path}/pc.db');
    base.copySync('${run.path}/celular.db');
    pcImages = Directory('${run.path}/img_pc')..createSync();
    phoneImages = Directory('${run.path}/img_celular')..createSync();

    pc = SlowRepository('${run.path}/pc.db');
    phone = GtdRepository.fromPath('${run.path}/celular.db');
    server = UnifiedSyncService(pc, SettingsService(),
        imagesDirectory: () async => pcImages, finder: finder);
    client = UnifiedSyncService(phone, SettingsService(),
        imagesDirectory: () async => phoneImages,
        isMobile: true,
        finder: finder);
    await server.startServer();
    expect(server.isServerRunning, isTrue);
  });

  tearDown(() => server.stopServer());

  Future<bool> connect() => client.connect(
      '127.0.0.1', server.connectedServerPort!, server.accessCode!);

  Uri url(String path) =>
      Uri.parse('http://127.0.0.1:${server.connectedServerPort}$path');

  test('criar, excluir de vez e restaurar chegam ao outro aparelho', () async {
    await pc.create(note(1, 'do PC'));
    await phone.create(note(2, 'do celular'));
    File('${pcImages.path}/pc.png').writeAsStringSync('imagem do PC');
    File('${phoneImages.path}/celular.png').writeAsStringSync('do celular');
    expect(await connect(), isTrue);

    await client.performSync();
    expect(client.lastSyncError, isNull);
    for (final repo in [pc, phone]) {
      expect((await repo.getAll()).map((e) => e.id), unorderedEquals([1, 2]));
    }
    for (final images in [pcImages, phoneImages]) {
      expect(File('${images.path}/pc.png').readAsStringSync(), 'imagem do PC');
      expect(
          File('${images.path}/celular.png').readAsStringSync(), 'do celular');
    }

    // Excluída de vez no celular: some do PC e não volta
    await phone.update((await phone.getById(1))!.markAsDeleted().purge());
    await client.performSync();
    await client.performSync();
    for (final repo in [pc, phone]) {
      final entity = (await repo.getById(1))!;
      expect(entity.isPurged, isTrue);
      expect(entity.description, isNull);
    }

    // Excluída no PC, restaurada no celular
    await pc.update((await pc.getById(2))!.markAsDeleted());
    await client.performSync();
    expect((await phone.getById(2))!.isDeleted, isTrue);
    await Future.delayed(const Duration(milliseconds: 5));
    await phone.update((await phone.getById(2))!.restore());
    await client.performSync();
    final restored = (await pc.getById(2))!;
    expect(restored.status, EntityStatus.active);
    expect(restored.deletedAt, isNull);
  });

  test('o que é salvo durante a sincronização não se perde', () async {
    await phone.create(note(1, 'antes'));
    expect(await connect(), isTrue);
    pc.delay = const Duration(milliseconds: 300);

    final sync = client.performSync();
    await Future.delayed(const Duration(milliseconds: 150));
    await phone.create(note(2, 'nova'));
    await phone.update(note(1, 'editada').copyWith());
    await sync;

    expect(await phone.getById(2), isNotNull);
    expect((await phone.getById(1))!.description, contains('editada'));
  });

  test('sem o código certo, nenhum endereço responde nem altera notas',
      () async {
    await pc.create(note(1, 'segredo'));
    final body = jsonEncode({
      'entities': [note(9, 'intrusa').toMap()]
    });
    for (final headers in [
      <String, String>{},
      {'Authorization': 'Bearer errado'},
      {'Authorization': 'Bearer '},
      {'Authorization': 'Bearer null'},
      {'Authorization': server.accessCode!},
      {'Authorization': 'Bearer ${server.accessCode!.toLowerCase()}'},
    ]) {
      final responses = [
        await http.get(url('/ping'), headers: headers),
        await http.post(url('/sync'), headers: headers, body: body),
        await http.get(url('/images/list'), headers: headers),
        await http.get(url('/images/pc.png'), headers: headers),
        await http.post(url('/images/upload'), headers: headers),
        await http.get(url('/qualquer'), headers: headers),
      ];
      for (final response in responses) {
        expect(response.statusCode, 401, reason: '${response.request} $headers');
        expect(response.body, isNot(contains('segredo')));
        expect(response.body, isNot(contains(server.accessCode!)));
      }
    }
    expect((await pc.getAll()).map((e) => e.id), [1]);
  });

  test('conectar com código errado falha e explica o motivo', () async {
    expect(
        await client.connect(
            '127.0.0.1', server.connectedServerPort!, 'errado'),
        isFalse);
    expect(client.isConnected, isFalse);
    expect(client.lastSyncError, contains('recusou o código'));
  });

  test('trocar o código tira o acesso de quem já estava conectado', () async {
    await pc.create(note(1, 'do PC'));
    expect(await connect(), isTrue);
    final oldCode = server.accessCode;
    await server.renewAccessCode();
    expect(server.accessCode, isNot(oldCode));

    await client.performSync();
    expect(client.isConnected, isFalse);
    expect(client.lastSyncError, contains('recusou o código'));
    expect(await phone.getAll(), isEmpty);

    expect(await connect(), isTrue);
    await client.performSync();
    expect(client.lastSyncError, isNull);
    expect(await phone.getAll(), hasLength(1));
  });

  /// Textos das notas, com a data da cópia de conflito removida.
  Future<List<String>> texts(GtdRepository repo) async => [
        for (final e in await repo.getAll())
          if (!e.isDeleted)
            quill.Document.fromJson(jsonDecode(e.description!) as List)
                .toPlainText()
                .trim()
                .replaceFirst(RegExp(r' \(.*\)\n'), ': '),
      ];

  Future<void> edit(GtdRepository repo, int id, String text) async {
    await Future.delayed(const Duration(milliseconds: 3));
    await repo.update((await repo.getById(id))!
        .copyWith(description: note(id, text).description));
  }

  Future<void> expectBoth(List<String> expected) async {
    expect(await texts(pc), unorderedEquals(expected));
    expect(await texts(phone), unorderedEquals(expected));
  }

  group('cópia de conflito', () {
    setUp(() async {
      await pc.create(note(1, 'original'));
      expect(await connect(), isTrue);
      await client.performSync();
      await expectBoth(['original']);
    });

    test('nota editada nos dois aparelhos guarda as duas versões', () async {
      await edit(phone, 1, 'do celular');
      await edit(pc, 1, 'do PC');
      await client.performSync();
      await expectBoth(['do PC', 'Cópia de conflito: do celular']);

      // Sincronizar de novo não cria outra cópia
      await client.performSync();
      await client.performSync();
      await expectBoth(['do PC', 'Cópia de conflito: do celular']);
    });

    test('vale também quando a edição do celular é a mais recente', () async {
      await edit(pc, 1, 'do PC');
      await edit(phone, 1, 'do celular');
      await client.performSync();
      await expectBoth(['do celular', 'Cópia de conflito: do PC']);
    });

    test('editar um lado de cada vez não cria cópia', () async {
      for (final (repo, text) in [
        (phone, 'um'),
        (pc, 'dois'),
        (pc, 'três'),
        (phone, 'quatro'),
      ]) {
        await edit(repo, 1, text);
        await client.performSync();
        await expectBoth([text]);
      }
    });

    test('a mesma edição nos dois ou só mudar a cor não cria cópia', () async {
      await edit(phone, 1, 'igual');
      await edit(pc, 1, 'igual');
      await client.performSync();
      await expectBoth(['igual']);

      await phone.update((await phone.getById(1))!.copyWith(isPinned: true));
      await pc.update((await pc.getById(1))!.copyWith(highlightColor: 1));
      await client.performSync();
      await expectBoth(['igual']);
    });

    test('continuar editando durante a sincronização não cria cópia',
        () async {
      await edit(phone, 1, 'parte');
      pc.delay = const Duration(milliseconds: 200);
      final sync = client.performSync();
      await Future.delayed(const Duration(milliseconds: 100));
      await edit(phone, 1, 'parte e resto');
      await sync;
      pc.delay = Duration.zero;
      await client.performSync();
      await expectBoth(['parte e resto']);
    });

    test('edição durante a sincronização que traz outra versão guarda as duas',
        () async {
      await edit(pc, 1, 'do PC');
      pc.delay = const Duration(milliseconds: 200);
      final sync = client.performSync();
      await Future.delayed(const Duration(milliseconds: 100));
      await edit(phone, 1, 'do celular');
      await sync;
      pc.delay = Duration.zero;
      await client.performSync();
      await expectBoth(['do celular', 'Cópia de conflito: do PC']);
    });

    test('excluir em um e editar no outro não perde a edição', () async {
      await edit(phone, 1, 'editada');
      await Future.delayed(const Duration(milliseconds: 3));
      await pc.update((await pc.getById(1))!.markAsDeleted().purge());
      await client.performSync();
      await expectBoth(['Cópia de conflito: editada']);
    });

    test('excluir antes de o outro editar mantém só a edição', () async {
      await pc.update((await pc.getById(1))!.markAsDeleted());
      await edit(phone, 1, 'editada');
      await client.performSync();
      await expectBoth(['editada']);
    });

    test('enviar e receber separados também guardam as duas', () async {
      await edit(phone, 1, 'um');
      await client.sendDataToRemote();
      await edit(phone, 1, 'dois');
      await client.sendDataToRemote();
      await expectBoth(['dois']); // enviar em sequência não é conflito

      await edit(pc, 1, 'do PC');
      await edit(phone, 1, 'do celular');
      await client.receiveDataFromRemote();
      await client.performSync();
      await expectBoth(['do celular', 'Cópia de conflito: do PC']);
    });

    test('cópia excluída de vez não volta', () async {
      await edit(phone, 1, 'do celular');
      await edit(pc, 1, 'do PC');
      await client.performSync();
      final copy = (await phone.getAll()).firstWhere((e) => e.id != 1);
      await phone.update(copy.markAsDeleted().purge());
      await client.performSync();
      await client.performSync();
      await expectBoth(['do PC']);
    });
  });

  test('PC formatado recebe tudo de volta do celular', () async {
    await phone.create(note(1, 'um'));
    await phone.create(note(2, 'dois'));
    expect(await connect(), isTrue);
    await client.performSync();
    await expectBoth(['um', 'dois']);

    await pc.replaceAll((entities: [], bases: {}));
    await client.performSync();
    await expectBoth(['um', 'dois']);
  });

  test('backup antigo recuperado no celular recebe o que há de novo no PC',
      () async {
    await phone.create(note(1, 'antiga'));
    expect(await connect(), isTrue);
    await client.performSync();
    final backup = '${pcImages.parent.path}/backup.db';
    await phone.exportTo(backup);

    await edit(pc, 1, 'nova');
    await pc.create(note(2, 'criada depois'));
    await client.performSync();
    await phone.replaceAll(await GtdRepository.readBackup(backup));
    expect(await texts(phone), ['antiga']);

    await client.performSync();
    await expectBoth(['nova', 'criada depois']); // sem cópia de conflito
  });

  test('cópia mantém senha, tags e texto simples de notas antigas', () {
    final old = Entity(
      id: 5,
      title: 'Título',
      description: 'texto simples',
      type: EntityType.reference,
      createdAt: 1,
      lastUpdatedAt: 2,
      tags: const ['tag'],
      passwordHash: 'hash',
      isProtected: true,
    );
    final copy = conflictCopyOf(old);
    expect(copy.id, isNot(old.id));
    expect(copy.id, conflictCopyOf(old).id);
    expect(copy.isProtected, isTrue);
    expect(copy.passwordHash, 'hash');
    expect(copy.tags, ['tag']);
    expect(
        quill.Document.fromJson(jsonDecode(copy.description!) as List)
            .toPlainText(),
        contains('texto simples'));
  });

  /// O app do celular aberto de novo, com as configurações guardadas.
  UnifiedSyncService reopenApp() => UnifiedSyncService(phone, SettingsService(),
      imagesDirectory: () async => phoneImages,
        isMobile: true,
        finder: finder);

  test('ao reabrir, conecta sozinho ao último PC e respeita a configuração',
      () async {
    expect(await connect(), isTrue);
    await pc.create(note(1, 'do PC'));

    // "Sincronizar ao salvar" desligado: conecta, mas não sincroniza
    var app = reopenApp();
    await app.onAppOpened();
    expect(app.isConnected, isTrue);
    expect(await phone.getAll(), isEmpty);

    await app.setAutoSyncOnSave(true);
    app = reopenApp();
    var reloaded = 0;
    app.onEntitiesChanged = () async => reloaded++;
    await app.onAppOpened();
    expect(await phone.getAll(), hasLength(1));
    expect(reloaded, 1);

    await app.setAutoConnectOnConnect(false);
    app = reopenApp();
    await app.onAppOpened();
    expect(app.isConnected, isFalse);
  });

  test('salvar com o PC fora da rede não atrapalha, e volta a sincronizar',
      () async {
    expect(await connect(), isTrue);
    await client.setAutoSyncOnSave(true);
    await server.stopServer();

    await phone.create(note(1, 'na rua'));
    await client.autoSync();
    await client.autoSync();
    expect(client.isConnected, isFalse);
    expect(await phone.getAll(), hasLength(1));

    await server.startServer();
    await client.onAppOpened(); // voltou para casa e abriu o app
    expect(client.lastSyncError, isNull);
    expect(await pc.getAll(), hasLength(1));
  });

  test('sincroniza no intervalo escolhido, só com o app aberto', () async {
    final timers = <ManualTimer>[];
    await runZoned(() async {
      expect(await connect(), isTrue);
      expect(await client.getSyncInterval(), 0);
      await client.onAppOpened();
      expect(timers, isEmpty); // só manual

      await client.setSyncInterval(15);
      expect(timers.single.duration, const Duration(minutes: 15));
      await pc.create(note(1, 'do PC'));
      timers.single.fire();
      await until(() async => (await phone.getAll()).isNotEmpty);

      // PC saiu e voltou para a rede: o intervalo seguinte reconecta
      await server.stopServer();
      timers.single.fire();
      await until(() async => !client.isConnected);
      await server.startServer();
      await phone.create(note(2, 'do celular'));
      timers.single.fire();
      await until(() async => (await pc.getAll()).length == 2);

      // Trocar o tempo substitui o intervalo anterior
      await client.setSyncInterval(60);
      expect(timers.first.isActive, isFalse);
      expect(timers.last.duration, const Duration(hours: 1));

      client.onAppHidden();
      expect(timers.where((t) => t.isActive), isEmpty);
      await client.onAppOpened();
      expect(timers.where((t) => t.isActive), hasLength(1));

      await client.setSyncInterval(0);
      expect(timers.where((t) => t.isActive), isEmpty);
    }, zoneSpecification: ZoneSpecification(
      createPeriodicTimer: (self, parent, zone, duration, callback) {
        // Os outros são internos, como o de 2 minutos do servidor HTTP
        if (duration != const Duration(minutes: 15) &&
            duration != const Duration(hours: 1)) {
          return parent.createPeriodicTimer(zone, duration, callback);
        }
        final timer = ManualTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    ));
  });

  test('ao reabrir, sincroniza se há um intervalo definido', () async {
    expect(await connect(), isTrue);
    await client.setSyncInterval(30);
    await pc.create(note(1, 'do PC'));
    final app = reopenApp();
    await app.onAppOpened();
    app.onAppHidden();
    expect(await phone.getAll(), hasLength(1));

    // Reabrir antes do prazo não sincroniza de novo
    await pc.create(note(2, 'depois'));
    await app.onAppOpened();
    app.onAppHidden();
    expect(await phone.getAll(), hasLength(1));
  });

  test('desconectar vale até escanear ou reabrir', () async {
    expect(await connect(), isTrue);
    await client.disconnect();
    await client.onAppOpened();
    expect(client.isConnected, isFalse);
    final app = reopenApp();
    await app.onAppOpened();
    expect(app.isConnected, isTrue);
  });

  test('não entrega o código a um estranho com o mesmo IP', () async {
    expect(await connect(), isTrue);
    final code = server.accessCode!;
    final port = server.connectedServerPort!;
    await server.stopServer();

    final received = <String>[];
    final impostor = await HttpServer.bind('127.0.0.1', port);
    impostor.listen((request) async {
      received.add('${request.uri} ${request.headers}');
      request.response.write('pong');
      await request.response.close();
    });
    await client.setAutoSyncOnSave(true);
    await client.performSync();
    await client.onAppOpened();
    expect(client.isConnected, isFalse);
    expect(received, isNotEmpty);
    expect(received.join(), isNot(contains(code)));
    expect(received.join().toLowerCase(), isNot(contains('authorization')));
    await impostor.close(force: true);
  });

  test('pedido feito durante a sincronização leva a última alteração',
      () async {
    await phone.create(note(1, 'um'));
    expect(await connect(), isTrue);
    pc.delay = const Duration(milliseconds: 200);
    final first = client.performSync();
    await Future.delayed(const Duration(milliseconds: 100));
    await phone.update(note(1, 'dois').copyWith());
    await Future.wait([first, client.performSync(), client.performSync()]);
    pc.delay = Duration.zero;
    expect((await pc.getById(1))!.description, contains('dois'));
  });

  test('sincronizar com o servidor parado registra a falha', () async {
    expect(await connect(), isTrue);
    await server.stopServer();
    await client.performSync();
    expect(client.lastSyncError, isNotNull);
  });

  test('imagens não saem da pasta, nem com o código certo', () async {
    final secret = File('${pcImages.parent.path}/segredo.txt')
      ..writeAsStringSync('segredo');
    final headers = {'Authorization': 'Bearer ${server.accessCode}'};

    for (final name in ['..%2Fsegredo.txt', '%2e%2e%2fsegredo.txt', '..%5Csegredo.txt']) {
      final response = await http.get(url('/images/$name'), headers: headers);
      expect(response.statusCode, isNot(200), reason: name);
      expect(response.body, isNot(contains('segredo')));
    }

    for (final name in ['../segredo.txt', secret.path, r'..\segredo.txt']) {
      final request = http.MultipartRequest('POST', url('/images/upload'))
        ..headers.addAll(headers)
        ..files.add(
            http.MultipartFile.fromString('image', 'invadido', filename: name));
      expect((await request.send()).statusCode, 400, reason: name);
    }
    expect(secret.readAsStringSync(), 'segredo');
    expect(pcImages.listSync(), isEmpty);
  });

  test('servidor começa desligado e o código é longo, único e permanente',
      () async {
    await server.stopServer();
    expect(server.accessCode, isNull);

    SharedPreferences.setMockInitialValues({});
    await server.tryAutoStartServer();
    final settings = SettingsService();
    expect(await settings.getAutoStartServer(), isFalse);
    expect(server.isServerRunning, isFalse);

    final code = await settings.getSyncCode();
    expect(code.length, greaterThanOrEqualTo(32));
    expect(await SettingsService().getSyncCode(), code);
    expect(await settings.renewSyncCode(), isNot(code));
  });

  test('QR Code leva endereço e código, e recusa os antigos sem código',
      () async {
    final code = await SettingsService().renewSyncCode();
    final read =
        SyncAddress.tryParse(SyncAddress('192.168.0.5', 8085, code).toQrData())!;
    expect([read.host, read.port, read.code], ['192.168.0.5', 8085, code]);

    for (final text in [
      'http://192.168.0.5:8085',
      'http://192.168.0.5:8085/#',
      'http://192.168.0.5/#$code',
      'https://exemplo.com/#abc',
      'texto qualquer',
      '',
    ]) {
      expect(SyncAddress.tryParse(text), isNull, reason: text);
    }
  });
}
