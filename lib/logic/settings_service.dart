import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const _lastUsedPortKey = 'last_used_port';
  static const _autoStartServerKey = 'auto_start_server';
  static const _lastPcIpKey = 'last_pc_ip';
  static const _lastPcPortKey = 'last_pc_port';
  static const _lastPcCodeKey = 'last_pc_code';
  static const _lastPcNameKey = 'last_pc_name';
  static const _syncCodeKey = 'sync_access_code';
  static const _deviceIdKey = 'sync_device_id';
  static const _autoConnectToLastPcKey = 'auto_connect_last_pc';
  // NOVO: Chave para a nova configuração
  static const _autoSyncOnSaveKey = 'auto_sync_on_save';
  static const _syncIntervalKey = 'sync_interval_minutes';

  // Configurações de backup automático
  static const _autoBackupEnabledKey = 'auto_backup_enabled';
  static const _autoBackupFrequencyKey =
      'auto_backup_frequency'; // daily, weekly, monthly
  static const _autoBackupTimeKey =
      'auto_backup_time'; // hora em minutos desde meia-noite
  static const _maxBackupsKey = 'max_backups';

  SharedPreferences? _prefs;

  Future<void> _init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  // --- Porta ---
  Future<int> getLastUsedPort() async {
    await _init();
    return _prefs?.getInt(_lastUsedPortKey) ?? 8085;
  }

  Future<void> setLastUsedPort(int port) async {
    await _init();
    await _prefs?.setInt(_lastUsedPortKey, port);
  }

  // --- Servidor Automático ---
  Future<bool> getAutoStartServer() async {
    await _init();
    // Desligado por padrão: o servidor abre as notas para a rede local
    return _prefs?.getBool(_autoStartServerKey) ?? false;
  }

  Future<void> setAutoStartServer(bool value) async {
    await _init();
    await _prefs?.setBool(_autoStartServerKey, value);
  }

  // --- Código de acesso do servidor ---
  /// Código que os aparelhos precisam enviar. É criado no primeiro uso.
  Future<String> getSyncCode() async {
    await _init();
    return _prefs?.getString(_syncCodeKey) ?? await renewSyncCode();
  }

  /// Troca o código. Aparelhos com o código antigo perdem o acesso.
  Future<String> renewSyncCode() async {
    await _init();
    final random = Random.secure();
    final code = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    await _prefs?.setString(_syncCodeKey, code);
    return code;
  }

  /// Identificador aleatório deste PC, para não aparecer repetido na busca.
  Future<String> getDeviceId() async {
    await _init();
    final saved = _prefs?.getString(_deviceIdKey);
    if (saved != null) return saved;
    final random = Random.secure();
    final id = base64Url.encode(List.generate(12, (_) => random.nextInt(256)));
    await _prefs?.setString(_deviceIdKey, id);
    return id;
  }

  // --- Conexão Automática ---
  Future<Map<String, dynamic>?> getLastPcConnectionInfo() async {
    await _init();
    final ip = _prefs?.getString(_lastPcIpKey);
    final port = _prefs?.getInt(_lastPcPortKey);
    final code = _prefs?.getString(_lastPcCodeKey);
    if (ip != null && port != null && code != null) {
      return {
        'ip': ip,
        'port': port,
        'code': code,
        'name': _prefs?.getString(_lastPcNameKey),
      };
    }
    return null;
  }

  Future<void> setLastPcConnectionInfo(String ip, int port, String code,
      [String? name]) async {
    await _init();
    await _prefs?.setString(_lastPcIpKey, ip);
    await _prefs?.setInt(_lastPcPortKey, port);
    await _prefs?.setString(_lastPcCodeKey, code);
    if (name == null) {
      await _prefs?.remove(_lastPcNameKey);
    } else {
      await _prefs?.setString(_lastPcNameKey, name);
    }
  }

  Future<bool> getAutoConnectToLastPc() async {
    await _init();
    return _prefs?.getBool(_autoConnectToLastPcKey) ?? true;
  }

  Future<void> setAutoConnectToLastPc(bool value) async {
    await _init();
    await _prefs?.setBool(_autoConnectToLastPcKey, value);
  }

  // --- Sincronização Automática ao Salvar ---
  Future<bool> getAutoSyncOnSave() async {
    await _init();
    return _prefs?.getBool(_autoSyncOnSaveKey) ?? true;
  }

  Future<void> setAutoSyncOnSave(bool value) async {
    await _init();
    await _prefs?.setBool(_autoSyncOnSaveKey, value);
  }

  // --- Sincronização por Intervalo ---
  /// Minutos entre as sincronizações com o PC. Zero é só manual.
  Future<int> getSyncInterval() async {
    await _init();
    return _prefs?.getInt(_syncIntervalKey) ?? 5;
  }

  Future<void> setSyncInterval(int minutes) async {
    await _init();
    await _prefs?.setInt(_syncIntervalKey, minutes);
  }

  // --- Backup Automático ---
  Future<bool> getAutoBackupEnabled() async {
    await _init();
    return _prefs?.getBool(_autoBackupEnabledKey) ?? false;
  }

  Future<void> setAutoBackupEnabled(bool value) async {
    await _init();
    await _prefs?.setBool(_autoBackupEnabledKey, value);
  }

  Future<String> getAutoBackupFrequency() async {
    await _init();
    return _prefs?.getString(_autoBackupFrequencyKey) ?? 'daily';
  }

  Future<void> setAutoBackupFrequency(String frequency) async {
    await _init();
    await _prefs?.setString(_autoBackupFrequencyKey, frequency);
  }

  Future<int> getAutoBackupTime() async {
    await _init();
    return _prefs?.getInt(_autoBackupTimeKey) ??
        120; // 2:00 AM por padrão (120 minutos)
  }

  Future<void> setAutoBackupTime(int minutesFromMidnight) async {
    await _init();
    await _prefs?.setInt(_autoBackupTimeKey, minutesFromMidnight);
  }

  Future<int> getMaxBackups() async {
    await _init();
    return _prefs?.getInt(_maxBackupsKey) ?? 5;
  }

  Future<void> setMaxBackups(int maxBackups) async {
    await _init();
    await _prefs?.setInt(_maxBackupsKey, maxBackups);
  }
}
