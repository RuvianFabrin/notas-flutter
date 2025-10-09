import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io' show Platform;
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';
import 'package:alarm/alarm.dart';
import 'package:app_links/app_links.dart';
import 'app_theme.dart';
import 'data/interfaces.dart';
import 'data/repo.dart';
import 'logic/gtd_service.dart';
import 'logic/notif_service.dart';
import 'logic/backup_service.dart';
import 'logic/onedrive_service.dart';
import 'logic/settings_service.dart';
import 'logic/unified_sync_service.dart';
import 'logic/image_service.dart';
import 'logic/image_manager_service.dart';
import 'ui/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    WindowOptions windowOptions = const WindowOptions(
      size: Size(800, 900),
      center: true,
      title: 'GTD+',
    );
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await localNotifier.setup(
    appName: 'GTD+',
    shortcutPolicy: ShortcutPolicy.requireCreate,
  );
  await Alarm.init();

  // --- Inicialização dos Serviços ---
  final settingsService = SettingsService();
  final notificationService = NotificationService();
  await notificationService.init();
  final gtdRepository = GtdRepository();
  final imageService = ImageService();
  final imageManagerService = ImageManagerService(gtdRepository, imageService);
  final oneDriveService = OneDriveService();
  final backupService = BackupService(oneDriveService, gtdRepository);
  final syncService = UnifiedSyncService(gtdRepository, settingsService);
  final gtdService = GtdService(
      repository: gtdRepository,
      notificationService: notificationService,
      syncService: syncService);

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
        ChangeNotifierProvider(create: (context) => gtdService),
        ChangeNotifierProvider<ISyncService>(create: (context) => syncService),
        ChangeNotifierProvider(create: (context) => oneDriveService),
        ChangeNotifierProvider(create: (context) => backupService),
        ChangeNotifierProvider(create: (context) => imageManagerService),
      ],
      child: const GtdApp(),
    ),
  );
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
  if (uri.scheme == 'msauth' && uri.host == 'com.example.gtd_plus' && uri.path == '/auth') {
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

class _GtdAppState extends State<GtdApp> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    // Simular inicialização
    await Future.delayed(const Duration(seconds: 1));
    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GTD+',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      debugShowCheckedModeBanner: false,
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