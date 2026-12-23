import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:qwold/features/earn/application/earn_balance_filter.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/presentation/earn_deposit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'earn_deposit_balance_test.dart' show owner, contract, record;

const foreignOwner = '0x1111111111111111111111111111111111111111';

EarnAsset assetFor(int chain) => EarnAsset(
  networkId: chain,
  market: 'test',
  marketAddress: '0xmarket',
  address: contract,
  symbol: 'USDC',
  name: 'USDC',
  imageUrl: '',
  apy: .03,
  paused: false,
  frozen: false,
);

AddressRecord account({
  String code = 'EVM',
  String address = owner,
  WalletNetwork network = WalletNetwork.mainnet,
  AddressType type = AddressType.defaultAddress,
  String token = '',
}) => AddressRecord(
  walletId: 'wallet',
  tokenCode: code,
  network: network,
  address: address,
  addressType: type,
  contractAddress: token,
);

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class _Client extends WalletBalanceClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  final queries = <String>[];
  @override
  Future<List<WalletAssetBalanceRecord>> summary({
    required String walletId,
    required WalletNetwork network,
    required String chainCode,
  }) async {
    expect(walletId, 'wallet');
    expect(network, WalletNetwork.mainnet);
    queries.add(chainCode);
    return [
      record(code: chainCode),
      record(code: chainCode, address: foreignOwner),
    ];
  }
}

void main() {
  sqfliteFfiInit();
  // Use the repository market catalog so adding a chain extends this regression.
  final catalog = jsonDecode(
    File('../wallet-server/src/main/resources/earn/aave-pools.json')
        .readAsStringSync(),
  ) as Map;
  final chains = (catalog['markets'] as List)
      .map((market) => market['chainId'] as int)
      .toSet();

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Avalanche supply uses generic EVM account on $platform', (
      tester,
    ) async {
      final db = (await tester.runAsync(() async {
        final db = await WalletDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        );
        await WalletRepository(db.database).save(
          WalletRecord(
            id: 'wallet',
            cardType: WalletCardType.singleNonce,
            publicKeyHex: 'public',
            createdAt: DateTime.now(),
            isCurrent: true,
          ),
        );
        await AddressRepository(db.database).upsert(account());
        return db;
      }))!;
      addTearDown(db.close);
      final asset = assetFor(43114);
      final client = _Client();
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => db),
          walletNetworkProvider.overrideWith(_Network.new),
          earnWalletBalanceClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        earnDepositBalanceProvider(asset),
        (_, _) {},
      );
      addTearDown(subscription.close);
      await tester.runAsync(
        () => container.read(earnDepositBalanceProvider(asset).future),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: EarnDepositScreen(asset: asset, networkName: 'Avalanche'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('earn-deposit-retry')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('earn-deposit-balance'))).data,
        contains('7.25'),
      );
      await tester.tap(find.byKey(const Key('earn-deposit-max')));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('earn-deposit-amount')))
            .controller!
            .text,
        '7.25',
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('earn-deposit-review')))
            .onPressed,
        isNotNull,
      );
      expect(client.queries, ['EVM:43114']);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('only local native EVM accounts establish ownership', () {
    for (final code in ['EVM', 'ETH', 'EVM:1', 'BSC', '56', 'EVM:43114']) {
      expect(
        earnEvmOwnerAddresses([account(code: code)], WalletNetwork.mainnet),
        {owner.toLowerCase()},
        reason: code,
      );
    }
    expect(
      earnEvmOwnerAddresses([
        account(network: WalletNetwork.testnet),
        account(code: 'SUI'),
        account(code: 'SOL'),
        account(code: 'TRON'),
        account(address: 'invalid'),
        account(
          type: AddressType.contract,
          address: foreignOwner,
          token: contract,
        ),
        account(token: contract),
      ], WalletNetwork.mainnet),
      isEmpty,
    );
  });

  test('one generic native account owns balances across all Aave networks', () {
    for (final chain in chains) {
      final code = 'EVM:$chain';
      expect(
        fundedEarnAssetKeys(
          [
            record(code: code),
            record(code: code, address: foreignOwner, token: '0xforeign'),
            record(code: code, environment: 'testnet', token: '0xtest'),
          ],
          [
            account(),
            account(
              type: AddressType.contract,
              address: foreignOwner,
              token: contract,
            ),
          ],
          WalletNetwork.mainnet,
        ),
        {'$chain:${contract.toLowerCase()}'},
        reason: '$chain',
      );
      final owners = earnEvmOwnerAddresses([account()], WalletNetwork.mainnet);
      for (final wrong in [
        record(code: code, address: foreignOwner),
        record(code: code, environment: 'testnet'),
        record(code: code, token: '0xother'),
        record(code: code, chainId: '999999'),
        record(code: 'EVM:999999'),
      ]) {
        expect(
          matchEarnDepositBalance(assetFor(chain), WalletNetwork.mainnet, [
            wrong,
          ], ownerAddresses: owners),
          isNull,
        );
      }
    }
  });

  test(
    'SDK generic address survives persistence and queries every Aave chain',
    () async {
      final db = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      await WalletRepository(db.database).save(
        WalletRecord(
          id: 'wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public',
          createdAt: DateTime.now(),
          isCurrent: true,
        ),
      );
      final addresses = AddressRepository(db.database);
      // SDK setup emits ethereum, BSC and EVM, but no Avalanche-specific row.
      for (final code in ['ethereum', 'BSC', 'EVM']) {
        await addresses.upsert(account(code: code));
      }
      final stored = await addresses.listForWallet(
        'wallet',
        network: WalletNetwork.mainnet,
      );
      expect(stored.map((row) => row.tokenCode).toSet(), {'EVM:1', 'BSC'});
      final client = _Client();
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => db),
          walletNetworkProvider.overrideWith(_Network.new),
          earnWalletBalanceClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      for (final chain in chains) {
        final provider = earnDepositBalanceProvider(assetFor(chain));
        final subscription = container.listen(provider, (_, _) {});
        try {
          expect(
            (await container.read(provider.future))?.balance,
            '7.25',
            reason: '$chain',
          );
          expect(client.queries.last, 'EVM:$chain');
        } finally {
          subscription.close();
        }
      }
      expect(client.queries.length, chains.length);
    },
  );
}
