import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  // Tornando o nome da base de dados uma constante pública
  static const databaseName = "notas_sync.db";
  static const databaseVersion =
      13; // INCREMENTADO: Para adicionar colunas de proteção

  static const entitiesTable = 'entities';

  DatabaseHelper._privateConstructor();
  static final DatabaseHelper instance = DatabaseHelper._privateConstructor();
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  // NOVO: Getter para o caminho do banco de dados
  Future<String> get databasePath async {
    return join(await getDatabasesPath(), databaseName);
  }

  // NOVO: Construtor para abrir uma base de dados em um caminho específico
  Future<Database> databaseFromPath(String path) async {
    return await openDatabase(path);
  }

  /// Usa uma conexão separada da do app, para a tarefa em segundo plano.
  ///
  /// Abre sem informar a versão, porque a atualização da estrutura trava o
  /// banco. Devolve false se não há banco ou se ele precisa ser atualizado: o
  /// app faz isso quando for aberto.
  Future<bool> openSeparateConnection() async {
    final path = await databasePath;
    if (!await databaseExists(path)) return false;
    final db = await openDatabase(path, singleInstance: false);
    if (await db.getVersion() != databaseVersion) {
      await db.close();
      return false;
    }
    _database = db;
    return true;
  }

  Future<void> closeSeparateConnection() async {
    await _database?.close();
    _database = null;
  }

  /// Cria um banco novo e vazio, com a estrutura atual.
  Future<Database> createAt(String path) => openDatabase(
        path,
        version: databaseVersion,
        onCreate: _onCreate,
        singleInstance: false,
      );

  _initDatabase() async {
    String path = await databasePath;
    return await openDatabase(
      path,
      version: databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $entitiesTable (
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
        isProtected INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (parentId) REFERENCES $entitiesTable (id)
      )
    ''');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 10) {
      await db.execute('DROP TABLE IF EXISTS $entitiesTable');
      await _onCreate(db, newVersion);
    }

    // NOVO: Migração para versão 11 - adicionar coluna deletedAt
    if (oldVersion < 11) {
      await db
          .execute('ALTER TABLE $entitiesTable ADD COLUMN deletedAt INTEGER');
    }

    // NOVO: Migração para versão 12 - adicionar colunas isPinned e highlightColor
    if (oldVersion < 12) {
      await db.execute(
          'ALTER TABLE $entitiesTable ADD COLUMN isPinned INTEGER NOT NULL DEFAULT 0');
      await db.execute(
          'ALTER TABLE $entitiesTable ADD COLUMN highlightColor INTEGER');
    }

    // NOVO: Migração para versão 13 - adicionar colunas de proteção
    if (oldVersion < 13) {
      await db
          .execute('ALTER TABLE $entitiesTable ADD COLUMN passwordHash TEXT');
      await db.execute(
          'ALTER TABLE $entitiesTable ADD COLUMN isProtected INTEGER NOT NULL DEFAULT 0');
    }
  }

  // Função para forçar atualização do schema
  Future<void> forceSchemaUpdate() async {
    try {
      final db = await database;

      // Verifica se as colunas existem
      final result = await db.rawQuery('PRAGMA table_info($entitiesTable)');
      final columns = result.map((e) => e['name']).toList();

      if (!columns.contains('passwordHash')) {
        await db
            .execute('ALTER TABLE $entitiesTable ADD COLUMN passwordHash TEXT');
        print('✅ Coluna passwordHash adicionada');
      }

      if (!columns.contains('isProtected')) {
        await db.execute(
            'ALTER TABLE $entitiesTable ADD COLUMN isProtected INTEGER NOT NULL DEFAULT 0');
        print('✅ Coluna isProtected adicionada');
      }

      if (!columns.contains('deletedAt')) {
        await db
            .execute('ALTER TABLE $entitiesTable ADD COLUMN deletedAt INTEGER');
        print('✅ Coluna deletedAt adicionada');
      }

      if (!columns.contains('isPinned')) {
        await db.execute(
            'ALTER TABLE $entitiesTable ADD COLUMN isPinned INTEGER NOT NULL DEFAULT 0');
        print('✅ Coluna isPinned adicionada');
      }

      if (!columns.contains('highlightColor')) {
        await db.execute(
            'ALTER TABLE $entitiesTable ADD COLUMN highlightColor INTEGER');
        print('✅ Coluna highlightColor adicionada');
      }

      print('🔄 Migração do schema concluída');
    } catch (e) {
      print('❌ Erro na migração forçada: $e');
    }
  }
}
