import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../data/db.dart';
import '../data/repo.dart';
import 'backup_service.dart';
import 'notif_service.dart';
import 'onedrive_service.dart';
import 'settings_service.dart';

const _taskId = 'auto_backup_check';

/// Mostra um aviso ao usuário.
typedef Notify = Future<void> Function(String title, String body);

/// Ponto de entrada do Android com o app fechado.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      DartPluginRegistrant.ensureInitialized();
      await NotificationService.initChannels();
      await runBackgroundBackup(NotificationService.showBackupAlert);
    } catch (e) {
      debugPrint('❌ BACKGROUND: $e');
    }
    // Falhas são tentadas na próxima hora; repetir antes só gastaria bateria
    return true;
  });
}

/// Faz o backup, se estiver na hora, sem depender da tela do app.
Future<void> runBackgroundBackup(Notify notify,
    {DateTime Function() now = DateTime.now}) async {
  final settings = SettingsService();
  if (!await settings.getAutoBackupEnabled()) return;

  // Conexão própria: o app pode estar aberto usando o mesmo banco
  if (!await DatabaseHelper.instance.openSeparateConnection()) return;
  final oneDrive = OneDriveService();
  try {
    await oneDrive.ready;
    final backup =
        BackupService(oneDrive, GtdRepository(), settings: settings, now: now);
    await AutoBackupService(settings, backup, oneDrive, notify, now: now)
        .runIfDue();
  } finally {
    await DatabaseHelper.instance.closeSeparateConnection();
  }
}

enum BackupFrequency {
  daily('daily', 'Diário', 1),
  weekly('weekly', 'Semanal', 7),
  monthly('monthly', 'Mensal', 30);

  const BackupFrequency(this.value, this.displayName, this.days);
  final String value;
  final String displayName;
  final int days;

  static BackupFrequency fromString(String value) {
    return BackupFrequency.values.firstWhere(
      (freq) => freq.value == value,
      orElse: () => BackupFrequency.daily,
    );
  }

  /// Primeiro horário escolhido depois de [last], respeitando a frequência.
  DateTime nextAfter(DateTime last, int minutesFromMidnight) {
    DateTime at(int day) => DateTime(last.year, last.month, day,
        minutesFromMidnight ~/ 60, minutesFromMidnight % 60);
    final today = at(last.day);
    final first = today.isAfter(last) ? last.day : last.day + 1;
    return at(first + days - 1);
  }
}

/// Decide quando fazer o backup automático. O Android não garante hora exata,
/// então a pergunta não é "são 2h?", e sim "o backup está atrasado?".
class AutoBackupService extends ChangeNotifier {
  AutoBackupService(
      this._settings, this._backup, this._oneDrive, this._notify,
      {DateTime Function() now = DateTime.now})
      : _now = now {
    _backup.addListener(_load);
  }

  final SettingsService _settings;
  final BackupService _backup;
  final OneDriveService _oneDrive;
  final Notify _notify;
  final DateTime Function() _now;

  static const _alertPause = Duration(days: 1);
  static const _tolerance = Duration(days: 2);

  Timer? _checkTimer;
  Future<void>? _running;
  BackupStatus _status = const BackupStatus();
  bool _isDisposed = false;

  DateTime? get lastBackupTime => _status.time;

  /// Motivo da última falha, ou null se o último backup deu certo.
  String? get lastError => _status.error;

  Future<void> initialize() async {
    _checkTimer ??=
        Timer.periodic(const Duration(hours: 1), (_) => runIfDue());
    await updateSchedule();
    await _oneDrive.ready;
    await runIfDue();
  }

  /// O app voltou para a tela: mostra o que foi feito enquanto estava fechado.
  Future<void> onAppOpened() async {
    await _load();
    await runIfDue();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _checkTimer?.cancel();
    _backup.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    _status = await _settings.getBackupStatus();
    if (!_isDisposed) notifyListeners();
  }

  /// Agenda no Android, sem reiniciar a contagem de um agendamento existente.
  Future<void> updateSchedule() async {
    if (!Platform.isAndroid) return;
    try {
      if (!await _settings.getAutoBackupEnabled()) {
        await Workmanager().cancelByUniqueName(_taskId);
        return;
      }
      await Workmanager().registerPeriodicTask(
        _taskId,
        'checkBackupTask',
        frequency: const Duration(hours: 1),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: Erro ao agendar: $e');
    }
  }

  /// Horário em que o próximo backup passa a ser devido, ou null se já é.
  Future<DateTime?> _nextDue(BackupStatus status) async {
    final last = status.checked;
    // Nunca feito, ou o relógio do aparelho foi atrasado
    if (last == null || last.isAfter(_now())) return null;
    final frequency =
        BackupFrequency.fromString(await _settings.getAutoBackupFrequency());
    final due =
        frequency.nextAfter(last, await _settings.getAutoBackupTime());
    return due.isAfter(_now()) ? due : null;
  }

  /// Faz o backup se estiver ligado e atrasado. Uma execução por vez.
  Future<void> runIfDue() =>
      _running ??= _runIfDue().whenComplete(() => _running = null);

  Future<void> _runIfDue() async {
    try {
      if (!await _settings.getAutoBackupEnabled()) return;
      // Sem conta conectada não há o que fazer nem do que avisar
      if (!_oneDrive.hasAccount) return;
      final status = await _settings.getBackupStatus();
      if (await _nextDue(status) != null) return;

      final result = await _backup.performBackup(onlyIfChanged: true);
      if (result.success) {
        await _cleanupOldBackups();
      } else {
        await _alert(result);
      }
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: $e');
    } finally {
      await _load();
    }
  }

  /// Avisa no máximo uma vez por dia. Falta de internet é normal, então só
  /// vira aviso quando o backup fica dias sem acontecer.
  Future<void> _alert(BackupResult result) async {
    switch (result.failure) {
      case null || BackupFailure.empty || BackupFailure.busy:
        return;
      case BackupFailure.temporary:
        final since = await _settings.getBackupFailingSince();
        if (since == null || _now().difference(since) < _tolerance) return;
      case BackupFailure.needsAttention:
        break;
    }
    final last = await _settings.getLastBackupAlert();
    if (last != null && _now().difference(last).abs() < _alertPause) return;
    await _notify('O backup das notas não foi feito', result.message);
    await _settings.setLastBackupAlert(_now());
  }

  /// Mantém só os mais recentes, entre os feitos por esta instalação. Os de
  /// antes de formatar nunca são apagados sozinhos.
  Future<void> _cleanupOldBackups() async {
    final own = await _settings.getOwnBackups();
    final keep = await _settings.getMaxBackups();
    if (own.length <= keep) return;
    final inCloud = {for (final b in await _backup.listBackups()) b.name};
    for (final name in own.take(own.length - keep)) {
      if (!inCloud.contains(name) || await _oneDrive.deleteFile(name)) {
        await _settings.removeOwnBackup(name);
      }
    }
  }

  /// Situação do backup automático, em uma frase.
  Future<String> getNextBackupInfo() async {
    if (!await _settings.getAutoBackupEnabled()) {
      return 'Backup automático desligado';
    }
    final frequency =
        BackupFrequency.fromString(await _settings.getAutoBackupFrequency());
    final due = await _nextDue(await _settings.getBackupStatus());
    final where = Platform.isAndroid ? '' : ' (com o app aberto)';
    return due == null
        ? '${frequency.displayName}$where. Será feito assim que houver internet.'
        : '${frequency.displayName}$where. Próximo: a partir de ${formatBackupDate(due)}.';
  }
}

String formatBackupDate(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} '
      '${two(date.hour)}:${two(date.minute)}';
}
