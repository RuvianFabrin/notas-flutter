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
  
  Future<bool> getAutoConnectOnConnect();
  Future<void> setAutoConnectOnConnect(bool value);
  // CORRIGIDO: Adiciona os métodos que faltavam
  Future<bool> getAutoSyncOnSave();
  Future<void> setAutoSyncOnSave(bool value);

  Future<void> startServer();
  Future<void> stopServer();
  Future<bool> connect(String serverIp, int port);
  Future<void> disconnect();
  Future<void> performSync();
  Future<void> tryAutoConnect();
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

