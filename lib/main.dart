import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io' show Platform;
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';
import 'package:alarm/alarm.dart';
import 'package:app_links/app_links.dart';
import 'package:workmanager/workmanager.dart';
import 'app_theme.dart';
import 'data/desktop_database_path.dart';
import 'data/interfaces.dart';
import 'data/models.dart';
import 'data/repo.dart';
import 'logic/gtd_service.dart';
import 'logic/notif_service.dart';
import 'logic/backup_service.dart';
import 'logic/onedrive_service.dart';
import 'logic/settings_service.dart';
import 'logic/theme_controller.dart';
import 'logic/unified_sync_service.dart';
import 'logic/image_service.dart';
import 'logic/image_manager_service.dart';
import 'logic/auto_backup_service.dart';
import 'utils/platform_utils.dart';
import 'logic/pc_discovery.dart';
import 'ui/home_screen.dart';
import 'ui/pair_request_overlay.dart';
import 'ui/unified_editor.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  print('🚀 MAIN: Aplicação iniciando...');
  print('🔍 MAIN: Plataforma detectada: ${Platform.operatingSystem}');
  
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    windowManager.addListener(_SaveBeforeClose());
    WindowOptions windowOptions = const WindowOptions(
      size: Size(800, 900),
      center: true,
      title: 'Notas',
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(await prepareDesktopDatabaseDir(
      supportDir: (await getApplicationSupportDirectory()).path,
      legacyDir: await databaseFactory.getDatabasesPath(),
    ));
  }
  await localNotifier.setup(
    appName: 'Notas',
    shortcutPolicy: ShortcutPolicy.requireCreate,
  );
  await Alarm.init();

  // Inicializa Workmanager para tasks em background
  if (Platform.isAndroid || Platform.isIOS) {
    await Workmanager().initialize(
      callbackDispatcher, // importado de auto_backup_service.dart
    );
    print('✅ MAIN: Workmanager inicializado para background tasks');
  } else {
    print('⚠️ MAIN: Workmanager não suportado na plataforma ${Platform.operatingSystem}');
  }

  // --- Inicialização dos Serviços ---
  final settingsService = SettingsService();
  final themeController = ThemeController(settingsService);
  await themeController.load();
  final notificationService = NotificationService();
  await notificationService.init();
  final gtdRepository = GtdRepository();
  final imageService = ImageService();
  final imageManagerService = ImageManagerService(gtdRepository, imageService);
  final oneDriveService = OneDriveService();
  final backupService = BackupService(oneDriveService, gtdRepository);
  final syncService = UnifiedSyncService(gtdRepository, settingsService);
  final autoBackupService = AutoBackupService(
    settingsService,
    backupService,
    oneDriveService,
    NotificationService.showBackupAlert,
  );
  final gtdService = GtdService(
      repository: gtdRepository,
      notificationService: notificationService,
      syncService: syncService);

  // Mostra na tela o que chegar pela sincronização
  syncService.onEntitiesChanged = gtdService.loadAllData;
  backupService.onRestored = gtdService.loadAllData;

  // Traz a janela para a frente quando um celular pede para conectar
  if (PlatformUtils.isDesktop()) {
    PairRequest? shown;
    syncService.addListener(() async {
      final request = syncService.pendingPairRequest;
      if (request == shown) return;
      shown = request;
      if (request == null) return;
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // --- Inicialização dos Dados ---
  print('🚀 MAIN: Iniciando carregamento de dados...');
  try {
    await gtdService.loadAllData();
    print('✅ MAIN: Dados carregados com sucesso! Total: ${gtdService.entities.length} itens');
    
    // Debug detalhado dos dados carregados
    if (gtdService.entities.isNotEmpty) {
      final byType = <EntityType, int>{};
      for (final entity in gtdService.entities) {
        byType[entity.type] = (byType[entity.type] ?? 0) + 1;
      }
      print('📊 MAIN: Entidades por tipo: $byType');
      print('📊 MAIN: Primeiras 5 entidades:');
      for (int i = 0; i < gtdService.entities.length && i < 5; i++) {
        final entity = gtdService.entities[i];
        print('  - ${entity.type}: "${entity.title}" (status: ${entity.status})');
      }
    } else {
      print('⚠️ MAIN: Nenhuma entidade foi carregada do banco de dados');
    }
    
    // Aguardar um pouco para garantir que todos os listeners sejam notificados
    await Future.delayed(Duration(milliseconds: 100));
    print('✅ MAIN: Inicialização de dados completa');
  } catch (e) {
    print('❌ MAIN: Erro ao carregar dados: $e');
  }

  // --- Inicialização do Servidor (só no Windows/Desktop) ---
  print('🌐 MAIN: Verificando início automático do servidor...');
  try {
    await syncService.tryAutoStartServer();
    print('✅ MAIN: Verificação do servidor concluída');
  } catch (e) {
    print('❌ MAIN: Erro na inicialização do servidor: $e');
  }

  // --- Inicialização do Backup Automático ---
  // Sem esperar: um backup atrasado não deve segurar a abertura do app
  unawaited(autoBackupService.initialize());

  // --- Configuração do Deep Link para OneDrive ---
  print('🔗 ONEDRIVE: Configurando listener de deep links...');
  final appLinks = AppLinks();
  
  // Listener para links recebidos enquanto o app está rodando
  appLinks.uriLinkStream.listen((uri) {
    print('🔗 ONEDRIVE: Deep link recebido: $uri');
    _handleOneDriveCallback(uri, oneDriveService);
  });
  
  // Verificar se o app foi aberto por um deep link
  final initialUri = await appLinks.getInitialLink();
  if (initialUri != null) {
    print('🔗 ONEDRIVE: App aberto por deep link: $initialUri');
    _handleOneDriveCallback(initialUri, oneDriveService);
  }

  runApp(
    MultiProvider(
      providers: [
        // Disponibiliza o serviço de configurações para outros serviços
        Provider.value(value: settingsService),
        Provider.value(value: imageService),
        // Disponibiliza os serviços que a UI precisa ouvir
        ChangeNotifierProvider(create: (context) => themeController),
        ChangeNotifierProvider(create: (context) => gtdService),
        ChangeNotifierProvider<ISyncService>(create: (context) => syncService),
        ChangeNotifierProvider(create: (context) => oneDriveService),
        ChangeNotifierProvider(create: (context) => backupService),
        ChangeNotifierProvider(create: (context) => imageManagerService),
        ChangeNotifierProvider(create: (context) => autoBackupService),
      ],
      child: const GtdApp(),
    ),
  );
}


/// No desktop, salva a nota aberta antes de deixar a janela fechar.
class _SaveBeforeClose extends WindowListener {
  bool _closing = false;
  bool _failedBefore = false;

  @override
  void onWindowClose() async {
    if (_closing) return;
    _closing = true;
    final saved = await UnifiedEditor.saveOpenEditors();
    // Se falhar, o editor avisa; fechar de novo sai mesmo sem salvar.
    if (saved || _failedBefore) {
      await windowManager.destroy();
    }
    _failedBefore = true;
    _closing = false;
  }
}

// Função para lidar com o callback do OneDrive
void _handleOneDriveCallback(Uri uri, OneDriveService oneDriveService) async {
  print('🔗 ONEDRIVE: Processando callback do OneDrive...');
  print('🔗 ONEDRIVE: URI completa: $uri');
  print('🔗 ONEDRIVE: Scheme: ${uri.scheme}');
  print('🔗 ONEDRIVE: Host: ${uri.host}');
  print('🔗 ONEDRIVE: Path: ${uri.path}');
  print('🔗 ONEDRIVE: Query parameters: ${uri.queryParameters}');

  // Verificar se é um callback do OneDrive
  if (uri.scheme == 'msauth' && uri.host == 'com.ruvian.notas' && uri.path == '/auth') {
    print('🔗 ONEDRIVE: Callback do OneDrive identificado!');
    
    // Extrair o código de autorização
    final code = uri.queryParameters['code'];
    final error = uri.queryParameters['error'];
    
    if (error != null) {
      print('❌ ONEDRIVE: Erro na autenticação: $error');
      print('❌ ONEDRIVE: Descrição: ${uri.queryParameters['error_description']}');
      return;
    }
    
    if (code != null) {
      print('🔗 ONEDRIVE: Código de autorização encontrado: ${code.substring(0, 20)}...');
      print('🔗 ONEDRIVE: Chamando handleAuthCode...');
      
      try {
        final success = await oneDriveService.handleAuthCode(code);
        print('🔗 ONEDRIVE: handleAuthCode retornou: $success');
        
        if (success) {
          print('✅ ONEDRIVE: Autenticação bem-sucedida!');
        } else {
          print('❌ ONEDRIVE: Falha na autenticação');
        }
      } catch (e) {
        print('❌ ONEDRIVE: Erro ao processar código de autorização: $e');
      }
    } else {
      print('❌ ONEDRIVE: Nenhum código de autorização encontrado na URI');
    }
  } else {
    print('🔗 ONEDRIVE: URI não é um callback do OneDrive');
  }
}

class GtdApp extends StatefulWidget {
  const GtdApp({super.key});

  @override
  State<GtdApp> createState() => _GtdAppState();
}

class _GtdAppState extends State<GtdApp> with WidgetsBindingObserver {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeApp();
    context.read<ISyncService>().onAppOpened();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<ISyncService>().onAppOpened();
      context.read<AutoBackupService>().onAppOpened();
    } else if (state == AppLifecycleState.paused) {
      context.read<ISyncService>().onAppHidden();
    }
  }

  Future<void> _initializeApp() async {
    // Simular um pequeno delay para mostrar a tela de carregamento
    await Future.delayed(const Duration(milliseconds: 500));
    
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
      print('🚀 MAIN: Inicialização da UI concluída, mostrando tela principal');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Notas',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: context.watch<ThemeController>().value,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => PairRequestOverlay(child: child!),
      home: _isLoading
          ? const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            )
          : const HomeScreen(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('pt'),
      ],
    );
  }
}