import 'dart:io';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late WalletDatabase holder;
  late WalletRepository wallets;
  late TokenRepository tokens;
  late AddressRepository addresses;

  setUp(() async {
    holder = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    wallets = WalletRepository(holder.database);
    tokens = TokenRepository(holder.database);
    addresses = AddressRepository(holder.database);
  });

  tearDown(() => holder.close());

  test(
    'schema maps Room v4 public fields and contains no secret columns',
    () async {
      final walletColumns = await holder.database.rawQuery(
        'PRAGMA table_info(wallets)',
      );
      final names = walletColumns.map((row) => row['name']).toSet();

      expect(
        names,
        containsAll({'id', 'card_type', 'public_key_hex', 'is_current'}),
      );
      expect(names, isNot(contains('keyShareData')));
      expect(names, isNot(contains('password')));
      expect(names, isNot(contains('salt')));
    },
  );

  test('schema v1 migration preserves existing contract token rows', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'qwold-wallet-db-',
    );
    final databasePath = '${tempDirectory.path}/wallet.db';
    try {
      final oldDatabase = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (database, _) async {
            await database.execute('''
              CREATE TABLE wallets (
                id TEXT PRIMARY KEY NOT NULL
              )
            ''');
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
                UNIQUE (wallet_id, token_code, network, address_type, address, symbol)
              )
            ''');
          },
        ),
      );
      await oldDatabase.insert('wallets', {'id': 'wallet-1'});
      for (final symbol in const ['JST', 'BTT']) {
        await oldDatabase.insert('addresses', {
          'wallet_id': 'wallet-1',
          'token_code': 'TRON',
          'network': 'testnet',
          'address': 'TWalletAddress',
          'address_type': AddressType.contract.name,
          'symbol': symbol,
        });
      }
      await oldDatabase.close();

      final migrated = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      final rows = await migrated.database.query('addresses', orderBy: 'id');
      expect(rows.map((row) => row['symbol']), ['JST', 'BTT']);
      expect(rows.every((row) => row['contract_address'] == ''), isTrue);
      await migrated.close();
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('schema v2 migration normalizes existing SOL rows to SOLANA', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'qwold-wallet-sol-migration-',
    );
    final databasePath = '${tempDirectory.path}/wallet.db';
    try {
      final oldDatabase = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (database, _) async {
            await database.execute('''
              CREATE TABLE wallets (
                id TEXT PRIMARY KEY NOT NULL,
                card_type TEXT NOT NULL,
                public_key_hex TEXT NOT NULL,
                is_current INTEGER NOT NULL DEFAULT 0,
                created_at_ms INTEGER NOT NULL
              )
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
                UNIQUE (
                  wallet_id,
                  token_code,
                  network,
                  address_type,
                  address,
                  symbol,
                  contract_address
                )
              )
            ''');
          },
        ),
      );
      await oldDatabase.insert('wallets', {
        'id': 'wallet-sol',
        'card_type': WalletCardType.values.first.name,
        'public_key_hex': '00',
        'is_current': 1,
        'created_at_ms': 1,
      });
      await oldDatabase.insert('tokens', {
        'code': 'SOL',
        'name': 'Solana',
        'network': 'mainnet',
      });
      await oldDatabase.insert('addresses', {
        'wallet_id': 'wallet-sol',
        'token_code': 'SOL',
        'network': 'mainnet',
        'address': '37hRG3KFxZLenACkbHb8CGxyKQnHhTRBW6y31UA57ywb',
        'address_type': AddressType.defaultAddress.name,
        'balance': 0.001,
        'symbol': 'SOL',
      });
      await oldDatabase.close();

      final migrated = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: databasePath,
      );
      expect(
        (await migrated.database.query('tokens')).single['code'],
        'SOLANA',
      );
      expect(
        (await migrated.database.query('addresses')).single['token_code'],
        'SOLANA',
      );
      await migrated.close();
    } finally {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('wallet selection is atomic and only one wallet is current', () async {
    await wallets.save(_wallet('wallet-1'));
    await wallets.save(_wallet('wallet-2'));
    await wallets.setCurrent('wallet-1');
    expect((await wallets.getCurrent())?.id, 'wallet-1');

    await wallets.setCurrent('wallet-2');
    expect((await wallets.getCurrent())?.id, 'wallet-2');
    expect((await wallets.getById('wallet-1'))?.isCurrent, isFalse);
    await expectLater(wallets.setCurrent('missing'), throwsStateError);
  });

  test('Room v4 token/address sample preserves field semantics', () async {
    await wallets.save(_wallet('wallet-1'));
    await tokens.upsert(
      const TokenRecord(
        code: 'TEST_ETH',
        name: 'Ethereum',
        network: WalletNetwork.testnet,
        usd: 3456.75,
        usd24hChange: -1.25,
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'TEST_ETH',
        network: WalletNetwork.testnet,
        address: '0x1234',
        addressType: AddressType.defaultAddress,
        publicKey: '04AA',
        compressedPublicKey: '02BB',
        balance: 1.5,
        name: 'USD Token',
        symbol: 'USDT',
        usd: 1,
        usd24hChange: 0.1,
        precision: 6,
        logoUrl: 'https://example.invalid/usdt.png',
      ),
    );

    final token = (await tokens.list(WalletNetwork.testnet)).single;
    final address = (await addresses.listForWallet('wallet-1')).single;
    expect(token.code, 'TEST_ETH');
    expect(token.usd24hChange, -1.25);
    expect(address.addressType, AddressType.defaultAddress);
    expect(address.precision, 6);
    expect(address.symbol, 'USDT');
  });

  test('deleting wallet cascades its addresses', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'BTC',
        network: WalletNetwork.mainnet,
        address: 'bc1sample',
        addressType: AddressType.nativeSegwit,
      ),
    );

    await wallets.delete('wallet-1');
    expect(await addresses.listForWallet('wallet-1'), isEmpty);
  });

  test('server balance updates an exact wallet address match', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'ETH',
        network: WalletNetwork.mainnet,
        address: '0xAbCd',
        addressType: AddressType.defaultAddress,
      ),
    );

    await addresses.applyRealtimeBalance(
      'wallet-1',
      WalletNetwork.mainnet,
      const WalletAssetBalanceRecord(
        chainCode: 'EVM:1',
        network: 'mainnet',
        address: '0xabcd',
        assetType: 'NATIVE',
        symbol: 'ETH',
        balance: '2.5',
        status: 'SUCCEEDED',
      ),
    );

    expect((await addresses.listForWallet('wallet-1')).single.balance, 2.5);
  });

  test('restored native chain aliases reuse one address record', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'ETH',
        network: WalletNetwork.mainnet,
        address: '0xAbCd',
        addressType: AddressType.defaultAddress,
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'EVM',
        network: WalletNetwork.mainnet,
        address: '0xabcd',
        addressType: AddressType.defaultAddress,
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'bitcoin',
        network: WalletNetwork.mainnet,
        address: 'bc1q-restored',
        addressType: AddressType.defaultAddress,
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'BTC',
        network: WalletNetwork.mainnet,
        address: 'BC1Q-RESTORED',
        addressType: AddressType.defaultAddress,
      ),
    );

    final restored = await addresses.listForWallet('wallet-1');
    expect(restored, hasLength(2));
    expect(
      restored.map((item) => item.tokenCode),
      containsAll(['EVM:1', 'BTC']),
    );
  });

  test('server contract balance creates a token address record', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsertServerAsset(
      'wallet-1',
      WalletNetwork.mainnet,
      const WalletAssetBalanceRecord(
        chainCode: 'TRON',
        network: 'mainnet',
        address: 'TWalletAddress',
        assetType: 'TOKEN',
        symbol: 'USDT',
        balance: '12.34',
        status: 'SUCCEEDED',
        contractAddress: 'TUsdtContract',
        decimals: 6,
      ),
    );

    final address = (await addresses.listForWallet('wallet-1')).single;
    expect(address.tokenCode, 'TRON');
    expect(address.addressType, AddressType.contract);
    expect(address.symbol, 'USDT');
    expect(address.balance, 12.34);
    expect(address.precision, 6);
  });

  test('contract refresh preserves the last non-empty token icon', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'TRON',
        network: WalletNetwork.mainnet,
        address: 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL',
        addressType: AddressType.contract,
        symbol: 'JST',
        logoUrl: 'https://example.com/jst.png',
      ),
    );

    await addresses.upsertServerAsset(
      'wallet-1',
      WalletNetwork.mainnet,
      const WalletAssetBalanceRecord(
        chainCode: 'TRON',
        network: 'mainnet',
        address: 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL',
        assetType: 'TOKEN',
        symbol: 'JST',
        balance: '975',
        status: 'SUCCEEDED',
        contractAddress: 'TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9',
        icon: '',
      ),
    );

    final address = (await addresses.listForWallet('wallet-1')).single;
    expect(address.logoUrl, 'https://example.com/jst.png');
  });

  test('Tron metadata replaces the contract placeholder asset', () async {
    await wallets.save(_wallet('wallet-1'));
    const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
    await addresses.upsertServerAsset(
      'wallet-1',
      WalletNetwork.testnet,
      const WalletAssetBalanceRecord(
        chainCode: 'TRON',
        network: 'testnet',
        address: walletAddress,
        assetType: 'TOKEN',
        symbol: 'TNuoKL...Azfn',
        balance: '9999895.48',
        status: 'SUCCEEDED',
        contractAddress: contractAddress,
        decimals: 18,
      ),
    );

    await addresses.upsertServerAsset(
      'wallet-1',
      WalletNetwork.testnet,
      const WalletAssetBalanceRecord(
        chainCode: 'TRON',
        network: 'testnet',
        address: walletAddress,
        assetType: 'TOKEN',
        symbol: 'BTT',
        name: 'BitTorrent',
        balance: '9999895.48',
        status: 'SUCCEEDED',
        contractAddress: contractAddress,
        decimals: 18,
      ),
    );

    final records = await addresses.listForWallet(
      'wallet-1',
      network: WalletNetwork.testnet,
    );
    expect(records, hasLength(1));
    expect(records.single.symbol, 'BTT');
    expect(records.single.name, 'BitTorrent');
    expect(records.single.contractAddress, contractAddress);
  });

  test(
    'Tron refresh removes a legacy symbol-coded contract duplicate',
    () async {
      await wallets.save(_wallet('wallet-1'));
      const walletAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
      const contractAddress = 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn';
      await addresses.upsert(
        const AddressRecord(
          walletId: 'wallet-1',
          tokenCode: 'BTT',
          network: WalletNetwork.testnet,
          address: walletAddress,
          addressType: AddressType.contract,
          symbol: 'BTT',
          balance: 9999895.48,
          contractAddress: contractAddress,
        ),
      );
      await addresses.upsertServerAsset(
        'wallet-1',
        WalletNetwork.testnet,
        const WalletAssetBalanceRecord(
          chainCode: 'TRON',
          network: 'testnet',
          address: walletAddress,
          assetType: 'TOKEN',
          symbol: 'BTT',
          name: 'BitTorrent',
          balance: '9999895.48',
          status: 'SUCCEEDED',
          contractAddress: contractAddress,
          decimals: 18,
        ),
      );

      final records = await addresses.listForWallet(
        'wallet-1',
        network: WalletNetwork.testnet,
      );
      expect(records, hasLength(1));
      expect(records.single.tokenCode, 'TRON');
      expect(records.single.symbol, 'BTT');
      expect(records.single.contractAddress, contractAddress);
    },
  );

  test('same token symbol on different contracts remains distinct', () async {
    await wallets.save(_wallet('wallet-1'));
    for (final contract in const ['TContractOne', 'TContractTwo']) {
      await addresses.upsertServerAsset(
        'wallet-1',
        WalletNetwork.testnet,
        WalletAssetBalanceRecord(
          chainCode: 'TRON',
          network: 'testnet',
          address: 'TWalletAddress',
          assetType: 'TOKEN',
          symbol: 'TEST',
          balance: '1',
          status: 'SUCCEEDED',
          contractAddress: contract,
        ),
      );
    }

    final records = await addresses.listForWallet(
      'wallet-1',
      network: WalletNetwork.testnet,
    );
    expect(records, hasLength(2));
    expect(records.map((record) => record.contractAddress).toSet(), {
      'TContractOne',
      'TContractTwo',
    });
  });

  test('Tron token refresh only updates the matching contract asset', () async {
    await wallets.save(_wallet('wallet-1'));
    const tronAddress = 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL';
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'TRON',
        network: WalletNetwork.mainnet,
        address: tronAddress,
        addressType: AddressType.defaultAddress,
        balance: 20,
        symbol: 'TRX',
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'TRON',
        network: WalletNetwork.mainnet,
        address: tronAddress,
        addressType: AddressType.contract,
        balance: 1000,
        symbol: 'JST',
      ),
    );
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'TRON',
        network: WalletNetwork.mainnet,
        address: tronAddress,
        addressType: AddressType.contract,
        balance: 50,
        symbol: 'USDT',
      ),
    );

    await addresses.applyRealtimeBalance(
      'wallet-1',
      WalletNetwork.mainnet,
      const WalletAssetBalanceRecord(
        chainCode: 'TRON',
        network: 'mainnet',
        address: tronAddress,
        assetType: 'TOKEN',
        symbol: 'JST',
        balance: '975',
        status: 'SUCCEEDED',
        contractAddress: 'TJstContract',
      ),
    );

    final balances = {
      for (final item in await addresses.listForWallet('wallet-1'))
        item.symbol: item.balance,
    };
    expect(balances, {'TRX': 20, 'JST': 975, 'USDT': 50});
  });

  test('server balance falls back to canonical chain code', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'BTC',
        network: WalletNetwork.mainnet,
        address: 'bc1-local-address',
        addressType: AddressType.nativeSegwit,
      ),
    );

    await addresses.applyRealtimeBalance(
      'wallet-1',
      WalletNetwork.mainnet,
      const WalletAssetBalanceRecord(
        chainCode: 'bitcoin',
        network: 'mainnet',
        address: 'bc1-server-address',
        assetType: 'NATIVE',
        symbol: 'BTC',
        balance: '0.75',
        status: 'SUCCEEDED',
      ),
    );

    expect((await addresses.listForWallet('wallet-1')).single.balance, 0.75);
  });

  test('Stellar server symbol updates the canonical native address', () async {
    await wallets.save(_wallet('wallet-1'));
    await addresses.upsert(
      const AddressRecord(
        walletId: 'wallet-1',
        tokenCode: 'STELLAR',
        network: WalletNetwork.testnet,
        address: 'GBXHBTYL6YNMPH6EEUMTHSJYQWVEOS6VGJ6O635OFPTK6UIGE2JZBDR2',
        addressType: AddressType.defaultAddress,
        symbol: 'XLM',
      ),
    );

    await addresses.applyRealtimeBalance(
      'wallet-1',
      WalletNetwork.testnet,
      const WalletAssetBalanceRecord(
        chainCode: 'XLM',
        network: 'testnet',
        address: 'GBXHBTYL6YNMPH6EEUMTHSJYQWVEOS6VGJ6O635OFPTK6UIGE2JZBDR2',
        assetType: 'NATIVE',
        symbol: 'XLM',
        balance: '123.45',
        status: 'SUCCEEDED',
      ),
    );

    expect((await addresses.listForWallet('wallet-1')).single.balance, 123.45);
  });
}

WalletRecord _wallet(String id) => WalletRecord(
  id: id,
  cardType: WalletCardType.singleNonce,
  publicKeyHex: List.filled(32, 'AA').join(),
  createdAt: DateTime.utc(2026, 8, 28),
);
