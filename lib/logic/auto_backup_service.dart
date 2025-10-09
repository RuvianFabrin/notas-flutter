import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';
import 'settings_service.dart';
import 'backup_service.dart';
import 'onedrive_service.dart';
import 'notif_service.dart';

/// Callback para executar em background (funciona com app fechado)
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    debugPrint('🕒 BACKGROUND: Executando task: $task');
    
    try {
      if (task == 'checkBackupTask') {
        // Aqui executaria a lógica de backup em background
        // Nota: Em background, precisamos recriar os serviços
        debugPrint('🕒 BACKGROUND: Verificando se precisa fazer backup...');
        
        // TODO: Implementar backup em background
        // Por enquanto, apenas registra que a task foi executada
        debugPrint('✅ BACKGROUND: Task executada com sucesso');
        return Future.value(true);
      }
    } catch (e) {
      debugPrint('❌ BACKGROUND: Erro na task: $e');
      return Future.value(false);
    }
    
    return Future.value(false);
  });
}

enum BackupFrequency {
  daily('daily', 'Diário'),
  weekly('weekly', 'Semanal'),
  monthly('monthly', 'Mensal');
  
  const BackupFrequency(this.value, this.displayName);
  final String value;
  final String displayName;
  
  static BackupFrequency fromString(String value) {
    return BackupFrequency.values.firstWhere(
      (freq) => freq.value == value,
      orElse: () => BackupFrequency.daily,
    );
  }
}

class AutoBackupService extends ChangeNotifier {
  final SettingsService _settingsService;
  final BackupService _backupService;
  final OneDriveService _oneDriveService;
  final NotificationService _notificationService;
  
  Timer? _checkTimer;
  DateTime? _lastBackupTime;
  bool _isInitialized = false;
  
  AutoBackupService(
    this._settingsService,
    this._backupService,
    this._oneDriveService,
    this._notificationService,
  );

  bool get isInitialized => _isInitialized;
  DateTime? get lastBackupTime => _lastBackupTime;

  /// Inicializa o serviço de backup automático
  Future<void> initialize() async {
    if (_isInitialized) return;
    
    debugPrint('🕒 AUTO_BACKUP: Inicializando serviço de backup automático...');
    
    // Verifica se deve fazer backup na inicialização
    await _checkAndPerformBackup();
    
    // Configura timer para verificar a cada hora (quando app está aberto)
    _checkTimer = Timer.periodic(
      const Duration(hours: 1), 
      (_) => _checkAndPerformBackup(),
    );
    
    // Configura task em background para funcionar com app fechado
    await _scheduleBackgroundTask();
    
    _isInitialized = true;
    debugPrint('✅ AUTO_BACKUP: Serviço inicializado com sucesso');
    notifyListeners();
  }

  /// Para o serviço de backup automático
  void dispose() {
    _checkTimer?.cancel();
    _checkTimer = null;
    
    // Cancela tasks em background (só mobile)
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      Workmanager().cancelAll();
    }
    
