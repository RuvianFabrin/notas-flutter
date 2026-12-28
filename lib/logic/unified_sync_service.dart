import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_multipart/shelf_multipart.dart';

import '../data/interfaces.dart';
import '../data/models.dart';
import '../data/repo.dart';
import '../utils/platform_utils.dart';
import '../utils/device_name.dart';
import 'conflict_copy.dart';
import 'pc_discovery.dart';
import 'settings_service.dart';
import 'network_service.dart';

class UnifiedSyncService extends ChangeNotifier implements ISyncService {
  final GtdRepository _repository;
  final SettingsService _settingsService;
  HttpServer? _httpServer;
  bool _isServerRunning = false;
  int _currentPort = 8085;

  bool _isConnected = false;
  String? _serverIp;
  bool _isSyncing = false;

  // Código exigido por este servidor
  String? _serverCode;
  // Código do servidor ao qual este aparelho está conectado
  String? _remoteCode;
  String? _lastSyncError;
  final Future<Directory> Function()? _imagesDirectory;
  late final http.Client _client = _SyncClient(this);

  UnifiedSyncService(this._repository, this._settingsService,
      {@visibleForTesting Future<Directory> Function()? imagesDirectory,
      @visibleForTesting bool? isMobile,
      @visibleForTesting PcFinder finder = const PcFinder(),
      @visibleForTesting this.pairTimeout = const Duration(seconds: 60)})
      : _imagesDirectory = imagesDirectory,
        _finder = finder,
        _isMobile = isMobile ?? PlatformUtils.isMobile();

  final bool _isMobile;
  final PcFinder _finder;
  final PcResponder _responder = PcResponder();
  final Duration pairTimeout;
  String? _serverName;
  String _description = '';

  @override
  String? get connectedServerName => _serverName;

  /// Chamado quando a sincronização muda notas deste aparelho.
  Future<void> Function()? onEntitiesChanged;

  // Só uma sincronização por vez, e no máximo uma na espera
  Future<void> _queue = Future.value();
  Future<void>? _waitingSync;

  // Depois de "Desconectar", só volta a conectar com o QR Code ou reabrindo
  bool _disconnectedByUser = false;
  Future<void>? _autoConnectInProgress;
  DateTime? _lastAutoConnectFailure;
  static const _autoConnectRetry = Duration(minutes: 1);

  @override
  String? get accessCode => _isServerRunning ? _serverCode : null;
  @override
  String? get lastSyncError => _lastSyncError;

  @override
  Future<void> renewAccessCode() async {
    _serverCode = await _settingsService.renewSyncCode();
    notifyListeners();
  }

  void _reportFailure(String message, {bool accessDenied = false}) {
    _lastSyncError = message;
    if (accessDenied) _isConnected = false;
  }

  static const _accessDeniedMessage =
      'O PC recusou o código de acesso. Conecte a ele de novo.';

  /// Só deixa passar quem enviar o código de acesso.
  Middleware get _requireCode => (inner) => (request) {
        // Livres: provar que este é o PC certo, dizer o nome e pedir conexão.
        // Nenhum deles entrega notas nem o código sem alguém permitir aqui
        const open = {'GET hello', 'GET device', 'POST pair'};
        if (open.contains('${request.method} ${request.url.path}')) {
          return inner(request);
        }
        final sent = request.headers['authorization'] ?? '';
        if (!_sameText(sent, 'Bearer $_serverCode')) {
          debugPrint('⛔ SERVIDOR: acesso recusado, código ausente ou incorreto');
          return Response.unauthorized('Código de acesso inválido');
        }
        return inner(request);
      };

  /// Compara sem revelar, pelo tempo de resposta, quantas letras acertaram.
  static bool _sameText(String a, String b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }

  /// Aceita só nomes simples, para nunca sair da pasta de imagens.
  static bool _isSafeFileName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains(RegExp(r'[/\\\x00]'));

