import 'dart:io';

import 'package:path/path.dart' as p;

import 'db.dart';

/// Prepara a pasta fixa do banco no desktop e devolve o caminho dela.
///
/// Por padrão, o sqflite usa uma pasta relativa ao local de onde o app foi
/// aberto, e cada atalho acabava com um banco diferente. Se existir um banco
/// no local antigo, ele é copiado; o original não é alterado.
Future<String> prepareDesktopDatabaseDir({
  required String supportDir,
  required String legacyDir,
}) async {
  final dir = Directory(p.join(supportDir, 'databases'));
  await dir.create(recursive: true);

  final target = File(p.join(dir.path, DatabaseHelper.databaseName));
  final legacy = File(p.join(legacyDir, DatabaseHelper.databaseName));
  if (!await target.exists() && await legacy.exists()) {
    await legacy.copy(target.path);
  }
  return dir.path;
}
