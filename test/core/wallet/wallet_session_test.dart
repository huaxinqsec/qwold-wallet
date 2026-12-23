import 'dart:async';
import 'dart:io';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MemorySecrets implements SecureStorage {
  final values = <String, Uint8List>{};
  Completer<void>? readBarrier;
  bool failDelete = false;
  @override
  Future<bool> containsKey(String key) async {
    await readBarrier?.future;
    return values.containsKey(key);
  }

  @override
  Future<Uint8List?> read(String key) async => values[key];
  @override
  Future<void> write(String key, Uint8List value) async {
    values[key] = Uint8List.fromList(value);
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw StateError('Keychain unavailable');
    values.remove(key);
  }
}

class MainnetSelection extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

void main() {
  sqfliteFfiInit();
  late WalletDatabase db;
  late WalletRepository repository;
  late CacheRepository cache;
  late MemorySecrets secrets;
  late ProviderContainer container;
  WalletRecord wallet(String id, {bool ready = true}) => WalletRecord(
    id: id,
    cardType: WalletCardType.singleNonce,
    publicKeyHex: 'pk-$id',
    createdAt: DateTime(2026),
    isReady: ready,
  );
  setUp(() async {
    db = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    repository = WalletRepository(db.database);
    cache = CacheRepository(db.database);
    secrets = MemorySecrets();
    for (final id in ['A', 'B']) {
      await repository.save(wallet(id));
      await secrets.write('wallet-secrets-v1:$id', Uint8List.fromList([1]));
      await AddressRepository(db.database).upsert(
        AddressRecord(
          walletId: id,
          tokenCode: 'ETH',
          network: WalletNetwork.mainnet,
          address: '0x${id.padLeft(40, id)}',
          addressType: AddressType.defaultAddress,
          balance: id == 'A' ? 1 : 2,
        ),
      );
    }
    await repository.setCurrent('A');
    container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) async => db),
        walletNetworkProvider.overrideWith(MainnetSelection.new),
        secureStorageProvider.overrideWithValue(secrets),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'A→B→A invalidates the first A lease and preserves each cached balance',
    () async {
      final first = container.read(walletSessionProvider).generation;
      final lease = WalletSessionLease(
        wallet: container.read(activeWalletProvider.future),
        isActive: () =>
            container.read(walletSessionProvider).generation == first,
      );
      expect((await lease.wallet)?.id, 'A');
      await cache.put('wallet_balance_summary:A:mainnet', {'totalUsd': 10});
      await cache.put('wallet_balance_summary:B:mainnet', {'totalUsd': 20});
      await container.read(walletSessionProvider.notifier).select('B');
      expect((await container.read(activeWalletProvider.future))?.id, 'B');
      await container.read(walletSessionProvider.notifier).select('A');
      expect(lease.isActive, isFalse);
      expect(lease.check, throwsStateError);
      expect((await lease.wallet)?.id, 'A');
      expect(await cache.get('wallet_balance_summary:A:mainnet'), {
        'totalUsd': 10,
      });
      expect(await cache.get('wallet_balance_summary:B:mainnet'), {
        'totalUsd': 20,
      });
      expect(
        (await AddressRepository(db.database).listForWallet('B'))
            .single
            .balance,
        2,
      );
    },
  );

  test('switching is serialized while secure storage is pending', () async {
    secrets.readBarrier = Completer<void>();
    final selection = container
        .read(walletSessionProvider.notifier)
        .select('B');
    await Future<void>.delayed(Duration.zero);
    expect(container.read(walletSessionProvider).changing, isTrue);
    await expectLater(
      container.read(walletSessionProvider.notifier).select('A'),
      throwsA(isA<WalletSessionBusy>()),
    );
    secrets.readBarrier!.complete();
    await selection;
    expect((await repository.getCurrent())?.id, 'B');
  });

  test('missing secrets and incomplete wallets never replace the current selection', () async {
    await secrets.delete('wallet-secrets-v1:B');
    await expectLater(
      container.read(walletSessionProvider.notifier).select('B'),
      throwsStateError,
    );
    await repository.save(wallet('C', ready: false));
    expect((await repository.list()).map((w) => w.id), ['A', 'B']);
    await expectLater(repository.setCurrent('C'), throwsStateError);
    expect((await repository.getCurrent())?.id, 'A');
    expect(container.read(walletSessionProvider).changing, isFalse);
  });

  test('signing and failed background initialization prevent switching and removal', () async {
    final controller = container.read(walletSessionProvider.notifier);
    final release = controller.hold();
    await expectLater(
      controller.select('B'),
      throwsA(isA<WalletSessionBusy>()),
    );
    await expectLater(
      controller.remove('A'),
      throwsA(isA<WalletSessionBusy>()),
    );
    release();
    release();
    final failed = Completer<void>();
    container
        .read(creationFinalizationProvider.notifier)
        .start(() => failed.future);
    await expectLater(
      controller.select('B'),
      throwsA(isA<WalletSessionBusy>()),
    );
    await Future<void>.delayed(Duration.zero);
    failed.completeError(StateError('disk full'));
    await Future<void>.delayed(Duration.zero);
    await expectLater(
      controller.select('B'),
      throwsA(isA<WalletSessionBusy>()),
    );
  });

  test(
    'removing the last wallet returns to welcome and preserves shared data',
    () async {
      await cache.put('network_catalog:v2', ['ETH']);
      final controller = container.read(walletSessionProvider.notifier);
      await controller.remove('A');
      await controller.remove('B');
      expect(await repository.getCurrent(), isNull);
      expect(await repository.list(), isEmpty);
      expect(await db.database.query('addresses'), isEmpty);
      expect(secrets.values, isEmpty);
      expect(await cache.get('network_catalog:v2'), ['ETH']);
      expect(container.read(walletSessionProvider).signedOut, isTrue);
    },
  );

  test(
    'remove only A; delayed writes cannot resurrect A or affect B and catalogs',
    () async {
      for (final id in ['A', 'B']) {
        for (final key in [
          'addressJson:$id',
          'wallet_balance_summary:$id:mainnet',
          'selected_assets:$id:testnet',
          'pending_swaps:v2:$id:mainnet',
          'sol-staking-read:v2:$id:mainnet:owner',
          'earn_supply:v2:$id:mainnet:asset',
        ]) {
          await cache.put(key, {'wallet': id});
        }
      }
      for (final key in [
        'network_catalog:v2',
        'coin_management_catalog:mainnet',
        'asset_catalog:mainnet',
      ]) {
        await cache.put(key, ['shared']);
      }
      await secrets.write('receive-baseline-v1:A', Uint8List.fromList([1]));
      await secrets.write('receive-entries-v2:A', Uint8List.fromList([1]));
      await container.read(walletSessionProvider.notifier).remove('A');
      expect((await repository.getCurrent())?.id, 'B');
      expect(await repository.getById('A'), isNull);
      expect(await AddressRepository(db.database).listForWallet('A'), isEmpty);
      expect(
        await AddressRepository(db.database).listForWallet('B'),
        hasLength(1),
      );
      expect(secrets.values.keys, ['wallet-secrets-v1:B']);
      await cache.put('wallet_balance_summary:A:mainnet', {'late': true});
      expect(await cache.get('wallet_balance_summary:A:mainnet'), isNull);
      expect(await cache.get('wallet_balance_summary:B:mainnet'), {
        'wallet': 'B',
      });
      expect(await cache.get('coin_management_catalog:mainnet'), ['shared']);
      expect(await cache.get('network_catalog:v2'), ['shared']);
      await container.read(walletSessionProvider.notifier).remove('B');
      expect(container.read(walletSessionProvider).signedOut, isTrue);
    },
  );

  test(
    'removal failure leaves a tombstone that rejects delayed data writes',
    () async {
      secrets.failDelete = true;
      await expectLater(
        container.read(walletSessionProvider.notifier).remove('B'),
        throwsStateError,
      );
      expect((await repository.getById('B'))?.isDeleting, isTrue);
      expect((await repository.list()).map((w) => w.id), ['A']);
      await cache.put('wallet_balance_summary:B:mainnet', {'late': true});
      expect(await cache.get('wallet_balance_summary:B:mainnet'), isNull);
      secrets.failDelete = false;
      await container.read(walletSessionProvider.notifier).remove('B');
      expect(await repository.getById('B'), isNull);
    },
  );

  test(
    'sender ownership includes wallet and network; non-EVM case is preserved',
    () async {
      final sender = '0x${'A'.padLeft(40, 'A')}';
      await requireWalletAddress(
        db.database,
        'A',
        'mainnet',
        sender.toLowerCase(),
      );
      await expectLater(
        requireWalletAddress(db.database, 'B', 'mainnet', sender),
        throwsStateError,
      );
      await expectLater(
        requireWalletAddress(db.database, 'A', 'testnet', sender),
        throwsStateError,
      );
      await AddressRepository(db.database).upsert(
        const AddressRecord(
          walletId: 'A',
          tokenCode: 'SOLANA',
          network: WalletNetwork.mainnet,
          address: 'CaseSensitiveOwner',
          addressType: AddressType.defaultAddress,
        ),
      );
      await expectLater(
        requireWalletAddress(db.database, 'A', 'mainnet', 'casesensitiveowner'),
        throwsStateError,
      );
    },
  );
  test('schema v3 upgrade retains the wallet and migrates pending mainnet operations', () async {
    final directory = await Directory.systemTemp.createTemp(
      'wallet-session-migration-',
    );
    final file = '${directory.path}/wallet.db';
    try {
      final legacy = await databaseFactoryFfi.openDatabase(
        file,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (database, _) async {
            await database.execute(
              'CREATE TABLE wallets (id TEXT PRIMARY KEY, card_type TEXT NOT NULL, public_key_hex TEXT NOT NULL, is_current INTEGER NOT NULL, created_at_ms INTEGER NOT NULL)',
            );
            await database.execute(
              'CREATE TABLE app_state (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at_ms INTEGER NOT NULL)',
            );
          },
        ),
      );
      await legacy.insert('wallets', {
        'id': 'existing',
        'card_type': 'singleNonce',
        'public_key_hex': 'key',
        'is_current': 1,
        'created_at_ms': 1,
      });
      await legacy.insert('app_state', {
        'key': 'earn_supply:v1:existing:56:asset',
        'value': '{"txid":"pending"}',
        'updated_at_ms': 2,
      });
      await legacy.insert('app_state', {
        'key': 'network_catalog:v2',
        'value': '["shared"]',
        'updated_at_ms': 3,
      });
      await legacy.close();
      final migrated = await WalletDatabase.open(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      try {
        expect(
          (await WalletRepository(migrated.database).getCurrent())?.id,
          'existing',
        );
        final cached = CacheRepository(migrated.database);
        expect(await cached.get('earn_supply:v2:existing:mainnet:56:asset'), {
          'txid': 'pending',
        });
        expect(await cached.get('earn_supply:v1:existing:56:asset'), isNull);
        expect(await cached.get('network_catalog:v2'), ['shared']);
      } finally {
        await migrated.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
