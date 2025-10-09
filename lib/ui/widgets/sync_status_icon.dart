import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/interfaces.dart';
import '../../utils/platform_utils.dart';
import '../settings_sync_screen.dart';

/// Widget que exibe o ícone de sincronização com cor baseada no status da conexão.
/// Verde: conectado (Windows ou Android)
/// Vermelho: erro de conexão
/// Azul: servidor rodando (Windows)
/// Cinza: sem tentativa de conexão
class SyncStatusIcon extends StatelessWidget {
  const SyncStatusIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ISyncService>(
      builder: (context, syncService, child) {
        Color iconColor = _getIconColor(syncService);
        
        return IconButton(
          icon: Icon(
            Icons.sync_alt,
            color: iconColor,
          ),
          onPressed: () {
            print('📱 SYNC_ICON: Ícone de sync pressionado!');
            print('📱 SYNC_ICON: Navegando para SettingsSyncScreen...');
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const SettingsSyncScreen()),
            );
          },
          tooltip: _getTooltipText(syncService),
        );
      },
    );
  }

  /// Determina a cor do ícone baseada no status da sincronização
  Color _getIconColor(ISyncService syncService) {
    if (PlatformUtils.isDesktop()) {
      // Lógica para Windows/Desktop
      if (syncService.isServerRunning) {
        return Colors.green; // Servidor rodando
      } else {
        return Colors.red; // Servidor parado
      }
    } else {
      // Lógica para Android/Mobile
      if (syncService.isConnected) {
        return Colors.green; // Conectado ao PC
      } else {
        return Colors.red; // Desconectado/erro
      }
    }
  }

  /// Retorna o texto do tooltip baseado no status
  String _getTooltipText(ISyncService syncService) {
    if (PlatformUtils.isDesktop()) {
      if (syncService.isServerRunning) {
        return 'Servidor ativo - Configurações de Sincronização';
      } else {
        return 'Servidor parado - Configurações de Sincronização';
      }
    } else {
      if (syncService.isConnected) {
        return 'Conectado - Configurações de Sincronização';
      } else {
        return 'Desconectado - Configurações de Sincronização';
      }
    }
  }
}