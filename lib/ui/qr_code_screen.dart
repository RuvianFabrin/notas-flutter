import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/interfaces.dart';
import '../logic/network_service.dart';
import '../logic/sync_address.dart';

class QrCodeScreen extends StatefulWidget {
  const QrCodeScreen({super.key});

  @override
  State<QrCodeScreen> createState() => _QrCodeScreenState();
}

class _QrCodeScreenState extends State<QrCodeScreen> {
  String? _qrData;
  bool _isLoading = true;
  String? _error;
  String? _ipAddress;
  final TextEditingController _ipController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _generateQrData();
  }

  @override
  void dispose() {
    _ipController.dispose();
    super.dispose();
  }

  Future<void> _generateQrData({String? manualIp}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final syncService = context.read<ISyncService>();
      final networkService = NetworkService();
      final ip = manualIp ?? await networkService.getLocalIp();
      final port = syncService.connectedServerPort;
      // Adicione mais debug aqui
      debugPrint('🔍 IP detectado: $ip');
      debugPrint('🔍 Porta do servidor: $port');
      debugPrint('🔍 Servidor está rodando: ${syncService.isServerRunning}');
      
      final code = syncService.accessCode;
      if (ip != null && port != null && code != null) {
        setState(() {
          _ipAddress = ip;
          _qrData = SyncAddress(ip, port, code).toQrData();
          _ipController.text = ip;
        });
      } else {
        setState(() {
          _error = 'IP: $ip, Porta: $port - Verifique se o servidor está rodando';
        });
      }
    } catch (e) {
      print('Erro no QR: $e');
      setState(() {
        _error = 'Ocorreu um erro: ${e.toString()}';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _renewCode() async {
    final syncService = context.read<ISyncService>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gerar um código novo?'),
        content: const Text(
            'Os celulares já conectados perdem o acesso até escanear o novo QR Code.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Gerar código'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await syncService.renewAccessCode();
    if (mounted) await _generateQrData(manualIp: _ipAddress);
  }

  void _showManualIpDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Inserir IP Manualmente'),
        content: TextField(
          controller: _ipController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Endereço IP',
            hintText: '192.168.1.9',
          ),
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _generateQrData(manualIp: _ipController.text);
            },
            child: const Text('Gerar QR Code'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final syncService = context.read<ISyncService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('QR Code do Servidor'),
        actions: [
          IconButton(
            icon: const Icon(Icons.key),
            onPressed: _renewCode,
            tooltip: 'Gerar código novo',
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: _showManualIpDialog,
            tooltip: 'Inserir IP Manualmente',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _generateQrData(),
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: Center(
        child: _isLoading
            ? const CircularProgressIndicator()
            : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_ipAddress != null)
                        Card(
                          margin: const EdgeInsets.all(16),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              children: [
                                const Text(
                                  "IP do Servidor:",
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 8),
                                SelectableText(
                                  _ipAddress!,
                                  style:
                                      Theme.of(context).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                    "Porta: ${syncService.connectedServerPort}"),
                              ],
                            ),
                          ),
                        ),
                      if (_qrData != null)
                        QrImageView(
                          data: _qrData!,
                          version: QrVersions.auto,
                          size: 250.0,
                          // Fundo branco para a câmera ler também no tema escuro
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                        ),
                      const SizedBox(height: 24),
                      const Text(
                        'Escaneie com o app Notas do celular.\n'
                        'Quem tiver este QR Code pode ler e alterar suas notas.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
      ),
    );
  }
}
