import 'dart:convert';

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:sqflite/sqflite.dart';

class WalletRepository {
  const WalletRepository(this._database);

  final Database _database;

  Future<void> save(WalletRecord wallet) async {
    await _database.insert(
      'wallets',
      _walletToMap(wallet),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<WalletRecord?> getById(String id) async {
    final rows = await _database.query(
      'wallets',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _walletFromMap(rows.single);
  }

  Future<WalletRecord?> getCurrent() async {
    final rows = await _database.query(
      'wallets',
      where: 'is_current = 1 AND is_ready = 1 AND is_deleting = 0',
      limit: 1,
    );
    return rows.isEmpty ? null : _walletFromMap(rows.single);
  }

  Future<void> setCurrent(String id) async {
    await _database.transaction((transaction) async {
      final exists = Sqflite.firstIntValue(
        await transaction.rawQuery(
          'SELECT COUNT(*) FROM wallets WHERE id = ? AND is_ready = 1 AND is_deleting = 0',
          [id],
        ),
      );
      if (exists != 1) {
        throw StateError('Wallet $id does not exist.');
      }
      await transaction.update('wallets', {'is_current': 0});
      await transaction.update(
        'wallets',
        {'is_current': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<List<WalletRecord>> list({bool includeDeleting = false}) async {
    final rows = await _database.query(
      'wallets',
      where: includeDeleting ? null : 'is_ready = 1 AND is_deleting = 0',
      orderBy: 'created_at_ms, id',
    );
    return rows.map(_walletFromMap).toList(growable: false);
  }

  Future<void> rename(String id, String name) async {
    final value = name.trim();
    if (value.isEmpty || value.runes.length > 24) {
      throw ArgumentError('Wallet name must contain 1–24 characters.');
    }
    await _database.update(
      'wallets',
      {'name': value},
      where: 'id = ? AND is_deleting = 0',
      whereArgs: [id],
    );
  }

  /// Publish only after all local secrets, addresses and registration work exist.
  Future<void> activateReady(String id) async {
    await _database.transaction((txn) async {
      final rows = await txn.query(
        'wallets',
        where: 'id = ? AND is_deleting = 0',
        whereArgs: [id],
      );
      if (rows.isEmpty) throw StateError('Wallet is unavailable.');
      await txn.update('wallets', {'is_current': 0});
      await txn.update(
        'wallets',
        {'is_ready': 1, 'is_current': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> markDeleting(String id) async {
    await _database.update(
      'wallets',
      {'is_deleting': 1, 'is_current': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Exact namespace matching: never delete shared chain/token/market catalogs.
  Future<void> removeLocalData(String id) async {
    await _database.transaction((txn) async {
      final rows = await txn.query('app_state', columns: ['key', 'value']);
      for (final row in rows) {
        final key = row['key']! as String;
        if (walletCacheOwner(key) == id) {
          await txn.delete('app_state', where: 'key = ?', whereArgs: [key]);
        } else if (key == 'pendingWalletRegistrations') {
          final pending = Map<String, dynamic>.from(
            jsonDecode(row['value']! as String) as Map,
          )..remove(id);
          await txn.update(
            'app_state',
            {'value': jsonEncode(pending)},
            where: 'key = ?',
            whereArgs: [key],
          );
        }
      }
      await txn.delete(
        'recovery_operations',
        where: 'wallet_id = ?',
        whereArgs: [id],
      );
      await txn.delete('wallets', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> delete(String id) =>
      _database.delete('wallets', where: 'id = ?', whereArgs: [id]);
}

class CurrentAccountRepository {
  const CurrentAccountRepository(this._wallets);

  final WalletRepository _wallets;

  Future<WalletRecord?> getCurrent() => _wallets.getCurrent();
  Future<void> select(String walletId) => _wallets.setCurrent(walletId);
}

class NetworkSelectionRepository {
  const NetworkSelectionRepository(this._preferences);

  final AppPreferences _preferences;

  Future<WalletNetwork> getCurrent() async {
    final stored = await _preferences.getString(
      AppPreferenceKeys.currentNetwork,
    );
    return WalletNetwork.values
            .where((network) => network.name == stored)
            .firstOrNull ??
        WalletNetwork.mainnet;
  }

  Future<void> select(WalletNetwork network) =>
      _preferences.setString(AppPreferenceKeys.currentNetwork, network.name);
}

class TokenRepository {
  const TokenRepository(this._database);

  final Database _database;

  Future<int> upsert(TokenRecord token) async {
    return _database.insert('tokens', {
      if (token.id != null) 'id': token.id,
      'code': canonicalWalletChainCode(token.code),
      'name': token.name,
      'network': token.network.name,
      'usd': token.usd,
      'usd_24h_change': token.usd24hChange,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<TokenRecord>> list(WalletNetwork network) async {
    final rows = await _database.query(
      'tokens',
      where: 'network = ?',
      whereArgs: [network.name],
      orderBy: 'id',
    );
    final unique = <String, TokenRecord>{};
    for (final row in rows) {
      final token = _tokenFromMap(row);
      unique.putIfAbsent(canonicalWalletChainCode(token.code), () => token);
    }
    return unique.values.toList(growable: false);
  }

  Future<void> ensureDefaults(WalletNetwork network) async {
    final defaults = network == WalletNetwork.mainnet
        ? const [
            ('BSC', 'BNB Chain'),
            ('SOLANA', 'Solana'),
            ('TRON', 'Tron'),
            ('ETH', 'Ethereum'),
            ('SUI', 'Sui'),
            ('TON', 'Ton'),
            ('CARDANO', 'Cardano'),
            ('APTOS', 'Aptos'),
            ('STELLAR', 'Stellar'),
            ('XRP', 'XRP'),
            ('FLOW', 'Flow'),
            ('COSMOS', 'Cosmos'),
            ('BCH', 'Bitcoin Cash'),
            ('BSV', 'Bitcoin SV'),
            ('BELL', 'Bell'),
            ('BTC', 'Bitcoin'),
            ('DOGE', 'Dogecoin'),
            ('LTC', 'Litecoin'),
            ('NEAR', 'Near'),
            ('STACKS', 'Stacks'),
            ('POL', 'Polygon'),
            ('FB', 'Fractal Bitcoin'),
          ]
        : const [
            ('BSC', 'BNB Chain'),
            ('SOLANA', 'Solana'),
            ('TRON', 'Tron'),
            ('ETH', 'Ethereum'),
            ('SUI', 'Sui'),
            ('TON', 'Ton'),
            ('STELLAR', 'Stellar'),
            ('XRP', 'XRP'),
            ('FLOW', 'Flow'),
            ('COSMOS', 'Cosmos'),
            ('BCH', 'Bitcoin Cash'),
            ('BSV', 'Bitcoin SV'),
            ('BELL', 'Bell'),
            ('BTC', 'Bitcoin'),
          ];
    for (final item in defaults) {
      // Loading defaults must preserve existing IDs and cached market prices.
      await _database.insert('tokens', {
        'code': canonicalWalletChainCode(item.$1),
        'name': item.$2,
        'network': network.name,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }
}

class AddressRepository {
  const AddressRepository(this._database);

  final Database _database;

  Future<int> upsert(AddressRecord address) {
    return _database.transaction((transaction) async {
      if (!await walletCanWrite(transaction, address.walletId)) {
        throw StateError('Wallet is unavailable.');
      }
      final normalized = address.copyWith(
        tokenCode: canonicalWalletChainCode(address.tokenCode),
        symbol: address.symbol.isEmpty
            ? walletNativeSymbolForChain(address.tokenCode)
            : address.symbol,
      );
      final rows = await transaction.query(
        'addresses',
        columns: const ['id', 'token_code', 'symbol', 'contract_address'],
        where:
            'wallet_id = ? AND network = ? AND address_type = ? '
            'AND lower(address) = lower(?)',
        whereArgs: [
          normalized.walletId,
          normalized.network.name,
          normalized.addressType.name,
          normalized.address,
        ],
      );
      final existingId = rows
          .where(
            (row) =>
                canonicalWalletChainCode(row['token_code']?.toString() ?? '') ==
                    normalized.tokenCode &&
                (normalized.addressType != AddressType.contract ||
                    ((row['contract_address']?.toString() ?? '').isNotEmpty &&
                        (row['contract_address']?.toString() ?? '')
                                .toLowerCase() ==
                            normalized.contractAddress.toLowerCase()) ||
                    ((row['contract_address']?.toString() ?? '').isEmpty &&
                        normalized.contractAddress.isEmpty &&
                        (row['symbol']?.toString() ?? '').toLowerCase() ==
                            normalized.symbol.toLowerCase())),
          )
          .map((row) => row['id'])
          .whereType<int>()
          .firstOrNull;
      final withId = existingId == null
          ? normalized
          : normalized.copyWith(id: existingId);
      return transaction.insert(
        'addresses',
        _addressToMap(withId),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> upsertServerAsset(
    String walletId,
    WalletNetwork network,
    WalletAssetBalanceRecord record,
  ) async {
    final contractAddress = record.contractAddress?.trim() ?? '';
    final symbol = record.symbol.trim();
    final address = record.address.trim();
    if (contractAddress.isEmpty || symbol.isEmpty || address.isEmpty) return;
    await _database.transaction((transaction) async {
      if (!await walletCanWrite(transaction, walletId)) return;
      final candidates = await transaction.query(
        'addresses',
        where:
            'wallet_id = ? AND network = ? AND lower(address) = lower(?) '
            'AND address_type = ?',
        whereArgs: [walletId, network.name, address, AddressType.contract.name],
      );
      final fallbackSymbols = _contractFallbackSymbols(contractAddress);
      final matches = candidates.where((row) {
        if (!walletChainCodesEquivalent(
              row['token_code']?.toString() ?? '',
              record.chainCode,
            ) &&
            (row['token_code']?.toString() ?? '').toUpperCase() !=
                record.symbol.toUpperCase()) {
          return false;
        }
        final storedContract = row['contract_address']?.toString().trim() ?? '';
        final storedSymbol = row['symbol']?.toString().trim() ?? '';
        return storedContract.toLowerCase() == contractAddress.toLowerCase() ||
            (storedContract.isEmpty &&
                (storedSymbol.toLowerCase() == symbol.toLowerCase() ||
                    fallbackSymbols.contains(storedSymbol.toLowerCase())));
      }).toList();
      final existingRow =
          matches
              .where(
                (row) =>
                    (row['contract_address']?.toString().trim() ?? '')
                        .toLowerCase() ==
                    contractAddress.toLowerCase(),
              )
              .firstOrNull ??
          matches
              .where(
                (row) =>
                    (row['symbol']?.toString().trim() ?? '').toLowerCase() ==
                    symbol.toLowerCase(),
              )
              .firstOrNull ??
          matches.firstOrNull;
      final duplicateIds = matches
          .where((row) => row['id'] != existingRow?['id'])
          .map((row) => row['id'])
          .whereType<int>()
          .toList();
      if (duplicateIds.isNotEmpty) {
        await transaction.delete(
          'addresses',
          where: 'id IN (${List.filled(duplicateIds.length, '?').join(',')})',
          whereArgs: duplicateIds,
        );
      }
      final refreshedLogoUrl = record.icon?.trim() ?? '';
      await transaction.insert(
        'addresses',
        _addressToMap(
          AddressRecord(
            id: existingRow?['id'] as int?,
            walletId: walletId,
            tokenCode: canonicalWalletChainCode(record.chainCode),
            network: network,
            address: address,
            addressType: AddressType.contract,
            balance: double.tryParse(record.balance) ?? 0,
            name: record.name ?? symbol,
            symbol: symbol,
            usd: (existingRow?['usd'] as num?)?.toDouble() ?? 0,
            usd24hChange:
                (existingRow?['usd_24h_change'] as num?)?.toDouble() ?? 0,
            precision: record.decimals ?? 6,
            logoUrl: refreshedLogoUrl,
            contractAddress: contractAddress,
          ),
        ),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<List<AddressRecord>> listForWallet(
    String walletId, {
    WalletNetwork? network,
  }) async {
    final rows = await _database.query(
      'addresses',
      where: network == null
          ? 'wallet_id = ?'
          : 'wallet_id = ? AND network = ?',
      whereArgs: network == null ? [walletId] : [walletId, network.name],
      orderBy: 'id',
    );
    final unique = <String, AddressRecord>{};
    for (final row in rows) {
      final address = _addressFromMap(row);
      final contract = address.contractAddress.trim().toLowerCase();
      final asset = address.addressType == AddressType.contract
          ? (contract.isEmpty ? address.symbol.trim().toUpperCase() : contract)
          : '';
      final key =
          '${canonicalWalletChainCode(address.tokenCode)}|'
          '${address.addressType.name}|'
          '${address.address.trim().toLowerCase()}|$asset';
      unique.putIfAbsent(key, () => address);
    }
    return unique.values.toList(growable: false);
  }

  Future<void> applyRealtimeBalance(
    String walletId,
    WalletNetwork network,
    WalletAssetBalanceRecord record,
  ) async {
    final balance = double.tryParse(record.balance);
    if (balance == null || record.address.isEmpty) return;
    final isContract = record.contractAddress?.trim().isNotEmpty ?? false;
    final chain = canonicalWalletChainCode(record.chainCode);
    final symbol = canonicalWalletChainCode(record.symbol);
    final candidates = <String>{chain};
    if (chain.startsWith('EVM:')) {
      candidates.add(chain.substring(4));
      if (chain == 'EVM:1') candidates.addAll({'ETH', 'ETHEREUM'});
    } else if (symbol.isNotEmpty) {
      candidates.add(symbol);
    }
    candidates.removeWhere((value) => value.isEmpty);
    final placeholders = List.filled(candidates.length, '?').join(',');
    var rows = await _database.query(
      'addresses',
      where: isContract
          ? 'wallet_id = ? AND network = ? AND lower(address) = lower(?) '
                'AND address_type = ? AND lower(contract_address) = lower(?)'
          : 'wallet_id = ? AND network = ? AND lower(address) = lower(?) '
                'AND address_type != ?${candidates.isEmpty ? '' : ' AND (upper(token_code) IN ($placeholders) OR upper(symbol) IN ($placeholders))'}',
      whereArgs: isContract
          ? [
              walletId,
              network.name,
              record.address,
              AddressType.contract.name,
              record.contractAddress,
            ]
          : [
              walletId,
              network.name,
              record.address,
              AddressType.contract.name,
              ...candidates,
              ...candidates,
            ],
    );
    if (rows.isEmpty && candidates.isNotEmpty) {
      rows = await _database.query(
        'addresses',
        where: isContract
            ? 'wallet_id = ? AND network = ? AND address_type = ? '
                  'AND upper(symbol) = upper(?) AND upper(token_code) IN ($placeholders)'
            : 'wallet_id = ? AND network = ? AND address_type != ? '
                  'AND (upper(token_code) IN ($placeholders) OR upper(symbol) IN ($placeholders))',
        whereArgs: isContract
            ? [
                walletId,
                network.name,
                AddressType.contract.name,
                record.symbol,
                ...candidates,
              ]
            : [
                walletId,
                network.name,
                AddressType.contract.name,
                ...candidates,
                ...candidates,
              ],
      );
    }
    for (final row in rows) {
      await _database.update(
        'addresses',
        {'balance': balance},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }
}

Set<String> _contractFallbackSymbols(String contractAddress) {
  if (contractAddress.length < 10) return {contractAddress.toLowerCase()};
  return {
    contractAddress.substring(0, 6).toLowerCase(),
    '${contractAddress.substring(0, 6)}...${contractAddress.substring(contractAddress.length - 4)}'
        .toLowerCase(),
  };
}

class CacheRepository {
  const CacheRepository(this._database);

  final Database _database;
  Database get database => _database;

  Future<void> put(String key, Object value) async {
    await _database.transaction((txn) async {
      final owner = walletCacheOwner(key);
      if (owner != null && !await walletCanWrite(txn, owner)) return;
      await txn.insert('app_state', {
        'key': key,
        'value': jsonEncode(value),
        'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<Object?> get(String key) async {
    final rows = await _database.query(
      'app_state',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : jsonDecode(rows.single['value']! as String);
  }

  Future<void> remove(String key) =>
      _database.delete('app_state', where: 'key = ?', whereArgs: [key]);
}

Map<String, Object?> _walletToMap(WalletRecord wallet) => {
  'id': wallet.id,
  'card_type': wallet.cardType.name,
  'public_key_hex': wallet.publicKeyHex,
  'is_current': wallet.isCurrent ? 1 : 0,
  'created_at_ms': wallet.createdAt.millisecondsSinceEpoch,
  'name': wallet.name,
  'is_ready': wallet.isReady ? 1 : 0,
  'is_deleting': wallet.isDeleting ? 1 : 0,
};

WalletRecord _walletFromMap(Map<String, Object?> row) => WalletRecord(
  id: row['id']! as String,
  cardType: WalletCardType.values.byName(row['card_type']! as String),
  publicKeyHex: row['public_key_hex']! as String,
  isCurrent: row['is_current'] == 1,
  name: row['name'] as String? ?? '',
  isReady: row['is_ready'] != 0,
  isDeleting: row['is_deleting'] == 1,
  createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at_ms']! as int),
);

TokenRecord _tokenFromMap(Map<String, Object?> row) => TokenRecord(
  id: row['id']! as int,
  code: row['code']! as String,
  name: row['name']! as String,
  network: WalletNetwork.values.byName(row['network']! as String),
  usd: (row['usd']! as num).toDouble(),
  usd24hChange: (row['usd_24h_change']! as num).toDouble(),
);

Map<String, Object?> _addressToMap(AddressRecord address) => {
  if (address.id != null) 'id': address.id,
  'wallet_id': address.walletId,
  'token_code': canonicalWalletChainCode(address.tokenCode),
  'network': address.network.name,
  'address': address.address,
  'address_type': address.addressType.name,
  'public_key': address.publicKey,
  'compressed_public_key': address.compressedPublicKey,
  'balance': address.balance,
  'name': address.name,
  'symbol': address.symbol,
  'usd': address.usd,
  'usd_24h_change': address.usd24hChange,
  'precision': address.precision,
  'logo_url': address.logoUrl,
  'contract_address': address.contractAddress,
};

AddressRecord _addressFromMap(Map<String, Object?> row) => AddressRecord(
  id: row['id']! as int,
  walletId: row['wallet_id']! as String,
  tokenCode: canonicalWalletChainCode(row['token_code']! as String),
  network: WalletNetwork.values.byName(row['network']! as String),
  address: row['address']! as String,
  addressType: AddressType.values.byName(row['address_type']! as String),
  publicKey: row['public_key'] as String?,
  compressedPublicKey: row['compressed_public_key'] as String?,
  balance: (row['balance']! as num).toDouble(),
  name: row['name']! as String,
  symbol: row['symbol']! as String,
  usd: (row['usd']! as num).toDouble(),
  usd24hChange: (row['usd_24h_change']! as num).toDouble(),
  precision: row['precision']! as int,
  logoUrl: row['logo_url']! as String,
  contractAddress: row['contract_address']?.toString() ?? '',
);

/// The only app_state namespaces which contain wallet-owned data.
String? walletCacheOwner(String key) {
  final parts = key.split(':');
  if (parts.length >= 2 &&
      const {
        'addressJson',
        'wallet_balance_summary',
        'selected_assets',
      }.contains(parts[0])) {
    return parts[1];
  }
  if (parts.length >= 3 &&
      const {
        'receive-proof',
        'pending_swap',
        'pending_swaps',
        'earn_supply',
        'earn_withdraw',
        'sol-staking-read',
        'sui-staking-read',
        'sui-staking-rewards',
      }.contains(parts[0])) {
    return parts[2];
  }
  return null;
}

Future<bool> walletCanWrite(DatabaseExecutor database, String id) async =>
    (await database.query(
      'wallets',
      columns: ['id'],
      where: 'id = ? AND is_deleting = 0',
      whereArgs: [id],
      limit: 1,
    )).isNotEmpty;

/// Preserve case on non-EVM chains; only hexadecimal EVM addresses are folded.
Future<void> requireWalletAddress(
  Database database,
  String walletId,
  String network,
  String sender,
) async {
  final selected = WalletNetwork.values
      .where((n) => n.name == network)
      .firstOrNull;
  if (selected == null) throw StateError('Unknown transaction network.');
  final owned = await AddressRepository(database)
      .listForWallet(walletId, network: selected);
  String normalize(String value) =>
      RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(value)
      ? value.toLowerCase()
      : value;
  if (sender.isEmpty ||
      !owned.any((a) => normalize(a.address) == normalize(sender))) {
    throw StateError('Sender is not owned by the selected wallet and network.');
  }
}
