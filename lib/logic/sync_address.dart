/// Endereço do servidor de sincronização, como vai no QR Code.
///
/// O código de acesso fica depois do "#": essa parte nunca é enviada pela rede
/// se alguém abrir o endereço em um navegador.
class SyncAddress {
  const SyncAddress(this.host, this.port, this.code);

  final String host;
  final int port;
  final String code;

  static SyncAddress? tryParse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.host.isEmpty ||
        !uri.hasPort ||
        uri.fragment.isEmpty) {
      return null;
    }
    return SyncAddress(uri.host, uri.port, uri.fragment);
  }

  String toQrData() => 'http://$host:$port/#$code';
}
