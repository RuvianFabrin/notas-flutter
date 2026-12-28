import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:gtd_plus/data/db.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:path/path.dart' as p;

typedef ImportResult = ({int notes, int trash, int empty, int others, int images});

/// Cria o banco do Notas com as notas recebidas dos apps antigos.
///
/// Só lê as pastas de origem. O banco novo é conferido antes de ir para o
/// lugar, e nada é gravado se já houver um banco ali.
Future<ImportResult> importOldNotes({
  required List<Directory> sources,
  required String databasePath,
  required Directory imagesDir,
}) async {
  if (File(databasePath).existsSync()) {
    throw StateError('Já existe um banco do Notas em $databasePath');
  }
  final notes = <int, Entity>{};
  var empty = 0, others = 0;
  for (final source in sources) {
    final body = await File(p.join(source.path, 'notas.json')).readAsString();
    for (final data in (jsonDecode(body) as Map)['entities'] as List) {
      final entity = Entity.fromMap((data as Map).cast());
      if (entity.type != EntityType.reference) {
        others++;
      } else if (entity.title.trim().isEmpty &&
          (entity.description ?? '').isEmpty) {
        empty++;
      } else if (notes.containsKey(entity.id)) {
        throw StateError('Nota ${entity.id} repetida entre os apps');
      } else {
        notes[entity.id] = withTitleInText(entity);
      }
    }
  }

  final images = {for (final note in notes.values) ...imagesOf(note)};
  for (final name in images) {
    if (p.basename(name) != name) throw FormatException('imagem', name);
    await _copyImage(name, sources, imagesDir);
  }

  final partial = '$databasePath.parcial';
  await Directory(p.dirname(databasePath)).create(recursive: true);
  if (File(partial).existsSync()) await File(partial).delete();
  final db = await DatabaseHelper.instance.createAt(partial);
  try {
    await db.transaction((txn) async {
      for (final note in notes.values) {
        await txn.insert(DatabaseHelper.entitiesTable, note.toMap());
      }
    });
  } finally {
    await db.close();
  }

  final saved = (await GtdRepository.readBackup(partial)).entities;
  if (saved.length != notes.length ||
      saved.any((e) => !mapEquals(e.toMap(), notes[e.id]?.toMap()))) {
    throw StateError('O banco novo não ficou igual às notas recebidas');
  }
  await File(partial).rename(databasePath);
  final trash = saved.where((e) => e.isDeleted).length;
  return (
    notes: saved.length - trash,
    trash: trash,
    empty: empty,
    others: others,
    images: images.length,
  );
}

/// O Notas novo não mostra o título separado: ele vira a primeira linha.
Entity withTitleInText(Entity entity) {
  final title = entity.title.trim();
  final text = entity.description ?? '';
  final ops = text.isEmpty
      ? [
          {'insert': '\n'}
        ]
      : jsonDecode(text) as List;
  // Confere se o editor consegue abrir a nota
  final plain = Document.fromJson(ops).toPlainText();
  if (title.isEmpty) return entity;
  return entity.copyWith(
    title: '',
    description: isAutoTitle(title, plain)
        ? jsonEncode(ops)
        : jsonEncode([
            {'insert': '$title\n'},
            ...ops
          ]),
    lastUpdatedAt: entity.lastUpdatedAt,
  );
}

/// O gtd_plus preenchia o título sozinho com o começo do texto, em uma linha
/// só e com "..." quando cortava. Repetir isso na nota só atrapalha.
bool isAutoTitle(String title, String text) {
  String oneLine(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final start = oneLine(title.trim().replaceFirst(RegExp(r'(\.\.\.|…)$'), ''));
  return oneLine(text).startsWith(start);
}

Set<String> imagesOf(Entity entity) => {
      for (final op in jsonDecode(entity.description ?? '[]') as List)
        if (op case {'insert': {'image': final String name}}) name,
    };

Future<void> _copyImage(
    String name, List<Directory> sources, Directory target) async {
  // Uma das cópias pode ter chegado cortada: vale a maior
  final copies = [
    for (final source in sources) File(p.join(source.path, 'gtd_images', name))
  ].where((file) => file.existsSync()).toList()
    ..sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
  if (copies.isEmpty) throw StateError('Falta a imagem $name');
  final bytes = await copies.first.readAsBytes();
  final file = File(p.join(target.path, name));
  if (file.existsSync()) {
    if (listEquals(await file.readAsBytes(), bytes)) return;
    throw StateError('Já existe outra imagem com o nome $name');
  }
  await target.create(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
}
