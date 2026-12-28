import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:provider/provider.dart';
import '../data/models.dart';
import '../logic/conflict_copy.dart';
import '../logic/gtd_service.dart';
import '../logic/image_service.dart';
import '../logic/custom_image_embed_builder.dart';
import '../logic/quill_image_service.dart';
import '../logic/quill_scroll_fix.dart';

class UnifiedEditor extends StatefulWidget {
  final Entity entity;
  final bool isNewItem;

  static final Set<_UnifiedEditorState> _openEditors = {};

  /// Salva o que estiver pendente nos editores abertos, antes de fechar o app.
  /// Retorna false se alguma gravação falhou.
  static Future<bool> saveOpenEditors() async {
    final results = await Future.wait(
        _openEditors.toList().map((editor) => editor.saveChanges()));
    return results.every((saved) => saved);
  }

  const UnifiedEditor({
    super.key,
    required this.entity,
    required this.isNewItem,
  });

  @override
  State<UnifiedEditor> createState() => _UnifiedEditorState();
}

class _UnifiedEditorState extends State<UnifiedEditor>
    with WidgetsBindingObserver {
  late TextEditingController titleController;
  late EntityType currentType;
  late List<String> tags;
  late TextEditingController tagInputController;
  final FocusNode tagFocusNode = FocusNode();
  final FocusNode editorFocusNode = FocusNode();
  List<String> allAvailableTags = [];
  quill.QuillController? quillController;
  bool isSaving = false;
  bool hasChanges = false;
  // Última versão gravada da entidade, para comparação
  late Entity _initialEntity;
  // Conteúdo do editor na última gravação
  String? _savedContent;
  // Hashtags que estavam no texto na última gravação
  Set<String> _savedHashtags = {};
  // Se a nota já existe no banco (uma nota nova só é criada uma vez)
  late bool _isPersisted;
  // Gravação em andamento, para nunca haver duas ao mesmo tempo
  Future<bool>? _saveInProgress;
  bool _isLeaving = false;
  late GtdService _service;
  
  // Serviços para gerenciamento de imagens
  late ImageService _imageService;
  late QuillImageService _quillImageService;
  
  Timer? _autoSaveTimer;
  late ScrollController _editorScrollController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    UnifiedEditor._openEditors.add(this);
    _service = context.read<GtdService>();
    _isPersisted = !widget.isNewItem;
    _initialEntity = widget.entity;
    _service.addListener(_adoptSyncedVersion);
    titleController = TextEditingController(text: widget.entity.title);
    currentType = widget.entity.type;
    tags = List.from(widget.entity.tags);
    
    // Inicializar campo de pesquisa vazio
    tagInputController = TextEditingController();
    print('🔍 Campo de pesquisa inicializado');
    
    // Inicializar serviços de imagem usando Provider
    _imageService = context.read<ImageService>();
    _quillImageService = QuillImageService(_imageService);
    
    // Criar ScrollController customizado para melhor comportamento com imagens
    _editorScrollController = QuillScrollFix.createImageAwareScrollController();
    
    initializeQuillController();
    _savedContent = _currentContent;
    _savedHashtags = _extractHashtagsFromQuillText();
    allAvailableTags = _service.allTags.toList();
    
    titleController.addListener(onChanged);
    
    // Configurar foco inicial no editor após o build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _migrateImagesIfNeeded();
      _requestEditorFocus();
    });
  }

  void onChanged() {
    // Debounce mais longo para reduzir verificações durante digitação
    _maxWaitTimer ??= Timer(const Duration(seconds: 10), () {
      _maxWaitTimer = null;
      if (mounted) _preserveFocus(saveChanges);
    });
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        _checkChanges();
      }
    });
  }
  
  Timer? _debounceTimer;

  // Garante um salvamento periódico mesmo para quem digita sem parar
  Timer? _maxWaitTimer;
  
  String? get _currentContent => quillController == null
      ? null
      : jsonEncode(quillController!.document.toDelta().toJson());

  bool get _hasUnsavedChanges =>
      titleController.text != _initialEntity.title ||
      _currentContent != _savedContent ||
      !listEquals(tags, _initialEntity.tags);

  void _checkChanges() {
    final currentChanges = _hasUnsavedChanges;
    if (currentChanges != hasChanges) {
      setState(() {
        hasChanges = currentChanges;
      });
    }
    if (currentChanges) {
      _startAutoSaveTimer();
    } else {
      _cancelAutoSaveTimer();
    }
  }

  void _startAutoSaveTimer([Duration delay = const Duration(seconds: 2)]) {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(delay, () {
      if (mounted) _preserveFocus(saveChanges);
    });
  }

  void _cancelAutoSaveTimer() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
  }
  
  // Método para dar foco inicial ao editor
  void _requestEditorFocus() {
    if (mounted && editorFocusNode.canRequestFocus) {
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          editorFocusNode.requestFocus();
          // Posicionar o cursor no final do texto se houver conteúdo
          if (quillController != null && quillController!.document.length > 1) {
            final length = quillController!.document.length - 1;
            quillController!.updateSelection(
              TextSelection.collapsed(offset: length),
              quill.ChangeSource.local,
            );
          }
        }
      });
    }
  }
  
  // Método para manter foco durante operações assíncronas
  void _preserveFocus(VoidCallback operation) {
    final hadFocus = editorFocusNode.hasFocus;
    final cursorPosition = quillController?.selection;
    
    operation();
    
    // Só restaura foco se realmente perdeu e não estava fazendo scroll
    if (hadFocus && mounted) {
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted && !editorFocusNode.hasFocus && !isSaving) {
          editorFocusNode.requestFocus();
          
          // Restaura posição do cursor se ainda é válida
          if (cursorPosition != null && quillController != null) {
            quillController!.updateSelection(
              cursorPosition, 
              quill.ChangeSource.local
            );
          }
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // O Android pode encerrar o app em segundo plano sem avisar
    if (state != AppLifecycleState.resumed) saveChanges();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _service.removeListener(_adoptSyncedVersion);
    _maxWaitTimer?.cancel();
    UnifiedEditor._openEditors.remove(this);
    titleController.removeListener(onChanged);
    quillController?.removeListener(onChanged);
    // Se a tela foi removida sem passar pelo "voltar", salva o que faltou
    if (!_isLeaving && _hasUnsavedChanges) {
      _saveAfterDispose();
    }
    titleController.dispose();
    tagInputController.dispose();
    tagFocusNode.dispose();
    editorFocusNode.dispose();
    _editorScrollController.dispose();
    quillController?.dispose();
    _cancelAutoSaveTimer();
    _debounceTimer?.cancel();
    super.dispose();
  }

  void initializeQuillController() {
    if (quillController != null) return;
    
    try {
      if (widget.entity.description != null && widget.entity.description!.isNotEmpty) {
        final doc = quill.Document.fromJson(jsonDecode(widget.entity.description!));
        quillController = quill.QuillController(
          document: doc,
          selection: const TextSelection.collapsed(offset: 0),
        );
      } else {
        quillController = quill.QuillController.basic();
      }
    } catch (e) {
      quillController = quill.QuillController.basic();
      if (widget.entity.description != null && widget.entity.description!.isNotEmpty) {
        quillController!.document.insert(0, widget.entity.description!);
      }
    }
    
    quillController?.addListener(onChanged);
    
    // Aplicar fix suave para problemas de scroll com imagens
    if (quillController != null) {
      QuillScrollFix.preventImageScrollJump(quillController!, _editorScrollController);
    }
  }

  /// Grava as alterações pendentes. Retorna false se não conseguiu.
  /// Se já houver uma gravação em andamento, espera por ela, que também
  /// inclui o que for digitado enquanto isso.
  Future<bool> saveChanges() {
    return _saveInProgress ??=
        _saveUntilUpToDate().whenComplete(() => _saveInProgress = null);
  }

  Future<bool> _saveUntilUpToDate() async {
    var success = true;
    while (mounted && _hasUnsavedChanges) {
      _cancelAutoSaveTimer();
      _maxWaitTimer?.cancel();
      _maxWaitTimer = null;
      if (!isSaving) setState(() => isSaving = true);
      try {
        await _persist(_buildUpdatedEntity());
      } catch (e) {
        debugPrint('❌ Erro ao salvar a nota: $e');
        success = false;
        break;
      }
    }
    if (mounted) {
      setState(() {
        isSaving = false;
        hasChanges = _hasUnsavedChanges;
      });
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível salvar. Tentando de novo...'),
            backgroundColor: Colors.red,
          ),
        );
        _startAutoSaveTimer(const Duration(seconds: 5));
      }
    }
    return success;
  }

  /// Junta em uma entidade tudo o que está na tela agora.
  Entity _buildUpdatedEntity() {
    _syncTagsWithQuillContent();
    return _initialEntity.copyWith(
      title: titleController.text,
      description: _currentContent,
      type: currentType,
      tags: List<String>.from(tags),
    );
  }

  /// Traz para o editor o que chegou pela sincronização, para que continuar
  /// escrevendo aqui não apague o que foi feito em outro aparelho.
  void _adoptSyncedVersion() {
    if (!mounted || _saveInProgress != null || !_isPersisted) return;
    final stored = _service.findById(_initialEntity.id);
    if (stored == null || stored.isDeleted) return;

    final contentChanged = stored.title != _initialEntity.title ||
        stored.description != _initialEntity.description ||
        !listEquals(stored.tags, _initialEntity.tags);
    if (contentChanged && _hasUnsavedChanges) {
      // O que está sendo escrito vale; aproveita só fixação, cor e senha.
      // Ao salvar, a versão recebida é guardada como cópia de conflito.
      _initialEntity = stored.copyWith(
        title: _initialEntity.title,
        description: _initialEntity.description,
        tags: _initialEntity.tags,
      );
      return;
    }
    _initialEntity = stored;
    if (!contentChanged) return;

    final quill.Document document;
    try {
      document = quill.Document.fromJson(jsonDecode(stored.description!));
    } catch (e) {
      debugPrint('❌ Conteúdo sincronizado não pôde ser aberto: $e');
      return;
    }
    final cursor = quillController!.selection.baseOffset;
    quillController!.document = document;
    quillController!.updateSelection(
      TextSelection.collapsed(offset: cursor.clamp(0, document.length - 1)),
      quill.ChangeSource.local,
    );
    titleController.text = stored.title;
    tags = List.from(stored.tags);
    _savedContent = _currentContent;
    _savedHashtags = _extractHashtagsFromQuillText();
    setState(() {});
  }

  /// Se a nota mudou em outro aparelho enquanto era editada aqui, guarda a
  /// versão de lá como cópia antes de gravar a daqui por cima.
  Future<void> _keepSyncedVersion(Entity edited) async {
    final stored = _service.findById(edited.id);
    if (stored == null ||
        stored.isDeleted ||
        hasSameContent(stored, _initialEntity) ||
        hasSameContent(stored, edited)) {
      return;
    }
    final copy = conflictCopyOf(stored);
    if (_service.findById(copy.id) == null) await _service.createEntity(copy);
  }

  Future<void> _persist(Entity entity) async {
    final hashtags = _extractHashtagsFromQuillText();
    if (_isPersisted) {
      await _keepSyncedVersion(entity);
      await _service.updateEntity(entity);
    } else {
      await _service.createEntity(entity);
      _isPersisted = true;
    }
    _initialEntity = entity;
    _savedContent = entity.description;
    _savedHashtags = hashtags;
  }

  void _saveAfterDispose() async {
    // Copia o conteúdo antes que os controllers sejam descartados
    final entity = _buildUpdatedEntity();
    try {
      await _saveInProgress;
      await _persist(entity);
    } catch (e) {
      debugPrint('❌ Erro ao salvar a nota ao fechar: $e');
    }
  }

  Future<void> _leave() async {
    if (_isLeaving) return;
    _isLeaving = true;
    final navigator = Navigator.of(context);
    if (!await saveChanges()) {
      if (!mounted) return;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Não foi possível salvar'),
          content: const Text('Se sair agora, as últimas alterações serão perdidas.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Sair sem salvar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Continuar editando'),
            ),
          ],
        ),
      );
      if (discard != true) {
        _isLeaving = false;
        return;
      }
    }
    if (mounted) navigator.pop();
  }

  void deleteItem() async {
    final navigator = Navigator.of(context);
    final service = context.read<GtdService>();

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar Exclusão'),
        content: const Text('Você tem certeza que deseja excluir este item?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirm ?? false) {
      await service.deleteEntity(widget.entity.id);
      if (mounted) {
        navigator.pop();
      }
    }
  }

  void markAsDone() async {
    final navigator = Navigator.of(context);
    final service = context.read<GtdService>();

    final updatedEntity = widget.entity.copyWith(
      status: EntityStatus.done,
    );

    await service.updateEntity(updatedEntity);
    if (mounted) {
      navigator.pop();
    }
  }

  void addTag(String tag) {
    final trimmedTag = tag.trim().replaceAll(',', '');
    print('🏷️ Tentando adicionar tag: "$trimmedTag"');
    
    if (trimmedTag.isNotEmpty && !tags.contains(trimmedTag)) {
      setState(() {
        tags.add(trimmedTag);
        print('✅ Tag adicionada: $trimmedTag, Total: ${tags.length}');
        onChanged();
      });
    } else {
      print('❌ Tag não adicionada: ${trimmedTag.isEmpty ? "vazia" : "já existe"}');
    }
  }

  void removeTag(String tag) {
    setState(() {
      tags.remove(tag);
      onChanged();
    });
  }
  
  // Restauração: Migração de imagens se necessário
  Future<void> _migrateImagesIfNeeded() async {
    if (_quillImageService.needsMigration(_initialEntity.description)) {
      try {
        final migratedDescription = await _quillImageService.migrateDescription(_initialEntity.description);
        if (migratedDescription != null && migratedDescription != _initialEntity.description) {
          // Atualizar o controller com a descrição migrada
          if (quillController != null) {
            quillController!.dispose();
          }
          
          final doc = quill.Document.fromJson(jsonDecode(migratedDescription));
          quillController = quill.QuillController(
            document: doc,
            selection: const TextSelection.collapsed(offset: 0),
          );
          quillController?.addListener(onChanged);
          
          // Marcar como alterado para salvar a migração
          setState(() {
            hasChanges = true;
          });
          
          debugPrint('✅ Imagens migradas com sucesso no editor');
        }
      } catch (e) {
        debugPrint('❌ Erro na migração de imagens: $e');
      }
    }
  }
  

  
  Set<String> _extractHashtagsFromQuillText() {
    if (quillController == null) return {};
    
    try {
      // Obter texto plano do Quill
      final plainText = quillController!.document.toPlainText();
      
      // Regex para encontrar hashtags: # seguido de letras, números ou _
      final hashtagRegex = RegExp(r'#([a-zA-Z0-9_\u00C0-\u017F]+)');
      final matches = hashtagRegex.allMatches(plainText);
      
      // Extrair apenas o texto da hashtag (sem o #)
      final hashtags = matches
          .map((match) => match.group(1)!) // group(1) é o conteúdo sem #
          .where((tag) => tag.isNotEmpty)
          .toSet();
      
      print('🏷️ Hashtags encontradas no texto: $hashtags');
      return hashtags;
    } catch (e) {
      print('❌ Erro ao extrair hashtags: $e');
      return {};
    }
  }
  
  void _syncTagsWithQuillContent() {
    // Troca as hashtags do texto e mantém as tags que não vieram dele
    final hashtags = _extractHashtagsFromQuillText();
    tags = {
      ...tags.where((tag) => !_savedHashtags.contains(tag)),
      ...hashtags,
    }.toList();
    
    print('🏷️ Tags finais processadas no salvamento: $tags');
  }
  
  void _searchInEditor(String searchTerm) {
    if (quillController == null || searchTerm.isEmpty) return;
    
    try {
      // Obter texto plano do editor
      final plainText = quillController!.document.toPlainText();
      
      // Procurar termo (case insensitive)
      final searchIndex = plainText.toLowerCase().indexOf(searchTerm.toLowerCase());
      
      if (searchIndex != -1) {
        // Mover cursor para a posição encontrada e selecionar o texto
        quillController!.updateSelection(
          TextSelection(
            baseOffset: searchIndex,
            extentOffset: searchIndex + searchTerm.length,
          ),
          quill.ChangeSource.local,
        );
        
        print('🔍 Texto encontrado na posição $searchIndex: "$searchTerm"');
      } else {
        print('🔍 Texto não encontrado: "$searchTerm"');
      }
    } catch (e) {
      print('❌ Erro na pesquisa: $e');
    }
  }
  

  
  Future<void> _insertImageFromGallery() async {
    if (quillController == null) return;
    
    try {
      await _quillImageService.insertImageFromGallery(quillController!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao inserir imagem: $e')),
        );
      }
    }
  }
  
  Future<void> _insertImageFromCamera() async {
    if (quillController == null) return;
    
    try {
      await _quillImageService.insertImageFromCamera(quillController!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao capturar imagem: $e')),
        );
      }
    }
  }

  // Menu flutuante customizado para o QuillEditor
  Widget buildCustomQuillContextMenu(BuildContext context, dynamic state) {
    if (!Platform.isAndroid) {
      return const SizedBox.shrink();
    }
    final anchors = state.contextMenuAnchors;
    int lineNumber = 1;
    if (quillController != null && quillController!.selection.isValid) {
      final selection = quillController!.selection;
      final plainText = quillController!.document.toPlainText();
      final before = plainText.substring(0, selection.baseOffset.clamp(0, plainText.length));
      lineNumber = '\n'.allMatches(before).length + 1;
    }
    final double offsetY = (lineNumber <= 3) ? 100 : -1;
    final customAnchors = TextSelectionToolbarAnchors(
      primaryAnchor: anchors.primaryAnchor + Offset(0, offsetY),
      secondaryAnchor: anchors.secondaryAnchor != null
          ? anchors.secondaryAnchor! + Offset(0, offsetY)
          : null,
    );
    return AdaptiveTextSelectionToolbar(
      anchors: customAnchors,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 8,
              ),
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Negrito (toggle)
                IconButton(
                  icon: const Icon(Icons.format_bold, size: 20),
                  tooltip: 'Negrito',
                  onPressed: () {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && selection.isValid && !selection.isCollapsed) {
                      final attrs = quillController!.getSelectionStyle().attributes;
                      final isBold = attrs.containsKey(quill.Attribute.bold.key);
                      quillController!.formatSelection(isBold ? quill.Attribute.clone(quill.Attribute.bold, null) : quill.Attribute.bold);
                    }
                  },
                ),
                // Itálico (toggle)
                IconButton(
                  icon: const Icon(Icons.format_italic, size: 20),
                  tooltip: 'Itálico',
                  onPressed: () {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && selection.isValid && !selection.isCollapsed) {
                      final attrs = quillController!.getSelectionStyle().attributes;
                      final isItalic = attrs.containsKey(quill.Attribute.italic.key);
                      quillController!.formatSelection(isItalic ? quill.Attribute.clone(quill.Attribute.italic, null) : quill.Attribute.italic);
                    }
                  },
                ),
                // Sublinhado (toggle)
                IconButton(
                  icon: const Icon(Icons.format_underlined, size: 20),
                  tooltip: 'Sublinhado',
                  onPressed: () {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && selection.isValid && !selection.isCollapsed) {
                      final attrs = quillController!.getSelectionStyle().attributes;
                      final isUnderline = attrs.containsKey(quill.Attribute.underline.key);
                      quillController!.formatSelection(isUnderline ? quill.Attribute.clone(quill.Attribute.underline, null) : quill.Attribute.underline);
                    }
                  },
                ),
                // Copiar
                IconButton(
                  icon: const Icon(Icons.copy, size: 20),
                  tooltip: 'Copiar',
                  onPressed: () async {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && selection.isValid && !selection.isCollapsed) {
                      final selectedText = quillController!.document.getPlainText(selection.start, selection.end - selection.start);
                      await Clipboard.setData(ClipboardData(text: selectedText));
                    }
                  },
                ),
                // Colar
                IconButton(
                  icon: const Icon(Icons.paste, size: 20),
                  tooltip: 'Colar',
                  onPressed: () async {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final data = await Clipboard.getData('text/plain');
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && data?.text != null) {
                      quillController!.replaceText(selection.start, selection.end - selection.start, data!.text!, TextSelection.collapsed(offset: selection.start + data.text!.length));
                    }
                  },
                ),
                // Recortar
                IconButton(
                  icon: const Icon(Icons.cut, size: 20),
                  tooltip: 'Recortar',
                  onPressed: () async {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    final selection = quillController?.selection;
                    if (quillController != null && selection != null && selection.isValid && !selection.isCollapsed) {
                      final selectedText = quillController!.document.getPlainText(selection.start, selection.end - selection.start);
                      await Clipboard.setData(ClipboardData(text: selectedText));
                      quillController!.replaceText(selection.start, selection.end - selection.start, '', TextSelection.collapsed(offset: selection.start));
                    }
                  },
                ),
                // Selecionar tudo
                IconButton(
                  icon: const Icon(Icons.select_all, size: 20),
                  tooltip: 'Selecionar tudo',
                  onPressed: () {
                    FocusScope.of(context).requestFocus(editorFocusNode);
                    if (quillController != null) {
                      final len = quillController!.document.length;
                      quillController!.updateSelection(TextSelection(baseOffset: 0, extentOffset: len), quill.ChangeSource.local);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final defaultTextColor = Theme.of(context).textTheme.bodyMedium?.color;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        await _leave();
      },
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _buildSearchSection(),
        actions: [
          isSaving
              ? const Padding(
                  padding: EdgeInsets.all(12.0),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  icon: hasChanges
                      ? const Icon(Icons.save)
                      : const Icon(Icons.check, color: Colors.green),
                  color: hasChanges ? Theme.of(context).colorScheme.primary : Colors.green,
                  onPressed: hasChanges ? saveChanges : null,
                ),
        ],
      ),
      body: Column(
        children: [
          if (quillController != null) ...[
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // PRIMEIRO: Formatação básica (Bold, Italic, Sublinhado, Cores)
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.bold,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_bold,
                          ),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.italic,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_italic,
                          ),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.underline,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_underlined,
                          ),
                        ),
                        quill.QuillToolbarColorButton(
                          controller: quillController!,
                          isBackground: false,
                          options: const quill.QuillToolbarColorButtonOptions(
                            iconData: Icons.color_lens,
                          ),
                        ),
                        quill.QuillToolbarColorButton(
                          controller: quillController!,
                          isBackground: true,
                          options: const quill.QuillToolbarColorButtonOptions(
                            iconData: Icons.format_color_fill,
                          ),
                        ),
                        quill.QuillToolbarToggleCheckListButton(
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleCheckListButtonOptions(
                            iconData: Icons.check_box,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(width: 1, height: 20, color: Colors.grey[300]),
                        const SizedBox(width: 8),
                        // DEPOIS: Outros botões
                        quill.QuillToolbarFontFamilyButton(
                          controller: quillController!,
                          options: const quill.QuillToolbarFontFamilyButtonOptions(
                            items: {
                              'Inter': 'Inter',
                              'Serif': 'Serif',
                              'Verdana': 'Verdana',
                            },
                          ),
                        ),
                        quill.QuillToolbarFontSizeButton(
                          controller: quillController!,
                          options: const quill.QuillToolbarFontSizeButtonOptions(),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.ol,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_list_numbered,
                          ),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.ul,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_list_bulleted,
                          ),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.codeBlock,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.code,
                          ),
                        ),
                        quill.QuillToolbarToggleStyleButton(
                          attribute: quill.Attribute.blockQuote,
                          controller: quillController!,
                          options: const quill.QuillToolbarToggleStyleButtonOptions(
                            iconData: Icons.format_quote,
                          ),
                        ),
                        quill.QuillToolbarIndentButton(
                          controller: quillController!,
                          isIncrease: true,
                          options: const quill.QuillToolbarIndentButtonOptions(
                            iconData: Icons.format_indent_increase,
                          ),
                        ),
                        quill.QuillToolbarIndentButton(
                          controller: quillController!,
                          isIncrease: false,
                          options: const quill.QuillToolbarIndentButtonOptions(
                            iconData: Icons.format_indent_decrease,
                          ),
                        ),
                        quill.QuillToolbarSearchButton(
                          controller: quillController!,
                          options: const quill.QuillToolbarSearchButtonOptions(),
                        ),
                        quill.QuillToolbarClearFormatButton(
                          controller: quillController!,
                          options: const quill.QuillToolbarClearFormatButtonOptions(),
                        ),
                      ],
                    ),
                  ),
                ),
                // Botões customizados para imagens
                IconButton(
                  icon: const Icon(Icons.photo_library),
                  onPressed: () => _insertImageFromGallery(),
                  tooltip: 'Inserir imagem da galeria',
                ),
                IconButton(
                  icon: const Icon(Icons.camera_alt),
                  onPressed: () => _insertImageFromCamera(),
                  tooltip: 'Tirar foto',
                ),
              ],
            ),
            const Divider(height: 1),
          ],
          
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(
                left: 16.0, 
                right: 16.0, 
                bottom: 25.0, // Margem inferior para Android navigation bar
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (quillController != null)
                    Expanded(
                      child: quill.QuillEditor(
                        controller: quillController!,
                        focusNode: editorFocusNode,
                        scrollController: _editorScrollController,
                        config: quill.QuillEditorConfig(
                          autoFocus: true,
                          padding: const EdgeInsets.all(8),
                          embedBuilders: CustomQuillEmbedBuilder.getEditorBuilders(_imageService),
                          scrollable: true,
                          // Configurações para melhorar estabilidade com imagens
                          scrollBottomInset: 0,
                          scrollPhysics: const ClampingScrollPhysics(),
                          // Configuração para manter foco quando clica fora
                          onTapOutside: (event, focusNode) {
                            // Só remove foco se clicou verdadeiramente fora do editor
                            // Não remove foco durante operações de save ou outras operações internas
                            if (!isSaving) {
                              focusNode.unfocus();
                            }
                          },
                          customStyles: quill.DefaultStyles(
                            paragraph: quill.DefaultTextBlockStyle(
                              TextStyle(
                                fontSize: 16,
                                fontFamily: 'Inter',
                                color: defaultTextColor,
                              ),
                              const quill.HorizontalSpacing(0, 0),
                              const quill.VerticalSpacing(0, 0),
                              const quill.VerticalSpacing(0, 0),
                              null,
                            ),
                          ),
                          contextMenuBuilder: (context, state) =>
                            buildCustomQuillContextMenu(context, state),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildSearchSection() {
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0),
        child: TextField(
          controller: tagInputController, // Reutilizar o controller existente
          focusNode: tagFocusNode,
          decoration: const InputDecoration(
            hintText: 'Pesquisar no texto...',
            hintStyle: TextStyle(fontSize: 13),
            border: InputBorder.none,
            isCollapsed: true,
            contentPadding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            prefixIcon: Icon(Icons.search, size: 16),
          ),
          style: const TextStyle(fontSize: 13),
          textInputAction: TextInputAction.search,
          onChanged: (value) {
            // Começar a pesquisar após 3 letras
            if (value.length >= 3) {
              _searchInEditor(value);
            }
          },
        ),
      ),
    );
  }
}

