import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../logic/image_manager_service.dart';
import 'package:intl/intl.dart';

/// Tela para gerenciar as imagens salvas pela aplicação.
/// Mostra estatísticas e permite a limpeza de imagens não utilizadas.
class ImageSettingsScreen extends StatefulWidget {
  const ImageSettingsScreen({super.key});

  @override
  State<ImageSettingsScreen> createState() => _ImageSettingsScreenState();
}

class _ImageSettingsScreenState extends State<ImageSettingsScreen> {
  late Future<Map<String, dynamic>> _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = _fetchStats();
  }

  Future<Map<String, dynamic>> _fetchStats() async {
    final manager = context.read<ImageManagerService>();
    final orphans = await manager.getOrphanedImages();
    final totalSize = await manager.getTotalImagesSize();
    return {
      'orphans': orphans,
      'totalSize': totalSize,
    };
  }

  void _refreshStats() {
    setState(() {
      _statsFuture = _fetchStats();
    });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return "0 B";
    const suffixes = ["B", "KB", "MB", "GB", "TB"];
    var i = (bytes.toString().length - 1) ~/ 3;
    return '${(bytes / (1 << (i * 10))).toStringAsFixed(2)} ${suffixes[i]}';
  }

  void _cleanOrphans(List<String> orphans) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar Limpeza'),
        content: Text(
            'Você tem certeza que deseja excluir ${orphans.length} imagem(ns) não utilizada(s)? Esta ação não pode ser desfeita.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Excluir')),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final manager = context.read<ImageManagerService>();
      await manager.deleteOrphanedImages(orphans);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Imagens órfãs excluídas com sucesso!')),
      );
      _refreshStats();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gerenciamento de Imagens'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshStats,
            tooltip: 'Atualizar Estatísticas',
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _statsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erro ao carregar dados: ${snapshot.error}'));
          }

          final stats = snapshot.data!;
          final List<String> orphans = stats['orphans'];
          final int totalSize = stats['totalSize'];

          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.image),
                  title: const Text('Tamanho Total das Imagens'),
                  subtitle: Text(_formatBytes(totalSize)),
                ),
              ),
              Card(
                child: ListTile(
                  leading: Icon(
                    orphans.isEmpty ? Icons.check_circle : Icons.warning,
                    color: orphans.isEmpty ? Colors.green : Colors.orange,
                  ),
                  title: const Text('Imagens Órfãs'),
                  subtitle: Text(
                      '${orphans.length} imagem(ns) não referenciada(s) em nenhuma nota.'),
                ),
              ),
              const SizedBox(height: 24),
              if (orphans.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () => _cleanOrphans(orphans),
                  icon: const Icon(Icons.cleaning_services),
                  label: const Text('Limpar Imagens Órfãs'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
