// Junta as notas antigas no Notas do PC. Uso:
//   NOTAS_ORIGEM=pasta NOTAS_BANCO=arquivo NOTAS_IMAGENS=pasta \
//     flutter test tool/notas_antigas/import.dart
// Roda pelo "flutter test" só para não precisar gerar um programa.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'importer.dart';

void main() {
  test('importar', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final env = Platform.environment;
    final result = await importOldNotes(
      sources: [
        for (final name in ['notas_sync', 'gtd_plus'])
          Directory('${env['NOTAS_ORIGEM']!}/$name'),
      ],
      databasePath: env['NOTAS_BANCO']!,
      imagesDir: Directory(env['NOTAS_IMAGENS']!),
    );
    // ignore: avoid_print
    print('RESULTADO $result');
  });
}
