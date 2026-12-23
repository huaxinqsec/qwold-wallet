import 'dart:async';

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/data/swap_settlement_repository.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

WalletAssetBalanceRecord balance(String symbol, String amount) =>
    WalletAssetBalanceRecord(
      chainCode: 'EVM:1',
      network: 'mainnet',
      address: '0xowner',
      assetType: symbol == 'ETH' ? 'NATIVE' : 'TOKEN',
      symbol: symbol,
      balance: amount,
      status: 'SUCCESS',
      name: symbol,
      decimals: 18,
      contractAddress: symbol == 'ETH' ? null : '0x$symbol',
    );

void main() {
  sqfliteFfiInit();
  late WalletDatabase db;
  late CacheRepository cache;
  late _Settlement repository;
  late PendingSwap swap;
  final before = [balance('ETH', '1'), balance('SHIB', '100')];
  final after = [
    balance('ETH', '0.99'),
    balance('SHIB', '0'),
    balance('WLD', '3'),
  ];

  setUp(() async {
    db = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    cache = CacheRepository(db.database);
    repository = _Settlement(cache);
    await WalletRepository(db.database).save(
      WalletRecord(
        id: 'wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: '00',
        createdAt: DateTime(2026),
        isCurrent: true,
      ),
    );
    await AddressRepository(db.database).upsert(
      const AddressRecord(
        walletId: 'wallet',
        tokenCode: 'ETH',
        network: WalletNetwork.mainnet,
        address: '0xowner',
        addressType: AddressType.defaultAddress,
        symbol: 'ETH',
        balance: 1,
      ),
    );
    for (final r in before) {
      await AddressRepository(db.database)
          .upsertServerAsset('wallet', WalletNetwork.mainnet, r);
    }
    await cache.put('wallet_balance_summary:wallet:mainnet', {
      'balances': before.map(swapBalanceJson).toList(),
    });
    swap = PendingSwap(
      walletId: 'wallet',
      network: 'mainnet',
      chainCode: 'ethereum',
      address: '0xowner',
      sellContract: '0xSHIB',
      sellSymbol: 'SHIB',
      buyChainCode: 'EVM:1',
      buyAddress: '0xowner',
      buyContract: '0xWLD',
      buySymbol: 'WLD',
      buyIcon: '',
      txid: '0xswap',
      createdAt: DateTime.now().millisecondsSinceEpoch - 31000,
      frozenBalances: before,
    );
  });
  tearDown(() async => db.close());

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final crossChain in [false, true]) {
      testWidgets('swap balances update on $platform crossChain=$crossChain', (
        tester,
      ) async {
        if (crossChain) {
          swap = PendingSwap.fromJson({
            ...swap.toJson(),
            'buyChainCode': 'BSC',
          });
        }
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(1000, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = ProviderContainer(
          overrides: [
            walletDatabaseProvider.overrideWith((ref) async => db),
            networkCatalogRepositoryProvider.overrideWith(
              (ref) async => _Catalog(cache),
            ),
            swapSettlementRepositoryProvider.overrideWith(
              (ref) async => repository,
            ),
            realtimeWebSocketClientProvider.overrideWithValue(_Realtime()),
          ],
        );
        addTearDown(container.dispose);
        container.read(marketQuotesProvider.notifier).apply(const {
          'eth': {'usd': 2},
          'shib': {'usd': 1},
          'wld': {'usd': 4},
        }, true);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(
                body: WalletAssetsScreen(skipInitialRefresh: true),
              ),
            ),
            GoRoute(
              path: AppRoutes.transferForm,
              builder: (_, state) {
                expect(state.extra, isNotNull);
                return const Scaffold(body: Text('transfer-form-opened'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.runAsync(
          () => container.read(pendingSwapsProvider.notifier).restore(),
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        Future<void> flush() async {
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 180)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }

        for (var i = 0; i < 20 && find.text('100').evaluate().isEmpty; i++) {
          await flush();
        }
        expect(find.text('100'), findsOneWidget);
        expect(find.text(r'$ 102.00'), findsOneWidget);
        await tester.runAsync(
          () => container.read(pendingSwapsProvider.notifier).track(swap),
        );
        await flush();
        expect(find.byKey(const Key('swap-balance-sync-card')), findsOneWidget);
        expect(find.text('待到账'), findsOneWidget);
        await tester.tap(find.text('ETH'));
        await tester.pump(const Duration(milliseconds: 400));
        await flush();
        expect(find.text('transfer-form-opened'), findsOneWidget);
        router.pop();
        await tester.pump(const Duration(milliseconds: 400));
        await flush();
        // An unrelated refresh or websocket cache write sees the spent leg first.
        await tester.runAsync(() async {
          final partial = [balance('ETH', '0.99'), balance('SHIB', '0')];
          for (final r in partial) {
            await AddressRepository(db.database)
                .applyRealtimeBalance('wallet', WalletNetwork.mainnet, r);
          }
          await cache.put('wallet_balance_summary:wallet:mainnet', {
            'balances': partial.map(swapBalanceJson).toList(),
          });
        });
        container.read(walletBalanceVersionProvider.notifier).notifyChanged();
        for (var i = 0; i < 5; i++) {
          await flush();
        }
        expect(find.text('100'), findsNothing);
        expect(find.text(r'$ 1.98'), findsOneWidget);
        expect(find.text('余额更新中'), findsNothing);
        repository.fail = true;
        await tester.runAsync(
          () => container.read(pendingSwapsProvider.notifier).poll(),
        );
        await flush();
        expect(find.text('100'), findsNothing);
        expect(find.textContaining('同步较慢'), findsOneWidget);
        repository.fail = false;
        repository.settled = after;
        await tester.tap(find.text('刷新余额'));
        await flush();
        expect(repository.retries, greaterThan(0));
        for (
          var i = 0;
          i < 20 &&
              (find
                      .byKey(const Key('swap-balance-sync-card'))
                      .evaluate()
                      .isNotEmpty ||
                  find.text('WLD').evaluate().isEmpty);
          i++
        ) {
          await flush();
        }
        expect(find.byKey(const Key('swap-balance-sync-card')), findsNothing);
        expect(find.text('100'), findsNothing);
        expect(find.text('WLD'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.text(r'$ 13.98'), findsOneWidget);
        expect(
          await tester.runAsync(() => repository.load('wallet', 'mainnet')),
          isNull,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  test(
    'controller clears completed swaps without a mounted wallet screen',
    () async {
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => db),
          swapSettlementRepositoryProvider.overrideWith(
            (ref) async => repository,
          ),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(pendingSwapsProvider.notifier);
      await controller.restore();
      await controller.track(swap);
      // Let the initial background poll finish before completing the swap.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      repository.settled = after;
      await controller.poll();
      expect(container.read(pendingSwapsProvider), isEmpty);
      expect(await repository.loadAll('wallet', 'mainnet'), isEmpty);
      final persisted = await cache.get(
        'wallet_balance_summary:wallet:mainnet',
      );
      expect(swapBalances((persisted as Map)['balances']).last.balance, '3');
    },
  );

  test('multiple swaps retain separate progress and one failure cannot block another', () async {
    final container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) async => db),
        swapSettlementRepositoryProvider.overrideWith(
          (ref) async => repository,
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(pendingSwapsProvider.notifier);
    await controller.restore();
    await controller.track(swap);
    final second = swap.update(txid: 'second-tx');
    await controller.track(second);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(pendingSwapsProvider), hasLength(2));
    repository.failedTx = swap.txid;
    repository.settledByTx[second.txid] = after;
    await controller.poll();
    expect(container.read(pendingSwapsProvider).single.txid, swap.txid);
    expect(
      (await repository.loadAll('wallet', 'mainnet')).single.txid,
      swap.txid,
    );
    repository.failedTx = null;
    repository.settledByTx[swap.txid] = after;
    await controller.poll();
    expect(container.read(pendingSwapsProvider), isEmpty);
  });

  test('submission lock protects signing only and can be released for the next swap', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final lock = container.read(swapSubmissionInFlightProvider.notifier);
    expect(lock.acquire(), isTrue);
    expect(lock.acquire(), isFalse);
    lock.release();
    expect(lock.acquire(), isTrue);
  });

  test('pending display survives restart and remains isolated by wallet and network', () async {
    await repository.save(swap);
    final restored = await SwapSettlementRepository(
      cache,
      Uri.parse('http://localhost'),
    ).load('wallet', 'mainnet');
    expect(restored!.frozenBalances.last.balance, '100');
    expect(restored.txid, '0xswap');
    expect(await repository.load('other-wallet', 'mainnet'), isNull);
    expect(await repository.load('wallet', 'testnet'), isNull);
    expect(
      (await repository.snapshot('wallet', 'mainnet')).last.balance,
      '100',
    );
  });
}

class _Settlement extends SwapSettlementRepository {
  _Settlement(CacheRepository cache)
    : super(cache, Uri.parse('http://localhost'));
  List<WalletAssetBalanceRecord>? settled;
  bool fail = false;
  String? failedTx;
  final settledByTx = <String, List<WalletAssetBalanceRecord>>{};
  int retries = 0;
  @override
  Future<PendingSwap> poll(PendingSwap swap, {bool retry = false}) async {
    if (retry) retries++;
    if (fail || swap.txid == failedTx) {
      throw TimeoutException('balance index delayed');
    }
    return swap.update(
      syncing: true,
      settledBalances: settledByTx[swap.txid] ?? settled,
    );
  }
}

class _Catalog extends NetworkCatalogRepository {
  _Catalog(CacheRepository cache) : super(cache, AppConfig.fromEnvironment());
  @override
  Future<List<Map<String, dynamic>>> load() async => [];
}

class _Realtime extends RealtimeWebSocketClient {
  _Realtime()
    : super(
        config: AppConfig.fromEnvironment(),
        walletContextProvider: () => null,
        onMarketQuotes: (_, _) {},
        onWalletBalances: (_, _, _, _, _) {},
      );
  @override
  void connect() {}
  @override
  void disconnect() {}
}
