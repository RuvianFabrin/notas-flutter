import '../logic/pc_discovery.dart';
import 'package:flutter/material.dart';
import '../data/models.dart';

// Interface para o repositório de dados
abstract class IGtdRepository {
  Future<List<Entity>> getAll();
  Future<Entity?> getById(int id);
  Future<Entity> create(Entity entity);
  Future<int> update(Entity entity);
  Future<int> delete(int id);
  Future<void> clearAndInsert(List<Entity> entities);
  Future<void> forceSchemaUpdate(); // Método para migração forçada do schema
}

// Interface para o serviço de notificações
abstract class INotificationService {
  Future<void> init();
  Future<bool> requestPermissions();
  Future<void> scheduleNotification(Entity entity);
  Future<void> cancelNotifications(Entity entity);
  Future<void> cancelAllNotifications();
}

// Interface para o serviço de sincronização
abstract class ISyncService extends ChangeNotifier {
  bool get isServerRunning;
  bool get isConnected;
  String? get connectedServerIp;
  int? get connectedServerPort;
  bool get isSyncing;
  /// Código que o servidor exige, ou null com o servidor parado.
  String? get accessCode;
  /// Motivo da falha da última conexão ou sincronização, ou null se deu certo.
  String? get lastSyncError;
  
  Future<bool> getAutoConnectOnConnect();
  Future<void> setAutoConnectOnConnect(bool value);
  // CORRIGIDO: Adiciona os métodos que faltavam
  Future<bool> getAutoSyncOnSave();
  Future<void> setAutoSyncOnSave(bool value);
  /// Minutos entre as sincronizações com o app aberto. Zero é só manual.
  Future<int> getSyncInterval();
  Future<void> setSyncInterval(int minutes);

  Future<void> startServer();
  Future<void> stopServer();
  /// Nome do PC conectado, quando conhecido.
  String? get connectedServerName;

  /// Celular: procura na rede os PCs com o servidor ligado.
  Future<List<FoundPc>> findPcs();
  /// Celular: pede para conectar e espera alguém permitir no PC.
  Future<PairResult> requestPairing(FoundPc pc, String number);
  void cancelPairing();
  /// PC: pedido esperando resposta, ou null.
  PairRequest? get pendingPairRequest;
  void answerPairRequest(bool allow);

  Future<bool> connect(String serverIp, int port, String code, {String? name});
  Future<void> renewAccessCode();
  Future<void> disconnect();
  Future<void> performSync();
  /// Tenta o último PC usado, se a opção estiver ligada. Falhar é normal
  /// (por exemplo, fora de casa) e não interrompe nada.
  Future<void> tryAutoConnect();
  /// Sincroniza se a opção "sincronizar ao salvar" estiver ligada e o PC
  /// estiver disponível.
  Future<void> autoSync();
  /// O app foi aberto ou voltou para a tela.
  Future<void> onAppOpened();
  /// O app saiu da tela: para de sincronizar por intervalo.
  void onAppHidden();
  Future<void> tryAutoStartServer();
}

class SyncResult {
  final bool success;
  final String message;
  final int itemsSent;
  final int itemsReceived;
  final int itemsUpdated;

  SyncResult({
    required this.success,
    this.message = '',
    this.itemsSent = 0,
    this.itemsReceived = 0,
    this.itemsUpdated = 0,
  });
}

