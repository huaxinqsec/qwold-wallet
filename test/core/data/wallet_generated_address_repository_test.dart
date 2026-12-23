import 'dart:convert';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_generated_address_repository.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late WalletDatabase db;
  setUp(() async {
    sqfliteFfiInit();
    db = await WalletDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    await WalletRepository(db.database).save(
      WalletRecord(
        id: 'restored',
        publicKeyHex: 'public',
        cardType: WalletCardType.singleNonce,
        createdAt: DateTime(2026),
      ),
    );
  });
  tearDown(() => db.close());
  test('mainnet-only UTXO derivations are not copied into testnet', () async {
    final repo = WalletGeneratedAddressRepository(db.database);
    final payload = {
      for (final code in ['DOGE', 'LTC', 'BSV', 'BCH', 'BELL'])
        code: {'address': 'main-$code'},
      'BELLtestnet': {'address': 'test-BELL'},
    };
    await repo.ensureAllNetworks('restored', payload);
    final addresses = AddressRepository(db.database);
    final main = await addresses.listForWallet(
      'restored',
      network: WalletNetwork.mainnet,
    );
    final test = await addresses.listForWallet(
      'restored',
      network: WalletNetwork.testnet,
    );
    expect(main, hasLength(5));
    expect(test, hasLength(1));
    expect(test.single.tokenCode, 'BELL');
    expect(test.single.address, 'test-BELL');
  });

  final payload = {
    'bitcoin': [
      {'address': 'bc1main', 'type': 'Native Segwit'},
    ],
    'bitcoinTestnet': [
      {'address': 'tb1test', 'type': 'Native Segwit'},
    ],
    'fractalBitcoin': [
      {'address': 'bc1fbmain'},
    ],
    'fractalBitcoinTestnet': [
      {'address': 'bc1fbtest'},
    ],
    'ethereum': {'address': '0xowner'},
    'SOLANA': {'address': 'SolOwner'},
    'SUI': {'address': '0xsui'},
  };
  test('creation/recovery persists both networks and selects BTC/FB addresses by network', () async {
    await WalletGeneratedAddressRepository(db.database)
        .ensureAllNetworks('restored', {
          'data': jsonEncode({'addressObj': payload}),
        });
    final repo = AddressRepository(db.database);
    final main = await repo.listForWallet(
      'restored',
      network: WalletNetwork.mainnet,
    );
    final test = await repo.listForWallet(
      'restored',
      network: WalletNetwork.testnet,
    );
    expect(
      main.map((a) => a.address),
      containsAll(['bc1main', 'bc1fbmain', '0xowner', 'SolOwner', '0xsui']),
    );
    expect(
      test.map((a) => a.address),
      containsAll(['tb1test', 'bc1fbtest', '0xowner', 'SolOwner', '0xsui']),
    );
    expect(
      main.any((a) => a.address == 'tb1test' || a.address == 'bc1fbtest'),
      isFalse,
    );
    expect(
      test.any((a) => a.address == 'bc1main' || a.address == 'bc1fbmain'),
      isFalse,
    );
    expect(test.singleWhere((a) => a.address == 'tb1test').tokenCode, 'BTC');
    expect(test.singleWhere((a) => a.address == 'bc1fbtest').tokenCode, 'FB');
  });
  test('repair missing testnet identities allows server balances and never resets cached balances', () async {
    final generated = WalletGeneratedAddressRepository(db.database);
    await generated.ensureNetwork('restored', WalletNetwork.mainnet, payload);
    final addresses = AddressRepository(db.database);
    final main = (await addresses.listForWallet(
      'restored',
      network: WalletNetwork.mainnet,
    )).singleWhere((a) => a.tokenCode == 'SUI');
    await addresses.upsert(main.copyWith(balance: 9));
    final container = ProviderContainer(
      overrides: [walletDatabaseProvider.overrideWith((ref) async => db)],
    );
    addTearDown(container.dispose);
    const balance = WalletAssetBalanceRecord(
      chainCode: 'SUI',
      network: 'testnet',
      address: '0xsui',
      assetType: 'NATIVE',
      symbol: 'SUI',
      balance: '2',
      status: 'SUCCESS',
      lastSuccessTime: 100,
    );
    final apply = container.read(walletBalanceApplyProvider);
    await apply('restored', 'testnet', [balance]);
    expect(
      await addresses.listForWallet('restored', network: WalletNetwork.testnet),
      isEmpty,
    );
    await generated.ensureNetwork('restored', WalletNetwork.testnet, payload);
    await apply('restored', 'testnet', [balance]);
    expect(
      (await addresses.listForWallet(
        'restored',
        network: WalletNetwork.testnet,
      )).singleWhere((a) => a.tokenCode == 'SUI').balance,
      2,
    );
    await generated.ensureAllNetworks('restored', payload);
    expect(
      (await addresses.listForWallet(
        'restored',
        network: WalletNetwork.testnet,
      )).singleWhere((a) => a.tokenCode == 'SUI').balance,
      2,
    );
    expect(
      (await addresses.listForWallet(
        'restored',
        network: WalletNetwork.mainnet,
      )).singleWhere((a) => a.tokenCode == 'SUI').balance,
      9,
    );
  });
}
