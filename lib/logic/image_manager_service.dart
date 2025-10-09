import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'image_service.dart';

/// Serviço para gerenciar as imagens da aplicação.
/// Responsável por encontrar imagens órfãs (não referenciadas em nenhuma nota)
/// e fornecer estatísticas de uso de armazenamento.
class ImageManagerService extends ChangeNotifier {
  final GtdRepository _repository;
  final ImageService _imageService;

  ImageManagerService(this._repository, this._imageService);

  /// Retorna a lista de nomes de arquivos de imagens órfãs.
  Future<List<String>> getOrphanedImages() async {
    final allNotes = await _repository.getAll();
    final imagesDir = await _imageService.getImagesDirectory();

    if (!await imagesDir.exists()) {
      return [];
    }

    final allFilesInDir = (await imagesDir.list().toList())
        .whereType<File>()
        .map((f) => f.path.split(Platform.pathSeparator).last)
        .toSet();

    final referencedImages = <String>{};
    for (final note in allNotes) {
      if (note.description != null && note.description!.contains('"image"')) {
        try {
          final List<dynamic> delta = jsonDecode(note.description!);
          for (final op in delta) {
            if (op is Map && op.containsKey('insert') && op['insert'] is Map) {
              final insert = op['insert'];
              if (insert.containsKey('image')) {
                final imageData = insert['image'].toString();
                // Se é apenas o nome do arquivo (novo formato)
                if (!imageData.contains('/') && !imageData.contains('\\')) {
                  referencedImages.add(imageData);
                } else {
                  // Formato antigo (caminho completo) - extrair nome
                  final imageName = imageData.split(Platform.pathSeparator).last.split('/').last;
                  referencedImages.add(imageName);
                }
                debugPrint('🔍 Imagem referenciada encontrada: $imageData -> ${referencedImages.last}');
              }
            }
          }
        } catch (e) {
          debugPrint("❌ Erro ao decodificar delta da nota ${note.id}: $e");
        }
      }
    }

    return allFilesInDir.difference(referencedImages).toList();
  }

  /// Exclui uma lista de imagens órfãs.
  Future<void> deleteOrphanedImages(List<String> orphans) async {
    for (final imageName in orphans) {
      try {
        final imagePath = await _imageService.getImagePath(imageName);
        final file = File(imagePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        debugPrint("Erro ao deletar imagem órfã $imageName: $e");
      }
    }
    notifyListeners();
  }

  /// Calcula o tamanho total, em bytes, de todas as imagens armazenadas.
  Future<int> getTotalImagesSize() async {
    final imagesDir = await _imageService.getImagesDirectory();
    if (!await imagesDir.exists()) return 0;

    int totalSize = 0;
    final files = (await imagesDir.list().toList()).whereType<File>();
    for (final file in files) {
      totalSize += await file.length();
    }
    return totalSize;
  }
}
