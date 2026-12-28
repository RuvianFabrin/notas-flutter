import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';

/// Se as duas versões têm o mesmo texto. Fixação, cor e senha não contam.
bool hasSameContent(Entity a, Entity b) =>
    a.title == b.title &&
    (a.description ?? '') == (b.description ?? '') &&
    listEquals(a.tags, b.tags);

/// Cria uma nota separada com a versão que perderia para a mais recente.
///
/// O ID depende só da nota e da versão. Assim, repetir uma sincronização que
/// caiu no meio não cria a mesma cópia duas vezes.
Entity conflictCopyOf(Entity version) {
  final digest =
      sha256.convert(utf8.encode('${version.id}:${version.lastUpdatedAt}'));
  final date = DateFormat('dd/MM/yyyy HH:mm')
      .format(DateTime.fromMillisecondsSinceEpoch(version.lastUpdatedAt));

  return Entity(
    id: int.parse(digest.toString().substring(0, 15), radix: 16),
    title: version.title,
    description:
        _withHeader('Cópia de conflito ($date)', version.description ?? ''),
    type: version.type,
    createdAt: version.createdAt,
    lastUpdatedAt: version.lastUpdatedAt,
    parentId: version.parentId,
    tags: version.tags,
    highlightColor: version.highlightColor,
    passwordHash: version.passwordHash,
    isProtected: version.isProtected,
  );
}

String _withHeader(String header, String description) {
  try {
    final delta = jsonDecode(description) as List;
    return jsonEncode([
      {'insert': '$header\n'},
      ...delta,
    ]);
  } catch (_) {
    // Notas antigas podem ter texto simples
    return jsonEncode([
      {'insert': '$header\n$description\n'},
    ]);
  }
}
