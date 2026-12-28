import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/db.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:gtd_plus/logic/pc_discovery.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/logic/unified_sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Procura, pede e permite por UDP e HTTP de verdade, só dentro deste PC.
void main() {
  late Directory dir;
  late GtdRepository pc, phone;
  late UnifiedSyncService server, client;
  final finder =
      PcFinder(port: 47972, targets: [InternetAddress.loopbackIPv4]);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = Directory.systemTemp.createTempSync('notas_pair');
    await databaseFactory.setDatabasesPath(dir.path);
    await DatabaseHelper.instance.database;
  });

  UnifiedSyncService service(GtdRepository repo, Directory run,
          {required bool isMobile}) =>
      UnifiedSyncService(repo, SettingsService(),
          imagesDirectory: () async =>
              Directory('${run.path}/img_$isMobile')..createSync(),
          isMobile: isMobile,
          finder: finder,
          pairTimeout: const Duration(seconds: 2));

  setUp(() async {
    SharedPreferences.setMockInitialValues({'last_used_port': 18185});
    final run = dir.createTempSync('teste');
    final base = File('${dir.path}/${DatabaseHelper.databaseName}');
    base.copySync('${run.path}/pc.db');
    base.copySync('${run.path}/celular.db');
    pc = GtdRepository.fromPath('${run.path}/pc.db');
    phone = GtdRepository.fromPath('${run.path}/celular.db');
    server = service(pc, run, isMobile: false);
    client = service(phone, run, isMobile: true);
    await server.startServer();
  });

  tearDown(() async {
    client.onAppHidden();
    await server.stopServer();
  });

  Future<PairRequest> pending() async {
    await until(() async => server.pendingPairRequest != null);
    return server.pendingPairRequest!;
  }

  test('acha o PC pelo nome, pede, é permitido e já sincroniza', () async {
    await pc.create(note(1, 'do PC'));
    await phone.create(note(2, 'do celular'));

    final found = (await client.findPcs()).single;
    expect(found.name, Platform.localHostname);
    expect(found.port, server.connectedServerPort);

    final result = client.requestPairing(found, '4821');
    final request = await pending();
    expect(request.number, '4821');
    expect(request.name, isNotEmpty);
    expect(client.isConnected, isFalse); // nada acontece antes de permitir
    expect(await phone.getAll(), hasLength(1));

    server.answerPairRequest(true);
    expect(await result, PairResult.allowed);
    expect(server.pendingPairRequest, isNull);
    expect(client.connectedServerName, found.name);
    // Sem mexer em nenhuma configuração
    await until(() async =>
        (await phone.getAll()).length == 2 && (await pc.getAll()).length == 2);
    expect(await SettingsService().getAutoStartServer(), isTrue);
  });

  test('recusar não entrega nada, e a insistência espera', () async {
    final found = (await client.findPcs()).single;
    final result = client.requestPairing(found, '1111');
    await pending();
    server.answerPairRequest(false);
    expect(await result, PairResult.denied);
    expect(client.isConnected, isFalse);
    expect(await SettingsService().getLastPcConnectionInfo(), isNull);
    expect(await SettingsService().getAutoStartServer(), isFalse);

    expect(await client.requestPairing(found, '1111'), PairResult.busy);
    expect(server.pendingPairRequest, isNull);
  });

  test('sem resposta expira, e cancelar libera o celular', () async {
    final found = (await client.findPcs()).single;
    expect(await client.requestPairing(found, '1111'), PairResult.noAnswer);
    expect(server.pendingPairRequest, isNull);

    final result = client.requestPairing(found, '2222');
    await pending();
    client.cancelPairing();
    expect(await result, PairResult.cancelled);
    server.answerPairRequest(true); // tarde demais
    await Future.delayed(const Duration(milliseconds: 200));
    expect(client.isConnected, isFalse);
  });

  test('um pedido por vez, e parar o servidor recusa o pendente', () async {
    final found = (await client.findPcs()).single;
    final first = client.requestPairing(found, '1111');
    await pending();
    final response = await http.post(
        Uri.http('127.0.0.1:${found.port}', '/pair'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': 'outro', 'number': '9999'}));
    expect(response.statusCode, 429);
    expect(server.pendingPairRequest!.number, '1111');
    await server.stopServer();
    expect(await first, isNot(PairResult.allowed));
    expect(await client.findPcs(), isEmpty);
  });

  test('pedidos malformados nunca mostram a janela', () async {
    final url = Uri.http('127.0.0.1:${server.connectedServerPort}', '/pair');
    const json = {'Content-Type': 'application/json'};
    for (final (headers, body, status) in [
      (<String, String>{}, '{"name":"x","number":"1234"}', 415),
      (json, 'lixo', 400),
      (json, '[]', 400),
      (json, '{"name":"x"}', 400),
      (json, '{"name":"x","number":"<b>1</b>"}', 400),
      (json, '{"name":"${'x' * 5000}","number":"1234"}', 400),
    ]) {
      final response = await http.post(url, headers: headers, body: body);
      expect(response.statusCode, status, reason: body.substring(0, 2));
      expect(response.body, isNot(contains(server.accessCode!)));
      expect(server.pendingPairRequest, isNull);
    }
    expect(cleanDeviceName('  a\nb\u202ec '), 'a b c');
    expect(cleanDeviceName('😀' * 100).runes.length, 41);
    expect(cleanDeviceName(null), 'Sem nome');
  });

  test('o anúncio não traz o código e ignora respostas estranhas', () async {
    final body = (await http.get(
            Uri.http('127.0.0.1:${server.connectedServerPort}', '/device')))
        .body;
    expect(body, isNot(contains(server.accessCode!)));
    expect(FoundPc.tryParse(utf8.encode(body), '127.0.0.1'), isNotNull);
    for (final text in [
      'lixo',
      '{"app":"outro","id":"1","name":"x","port":80}',
      '{"app":"notas-sync","id":"1","name":"x","port":99999}',
      '{"app":"notas-sync","name":"x","port":80}',
    ]) {
      expect(FoundPc.tryParse(utf8.encode(text), 'h'), isNull, reason: text);
    }
  });

  test('sem UDP, a varredura HTTP ainda encontra', () async {
    final found = await finder.scan(
        hosts: ['127.0.0.2', '127.0.0.1'], port: server.connectedServerPort!);
    expect(found.single.name, Platform.localHostname);
  });

  test('se o endereço do PC mudar, o celular acha de novo sozinho', () async {
    await pc.create(note(1, 'do PC'));
    await SettingsService().setLastPcConnectionInfo(
        '127.0.0.1', 9, server.accessCode!, 'PC'); // endereço antigo
    await client.onAppOpened();
    expect(client.isConnected, isTrue);
    expect(client.lastSyncError, isNull);
    expect(await phone.getAll(), hasLength(1));
    expect((await SettingsService().getLastPcConnectionInfo())!['port'],
        server.connectedServerPort);
  });

  test('não se conecta sozinho a outro PC que apareça na rede', () async {
    await SettingsService()
        .setLastPcConnectionInfo('127.0.0.1', 9, 'codigo-de-outro-pc', 'PC');
    await client.onAppOpened();
    expect(client.isConnected, isFalse);
    expect(server.pendingPairRequest, isNull);
  });

  test('a sincronização automática vem ligada', () async {
    expect(await SettingsService().getAutoSyncOnSave(), isTrue);
    expect(await SettingsService().getSyncInterval(), 5);
  });
}
