import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const _lastUsedPortKey = 'last_used_port';
  static const _autoStartServerKey = 'auto_start_server';
  static const _lastPcIpKey = 'last_pc_ip';
  static const _lastPcPortKey = 'last_pc_port';
  static const _autoConnectToLastPcKey = 'auto_connect_last_pc';
  // NOVO: Chave para a nova configuração
  static const _autoSyncOnSaveKey = 'auto_sync_on_save';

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
    // Por padrão, ativar o início automático no Windows
    return _prefs?.getBool(_autoStartServerKey) ?? true;
  }

  Future<void> setAutoStartServer(bool value) async {
    await _init();
    await _prefs?.setBool(_autoStartServerKey, value);
  }

  // --- Conexão Automática ---
  Future<Map<String, dynamic>?> getLastPcConnectionInfo() async {
    await _init();
    final ip = _prefs?.getString(_lastPcIpKey);
    final port = _prefs?.getInt(_lastPcPortKey);
    if (ip != null && port != null) {
      return {'ip': ip, 'port': port};
    }
    return null;
  }

  Future<void> setLastPcConnectionInfo(String ip, int port) async {
    await _init();
    await _prefs?.setString(_lastPcIpKey, ip);
    await _prefs?.setInt(_lastPcPortKey, port);
  }

  Future<bool> getAutoConnectToLastPc() async {
    await _init();
    return _prefs?.getBool(_autoConnectToLastPcKey) ?? false;
  }

  Future<void> setAutoConnectToLastPc(bool value) async {
    await _init();
    await _prefs?.setBool(_autoConnectToLastPcKey, value);
  }

  // --- Sincronização Automática ao Salvar ---
  Future<bool> getAutoSyncOnSave() async {
    await _init();
    return _prefs?.getBool(_autoSyncOnSaveKey) ?? false;
  }

  Future<void> setAutoSyncOnSave(bool value) async {
    await _init();
    await _prefs?.setBool(_autoSyncOnSaveKey, value);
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
