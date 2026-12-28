import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_multipart/shelf_multipart.dart';

/// Recebe as notas de um app antigo, que não sabe enviar código de acesso.
///
/// Guarda tudo em uma pasta própria e responde sempre "não tenho nada": assim
/// nenhum botão do app antigo consegue alterar as notas dele.
class OldNotesReceiver extends ChangeNotifier {
  OldNotesReceiver({
    required this.name,
    required this.folder,
    required this.allowedIp,
  });

  final String name;
  final Directory folder;

  /// Só este aparelho é atendido.
  final String allowedIp;

  static const _maxBody = 200 * 1024 * 1024;

  HttpServer? _server;
  int? get port => _server?.port;

  bool connected = false;
  String? error;
  Map<int, Entity> entities = {};
  Set<String> images = {};

  Directory get _imagesDir => Directory(p.join(folder.path, 'gtd_images'));
  File get _notesFile => File(p.join(folder.path, 'notas.json'));

  Iterable<Entity> get _live =>
      entities.values.where((e) => e.type == EntityType.reference);
  int get noteCount => _live.where((e) => !e.isDeleted).length;
  int get trashCount => _live.where((e) => e.isDeleted && !e.isPurged).length;
  int get otherCount =>
      entities.values.where((e) => e.type != EntityType.reference).length;

  Future<void> start(int port) async {
    await _imagesDir.create(recursive: true);
    if (await _notesFile.exists()) {
      entities = _parse(await _notesFile.readAsString());
    }
    images = {
      await for (final file in _imagesDir.list())
        if (file is File && !file.path.endsWith('.parcial'))
          p.basename(file.path),
    };
    _server = await shelf_io.serve(_handle, InternetAddress.anyIPv4, port);
    notifyListeners();
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  static Map<int, Entity> _parse(String body) => {
        for (final data in (jsonDecode(body) as Map)['entities'] as List)
          (data as Map)['id'] as int: Entity.fromMap(data.cast()),
      };

  static final _json = {'Content-Type': 'application/json'};

  Future<Response> _handle(Request request) async {
    final info =
        request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
    if (info?.remoteAddress.address != allowedIp) {
      return Response.forbidden('Aparelho não autorizado.');
    }
    if ((request.contentLength ?? 0) > _maxBody) return Response(413);
    try {
      switch ('${request.method} ${request.url.path}') {
        case 'GET ping':
          connected = true;
          return Response.ok('pong');
        case 'POST sync':
          await _receiveNotes(await request.readAsString());
          return Response.ok(jsonEncode({'entities': []}), headers: _json);
        case 'GET images/list':
          return Response.ok(jsonEncode([]), headers: _json);
        case 'POST images/upload':
          await _receiveImage(request);
          return Response.ok('ok');
        default:
          return Response.notFound('');
      }
    } catch (e) {
      error = 'Chegou algo que não consegui ler: $e';
      return Response.badRequest();
    } finally {
      notifyListeners();
    }
  }

  Future<void> _receiveNotes(String body) async {
    final received = _parse(body);
    if (received.isEmpty) return; // é o "Receber do PC", que não envia nada
    // Se enviar mais de uma vez, vale a versão mais nova de cada nota
    final merged = {...entities};
    for (final entity in received.values) {
      final current = merged[entity.id];
      if (current == null || entity.lastUpdatedAt >= current.lastUpdatedAt) {
        merged[entity.id] = entity;
      }
    }
    await _write(
        _notesFile,
        utf8.encode(jsonEncode(
            {'entities': merged.values.map((e) => e.toMap()).toList()})));
    entities = merged;
    error = null;
  }

  Future<void> _receiveImage(Request request) async {
    final multipart = request.multipart();
    if (multipart == null) throw const FormatException('imagem');
    await for (final part in multipart.parts) {
      final name = RegExp(r'filename="([^"]*)"')
          .firstMatch(part.headers['content-disposition'] ?? '')
          ?.group(1);
      if (name == null) continue;
      if (name.isEmpty ||
          name.startsWith('.') ||
          name.contains(RegExp(r'[/\\\x00]'))) {
        throw const FormatException('nome de imagem');
      }
      await _write(File(p.join(_imagesDir.path, name)), await part.readBytes());
      images = {...images, name};
    }
  }

  /// A troca de nome no fim evita deixar um arquivo pela metade.
  static Future<void> _write(File file, List<int> bytes) async {
    final partial = File('${file.path}.parcial');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(file.path);
  }
}
