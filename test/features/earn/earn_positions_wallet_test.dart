import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/data/earn_positions_client.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_position_screen.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'earn_positions_test.dart' show snapshotJson, owner, receipt;

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class _Quotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => {
    'usdc': {'usd': 1.0},
    'abnbusdc': {'usd': 99.0}, // Receipt uses the verified underlying price.
  };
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

class _Client extends EarnPositionsClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  final calls = <String>[];
  @override
  Future<EarnPositionsSnapshot> load(String walletId, String network) async {
    calls.add(walletId);
    return EarnPositionsSnapshot.fromJson(
      snapshotJson(empty: walletId != 'wallet'),
    );
  }
}

class _Catalog extends NetworkCatalogRepository {
  _Catalog(CacheRepository cache) : super(cache, AppConfig.fromEnvironment());
  @override
  Future<List<Map<String, dynamic>>> load() async => [];
}

void main() {
  sqfliteFfiInit();
  testWidgets(
    'positions update from wallet notifications and periodic interest reads without wallet crossover',
    (tester) async {
      final client = _Client();
      final container = ProviderContainer(
        overrides: [
          earnEarningsProvider.overrideWith(
            (ref, id) async => EarnEarnings.fromJson({
              'status': 'READY',
              'totalUsd': '0.000060',
              'items': [
                {
                  'asset': snapshotJson()['positions'][0]['asset'],
                  'owner': owner,
                  'status': 'READY',
                  'earned': '0.000060',
                },
              ],
            }),
          ),
          earnPositionsClientProvider.overrideWithValue(client),
          walletNetworkProvider.overrideWith(_Network.new),
        ],
      );
      final subscription = container.listen(
        earnPositionsProvider('wallet'),
        (_, _) {},
      );
      await tester.pump();
      expect(
        (await container.read(earnPositionsProvider('wallet').future))
            .positions
            .length,
        1,
      );
      container.read(walletBalanceVersionProvider.notifier).notifyChanged();
      await tester.pump();
      await container.read(earnPositionsProvider('wallet').future);
      expect(client.calls.length, 2);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      await container.read(earnPositionsProvider('wallet').future);
      expect(client.calls.length, 3);
      final second = container.listen(
        earnPositionsProvider('other-wallet'),
        (_, _) {},
      );
      expect(
        (await container.read(earnPositionsProvider('other-wallet').future))
            .positions,
        isEmpty,
      );
      second.close();
      subscription.close();
      container.dispose();
      await tester.pump();
    },
  );
  testWidgets(
    'backend refreshing snapshots are polled without waiting a minute or clearing positions',
    (tester) async {
      final client = _RefreshingClient();
      final container = ProviderContainer(
        overrides: [
          earnEarningsProvider.overrideWith(
            (ref, id) async => EarnEarnings.fromJson({
              'status': 'READY',
              'totalUsd': '0.000060',
              'items': [
                {
                  'asset': snapshotJson()['positions'][0]['asset'],
                  'owner': owner,
                  'status': 'READY',
                  'earned': '0.000060',
                },
              ],
            }),
          ),
          earnPositionsClientProvider.overrideWithValue(client),
          walletNetworkProvider.overrideWith(_Network.new),
        ],
      );
      final sub = container.listen(earnPositionsProvider('wallet'), (_, _) {});
      await tester.pump();
      expect(
        (await container.read(earnPositionsProvider('wallet').future))
            .refreshing,
        isTrue,
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(
        (await container.read(earnPositionsProvider('wallet').future))
            .positions
            .length,
        1,
      );
      expect(client.calls, 2);
      expect(
        container.read(earnPositionsProvider('wallet')).requireValue.refreshing,
        isFalse,
      );
      sub.close();
      container.dispose();
      await tester.pump();
    },
  );
  for (final indexed in [true, false]) {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets(
        'wallet counts receipt once on $platform (indexed: $indexed)',
        (tester) async {
          final database = await tester.runAsync(
            () => WalletDatabase.open(
              factory: databaseFactoryFfiNoIsolate,
              databasePath: inMemoryDatabasePath,
            ),
          );
          addTearDown(() => database!.close());
          await tester.runAsync(() async {
            final db = database!.database;
            await TokenRepository(db).ensureDefaults(WalletNetwork.mainnet);
            await WalletRepository(db).save(
              WalletRecord(
                id: 'wallet',
                cardType: WalletCardType.singleNonce,
                publicKeyHex: 'public',
                createdAt: DateTime.now(),
                isCurrent: true,
              ),
            );
            await AddressRepository(db).upsert(
              const AddressRecord(
                walletId: 'wallet',
                tokenCode: 'BNB',
                network: WalletNetwork.mainnet,
                address: owner,
                addressType: AddressType.defaultAddress,
              ),
            );
            await CacheRepository(db)
                .put('wallet_balance_summary:wallet:mainnet', {
                  'balances': [
                    {
                      'chainCode': 'BSC',
                      'network': 'mainnet',
                      'address': owner,
                      'assetType': 'TOKEN',
                      'symbol': 'USDC',
                      'name': 'USD Coin',
                      'contractAddress':
                          '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d',
                      'balance': '2',
                      'decimals': 18,
                      'status': 'SUCCESS',
                    },
                    if (indexed)
                      {
                        'chainCode': 'BSC',
                        'network': 'mainnet',
                        'address': owner,
                        'assetType': 'TOKEN',
                        'symbol': 'aBnbUSDC',
                        'name': 'Aave BNB USDC',
                        'contractAddress': receipt,
                        'balance': '7.371438',
                        'decimals': 18,
                        'status': 'SUCCESS',
                      },
                  ],
                });
          });
          var closed = false;
          final container = ProviderContainer(
            overrides: [
              earnEarningsProvider.overrideWith(
                (ref, id) async => EarnEarnings.fromJson({
                  'status': 'READY',
                  'totalUsd': '0.000060',
                  'items': [
                    {
                      'asset': snapshotJson()['positions'][0]['asset'],
                      'owner': owner,
                      'status': 'READY',
                      'earned': '0.000060',
                    },
                  ],
                }),
              ),
              walletDatabaseProvider.overrideWith((ref) async => database!),
              networkCatalogRepositoryProvider.overrideWith(
                (ref) async => _Catalog(CacheRepository(database!.database)),
              ),
              walletNetworkProvider.overrideWith(_Network.new),
              realtimeWebSocketClientProvider.overrideWithValue(_Realtime()),
              marketQuotesProvider.overrideWith(_Quotes.new),
              earnPositionsProvider.overrideWith(
                (ref, id) async => EarnPositionsSnapshot.fromJson(
                  snapshotJson(
                    empty: id != 'wallet' || closed,
                    failed: platform == TargetPlatform.android,
                  ),
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                home: const Scaffold(
                  body: WalletAssetsScreen(skipInitialRefresh: true),
                ),
              ),
            ),
          );
          for (var i = 0; i < 12; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump();
          }
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.byKey(const Key('earn-positions-group')), findsNothing);
          expect(find.text('理财资产'), findsNothing);
          expect(find.text('钱包资产'), findsNothing);
          expect(
            find.textContaining('Some earn balances or prices'),
            findsNothing,
          );
          expect(find.textContaining('部分理财资产未更新'), findsNothing);
          expect(find.text('USDC 存款'), findsNothing);
          expect(
            find.text('aBnbUSDC'),
            findsOneWidget,
            reason: 'The verified receipt replaces the indexer token row',
          );
          expect(
            find.text(r'$ 9.37'),
            findsOneWidget,
            reason: '2 spendable USDC plus one 7.371438 deposit',
          );
          expect(find.text('Aave · BNB Chain'), findsOneWidget);
          final receiptRow = find
              .ancestor(
                of: find.text('aBnbUSDC'),
                matching: find.byType(InkWell),
              )
              .first;
          final receiptIcon = find.descendant(
            of: receiptRow,
            matching: find.byType(WalletTokenIcon),
          );
          expect(
            tester.widget<WalletTokenIcon>(receiptIcon).primaryAsset,
            'assets/native_wallet/usdc_icon.png',
          );
          expect(
            tester.widget<WalletTokenIcon>(receiptIcon).secondaryAsset,
            'assets/native_wallet/bnb_icon.png',
            reason:
                'Verified receipts retain their actual network badge, '
                'including before the indexer discovers the receipt',
          );
          expect(
            find.descendant(
              of: receiptRow,
              matching: find.byKey(const Key('wallet-token-network-badge')),
            ),
            findsOneWidget,
          );
          expect(find.text(r'$7.37'), findsOneWidget);
          await tester.tap(find.text('aBnbUSDC'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.byType(EarnPositionScreen), findsOneWidget);
          Navigator.of(tester.element(find.byType(EarnPositionScreen))).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          closed = true;
          container.invalidate(earnPositionsProvider('wallet'));
          await tester.pump();
          await tester.pump();
          expect(find.text('aBnbUSDC'), findsNothing);
          expect(find.text(r'$ 2.00'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        },
      );
    }
  }
}

class _RefreshingClient extends EarnPositionsClient {
  _RefreshingClient() : super(Uri.parse('https://example.invalid'));
  int calls = 0;
  @override
  Future<EarnPositionsSnapshot> load(String walletId, String network) async {
    calls++;
    return EarnPositionsSnapshot.fromJson({
      ...snapshotJson(),
      'refreshing': calls == 1,
    });
  }
}
