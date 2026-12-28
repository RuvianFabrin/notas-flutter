import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../logic/settings_service.dart';
import '../logic/auto_backup_service.dart';
import '../logic/notif_service.dart';

class AutoBackupSettingsScreen extends StatefulWidget {
  const AutoBackupSettingsScreen({super.key});

  @override
  State<AutoBackupSettingsScreen> createState() => _AutoBackupSettingsScreenState();
}

class _AutoBackupSettingsScreenState extends State<AutoBackupSettingsScreen> {
  bool _autoBackupEnabled = false;
  String _frequency = 'daily';
  int _backupTime = 120; // 2:00 AM
  int _maxBackups = 5;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settingsService = context.read<SettingsService>();
    
    final enabled = await settingsService.getAutoBackupEnabled();
    final frequency = await settingsService.getAutoBackupFrequency();
    final time = await settingsService.getAutoBackupTime();
    final maxBackups = await settingsService.getMaxBackups();

    setState(() {
      _autoBackupEnabled = enabled;
      _frequency = frequency;
      _backupTime = time;
      _maxBackups = maxBackups;
      _isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    final settingsService = context.read<SettingsService>();
    
    await settingsService.setAutoBackupEnabled(_autoBackupEnabled);
    await settingsService.setAutoBackupFrequency(_frequency);
    await settingsService.setAutoBackupTime(_backupTime);
    await settingsService.setMaxBackups(_maxBackups);

    if (!mounted) return;
    final autoBackup = context.read<AutoBackupService>();
    await autoBackup.updateSchedule();
    if (_autoBackupEnabled) {
      // Para poder avisar se o backup falhar
      await NotificationService().requestPermissions();
    }
    unawaited(autoBackup.onAppOpened());

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configurações salvas com sucesso!'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  String _formatTime(int minutes) {
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Configurações de Backup'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações de Backup'),
        actions: [
          TextButton(
            onPressed: _saveSettings,
            child: const Text('Salvar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Status do Backup Automático
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _autoBackupEnabled ? Icons.schedule : Icons.schedule_outlined,
                        color: _autoBackupEnabled ? Colors.green : Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Backup Automático',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Consumer<AutoBackupService>(
                    builder: (context, autoBackupService, child) {
                      return FutureBuilder<String>(
                        future: autoBackupService.getNextBackupInfo(),
                        builder: (context, snapshot) {
                          return Text(
                            snapshot.data ?? 'Carregando...',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Colors.grey[600],
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: const Text('Ativar Backup Automático'),
                    subtitle: const Text('No Android, funciona mesmo com o app fechado'),
                    value: _autoBackupEnabled,
                    onChanged: (value) {
                      setState(() {
                        _autoBackupEnabled = value;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),

          if (_autoBackupEnabled) ...[
            const SizedBox(height: 16),

            // Frequência
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Frequência',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    ...BackupFrequency.values.map((freq) => RadioListTile<String>(
                      title: Text(freq.displayName),
                      subtitle: Text(_getFrequencyDescription(freq)),
                      value: freq.value,
                      groupValue: _frequency,
                      onChanged: (value) {
                        setState(() {
                          _frequency = value!;
                        });
                      },
                    )),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Horário
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Horário do Backup',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      leading: const Icon(Icons.access_time),
                      title: Text('Horário: ${_formatTime(_backupTime)}'),
                      subtitle: const Text('Toque para alterar'),
                      onTap: () async {
                        final time = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: _backupTime ~/ 60,
                            minute: _backupTime % 60,
                          ),
                        );
                        if (time != null) {
                          setState(() {
                            _backupTime = time.hour * 60 + time.minute;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Gerenciamento de Backups
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gerenciamento',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text('Manter $_maxBackups backups'),
                      subtitle: const Text('Backups mais antigos serão removidos automaticamente'),
                      trailing: SizedBox(
                        width: 100,
                        child: Slider(
                          min: 3,
                          max: 10,
                          divisions: 7,
                          value: _maxBackups.toDouble(),
                          label: _maxBackups.toString(),
                          onChanged: (value) {
                            setState(() {
                              _maxBackups = value.round();
                            });
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Informações
          Card(
            color: Colors.blue[50],
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.blue[700]),
                      const SizedBox(width: 8),
                      Text(
                        'Como funciona',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Colors.blue[700],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '• É preciso ter entrado no OneDrive neste aparelho\n'
                    '• O backup é feito depois do horário escolhido, quando houver internet\n'
                    '• Se nada mudou, não envia outra cópia igual\n'
                    '• Você só é avisado se o backup falhar\n'
                    '• Backups de antes de formatar nunca são apagados sozinhos\n'
                    '• Se não funcionar com o app fechado, deixe o Notas "sem restrições" de bateria nas configurações do Android',
                    style: TextStyle(color: Colors.blue[800]),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _getFrequencyDescription(BackupFrequency freq) {
    switch (freq) {
      case BackupFrequency.daily:
        return 'Backup realizado todos os dias';
      case BackupFrequency.weekly:
        return 'Backup realizado toda semana';
      case BackupFrequency.monthly:
        return 'Backup realizado todo mês';
    }
  }
}