import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../data/repo.dart';
import 'backup_archive.dart';
import 'image_service.dart';
import 'onedrive_service.dart';
import 'settings_service.dart';

class BackupService extends ChangeNotifier {
  final OneDriveService _oneDriveService;
  final BackupArchive _archive;
  bool _isBackingUp = false;

  bool get isBackingUp => _isBackingUp;

  /// Chamado depois de recuperar, para mostrar as notas que voltaram.
  Future<void> Function()? onRestored;

  final SettingsService _settings;
  final DateTime Function() _now;

  BackupService(this._oneDriveService, GtdRepository repository,
      {SettingsService? settings, DateTime Function() now = DateTime.now})
      : _settings = settings ?? SettingsService(),
        _now = now,
        _archive = BackupArchive(
          repository: repository,
          imagesDirectory: ImageService().getImagesDirectory,
          temporaryDirectory: getTemporaryDirectory,
        );

  /// Envia um backup. Com [onlyIfChanged], não repete um que já está em dia,
  /// para cópias iguais não tomarem o lugar das antigas.
  Future<BackupResult> performBackup({bool onlyIfChanged = false}) async {
    final result = await _run(() async {
      final fingerprint = await _archive.fingerprint();
      if (onlyIfChanged && await _isInCloud(fingerprint)) {
        await _settings.recordBackupUpToDate(_now());
        return 'O backup já está em dia.';
      }
      final name = await _oneDriveService.upload(await _archive.create());
      await _settings.recordBackup(_now(), name, fingerprint);
      return 'Backup conferido e enviado ao OneDrive!';
    });
    if (result.failure == BackupFailure.temporary ||
        result.failure == BackupFailure.needsAttention) {
      await _settings.recordBackupFailure(_now(), result.message);
      notifyListeners();
    }
    return result;
  }

  Future<bool> _isInCloud(String fingerprint) async {
    final last = await _settings.getBackupStatus();
    if (last.fingerprint != fingerprint) return false;
    return (await listBackups()).any((backup) => backup.name == last.name);
  }

  /// Baixa e confere o backup; só depois troca os dados do aparelho.
  Future<BackupResult> performRestore(BackupFile backupFile) => _run(() async {
        final bytes = await _oneDriveService.download(backupFile);
        final count = await _archive.restore(bytes);
        await onRestored?.call();
        return count == 1 ? '1 nota recuperada!' : '$count notas recuperadas!';
      });

  Future<BackupResult> _run(Future<String> Function() action) async {
    if (_isBackingUp) {
      return BackupResult(
          success: false,
          message: 'Operação já em progresso.',
          failure: BackupFailure.busy);
    }
    _isBackingUp = true;
    notifyListeners();
    try {
      return BackupResult(success: true, message: await action());
    } on EmptyBackupException catch (e) {
      return BackupResult(
          success: false, message: e.message, failure: BackupFailure.empty);
    } on BackupException catch (e) {
      return BackupResult(
          success: false,
          message: e.message,
          failure: BackupFailure.needsAttention);
    } catch (e) {
      debugPrint('❌ Backup: $e');
      final isConnection = e is IOException ||
          e is http.ClientException ||
          e is TimeoutException;
      return BackupResult(
          success: false,
          message: isConnection
              ? 'Confira a internet e o espaço livre no aparelho.'
              : 'Não foi possível concluir o backup.',
          failure: BackupFailure.temporary);
    } finally {
      _isBackingUp = false;
      notifyListeners();
    }
  }

  // NOVO: Método para listar backups
  Future<List<BackupFile>> listBackups() async {
    print('📁 BACKUP_SERVICE: listBackups() chamado!');
    print('📁 BACKUP_SERVICE: Chamando _oneDriveService.listBackups()...');
    final result = await _oneDriveService.listBackups();
    print('📁 BACKUP_SERVICE: listBackups() retornou ${result.length} backups');
    return result;
  }
}

class BackupResult {
  final bool success;
  final String message;
  final BackupFailure? failure;
  BackupResult({required this.success, required this.message, this.failure});
}

enum BackupFailure {
  /// Não há notas: nada a fazer.
  empty,

  /// Outro backup está em andamento.
  busy,

  /// Deve se resolver sozinho, como a falta de internet.
  temporary,

  /// Só se resolve com a pessoa, como entrar de novo na conta.
  needsAttention,
}

