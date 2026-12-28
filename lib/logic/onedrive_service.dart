import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_archive.dart';
import 'settings_service.dart';

class OneDriveService extends ChangeNotifier {
  static const String _clientId = 'a9dfff66-7489-4c30-bfb5-24141cd5d92f';
  static const String _redirectUri = 'msauth://com.ruvian.notas/auth';
  static const String _scope = 'files.readwrite offline_access';
  static const String _folderName = 'backup_notas_sync';

  String? _accessToken;
  String? _refreshToken;
  DateTime? _tokenExpiry;
  String? _userEmail;

  bool _isAuthenticated = false;
  bool _isAuthenticating = false;

  bool get isAuthenticated => _isAuthenticated;
  bool get isAuthenticating => _isAuthenticating;
  String? get userEmail => _userEmail;

  /// Termina quando o acesso guardado foi carregado.
  late final Future<void> ready = _loadTokens();

  /// Se há uma conta conectada, mesmo sem internet agora.
  bool get hasAccount => _isAuthenticated || _refreshToken != null;

  // A Microsoft recusou o acesso guardado: só entrando de novo
  bool _loginExpired = false;

  OneDriveService() {
    ready;
  }

  void _readTokens(SharedPreferences prefs) {
    _accessToken = prefs.getString('onedrive_access_token');
    _refreshToken = prefs.getString('onedrive_refresh_token');
    final expiryMs = prefs.getInt('onedrive_token_expiry');
    _tokenExpiry = expiryMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(expiryMs);
    _userEmail = prefs.getString('onedrive_user_email');
  }

  Future<void> _loadTokens() async {
    final prefs = await SharedPreferences.getInstance();
    _readTokens(prefs);

    if (_isTokenValid()) {
      _isAuthenticated = true;
      print('🔐 ONEDRIVE: Token válido carregado! isAuthenticated = $_isAuthenticated, userEmail = $_userEmail');
      notifyListeners();
    } else if (_refreshToken != null) {
      await _refreshAccessToken();
    }
  }

  Future<void> authenticate() async {
    print('🔐 ONEDRIVE: Método authenticate() chamado!');
    _isAuthenticating = true;
    print('🔐 ONEDRIVE: _isAuthenticating definido como true');
    notifyListeners();
    print('🔐 ONEDRIVE: notifyListeners() chamado após definir _isAuthenticating');
    
    try {
      print('🔐 ONEDRIVE: Construindo URL de autenticação...');
      final authUrl = Uri.parse('https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize').replace(queryParameters: {
        'client_id': _clientId, 'response_type': 'code', 'redirect_uri': _redirectUri, 'scope': _scope, 'response_mode': 'query',
      });
      print('🔐 ONEDRIVE: URL construída: $authUrl');
      
      print('🔐 ONEDRIVE: Verificando se pode lançar URL...');
      if (await canLaunchUrl(authUrl)) {
        print('🔐 ONEDRIVE: URL pode ser lançada, chamando launchUrl...');
        await launchUrl(authUrl, mode: LaunchMode.externalApplication);
        print('🔐 ONEDRIVE: launchUrl chamado com sucesso!');
      } else {
        print('❌ ONEDRIVE: ERRO - Não pode lançar URL!');
        throw Exception('Não foi possível abrir o navegador para autenticação');
      }
    } catch (e) {
      print('❌ ONEDRIVE: ERRO no authenticate(): $e');
      rethrow;
    } finally {
      _isAuthenticating = false;
      print('🔐 ONEDRIVE: _isAuthenticating definido como false no finally');
      notifyListeners();
      print('🔐 ONEDRIVE: notifyListeners() chamado no finally');
    }
  }

