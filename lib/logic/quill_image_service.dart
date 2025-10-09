import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'image_service.dart';

/// Serviço para gerenciar inserção de imagens no FlutterQuill
/// Salva apenas o nome do arquivo, não o caminho completo
class QuillImageService {
  final ImageService _imageService;
  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();

  QuillImageService(this._imageService);

  /// Insere uma imagem no QuillController salvando apenas o nome do arquivo
  Future<void> insertImageFromGallery(QuillController controller) async {
    try {
      final XFile? image = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (image == null) return;

      await _insertImage(controller, image);
    } catch (e) {
      debugPrint('Erro ao selecionar imagem da galeria: $e');
      rethrow;
    }
  }

  /// Insere uma imagem da câmera no QuillController
  Future<void> insertImageFromCamera(QuillController controller) async {
    try {
      final XFile? image = await _imagePicker.pickImage(source: ImageSource.camera);
      if (image == null) return;

      await _insertImage(controller, image);
    } catch (e) {
      debugPrint('Erro ao capturar imagem da câmera: $e');
      rethrow;
    }
  }

  /// Processa e insere a imagem no controller
  Future<void> _insertImage(QuillController controller, XFile image) async {
    try {
      // Gera um nome único para a imagem
      final extension = p.extension(image.path);
      final uniqueName = 'img_${_uuid.v4()}$extension';

      // Copia a imagem para o diretório de imagens da aplicação
      final targetPath = await _imageService.getImagePath(uniqueName);
      final imageFile = File(image.path);
      await imageFile.copy(targetPath);

      // Insere no QuillController usando apenas o nome do arquivo
      final index = controller.selection.baseOffset;
      final length = controller.selection.extentOffset - index;

      controller.replaceText(
        index,
        length,
        BlockEmbed.image(uniqueName), // Apenas o nome do arquivo!
        TextSelection.collapsed(offset: index + 1),
      );

      debugPrint('✅ Imagem inserida: $uniqueName');
    } catch (e) {
      debugPrint('❌ Erro ao inserir imagem: $e');
      rethrow;
    }
  }

  /// Migra uma imagem do formato antigo (caminho completo) para o novo formato (apenas nome)
  /// Útil para converter notas existentes
  Future<String?> migrateImagePath(String oldPath) async {
    try {
      final oldFile = File(oldPath);
      if (!await oldFile.exists()) {
        return null;
      }

      // Gera um novo nome único
      final extension = p.extension(oldPath);
      final uniqueName = 'img_${_uuid.v4()}$extension';

      // Copia para o diretório correto com o novo nome
      final newPath = await _imageService.getImagePath(uniqueName);
      await oldFile.copy(newPath);

      debugPrint('🔄 Imagem migrada: $oldPath -> $uniqueName');
      return uniqueName;
    } catch (e) {
      debugPrint('❌ Erro ao migrar imagem: $e');
      return null;
    }
  }

  /// Verifica se uma descrição contém imagens com caminhos antigos que precisam ser migrados
  bool needsMigration(String? description) {
    if (description == null || description.isEmpty) return false;
    
    try {
      final parsed = jsonDecode(description);
      if (parsed is! List) return false;
      
      for (final op in parsed) {
        if (op is Map && op.containsKey('insert') && op['insert'] is Map) {
          final insert = op['insert'];
          if (insert.containsKey('image')) {
            final imageData = insert['image'].toString();
            // Se contém / ou \ é um caminho completo que precisa migração
            if (imageData.contains('/') || imageData.contains('\\')) {
              return true;
            }
          }
        }
      }
      return false;
    } catch (e) {
      debugPrint('❌ Erro ao verificar necessidade de migração: $e');
      return false;
    }
  }

  /// Migra uma descrição substituindo caminhos completos por nomes de arquivo
  Future<String?> migrateDescription(String? description) async {
    if (description == null || description.isEmpty || !needsMigration(description)) {
      return description;
    }

    try {
      final parsed = jsonDecode(description);
      if (parsed is! List) return description;
      
      bool hasChanges = false;
      
      for (final op in parsed) {
        if (op is Map && op.containsKey('insert') && op['insert'] is Map) {
          final insert = op['insert'];
          if (insert.containsKey('image')) {
            final imageData = insert['image'].toString();
            
            // Se é um caminho completo, tentar migrar
            if (imageData.contains('/') || imageData.contains('\\')) {
              final newImageName = await migrateImagePath(imageData);
              if (newImageName != null) {
                insert['image'] = newImageName;
                hasChanges = true;
                debugPrint('🔄 Migrou imagem: $imageData -> $newImageName');
              }
            }
          }
        }
      }

      if (hasChanges) {
        final newDescription = jsonEncode(parsed);
        debugPrint('✅ Descrição migrada com sucesso');
        return newDescription;
      }

      return description;
    } catch (e) {
      debugPrint('❌ Erro ao migrar descrição: $e');
      return description;
    }
  }
}