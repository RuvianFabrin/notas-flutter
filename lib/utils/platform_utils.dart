import 'dart:io';
import 'package:flutter/foundation.dart';

class PlatformUtils {
  /// Verifica se está rodando em desktop (Windows, macOS, Linux)
  static bool isDesktop() {
    return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  }

  /// Verifica se está rodando em mobile (Android, iOS)
  static bool isMobile() {
    return Platform.isAndroid || Platform.isIOS;
  }

  /// Verifica se está rodando na web
  static bool isWeb() {
    return kIsWeb;
  }

  /// Verifica se está rodando no Windows
  static bool isWindows() {
    return Platform.isWindows;
  }

  /// Verifica se está rodando no Android
  static bool isAndroid() {
    return Platform.isAndroid;
  }

  /// Verifica se está rodando no iOS
  static bool isIOS() {
    return Platform.isIOS;
  }

  /// Verifica se está rodando no macOS
  static bool isMacOS() {
    return Platform.isMacOS;
  }

  /// Verifica se está rodando no Linux
  static bool isLinux() {
    return Platform.isLinux;
  }

  /// Retorna o nome da plataforma atual
  static String getPlatformName() {
    if (kIsWeb) return 'Web';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Desconhecido';
  }

  /// Retorna um identificador único do dispositivo baseado na plataforma
  static String getDeviceId() {
    if (Platform.isWindows) {
      // No Windows, você poderia usar o nome do computador
      return Platform.localHostname;
    } else if (Platform.isAndroid || Platform.isIOS) {
      // Em mobile, você usaria um plugin como device_info_plus
      return 'mobile_${Platform.operatingSystem}_${DateTime.now().millisecondsSinceEpoch}';
    }
    return 'device_${Platform.operatingSystem}';
  }

  /// Verifica se a plataforma suporta servidor HTTP
  static bool supportsHttpServer() {
    return isDesktop();
  }

  /// Verifica se a plataforma suporta scanner de QR Code
  static bool supportsQrScanner() {
    return isMobile();
  }

  /// Verifica se a plataforma suporta geração de QR Code
  static bool supportsQrGeneration() {
    return isDesktop();
  }

  /// Retorna a porta padrão baseada na plataforma
  static int getDefaultPort() {
    if (isDesktop()) {
      return 8080; // Servidor HTTP
    }
    return 0; // Mobile não precisa de porta
  }

  /// Verifica se pode acessar arquivo do sistema
  static bool canAccessFileSystem() {
    return !kIsWeb;
  }

  /// Retorna o separador de caminho baseado na plataforma
  static String getPathSeparator() {
    return Platform.pathSeparator;
  }

  /// Verifica se está em modo debug
  static bool isDebugMode() {
    return kDebugMode;
  }

  /// Verifica se está em modo release
  static bool isReleaseMode() {
    return kReleaseMode;
  }

  /// Retorna informações da versão do sistema operacional
  static String getOSVersion() {
    return Platform.operatingSystemVersion;
  }

  /// Verifica se a plataforma suporta notificações
  static bool supportsNotifications() {
    return isMobile() || isDesktop();
  }

  /// Verifica se a plataforma suporta descoberta de rede
  static bool supportsNetworkDiscovery() {
    return !kIsWeb;
  }

  /// Retorna configurações específicas da plataforma
  static Map<String, dynamic> getPlatformConfig() {
    return {
      'platform': getPlatformName(),
      'isDesktop': isDesktop(),
      'isMobile': isMobile(),
      'isWeb': isWeb(),
      'supportsServer': supportsHttpServer(),
      'supportsQrScanner': supportsQrScanner(),
      'supportsQrGeneration': supportsQrGeneration(),
      'defaultPort': getDefaultPort(),
      'canAccessFileSystem': canAccessFileSystem(),
      'pathSeparator': getPathSeparator(),
      'isDebug': isDebugMode(),
      'osVersion': getOSVersion(),
      'deviceId': getDeviceId(),
    };
  }

  /// Verifica compatibilidade entre duas plataformas
  static bool areCompatible(String platform1, String platform2) {
    final desktop = ['Windows', 'macOS', 'Linux'];
    final mobile = ['Android', 'iOS'];
    
    return (desktop.contains(platform1) && mobile.contains(platform2)) ||
           (mobile.contains(platform1) && desktop.contains(platform2));
  }

  /// Retorna configurações de rede baseadas na plataforma
  static Map<String, dynamic> getNetworkConfig() {
    return {
      'isServer': isDesktop(),
      'isClient': isMobile(),
      'defaultPort': isDesktop() ? 8080 : null,
      'supportsDiscovery': !kIsWeb,
      'requiresQrCode': isMobile(),
      'canGenerateQrCode': isDesktop(),
    };
  }
}