  Future<bool> handleAuthCode(String code) async {
    _isAuthenticating = true;
    notifyListeners();
    try {
      final response = await http.post(
        Uri.parse('https://login.microsoftonline.com/consumers/oauth2/v2.0/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'client_id': _clientId, 'scope': _scope, 'code': code, 'redirect_uri': _redirectUri, 'grant_type': 'authorization_code'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _accessToken = data['access_token'];
        _refreshToken = data['refresh_token'];
        _tokenExpiry = DateTime.now().add(Duration(seconds: data['expires_in']));
        await _saveTokens();
        await _getUserInfo();
        _isAuthenticated = true;
        print('🔐 ONEDRIVE: Autenticação bem-sucedida! isAuthenticated = $_isAuthenticated, userEmail = $_userEmail');
        notifyListeners(); // Notificar imediatamente após autenticar
        print('🔐 ONEDRIVE: notifyListeners() chamado após autenticação bem-sucedida');
        return true;
      }
      return false;
    } finally {
      _isAuthenticating = false;
      notifyListeners();
    }
  }

  Future<bool> _refreshAccessToken() async {
    try {
      // O app e a tarefa em segundo plano renovam o acesso cada um por si:
      // aproveita o que o outro já tiver guardado
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _readTokens(prefs);
      if (_isTokenValid()) {
        _isAuthenticated = true;
        notifyListeners();
        return true;
      }
      if (_refreshToken == null) return false;

      final response = await http.post(
        Uri.parse('https://login.microsoftonline.com/consumers/oauth2/v2.0/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'client_id': _clientId, 'scope': _scope, 'refresh_token': _refreshToken!, 'grant_type': 'refresh_token'},
      ).timeout(const Duration(seconds: 30));
      _loginExpired = response.statusCode == 400 || response.statusCode == 401;
      if (response.statusCode == 200) {
        await prefs.reload();
        if (prefs.getString('onedrive_refresh_token') == null) {
          // A pessoa desconectou enquanto o acesso era renovado
          _readTokens(prefs);
          return false;
        }
        final data = jsonDecode(response.body);
        _accessToken = data['access_token'];
        if (data['refresh_token'] != null) _refreshToken = data['refresh_token'];
        _tokenExpiry = DateTime.now().add(Duration(seconds: data['expires_in']));
        await _saveTokens();
        _isAuthenticated = true;
        if (_userEmail == null) await _getUserInfo();
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('❌ Acesso ao OneDrive não renovado: $e');
    }
    return false;
  }

  Future<void> _getUserInfo() async {
    try {
      final response = await http.get(
        Uri.parse('https://graph.microsoft.com/v1.0/me'),
        headers: {'Authorization': 'Bearer $_accessToken'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _userEmail = data['mail'] ?? data['userPrincipalName'];
        await _saveTokens();
        notifyListeners();
      }
    } catch (e) {
      //
    }
  }

  Future<void> logout() async {
    await SettingsService().forgetBackups();
    _accessToken = null;
    _refreshToken = null;
    _tokenExpiry = null;
    _userEmail = null;
    _isAuthenticated = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('onedrive_access_token');
    await prefs.remove('onedrive_refresh_token');
    await prefs.remove('onedrive_token_expiry');
    await prefs.remove('onedrive_user_email');
    notifyListeners();
  }

  Future<void> _saveTokens() async {
    final prefs = await SharedPreferences.getInstance();
    if (_accessToken != null) await prefs.setString('onedrive_access_token', _accessToken!);
    if (_refreshToken != null) await prefs.setString('onedrive_refresh_token', _refreshToken!);
    if (_tokenExpiry != null) await prefs.setInt('onedrive_token_expiry', _tokenExpiry!.millisecondsSinceEpoch);
    if (_userEmail != null) await prefs.setString('onedrive_user_email', _userEmail!);
  }

  bool _isTokenValid() {
    return _accessToken != null && _tokenExpiry != null && _tokenExpiry!.isAfter(DateTime.now().add(const Duration(minutes: 5)));
  }

  /// Envia um backup já pronto e confere se chegou inteiro.
  /// Devolve o nome com que ficou guardado.
  Future<String> upload(Uint8List bytes) async {
    await _requireToken();
    final name = 'backup_${DateTime.now().millisecondsSinceEpoch}.zip';
    final response = await http.put(
      Uri.parse('https://graph.microsoft.com/v1.0/me/drive/root:/$_folderName/$name:/content'),
      headers: {'Authorization': 'Bearer $_accessToken', 'Content-Type': 'application/zip'},
      body: bytes,
    ).timeout(const Duration(minutes: 8));
    if (response.statusCode != 200 && response.statusCode != 201) {
      debugPrint('❌ Falha no upload: ${response.statusCode}');
      if (response.statusCode == 507) {
        throw const BackupException('O OneDrive está sem espaço.');
      }
      if (response.statusCode >= 500 || response.statusCode == 429) {
        throw const SocketException('OneDrive indisponível');
      }
      throw BackupException('O OneDrive recusou o backup (erro ${response.statusCode}).');
    }
    if (jsonDecode(response.body)['size'] != bytes.length) {
      throw const BackupException('O backup não chegou inteiro ao OneDrive. Tente de novo.');
    }
    return name;
  }

  Future<void> _requireToken() async {
    if (_isTokenValid() || await _refreshAccessToken()) return;
    if (_refreshToken == null || _loginExpired) {
      throw const BackupException('Abra o app e entre no OneDrive de novo.');
    }
    throw const SocketException('OneDrive fora de alcance');
  }

  // NOVO: Listar backups disponíveis no OneDrive
  Future<List<BackupFile>> listBackups() async {
    if (!_isTokenValid()) {
      if (!await _refreshAccessToken()) return [];
    }

    try {
      final uri = Uri.parse('https://graph.microsoft.com/v1.0/me/drive/root:/$_folderName:/children');
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $_accessToken'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final files = (data['value'] as List)
            .where((file) => file['name'].toString().startsWith('backup_') && file['name'].toString().endsWith('.zip'))
            .map((file) => BackupFile(
                  name: file['name'],
                  size: file['size'],
                  dateCreated: DateTime.parse(file['createdDateTime']).toLocal(),
                  downloadUrl: file['@microsoft.graph.downloadUrl'],
                ))
            .toList();
        
        // Ordena por data de criação (mais recente primeiro)
        files.sort((a, b) => b.dateCreated.compareTo(a.dateCreated));
        debugPrint('📋 Encontrados ${files.length} backups no OneDrive');
        return files;
      }
      
      debugPrint('❌ Erro ao listar backups: ${response.statusCode}');
      return [];
    } catch (e) {
      debugPrint('❌ Exceção ao listar backups: $e');
      return [];
    }
  }

  /// Baixa um backup, sem alterar nada no aparelho.
  Future<Uint8List> download(BackupFile backupFile) async {
    final response = await http.get(Uri.parse(backupFile.downloadUrl));
    if (response.statusCode != 200) {
      debugPrint('❌ Erro ao baixar backup: ${response.statusCode}');
      throw const BackupException(
          'Não foi possível baixar o backup. Atualize a lista e tente de novo.');
    }
    if (response.bodyBytes.length != backupFile.size) {
      throw const BackupException('O backup não baixou inteiro. Tente de novo.');
    }
    return response.bodyBytes;
  }

  /// Delete um arquivo no OneDrive
  Future<bool> deleteFile(String fileName) async {
    if (!isAuthenticated) {
      debugPrint('❌ OneDrive não autenticado para deletar arquivo');
      return false;
    }

    try {
      debugPrint('🗑️ Deletando arquivo do OneDrive: $fileName');
      
      final response = await http.delete(
        Uri.parse('https://graph.microsoft.com/v1.0/me/drive/root:/$_folderName/$fileName'),
        headers: {'Authorization': 'Bearer $_accessToken'},
      );

      if (response.statusCode == 204) {
        debugPrint('✅ Arquivo deletado com sucesso: $fileName');
        return true;
      } else {
        debugPrint('❌ Erro ao deletar arquivo (${response.statusCode}): ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('❌ Exceção ao deletar arquivo: $e');
      return false;
    }
  }
}

// NOVO: Classe para representar arquivos de backup
class BackupFile {
  final String name;
  final int size;
  final DateTime dateCreated;
  final String downloadUrl;

  BackupFile({
    required this.name,
    required this.size,
    required this.dateCreated,
    required this.downloadUrl,
  });

  String get formattedSize {
    if (size < 1024) return '${size}B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)}KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  String get formattedDate {
    return '${dateCreated.day.toString().padLeft(2, '0')}/${dateCreated.month.toString().padLeft(2, '0')}/${dateCreated.year} ${dateCreated.hour.toString().padLeft(2, '0')}:${dateCreated.minute.toString().padLeft(2, '0')}';
  }
}

