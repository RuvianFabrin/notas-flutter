import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../logic/onedrive_service.dart';
import '../logic/backup_service.dart';
import '../logic/gtd_service.dart';
import '../logic/auto_backup_service.dart';
import 'auto_backup_settings_screen.dart';

class OneDriveBackupScreen extends StatefulWidget {
  const OneDriveBackupScreen({super.key});

  @override
  State<OneDriveBackupScreen> createState() => _OneDriveBackupScreenState();
}

class _OneDriveBackupScreenState extends State<OneDriveBackupScreen> {
  List<BackupFile> _backups = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    print('📱 ONEDRIVE: OneDriveBackupScreen initState() chamado!');
    print('📱 ONEDRIVE: Chamando _loadBackups()...');
    _loadBackups();
  }

  Future<void> _loadBackups() async {
    print('📁 ONEDRIVE: _loadBackups() chamado!');
    setState(() => _isLoading = true);
    print('📁 ONEDRIVE: _isLoading definido como true');
    
    try {
      print('📁 ONEDRIVE: Chamando context.read<BackupService>().listBackups()...');
      final backups = await context.read<BackupService>().listBackups();
      print('📁 ONEDRIVE: listBackups() retornou ${backups.length} backups');
      setState(() => _backups = backups);
      print('📁 ONEDRIVE: _backups atualizado com ${backups.length} itens');
    } catch (e) {
      print('❌ ONEDRIVE: ERRO em _loadBackups(): $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar backups: $e')),
        );
      }
    }
    
    setState(() => _isLoading = false);
    print('📁 ONEDRIVE: _isLoading definido como false');
  }

  Future<void> _performBackup() async {
    print('💾 ONEDRIVE: _performBackup() chamado!');
    print('💾 ONEDRIVE: Chamando context.read<BackupService>().performBackup()...');
    final result = await context.read<BackupService>().performBackup();
    print('💾 ONEDRIVE: performBackup() retornou: success=${result.success}, message="${result.message}"');
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: result.success ? Colors.green : Colors.red,
        ),
      );
      if (result.success) {
        print('💾 ONEDRIVE: Backup bem-sucedido, recarregando lista...');
        _loadBackups(); // Recarrega a lista
      } else {
        print('💾 ONEDRIVE: Backup falhou');
      }
    }
  }

  Future<void> _restoreBackup(BackupFile backupFile) async {
    print('🔄 ONEDRIVE: _restoreBackup() chamado para backup: ${backupFile.formattedDate}');
    
    // Confirmação
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar Restauração'),
        content: Text(
          'Tem certeza que deseja restaurar o backup de ${backupFile.formattedDate}?\n\n'
          'ATENÇÃO: Todos os dados atuais serão substituídos!',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );

    print('🔄 ONEDRIVE: Diálogo de confirmação fechado, confirmed=$confirmed');
    
    if (confirmed == true) {
      print('🔄 ONEDRIVE: Usuário confirmou restauração, chamando performRestore...');
      final result = await context.read<BackupService>().performRestore(backupFile);
      print('🔄 ONEDRIVE: performRestore() retornou: success=${result.success}, message="${result.message}"');
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: result.success ? Colors.green : Colors.red,
          ),
        );
        if (result.success) {
          print('🔄 ONEDRIVE: Restauração bem-sucedida, recarregando dados...');
          // Recarrega dados após restauração
          await context.read<GtdService>().loadAllData();
          print('🔄 ONEDRIVE: Dados recarregados após restauração');
        } else {
          print('🔄 ONEDRIVE: Restauração falhou');
        }
      }
    } else {
      print('🔄 ONEDRIVE: Usuário cancelou a restauração');
    }
  }

  @override
  Widget build(BuildContext context) {
    print('🔄 ONEDRIVE: build() chamado!');
    final oneDriveService = context.watch<OneDriveService>();
    final backupService = context.watch<BackupService>();
    
    print('🔄 ONEDRIVE: Estados atuais:');
    print('🔄 ONEDRIVE:   isAuthenticated = ${oneDriveService.isAuthenticated}');
    print('🔄 ONEDRIVE:   isAuthenticating = ${oneDriveService.isAuthenticating}');
    print('🔄 ONEDRIVE:   userEmail = ${oneDriveService.userEmail}');
    print('🔄 ONEDRIVE:   isBackingUp = ${backupService.isBackingUp}');
    print('🔄 ONEDRIVE:   _isLoading = $_isLoading');
    print('🔄 ONEDRIVE:   _backups.length = ${_backups.length}');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup OneDrive'),
        actions: [
          if (oneDriveService.isAuthenticated)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loadBackups,
              tooltip: 'Atualizar Lista',
            ),
        ],
      ),
      body: Column(
        children: [
          // Resumo das funcionalidades
          if (!oneDriveService.isAuthenticated)
            Container(
              width: double.infinity,
              color: Colors.blue[50],
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Icon(
                    Icons.info_outline,
                    color: Colors.blue[700],
                    size: 28,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Funcionalidades Disponíveis',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue[700],
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '✅ Backup automático (2h da manhã)\n'
                    '✅ Frequência: Diário, Semanal, Mensal\n'
                    '✅ Manter 5 backups automáticos\n'
                    '✅ Restaurar qualquer backup\n'
                    '✅ Backup manual a qualquer hora',
                    style: TextStyle(
                      color: Colors.blue[600],
                      fontSize: 13,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Conecte-se ao OneDrive para começar!',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue[800],
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          
          // Status da autenticação
          Card(
            margin: const EdgeInsets.all(16),
            color: oneDriveService.isAuthenticated ? Colors.green[50] : Colors.red[50],
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        oneDriveService.isAuthenticated 
                            ? Icons.cloud_done 
                            : Icons.cloud_off,
                        color: oneDriveService.isAuthenticated 
                            ? Colors.green[700] 
                            : Colors.red[700],
                        size: 32,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              oneDriveService.isAuthenticated 
                                  ? '🔗 OneDrive Conectado' 
                                  : '❌ OneDrive Desconectado',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: oneDriveService.isAuthenticated 
                                    ? Colors.green[700] 
                                    : Colors.red[700],
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (oneDriveService.userEmail != null)
                              Text(
                                'Conta: ${oneDriveService.userEmail}',
                                style: TextStyle(
                                  color: Colors.green[600],
                                  fontSize: 13,
                                ),
                              ),
                            if (!oneDriveService.isAuthenticated)
                              Text(
                                'Conecte-se para fazer backup na nuvem',
                                style: TextStyle(
                                  color: Colors.red[600],
                                  fontSize: 13,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (!oneDriveService.isAuthenticated)
                        ElevatedButton.icon(
                          onPressed: oneDriveService.isAuthenticating 
                              ? null 
                              : () {
                                  print('🔐 ONEDRIVE: Botão "Conectar" clicado!');
                                  print('🔐 ONEDRIVE: isAuthenticating = ${oneDriveService.isAuthenticating}');
                                  print('🔐 ONEDRIVE: isAuthenticated = ${oneDriveService.isAuthenticated}');
                                  print('🔐 ONEDRIVE: Chamando oneDriveService.authenticate()...');
                                  oneDriveService.authenticate();
                                },
                          icon: const Icon(Icons.login),
                          label: Text(oneDriveService.isAuthenticating 
                              ? 'Conectando...' 
                              : 'Conectar'),
                        ),
                      if (oneDriveService.isAuthenticated) ...[
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: backupService.isBackingUp ? null : _performBackup,
                            icon: const Icon(Icons.backup),
                            label: Text(backupService.isBackingUp 
                                ? 'Fazendo Backup...' 
                                : 'Fazer Backup'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(double.infinity, 48),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => oneDriveService.logout(),
                          icon: const Icon(Icons.logout),
                          label: const Text('Desconectar'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Status do Backup Automático
          if (oneDriveService.isAuthenticated) ...[
            Consumer<AutoBackupService>(
              builder: (context, autoBackupService, child) {
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  color: Colors.blue[50],
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.schedule,
                              color: Colors.blue[700],
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Backup Automático',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: Colors.blue[700],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<String>(
                          future: autoBackupService.getNextBackupInfo(),
                          builder: (context, snapshot) {
                            return Text(
                              snapshot.data ?? 'Carregando...',
                              style: TextStyle(color: Colors.blue[800]),
                            );
                          },
                        ),
                        if (autoBackupService.lastBackupTime != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Último backup: ${_formatDate(autoBackupService.lastBackupTime!)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],

          // Ações Rápidas
          if (oneDriveService.isAuthenticated) ...[
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📦 Ações de Backup',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Faça backup ou restaure seus dados do OneDrive',
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: backupService.isBackingUp ? null : _performBackup,
                            icon: const Icon(Icons.backup),
                            label: const Text('Fazer Backup'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 48),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _backups.isEmpty || backupService.isBackingUp 
                                ? null 
                                : () => _restoreBackup(_backups.first),
                            icon: const Icon(Icons.file_download),
                            label: const Text('Restaurar'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 48),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const AutoBackupSettingsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.settings),
                        label: const Text('Configurar Backup Automático'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Lista de backups
          if (oneDriveService.isAuthenticated) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(
                    Icons.history,
                    color: Colors.purple[700],
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Backups Disponíveis',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.purple[700],
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.purple[100],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${_backups.length} backup${_backups.length != 1 ? 's' : ''}',
                      style: TextStyle(
                        color: Colors.purple[700],
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _backups.isEmpty
                      ? const Center(
                          child: Text('Nenhum backup encontrado'),
                        )
                      : ListView.builder(
                          itemCount: _backups.length,
                          itemBuilder: (context, index) {
                            final backup = _backups[index];
                            final isLatest = index == 0;
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 4,
                              ),
                              elevation: isLatest ? 4 : 2,
                              color: isLatest ? Colors.green[50] : null,
                              child: ListTile(
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isLatest ? Colors.green[100] : Colors.blue[100],
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.archive,
                                    color: isLatest ? Colors.green[700] : Colors.blue[700],
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Expanded(child: Text(backup.formattedDate)),
                                    if (isLatest)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.green[200],
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'MAIS RECENTE',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.green[800],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                subtitle: Text(backup.formattedSize),
                                trailing: SizedBox(
                                  width: 100,
                                  child: ElevatedButton.icon(
                                    onPressed: backupService.isBackingUp 
                                        ? null 
                                        : () => _restoreBackup(backup),
                                    icon: const Icon(Icons.restore, size: 16),
                                    label: const Text('Restaurar', style: TextStyle(fontSize: 11)),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.orange,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      minimumSize: const Size(0, 32),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}