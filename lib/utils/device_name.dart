import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('notas/device');

/// Nome deste aparelho, como a pessoa o reconhece.
Future<String> getDeviceName() async {
  if (Platform.isAndroid) {
    try {
      final name = await _channel.invokeMethod<String>('name');
      if (name != null && name.trim().isNotEmpty) return name;
    } catch (_) {
      // Sem o canal nativo, usa o nome genérico
    }
    return 'Celular Android';
  }
  return Platform.localHostname;
}
