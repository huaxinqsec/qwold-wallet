import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/wallet/data/asset_selection_repository.dart';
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
        id: 'order-wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: '00',
        createdAt: DateTime(2026),
        isCurrent: true,
      ),
    );
  });
  tearDown(() async => database.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  List<String?> symbols(WidgetTester tester) => tester
      .widgetList<WalletTokenIcon>(find.byType(WalletTokenIcon))
      .map((icon) => icon.primarySymbol)
      .toList();

  Future<ProviderContainer> mount(
    WidgetTester tester,
    TargetPlatform platform,
    String network,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cache = CacheRepository(database.database);
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig(
            environment: AppEnvironment.development,
            apiBaseUri: Uri.parse('https://example.invalid'),
            network: network,
          ),
        ),
        walletDatabaseProvider.overrideWith((ref) async => database),
        networkCatalogRepositoryProvider.overrideWith(
          (ref) async => _LocalCatalog(cache),
        ),
        realtimeWebSocketClientProvider.overrideWithValue(_NoopRealtime()),
        earnPositionsProvider.overrideWith(
          (ref, walletId) async => EarnPositionsSnapshot(
            positions: const [],
            receipts: const {},
            partial: false,
            updatedAt: DateTime(2026),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: WalletAssetsScreen(skipInitialRefresh: true)),
        ),
      ),
    );
    await settle(tester);
    return container;
  }

  test('default initialization preserves existing IDs and prices for both networks', () async {
    final repository = TokenRepository(database.database);
    for (final network in WalletNetwork.values) {
      await repository.ensureDefaults(network);
      await repository.upsert(
        TokenRecord(
          code: 'ETH',
          name: 'Ethereum',
          network: network,
          usd: 2500,
          usd24hChange: 3,
        ),
      );
      final before = await database.database.query(
        'tokens',
        where: 'network = ?',
        whereArgs: [network.name],
        orderBy: 'id',
      );
      await Future.wait([
        repository.ensureDefaults(network),
        repository.ensureDefaults(network),
      ]);
      final after = await database.database.query(
        'tokens',
        where: 'network = ?',
        whereArgs: [network.name],
        orderBy: 'id',
      );
      expect(after, before);
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Nile token artwork survives blank server icons on $platform', (
      tester,
    ) async {
      await tester.runAsync(
        () =>
            CacheRepository(database.database)
                .put('wallet_balance_summary:order-wallet:testnet', {
                  'balances': [
                    for (final entry in {
                      'JST': 'TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3',
                      'BTT': 'TNuoKL1ni8aoshfFL1ASca1Gou9RXwAzfn',
                    }.entries)
                      {
                        'chainCode': 'tron',
                        'network': 'testnet',
                        'address': 'owner',
                        'assetType': 'TOKEN',
                        'symbol': entry.key,
                        'name': entry.key,
                        'contractAddress': entry.value,
                        'balance': '1',
                        'decimals': 18,
                        'icon': null,
                        'status': 'SUCCESS',
                      },
                  ],
                }),
      );
      await mount(tester, platform, 'testnet');
      for (final symbol in ['JST', 'BTT']) {
        final icon = tester.widget<WalletTokenIcon>(
          find.byWidgetPredicate(
            (widget) =>
                widget is WalletTokenIcon && widget.primarySymbol == symbol,
          ),
        );
        expect(
          icon.primaryUrl,
          startsWith('https://cdn.jsdelivr.net/gh/trustwallet/assets'),
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    for (final network in ['mainnet', 'testnet']) {
      testWidgets(
        'server-only native balances use their own artwork on $network / $platform',
        (tester) async {
          const coins = {
            'BTC': 'BTC',
            'TRON': 'TRX',
            'SOLANA': 'SOL',
            'BSC': 'BNB',
            'EVM:10': 'ETH',
          };
          await tester.runAsync(
            () =>
                CacheRepository(database.database)
                    .put('wallet_balance_summary:order-wallet:$network', {
                      'balances': [
                        for (final coin in coins.entries)
                          {
                            'chainCode': coin.key,
                            'network': network,
                            'address': '${coin.key}-owner',
                            'assetType': 'NATIVE',
                            'symbol': coin.value,
                            'balance': '1',
                            'status': 'SUCCESS',
                          },
                      ],
                    }),
          );
          await mount(tester, platform, network);
          for (final symbol in coins.values) {
            final icons = find.byWidgetPredicate(
              (widget) =>
                  widget is WalletTokenIcon && widget.primarySymbol == symbol,
            );
            expect(icons, findsWidgets);
            for (final element in icons.evaluate()) {
              final image = tester.widget<Image>(
                find.descendant(
                  of: find.byWidget(element.widget),
                  matching: find.byType(Image),
                ),
              );
              expect(
                (image.image as AssetImage).assetName,
                'assets/native_wallet/${symbol.toLowerCase()}_icon.png',
                reason: '$symbol must not inherit another native coin artwork',
              );
            }
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          debugDefaultTargetPlatformOverride = null;
        },
      );

      testWidgets(
        'new wallet has seven ordered defaults on $network / $platform',
        (tester) async {
          await mount(tester, platform, network);
          expect(symbols(tester), [
            'USDT',
            'USDC',
            'BTC',
            'ETH',
            'SOL',
            'BNB',
            'TRX',
          ]);
          final selected = await tester.runAsync(
            () =>
                AssetSelectionRepository(CacheRepository(database.database))
                    .get('order-wallet', network),
          );
          expect(selected, hasLength(7));
          expect(selected!.any((id) => id.contains('USDG')), isFalse);
          await tester.pumpWidget(const SizedBox());
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }

    testWidgets(
      'holdings sort by value then quantity and quotes do not move rows on $platform',
      (tester) async {
        final cache = CacheRepository(database.database);
        Future<void> balances(String btc) =>
            cache.put('wallet_balance_summary:order-wallet:mainnet', {
              'balances': [
                for (final entry in {
                  'BTC': btc,
                  'ETH': '2',
                  'SOLANA': '10',
                  'BSC': '1',
                  'TRON': '100',
                  'SUI': '1000',
                }.entries)
                  {
                    'chainCode': entry.key,
                    'network': 'mainnet',
                    'address': '${entry.key}-owner',
                    'assetType': 'NATIVE',
                    'symbol':
                        {
                          'SOLANA': 'SOL',
                          'BSC': 'BNB',
                          'TRON': 'TRX',
                        }[entry.key] ??
                        entry.key,
                    'balance': entry.value,
                    'status': 'SUCCESS',
                  },
              ],
            });
        await tester.runAsync(() => balances('1'));
        final container = await mount(tester, platform, 'mainnet');
        container.read(marketQuotesProvider.notifier).apply(const {
          'btc': {'usd': 100},
          'eth': {'usd': 50},
          'sol': {'usd': 10},
          'bnb': {'usd': 20},
          'trx': {'usd': 1},
        }, true);
        // A balance event establishes an order using current quotes.
        container.read(walletBalanceVersionProvider.notifier).notifyChanged();
        await settle(tester);
        expect(symbols(tester), [
          'TRX',
          'SOL',
          'ETH',
          'BTC',
          'BNB',
          'SUI',
          'USDT',
          'USDC',
        ]);
        container.read(marketQuotesProvider.notifier).apply(const {
          'btc': {'usd': 1000},
        }, false);
        await tester.pump();
        expect(symbols(tester), [
          'TRX',
          'SOL',
          'ETH',
          'BTC',
          'BNB',
          'SUI',
          'USDT',
          'USDC',
        ]);
        await tester.runAsync(() => balances('2'));
        container.read(walletBalanceVersionProvider.notifier).notifyChanged();
        await settle(tester);
        expect(symbols(tester).first, 'BTC');
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets('existing selection including USDG is preserved', (tester) async {
    await tester.runAsync(
      () => AssetSelectionRepository(CacheRepository(database.database))
          .save('order-wallet', 'mainnet', {
            assetSelectionId('DEFAULT_STABLECOIN', 'USDG'),
            assetSelectionId('SUI', 'SUI'),
          }),
    );
    await mount(tester, TargetPlatform.android, 'mainnet');
    expect(symbols(tester), ['SUI', 'USDG']);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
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
