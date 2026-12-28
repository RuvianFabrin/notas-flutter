import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../data/db.dart';
import '../data/repo.dart';

/// Problema que a pessoa pode entender, com a mensagem já pronta para a tela.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Não há notas para guardar. É normal em um app recém-instalado.
class EmptyBackupException extends BackupException {
  const EmptyBackupException()
      : super('Não há notas para guardar ou recuperar.');
}

/// Monta e recupera o arquivo de backup: um zip com o banco e as imagens.
class BackupArchive {
  const BackupArchive({
    required this.repository,
    required this.imagesDirectory,
    required this.temporaryDirectory,
  });

  static const _imagesFolder = 'gtd_images';

  final GtdRepository repository;
  final Future<Directory> Function() imagesDirectory;
  final Future<Directory> Function() temporaryDirectory;

  /// Cria o backup e o confere, do mesmo jeito que a recuperação fará.
  Future<Uint8List> create() => _withTempDir((temp) async {
        final snapshot = File(p.join(temp.path, DatabaseHelper.databaseName));
        await repository.exportTo(snapshot.path);

        final archive = Archive();
        void add(String name, List<int> bytes) =>
            archive.addFile(ArchiveFile(name, bytes.length, bytes));
        add(DatabaseHelper.databaseName, await snapshot.readAsBytes());
        final images = await imagesDirectory();
        if (await images.exists()) {
          await for (final file in images.list()) {
            if (file is File) {
              add('$_imagesFolder/${p.basename(file.path)}',
                  await file.readAsBytes());
            }
          }
        }

        final bytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
        await _open(bytes, temp);
        return bytes;
      });

  /// Resumo das notas e imagens atuais: só muda se algo delas mudar.
  Future<String> fingerprint() async {
    final entities = await repository.getAll()
      ..sort((a, b) => a.id.compareTo(b.id));
    final images = <String>[];
    final directory = await imagesDirectory();
    if (await directory.exists()) {
      await for (final file in directory.list()) {
        if (file is File) {
          images.add('${p.basename(file.path)}:${await file.length()}');
        }
      }
    }
    images.sort();
    return sha256
        .convert(utf8.encode(
            jsonEncode([entities.map((e) => e.toMap()).toList(), images])))
        .toString();
  }

  /// Troca as notas atuais pelas do backup e devolve quantas vieram.
  ///
  /// Tudo é lido e conferido antes. As notas são trocadas em uma transação: ou
  /// entram todas, ou as atuais continuam como estavam.
  Future<int> restore(List<int> bytes) => _withTempDir((temp) async {
        final backup = await _open(bytes, temp);
        final images = await imagesDirectory();
        await images.create(recursive: true);

        // As imagens entram antes das notas que as usam. Nenhuma é apagada, e
        // a troca de nome no fim evita deixar uma imagem pela metade
        for (final MapEntry(key: name, value: content)
            in backup.images.entries) {
          final target = File(p.join(images.path, name));
          final partial = File('${target.path}.parcial');
          await partial.writeAsBytes(content, flush: true);
          await partial.rename(target.path);
        }
        await repository.replaceAll(backup.data);
        return backup.data.entities.where((e) => !e.isDeleted).length;
      });

  Future<({BackupData data, Map<String, List<int>> images})> _open(
      List<int> bytes, Directory temp) async {
    List<int>? database;
    final images = <String, List<int>>{};
    try {
      for (final file in ZipDecoder().decodeBytes(bytes, verify: true)) {
        if (!file.isFile) continue;
        final parts = file.name.split('/');
        final name = parts.last;
        if (parts.length == 1 && name.endsWith('.db')) {
          if (database != null) throw const FormatException('dois bancos');
          database = file.content as List<int>;
        } else if (parts.length == 2 &&
            parts.first == _imagesFolder &&
            _isSafeName(name)) {
          images[name] = file.content as List<int>;
        }
      }
    } catch (e) {
      debugPrint('❌ Backup ilegível: $e');
      throw const BackupException('O arquivo de backup está com defeito.');
    }
    if (database == null) {
      throw const BackupException('O arquivo de backup está com defeito.');
    }

    final file = File(p.join(temp.path, 'conferir.db'));
    await file.writeAsBytes(database, flush: true);
    final BackupData data;
    try {
      data = await GtdRepository.readBackup(file.path);
    } on BackupException {
      rethrow;
    } catch (e) {
      debugPrint('❌ Banco do backup inválido: $e');
      throw const BackupException('As notas deste backup estão com defeito.');
    }
    if (data.entities.every((e) => e.isPurged)) {
      throw const EmptyBackupException();
    }
    return (data: data, images: images);
  }

  static bool _isSafeName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      utf8.encode(name).length < 200 &&
      !name.contains(RegExp(r'[/\\\x00]'));

  Future<T> _withTempDir<T>(Future<T> Function(Directory) action) async {
    final temp = await (await temporaryDirectory()).createTemp('backup_');
    try {
      return await action(temp);
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
