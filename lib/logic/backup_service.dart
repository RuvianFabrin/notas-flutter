import 'package:flutter/foundation.dart';
import '../data/repo.dart';
import 'onedrive_service.dart';

class BackupService extends ChangeNotifier {
  final OneDriveService _oneDriveService;
  final GtdRepository _repository; // Supondo que você tenha um repositório
  bool _isBackingUp = false;

  bool get isBackingUp => _isBackingUp;

  BackupService(this._oneDriveService, this._repository);

  Future<BackupResult> performBackup() async {
    print('💾 BACKUP_SERVICE: performBackup() chamado!');
    if (_isBackingUp) {
      print('💾 BACKUP_SERVICE: Backup já em progresso, retornando erro');
      return BackupResult(success: false, message: 'Backup já em progresso.');
    }
    _isBackingUp = true;
    print('💾 BACKUP_SERVICE: _isBackingUp definido como true');
    notifyListeners();

    try {
      print('💾 BACKUP_SERVICE: Chamando _oneDriveService.backupData()...');
      final success = await _oneDriveService.backupData();
      print('💾 BACKUP_SERVICE: backupData() retornou: $success');
      return BackupResult(
        success: success,
        message: success ? 'Backup realizado com sucesso!' : 'Falha no backup.',
      );
    } catch (e) {
      print('❌ BACKUP_SERVICE: ERRO em performBackup(): $e');
      return BackupResult(success: false, message: 'Erro: ${e.toString()}');
    } finally {
      _isBackingUp = false;
      print('💾 BACKUP_SERVICE: _isBackingUp definido como false no finally');
      notifyListeners();
    }
  }

  // NOVO: Método para restaurar backup
  Future<BackupResult> performRestore(BackupFile backupFile) async {
    print('🔄 BACKUP_SERVICE: performRestore() chamado para backup: ${backupFile.formattedDate}');
    if (_isBackingUp) {
      print('🔄 BACKUP_SERVICE: Operação já em progresso, retornando erro');
      return BackupResult(success: false, message: 'Operação já em progresso.');
    }
    _isBackingUp = true;
    print('🔄 BACKUP_SERVICE: _isBackingUp definido como true');
    notifyListeners();

    try {
      print('🔄 BACKUP_SERVICE: Chamando _oneDriveService.restoreData()...');
      final success = await _oneDriveService.restoreData(backupFile);
      print('🔄 BACKUP_SERVICE: restoreData() retornou: $success');
      return BackupResult(
        success: success,
        message: success ? 'Dados restaurados com sucesso!' : 'Falha na restauração.',
      );
    } catch (e) {
      print('❌ BACKUP_SERVICE: ERRO em performRestore(): $e');
      return BackupResult(success: false, message: 'Erro: ${e.toString()}');
    } finally {
      _isBackingUp = false;
      print('🔄 BACKUP_SERVICE: _isBackingUp definido como false no finally');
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
  BackupResult({required this.success, required this.message});
}

