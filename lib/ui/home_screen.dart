import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/models.dart';
import '../data/interfaces.dart';
import '../logic/gtd_service.dart';
import '../logic/unified_sync_service.dart';
import '../utils/platform_utils.dart';
import 'trash_page.dart';
import 'unified_list_page.dart';


import 'widgets/sync_status_icon.dart'; // Import do widget customizado
import 'onedrive_backup_screen.dart'; // Import da tela de backup
import 'unified_editor.dart'; // Import do editor unificado
import 'settings_sync_screen.dart'; // Import da tela de configurações e sincronização

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<State<UnifiedListPage>> _unifiedListKey = GlobalKey<State<UnifiedListPage>>();
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildSearchBar() {
    return Container(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 600),
      child: TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: 'Pesquisar notas',
          isDense: true,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Limpar pesquisa',
                  onPressed: () {
                    _searchController.clear();
                    _updateSearch('');
                  },
                ),
        ),
        onChanged: _updateSearch,
      ),
    );
  }

  void _updateSearch(String value) {
    setState(() {}); // Mostra ou esconde o botão de limpar
    // Passar a pesquisa para a UnifiedListPage
    final state = _unifiedListKey.currentState;
    if (state != null) {
      (state as dynamic).updateSearch(value);
    }
  }

  void _createAndOpenNote(BuildContext context) async {
    // Criar uma nova nota com título vazio e tipo "Referência"
    final newNote = Entity.newItem(
      title: '',
      type: EntityType.reference,
    );
    
    // Navegar para o UnifiedEditor com a nova nota (será salva lá)
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => UnifiedEditor(
          entity: newNote,
          isNewItem: true,
        ),
      ),
    );
  }

  // NOVO: Método para lidar com ações do menu de três pontos
  void _handleMenuAction(BuildContext context, String action) {
    switch (action) {

      case 'sort_title_asc':
        _setSortOption(SortOption.title, true);
        break;
      case 'sort_title_desc':
        _setSortOption(SortOption.title, false);
        break;
      case 'sort_date_desc':
        _setSortOption(SortOption.updatedAt, false);
        break;
      case 'sort_date_asc':
        _setSortOption(SortOption.updatedAt, true);
        break;
      case 'refresh':
        _handleRefreshAction(context);
        break;
      case 'trash':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const TrashPage()),
        );
        break;
      case 'sync_status':
        // Navegar para a tela de Configurações e Sincronização
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const SettingsSyncScreen(),
          ),
        );
        break;
      case 'send_sync':
        _handleSyncAction(context, 'send');
        break;
      case 'receive_sync':
        _handleSyncAction(context, 'receive');
        break;
      case 'full_sync':
        _handleSyncAction(context, 'sync_full');
        break;
      case 'onedrive_backup':
        _handleSyncAction(context, 'onedrive');
        break;
    }
  }







  // NOVO: Método para definir ordenação na UnifiedListPage
  void _setSortOption(SortOption option, bool ascending) {
    final state = _unifiedListKey.currentState;
    if (state != null) {
      try {
        (state as dynamic).setSortOption(option, ascending);
      } catch (e) {
        print('Erro ao definir ordenação: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _buildSearchBar(),
        centerTitle: true,
        toolbarHeight: 64,
      ),
      body: UnifiedListPage(
        key: _unifiedListKey,
        entityType: EntityType.reference, 
        title: 'Notas'
      ),
      floatingActionButton: Stack(
        children: [
          // Botão principal (+)
          Positioned(
            bottom: 0,
            right: 0,
            child: FloatingActionButton(
              heroTag: "home_fab",
              onPressed: () {
                _createAndOpenNote(context);
              },
              tooltip: 'Nova Nota',
              child: const Icon(Icons.add),
            ),
          ),
          // Botão de menu flutuante
          Positioned(
            bottom: 0,
            right: 72, // Posicionado à esquerda do botão +
            child: FloatingActionButton(
              heroTag: "menu_fab",
              mini: true,
              onPressed: () => _showFloatingMenu(context),
              tooltip: 'Menu',
              child: const Icon(Icons.more_vert),
            ),
          ),
        ],
      ),
    );
  }

  void _showFloatingMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (BuildContext context) {
        return Container(
          padding: const EdgeInsets.only(
            top: 16, 
            bottom: 80, // 80px para Android navigation bar + margem extra
            left: 0, 
            right: 0
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              // Status de sincronização no topo do menu (clicável para QR Code)
              ListTile(
                leading: const SyncStatusIcon(),
                title: const Text('Status da Sincronização'),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'sync_status');
                },
              ),
              const Divider(),

              ListTile(
                leading: const Icon(Icons.title),
                title: const Text('Título A-Z'),
                trailing: const Icon(Icons.arrow_upward, size: 16),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'sort_title_asc');
                },
              ),
              ListTile(
                leading: const Icon(Icons.title),
                title: const Text('Título Z-A'),
                trailing: const Icon(Icons.arrow_downward, size: 16),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'sort_title_desc');
                },
              ),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: const Text('Data Mais Recente'),
                trailing: const Icon(Icons.arrow_upward, size: 16),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'sort_date_desc');
                },
              ),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: const Text('Data Mais Antiga'),
                trailing: const Icon(Icons.arrow_downward, size: 16),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'sort_date_asc');
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Atualizar Lista'),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'refresh');
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Lixeira'),
                onTap: () {
                  Navigator.pop(context);
                  _handleMenuAction(context, 'trash');
                },
              ),
              if (PlatformUtils.isMobile()) ...[
                ListTile(
                  leading: const Icon(Icons.upload, color: Colors.blue),
                  title: const Text('Enviar para PC'),
                  onTap: () {
                    Navigator.pop(context);
                    _handleMenuAction(context, 'send_sync');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.download, color: Colors.orange),
                  title: const Text('Receber do PC'),
                  onTap: () {
                    Navigator.pop(context);
                    _handleMenuAction(context, 'receive_sync');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.sync, color: Colors.green),
                  title: const Text('Sincronização Completa'),
                  onTap: () {
                    Navigator.pop(context);
                    _handleMenuAction(context, 'full_sync');
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.cloud, color: Colors.indigo),
                  title: const Text('Backup OneDrive'),
                  onTap: () {
                    Navigator.pop(context);
                    _handleMenuAction(context, 'onedrive_backup');
                  },
                ),
              ],
              ],
            ),
          ),
        );
      },
    );
  }

  // NOVO: Método para lidar com ações de sincronização manual
  void _handleSyncAction(BuildContext context, String action) async {
    print('🔄 HOME_SCREEN: _handleSyncAction() chamado com action="$action"');
    
    final syncService = context.read<ISyncService>() as UnifiedSyncService;
    print('🔄 HOME_SCREEN: syncService.isConnected = ${syncService.isConnected}');
    
    if (!syncService.isConnected) {
      print('🔄 HOME_SCREEN: Não conectado, mostrando snackbar de erro');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não conectado! Conecte primeiro a um dispositivo.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    print('🔄 HOME_SCREEN: Mostrando snackbar de progresso');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_getSyncMessage(action)),
        backgroundColor: Colors.blue,
        duration: const Duration(seconds: 2),
      ),
    );

    try {
      switch (action) {
        case 'send':
          print('🚀 USUÁRIO SOLICITOU: Enviar dados para dispositivo remoto');
          await syncService.sendDataToRemote();
          // NOVO: Recarrega dados após sincronização
          await context.read<GtdService>().loadAllData();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('✅ Dados enviados e lista atualizada!'),
                backgroundColor: Colors.green,
              ),
            );
          }
          break;
        case 'receive':
          print('🚀 USUÁRIO SOLICITOU: Receber dados do dispositivo remoto');
          await syncService.receiveDataFromRemote();
          // NOVO: Recarrega dados após sincronização
          await context.read<GtdService>().loadAllData();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('✅ Dados recebidos e lista atualizada!'),
                backgroundColor: Colors.green,
              ),
            );
          }
          break;
        case 'sync_full':
          print('🚀 USUÁRIO SOLICITOU: Sincronização completa');
          await syncService.performSync();
          // NOVO: Recarrega dados após sincronização
          await context.read<GtdService>().loadAllData();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('✅ Sincronização completa e lista atualizada!'),
                backgroundColor: Colors.green,
              ),
            );
          }
          break;
        case 'onedrive':
          print('🚀 USUÁRIO SOLICITOU: Abrir tela de backup OneDrive');
          print('🚀 HOME_SCREEN: Navegando para OneDriveBackupScreen...');
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const OneDriveBackupScreen(),
            ),
          );
          print('🚀 HOME_SCREEN: Navegação para OneDriveBackupScreen concluída');
          break;
      }
    } catch (e) {
      print('❌ ERRO na sincronização: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Erro na sincronização: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  String _getSyncMessage(String action) {
    switch (action) {
      case 'send':
        return '📤 Enviando dados...';
      case 'receive':
        return '📥 Recebendo dados...';
      case 'sync_full':
        return '🔄 Sincronizando...';
      default:
        return 'Processando...';
    }
  }

  // NOVO: Método para atualizar lista no Windows
  void _handleRefreshAction(BuildContext context) async {
    try {
      print('🔄 WINDOWS: Atualizando lista local...');
      
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🔄 Atualizando lista...'),
          backgroundColor: Colors.blue,
          duration: Duration(seconds: 1),
        ),
      );

      // Recarrega os dados do banco local
      await context.read<GtdService>().loadAllData();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Lista atualizada!'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      print('❌ ERRO na atualização: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Erro na atualização: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}

