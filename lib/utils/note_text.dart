import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../data/models.dart';

/// Texto que identifica a nota nas listas: a primeira linha do conteúdo ou,
/// se ele estiver vazio, o título.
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

  if (text.isEmpty) {
    text = item.title.isNotEmpty ? item.title : 'Sem título';
  } else {
    text = text.split('\n').first;
  }

  return text.length > 62 ? text.substring(0, 62) : text;
}
