import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Descoberta de PCs na rede local, adaptada do projeto Áudio Local.
///
/// O celular pergunta "quem está aí?" por UDP e cada PC com o servidor ligado
/// responde direto a ele. Como só o PC escuta o grupo, o Android não precisa de
/// permissão especial nem gasta bateria com o app parado.
const pcDiscoveryPort = 47970;
const defaultSyncPort = 8085;
final _group = InternetAddress('224.0.0.172');
const _appTag = 'notas-sync';

/// Remove quebras e caracteres de controle de um nome vindo da rede.
String cleanDeviceName(Object? name) {
  final text = '${name ?? ''}'
      .replaceAll(
          RegExp(r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u2069]'),
          ' ')
      .trim();
  if (text.isEmpty) return 'Sem nome';
  return text.runes.length > 40
      ? '${String.fromCharCodes(text.runes.take(40))}…'
      : text;
}

/// Um PC encontrado na rede.
class FoundPc {
  const FoundPc(
      {required this.id,
      required this.name,
      required this.host,
      required this.port});

  final String id;
  final String name;
  final String host;
  final int port;

  /// O que o PC conta de si. O código de acesso nunca vai aqui.
  static String describe(String id, String name, int port) =>
      jsonEncode({'app': _appTag, 'id': id, 'name': name, 'port': port});

  static FoundPc? tryParse(List<int> bytes, String host) {
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map;
      final id = data['id'], port = data['port'];
      if (data['app'] != _appTag || id is! String || id.isEmpty) return null;
      if (port is! int || port < 1 || port > 65535) return null;
      return FoundPc(
          id: id, name: cleanDeviceName(data['name']), host: host, port: port);
    } catch (_) {
      return null;
    }
  }
}

/// No PC: responde aos celulares que procuram.
class PcResponder {
  RawDatagramSocket? _socket;

  Future<void> start(String description, {int port = pcDiscoveryPort}) async {
    stop();
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port,
        reuseAddress: true);
    _socket = socket;
    for (final interface
        in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      try {
        socket.joinMulticast(_group, interface);
      } catch (_) {
        // Interface sem multicast: o broadcast ainda chega
      }
    }
    final reply = utf8.encode(description);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null || !_isQuestion(datagram.data)) return;
      try {
        socket.send(reply, datagram.address, datagram.port);
      } catch (_) {
        // O celular pode já ter saído da rede
      }
    }, onError: (_) {});
  }

  void stop() {
    _socket?.close();
    _socket = null;
  }

  static final _question = utf8.encode(jsonEncode({'app': _appTag, 'find': 1}));

  static bool _isQuestion(List<int> data) {
    if (data.length != _question.length) return false;
    for (var i = 0; i < data.length; i++) {
      if (data[i] != _question[i]) return false;
    }
    return true;
  }
}

/// No celular: procura os PCs.
class PcFinder {
  const PcFinder({this.port = pcDiscoveryPort, this.targets});

  final int port;

  /// Endereços a perguntar. Null usa o grupo e o broadcast da rede.
  final List<InternetAddress>? targets;

  Future<List<FoundPc>> find(
      {Duration wait = const Duration(milliseconds: 1500)}) async {
    final found = <String, FoundPc>{};
    final sockets = <(RawDatagramSocket, List<InternetAddress>)>[];
    try {
      for (final address in await _localAddresses()) {
        try {
          final socket = await RawDatagramSocket.bind(address, 0);
          socket.broadcastEnabled = true;
          socket.listen((event) {
            if (event != RawSocketEvent.read) return;
            final datagram = socket.receive();
            if (datagram == null) return;
            final pc = FoundPc.tryParse(datagram.data, datagram.address.address);
            if (pc != null) found.putIfAbsent(pc.id, () => pc);
          }, onError: (_) {});
          sockets.add((socket, targets ?? [_group, ..._broadcastOf(address)]));
        } catch (_) {
          // Endereço que sumiu: segue nas outras interfaces
        }
      }
      // UDP pode se perder: pergunta três vezes
      for (var attempt = 0; attempt < 3; attempt++) {
        for (final (socket, addresses) in sockets) {
          for (final address in addresses) {
            try {
              socket.send(PcResponder._question, address, port);
            } catch (_) {
              // Rede sem suporte a este tipo de envio
            }
          }
        }
        await Future.delayed(wait ~/ 3);
      }
    } finally {
      for (final (socket, _) in sockets) {
        socket.close();
      }
    }
    return found.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Reserva para redes que bloqueiam UDP: pergunta por HTTP a cada endereço
  /// da rede. Só é usada quando a pessoa está procurando na tela.
  Future<List<FoundPc>> scan(
      {List<String>? hosts, int port = defaultSyncPort}) async {
    final queue = hosts?.toList() ??
        {
          for (final address in await _localAddresses())
            if (_isPrivate(address))
              for (var i = 1; i < 255; i++)
                '${address.address.substring(0, address.address.lastIndexOf('.'))}.$i',
        }.toList();
    final found = <String, FoundPc>{};
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 600);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final host = queue.removeLast();
        try {
          final request = await client.getUrl(Uri.http('$host:$port', '/device'));
          final response =
              await request.close().timeout(const Duration(seconds: 1));
          final bytes = <int>[];
          await for (final chunk
              in response.timeout(const Duration(seconds: 1))) {
            bytes.addAll(chunk);
            if (bytes.length > 1024) break;
          }
          final pc = FoundPc.tryParse(bytes, host);
          if (pc != null) found.putIfAbsent(pc.id, () => pc);
        } catch (_) {
          // Quase todos os endereços não respondem
        }
      }
    }

    await Future.wait([for (var i = 0; i < 48; i++) worker()]);
    client.close(force: true);
    return found.values.toList();
  }

  Future<List<InternetAddress>> _localAddresses() async {
    if (targets != null) return [InternetAddress.anyIPv4];
    final interfaces =
        await NetworkInterface.list(type: InternetAddressType.IPv4);
    final addresses = [for (final i in interfaces) ...i.addresses];
    return addresses.isEmpty ? [InternetAddress.anyIPv4] : addresses;
  }

  static List<InternetAddress> _broadcastOf(InternetAddress address) {
    final everyone = InternetAddress('255.255.255.255');
    if (address == InternetAddress.anyIPv4) return [everyone];
    final raw = address.rawAddress;
    return [everyone, InternetAddress('${raw[0]}.${raw[1]}.${raw[2]}.255')];
  }

  static bool _isPrivate(InternetAddress address) {
    final raw = address.rawAddress;
    return raw[0] == 10 ||
        (raw[0] == 172 && raw[1] >= 16 && raw[1] < 32) ||
        (raw[0] == 192 && raw[1] == 168);
  }
}

/// Pedido de um celular, à espera de alguém permitir no PC.
class PairRequest {
  PairRequest(this.name, this.number);

  final String name;

  /// Número mostrado nas duas telas, só para conferir que é o mesmo aparelho.
  final String number;
}

enum PairResult { allowed, denied, noAnswer, busy, cancelled, failed }
