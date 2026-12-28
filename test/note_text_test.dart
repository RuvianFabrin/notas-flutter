import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/utils/note_text.dart';

const image = {
  'insert': {'image': 'foto.png'}
};

String shown(List<Object> ops, {String title = ''}) => noteDisplayText(Entity(
      id: 1,
      title: title,
      description: jsonEncode([
        for (final op in ops) op is String ? {'insert': op} : op
      ]),
      type: EntityType.reference,
      createdAt: 1,
      lastUpdatedAt: 1,
    ));

void main() {
  test('imagem não aparece como "obj" na lista', () {
    expect(shown(['YouTube ', image, '\n']), 'YouTube');
    expect(shown(['antes ', image, image, ' depois\n']), 'antes depois');
    // Notas já importadas com a marca dentro do próprio texto
    expect(shown(['Remédios Pressão \uFFFC \uFFFC Texto\n']),
        'Remédios Pressão Texto');
  });

  test('nota que começa com imagem mostra o primeiro texto', () {
    expect(shown([image, '\nLegenda\n']), 'Legenda');
    expect(shown([image, '\n']), 'Imagem');
    expect(shown([image, '\n'], title: 'Viagem'), 'Viagem');
  });

  test('sem imagem continua mostrando a primeira linha', () {
    expect(shown(['Compras\nleite\n']), 'Compras');
    expect(shown(['\n']), 'Sem título');
  });
}
