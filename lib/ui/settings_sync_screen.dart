import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:app_links/app_links.dart';
import '../data/interfaces.dart';
import '../logic/onedrive_service.dart';
import '../logic/backup_service.dart';
import 'find_pc_screen.dart';
import 'qr_code_screen.dart';
import 'onedrive_backup_screen.dart';
import '../utils/platform_utils.dart';

class SettingsSyncScreen extends StatefulWidget {
  const SettingsSyncScreen({super.key});

  @override
  State<SettingsSyncScreen> createState() => _SettingsSyncScreenState();
}

class _SettingsSyncScreenState extends State<SettingsSyncScreen> {
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    if (PlatformUtils.isMobile()) {
      _initAppLinks();
    }
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initAppLinks() async {
    final appLinks = AppLinks();
    final oneDriveService = context.read<OneDriveService>();
    _linkSubscription = appLinks.uriLinkStream.listen((uri) {
      if (uri.host == 'auth' && uri.queryParameters.containsKey('code')) {
        final code = uri.queryParameters['code']!;
        oneDriveService.handleAuthCode(code).then((success) {
          print('🔧 SETTINGS_SYNC: handleAuthCode resultado: $success');
          if (mounted) {
            _showSnackBar(
              success ? 'OneDrive conectado com sucesso!' : 'Falha ao obter token.',
              isError: !success,
            );
            if(success) {
              print('🔧 SETTINGS_SYNC: Iniciando backup automático após autenticação');
              final oneDriveService2 = context.read<OneDriveService>();
              final backupService = context.read<BackupService>();
              print('🔧 SETTINGS_SYNC: Estados após sucesso - OneDrive isAuthenticated: ${oneDriveService2.isAuthenticated}, Backup isBackingUp: ${backupService.isBackingUp}');
              
              // Pequeno delay para garantir que o estado foi atualizado
              Future.delayed(const Duration(milliseconds: 100), () {
                if (mounted) {
                  setState(() {}); // Força rebuild da UI
                  backupService.performBackup();
                }
              });
            }
          }
        });
      }
    });
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    print('🔧 SETTINGS_SYNC: Construindo SettingsSyncScreen...');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configurações e Sincronização'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (PlatformUtils.isDesktop() || PlatformUtils.isMobile())
            _buildPcSyncSection(context),
          const SizedBox(height: 24),
          if (PlatformUtils.isMobile())
            _buildOneDriveBackupSection(),
        ],
      ),
    );
  }

  Widget _buildPcSyncSection(BuildContext context) {
    final syncService = context.watch<ISyncService>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sincronização PC-Android', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            if (syncService.isSyncing)
              const Center(child: CircularProgressIndicator())
            else if (PlatformUtils.isDesktop())
              _buildDesktopSyncUI(syncService)
            else if (PlatformUtils.isMobile())
              _buildMobileSyncUI(syncService),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 10),
            if (PlatformUtils.isDesktop()) _buildAutoStartServerSwitch(syncService),
            if (PlatformUtils.isMobile()) _buildAutoConnectSwitch(syncService),
            _buildAutoSyncOnSaveSwitch(syncService),
            if (PlatformUtils.isMobile())
              SyncIntervalTile(syncService: syncService),
          ],
        ),
      ),
    );
  }
  
  Widget _buildAutoStartServerSwitch(ISyncService syncService) {
    final settings = context.read<SettingsService>();
    return FutureBuilder<bool>(
      future: settings.getAutoStartServer(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        return SwitchListTile(
          title: const Text('Iniciar servidor automaticamente'),
          subtitle: const Text('Liga o servidor sempre que o aplicativo for aberto. Só entra o aparelho que você permitir.'),
          value: snapshot.data!,
          onChanged: (value) async {
            await settings.setAutoStartServer(value);
            if (mounted) {
              setState(() {});
              
              // Se ativou a opção e o servidor não está rodando, iniciar agora
              if (value && !syncService.isServerRunning) {
                await syncService.startServer();
                if (mounted && syncService.isServerRunning) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('✅ Servidor iniciado automaticamente!'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              }
            }
          },
        );
      },
    );
  }

  Widget _buildAutoConnectSwitch(ISyncService syncService) {
    return FutureBuilder<bool>(
      future: syncService.getAutoConnectOnConnect(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        return SwitchListTile(
          title: const Text('Conectar ao último PC automaticamente'),
          subtitle: const Text('Ao abrir o app, procura o último PC usado. Se ele não estiver na rede, nada muda.'),
          value: snapshot.data!,
          onChanged: (value) {
            syncService.setAutoConnectOnConnect(value);
          },
        );
      },
    );
  }
  
  Widget _buildAutoSyncOnSaveSwitch(ISyncService syncService) {
    return FutureBuilder<bool>(
      future: syncService.getAutoSyncOnSave(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        return SwitchListTile(
          title: const Text('Sincronizar ao salvar'),
          subtitle: Text(PlatformUtils.isMobile()
              ? 'Sincroniza ao abrir o app e após cada alteração, se o PC estiver na rede.'
              : 'Vale para o celular: é ele que inicia a sincronização.'),
          value: snapshot.data!,
          onChanged: (value) {
            syncService.setAutoSyncOnSave(value);
          },
        );
      },
    );
  }


  Widget _buildDesktopSyncUI(ISyncService sync) {
    if (sync.isServerRunning) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Servidor ativo. No celular, toque em "Conectar ao PC" e escolha este computador.'),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            icon: const Icon(Icons.qr_code),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrCodeScreen())),
            label: const Text('Mostrar QR Code'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.stop),
            onPressed: sync.stopServer,
            label: const Text('Parar Servidor'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          )
        ],
      );
    }
    return ElevatedButton.icon(
      icon: const Icon(Icons.play_arrow),
      onPressed: sync.startServer,
      label: const Text('Iniciar Servidor'),
    );
  }

  Widget _buildMobileSyncUI(ISyncService sync) {
    final error = sync.lastSyncError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        _buildMobileConnectionUI(sync),
      ],
    );
  }

  Widget _buildMobileConnectionUI(ISyncService sync) {
    if (sync.isConnected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Conectado a: ${sync.connectedServerName ?? sync.connectedServerIp}'),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            icon: const Icon(Icons.sync),
            onPressed: sync.performSync,
            label: const Text('Sincronizar Agora'),
          ),
           const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.close),
            onPressed: sync.disconnect,
            label: const Text('Desconectar'),
             style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          )
        ],
      );
    }
    return ElevatedButton.icon(
      icon: const Icon(Icons.wifi_find),
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FindPcScreen())),
      label: const Text('Conectar ao PC'),
    );
  }

  Widget _buildOneDriveBackupSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Backup (OneDrive)', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            Consumer2<OneDriveService, BackupService>(
              builder: (context, oneDrive, backup, child) {
                print('🔧 SETTINGS_SYNC: Consumer builder - isAuthenticated: ${oneDrive.isAuthenticated}, isAuthenticating: ${oneDrive.isAuthenticating}, isBackingUp: ${backup.isBackingUp}');
                
                if (oneDrive.isAuthenticating || backup.isBackingUp) {
                  print('🔧 SETTINGS_SYNC: Mostrando CircularProgressIndicator');
                  return const Center(child: CircularProgressIndicator());
                }
                
                if (oneDrive.isAuthenticated) {
                  print('🔧 SETTINGS_SYNC: Usuário autenticado, mostrando UI do OneDrive');
                  return _buildOneDriveUI(oneDrive, backup);
                }
                
                print('🔧 SETTINGS_SYNC: Usuário não autenticado, mostrando botão de login');
                return ElevatedButton.icon(
                   icon: const Icon(Icons.login),
                  onPressed: oneDrive.authenticate,
                  label: const Text('Conectar com OneDrive'),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildOneDriveUI(OneDriveService oneDrive, BackupService backup) {
    print('🔧 SETTINGS_SYNC: Construindo _buildOneDriveUI - userEmail: ${oneDrive.userEmail}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Conectado como: ${oneDrive.userEmail ?? '...'}'),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          icon: const Icon(Icons.backup),
          onPressed: () async {
            final result = await backup.performBackup();
             if(mounted) {
                _showSnackBar(result.message, isError: !result.success);
            }
          },
          label: const Text('Fazer Backup Agora'),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          icon: const Icon(Icons.cloud_sync),
          onPressed: () {
            print('🔄 LOG: Navegando para OneDriveBackupScreen...');
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const OneDriveBackupScreen(),
              ),
            );
          },
          label: const Text('Gerenciar Backups'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue.shade100,
            foregroundColor: Colors.blue.shade800,
          ),
        ),
         const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          onPressed: oneDrive.logout,
          label: const Text('Desconectar'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
        ),
      ],
    );
  }
}

/// Escolha de quanto em quanto tempo o celular sincroniza com o PC.
class SyncIntervalTile extends StatelessWidget {
  const SyncIntervalTile({super.key, required this.syncService});

  final ISyncService syncService;

  static const _options = {
    0: 'Só manual',
    1: '1 minuto',
    5: '5 minutos',
    15: '15 minutos',
    30: '30 minutos',
    60: '1 hora',
    180: '3 horas',
  };

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: syncService.getSyncInterval(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        return ListTile(
          title: const Text('Sincronizar a cada'),
          subtitle: const Text(
              'Com o app aberto e o PC na rede. Ao reabrir, sincroniza se o tempo já passou.'),
          trailing: DropdownButton<int>(
            value: snapshot.data,
            items: [
              for (final option in _options.entries)
                DropdownMenuItem(value: option.key, child: Text(option.value)),
            ],
            onChanged: (minutes) {
              if (minutes != null) syncService.setSyncInterval(minutes);
            },
          ),
        );
      },
    );
  }
}
