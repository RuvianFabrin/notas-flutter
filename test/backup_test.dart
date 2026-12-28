import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/db.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:gtd_plus/logic/backup_service.dart';
import 'package:gtd_plus/logic/onedrive_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

class FakePaths extends PathProviderPlatform {
  FakePaths(this.root);

  final Directory root;

  Future<String> _dir(String name) async =>
      (Directory('${root.path}/$name')..createSync(recursive: true)).path;

  @override
  Future<String?> getApplicationDocumentsPath() => _dir('docs');
  @override
  Future<String?> getTemporaryPath() => _dir('temp');
}

/// Banco e arquivos de verdade; só o OneDrive é simulado.
void main() {
  late Directory root, images;
  final repository = GtdRepository();
  late BackupService service;
  // Arquivos guardados no OneDrive simulado
  late Map<String, List<int>> cloud;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = Directory.systemTemp.createTempSync('notas_backup');
    await databaseFactory.setDatabasesPath('${root.path}/db');
    PathProviderPlatform.instance = FakePaths(root);
    images = Directory('${root.path}/docs/gtd_images');
  });

  tearDownAll(() async {
    await (await DatabaseHelper.instance.database).close();
    root.deleteSync(recursive: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'onedrive_access_token': 'token-de-teste',
      'onedrive_token_expiry':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch,
    });
    cloud = {};
    await repository.clearAndInsert([]);
    if (images.existsSync()) images.deleteSync(recursive: true);
    images.createSync(recursive: true);
    final oneDrive = OneDriveService();
    await until(() async => oneDrive.isAuthenticated);
    service = BackupService(oneDrive, repository);
  });

  final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'PUT') {
      final name = path.split('/').last.replaceAll(':', '');
      final file = name == 'content'
          ? path.split('/').reversed.skip(1).first.replaceAll(':', '')
          : name;
      cloud[file] = request.bodyBytes;
      return http.Response(jsonEncode({'size': request.bodyBytes.length}), 201);
    }
    if (request.url.host == 'download.test') {
      final bytes = cloud[path.substring(1)];
      return bytes == null
          ? http.Response('', 404)
          : http.Response.bytes(bytes, 200);
    }
    return http.Response(
        jsonEncode({
          'value': [
            for (final file in cloud.entries)
              {
                'name': file.key,
                'size': file.value.length,
                'createdDateTime': '2026-12-28T18:00:00Z',
                '@microsoft.graph.downloadUrl':
                    'https://download.test/${file.key}',
              }
          ]
        }),
        200);
  });

  Future<T> online<T>(Future<T> Function() action) =>
      http.runWithClient(action, () => client);

  Future<BackupResult> backup() => online(service.performBackup);

  Future<BackupResult> restore() => online(() async =>
      service.performRestore((await service.listBackups()).single));

  Future<List<String>> texts() async => [
        for (final e in await repository.getAll())
          (jsonDecode(e.description!) as List).first['insert'].trim(),
      ];

  /// O que está gravado no arquivo, como o app veria depois de reaberto.
  Future<List<int>> savedIds() async {
    final db = await databaseFactory.openDatabase(
        await DatabaseHelper.instance.databasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    final rows = await db.query(DatabaseHelper.entitiesTable);
    await db.close();
    return [for (final row in rows) row['id'] as int];
  }

  File image(String name) => File('${images.path}/$name');

  test('depois de formatar, recupera notas e imagens e continua salvando',
      () async {
    await repository.create(note(1, 'primeira', pinned: true, color: 5));
    await repository.create(note(2, 'na lixeira').markAsDeleted());
    image('foto.png').writeAsStringSync('imagem');
    expect((await backup()).success, isTrue);

    // Aparelho formatado
    await repository.clearAndInsert([]);
    image('foto.png').deleteSync();

    expect((await restore()).success, isTrue);
    expect(await texts(), unorderedEquals(['primeira', 'na lixeira']));
    final first = (await repository.getById(1))!;
    expect(first.isPinned, isTrue);
    expect(first.highlightColor, 5);
    expect((await repository.getById(2))!.isDeleted, isTrue);
    expect(image('foto.png').readAsStringSync(), 'imagem');

    // O que se escreve depois também fica no arquivo
    await repository.create(note(3, 'nova'));
    expect(await savedIds(), unorderedEquals([1, 2, 3]));
  });

  group('backup com defeito não mexe em nada', () {
    late List<int> good;

    setUp(() async {
      await repository.create(note(1, 'do backup'));
      image('foto.png').writeAsStringSync('imagem ' * 200);
      await backup();
      good = cloud.values.single;
      await repository.clearAndInsert([note(7, 'atual')]);
      image('foto.png').deleteSync();
      image('atual.png').writeAsStringSync('atual');
    });

    Archive copyOf(Archive source, {bool Function(ArchiveFile)? keep}) {
      final copy = Archive();
      for (final f in source) {
        if (f.isFile && (keep?.call(f) ?? true)) {
          copy.addFile(ArchiveFile(f.name, f.size, f.content));
        }
      }
      return copy;
    }

    Future<void> expectRefused(List<int> bytes, [String? reason]) async {
      cloud[cloud.keys.single] = bytes;
      final result = await restore();
      expect(result.success, isFalse, reason: reason);
      expect(result.message, isNotEmpty);
      expect(await texts(), ['atual'], reason: reason);
      expect(await savedIds(), [7], reason: reason);
      expect(image('atual.png').readAsStringSync(), 'atual', reason: reason);
      expect(image('foto.png').existsSync(), isFalse, reason: reason);
      expect(Directory('${root.path}/temp').listSync(), isEmpty,
          reason: reason);
    }

    test('arquivo vazio, cortado ou que não é zip', () async {
      await expectRefused([], 'vazio');
      await expectRefused(utf8.encode('erro do servidor'), 'texto');
      await expectRefused(good.sublist(0, good.length ~/ 2), 'metade');
      await expectRefused(good.sublist(0, good.length - 30), 'sem o fim');
    });

    test('conteúdo alterado dentro do zip', () async {
      // Muda um byte dentro dos dados do banco, sem mexer na estrutura
      final broken = [...good];
      broken[400] ^= 0xff;
      await expectRefused(broken);
    });

    test('sem banco, ou com um banco que não abre', () async {
      final archive = ZipDecoder().decodeBytes(good);
      await expectRefused(
          ZipEncoder()
              .encode(copyOf(archive, keep: (f) => !f.name.endsWith('.db')))!,
          'sem banco');
      final fake = copyOf(archive, keep: (f) => !f.name.endsWith('.db'))
        ..addFile(ArchiveFile('notas_sync.db', 5000, List.filled(5000, 65)));
      await expectRefused(ZipEncoder().encode(fake)!, 'banco inválido');
    });

    test('banco vazio, antigo demais ou de uma versão mais nova', () async {
      Future<List<int>> withDatabase(
          Future<void> Function(Database) change) async {
        final archive = ZipDecoder().decodeBytes(good);
        final file = File('${root.path}/alterado.db')
          ..writeAsBytesSync(archive.files
              .firstWhere((f) => f.name.endsWith('.db'))
              .content as List<int>);
        final db = await databaseFactory.openDatabase(file.path,
            options: OpenDatabaseOptions(singleInstance: false));
        await change(db);
        await db.close();
        final bytes = file.readAsBytesSync();
        file.deleteSync();
        return ZipEncoder().encode(
            copyOf(archive, keep: (f) => !f.name.endsWith('.db'))
              ..addFile(ArchiveFile('notas_sync.db', bytes.length, bytes)))!;
      }

      await expectRefused(
          await withDatabase((db) => db.delete('entities')), 'sem notas');
      await expectRefused(
          await withDatabase((db) => db.setVersion(9)), 'antigo');
      await expectRefused(
          await withDatabase((db) => db.setVersion(99)), 'mais novo');
      await expectRefused(
          await withDatabase((db) => db.execute('DROP TABLE entities')),
          'sem tabela');
    });

    test('sem internet ou arquivo que sumiu', () async {
      final file = (await online(service.listBackups)).single;
      cloud.clear();
      final result = await online(() => service.performRestore(file));
      expect(result.success, isFalse);
      expect(await texts(), ['atual']);
      expect(image('atual.png').existsSync(), isTrue);
    });
  });

  test('erro no meio da troca devolve as notas atuais', () async {
    await repository.create(note(7, 'atual'));
    final repeated = note(1, 'a');
    await expectLater(
        repository.replaceAll((entities: [repeated, repeated], bases: {})),
        throwsA(isA<DatabaseException>()));
    expect(await texts(), ['atual']);
    expect(await savedIds(), [7]);
  });

  test('avisa a tela depois de recuperar, e só se deu certo', () async {
    var reloaded = 0;
    service.onRestored = () async => reloaded++;
    await repository.create(note(1, 'a'));
    await backup();
    final result = await restore();
    expect(result.message, '1 nota recuperada!');
    expect(reloaded, 1);
    cloud[cloud.keys.single] = [1, 2, 3];
    await restore();
    expect(reloaded, 1);
  });

  test('imagem com nome malicioso não sai da pasta', () async {
    await repository.create(note(1, 'a'));
    await backup();
    final source = ZipDecoder().decodeBytes(cloud.values.single);
    final archive = Archive();
    for (final f in source) {
      if (f.isFile) archive.addFile(ArchiveFile(f.name, f.size, f.content));
    }
    for (final name in ['gtd_images/../../fora.png', r'gtd_images/..\fora.png']) {
      archive.addFile(ArchiveFile(name, 3, utf8.encode('mau')));
    }
    cloud[cloud.keys.single] = ZipEncoder().encode(archive)!;
    await restore();
    expect(File('${root.path}/fora.png').existsSync(), isFalse);
    expect(File('${root.path}/docs/fora.png').existsSync(), isFalse);
  });

  test('aparelho vazio não envia backup por cima dos bons', () async {
    final result = await backup();
    expect(result.success, isFalse);
    expect(cloud, isEmpty);
  });

  test('backup leva o que ainda está só no diário do banco', () async {
    final db = await DatabaseHelper.instance.database;
    await db.rawQuery('PRAGMA journal_mode=WAL');
    await db.rawQuery('PRAGMA wal_autocheckpoint=0');
    addTearDown(() => db.rawQuery('PRAGMA journal_mode=DELETE'));
    await repository.create(note(1, 'recém-escrita'));
    expect((await backup()).success, isTrue);
    await repository.clearAndInsert([note(2, 'x')]);
    expect((await restore()).success, isTrue);
    expect(await texts(), ['recém-escrita']);
  });
}
