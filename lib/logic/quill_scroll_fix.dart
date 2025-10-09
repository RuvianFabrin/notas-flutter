import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

/// Classe utilitária para resolver problemas de scroll no QuillEditor
/// especialmente relacionados ao comportamento de scroll quando há imagens no editor
class QuillScrollFix {
  
  /// Aplica uma correção mais suave para problemas de scroll com imagens
  /// Focado em evitar apenas os saltos drásticos para o início
  static void preventImageScrollJump(
    quill.QuillController controller,
    ScrollController? scrollController,
  ) {
    if (scrollController == null) return;
    
    double? lastKnownGoodPosition;
    
    // Monitora scroll para manter posição conhecida
    scrollController.addListener(() {
      if (scrollController.hasClients) {
        // Atualiza a posição conhecida durante scroll normal
        final currentOffset = scrollController.offset;
        if (currentOffset > 0) {
          lastKnownGoodPosition = currentOffset;
        }
      }
    });
    
    DateTime? lastChangeTime;
    
    // Monitora mudanças no documento com delay maior para ser menos invasivo
    controller.addListener(() {
      lastChangeTime = DateTime.now();
      
      // Só aplica o fix após um período maior sem mudanças (500ms)
      Future.delayed(const Duration(milliseconds: 500), () {
        if (lastChangeTime != null && 
            DateTime.now().difference(lastChangeTime!).inMilliseconds >= 500 &&
            scrollController.hasClients && 
            lastKnownGoodPosition != null) {
          
          final currentOffset = scrollController.offset;
          
          // Detecta salto drástico APENAS se for realmente para o início absoluto (< 10px)
          // E a diferença for muito significativa (> 500px)
          if (currentOffset < 10 && 
              lastKnownGoodPosition! > 500 && 
              (lastKnownGoodPosition! - currentOffset).abs() > 500) {
            
            // Restaura suavemente apenas se não houve mudanças recentes
            if (scrollController.hasClients) {
              scrollController.jumpTo(lastKnownGoodPosition!);
            }
          }
        }
      });
    });
  }
  
  /// Cria um ScrollController customizado com comportamento melhorado para imagens
  static ScrollController createImageAwareScrollController() {
    return ScrollController(
      // Configuração que pode ajudar com o comportamento do scroll
      keepScrollOffset: true,
      // Posição inicial no topo
      initialScrollOffset: 0.0,
    );
  }
  
  /// Configuração customizada do QuillEditorConfig para melhor comportamento com imagens
  static quill.QuillEditorConfig createImageFriendlyConfig({
    required EdgeInsets padding,
    required Iterable<quill.EmbedBuilder> embedBuilders,
    quill.DefaultStyles? customStyles,
    Widget Function(BuildContext, dynamic)? contextMenuBuilder,
    FocusNode? focusNode,
    bool autoFocus = false,
    Function(PointerDownEvent, FocusNode)? onTapOutside,
  }) {
    return quill.QuillEditorConfig(
      padding: padding,
      embedBuilders: embedBuilders,
      customStyles: customStyles,
      contextMenuBuilder: contextMenuBuilder,
      autoFocus: autoFocus,
      scrollable: true,
      onTapOutside: onTapOutside,
      // Configurações específicas para melhorar o comportamento com imagens
      scrollBottomInset: 0, // Evita scroll extra no final
      // Outras configurações que podem ajudar
      enableSelectionToolbar: true,
      enableInteractiveSelection: true,
      showCursor: true,
    );
  }
}