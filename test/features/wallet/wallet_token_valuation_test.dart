import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late WalletDatabase database;

  setUp(() async {
    database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await WalletRepository(database.database).save(
      WalletRecord(
        id: 'valuation-wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: '00',
        createdAt: DateTime(2026),
        isCurrent: true,
      ),
    );
    await TokenRepository(database.database)
        .ensureDefaults(WalletNetwork.mainnet);
    final addresses = AddressRepository(database.database);
    await addresses.upsert(
      const AddressRecord(
        walletId: 'valuation-wallet',
        tokenCode: 'ETH',
        network: WalletNetwork.mainnet,
        address: '0xwallet',
        addressType: AddressType.defaultAddress,
        symbol: 'ETH',
        name: 'Ethereum',
        balance: 1,
      ),
    );
    for (final symbol in ['PVC', 'USDT', 'ZED']) {
      await addresses.upsert(
        AddressRecord(
          walletId: 'valuation-wallet',
          tokenCode: 'ETH',
          network: WalletNetwork.mainnet,
          address: '0xwallet',
          addressType: AddressType.contract,
          contractAddress: '0x$symbol',
          symbol: symbol,
          name: symbol,
          balance: symbol == 'PVC' ? 1000000 : 3,
          usd: 2435.49,
          usd24hChange: 0.52,
        ),
      );
    }
    await CacheRepository(database.database)
        .put('wallet_balance_summary:valuation-wallet:mainnet', {
          'totalUsd': 2435490022.39,
          'balances': [
            for (final symbol in ['ETH', 'PVC', 'USDT', 'ZED'])
              {
                'chainCode': 'EVM:1',
                'network': 'mainnet',
                'address': '0xwallet',
                'assetType': symbol == 'ETH' ? 'NATIVE' : 'TOKEN',
                'symbol': symbol,
                'status': 'SUCCESS',
                'balance': symbol == 'ETH'
                    ? '1'
                    : symbol == 'PVC'
                    ? '1000000'
                    : '3',
                if (symbol != 'ETH') 'contractAddress': '0x$symbol',
              },
          ],
        });
  });

  tearDown(() async => database.close());

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('legacy TON displays GRAM with live price on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cache = CacheRepository(database.database);
      await tester.runAsync(() async {
        await cache.put('wallet_balance_summary:valuation-wallet:mainnet', {
          'balances': [
            {
              'chainCode': 'TON',
              'network': 'mainnet',
              'address': 'ton-owner',
              'assetType': 'NATIVE',
              'symbol': 'TON',
              'name': 'Toncoin',
              'balance': '10',
              'decimals': 9,
              'status': 'SUCCESS',
            },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => database),
          networkCatalogRepositoryProvider.overrideWith(
            (ref) async => _LocalCatalog(cache),
          ),
          realtimeWebSocketClientProvider.overrideWithValue(_NoopRealtime()),
        ],
      );
      addTearDown(container.dispose);
      container.read(marketQuotesProvider.notifier).apply(const {
        'gram': {'usd': 1.25, 'usd_24h_change': 2.5},
        'ton': {'usd': 999, 'usd_24h_change': -99},
      }, true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: WalletAssetsScreen(skipInitialRefresh: true)),
          ),
        ),
      );
      for (var attempt = 0; attempt < 30; attempt++) {
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text('GRAM').evaluate().isNotEmpty) break;
      }
      expect(find.text('GRAM'), findsOneWidget);
      final row = find
          .ancestor(of: find.text('GRAM'), matching: find.byType(InkWell))
          .first;
      for (final label in ['TON', r'$ 1.25', '+2.50%', r'$12.50']) {
        expect(
          find.descendant(of: row, matching: find.text(label)),
          findsOneWidget,
        );
      }
      // A following WebSocket quote must also update the existing TON holding.
      container.read(marketQuotesProvider.notifier).apply(const {
        'gram': {'usd': 2, 'usd_24h_change': -1},
      }, true);
      await tester.pump();
      expect(
        find.descendant(of: row, matching: find.text(r'$20.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('-1.00%')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('WSOL price, change and total use SOL market on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cache = CacheRepository(database.database);
      await tester.runAsync(() async {
        await cache.put('wallet_balance_summary:valuation-wallet:mainnet', {
          'balances': [
            {
              'chainCode': 'SOLANA',
              'network': 'mainnet',
              'address': 'sol-owner',
              'assetType': 'TOKEN',
              'symbol': 'WSOL',
              'name': 'Wrapped SOL',
              'contractAddress': 'So11111111111111111111111111111111111111112',
              'balance': '0.05110784',
              'decimals': 9,
              'status': 'SUCCESS',
            },
          ],
        });
      });
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => database),
          networkCatalogRepositoryProvider.overrideWith(
            (ref) async => _LocalCatalog(cache),
          ),
          realtimeWebSocketClientProvider.overrideWithValue(_NoopRealtime()),
        ],
      );
      addTearDown(container.dispose);
      container.read(marketQuotesProvider.notifier).apply(const {
        'sol': {'usd': 100, 'usd_24h_change': 2.5},
      }, true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: WalletAssetsScreen(skipInitialRefresh: true)),
          ),
        ),
      );
      for (var attempt = 0; attempt < 30; attempt++) {
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (find.text('WSOL').evaluate().isNotEmpty) break;
      }
      expect(find.text('WSOL'), findsOneWidget);
      final row = find
          .ancestor(of: find.text('WSOL'), matching: find.byType(InkWell))
          .first;
      expect(
        find.descendant(of: row, matching: find.text(r'$ 100')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('+2.50%')),
        findsOneWidget,
      );
      expect(find.text(r'$ 5.11'), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text(r'$5.11')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'swap shows unverified SHIB from summary and keeps zero USDT on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(1000, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final cache = CacheRepository(database.database);
        await tester.runAsync(() async {
          final summary = Map<String, dynamic>.from(
            (await cache.get('wallet_balance_summary:valuation-wallet:mainnet'))
                as Map,
          );
          final balances = summary['balances'] as List;
          (balances.firstWhere((row) => row['symbol'] == 'USDT')
                  as Map)['balance'] =
              '0';
          const shib = WalletAssetBalanceRecord(
            chainCode: 'EVM:1',
            network: 'mainnet',
            address: '0xwallet',
            assetType: 'TOKEN',
            symbol: 'SHIB',
            name: 'Shiba Inu',
            contractAddress: '0x95aD61b0a150d79219dCF64E1E6Cc01f0B64C4cE',
            balance: '123456',
            decimals: 18,
            status: 'SUCCESS',
            icon: 'https://catalog.example/shib.png',
          );
          balances.add({
            'chainCode': shib.chainCode,
            'network': shib.network,
            'address': shib.address,
            'assetType': shib.assetType,
            'symbol': shib.symbol,
            'contractAddress': shib.contractAddress,
            'balance': shib.balance,
            'decimals': shib.decimals,
            'status': shib.status,
            'icon': shib.icon,
          });
          await cache.put(
            'wallet_balance_summary:valuation-wallet:mainnet',
            summary,
          );
          // This is the selection saved before the placeholder becomes a real asset.
          await cache.put('selected_assets:valuation-wallet:mainnet', [
            'DEFAULT_STABLECOIN|USDT',
          ]);
          await cache.put('coin_management_catalog:mainnet', [
            {
              'chainId': 'ethereum',
              'address': shib.contractAddress,
              'symbol': 'SHIB',
              'icon': 'https://stale.example/shib.png',
            },
          ]);
        });
        final container = ProviderContainer(
          overrides: [
            walletDatabaseProvider.overrideWith((ref) async => database),
            networkCatalogRepositoryProvider.overrideWith(
              (ref) async => _LocalCatalog(cache),
            ),
            realtimeWebSocketClientProvider.overrideWithValue(_NoopRealtime()),
          ],
        );
        addTearDown(container.dispose);
        // No SHIB quote: receiving an asset must still show its real quantity.
        container.read(marketQuotesProvider.notifier).apply(const {
          'usdt': {'usd': 1},
        }, true);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: WalletAssetsScreen(skipInitialRefresh: true),
              ),
            ),
          ),
        );
        for (var attempt = 0; attempt < 30; attempt++) {
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          if (find.text('SHIB').evaluate().isNotEmpty) break;
        }
        expect(find.text('SHIB'), findsOneWidget);
        expect(find.text('123456'), findsOneWidget);
        expect(
          tester
              .widgetList<WalletTokenIcon>(find.byType(WalletTokenIcon))
              .singleWhere((icon) => icon.primarySymbol == 'SHIB')
              .primaryUrl,
          'https://catalog.example/shib.png',
        );
        expect(find.text('USDT'), findsOneWidget);
        expect(find.text('PVC'), findsOneWidget);
        expect(find.text('—'), findsNWidgets(9)); // SHIB, PVC and existing ZED.
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'matches token symbols and rejects stale cached prices on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(1000, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final cache = CacheRepository(database.database);
        final container = ProviderContainer(
          overrides: [
            walletDatabaseProvider.overrideWith((ref) async => database),
            networkCatalogRepositoryProvider.overrideWith(
              (ref) async => _LocalCatalog(cache),
            ),
            realtimeWebSocketClientProvider.overrideWithValue(_NoopRealtime()),
          ],
        );
        addTearDown(container.dispose);
        container.read(marketQuotesProvider.notifier).apply(const {
          'eth': {'usd': 2},
          'usdt': {'usd': 1},
          'pvc': {'usd': 0.000001},
        }, true);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: WalletAssetsScreen(skipInitialRefresh: true),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        for (
          var attempt = 0;
          attempt < 20 && find.text('USDT').evaluate().isEmpty;
          attempt++
        ) {
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(find.text('PVC'), findsOneWidget);
        expect(find.text('USDT'), findsOneWidget);
        expect(find.text('ZED'), findsOneWidget);
        expect(find.text('—'), findsNWidgets(3));
        expect(find.text(r'$ 6.00'), findsOneWidget);

        // Missing live token quotes must not resurrect stored prices or the old total.
        container.read(marketQuotesProvider.notifier).apply(const {}, true);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('PVC'), findsOneWidget);
        expect(find.text('—'), findsNWidgets(9));
        expect(find.text(r'$ 0.00'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}

class _LocalCatalog extends NetworkCatalogRepository {
  _LocalCatalog(CacheRepository cache)
    : super(cache, AppConfig.fromEnvironment());
  @override
  Future<List<Map<String, dynamic>>> load() async => [];
}

class _NoopRealtime extends RealtimeWebSocketClient {
  _NoopRealtime()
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
