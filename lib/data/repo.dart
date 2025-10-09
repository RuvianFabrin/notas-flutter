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

