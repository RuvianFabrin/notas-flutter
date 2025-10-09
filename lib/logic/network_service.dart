import 'dart:io';

class NetworkService {
  /// Obtém o melhor IP local não loopback, preferencialmente IP de rede privada (192.x, 10.x, 172.x)
  Future<String?> getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        print('Interface: ${interface.name}');
        for (final addr in interface.addresses) {
          print('  IP: ${addr.address}, Loopback: ${addr.isLoopback}');
        }
      }
      // Procura IP privado real
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          final ip = addr.address;
          if (!addr.isLoopback &&
              (ip.startsWith('192.') ||
                  ip.startsWith('10.') ||
                  ip.startsWith('172.'))) {
            return ip;
          }
        }
      }
      // Fallback: retorna primeiro IP não-loopback
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback) {
            return addr.address;
          }
        }
      }
    } catch (e) {
      print('Erro ao obter IP local: $e');
    }
    return null;
  }
}