  @override
  bool get isServerRunning => _isServerRunning;
  @override
  bool get isConnected => _isConnected;
  @override
  String? get connectedServerIp => _serverIp;
  @override
  int? get connectedServerPort => _isServerRunning ? _currentPort : null;
  @override
  bool get isSyncing => _isSyncing;

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    _intervalTimer?.cancel();
    stopServer();
    super.dispose();
  }

  @override
  void notifyListeners() {
    // Operações de rede podem terminar depois do descarte
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  Future<void> startServer() async {
    if (_isServerRunning || !PlatformUtils.isDesktop()) return;
    try {
      // Lógica aprimorada para encontrar uma porta disponível,
      // começando com a última usada, tentando 8080 como fallback,
      // e depois procurando a partir de 8085.
      _currentPort = await _findAvailablePortRobust();
      _serverCode = await _settingsService.getSyncCode();

      final router = Router()
        ..get('/hello', _handleHello)
        ..get('/device', (_) => Response.ok(_description))
        ..post('/pair', _handlePair)
        ..get('/ping', (_) {
          debugPrint('🟢 Ping recebido no servidor');
          return Response.ok('pong');
        })
        ..post('/sync', _handleSync)
        ..get('/images/list', _handleImageList)
        ..get('/images/<fileName>', _handleImageDownload)
        ..post('/images/upload', _handleImageUpload);

      _httpServer = await shelf_io.serve(
          const Pipeline().addMiddleware(_requireCode).addHandler(router.call),
          InternetAddress.anyIPv4,
          _currentPort);
      _isServerRunning = true;
      await _settingsService.setLastUsedPort(_currentPort);
      _description = FoundPc.describe(await _settingsService.getDeviceId(),
          await getDeviceName(), _currentPort);
      try {
        await _responder.start(_description, port: _finder.port);
      } catch (e) {
        // Sem a busca por nome, o QR Code continua funcionando
        debugPrint('❌ Busca pelo nome indisponível: $e');
      }
      debugPrint(
          '✅ Servidor iniciado em http://${_httpServer!.address.host}:$_currentPort');

      notifyListeners();
    } catch (e) {
      debugPrint('❌ Erro ao iniciar servidor: $e');
      _isServerRunning = false;
      notifyListeners();
    }
  }

  @override
  Future<void> stopServer() async {
    _responder.stop();
    answerPairRequest(false);
    await _httpServer?.close(force: true);
    _isServerRunning = false;
    _httpServer = null;
    debugPrint('🛑 Servidor parado.');
    notifyListeners();
  }

  PairRequest? _pendingPair;
  Completer<bool>? _pairAnswer;
  final Map<String, DateTime> _refusedAt = {};
  static const _refusalPause = Duration(seconds: 30);

  @override
  PairRequest? get pendingPairRequest =>
      (_pendingPair?.number.isEmpty ?? true) ? null : _pendingPair;

  @override
  void answerPairRequest(bool allow) {
    final answer = _pairAnswer;
    if (answer != null && !answer.isCompleted) answer.complete(allow);
  }

  /// Segura o pedido até alguém permitir ou recusar neste PC. Só então, e só
  /// se permitido, a resposta leva o código de acesso.
  Future<Response> _handlePair(Request request) async {
    // Exigir JSON impede que uma página da web aberta no PC faça o pedido
    if (request.mimeType != 'application/json') {
      return Response(415, body: 'Pedido inválido.');
    }
    final info =
        request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
    final ip = info?.remoteAddress.address ?? '';
    final refused = _refusedAt[ip];
    if (_pendingPair != null ||
        (refused != null &&
            DateTime.now().difference(refused) < _refusalPause)) {
      return Response(429, body: 'Tente de novo em instantes.');
    }

    // Reserva a vez antes de ler o corpo, para dois pedidos não se cruzarem
    final answer = _pairAnswer = Completer<bool>();
    _pendingPair = PairRequest('', '');
    try {
      final PairRequest pending;
      try {
        final bytes = <int>[];
        await for (final chunk
            in request.read().timeout(const Duration(seconds: 5))) {
          bytes.addAll(chunk);
          if (bytes.length > 1024) throw const FormatException();
        }
        final data = jsonDecode(utf8.decode(bytes)) as Map;
        final number = data['number'];
        if (number is! String || !RegExp(r'^\d{4}$').hasMatch(number)) {
          throw const FormatException();
        }
        pending = PairRequest(cleanDeviceName(data['name']), number);
      } catch (_) {
        return Response.badRequest(body: 'Pedido inválido.');
      }

      _pendingPair = pending;
      notifyListeners();
      final bool allowed;
      try {
        allowed = await answer.future.timeout(pairTimeout);
      } on TimeoutException {
        return Response(408, body: 'Ninguém respondeu.');
      }
      if (!allowed) {
        _refusedAt[ip] = DateTime.now();
        return Response.forbidden('Conexão recusada.');
      }
      // Para o celular achar este PC sozinho nas próximas vezes
      await _settingsService.setAutoStartServer(true);
      return Response.ok(jsonEncode({'code': _serverCode}),
          headers: {'Content-Type': 'application/json'});
    } finally {
      _pendingPair = null;
      _pairAnswer = null;
      notifyListeners();
    }
  }

  @override
  Future<List<FoundPc>> findPcs() async {
    final found = await _finder.find();
    return found.isNotEmpty ? found : await _finder.scan();
  }

  http.Client? _pairClient;

  @override
  void cancelPairing() {
    _pairClient?.close();
    _pairClient = null;
  }

  @override
  Future<PairResult> requestPairing(FoundPc pc, String number) async {
    cancelPairing();
    final client = _pairClient = http.Client();
    try {
      final response = await client
          .post(Uri.http('${pc.host}:${pc.port}', '/pair'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'name': await getDeviceName(), 'number': number}))
          .timeout(pairTimeout + const Duration(seconds: 10));
      if (_pairClient != client) return PairResult.cancelled;
      switch (response.statusCode) {
        case 200:
          final code = jsonDecode(response.body)['code'] as String;
          if (!await connect(pc.host, pc.port, code, name: pc.name)) {
            return PairResult.failed;
          }
          unawaited(autoSync());
          return PairResult.allowed;
        case 403:
          return PairResult.denied;
        case 408:
          return PairResult.noAnswer;
        case 429:
          return PairResult.busy;
        default:
          return PairResult.failed;
      }
    } catch (e) {
      if (_pairClient != client) return PairResult.cancelled;
      debugPrint('❌ Pedido de conexão falhou: $e');
      return PairResult.failed;
    } finally {
      client.close();
      if (_pairClient == client) _pairClient = null;
    }
  }

  /// Prova que este PC conhece o código, sem mostrá-lo.
  Response _handleHello(Request request) {
    final nonce = request.url.queryParameters['nonce'] ?? '';
    if (nonce.length < 16 || nonce.length > 64) {
      return Response.badRequest(body: 'Pedido inválido.');
    }
    return Response.ok(_proof(_serverCode!, nonce));
  }

  static String _proof(String code, String nonce) =>
      Hmac(sha256, utf8.encode(code))
          .convert(utf8.encode('notas-sync:$nonce'))
          .toString();

  /// Confere se o PC está na rede e é mesmo o dono do código. Em outra rede, o
  /// mesmo IP pode ser de um estranho, que não deve receber o código.
  Future<bool> _verifyServer(String ip, int port, String code) async {
    final random = Random.secure();
    final nonce =
        base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
    try {
      final response = await http
          .get(Uri.http('$ip:$port', '/hello', {'nonce': nonce}))
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) {
        _reportFailure('O endereço $ip:$port não respondeu como o app Notas.');
        return false;
      }
      if (!_sameText(response.body, _proof(code, nonce))) {
        _reportFailure(_accessDeniedMessage);
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('❌ PC não encontrado: $e');
      _reportFailure('O PC ($ip:$port) não está disponível nesta rede.');
      return false;
    }
  }

  @override
  Future<bool> connect(String ip, int port, String code,
      {String? name}) async {
    _lastSyncError = null;
    _isConnected = false;
    if (await _verifyServer(ip, port, code)) {
      _isConnected = true;
      _disconnectedByUser = false;
      _lastAutoConnectFailure = null;
      _serverIp = ip;
      _currentPort = port;
      _remoteCode = code;
      _serverName = name;
      await _settingsService.setLastPcConnectionInfo(ip, port, code, name);
      debugPrint('✅ Conectado ao servidor: $ip:$port');
    }
    notifyListeners();
    return _isConnected;
  }

  @override
  Future<void> tryAutoConnect() {
    return _autoConnectInProgress ??=
        _autoConnect().whenComplete(() => _autoConnectInProgress = null);
  }

  Future<void> _autoConnect() async {
    if (!_isMobile || _isConnected || _disconnectedByUser) return;
    if (!await getAutoConnectOnConnect()) return;
    final last = await _settingsService.getLastPcConnectionInfo();
    if (last == null) return;
    final String code = last['code'];
    if (await connect(last['ip'], last['port'], code, name: last['name'])) {
      return;
    }

    // O roteador pode ter dado outro IP ao PC: procura quem prova ter o código
    final error = _lastSyncError;
    for (final pc in await _finder.find()) {
      if (_disconnectedByUser) return;
      if (await connect(pc.host, pc.port, code, name: pc.name)) return;
    }
    _lastSyncError = error;
    _lastAutoConnectFailure = DateTime.now();
    notifyListeners();
  }

  @override
  Future<void> autoSync() async {
    if (!_isMobile || !await getAutoSyncOnSave()) return;
    if (!_isConnected) {
      // Fora de casa, não procura o PC a cada salvamento
      final failure = _lastAutoConnectFailure;
      if (failure != null &&
          DateTime.now().difference(failure) < _autoConnectRetry) {
        return;
      }
      await tryAutoConnect();
    }
    if (_isConnected) await performSync();
  }

  @override
  Future<void> onAppOpened() async {
    if (!_isMobile) return;
    _isAppVisible = true;
    _lastAutoConnectFailure = null;
    await _restartIntervalTimer();
    await tryAutoConnect();
    await autoSync();
    await _syncIfDue();
  }

  @override
  void onAppHidden() {
    _isAppVisible = false;
    _intervalTimer?.cancel();
    _intervalTimer = null;
  }

  bool _isAppVisible = false;
  Timer? _intervalTimer;
  DateTime? _lastSuccessfulSync;

  Future<void> _restartIntervalTimer() async {
    final minutes = await getSyncInterval();
    _intervalTimer?.cancel();
    _intervalTimer = null;
    // O app pode ter saído da tela enquanto a configuração era lida
    if (!_isMobile || !_isAppVisible || _isDisposed || minutes <= 0) return;
    _intervalTimer =
        Timer.periodic(Duration(minutes: minutes), (_) => _syncByInterval());
  }

  /// Ao abrir, sincroniza se o intervalo já passou com o app fechado.
  Future<void> _syncIfDue() async {
    final minutes = await getSyncInterval();
    if (minutes <= 0) return;
    final last = _lastSuccessfulSync;
    if (last != null &&
        DateTime.now().difference(last) < Duration(minutes: minutes)) {
      return;
    }
    if (_isConnected) await performSync();
  }

  Future<void> _syncByInterval() async {
    await tryAutoConnect();
    if (_isConnected) await performSync();
  }

  @override
  Future<int> getSyncInterval() => _settingsService.getSyncInterval();

  @override
  Future<void> setSyncInterval(int minutes) async {
    await _settingsService.setSyncInterval(minutes);
    await _restartIntervalTimer();
    notifyListeners();
  }

  /// Tenta iniciar o servidor automaticamente se for desktop e a configuração estiver ativada
  Future<void> tryAutoStartServer() async {
    debugPrint('🔍 tryAutoStartServer: Verificando plataforma...');
    debugPrint(
        '🔍 tryAutoStartServer: PlatformUtils.isDesktop() = ${PlatformUtils.isDesktop()}');

    if (PlatformUtils.isDesktop()) {
      debugPrint(
          '💻 tryAutoStartServer: Desktop detectado, verificando configuração...');

      final autoStart = await _settingsService.getAutoStartServer();
      debugPrint(
          '🔍 tryAutoStartServer: AutoStart = $autoStart, ServerRunning = $_isServerRunning');

      if (autoStart && !_isServerRunning) {
        debugPrint(
            '🚀 tryAutoStartServer: Iniciando servidor automaticamente...');
        try {
          await startServer();
          if (_isServerRunning) {
            debugPrint(
                '✅ tryAutoStartServer: Servidor iniciado automaticamente com sucesso na porta $_currentPort!');
          } else {
            debugPrint(
                '❌ tryAutoStartServer: Falha ao iniciar servidor automaticamente');
          }
        } catch (e) {
          debugPrint('❌ tryAutoStartServer: Erro ao iniciar servidor: $e');
        }
      } else if (!autoStart) {
        debugPrint(
            '🔴 tryAutoStartServer: Início automático do servidor está desabilitado');
      } else if (_isServerRunning) {
        debugPrint(
            '🟡 tryAutoStartServer: Servidor já está rodando na porta $_currentPort');
      }
    } else {
      debugPrint('📱 tryAutoStartServer: Não é desktop, ignorando auto-start');
    }
  }

  @override
  Future<void> disconnect() async {
    _disconnectedByUser = true;
    _isConnected = false;
    _serverIp = null;
    _remoteCode = null;
    _lastSyncError = null;
    notifyListeners();
  }

  @override
  Future<void> performSync() {
    // Pedidos feitos durante uma sincronização viram uma só, logo depois,
    // para levar também o que foi salvo nesse meio-tempo
    return _waitingSync ??= _enqueue(() async {
      await _syncEntities();
      await _syncImages();
      if (_lastSyncError == null) _lastSuccessfulSync = DateTime.now();
    }, onStart: () => _waitingSync = null);
  }

  // NOVO: Método para enviar dados locais para o servidor/cliente
  Future<void> sendDataToRemote() => _enqueue(() async {
        await _sendEntitiesOnly();
        await _uploadImagesOnly();
      });

  // NOVO: Método para receber dados do servidor/cliente
  Future<void> receiveDataFromRemote() => _enqueue(() async {
        await _receiveEntitiesOnly();
        await _downloadImagesOnly();
      });

  Future<void> _enqueue(Future<void> Function() action,
      {VoidCallback? onStart}) {
    return _queue = _queue.then((_) async {
      onStart?.call();
      if (!_isConnected) return;

      _isSyncing = true;
      _lastSyncError = null;
      notifyListeners();
      try {
        // O PC pode ter saído da rede desde a última vez
        if (await _verifyServer(_serverIp!, _currentPort, _remoteCode!)) {
          await action();
        } else {
          _isConnected = false;
          _lastAutoConnectFailure = DateTime.now();
        }
      } catch (e) {
        debugPrint('❌ Erro geral na sincronização: $e');
        _lastSyncError ??= 'Erro ao sincronizar.';
      } finally {
        _isSyncing = false;
        notifyListeners();
      }
    });
  }

  Future<void> _mergeReceived(List<Entity> received,
      {Map<int, int>? remoteBases, Map<int, int> sent = const {}}) async {
    if (await _repository.mergeWith(received, mergeEntities,
        remoteBases: remoteBases, sent: sent)) {
      await onEntitiesChanged?.call();
    }
  }

  static Map<int, int> _versionsOf(List<Entity> entities) =>
      {for (final entity in entities) entity.id: entity.lastUpdatedAt};

  Future<String> _syncPayload(List<Entity> entities) async {
    final bases = await _repository.getSyncBases();
    return jsonEncode({
      'entities': entities.map((e) => e.toMap()).toList(),
      'bases': bases.map((id, version) => MapEntry('$id', version)),
    });
  }

  // NOVO: Método para APENAS ENVIAR entidades locais
  Future<void> _sendEntitiesOnly() async {
    try {
      debugPrint('📤 ENVIANDO entidades locais...');
      final localEntities = await _repository.getAll();
      debugPrint('📊 Entidades locais encontradas: ${localEntities.length}');

      for (var entity in localEntities) {
        debugPrint(
            '📝 Entidade: ID=${entity.id}, Tipo=${entity.type}, Título=${entity.title}');
      }

      final response = await _client.post(
            Uri.parse('http://$_serverIp:$_currentPort/sync'),
            headers: {'Content-Type': 'application/json'},
            body: await _syncPayload(localEntities),
          )
          .timeout(const Duration(seconds: 60));

      debugPrint('📡 Resposta do servidor: ${response.statusCode}');
      if (response.statusCode == 200) {
        // O que o PC aceitou passa a ser a versão em comum
        final sent = _versionsOf(localEntities);
        final accepted = _versionsOf(
            (jsonDecode(response.body)['entities'] as List)
                .map((data) => Entity.fromMap(data as Map<String, dynamic>))
                .toList())
          ..removeWhere((id, version) => sent[id] != version);
        await _repository.saveSyncBases(accepted);
        debugPrint('✅ Entidades enviadas com sucesso!');
      } else {
        debugPrint(
            '❌ Erro no envio de entidades: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO no envio de entidades: $e');
      _lastSyncError ??= 'Erro ao sincronizar as notas.';
    }
  }

  // NOVO: Método para APENAS RECEBER entidades remotas
  Future<void> _receiveEntitiesOnly() async {
    try {
      debugPrint('📥 SOLICITANDO entidades do servidor...');

      // Envia entidades vazias para apenas receber as do servidor
      final response = await _client.post(
            Uri.parse('http://$_serverIp:$_currentPort/sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'entities': []}), // Envia lista vazia
          )
          .timeout(const Duration(seconds: 60));

      debugPrint('📡 Resposta do servidor: ${response.statusCode}');
      if (response.statusCode == 200) {
        final serverData = jsonDecode(response.body);
        final serverEntities = (serverData['entities'] as List)
            .map((data) => Entity.fromMap(data as Map<String, dynamic>))
            .toList();

        debugPrint(
            '📊 Entidades recebidas do servidor: ${serverEntities.length}');
        for (var entity in serverEntities) {
          debugPrint(
              '📝 Entidade recebida: ID=${entity.id}, Tipo=${entity.type}, Título=${entity.title}');
        }

        // Mescla com as locais para não perder dados
        await _mergeReceived(serverEntities);
        debugPrint('✅ Entidades recebidas e mescladas com sucesso!');
      } else {
        debugPrint(
            '❌ Erro ao receber entidades: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO no recebimento de entidades: $e');
      _lastSyncError ??= 'Erro ao sincronizar as notas.';
    }
  }

  // NOVO: Método para APENAS ENVIAR imagens locais
  Future<void> _uploadImagesOnly() async {
    try {
      debugPrint('📤 ENVIANDO imagens locais...');
      final imagesDir = await _getImagesDirectory();

      if (!await imagesDir.exists()) {
        debugPrint('📁 Diretório de imagens não existe');
        return;
      }

      final localImages = (await imagesDir.list().toList())
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toSet();
      debugPrint(
          '🔍 Imagens locais encontradas: ${localImages.length} - $localImages');

      // Upload de todas as imagens locais
      for (var fileName in localImages) {
        try {
          debugPrint('📤 Enviando imagem: $fileName');
          final file = File(p.join(imagesDir.path, fileName));
          if (await file.exists()) {
            var request = http.MultipartRequest('POST',
                Uri.parse('http://$_serverIp:$_currentPort/images/upload'));
            request.files.add(await http.MultipartFile.fromPath(
                'image', file.path,
                filename: fileName));
            final response = await _client.send(request);
            debugPrint('📤 Upload de $fileName: ${response.statusCode}');
          } else {
            debugPrint('❌ Arquivo não encontrado: $fileName');
          }
        } catch (e) {
          debugPrint('❌ Erro no upload de $fileName: $e');
        }
      }
      debugPrint('✅ Envio de imagens concluído!');
    } catch (e) {
      debugPrint('❌ ERRO geral no envio de imagens: $e');
    }
  }

  // NOVO: Método para APENAS BAIXAR imagens remotas
  Future<void> _downloadImagesOnly() async {
    try {
      debugPrint('📥 BAIXANDO imagens do servidor...');
      final imagesDir = await _getImagesDirectory();

      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
        debugPrint('📁 Diretório de imagens criado');
      }

      final response = await _client.get(Uri.parse('http://$_serverIp:$_currentPort/images/list'));
      if (response.statusCode != 200) {
        debugPrint(
            '❌ Erro ao obter lista de imagens do servidor: ${response.statusCode}');
        return;
      }

      final serverImages = Set<String>.from(jsonDecode(response.body));
      debugPrint(
          '🔍 Imagens do servidor encontradas: ${serverImages.length} - $serverImages');

      // Download de todas as imagens do servidor
      for (var fileName in serverImages) {
        try {
          debugPrint('📥 Baixando imagem: $fileName');
          final url = 'http://$_serverIp:$_currentPort/images/$fileName';
          debugPrint('📡 URL de download: $url');
          final res = await _client.get(Uri.parse(url));
          debugPrint(
              '📡 Response status: ${res.statusCode}, Content-Length: ${res.contentLength}');
          if (res.statusCode == 200) {
            final file = File(p.join(imagesDir.path, fileName));
            debugPrint('💾 Salvando em: ${file.path}');
            await file.writeAsBytes(res.bodyBytes);
            final fileExists = await file.exists();
            final fileSize = fileExists ? await file.length() : 0;
            debugPrint(
                '📥 Download de $fileName: sucesso - Arquivo existe: $fileExists, Tamanho: $fileSize bytes');
          } else {
            debugPrint(
                '❌ Erro no download de $fileName: ${res.statusCode} - ${res.body}');
          }
        } catch (e) {
          debugPrint('❌ Erro no download de $fileName: $e');
        }
      }
      debugPrint('✅ Download de imagens concluído!');
    } catch (e) {
      debugPrint('❌ ERRO geral no download de imagens: $e');
    }
  }

  Future<void> _syncEntities() async {
    try {
      debugPrint('🔄 INICIANDO sincronização de entidades...');
      final localEntities = await _repository.getAll();
      debugPrint('📊 Entidades locais: ${localEntities.length}');

      for (var entity in localEntities) {
        debugPrint(
            '📝 Local: ID=${entity.id}, Tipo=${entity.type}, Título=${entity.title}, LastUpdate=${entity.lastUpdatedAt}');
      }

      debugPrint('📡 Enviando para: http://$_serverIp:$_currentPort/sync');
      final response = await _client.post(
            Uri.parse('http://$_serverIp:$_currentPort/sync'),
            headers: {'Content-Type': 'application/json'},
            body: await _syncPayload(localEntities),
          )
          .timeout(const Duration(seconds: 60));

      debugPrint('📡 Resposta do servidor: ${response.statusCode}');
      if (response.statusCode == 200) {
        final serverData = jsonDecode(response.body);
        final serverEntities = (serverData['entities'] as List)
            .map((data) => Entity.fromMap(data as Map<String, dynamic>))
            .toList();

        debugPrint('📊 Entidades do servidor: ${serverEntities.length}');
        for (var entity in serverEntities) {
          debugPrint(
              '📝 Servidor: ID=${entity.id}, Tipo=${entity.type}, Título=${entity.title}, LastUpdate=${entity.lastUpdatedAt}');
        }

        await _mergeReceived(serverEntities,
            sent: _versionsOf(localEntities));
        debugPrint('✅ Entidades sincronizadas com sucesso.');
      } else {
        debugPrint(
            '❌ Erro na resposta do servidor: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO na sincronização de entidades: $e');
      _lastSyncError ??= 'Erro ao sincronizar as notas.';
    }
  }

  Future<void> _syncImages() async {
    try {
      final imagesDir = await _getImagesDirectory();

      // Verifica se o diretório existe
      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
      }

      final localImages = (await imagesDir.list().toList())
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toSet();
      debugPrint(
          '🔍 Imagens locais encontradas: ${localImages.length} - $localImages');

      final response = await _client.get(Uri.parse('http://$_serverIp:$_currentPort/images/list'));
      if (response.statusCode != 200) {
        debugPrint(
            '❌ Erro ao obter lista de imagens do servidor: ${response.statusCode}');
        return;
      }

      final serverImages = Set<String>.from(jsonDecode(response.body));
      debugPrint(
          '🔍 Imagens do servidor encontradas: ${serverImages.length} - $serverImages');

      final toUpload = localImages.difference(serverImages);
      final toDownload = serverImages.difference(localImages);

      debugPrint('📤 Imagens para enviar: ${toUpload.length} - $toUpload');
      debugPrint('📥 Imagens para baixar: ${toDownload.length} - $toDownload');

      // Upload de imagens locais que não estão no servidor
      for (var fileName in toUpload) {
        try {
          final file = File(p.join(imagesDir.path, fileName));
          if (await file.exists()) {
            var request = http.MultipartRequest('POST',
                Uri.parse('http://$_serverIp:$_currentPort/images/upload'));
            request.files.add(await http.MultipartFile.fromPath(
                'image', file.path,
                filename: fileName));
            final response = await _client.send(request);
            debugPrint('📤 Upload de $fileName: ${response.statusCode}');
          }
        } catch (e) {
          debugPrint('❌ Erro no upload de $fileName: $e');
        }
      }

      // Download de imagens do servidor que não estão localmente
      for (var fileName in toDownload) {
        try {
          final res = await _client.get(
              Uri.parse('http://$_serverIp:$_currentPort/images/$fileName'));
          if (res.statusCode == 200) {
            final file = File(p.join(imagesDir.path, fileName));
            await file.writeAsBytes(res.bodyBytes);
            debugPrint('📥 Download de $fileName: sucesso');
          } else {
            debugPrint('❌ Erro no download de $fileName: ${res.statusCode}');
          }
        } catch (e) {
          debugPrint('❌ Erro no download de $fileName: $e');
        }
      }
      debugPrint(
          '✅ Sincronização de imagens concluída: ${toUpload.length} enviadas, ${toDownload.length} recebidas.');
    } catch (e) {
      debugPrint('❌ Erro geral na sincronização de imagens: $e');
    }
  }

  Future<Response> _handleSync(Request request) async {
    final payload = await request.readAsString();
    final clientData = jsonDecode(payload);
    final clientEntities = (clientData['entities'] as List)
        .map((data) => Entity.fromMap(data as Map<String, dynamic>))
        .toList();

    final bases = (clientData['bases'] as Map<String, dynamic>? ?? {})
        .map((id, version) => MapEntry(int.parse(id), version as int));
    await _mergeReceived(clientEntities, remoteBases: bases);

    final finalEntities = await _repository.getAll();

    return Response.ok(
      jsonEncode({'entities': finalEntities.map((e) => e.toMap()).toList()}),
      headers: {'Content-Type': 'application/json'},
    );
  }

  /// Se os dois lados mudaram o texto desde a versão em comum, guarda como
  /// cópia a versão que vai perder para a mais recente.
  void _keepConflict(
      Entity server, Entity client, int? base, Map<int, Entity> result) {
    // Sem versão em comum conhecida, não dá para saber se houve conflito
    if (base == null) return;
    if (server.lastUpdatedAt <= base || client.lastUpdatedAt <= base) return;
    if (hasSameContent(server, client)) return;

    final loser =
        client.lastUpdatedAt > server.lastUpdatedAt ? server : client;
    // Uma exclusão que perdeu para uma edição não tem texto novo a guardar
    if (loser.isDeleted) return;
    final copy = conflictCopyOf(loser);
    result.putIfAbsent(copy.id, () => copy);
  }

  @visibleForTesting
  List<Entity> mergeEntities(List<Entity> server, List<Entity> client,
      [Map<int, int> bases = const {}]) {
    debugPrint(
        '🔄 MERGE: Entidades servidor: ${server.length}, cliente: ${client.length}');
    final map = <int, Entity>{};

    // Adiciona todas as entidades do servidor
    for (var entity in server) {
      map[entity.id] = entity;
      debugPrint(
          '📝 MERGE: Servidor - ID=${entity.id}, Status=${entity.status.name}, Deleted=${entity.isDeleted}, LastUpdate=${entity.lastUpdatedAt}');
    }

    // Mescla com entidades do cliente, priorizando a mais recente
    for (var entity in client) {
      debugPrint(
          '📝 MERGE: Cliente - ID=${entity.id}, Status=${entity.status.name}, Deleted=${entity.isDeleted}, LastUpdate=${entity.lastUpdatedAt}');

      if (!map.containsKey(entity.id)) {
        // Entidade nova do cliente
        map[entity.id] = entity;
        debugPrint('✅ MERGE: Nova entidade do cliente: ${entity.id}');
      } else {
        final serverEntity = map[entity.id]!;
        _keepConflict(serverEntity, entity, bases[entity.id], map);
        if (entity.lastUpdatedAt > serverEntity.lastUpdatedAt) {
          // Entidade do cliente é mais recente
          map[entity.id] = entity;
          debugPrint('🔄 MERGE: Cliente mais recente para ID=${entity.id}');
        } else if (entity.lastUpdatedAt == serverEntity.lastUpdatedAt) {
          // Timestamps iguais - prioriza entidade deletada
          if (entity.isDeleted && !serverEntity.isDeleted) {
            map[entity.id] = entity;
            debugPrint('🗑️ MERGE: Priorizando exclusão para ID=${entity.id}');
          } else if (!entity.isDeleted && serverEntity.isDeleted) {
            // Servidor já tem deletado, mantém
            debugPrint(
                '🗑️ MERGE: Mantendo exclusão no servidor para ID=${entity.id}');
          }
        } else {
          debugPrint('📅 MERGE: Servidor mais recente para ID=${entity.id}');
        }
      }
    }

    final result = map.values.toList();
    debugPrint('✅ MERGE: Resultado final: ${result.length} entidades');
    return result;
  }

  Future<Response> _handleImageList(Request request) async {
    final imagesDir = await _getImagesDirectory();
    if (!await imagesDir.exists()) {
      return Response.ok(jsonEncode([]),
          headers: {'Content-Type': 'application/json'});
    }
    final imageFiles = await imagesDir
        .list()
        .where((item) => item is File)
        .map((item) => p.basename(item.path))
        .toList();
    return Response.ok(jsonEncode(imageFiles),
        headers: {'Content-Type': 'application/json'});
  }

  Future<Response> _handleImageDownload(
      Request request, String fileName) async {
    fileName = Uri.decodeComponent(fileName);
    if (!_isSafeFileName(fileName)) {
      return Response.badRequest(body: 'Nome de arquivo inválido.');
    }
    debugPrint('📡 SERVIDOR: Requisição de download para: $fileName');
    final imagesDir = await _getImagesDirectory();
    final file = File(p.join(imagesDir.path, fileName));
    debugPrint('📁 SERVIDOR: Procurando arquivo em: ${file.path}');
    if (await file.exists()) {
      final fileSize = await file.length();
      debugPrint('✅ SERVIDOR: Arquivo encontrado - Tamanho: $fileSize bytes');
      return Response.ok(file.readAsBytesSync(),
          headers: {'Content-Type': 'application/octet-stream'});
    }
    debugPrint('❌ SERVIDOR: Imagem não encontrada: $fileName');
    return Response.notFound('Imagem não encontrada');
  }

  Future<Response> _handleImageUpload(Request request) async {
    if (request.multipart() case final multipart?) {
      final imagesDir = await _getImagesDirectory();
      try {
        await for (final part in multipart.parts) {
          final contentDisposition = part.headers['content-disposition'];
          if (contentDisposition == null) continue;

          final filename = RegExp(r'filename="([^"]*)"')
              .firstMatch(contentDisposition)
              ?.group(1);

          if (filename != null) {
            if (!_isSafeFileName(filename)) {
              return Response.badRequest(body: 'Nome de arquivo inválido.');
            }
            final file = File(p.join(imagesDir.path, filename));
            await part.pipe(file.openWrite());
          }
        }
        return Response.ok('Upload completo');
      } catch (e) {
        debugPrint('❌ Erro no upload de imagem: $e');
        return Response.internalServerError(body: 'Erro ao processar upload.');
      }
    } else {
      return Response.badRequest(
          body: 'Pedido inválido: esperado multipart/form-data.');
    }
  }

  Future<Directory> _getImagesDirectory() async {
    if (_imagesDirectory != null) return _imagesDirectory();
    final docDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(p.join(docDir.path, 'gtd_images'));
    debugPrint('📁 Diretório base de documentos: ${docDir.path}');
    debugPrint('📁 Diretório de imagens: ${imagesDir.path}');
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
      debugPrint('📁 Diretório de imagens criado: ${imagesDir.path}');
    } else {
      debugPrint('📁 Diretório de imagens já existe: ${imagesDir.path}');
    }
    return imagesDir;
  }

  Future<int> _findAvailablePort(int startPort) async {
    int port = startPort;
    while (true) {
      try {
        final server =
            await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
        await server.close();
        return port;
      } catch (e) {
        port++;
        if (port > 65535) {
          throw 'Nenhuma porta disponível encontrada.';
        }
      }
    }
  }

  /// Lógica robusta para encontrar uma porta disponível.
  /// Tenta a última porta usada, depois 8080, e então busca a partir de 8085.
  Future<int> _findAvailablePortRobust() async {
    // 1. Tenta a última porta usada salva nas configurações
    final lastUsedPort = await _settingsService.getLastUsedPort();
    if (await _isPortAvailable(lastUsedPort)) {
      debugPrint('🔌 Usando a última porta salva: $lastUsedPort');
      return lastUsedPort;
    }
    debugPrint('⚠️ A última porta usada ($lastUsedPort) não está disponível.');

    // 2. Tenta a porta 8080 como um fallback comum
    const fallbackPort = 8080;
    if (await _isPortAvailable(fallbackPort)) {
      debugPrint('🔌 Usando a porta de fallback: $fallbackPort');
      return fallbackPort;
    }
    debugPrint(
        '⚠️ A porta de fallback ($fallbackPort) também não está disponível.');

    // 3. Procura por uma porta livre a partir de 8085
    debugPrint('🔍 Procurando por uma porta livre a partir de 8085...');
    return await _findAvailablePort(8085);
  }

  /// Verifica se uma porta específica está disponível.
  Future<bool> _isPortAvailable(int port) async {
    try {
      final server =
          await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      await server.close();
      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<bool> getAutoConnectOnConnect() {
    return _settingsService.getAutoConnectToLastPc();
  }

  @override
  Future<void> setAutoConnectOnConnect(bool value) async {
    await _settingsService.setAutoConnectToLastPc(value);
    notifyListeners();
  }

  @override
  Future<bool> getAutoSyncOnSave() {
    return _settingsService.getAutoSyncOnSave();
  }

  @override
  Future<void> setAutoSyncOnSave(bool value) async {
    await _settingsService.setAutoSyncOnSave(value);
    notifyListeners();
  }
}

/// Envia o código de acesso em cada pedido e registra as falhas, para que o
/// app não diga que sincronizou quando não conseguiu.
class _SyncClient extends http.BaseClient {
  _SyncClient(this._service);

  final UnifiedSyncService _service;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers['Authorization'] = 'Bearer ${_service._remoteCode}';
    try {
      final response =
          await _inner.send(request).timeout(const Duration(seconds: 55));
      if (response.statusCode == 401) {
        _service._reportFailure(UnifiedSyncService._accessDeniedMessage,
            accessDenied: true);
      } else if (response.statusCode != 200) {
        _service._reportFailure(
            'O PC respondeu com erro ${response.statusCode}.');
      }
      return response;
    } catch (e) {
      _service._reportFailure('A conexão com o PC falhou.');
      rethrow;
    }
  }
}
