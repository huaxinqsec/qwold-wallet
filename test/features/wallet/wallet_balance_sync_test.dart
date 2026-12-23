import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/application/wallet_balance_refresh_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/wallet/wallet_session_test.dart'
    show MainnetSelection, MemorySecrets;

void main() {
  test('late database snapshot cannot replace WS balance; completion follows writes', () async {
    sqfliteFfiInit();
    final db = await WalletDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    final wallets = WalletRepository(db.database);
    await wallets.save(
      WalletRecord(
        id: 'A',
        publicKeyHex: 'A',
        cardType: WalletCardType.singleNonce,
        createdAt: DateTime(2026),
      ),
    );
    await wallets.setCurrent('A');
    await AddressRepository(db.database).upsert(
      const AddressRecord(
        walletId: 'A',
        tokenCode: 'ethereum',
        network: WalletNetwork.mainnet,
        address: '0xowner',
        addressType: AddressType.defaultAddress,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) async => db),
        walletNetworkProvider.overrideWith(MainnetSelection.new),
        secureStorageProvider.overrideWithValue(MemorySecrets()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await container.read(activeWalletProvider.future);
    WalletAssetBalanceRecord balance(String amount, int timestamp) =>
        WalletAssetBalanceRecord(
          chainCode: 'ethereum',
          network: 'mainnet',
          address: '0xowner',
          assetType: 'NATIVE',
          symbol: 'ETH',
          balance: amount,
          status: 'SUCCESS',
          lastSuccessTime: timestamp,
        );
    final apply = container.read(walletBalanceApplyProvider);
    final first = apply('A', 'mainnet', [balance('2', 200)]);
    final stale = apply('A', 'mainnet', [balance('1', 100)]);
    final complete = container.read(walletBalanceCompletionProvider)(
      'A',
      'mainnet',
      {'jobId': 'job-1', 'status': 'SUCCEEDED', 'completedAt': 300},
    );
    await Future.wait([first, stale, complete]);
    final cached = await CacheRepository(
      db.database,
    ).get('wallet_balance_summary:A:mainnet') as Map;
    expect((cached['balances'] as List).single['balance'], '2');
    expect(
      (await AddressRepository(
        db.database,
      ).listForWallet('A', network: WalletNetwork.mainnet)).single.balance,
      2,
    );
    final jobs = container.read(walletBalanceRefreshJobsProvider.notifier);
    jobs.apply('A', 'mainnet', {'jobId': 'job-1', 'status': 'RUNNING'});
    expect(
      container.read(walletBalanceRefreshJobsProvider)['job-1']?['status'],
      'SUCCEEDED',
    );
    jobs.apply('B', 'mainnet', {
      'jobId': 'other',
      'status': 'FAILED',
      'completedAt': 300,
    });
    expect(
      container.read(walletBalanceRefreshJobsProvider).containsKey('other'),
      isFalse,
    );
  });
}
