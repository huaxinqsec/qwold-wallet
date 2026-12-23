import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const owner = '0x455492BE9594d774B35B9d2D7a98b0585B7efBb5';
const contract = '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d';
const asset = EarnAsset(
  networkId: 56,
  market: 'AaveV3BNB',
  marketAddress: '0x6807dc923806fE8Fd134338EABCA509979a7e0cB',
  address: contract,
  symbol: 'USDC',
  name: 'USDC',
  imageUrl: '',
  apy: .03,
  paused: false,
  frozen: false,
);
WalletAssetBalanceRecord record({
  String code = 'BSC',
  String address = owner,
  String token = contract,
  String environment = 'mainnet',
  String? chainId,
  String amount = '7.25',
}) => WalletAssetBalanceRecord.fromJson({
  'chainCode': code,
  'network': environment,
  'address': address,
  'assetType': 'TOKEN',
  'symbol': 'USDC',
  'contractAddress': token,
  'balance': amount,
  'status': 'SUCCESS',
  'decimals': 18,
  'chainId': ?chainId,
});

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class _Client extends WalletBalanceClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  int queries = 0;
  int earnBalanceQueries = 0;
  bool omitSummary = false;
  @override
  Future<List<WalletAssetBalanceRecord>> summary({
    required String walletId,
    required WalletNetwork network,
    required String chainCode,
  }) async {
    expect(walletId, 'wallet');
    expect(network, WalletNetwork.mainnet);
    expect(chainCode, 'EVM:56');
    queries++;
    if (omitSummary) return [];
    return [
      record(amount: queries == 1 ? '7.25' : '9.5'),
      record(address: '0xother', amount: '1000'),
    ];
  }

  @override
  Future<WalletAssetBalanceRecord> earnAssetBalance({
    required String walletId,
    required int chainId,
    required String contractAddress,
    required String owner,
  }) async {
    expect(walletId, 'wallet');
    expect(chainId, 56);
    expect(contractAddress, contract);
    expect(owner, ownerAddress.toLowerCase());
    earnBalanceQueries++;
    return record(amount: '0');
  }
}

const ownerAddress = '0x455492BE9594d774B35B9d2D7a98b0585B7efBb5';

void main() {
  sqfliteFfiInit();
  test('real server summary without chainId matches all BNB aliases and checks ownership', () {
    for (final code in ['BSC', 'BNB', 'BNB Chain', 'EVM:56', '56']) {
      final found = matchEarnDepositBalance(
        asset,
        WalletNetwork.mainnet,
        [record(code: code)],
        ownerAddresses: {owner.toLowerCase()},
      );
      expect(found?.balance, '7.25', reason: code);
      expect(found?.chainId, isNull);
    }
    for (final wrong in [
      record(code: 'ETH'),
      record(environment: 'testnet'),
      record(token: '0xother'),
      record(address: '0xother'),
      record(chainId: '1'),
    ]) {
      expect(
        matchEarnDepositBalance(
          asset,
          WalletNetwork.mainnet,
          [wrong],
          ownerAddresses: {owner.toLowerCase()},
        ),
        isNull,
      );
    }
    expect(
      matchEarnDepositBalance(asset, WalletNetwork.testnet, [
        record(environment: 'testnet'),
      ]),
      isNull,
    );
  });

  test('empty local summary still queries server and push notifications reload the owned account balance', () async {
    final database = await WalletDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    await WalletRepository(database.database).save(
      WalletRecord(
        id: 'wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: 'public',
        createdAt: DateTime.now(),
        isCurrent: true,
      ),
    );
    await AddressRepository(database.database).upsert(
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'BNB',
        network: WalletNetwork.mainnet,
        address: owner,
        addressType: AddressType.defaultAddress,
      ),
    );
    final client = _Client();
    final container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) async => database),
        walletNetworkProvider.overrideWith(_Network.new),
        earnWalletBalanceClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    final provider = earnDepositBalanceProvider(asset);
    final listener = container.listen(provider, (_, _) {});
    addTearDown(listener.close);
    expect((await container.read(provider.future))?.balance, '7.25');
    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    expect((await container.read(provider.future))?.balance, '9.5');
    expect(client.queries, 2);
  });

  test(
    'missing asset record resolves through server and accepts confirmed zero',
    () async {
      final database = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      await WalletRepository(database.database).save(
        WalletRecord(
          id: 'wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public',
          createdAt: DateTime.now(),
          isCurrent: true,
        ),
      );
      await AddressRepository(database.database).upsert(
        const AddressRecord(
          walletId: 'wallet',
          tokenCode: 'BNB',
          network: WalletNetwork.mainnet,
          address: ownerAddress,
          addressType: AddressType.defaultAddress,
        ),
      );
      final client = _Client()..omitSummary = true;
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => database),
          walletNetworkProvider.overrideWith(_Network.new),
          earnWalletBalanceClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      final provider = earnDepositBalanceProvider(asset);
      final listener = container.listen(provider, (_, _) {});
      addTearDown(listener.close);

      final result = await container.read(provider.future);

      expect(result?.balance, '0');
      expect(result?.status, 'SUCCESS');
      expect(client.earnBalanceQueries, 1);
    },
  );
}
