import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../data/models.dart';
import '../logic/gtd_service.dart';
import '../utils/highlight_colors.dart';
import '../utils/platform_utils.dart';
import 'unified_editor.dart';
import 'time_tracking_dialog.dart';

enum SortOption { title, updatedAt }

class UnifiedListPage extends StatefulWidget {
  final EntityType entityType;
  final String title;
  final int? projectId;
  final VoidCallback? onToggleSearch;
  final Function(SortOption, bool)? onSort;

  const UnifiedListPage({
    super.key,
    required this.entityType,
    required this.title,
    this.projectId,
    this.onToggleSearch,
    this.onSort,
  });

  @override
  State<UnifiedListPage> createState() => _UnifiedListPageState();
}

class _UnifiedListPageState extends State<UnifiedListPage> {
  final TextEditingController searchController = TextEditingController();
  String searchQuery = '';
  SortOption _sortOption = SortOption.updatedAt;
  bool _isAscending = false;
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    searchController.addListener(() {
      setState(() {
        searchQuery = searchController.text.toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  // NOVO: Método público para alternar visibilidade da barra de pesquisa
  void toggleSearchBar() {
    setState(() {
      _showSearchBar = !_showSearchBar;
      if (!_showSearchBar) {
        searchController.clear();
      }
    });
  }

  // NOVO: Método público para definir ordenação
  void setSortOption(SortOption option, bool ascending) {
    setState(() {
      _sortOption = option;
      _isAscending = ascending;
    });
  }

  // NOVO: Método público para atualizar pesquisa
  void updateSearch(String query) {
    setState(() {
      searchQuery = query.toLowerCase();
      searchController.text = query;
    });
  }

  Future<void> _refreshData() async {
    final service = context.read<GtdService>();
    print('🔄 UNIFIED_LIST: Usuário solicitou refresh dos dados');
    await service.loadAllData();
  }

  void _deleteItem(Entity item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar Exclusão'),
        content: Text('Você tem certeza que deseja excluir "${item.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final service = context.read<GtdService>();
        await service.deleteEntity(item.id);
        
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${item.title} foi excluído')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro ao excluir: $e')),
          );
        }
      }
    }
  }

  Widget _buildItemCard(Entity item, int index) {
    final backgroundColor = HighlightColors.getBackgroundColor(item.highlightColor);
    final borderColor = HighlightColors.getBorderColor(item.highlightColor);
    
    return Container(
      margin: const EdgeInsets.only(
        left: 0,
        right: 0,
      ),
      decoration: BoxDecoration(
        color: backgroundColor ?? Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: borderColor != null 
          ? Border.all(color: borderColor, width: 2)
          : null,
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.2),
            spreadRadius: 1,
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _editItem(item),
        onLongPress: PlatformUtils.isMobile() ? () => _showContextMenu(item) : null,
        onSecondaryTap: PlatformUtils.isDesktop() ? () => _showContextMenu(item) : null,
        borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (item.isPinned) ...[
                      Icon(
                        Icons.push_pin,
                        size: 16,
                        color: Colors.orange[700],
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (item.isProtected) ...[
                      Icon(
                        Icons.lock,
                        size: 16,
                        color: Colors.red[700],
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        _getDisplayText(item),
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: item.isPinned ? FontWeight.bold : FontWeight.normal,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      DateFormat('dd/MM/yyyy HH:mm').format(DateTime.fromMillisecondsSinceEpoch(item.lastUpdatedAt)),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[500],
                      ),
                    ),

                    if (_buildTrailing(item) != null) ...[const SizedBox(width: 8), _buildTrailing(item)!],
                  ],
                ),
                _buildSubtitle(item),
              ],
            ),
          ),
        ),
    );
  }

  Future<void> _showContextMenu(Entity item) async {
    if (!mounted) return;
    
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cabeçalho
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Opções do Item',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              
              // Botões lado a lado
              Row(
                children: [
                  // Botão Fixar/Desfixar
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _togglePin(item);
                      },
                      icon: Icon(
                        item.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
                        color: item.isPinned ? Colors.orange : Colors.grey[600],
                        size: 20,
                      ),
                      label: Text(
                        item.isPinned ? 'Desfixar' : 'Fixar',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Botão Excluir
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _deleteItem(item);
                      },
                      icon: Icon(
                        Icons.delete_outline,
                        color: Colors.red[600],
                        size: 20,
                      ),
                      label: const Text(
                        'Excluir',
                        style: TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              
              // Botões de proteção
              Row(
                children: [
                  // Botão Proteger/Desproteger
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        if (item.isProtected) {
                          _removeProtection(item);
                        } else {
                          _setProtection(item);
                        }
                      },
                      icon: Icon(
                        item.isProtected ? Icons.lock_open : Icons.lock,
                        color: item.isProtected ? Colors.green[600] : Colors.blue[600],
                        size: 20,
                      ),
                      label: Text(
                        item.isProtected ? 'Desproteger' : 'Proteger',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Botão Alterar Senha (apenas se protegido)
                  Expanded(
                    child: item.isProtected
                        ? TextButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              _changePassword(item);
                            },
                            icon: Icon(
                              Icons.key,
                              color: Colors.orange[600],
                              size: 20,
                            ),
                            label: const Text(
                              'Alterar Senha',
                              style: TextStyle(fontSize: 12),
                            ),
                          )
                        : Container(), // Espaço vazio se não protegido
                  ),
                ],
              ),
              const Divider(),
              
              // Título das cores
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  'Destacar com cor:',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              
              // Grid de cores
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: HighlightColors.colors.asMap().entries.map((entry) {
                    final index = entry.key;
                    final color = entry.value;
                    final borderColor = HighlightColors.borderColors[index];
                    final isSelected = item.highlightColor == color.value;
                    
                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        _applyHighlightColor(item, color.value);
                      },
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: color,
                          border: Border.all(
                            color: isSelected ? borderColor : Colors.grey[300]!,
                            width: isSelected ? 3 : 1,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: isSelected
                          ? Icon(Icons.check, color: borderColor, size: 16)
                          : null,
                      ),
                    );
                  }).toList(),
                ),
              ),
              
              // Opção para remover cor
              if (item.highlightColor != null) ...[
                const SizedBox(height: 16),
                ListTile(
                  leading: Icon(Icons.format_color_reset, color: Colors.grey[600]),
                  title: const Text('Remover cor'),
                  onTap: () {
                    Navigator.pop(context);
                    _removeHighlightColor(item);
                  },
                ),
              ],
              
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _togglePin(Entity item) async {
    final service = context.read<GtdService>();
    final updatedItem = item.copyWith(isPinned: !item.isPinned);
    await service.updateEntity(updatedItem);
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(updatedItem.isPinned ? 'Item fixado' : 'Item desfixado'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _applyHighlightColor(Entity item, int colorValue) async {
    final service = context.read<GtdService>();
    final updatedItem = item.copyWith(highlightColor: colorValue);
    await service.updateEntity(updatedItem);
    
    if (mounted) {
      final colorName = HighlightColors.getColorName(colorValue);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cor $colorName aplicada'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _removeHighlightColor(Entity item) async {
    final service = context.read<GtdService>();
    final updatedItem = item.copyWith(clearHighlightColor: true);
    await service.updateEntity(updatedItem);
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cor removida'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  // Gerar hash da senha
  String _hashPassword(String password) {
    final bytes = utf8.encode(password);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }

  // Verificar senha
  bool _verifyPassword(String password, String hash) {
    return _hashPassword(password) == hash;
  }

  // Definir proteção com senha
  Future<void> _setProtection(Entity item) async {
    String? password = await _showPasswordDialog(
      title: 'Proteger Nota',
      message: 'Defina uma senha para proteger esta nota.\n\n⚠️ IMPORTANTE: Anote esta senha! Não há como recuperá-la.',
      isNewPassword: true,
    );

    if (password != null && password.isNotEmpty) {
      final service = context.read<GtdService>();
      final hashedPassword = _hashPassword(password);
      
      final updatedItem = item.copyWith(
        isProtected: true,
        passwordHash: hashedPassword,
      );
      
      await service.updateEntity(updatedItem);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nota protegida com sucesso!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    }
  }

  // Remover proteção
  Future<void> _removeProtection(Entity item) async {
    if (item.passwordHash == null) return;

    String? password = await _showPasswordDialog(
      title: 'Remover Proteção',
      message: 'Digite a senha atual para remover a proteção:',
      isNewPassword: false,
    );

    if (password != null && _verifyPassword(password, item.passwordHash!)) {
      final service = context.read<GtdService>();
      
      final updatedItem = item.copyWith(
        isProtected: false,
        passwordHash: null,
      );
      
      await service.updateEntity(updatedItem);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Proteção removida com sucesso!'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } else if (password != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Senha incorreta!'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // Alterar senha
  Future<void> _changePassword(Entity item) async {
    if (item.passwordHash == null) return;

    String? oldPassword = await _showPasswordDialog(
      title: 'Alterar Senha - Passo 1',
      message: 'Digite a senha atual:',
      isNewPassword: false,
    );

    if (oldPassword != null && _verifyPassword(oldPassword, item.passwordHash!)) {
      String? newPassword = await _showPasswordDialog(
        title: 'Alterar Senha - Passo 2',
        message: 'Digite a nova senha:\n\n⚠️ IMPORTANTE: Anote esta senha! Não há como recuperá-la.',
        isNewPassword: true,
      );

      if (newPassword != null && newPassword.isNotEmpty) {
        final service = context.read<GtdService>();
        final hashedPassword = _hashPassword(newPassword);
        
        final updatedItem = item.copyWith(
          passwordHash: hashedPassword,
        );
        
        await service.updateEntity(updatedItem);
        
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Senha alterada com sucesso!'),
              backgroundColor: Colors.blue,
            ),
          );
        }
      }
    } else if (oldPassword != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Senha atual incorreta!'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // Dialog para inserir senha
  Future<String?> _showPasswordDialog({
    required String title,
    required String message,
    required bool isNewPassword,
  }) async {
    final controller = TextEditingController();
    bool obscureText = true;

    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                obscureText: obscureText,
                decoration: InputDecoration(
                  labelText: isNewPassword ? 'Nova Senha' : 'Senha',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(obscureText ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => obscureText = !obscureText),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<GtdService>();
    final rawItems = widget.projectId != null
        ? service.getProjectItems(widget.projectId!)
        : service.getEntitiesByType(widget.entityType);
    final items = getFilteredAndSortedItems(rawItems);
    
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refreshData,
        child: Column(
          children: [
            if (_showSearchBar)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Column(
                  children: [
                    TextField(
                      controller: searchController,
                      decoration: InputDecoration(
                        labelText: 'Pesquisar...',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        suffixIcon: searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () => searchController.clear(),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            Expanded(
              child: service.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? const Center(
                          child: Text('Nenhum item encontrado'),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 80),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            return _buildItemCard(item, index);
                          },
                        ),
            ),
          ],
        ),
      ),
      floatingActionButton: service.entities.isEmpty && !service.isLoading
          ? FloatingActionButton(
              onPressed: _refreshData,
              tooltip: 'Recarregar dados',
              child: const Icon(Icons.refresh),
            )
          : null,
    );
  }

  String _getDisplayText(Entity item) {
    String text = '';
    
    // Se há descrição, usar ela
    if (item.description != null && item.description!.isNotEmpty) {
      try {
        final document = quill.Document.fromJson(jsonDecode(item.description!));
        text = document.toPlainText().trim();
      } catch (e) {
        text = item.description!.trim();
      }
    }
    
    // Se não há texto da descrição ou está vazio, usar o título
    if (text.isEmpty) {
      text = item.title.isNotEmpty ? item.title : 'Sem título';
    } else {
      // Pegar apenas a primeira linha
      text = text.split('\n').first;
    }
    
    // Limitar a 62 caracteres
    if (text.length > 62) {
      text = text.substring(0, 62);
    }
    
    return text;
  }

  Widget _buildSubtitle(Entity item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tags removidas da visualização
      ],
    );
  }



  Widget? _buildTrailing(Entity item) {
    if (widget.entityType == EntityType.project) {
      return PopupMenuButton<String>(
        onSelected: (value) {
          if (value == 'time_tracking') {
            _showTimeTrackingDialog(item);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: 'time_tracking',
            child: Row(
              children: [
                Icon(Icons.timer),
                SizedBox(width: 8),
                Text('Cronometrar'),
              ],
            ),
          ),
        ],
      );
    }
    return null;
  }

  List<Entity> getFilteredAndSortedItems(List<Entity> rawItems) {
    final filteredItems = searchQuery.isEmpty
        ? rawItems
        : rawItems.where((item) {
            final titleMatch = item.title.toLowerCase().contains(searchQuery);
            final contentMatch = _getContentForSearch(item).contains(searchQuery);
            final tagMatch = item.tags.any((tag) => tag.toLowerCase().contains(searchQuery));
            return titleMatch || contentMatch || tagMatch;
          }).toList();

    filteredItems.sort((a, b) {
      // Primeiro, ordena por fixação (itens fixados primeiro)
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      
      // Depois, ordena pela opção selecionada
      int comparison;
      if (_sortOption == SortOption.title) {
        comparison = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      } else {
        comparison = a.lastUpdatedAt.compareTo(b.lastUpdatedAt);
      }
      return _isAscending ? comparison : -comparison;
    });

    return filteredItems;
  }

  String _getContentForSearch(Entity item) {
    if (item.description == null || item.description!.isEmpty) return '';
    try {
      final document = quill.Document.fromJson(jsonDecode(item.description!));
      return document.toPlainText().toLowerCase();
    } catch (e) {
      return item.description!.toLowerCase();
    }
  }

  Future<void> _editItem(Entity item) async {
    // Verificar se a nota está protegida
    if (item.isProtected && item.passwordHash != null) {
      String? password = await _showPasswordDialog(
        title: 'Nota Protegida',
        message: 'Esta nota está protegida. Digite a senha para acessar:',
        isNewPassword: false,
      );

      if (password == null || !_verifyPassword(password, item.passwordHash!)) {
        if (password != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Senha incorreta!'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return; // Não abrir se senha incorreta ou cancelada
      }
    }

    // Abrir editor se não protegido ou senha correta
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => UnifiedEditor(
          entity: item,
          isNewItem: false,
        ),
      ),
    );
  }

  void _showTimeTrackingDialog(Entity project) async {
    final currentMinutes = project.totalMinutesSpent;
    final newMinutes = await TimeTrackingDialog.show(context, currentMinutes);
    
    if (newMinutes != null && mounted) {
      final service = context.read<GtdService>();
      final updatedProject = project.copyWith(totalMinutesSpent: newMinutes);
      await service.updateEntity(updatedProject);
    }
  }
}