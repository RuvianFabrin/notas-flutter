import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/interfaces.dart';
import '../logic/pc_discovery.dart';
import 'qr_code_scan_screen.dart';

/// No celular, lista os PCs da rede pelo nome e pede para conectar.
class FindPcScreen extends StatefulWidget {
  const FindPcScreen({super.key});

  @override
  State<FindPcScreen> createState() => _FindPcScreenState();
}

class _FindPcScreenState extends State<FindPcScreen> {
  late final ISyncService _sync = context.read<ISyncService>();
  List<FoundPc> _pcs = [];
  bool _searching = false;
  FoundPc? _asking;
  String _number = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    if (_asking != null) _sync.cancelPairing();
    super.dispose();
  }

  Future<void> _search() async {
    if (_searching) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    final pcs = await _sync.findPcs();
    if (!mounted) return;
    setState(() {
      _searching = false;
      _pcs = pcs;
    });
  }

  Future<void> _ask(FoundPc pc) async {
    setState(() {
      _asking = pc;
      _number = '${1000 + Random.secure().nextInt(9000)}';
      _error = null;
    });
    final result = await _sync.requestPairing(pc, _number);
    if (!mounted) return;
    if (result == PairResult.allowed) {
      _asking = null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Conectado a ${pc.name}. As notas vão sincronizar sozinhas.'),
        backgroundColor: Colors.green,
      ));
      Navigator.pop(context);
      return;
    }
    setState(() {
      _asking = null;
      _error = switch (result) {
        PairResult.denied => '${pc.name} recusou a conexão.',
        PairResult.noAnswer => 'Ninguém respondeu em ${pc.name}. Tente de novo.',
        PairResult.busy =>
          '${pc.name} não pode atender agora. Espere um pouco e tente de novo.',
        PairResult.failed => 'Não foi possível falar com ${pc.name}.',
        PairResult.cancelled || PairResult.allowed => null,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conectar ao PC'),
        actions: [
          if (_asking == null)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Procurar de novo',
              onPressed: _searching ? null : _search,
            ),
        ],
      ),
      body: _asking == null ? _buildList() : _buildWaiting(_asking!),
    );
  }

  Widget _buildWaiting(FoundPc pc) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Text('Clique em "Permitir" em ${pc.name}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            const Text('O PC deve mostrar este número:'),
            Text(_number, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 24),
            TextButton(
                onPressed: _sync.cancelPairing, child: const Text('Cancelar')),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (_searching) const LinearProgressIndicator(),
        for (final pc in _pcs)
          Card(
            child: ListTile(
              leading: const Icon(Icons.computer),
              title: Text(pc.name),
              subtitle: Text(pc.host),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _ask(pc),
            ),
          ),
        if (_pcs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              _searching
                  ? 'Procurando PCs na rede...'
                  : 'Nenhum PC encontrado.\n\nNo PC, abra o Notas e toque em '
                      '"Iniciar Servidor". Os dois precisam estar na mesma rede.',
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 16),
        TextButton.icon(
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Usar o QR Code'),
          onPressed: () => Navigator.pushReplacement(context,
              MaterialPageRoute(builder: (_) => const QrCodeScanScreen())),
        ),
      ],
    );
  }
}
