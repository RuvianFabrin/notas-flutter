import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static const _databaseName = "gtd_plus.db";
  static const _databaseVersion = 3; // Atualizado para incluir campos de proteção
  static const table = 'entities';

  DatabaseHelper._privateConstructor();
  static final DatabaseHelper instance = DatabaseHelper._privateConstructor();
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }
  
  Future<String> get databasePath async {
    return join(await getDatabasesPath(), _databaseName);
  }

  _initDatabase() async {
    String path = await databasePath;
    return await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $table (
        id INTEGER PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT,
        type INTEGER NOT NULL,
        status INTEGER NOT NULL,
        createdAt INTEGER NOT NULL,
        lastUpdatedAt INTEGER NOT NULL,
        dueDate TEXT,
        parentId INTEGER,
        recurrence INTEGER NOT NULL DEFAULT 0,
        reminderOffsets TEXT NOT NULL DEFAULT '[]',
        weeklyRecurrenceDays TEXT NOT NULL DEFAULT '[]',
        tags TEXT NOT NULL DEFAULT '[]',
        totalMinutesSpent INTEGER NOT NULL DEFAULT 0,
        deletedAt INTEGER,
        isPinned INTEGER NOT NULL DEFAULT 0,
        highlightColor INTEGER,
        passwordHash TEXT,
        isProtected INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Migração da versão 1 para 2 (adicionar campos de UI)
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE $table ADD COLUMN deletedAt INTEGER');
      await db.execute('ALTER TABLE $table ADD COLUMN isPinned INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE $table ADD COLUMN highlightColor INTEGER');
    }
    
    // Migração da versão 2 para 3 (adicionar campos de proteção)
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE $table ADD COLUMN passwordHash TEXT');
      await db.execute('ALTER TABLE $table ADD COLUMN isProtected INTEGER NOT NULL DEFAULT 0');
    }
  }

  // Função para forçar atualização do schema
  Future<void> forceSchemaUpdate() async {
    try {
      final db = await database;
      
      // Verifica se as colunas existem
      final result = await db.rawQuery('PRAGMA table_info($table)');
      final columns = result.map((e) => e['name']).toList();
      
      if (!columns.contains('passwordHash')) {
        await db.execute('ALTER TABLE $table ADD COLUMN passwordHash TEXT');
        print('✅ Coluna passwordHash adicionada');
      }
      
      if (!columns.contains('isProtected')) {
        await db.execute('ALTER TABLE $table ADD COLUMN isProtected INTEGER NOT NULL DEFAULT 0');
        print('✅ Coluna isProtected adicionada');
      }
      
      if (!columns.contains('deletedAt')) {
        await db.execute('ALTER TABLE $table ADD COLUMN deletedAt INTEGER');
        print('✅ Coluna deletedAt adicionada');
      }
      
      if (!columns.contains('isPinned')) {
        await db.execute('ALTER TABLE $table ADD COLUMN isPinned INTEGER NOT NULL DEFAULT 0');
        print('✅ Coluna isPinned adicionada');
      }
      
      if (!columns.contains('highlightColor')) {
        await db.execute('ALTER TABLE $table ADD COLUMN highlightColor INTEGER');
        print('✅ Coluna highlightColor adicionada');
      }
      
      print('🔄 Migração do schema concluída');
    } catch (e) {
      print('❌ Erro na migração forçada: $e');
    }
  }
}
