import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

/// Um serviço simples para gerenciar o diretório de imagens.
/// Centraliza a lógica de obtenção do caminho para a pasta de imagens,
/// garantindo que o caminho seja consistente em toda a aplicação.
class ImageService {
  static const String _imagesDirName = 'gtd_images';

  Future<Directory> getImagesDirectory() async {
    final docDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(p.join(docDir.path, _imagesDirName));
    debugPrint('📁 IMAGE_SERVICE: Diretório base: ${docDir.path}');
    debugPrint('📁 IMAGE_SERVICE: Diretório de imagens: ${imagesDir.path}');
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
      debugPrint('📁 IMAGE_SERVICE: Diretório criado: ${imagesDir.path}');
    }
    return imagesDir;
  }

  /// Retorna o caminho completo para um arquivo de imagem com base no nome do arquivo.
  Future<String> getImagePath(String fileName) async {
    debugPrint('🔍 IMAGE_SERVICE: Resolvendo caminho para: $fileName');
    final dir = await getImagesDirectory();
    final fullPath = p.join(dir.path, fileName);
    debugPrint('✅ IMAGE_SERVICE: Caminho completo: $fullPath');
    final file = File(fullPath);
    final exists = await file.exists();
    debugPrint('📄 IMAGE_SERVICE: Arquivo existe: $exists');
    return fullPath;
  }
}
