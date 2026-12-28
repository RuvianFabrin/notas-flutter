import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/desktop_database_path.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('notas_db'));
  tearDown(() => root.deleteSync(recursive: true));

  test('copia o banco antigo uma vez e nunca sobrescreve o novo', () async {
    final legacy = Directory('${root.path}/antigo')..createSync();
    final old = File('${legacy.path}/notas_sync.db')..writeAsStringSync('v1');
    Future<String> prepare() => prepareDesktopDatabaseDir(
        supportDir: '${root.path}/app', legacyDir: legacy.path);

    final current = File('${await prepare()}/notas_sync.db');
    expect(current.readAsStringSync(), 'v1');

    current.writeAsStringSync('v2');
    await prepare();
    expect(current.readAsStringSync(), 'v2');
    expect(old.readAsStringSync(), 'v1');
  });

  test('funciona sem banco antigo', () async {
    final dir = await prepareDesktopDatabaseDir(
        supportDir: '${root.path}/app', legacyDir: '${root.path}/nada');
    expect(Directory(dir).existsSync(), isTrue);
    expect(File('$dir/notas_sync.db').existsSync(), isFalse);
  });
}
