import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:path/path.dart' as p;
import 'image_service.dart';

/// Custom embed builder para FlutterQuill que resolve caminhos de imagem
/// baseado na plataforma atual (Windows/Android)
class CustomImageEmbedBuilder extends EmbedBuilder {
  final ImageService _imageService;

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
      debugPrint('🖼️ CUSTOM_IMAGE_BUILDER: Resolvendo imagem UUID: $imageData');
      return FutureBuilder<String>(
        future: _imageService.getImagePath(imageData),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            debugPrint('🔄 CUSTOM_IMAGE_BUILDER: Aguardando resolução do caminho para: $imageData');
            return const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          
          if (snapshot.hasError || !snapshot.hasData) {
            debugPrint('❌ CUSTOM_IMAGE_BUILDER: Erro ao resolver caminho para $imageData: ${snapshot.error}');
            return Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade100,
                border: Border.all(color: Colors.red),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.broken_image, color: Colors.red),
                  const SizedBox(width: 8),
                  Text('Imagem não encontrada: $imageData'),
                ],
              ),
            );
          }
          
          final imagePath = snapshot.data!;
          final imageFile = File(imagePath);
          debugPrint('✅ CUSTOM_IMAGE_BUILDER: Caminho resolvido para $imageData: $imagePath');
          
          return FutureBuilder<bool>(
            future: imageFile.exists(),
            builder: (context, existsSnapshot) {
              if (existsSnapshot.connectionState == ConnectionState.waiting) {
                return const CircularProgressIndicator();
              }
              
              if (existsSnapshot.data != true) {
                debugPrint('❌ CUSTOM_IMAGE_BUILDER: Arquivo não existe no caminho: $imagePath');
                return Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade100,
                    border: Border.all(color: Colors.orange),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.image_not_supported, color: Colors.orange),
                      const SizedBox(width: 8),
                      Text('Arquivo não existe: $imageData'),
                    ],
                  ),
                );
              }
              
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
                      imageFile,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error, color: Colors.red),
                              Text('Erro ao carregar: $imageData'),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    }
    
    // Formato antigo (caminho completo) - manter compatibilidade
    else if (imageData is String) {
      final imageFile = File(imageData);
      return FutureBuilder<bool>(
        future: imageFile.exists(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const CircularProgressIndicator();
          }
          
          if (snapshot.data != true) {
            // Tentar extrair o nome do arquivo e usar o novo sistema
            final fileName = p.basename(imageData);
            return FutureBuilder<String>(
              future: _imageService.getImagePath(fileName),
              builder: (context, pathSnapshot) {
                if (pathSnapshot.hasData) {
                  final newImageFile = File(pathSnapshot.data!);
                  return FutureBuilder<bool>(
                    future: newImageFile.exists(),
                    builder: (context, existsSnapshot) {
                      if (existsSnapshot.data == true) {
                        return Image.file(newImageFile);
                      }
                      return Container(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.broken_image, color: Colors.red),
                            Text('Imagem não encontrada: $fileName'),
                          ],
                        ),
                      );
                    },
                  );
                }
                return Container(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image, color: Colors.red),
                      Text('Imagem não encontrada: ${p.basename(imageData)}'),
                    ],
                  ),
                );
              },
            );
          }
          
          return GestureDetector(
            onTap: readOnly ? null : () => _showImageDialog(context, imageData),
            child: Container(
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(imageFile, fit: BoxFit.contain),
              ),
            ),
          );
        },
      );
    }
    
    // Fallback para outros tipos de dados
    return Container(
      padding: const EdgeInsets.all(8),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error, color: Colors.red),
          Text('Formato de imagem não suportado'),
        ],
      ),
    );
  }

  void _showImageDialog(BuildContext context, String imagePath) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Stack(
          children: [
            Center(
              child: Image.file(
                File(imagePath),
                fit: BoxFit.contain,
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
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
}