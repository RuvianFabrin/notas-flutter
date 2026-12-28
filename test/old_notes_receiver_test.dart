import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:http/http.dart' as http;

import '../tool/notas_antigas/receiver.dart';
import 'helpers.dart';

/// Faz os mesmos pedidos que os apps antigos fazem.
void main() {
  late Directory dir;
  late OldNotesReceiver receiver;

  OldNotesReceiver create([String ip = '127.0.0.1']) => OldNotesReceiver(
      name: 'antigo', folder: Directory('${dir.path}/antigo'), allowedIp: ip);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('notas_antigas');
    receiver = create();
    await receiver.start(0);
  });

  tearDown(() async {
    await receiver.stop();
    dir.deleteSync(recursive: true);
  });

  Uri url(String path) => Uri.parse('http://127.0.0.1:${receiver.port}$path');

  Future<http.Response> send(List<Map<String, dynamic>> entities) =>
      http.post(url('/sync'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'entities': entities}));

  Future<int> upload(String name, String content) async {
    final request = http.MultipartRequest('POST', url('/images/upload'))
      ..files.add(
          http.MultipartFile.fromString('image', content, filename: name));
    return (await request.send()).statusCode;
  }

  test('recebe notas e imagens, conta e nunca devolve nada', () async {
    expect((await http.get(url('/ping'))).statusCode, 200);
    // O gtd_plus é de antes das senhas e não envia esses campos
    final old = note(1, 'açaí 😀').toMap()
      ..remove('passwordHash')
      ..remove('isProtected');
    final response = await send([
      old,
      note(2, 'lixeira').markAsDeleted().toMap(),
      note(3, 'tarefa', type: EntityType.nextAction).toMap(),
    ]);
    expect(response.statusCode, 200);
    expect(jsonDecode(response.body), {'entities': []});
    expect((await http.get(url('/images/list'))).body, '[]');
    expect(await upload('foto.png', 'imagem'), 200);
    expect([
      receiver.noteCount,
      receiver.trashCount,
      receiver.otherCount,
      receiver.images.length
    ], [1, 1, 1, 1]);

    // "Receber do PC" manda uma lista vazia: não apaga o que já chegou
    await send([]);
    expect(receiver.noteCount, 1);

    // Fechar e abrir o receptor mantém tudo
    await receiver.stop();
    receiver = create();
    await receiver.start(0);
    expect(receiver.entities, hasLength(3));
    expect(receiver.entities[1]!.description, contains('açaí 😀'));
    expect(receiver.images, {'foto.png'});
  });

  test('enviar de novo fica com a versão mais nova e não perde notas',
      () async {
    await send([note(1, 'nova').copyWith(lastUpdatedAt: 50).toMap()]);
    await send([
      note(1, 'velha').copyWith(lastUpdatedAt: 40).toMap(),
      note(2, 'outra').toMap(),
    ]);
    expect(receiver.entities, hasLength(2));
    expect(receiver.entities[1]!.description, contains('nova'));
  });

  test('envio ilegível avisa e mantém o que já havia', () async {
    await send([note(1, 'boa').toMap()]);
    final response = await http.post(url('/sync'), body: '{"entities":[{"id":');
    expect(response.statusCode, 400);
    expect(receiver.error, isNotNull);
    expect(receiver.noteCount, 1);
    expect(await upload('../fora.png', 'x'), 400);
    expect(File('${dir.path}/fora.png').existsSync(), isFalse);
  });

  test('outro aparelho não é atendido', () async {
    await receiver.stop();
    receiver = create('192.168.1.7');
    await receiver.start(0);
    expect((await http.get(url('/ping'))).statusCode, 403);
    expect((await send([note(1, 'x').toMap()])).statusCode, 403);
    expect(receiver.entities, isEmpty);
  });
}