class CreateItemDialog extends StatefulWidget {
  final EntityType selectedType;
  const CreateItemDialog({super.key, required this.selectedType});

  @override
  State<CreateItemDialog> createState() => _CreateItemDialogState();
}

class _CreateItemDialogState extends State<CreateItemDialog> {
  final _titleController = TextEditingController();
  late EntityType _selectedType;

  @override
  void initState() {
    super.initState();
    _selectedType = widget.selectedType;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _createItem() {
    if (_titleController.text.isEmpty) return;
    
    final service = context.read<GtdService>();
    final newItem = Entity.newItem(
      title: _titleController.text,
      type: _selectedType,
    );
    service.createEntity(newItem);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Criar Novo Item'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _titleController,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Título'),
            onSubmitted: (_) => _createItem(),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<EntityType>(
            value: _selectedType,
            decoration: const InputDecoration(
              labelText: 'Categoria',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: EntityType.inbox, child: Text('Caixa de Entrada')),
              DropdownMenuItem(value: EntityType.nextAction, child: Text('Próximas Ações')),
              DropdownMenuItem(value: EntityType.calendar, child: Text('Calendário')),
              DropdownMenuItem(value: EntityType.project, child: Text('Projetos')),
              DropdownMenuItem(value: EntityType.waiting, child: Text('Aguardando')),
              DropdownMenuItem(value: EntityType.someday, child: Text('Algum dia / Talvez')),
              DropdownMenuItem(value: EntityType.reference, child: Text('Referência')),
            ],
            onChanged: (value) => setState(() => _selectedType = value!),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          child: const Text('Cancelar'),
          onPressed: () {
            Navigator.of(context).pop();
          },
        ),
        ElevatedButton(
          child: const Text('Criar'),
          onPressed: _createItem,
        ),
      ],
    );
  }
}

