import 'package:flutter/material.dart';
import 'package:gtd_plus/ui/settings_sync_screen.dart';
import 'package:provider/provider.dart';
import '../data/interfaces.dart'; // ALTERADO: Usar a interface
import '../logic/settings_service.dart';
import '../utils/platform_utils.dart';
import 'qr_code_scan_screen.dart';
import 'qr_code_screen.dart';
// import 'onedrive_backup_page.dart'; // Crie esta página depois

class SyncPage extends StatelessWidget {
  const SyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sincronização e Backup'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildLocalSyncCard(context),
            const SizedBox(height: 16),
            _buildOneDriveCard(context),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalSyncCard(BuildContext context) {
    final syncService = context.watch<ISyncService>(); // ALTERADO: Consumir a interface
    final isDesktop = PlatformUtils.isDesktop();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sincronização Local (PC ↔️ Android)', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              isDesktop 
              ? 'Inicie o servidor para permitir que seu Android conecte e sincronize as notas.'
              : 'Conecte-se ao seu PC para sincronizar as notas e imagens.'
            ),
            const SizedBox(height: 16),
             if(isDesktop)
              isDesktopActions(syncService, context)
            else
              isMobileActions(syncService, context),
          ],
        ),
      ),
    );
  }
   Widget isDesktopActions(ISyncService syncService, BuildContext context) {
    return Column(
      children: [
        if (syncService.isServerRunning) ...[  
           Text('Servidor rodando em: ${syncService.connectedServerIp ?? "..."}:${syncService.connectedServerPort ?? "..."}', style: const TextStyle(color: Colors.green)),
           FutureBuilder<bool>(
             future: context.read<SettingsService>().getAutoStartServer(),
             builder: (context, snapshot) {
               if (snapshot.data == true) {
                 return const Text(
                   '🚀 Iniciado automaticamente',
                   style: TextStyle(color: Colors.blue, fontSize: 12),
                 );
               }
               return const SizedBox.shrink();
             },
           ),
        ] else
           const Text('Servidor parado.', style: TextStyle(color: Colors.red)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            ElevatedButton.icon(
              onPressed: syncService.isServerRunning ? null : syncService.startServer,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Iniciar'),
            ),
            ElevatedButton.icon(
              onPressed: !syncService.isServerRunning ? null : syncService.stopServer,
              icon: const Icon(Icons.stop),
              label: const Text('Parar'),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            ),
            ElevatedButton.icon(
              onPressed: !syncService.isServerRunning ? null : () {
                 Navigator.push(context, MaterialPageRoute(builder: (_) => const QrCodeScreen()));
              },
              icon: const Icon(Icons.qr_code),
              label: const Text('QR Code'),
            ),
          ],
        ),
      ],
    );
  }

  Widget isMobileActions(ISyncService syncService, BuildContext context) {
    return Column(
      children: [
        if(syncService.isConnected)
          Text('Conectado a: ${syncService.connectedServerIp}', style: const TextStyle(color: Colors.green))
        else
          const Text('Desconectado.', style: TextStyle(color: Colors.red)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
             ElevatedButton.icon(
              onPressed: syncService.isConnected ? null : () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const QrCodeScanScreen()));
              },
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Conectar'),
            ),
             ElevatedButton.icon(
              // CORRIGIDO: Chamar o método correto
              onPressed: !syncService.isConnected ? null : syncService.performSync,
              icon: syncService.isSyncing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator()) : const Icon(Icons.sync),
              label: Text(syncService.isSyncing ? 'Sincronizando' : 'Sincronizar'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOneDriveCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Backup na Nuvem', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('Salve uma cópia de segurança de suas notas e imagens no OneDrive.'),
            const SizedBox(height: 16),
            Center(
              child: ElevatedButton.icon(
                onPressed: () {
                  // Navegar para a tela de configurações, onde o backup é gerenciado
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsSyncScreen()));
                },
                icon: const Icon(Icons.cloud_upload),
                label: const Text('Configurar Backup'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

