import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/interfaces.dart';
import '../utils/platform_utils.dart';
import 'qr_code_screen.dart';
import 'qr_code_scan_screen.dart';

class SyncHomeScreen extends StatelessWidget {
  const SyncHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Consome a interface, que agora é fornecida corretamente
    final syncService = context.watch<ISyncService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sincronização'),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (PlatformUtils.isDesktop()) ...[
              ElevatedButton(
                onPressed: () {
                  syncService.isServerRunning
                      ? syncService.stopServer()
                      : syncService.startServer();
                },
                child: Text(syncService.isServerRunning
                    ? 'Parar Servidor'
                    : 'Iniciar Servidor'),
              ),
              if (syncService.isServerRunning)
                ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const QrCodeScreen()));
                  },
                  child: const Text('Mostrar QR Code'),
                ),
            ],
            if (PlatformUtils.isMobile()) ...[
              ElevatedButton(
                onPressed: () {
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const QrCodeScanScreen()));
                },
                child: const Text('Escanear QR Code'),
              ),
              if (syncService.isConnected)
                ElevatedButton(
                  onPressed:
                      syncService.isSyncing ? null : () => syncService.performSync(),
                  child: Text(
                      syncService.isSyncing ? 'Sincronizando...' : 'Sincronizar Agora'),
                ),
            ],
            const SizedBox(height: 20),
            Consumer<ISyncService>(
              builder: (context, service, child) {
                return Text(service.isConnected
                    ? 'Conectado a ${service.connectedServerIp}'
                    : 'Desconectado');
              },
            ),
          ],
        ),
      ),
    );
  }
}

