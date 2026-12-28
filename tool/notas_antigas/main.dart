// Recebe as notas dos apps antigos do celular. Não faz parte do Notas.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gtd_plus/logic/network_service.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'receiver.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final target = Platform.environment['NOTAS_DESTINO']!;
  final phone = Platform.environment['NOTAS_CELULAR']!;
  final ip = (await NetworkService().getLocalIp())!;
  final receivers = [
    for (final name in ['notas_sync', 'gtd_plus'])
      OldNotesReceiver(
          name: name, folder: Directory('$target/$name'), allowedIp: phone),
  ];
  for (final (i, receiver) in receivers.indexed) {
    await receiver.start(8091 + i);
  }
  runApp(MaterialApp(
    title: 'Receber notas antigas',
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      appBar: AppBar(title: const Text('Receber notas antigas')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 24,
          runSpacing: 24,
          children: [
            for (final receiver in receivers) ReceiverCard(receiver, ip),
          ],
        ),
      ),
    ),
  ));
}

class ReceiverCard extends StatelessWidget {
  const ReceiverCard(this.receiver, this.ip, {super.key});

  final OldNotesReceiver receiver;
  final String ip;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 340,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ListenableBuilder(
            listenable: receiver,
            builder: (context, _) => Column(
              children: [
                Text('App antigo: ${receiver.name}',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                QrImageView(
                  data: 'http://$ip:${receiver.port}',
                  size: 260,
                  backgroundColor: Colors.white,
                ),
                const SizedBox(height: 12),
                Text(receiver.entities.isNotEmpty
                    ? '✅ Notas recebidas'
                    : receiver.connected
                        ? 'Conectado. Agora toque em "Enviar para PC".'
                        : 'Esperando o celular…'),
                const SizedBox(height: 8),
                Text('Notas: ${receiver.noteCount}\n'
                    'Na lixeira: ${receiver.trashCount}\n'
                    'Tarefas e outros itens: ${receiver.otherCount}\n'
                    'Imagens: ${receiver.images.length}'),
                if (receiver.error != null)
                  Text(receiver.error!,
                      style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
