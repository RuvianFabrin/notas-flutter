import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../data/models.dart';

/// O editor põe este caractere no lugar de cada imagem; na tela ele vira "obj".
const _imageMark = '\uFFFC';

/// Texto que identifica a nota nas listas: a primeira linha do conteúdo ou,
/// se ele estiver vazio, o título. Imagens não aparecem no texto.
String noteDisplayText(Entity item) {
  String text = '';

  if (item.description != null && item.description!.isNotEmpty) {
    try {
      final document = quill.Document.fromJson(jsonDecode(item.description!));
      text = document.toPlainText().trim();
    } catch (e) {
      text = item.description!.trim();
    }
  }

  final hasImage = text.contains(_imageMark);
  text = _firstLine(text);
  if (text.isEmpty) text = _firstLine(item.title);
  if (text.isEmpty) text = hasImage ? 'Imagem' : 'Sem título';

  return text.length > 62 ? text.substring(0, 62) : text;
}

/// Primeira linha que tem algum texto, sem as marcas de imagem.
String _firstLine(String text) => text
    .split('\n')
    .map((line) =>
        line.replaceAll(_imageMark, ' ').replaceAll(RegExp(r'\s+'), ' ').trim())
    .firstWhere((line) => line.isNotEmpty, orElse: () => '');
