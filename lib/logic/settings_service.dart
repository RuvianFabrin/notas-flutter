import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

/// O que se sabe do último backup deste aparelho.
class BackupStatus {
  const BackupStatus({this.time, this.checked, this.name, this.fingerprint, this.error});

  /// Quando o último backup foi enviado.
  final DateTime? time;

  /// Quando se confirmou que ele está em dia, mesmo sem enviar de novo.
  final DateTime? checked;
  final String? name;
  final String? fingerprint;
  final String? error;
}

class SettingsService {
  static const _backupTimeKey = 'last_backup_time';
  static const _backupCheckedKey = 'last_backup_checked';
  static const _backupNameKey = 'last_backup_name';
  static const _backupFingerprintKey = 'last_backup_fingerprint';
  static const _backupErrorKey = 'last_backup_error';
  static const _backupFailingSinceKey = 'backup_failing_since';
  static const _backupAlertKey = 'last_backup_alert';
  static const _ownBackupsKey = 'own_backups';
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
  static const _themeModeKey = 'theme_mode';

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

  // --- Tema ---
  Future<ThemeMode> getThemeMode() async {
    await _init();
    return ThemeMode.values.asNameMap()[_prefs?.getString(_themeModeKey)] ??
        ThemeMode.light;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _init();
    await _prefs?.setString(_themeModeKey, mode.name);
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

  // --- Situação do Backup ---
  // A tarefa em segundo plano grava em outro processo do Dart, então estes
  // valores são sempre relidos do disco.
  Future<SharedPreferences> _fresh() async {
    await _init();
    await _prefs!.reload();
    return _prefs!;
  }

  DateTime? _date(SharedPreferences prefs, String key) {
    final value = prefs.getInt(key);
    return value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);
  }

  Future<BackupStatus> getBackupStatus() async {
    final prefs = await _fresh();
    return BackupStatus(
      time: _date(prefs, _backupTimeKey),
      checked: _date(prefs, _backupCheckedKey),
      name: prefs.getString(_backupNameKey),
      fingerprint: prefs.getString(_backupFingerprintKey),
      error: prefs.getString(_backupErrorKey),
    );
  }

  Future<void> recordBackup(
      DateTime time, String name, String fingerprint) async {
    final prefs = await _fresh();
    await prefs.setInt(_backupTimeKey, time.millisecondsSinceEpoch);
    await prefs.setString(_backupNameKey, name);
    await prefs.setString(_backupFingerprintKey, fingerprint);
    await prefs.setStringList(
        _ownBackupsKey, [...?prefs.getStringList(_ownBackupsKey), name]);
    await recordBackupUpToDate(time);
  }

  Future<void> recordBackupUpToDate(DateTime time) async {
    final prefs = await _fresh();
    await prefs.setInt(_backupCheckedKey, time.millisecondsSinceEpoch);
    await prefs.remove(_backupErrorKey);
    await prefs.remove(_backupFailingSinceKey);
    await prefs.remove(_backupAlertKey);
  }

  Future<void> recordBackupFailure(DateTime time, String message) async {
    final prefs = await _fresh();
    await prefs.setString(_backupErrorKey, message);
    if (prefs.getInt(_backupFailingSinceKey) == null) {
      await prefs.setInt(_backupFailingSinceKey, time.millisecondsSinceEpoch);
    }
  }

  /// Outra conta não tem os backups desta: esquece o último.
  Future<void> forgetBackups() async {
    final prefs = await _fresh();
    for (final key in [
      _backupTimeKey,
      _backupCheckedKey,
      _backupNameKey,
      _backupFingerprintKey,
      _backupErrorKey,
      _backupFailingSinceKey,
      _backupAlertKey,
      _ownBackupsKey,
    ]) {
      await prefs.remove(key);
    }
  }

  Future<DateTime?> getBackupFailingSince() async =>
      _date(await _fresh(), _backupFailingSinceKey);

  Future<DateTime?> getLastBackupAlert() async =>
      _date(await _fresh(), _backupAlertKey);

  Future<void> setLastBackupAlert(DateTime time) async =>
      (await _fresh()).setInt(_backupAlertKey, time.millisecondsSinceEpoch);

  /// Backups enviados por esta instalação, do mais antigo ao mais novo.
  Future<List<String>> getOwnBackups() async =>
      (await _fresh()).getStringList(_ownBackupsKey) ?? [];

  Future<void> removeOwnBackup(String name) async {
    final prefs = await _fresh();
    await prefs.setStringList(_ownBackupsKey,
        [...?prefs.getStringList(_ownBackupsKey)]..remove(name));
  }
}
