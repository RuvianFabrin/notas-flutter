import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive_io.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db.dart';

class OneDriveService extends ChangeNotifier {
  static const String _clientId = 'a9dfff66-7489-4c30-bfb5-24141cd5d92f';
  static const String _redirectUri = 'msauth://com.example.notas_sync/auth';
  static const String _scope = 'files.readwrite offline_access';
  static const String _folderName = 'backup_notas_sync';
  static const String _imagesFolderName = 'gtd_images';

  String? _accessToken;
  String? _refreshToken;
  DateTime? _tokenExpiry;
  String? _userEmail;

  bool _isAuthenticated = false;
  bool _isAuthenticating = false;

  bool get isAuthenticated => _isAuthenticated;
  bool get isAuthenticating => _isAuthenticating;
  String? get userEmail => _userEmail;

  OneDriveService() {
    _loadTokens();
  }

  Future<void> _loadTokens() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('onedrive_access_token');
    _refreshToken = prefs.getString('onedrive_refresh_token');
    final expiryMs = prefs.getInt('onedrive_token_expiry');
    if (expiryMs != null) {
      _tokenExpiry = DateTime.fromMillisecondsSinceEpoch(expiryMs);
    }
    _userEmail = prefs.getString('onedrive_user_email');
    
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
    if (_refreshToken == null) return false;
    try {
      final response = await http.post(
        Uri.parse('https://login.microsoftonline.com/consumers/oauth2/v2.0/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'client_id': _clientId, 'scope': _scope, 'refresh_token': _refreshToken!, 'grant_type': 'refresh_token'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _accessToken = data['access_token'];
        if (data['refresh_token'] != null) _refreshToken = data['refresh_token'];
        _tokenExpiry = DateTime.now().add(Duration(seconds: data['expires_in']));
        await _saveTokens();
        _isAuthenticated = true;
        await _getUserInfo();
        notifyListeners();
        return true;
      }
    } catch (e) {
      //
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

  Future<Directory> get _imagesDir async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, _imagesFolderName));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<bool> backupData() async {
    if (!_isTokenValid()) {
        if(!await _refreshAccessToken()) return false;
    }
    
    try {
      final dbPath = await DatabaseHelper.instance.databasePath;
      final databaseFile = File(dbPath);
      final imagesDir = await _imagesDir;

      final tempDir = await getTemporaryDirectory();
      final zipFilePath = p.join(tempDir.path, 'backup_${DateTime.now().millisecondsSinceEpoch}.zip');
      
      var encoder = ZipFileEncoder();
      encoder.create(zipFilePath);
      encoder.addFile(databaseFile, p.basename(databaseFile.path));
      if (await imagesDir.exists()) {
        encoder.addDirectory(imagesDir, includeDirName: true);
      }
      encoder.close();

      final zipFile = File(zipFilePath);
      final fileBytes = await zipFile.readAsBytes();
      final fileName = p.basename(zipFile.path);

      final uri = Uri.parse('https://graph.microsoft.com/v1.0/me/drive/root:/$_folderName/$fileName:/content');
      final response = await http.put(
        uri,
        headers: {'Authorization': 'Bearer $_accessToken', 'Content-Type': 'application/zip'},
        body: fileBytes,
      );

      await zipFile.delete();
      debugPrint(response.statusCode == 201 || response.statusCode == 200 
          ? '✅ Backup enviado para OneDrive com sucesso!' 
          : '❌ Falha no upload: ${response.statusCode}');
      return response.statusCode == 201 || response.statusCode == 200;
    } catch (e) {
      debugPrint('❌ Exceção no backup do OneDrive: $e');
      return false;
    }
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
                  dateCreated: DateTime.parse(file['createdDateTime']),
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

  // NOVO: Restaurar backup do OneDrive
  Future<bool> restoreData(BackupFile backupFile) async {
    if (!_isTokenValid()) {
      if (!await _refreshAccessToken()) return false;
    }

    try {
      debugPrint('📥 Baixando backup: ${backupFile.name}');
      
      // Baixa o arquivo zip
      final response = await http.get(Uri.parse(backupFile.downloadUrl));
      if (response.statusCode != 200) {
        debugPrint('❌ Erro ao baixar backup: ${response.statusCode}');
        return false;
      }

      // Salva o arquivo temporariamente
      final tempDir = await getTemporaryDirectory();
      final zipFile = File(p.join(tempDir.path, backupFile.name));
      await zipFile.writeAsBytes(response.bodyBytes);
      debugPrint('💾 Backup baixado: ${zipFile.path}');

      // Extrai o arquivo zip
      final archive = ZipDecoder().decodeBytes(zipFile.readAsBytesSync());
      
      // Restaura o banco de dados
      final dbPath = await DatabaseHelper.instance.databasePath;
      final databaseFile = File(dbPath);
      
      for (final file in archive) {
        if (file.name.endsWith('.db')) {
          debugPrint('📊 Restaurando banco de dados...');
          if (await databaseFile.exists()) {
            await databaseFile.delete();
          }
          await databaseFile.writeAsBytes(file.content as List<int>);
          debugPrint('✅ Banco de dados restaurado');
        }
      }

      // Restaura as imagens
      final imagesDir = await _imagesDir;
      if (await imagesDir.exists()) {
        await imagesDir.delete(recursive: true);
      }
      await imagesDir.create(recursive: true);

      for (final file in archive) {
        if (file.isFile && file.name.contains(_imagesFolderName)) {
          final fileName = p.basename(file.name);
          final imageFile = File(p.join(imagesDir.path, fileName));
          await imageFile.writeAsBytes(file.content as List<int>);
          debugPrint('🖼️ Imagem restaurada: $fileName');
        }
      }

      // Limpa arquivo temporário
      await zipFile.delete();
      debugPrint('✅ Restore concluído com sucesso!');
      return true;

    } catch (e) {
      debugPrint('❌ Exceção no restore: $e');
      return false;
    }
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

