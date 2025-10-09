import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../data/interfaces.dart';

class QrCodeScanScreen extends StatefulWidget {
  const QrCodeScanScreen({super.key});

  @override
  State<QrCodeScanScreen> createState() => _QrCodeScanScreenState();
}

class _QrCodeScanScreenState extends State<QrCodeScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );
  
  bool _isProcessing = false;
  String? _lastScannedCode;
  String? _errorMessage;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _processQrCode(String code) async {
    // Evita processar o mesmo código múltiplas vezes
    if (_isProcessing || code == _lastScannedCode) return;
    
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _lastScannedCode = code;
    });

    debugPrint('QR Code detectado: $code');

    try {
      final uri = Uri.tryParse(code);
      
      if (uri == null) {
        setState(() {
          _errorMessage = 'QR Code inválido: não é uma URL válida';
          _isProcessing = false;
        });
        return;
      }

      if (!uri.hasScheme || uri.host.isEmpty || uri.port == 0) {
        setState(() {
          _errorMessage = 'QR Code inválido: URL incompleta (Host: ${uri.host}, Porta: ${uri.port})';
          _isProcessing = false;
        });
        debugPrint('URL inválida - Host: ${uri.host}, Port: ${uri.port}');
        return;
      }

      // Pausa o scanner para evitar múltiplas leituras
      await _controller.stop();

      final syncService = context.read<ISyncService>();
      debugPrint('🔍 Tentando conectar em: ${uri.host}:${uri.port}');
      debugPrint('🔍 URL completa escaneada: $code');
      
      final success = await syncService.connect(uri.host, uri.port);
      debugPrint('🔍 Resultado da conexão: $success');

      if (success && mounted) {
        // Mostra feedback de sucesso antes de fechar
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Conectado a ${uri.host}:${uri.port}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
        
        // Aguarda um pouco para o usuário ver o feedback
        await Future.delayed(const Duration(milliseconds: 500));
        
        if (mounted) {
          Navigator.pop(context, true);
        }
      } else if (mounted) {
        setState(() {
          _errorMessage = 'Não foi possível conectar ao servidor ${uri.host}:${uri.port}';
          _isProcessing = false;
          _lastScannedCode = null; // Permite tentar novamente o mesmo código
        });
        
        // Reinicia o scanner após falha
        await _controller.start();
      }
    } catch (e) {
      debugPrint('Erro ao processar QR Code: $e');
      if (mounted) {
        setState(() {
          _errorMessage = 'Erro ao processar QR Code: ${e.toString()}';
          _isProcessing = false;
          _lastScannedCode = null;
        });
        
        // Reinicia o scanner após erro
        await _controller.start();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escanear QR Code'),
        actions: [
          IconButton(
            icon: ValueListenableBuilder(
              valueListenable: _controller.torchState,
              builder: (context, state, child) {
                switch (state) {
                  case TorchState.off:
                    return const Icon(Icons.flash_off, color: Colors.grey);
                  case TorchState.on:
                    return const Icon(Icons.flash_on, color: Colors.yellow);
                }
              },
            ),
            onPressed: () => _controller.toggleTorch(),
            tooltip: 'Flash',
          ),
          IconButton(
            icon: const Icon(Icons.switch_camera),
            onPressed: () => _controller.switchCamera(),
            tooltip: 'Trocar Câmera',
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              final List<Barcode> barcodes = capture.barcodes;
              if (barcodes.isNotEmpty) {
                final String? code = barcodes.first.rawValue;
                debugPrint('Barcode detectado: $code');
                if (code != null && code.isNotEmpty) {
                  _processQrCode(code);
                }
              }
            },
          ),
          
          // Overlay com instruções
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Aponte a câmera para o QR Code exibido no PC',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  if (_isProcessing) ...[
                    const SizedBox(height: 12),
                    const CircularProgressIndicator(color: Colors.white),
                    const SizedBox(height: 8),
                    const Text(
                      'Conectando ao servidor...',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
          ),
          
          // Mensagem de erro
          if (_errorMessage != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error, color: Colors.white),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () {
                        setState(() {
                          _errorMessage = null;
                          _lastScannedCode = null;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
          
          // Guia visual de área de scan
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(
                  color: _isProcessing ? Colors.green : Colors.white,
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Stack(
                children: [
                  // Cantos destacados
                  Positioned(
                    top: 0,
                    left: 0,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                          left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                          right: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                          left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                          right: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}