import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/interfaces.dart';

/// No PC, mostra o pedido de conexão por cima de qualquer tela.
class PairRequestOverlay extends StatelessWidget {
  const PairRequestOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<ISyncService>();
    final request = sync.pendingPairRequest;
    return Stack(
      children: [
        child,
        if (request != null) ...[
          const ModalBarrier(dismissible: false, color: Colors.black54),
          AlertDialog(
            icon: const Icon(Icons.phonelink_ring),
            title: Text('Permitir "${request.name}"?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'Este aparelho quer se conectar para ler e alterar suas notas. '
                    'Confira se o celular mostra o mesmo número:'),
                const SizedBox(height: 16),
                Text(request.number,
                    style: Theme.of(context).textTheme.headlineMedium),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => sync.answerPairRequest(false),
                child: const Text('Recusar'),
              ),
              FilledButton(
                onPressed: () => sync.answerPairRequest(true),
                child: const Text('Permitir'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
