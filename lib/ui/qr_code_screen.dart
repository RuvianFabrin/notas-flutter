import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/interfaces.dart';
import '../logic/network_service.dart';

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
      
      if (ip != null && port != null) {
        setState(() {
          _ipAddress = ip;
          _qrData = 'http://$ip:$port';
          _ipController.text = ip;
        });
        debugPrint('🔍 QR Code gerado: $_qrData');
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
                        ),
                      const SizedBox(height: 24),
                      const Text(
                        "Aponte a câmera do seu celular para escanear.",
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
      ),
    );
  }
}
