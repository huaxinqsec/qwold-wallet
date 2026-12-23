import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:qwold/features/earn/application/earn_balance_filter.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'earn_deposit_balance_test.dart' show record, owner, contract;

const owned = AddressRecord(
  walletId: 'wallet',
  tokenCode: 'BNB',
  network: WalletNetwork.mainnet,
  address: owner,
  addressType: AddressType.defaultAddress,
);

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class _Client extends WalletBalanceClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  final walletIds = <String>[];
  @override
  Future<List<WalletAssetBalanceRecord>> summary({
    required String walletId,
    required WalletNetwork network,
    required String chainCode,
  }) async {
    expect(chainCode, ''); // One summary includes all chains and markets.
    walletIds.add(walletId);
    return [
      record(amount: walletId == 'wallet' ? '0.000000000000000001' : '0'),
    ];
  }
}

void main() {
  sqfliteFfiInit();
  test('exact positive balances use chain, contract, environment and owned account', () {
    final keys = fundedEarnAssetKeys(
      [
        record(amount: '0'),
        record(token: '0xdust', amount: '0.000000000000000001'),
        record(address: '0xother', token: '0xforeign'),
        record(environment: 'testnet', token: '0xtest'),
        record(code: 'BTC', token: '0xwrongchain'),
        record(token: contract.toUpperCase()),
      ],
      [owned],
      WalletNetwork.mainnet,
    );
    expect(keys, {'56:0xdust', '56:${contract.toLowerCase()}'});
    expect(fundedEarnAssetKeys([], [owned], WalletNetwork.mainnet), isEmpty);
  });

  test(
    'unknown balances and conflicting chain metadata are explicit errors',
    () {
      for (final value in [
        record(amount: 'invalid'),
        record(chainId: '1'),
        WalletAssetBalanceRecord.fromJson({
          'chainCode': 'BSC',
          'network': 'mainnet',
          'address': owner,
          'contractAddress': contract,
          'balance': '1',
          'status': 'FAILED',
        }),
      ]) {
        expect(
          () => fundedEarnAssetKeys([value], [owned], WalletNetwork.mainnet),
          throwsA(isA<EarnBalanceException>()),
        );
      }
    },
  );

  test(
    'one server summary refreshes on push and never reuses another wallet',
    () async {
      final db = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final wallets = WalletRepository(db.database);
      Future<void> save(String id) async {
        await wallets.save(
          WalletRecord(
            id: id,
            cardType: WalletCardType.singleNonce,
            publicKeyHex: 'public',
            createdAt: DateTime.now(),
            isCurrent: false,
          ),
        );
        await AddressRepository(db.database).upsert(
          AddressRecord(
            walletId: id,
            tokenCode: 'BNB',
            network: WalletNetwork.mainnet,
            address: owner,
            addressType: AddressType.defaultAddress,
          ),
        );
      }

      await save('wallet');
      await wallets.setCurrent('wallet');
      final client = _Client();
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => db),
          walletNetworkProvider.overrideWith(_Network.new),
          earnWalletBalanceClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      final listener = container.listen(earnFundedAssetsProvider, (_, _) {});
      addTearDown(listener.close);
      final first = await container.read(earnFundedAssetsProvider.future);
      expect(first.assetKeys, {'56:${contract.toLowerCase()}'});
      container.read(walletBalanceVersionProvider.notifier).notifyChanged();
      expect(
        (await container.read(earnFundedAssetsProvider.future)).assetKeys,
        isNotEmpty,
      );
      await save('second');
      await wallets.setCurrent('second');
      container.read(walletSessionProvider.notifier).activated();
      container.read(walletBalanceVersionProvider.notifier).notifyChanged();
      final switched = await container.read(earnFundedAssetsProvider.future);
      expect(switched.assetKeys, isEmpty);
      expect(switched.sessionGeneration, greaterThan(first.sessionGeneration));
      expect(client.walletIds, ['wallet', 'wallet', 'second']);
    },
  );
}
