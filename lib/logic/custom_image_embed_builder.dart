import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'image_service.dart';

/// Custom embed builder para FlutterQuill que resolve caminhos de imagem
/// baseado na plataforma atual (Windows/Android) com cache para performance
class CustomImageEmbedBuilder extends EmbedBuilder {
  final ImageService _imageService;
  
  // Cache para evitar resolução repetida de imagens
  static final Map<String, String> _pathCache = {};
  static final Map<String, bool> _existsCache = {};

  CustomImageEmbedBuilder(this._imageService);

  @override
  String get key => 'image';

  @override
  Widget build(
    BuildContext context,
    EmbedContext embedContext,
  ) {
    final node = embedContext.node;
    final readOnly = embedContext.readOnly;
    final imageData = node.value.data;
    
    // Se imageData é apenas o nome do arquivo (novo formato)
    if (imageData is String && !imageData.contains('/') && !imageData.contains('\\')) {
      // Verificar cache primeiro para evitar rebuilds
      if (_pathCache.containsKey(imageData) && _existsCache.containsKey(imageData)) {
        final cachedPath = _pathCache[imageData]!;
        final cachedExists = _existsCache[imageData]!;
        
        if (cachedExists) {
          return _buildImageWidget(context, cachedPath, readOnly);
        } else {
          return _buildErrorWidget('Arquivo não existe: $imageData', Colors.orange);
        }
      }
      
      // Só debug na primeira resolução
      debugPrint('🖼️ CUSTOM_IMAGE_BUILDER: Resolvendo imagem UUID (primeira vez): $imageData');
      
      return FutureBuilder<String>(
        future: _resolveAndCacheImagePath(imageData),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          
          if (snapshot.hasError || !snapshot.hasData) {
            return _buildErrorWidget('Imagem não encontrada: $imageData', Colors.red);
          }
          
          final imagePath = snapshot.data!;
          return _buildImageWidget(context, imagePath, readOnly);
        },
      );
    }
    
    // Formato legado com caminho completo
    final imagePath = imageData.toString();
    final imageFile = File(imagePath);
    
    return FutureBuilder<bool>(
      future: imageFile.exists(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const CircularProgressIndicator();
        }
        
        if (snapshot.data != true) {
          return _buildErrorWidget('Arquivo não existe: $imagePath', Colors.orange);
        }
        
        return _buildImageWidget(context, imagePath, readOnly);
      },
    );
  }

  // Método para resolver e cachear caminho da imagem
  Future<String> _resolveAndCacheImagePath(String imageData) async {
    try {
      final path = await _imageService.getImagePath(imageData);
      final file = File(path);
      final exists = await file.exists();
      
      // Cache dos resultados
      _pathCache[imageData] = path;
      _existsCache[imageData] = exists;
      
      if (!exists) {
        throw Exception('Arquivo não existe: $path');
      }
      
      return path;
    } catch (e) {
      // Cache do erro também
      _existsCache[imageData] = false;
      throw e;
    }
  }
  
  // Widget para exibir erro
  Widget _buildErrorWidget(String message, Color color) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image, color: color),
          const SizedBox(width: 8),
          Flexible(child: Text(message, style: TextStyle(color: color))),
        ],
      ),
    );
  }
  
  // Widget para exibir imagem
  Widget _buildImageWidget(BuildContext context, String imagePath, bool readOnly) {
    return GestureDetector(
      onTap: readOnly ? null : () => _showImageDialog(context, imagePath),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            File(imagePath),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              return _buildErrorWidget('Erro ao carregar imagem', Colors.red);
            },
          ),
        ),
      ),
    );
  }

  // Diálogo para visualizar imagem em tamanho maior
  void _showImageDialog(BuildContext context, String imagePath) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: double.infinity,
                height: double.infinity,
                color: Colors.black.withOpacity(0.7),
              ),
            ),
            Center(
              child: Container(
                margin: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(imagePath),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 40,
              right: 40,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 30),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool get expanded => false;
}

/// Embed builder customizado para o FlutterQuill que salva apenas nomes de arquivos
class CustomQuillEmbedBuilder {
  static List<EmbedBuilder> getEditorBuilders(ImageService imageService) {
    return [
      CustomImageEmbedBuilder(imageService),
      // Adicione outros embeds personalizados aqui se necessário
    ];
  }
  
  /// Limpa o cache de imagens (útil quando imagens são movidas/deletadas)
  static void clearCache() {
    CustomImageEmbedBuilder._pathCache.clear();
    CustomImageEmbedBuilder._existsCache.clear();
  }
}