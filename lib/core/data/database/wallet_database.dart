import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class WalletDatabase {
  WalletDatabase._(this.database);

  static const schemaVersion = 4;
  static const fileName = 'qwold_wallet.db';

  final Database database;

  static Future<WalletDatabase> open({
    DatabaseFactory? factory,
    String? databasePath,
  }) async {
    final selectedFactory = factory ?? databaseFactory;
    final selectedPath =
        databasePath ??
        path.join(await selectedFactory.getDatabasesPath(), fileName);
    final database = await selectedFactory.openDatabase(
      selectedPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
    return WalletDatabase._(database);
  }

  static Future<void> _createSchema(Database database, int version) async {
    await database.execute('''
      CREATE TABLE wallets (
        id TEXT PRIMARY KEY NOT NULL,
        card_type TEXT NOT NULL,
        public_key_hex TEXT NOT NULL,
        is_current INTEGER NOT NULL DEFAULT 0 CHECK (is_current IN (0, 1)),
        created_at_ms INTEGER NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        is_ready INTEGER NOT NULL DEFAULT 1,
        is_deleting INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await database.execute('''
      CREATE UNIQUE INDEX one_current_wallet
      ON wallets (is_current) WHERE is_current = 1
    ''');
    await database.execute('''
      CREATE TABLE tokens (
        id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        network TEXT NOT NULL,
        usd REAL NOT NULL DEFAULT 0,
        usd_24h_change REAL NOT NULL DEFAULT 0,
        UNIQUE (code, network)
      )
    ''');
    await _createAddressesTable(database);
    await database.execute('''
      CREATE TABLE app_state (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE recovery_operations (
        id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL,
        status TEXT NOT NULL,
        next_step INTEGER NOT NULL,
        wallet_id TEXT,
        completed_card_indexes TEXT NOT NULL DEFAULT '[]',
        last_error_code TEXT,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _createAddressesTable(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE addresses (
        id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
        wallet_id TEXT NOT NULL REFERENCES wallets(id) ON DELETE CASCADE,
        token_code TEXT NOT NULL,
        network TEXT NOT NULL,
        address TEXT NOT NULL,
        address_type TEXT NOT NULL,
        public_key TEXT,
        compressed_public_key TEXT,
        balance REAL NOT NULL DEFAULT 0,
        name TEXT NOT NULL DEFAULT '',
        symbol TEXT NOT NULL DEFAULT '',
        usd REAL NOT NULL DEFAULT 0,
        usd_24h_change REAL NOT NULL DEFAULT 0,
        precision INTEGER NOT NULL DEFAULT 8,
        logo_url TEXT NOT NULL DEFAULT '',
        contract_address TEXT NOT NULL DEFAULT '',
        UNIQUE (wallet_id, token_code, network, address_type, address, symbol, contract_address)
      )
    ''');
  }

  static Future<void> _upgradeSchema(
    Database database,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await database.execute('ALTER TABLE addresses RENAME TO addresses_v1');
      await _createAddressesTable(database);
      await database.execute('''
        INSERT INTO addresses (
          id, wallet_id, token_code, network, address, address_type,
          public_key, compressed_public_key, balance, name, symbol, usd,
          usd_24h_change, precision, logo_url, contract_address
        )
        SELECT
          id, wallet_id, token_code, network, address, address_type,
          public_key, compressed_public_key, balance, name, symbol, usd,
          usd_24h_change, precision, logo_url, ''
        FROM addresses_v1
      ''');
      await database.execute('DROP TABLE addresses_v1');
    }
    if (oldVersion < 3) {
      if (await _tableExists(database, 'tokens')) {
        await database.execute('''
          UPDATE OR REPLACE tokens
          SET code = 'SOLANA'
          WHERE upper(code) = 'SOL'
        ''');
      }
      if (await _tableExists(database, 'addresses')) {
        await database.execute('''
          UPDATE OR REPLACE addresses
          SET token_code = 'SOLANA'
          WHERE upper(token_code) = 'SOL'
        ''');
      }
    }
    if (oldVersion < 4) {
      await database.execute(
        "ALTER TABLE wallets ADD COLUMN name TEXT NOT NULL DEFAULT ''",
      );
      await database.execute(
        'ALTER TABLE wallets ADD COLUMN is_ready INTEGER NOT NULL DEFAULT 1',
      );
      await database.execute(
        'ALTER TABLE wallets ADD COLUMN is_deleting INTEGER NOT NULL DEFAULT 0',
      );
      if (await _tableExists(database, 'app_state')) {
        final rows = await database.query('app_state', columns: ['key']);
        for (final row in rows) {
          final key = row['key']! as String;
          final parts = key.split(':');
          if (parts.length >= 4 &&
              parts[1] == 'v1' &&
              (parts[0] == 'earn_supply' || parts[0] == 'earn_withdraw')) {
            final next =
                '${parts[0]}:v2:${parts[2]}:mainnet:${parts.skip(3).join(':')}';
            await database.rawInsert(
              'INSERT OR IGNORE INTO app_state (key, value, updated_at_ms) SELECT ?, value, updated_at_ms FROM app_state WHERE key = ?',
              [next, key],
            );
            await database.delete(
              'app_state',
              where: 'key = ?',
              whereArgs: [key],
            );
          }
        }
      }
    }
  }

  static Future<bool> _tableExists(
    DatabaseExecutor database,
    String tableName,
  ) async {
    final rows = await database.query(
      'sqlite_master',
      columns: const ['name'],
      where: 'type = ? AND name = ?',
      whereArgs: ['table', tableName],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> close() => database.close();
}
