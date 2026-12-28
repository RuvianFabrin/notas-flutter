import 'dart:convert';
import 'dart:io';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/notas_antigas/importer.dart';
import 'helpers.dart';

void main() {
  late Directory dir;
  late List<Directory> sources;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('importar');
    sources = [Directory('${dir.path}/a'), Directory('${dir.path}/b')];
    for (final source in sources) {
      Directory('${source.path}/gtd_images').createSync(recursive: true);
    }
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void write(int source, List<Entity> entities) =>
      File('${sources[source].path}/notas.json').writeAsStringSync(
          jsonEncode({'entities': entities.map((e) => e.toMap()).toList()}));

  String db() => '${dir.path}/novo/notas_sync.db';
  Directory images() => Directory('${dir.path}/imagens');
  Future<ImportResult> run() => importOldNotes(
      sources: sources, databasePath: db(), imagesDir: images());

  Entity titled(int id, String title, String? description) => Entity(
      id: id,
      title: title,
      description: description,
      type: EntityType.reference,
      createdAt: 5,
      lastUpdatedAt: 7);

  String withImage(String name) => jsonEncode([
        {'insert': 'foto '},
        {
          'insert': {'image': name}
        },
        {'insert': '\n'}
      ]);

  test('junta os dois apps mantendo datas, senha, lixeira e imagens', () async {
    write(0, [
      note(1, 'igual').copyWith(
          lastUpdatedAt: 9, isProtected: true, passwordHash: 'abc'),
      note(2, 'excluída')
          .copyWith(status: EntityStatus.deleted, deletedAt: 8, lastUpdatedAt: 8),
    ]);
    write(1, [
      titled(3, 'Mercado', withImage('f.png')),
      titled(4, '', null),
      note(5, 'tarefa', type: EntityType.nextAction),
    ]);
    // A cópia de um dos apps veio cortada
    File('${sources[0].path}/gtd_images/f.png').writeAsStringSync('inteira');
    File('${sources[1].path}/gtd_images/f.png').writeAsStringSync('int');

    expect(await run(), (notes: 2, trash: 1, empty: 1, others: 1, images: 1));
    final saved = {
      for (final e in (await GtdRepository.readBackup(db())).entities) e.id: e
    };
    expect(saved.keys, unorderedEquals([1, 2, 3]));
    expect(saved[1]!.passwordHash, 'abc');
    expect(saved[1]!.isProtected, isTrue);
    expect(saved[2]!.deletedAt, 8);
    expect(saved[3]!.title, isEmpty);
    expect([saved[3]!.createdAt, saved[3]!.lastUpdatedAt], [5, 7]);
    final text = Document.fromJson(jsonDecode(saved[3]!.description!) as List)
        .toPlainText();
    expect(text, startsWith('Mercado\nfoto '));
    expect(File('${images().path}/f.png').readAsStringSync(), 'inteira');
  });

  test('título já repetido no texto não aparece duas vezes', () {
    final entity = withTitleInText(titled(1, 'Mercado', note(1, 'Mercado').description));
    expect('Mercado'.allMatches(entity.description!), hasLength(1));
  });

  test('resumo automático do gtd_plus não vira uma linha repetida', () {
    final text = note(1, 'Filmes\nA prova de fogo\nShow').description;
    for (final title in ['Filmes A prova de fogo Show', 'Filmes A prova...']) {
      final entity = withTitleInText(titled(1, title, text));
      expect(entity.title, isEmpty);
      expect(jsonDecode(entity.description!), jsonDecode(text!));
    }
  });

  test('nota só com título vira texto', () {
    final entity = withTitleInText(titled(1, 'Mercado', null));
    expect(Document.fromJson(jsonDecode(entity.description!) as List).toPlainText(),
        startsWith('Mercado\n'));
  });

  test('não mexe em um banco que já existe', () async {
    write(0, [note(1, 'x')]);
    write(1, []);
    File(db())
      ..createSync(recursive: true)
      ..writeAsStringSync('meu banco');
    await expectLater(run(), throwsStateError);
    expect(File(db()).readAsStringSync(), 'meu banco');
  });

  test('imagem faltando ou nota ilegível interrompe antes de gravar', () async {
    write(1, []);
    write(0, [titled(1, '', withImage('sumiu.png'))]);
    await expectLater(run(), throwsStateError);
    write(0, [titled(1, 'a', 'não é json')]);
    await expectLater(run(), throwsFormatException);
    expect(File(db()).existsSync(), isFalse);
  });
}
