import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

  UnifiedSyncService(this._repository, this._settingsService);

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

  @override
  void dispose() {
    stopServer();
    super.dispose();
  }

  @override
  Future<void> startServer() async {
    if (_isServerRunning || !PlatformUtils.isDesktop()) return;
    try {
      // Lógica aprimorada para encontrar uma porta disponível,
      // começando com a última usada, tentando 8080 como fallback,
      // e depois procurando a partir de 8085.
      _currentPort = await _findAvailablePortRobust();

      final router = Router()
        ..get('/ping', (_) {
          debugPrint('🟢 Ping recebido no servidor');
          return Response.ok('pong');
        })
        ..post('/sync', _handleSync)
        ..get('/images/list', _handleImageList)
        ..get('/images/<fileName>', _handleImageDownload)
        ..post('/images/upload', _handleImageUpload);

      _httpServer =
          await shelf_io.serve(router, InternetAddress.anyIPv4, _currentPort);
      _isServerRunning = true;
      await _settingsService.setLastUsedPort(_currentPort);
      debugPrint(
          '✅ Servidor iniciado em http://${_httpServer!.address.host}:$_currentPort');

      // Teste se o servidor responde localmente
      try {
        final testResponse =
            await http.get(Uri.parse('http://localhost:$_currentPort/ping'));
        debugPrint(
            '🧪 Teste local do servidor: ${testResponse.statusCode} - ${testResponse.body}');
      } catch (e) {
        debugPrint('❌ Erro no teste local: $e');
      }

      notifyListeners();
    } catch (e) {
      debugPrint('❌ Erro ao iniciar servidor: $e');
      _isServerRunning = false;
      notifyListeners();
    }
  }

  @override
  Future<void> stopServer() async {
    await _httpServer?.close(force: true);
    _isServerRunning = false;
    _httpServer = null;
    debugPrint('🛑 Servidor parado.');
    notifyListeners();
  }

  @override
  Future<bool> connect(String ip, int port) async {
    try {
      debugPrint('🔍 Tentando conectar em: http://$ip:$port/ping');
      final response = await http
          .get(Uri.parse('http://$ip:$port/ping'))
          .timeout(const Duration(seconds: 5));
      debugPrint(
          '🔍 Resposta do servidor: ${response.statusCode} - ${response.body}');
      if (response.statusCode == 200) {
        _isConnected = true;
        _serverIp = ip;
        _currentPort = port;
        await _settingsService.setLastPcConnectionInfo(ip, port);
        notifyListeners();
        debugPrint('✅ Conectado ao servidor: $ip:$port');
        return true;
      }
    } catch (e) {
      debugPrint('❌ Falha na conexão: $e');
    }
    _isConnected = false;
    notifyListeners();
    return false;
  }

  @override
  Future<void> tryAutoConnect() async {
    if (PlatformUtils.isMobile() && await getAutoConnectOnConnect()) {
      final lastConnection = await _settingsService.getLastPcConnectionInfo();
      if (lastConnection != null &&
          lastConnection['ip'] != null &&
          lastConnection['port'] != null) {
        await connect(lastConnection['ip']!, lastConnection['port']!);
      }
    }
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
    _isConnected = false;
    _serverIp = null;
    notifyListeners();
  }

  @override
  Future<void> performSync() async {
    if (!_isConnected || _isSyncing) return;

    _isSyncing = true;
    notifyListeners();

    try {
      await _syncEntities();
      await _syncImages();
      debugPrint('✅ Sincronização concluída!');
    } catch (e) {
      debugPrint('❌ Erro geral na sincronização: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  // NOVO: Método para enviar dados locais para o servidor/cliente
  Future<void> sendDataToRemote() async {
    if (!_isConnected || _isSyncing) return;

    _isSyncing = true;
    notifyListeners();

    try {
      debugPrint(
          '📤 INICIANDO ENVIO de dados locais para o dispositivo remoto...');
      await _sendEntitiesOnly();
      await _uploadImagesOnly();
      debugPrint('✅ ENVIO CONCLUÍDO com sucesso!');
    } catch (e) {
      debugPrint('❌ ERRO NO ENVIO: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  // NOVO: Método para receber dados do servidor/cliente
  Future<void> receiveDataFromRemote() async {
    if (!_isConnected || _isSyncing) return;

    _isSyncing = true;
    notifyListeners();

    try {
      debugPrint('📥 INICIANDO RECEBIMENTO de dados do dispositivo remoto...');
      await _receiveEntitiesOnly();
      await _downloadImagesOnly();
      debugPrint('✅ RECEBIMENTO CONCLUÍDO com sucesso!');
    } catch (e) {
      debugPrint('❌ ERRO NO RECEBIMENTO: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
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

      final response = await http
          .post(
            Uri.parse('http://$_serverIp:$_currentPort/sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(
                {'entities': localEntities.map((e) => e.toMap()).toList()}),
          )
          .timeout(const Duration(seconds: 60));

      debugPrint('📡 Resposta do servidor: ${response.statusCode}');
      if (response.statusCode == 200) {
        debugPrint('✅ Entidades enviadas com sucesso!');
      } else {
        debugPrint(
            '❌ Erro no envio de entidades: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO no envio de entidades: $e');
    }
  }

  // NOVO: Método para APENAS RECEBER entidades remotas
  Future<void> _receiveEntitiesOnly() async {
    try {
      debugPrint('📥 SOLICITANDO entidades do servidor...');

      // Envia entidades vazias para apenas receber as do servidor
      final response = await http
          .post(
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
        final localEntities = await _repository.getAll();
        final finalEntities = mergeEntities(localEntities, serverEntities);

        await _repository.clearAndInsert(finalEntities);
        debugPrint('✅ Entidades recebidas e mescladas com sucesso!');
      } else {
        debugPrint(
            '❌ Erro ao receber entidades: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO no recebimento de entidades: $e');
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
            final response = await request.send();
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

      final response = await http
          .get(Uri.parse('http://$_serverIp:$_currentPort/images/list'));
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
          final res = await http.get(Uri.parse(url));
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
      final response = await http
          .post(
            Uri.parse('http://$_serverIp:$_currentPort/sync'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(
                {'entities': localEntities.map((e) => e.toMap()).toList()}),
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

        final finalEntities = mergeEntities(localEntities, serverEntities);
        debugPrint('📊 Entidades após merge: ${finalEntities.length}');

        await _repository.clearAndInsert(finalEntities);
        debugPrint('✅ Entidades sincronizadas com sucesso.');
      } else {
        debugPrint(
            '❌ Erro na resposta do servidor: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      debugPrint('❌ ERRO na sincronização de entidades: $e');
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

      final response = await http
          .get(Uri.parse('http://$_serverIp:$_currentPort/images/list'));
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
            final response = await request.send();
            debugPrint('📤 Upload de $fileName: ${response.statusCode}');
          }
        } catch (e) {
          debugPrint('❌ Erro no upload de $fileName: $e');
        }
      }

      // Download de imagens do servidor que não estão localmente
      for (var fileName in toDownload) {
        try {
          final res = await http.get(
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

    final serverEntities = await _repository.getAll();

    final mergedEntities = mergeEntities(serverEntities, clientEntities);

    await _repository.clearAndInsert(mergedEntities);

    final finalEntities = await _repository.getAll();

    return Response.ok(
      jsonEncode({'entities': finalEntities.map((e) => e.toMap()).toList()}),
      headers: {'Content-Type': 'application/json'},
    );
  }

  @visibleForTesting
  List<Entity> mergeEntities(List<Entity> server, List<Entity> client) {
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