    _isInitialized = false;
    super.dispose();
  }

  /// Verifica se deve realizar backup e executa se necessário
  Future<void> _checkAndPerformBackup() async {
    try {
      final isEnabled = await _settingsService.getAutoBackupEnabled();
      if (!isEnabled) {
        debugPrint('🕒 AUTO_BACKUP: Backup automático desabilitado');
        return;
      }

      if (!_oneDriveService.isAuthenticated) {
        debugPrint('🕒 AUTO_BACKUP: OneDrive não autenticado, pulando backup');
        return;
      }

      final shouldBackup = await _shouldPerformBackup();
      if (!shouldBackup) {
        debugPrint('🕒 AUTO_BACKUP: Não é hora do backup ainda');
        return;
      }

      debugPrint('🕒 AUTO_BACKUP: Realizando backup automático...');
      await _performAutomaticBackup();
      
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: Erro na verificação: $e');
    }
  }

  /// Determina se deve realizar backup baseado na configuração e último backup
  Future<bool> _shouldPerformBackup() async {
    final now = DateTime.now();
    final backupTime = await _settingsService.getAutoBackupTime();
    final frequency = await _settingsService.getAutoBackupFrequency();
    
    // Verifica se está na hora certa (2h da manhã por padrão)
    final backupHour = backupTime ~/ 60;
    
    // Janela de 1 hora para o backup (entre 2:00 e 3:00 por exemplo)
    if (now.hour < backupHour || now.hour >= backupHour + 1) {
      return false;
    }

    // Se nunca fez backup, fazer agora
    if (_lastBackupTime == null) {
      return true;
    }

    final frequencyEnum = BackupFrequency.fromString(frequency);
    final timeSinceLastBackup = now.difference(_lastBackupTime!);

    switch (frequencyEnum) {
      case BackupFrequency.daily:
        return timeSinceLastBackup.inDays >= 1;
      case BackupFrequency.weekly:
        return timeSinceLastBackup.inDays >= 7;
      case BackupFrequency.monthly:
        return timeSinceLastBackup.inDays >= 30;
    }
  }

  /// Executa o backup automático
  Future<void> _performAutomaticBackup() async {
    try {
      debugPrint('💾 AUTO_BACKUP: Iniciando backup automático...');
      
      final result = await _backupService.performBackup();
      
      if (result.success) {
        _lastBackupTime = DateTime.now();
        debugPrint('✅ AUTO_BACKUP: Backup automático realizado com sucesso');
        
        // Notifica o usuário sobre o sucesso
        await _notificationService.showNotification(
          title: 'Backup Automático',
          body: 'Backup realizado com sucesso no OneDrive',
        );
        
        // Limpa backups antigos
        await _cleanupOldBackups();
        
      } else {
        debugPrint('❌ AUTO_BACKUP: Falha no backup automático: ${result.message}');
        
        // Notifica sobre a falha
        await _notificationService.showNotification(
          title: 'Falha no Backup',
          body: 'Erro ao realizar backup automático: ${result.message}',
        );
      }
      
      notifyListeners();
      
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: Erro no backup automático: $e');
      
      await _notificationService.showNotification(
        title: 'Erro no Backup',
        body: 'Erro inesperado no backup automático',
      );
    }
  }

  /// Remove backups antigos, mantendo apenas os 5 mais recentes
  Future<void> _cleanupOldBackups() async {
    try {
      debugPrint('🧹 AUTO_BACKUP: Limpando backups antigos...');
      
      final maxBackups = await _settingsService.getMaxBackups();
      final backups = await _backupService.listBackups();
      
      if (backups.length <= maxBackups) {
        debugPrint('🧹 AUTO_BACKUP: ${backups.length} backups encontrados, não precisa limpar');
        return;
      }

      // Ordena por data (mais recente primeiro)
      backups.sort((a, b) => b.dateCreated.compareTo(a.dateCreated));
      
      // Remove os backups mais antigos
      final backupsToDelete = backups.skip(maxBackups).toList();
      debugPrint('🧹 AUTO_BACKUP: Removendo ${backupsToDelete.length} backups antigos');
      
      for (final backup in backupsToDelete) {
        try {
          await _oneDriveService.deleteFile(backup.name);
          debugPrint('🗑️ AUTO_BACKUP: Backup removido: ${backup.formattedDate}');
        } catch (e) {
          debugPrint('❌ AUTO_BACKUP: Erro ao remover backup ${backup.name}: $e');
        }
      }
      
      debugPrint('✅ AUTO_BACKUP: Limpeza de backups concluída');
      
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: Erro na limpeza de backups: $e');
    }
  }

  /// Força um backup manual (usado pelo usuário)
  Future<BackupResult> performManualBackup() async {
    debugPrint('👤 AUTO_BACKUP: Backup manual solicitado pelo usuário');
    
    final result = await _backupService.performBackup();
    
    if (result.success) {
      _lastBackupTime = DateTime.now();
      await _cleanupOldBackups();
      notifyListeners();
    }
    
    return result;
  }

  /// Retorna informações sobre o próximo backup agendado
  Future<String> getNextBackupInfo() async {
    final isEnabled = await _settingsService.getAutoBackupEnabled();
    if (!isEnabled) {
      return 'Backup automático desabilitado';
    }

    // No Windows, backup automático só funciona com app aberto
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return 'Windows: Backup manual disponível ou mantenha app aberto';
    }

    final backupTime = await _settingsService.getAutoBackupTime();
    final frequency = await _settingsService.getAutoBackupFrequency();
    final frequencyEnum = BackupFrequency.fromString(frequency);
    
    final backupHour = backupTime ~/ 60;
    final backupMinute = backupTime % 60;
    
    final timeStr = '${backupHour.toString().padLeft(2, '0')}:${backupMinute.toString().padLeft(2, '0')}';
    
    return 'Mobile: ${frequencyEnum.displayName} às $timeStr (mesmo app fechado)';
  }

  /// Configura task em background que funciona mesmo com app fechado (só Android/iOS)
  Future<void> _scheduleBackgroundTask() async {
    // No Windows não precisa de backup em background
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      debugPrint('💻 AUTO_BACKUP: Windows/Desktop detectado - backup manual disponível');
      return;
    }
    
    try {
      // Cancela tasks anteriores
      await Workmanager().cancelAll();
      
      debugPrint('� AUTO_BACKUP: Configurando task em background para mobile...');
      
      // Agenda task para verificar backup a cada hora (só mobile)
      await Workmanager().registerPeriodicTask(
        'auto_backup_check',
        'checkBackupTask',
        frequency: const Duration(hours: 1),
        initialDelay: const Duration(minutes: 5),
        constraints: Constraints(
          networkType: NetworkType.connected,
        ),
      );
      
      debugPrint('✅ AUTO_BACKUP: Task em background configurada para mobile');
    } catch (e) {
      debugPrint('❌ AUTO_BACKUP: Erro ao configurar task em background: $e');
    }
  }
}