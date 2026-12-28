import 'package:sqflite/sqflite.dart';
import '../data/interfaces.dart';
import 'models.dart';
import 'db.dart';

class GtdRepository implements IGtdRepository {
  final DatabaseHelper _dbHelper;
  final String? _dbPath;

  GtdRepository() : _dbHelper = DatabaseHelper.instance, _dbPath = null;
  GtdRepository.fromPath(this._dbPath) : _dbHelper = DatabaseHelper.instance;

  Future<Database> get _database async {
    if (_dbPath != null) {
      return await _dbHelper.databaseFromPath(_dbPath!);
    }
    return await _dbHelper.database;
  }

  @override
  Future<Entity> create(Entity entity) async {
    final db = await _database;
    await db.insert(DatabaseHelper.entitiesTable, entity.toMap());
    return entity;
  }
  
  @override
  Future<Entity?> getById(int id) async {
      final db = await _database;
      final maps = await db.query(
        DatabaseHelper.entitiesTable,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (maps.isNotEmpty) {
        return Entity.fromMap(maps.first);
      }
      return null;
  }

  @override
  Future<List<Entity>> getAll() async {
    print('🗄️ REPO: Buscando todas as entidades...');
    final db = await _database;
    final List<Map<String, dynamic>> maps =
        await db.query(DatabaseHelper.entitiesTable);
    print('🗄️ REPO: Encontradas ${maps.length} entidades no banco');
    if (maps.isNotEmpty) {
      print('🗄️ REPO: Primeira entidade: ${maps.first}');
    }
    final entities = List.generate(maps.length, (i) => Entity.fromMap(maps[i]));
    print('🗄️ REPO: Convertidas ${entities.length} entidades para objetos');
    return entities;
  }

  @override
  Future<int> update(Entity entity) async {
    final db = await _database;
    return await db.update(
      DatabaseHelper.entitiesTable,
      entity.toMap(),
      where: 'id = ?',
      whereArgs: [entity.id],
    );
  }

  @override
  Future<void> clearAndInsert(List<Entity> entities) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete(DatabaseHelper.entitiesTable);
      for (final entity in entities) {
        await txn.insert(
          DatabaseHelper.entitiesTable,
          entity.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<int> delete(int id) async {
    final db = await _database;
    return await db.delete(
      DatabaseHelper.entitiesTable,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> forceSchemaUpdate() async {
    await _dbHelper.forceSchemaUpdate();
  }

  static const _basesTable = 'sync_bases';

  Future<void> _createBasesTable(DatabaseExecutor db) => db.execute(
      'CREATE TABLE IF NOT EXISTS $_basesTable '
      '(id INTEGER PRIMARY KEY, lastUpdatedAt INTEGER NOT NULL)');

  Future<Map<int, int>> _readBases(DatabaseExecutor db) async {
    await _createBasesTable(db);
    return {
      for (final row in await db.query(_basesTable))
        row['id'] as int: row['lastUpdatedAt'] as int,
    };
  }

  Future<void> _writeBases(DatabaseExecutor db, Map<int, int> bases) async {
    await _createBasesTable(db);
    final batch = db.batch();
    bases.forEach((id, lastUpdatedAt) => batch.insert(
          _basesTable,
          {'id': id, 'lastUpdatedAt': lastUpdatedAt},
          conflictAlgorithm: ConflictAlgorithm.replace,
        ));
    await batch.commit(noResult: true);
  }

  /// Data da última versão de cada nota em comum com o PC.
  Future<Map<int, int>> getSyncBases() async => _readBases(await _database);

  Future<void> saveSyncBases(Map<int, int> bases) async {
    final db = await _database;
    await db.transaction((txn) => _writeBases(txn, bases));
  }

  /// Junta as entidades recebidas às locais em uma única transação, gravando
  /// só o que mudou. Assim, nada salvo durante a sincronização se perde.
  ///
  /// [merge] recebe a data da última versão em comum de cada nota. No PC, ela
  /// vem do celular em [remoteBases]. No celular, está guardada aqui, e [sent]
  /// traz as versões que ele acabou de enviar.
  /// Retorna true se algo mudou aqui.
  Future<bool> mergeWith(
    List<Entity> incoming,
    List<Entity> Function(
            List<Entity> local, List<Entity> incoming, Map<int, int> bases)
        merge, {
    Map<int, int>? remoteBases,
    Map<int, int> sent = const {},
  }) async {
    final db = await _database;
    return db.transaction((txn) async {
      final bases = remoteBases ?? await _readBases(txn);
      if (remoteBases == null) {
        for (final entity in incoming) {
          // O PC ficou com a versão enviada: ela passa a ser a em comum
          if (sent[entity.id] == entity.lastUpdatedAt) {
            bases[entity.id] = entity.lastUpdatedAt;
          }
        }
      }

      final rows = await txn.query(DatabaseHelper.entitiesTable);
      final local = rows.map(Entity.fromMap).toList();
      final localById = {for (final entity in local) entity.id: entity};
      var changed = false;
      for (final entity in merge(local, incoming, bases)) {
        if (identical(entity, localById[entity.id])) continue;
        changed = true;
        await txn.insert(
          DatabaseHelper.entitiesTable,
          entity.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      if (remoteBases == null) {
        await _writeBases(txn,
            {for (final entity in incoming) entity.id: entity.lastUpdatedAt});
      }
      return changed;
    });
  }

  Future<void> updateAll(List<Entity> entities) async {
    final db = await _database;
    final batch = db.batch();
    for (var entity in entities) {
      batch.insert(
        DatabaseHelper.entitiesTable,
        entity.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }
}

