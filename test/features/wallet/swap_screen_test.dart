import 'dart:async';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:qwold/features/wallet/presentation/cross_chain_swap_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/swap_screen.dart';
import 'package:qwold/features/wallet/presentation/swap_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final origin in ['Solana', 'Tron', 'Ethereum']) {
      for (final cross in [false, true]) {
        testWidgets('native MAX $origin cross=$cross on $platform', (
          tester,
        ) async {
          debugDefaultTargetPlatformOverride = platform;
          final database = await _openNonEvmSwapDatabase(tester);
          final cache = CacheRepository(database.database);
          await tester.runAsync(() async {
            final value = await cache.get(
              'wallet_balance_summary:non-evm-swap-wallet:mainnet',
            ) as Map;
            (value['balances'] as List).add(
              _balanceJson(
                chainId: origin == 'Tron' ? 'TRON' : 'SOLANA',
                chainCode: origin == 'Tron' ? 'TRON' : 'SOL',
                address: origin == 'Tron'
                    ? 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX'
                    : '7D4mN6LwQKc9qLJbDUfMc9p4VtNRo1nXk2oR5h8n9QeA',
                symbol: origin == 'Tron' ? 'TRX' : 'SOL',
                decimals: origin == 'Tron' ? 6 : 9,
                assetType: 'NATIVE',
                balance: '30',
              ),
            );
            await cache.put(
              'wallet_balance_summary:non-evm-swap-wallet:mainnet',
              value,
            );
          });
          final client = _ControlledSwapClient();
          await _pumpMainnetSwap(tester, client, database: database);
          client.requests.single.result.complete([_usdc]);
          await tester.pumpAndSettle();
          if (origin != 'Ethereum') {
            await _selectNetwork(
              tester,
              const Key('swap-sell-chain-selector'),
              origin,
            );
            client.requests.last.result.complete(
              origin == 'Tron'
                  ? [_tronNative, ..._tronTokens]
                  : _nonEvmTokens(origin),
            );
            await tester.pumpAndSettle();
          }
          final destination = cross
              ? (origin == 'Ethereum' ? 'Solana' : 'Ethereum')
              : origin;
          if (destination != 'Ethereum') {
            await _selectNetwork(
              tester,
              const Key('swap-buy-chain-selector'),
              destination,
            );
            client.requests.last.result.complete(
              destination == 'Tron'
                  ? [_tronNative, ..._tronTokens]
                  : _nonEvmTokens(destination),
            );
            await tester.pumpAndSettle();
          }
          if (!cross) {
            await _selectToken(
              tester,
              const Key('swap-buy-asset-selector'),
              origin == 'Solana'
                  ? 'WIF'
                  : origin == 'Tron'
                  ? 'USDT'
                  : 'USDC',
            );
          }
          await tester.tap(find.text('最大'));
          await tester.pump();
          expect(client.maximumRequests, hasLength(1));
          final decimals = origin == 'Tron'
              ? 6
              : origin == 'Solana'
              ? 9
              : 18;
          final amount = (BigInt.from(29) * BigInt.from(10).pow(decimals))
              .toString();
          final quote = {'buyAmount': '1000000000', 'provider': 'okx'};
          client.maximumRequests.single.complete({
            'sellAmount': amount,
            'price': cross
                ? {
                    'quotes': [quote],
                  }
                : quote,
          });
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TextField>(find.byKey(const Key('swap-sell-amount')))
                .controller!
                .text,
            '29',
          );
          expect(client.priceRequests, isEmpty);
          expect(client.crossChainPriceRequests, isEmpty);
          expect(client.solanaPriceRequests, isEmpty);
          expect(find.text('OKX 聚合报价'), findsWidgets);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(database.close);
          debugDefaultTargetPlatformOverride = null;
        });
      }
    }

    testWidgets('MAX rejects the same chain and token before HTTP: $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final database = await _openNonEvmSwapDatabase(tester);
      addTearDown(database.close);
      final client = _ControlledSwapClient();
      await _pumpMainnetSwap(tester, client, database: database);
      client.requests.single.result.complete([_usdc]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('最大'));
      await tester.pumpAndSettle();
      expect(client.maximumRequests, isEmpty);
      expect(find.text('请选择不同的兑换币种。'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      'native cross-chain MAX reserves fees and ignores stale responses on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final database = await _openNonEvmSwapDatabase(tester);
        addTearDown(database.close);
        final client = _ControlledSwapClient();
        await _pumpMainnetSwap(tester, client, database: database);
        client.requests.single.result.complete([_usdc]);
        await tester.pumpAndSettle();
        await _selectNetwork(
          tester,
          const Key('swap-buy-chain-selector'),
          'Solana',
        );
        client.requests.last.result.complete(_nonEvmTokens('Solana'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('最大'));
        await tester.pump();
        expect(client.maximumRequests, hasLength(1));
        expect(client.crossChainPriceRequests, isEmpty);
        expect(
          tester
              .widget<WalletBottomAction>(
                find.byKey(const Key('swap-submit-button')),
              )
              .onPressed,
          isNull,
        );
        client.maximumRequests.single.complete({
          'sellAmount': '490000000000000000',
          'price': {
            'quotes': [
              {'buyAmount': '1000000000', 'provider': 'okx'},
            ],
          },
        });
        await tester.pump();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('swap-sell-amount')))
              .controller!
              .text,
          '0.49',
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(client.crossChainPriceRequests, isEmpty);
        await tester.pumpAndSettle();
        await tester.tap(find.text('最大'));
        await tester.pump();
        await tester.enterText(
          find.byKey(const Key('swap-sell-amount')),
          '0.2',
        );
        client.maximumRequests.last.complete({
          'sellAmount': '480000000000000000',
        });
        await tester.pump();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('swap-sell-amount')))
              .controller!
              .text,
          '0.2',
        );
        await tester.pump(const Duration(milliseconds: 450));
        client.crossChainPriceRequests.last.complete({
          'quotes': [
            {'buyAmount': '500000000'},
          ],
        });
        await tester.pumpAndSettle();
        await tester.tap(find.text('最大'));
        await tester.pump();
        client.maximumRequests.last.completeError(
          const ZeroXSwapException('RPC unavailable'),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<WalletBottomAction>(
                find.byKey(const Key('swap-submit-button')),
              )
              .onPressed,
          isNotNull,
        );
        // Error action retries MAX sizing, never the previous full amount.
        await tester.tap(find.byKey(const Key('swap-submit-button')));
        await tester.pump();
        expect(find.byType(CrossChainSwapConfirmScreen), findsNothing);
        expect(client.maximumRequests, hasLength(4));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'pending swap allows next confirmation and submitted swap clears draft on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final database = await _openNonEvmSwapDatabase(tester);
        addTearDown(database.close);
        final client = _ControlledSwapClient();
        final observer = _SwapRouteObserver();
        await _pumpMainnetSwap(
          tester,
          client,
          database: database,
          observer: observer,
          pendingSwap: true,
        );
        client.requests.single.result.complete([_usdc]);
        await tester.pumpAndSettle();
        await _selectNetwork(
          tester,
          const Key('swap-buy-chain-selector'),
          'Solana',
        );
        client.requests.last.result.complete(_nonEvmTokens('Solana'));
        await tester.pumpAndSettle();
        final amount = find.byKey(const Key('swap-sell-amount'));
        final buyAmount = find.byKey(const Key('swap-buy-amount'));
        await tester.enterText(amount, '0.5');
        await tester.pump(const Duration(milliseconds: 450));
        client.crossChainPriceRequests.single.complete({
          'liquidityAvailable': true,
          'quotes': [
            {'buyAmount': '1000000000'},
          ],
        });
        await tester.pumpAndSettle();
        List<String?> selectedLabels() => [
          for (final selector in [
            'swap-sell-chain-selector',
            'swap-buy-chain-selector',
            'swap-sell-asset-selector',
            'swap-buy-asset-selector',
          ])
            ...tester
                .widgetList<Text>(
                  find.descendant(
                    of: find.byKey(Key(selector)),
                    matching: find.byType(Text),
                  ),
                )
                .map((text) => text.data),
        ];
        final selected = selectedLabels();
        final buySymbol = find.text('SOL');
        expect(buySymbol, findsWidgets);
        await tester.tap(find.byKey(const Key('swap-submit-button')));
        // Inspect the route contract without starting card/transaction preparation.
        final route = observer.lastRoute! as MaterialPageRoute<void>;
        final scope = route.builder(
          tester.element(find.byType(SwapScreen)),
        ) as SwapThemeScope;
        final confirmation = scope.child as CrossChainSwapConfirmScreen;
        expect(confirmation.onSwapSubmitted, isNotNull);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        // Leaving confirmation without submission preserves the draft.
        expect(tester.widget<TextField>(amount).controller!.text, '0.5');
        expect(tester.widget<Text>(buyAmount).data, '≈ 1');
        await tester.enterText(amount, '0.6');
        await tester.pump(const Duration(milliseconds: 450));
        confirmation.onSwapSubmitted!();
        await tester.pump();
        expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
        expect(tester.widget<Text>(buyAmount).data, '0.0');
        expect(
          tester
              .widget<WalletBottomAction>(
                find.byKey(const Key('swap-submit-button')),
              )
              .onPressed,
          isNull,
        );
        client.crossChainPriceRequests.last.complete({
          'liquidityAvailable': true,
          'quotes': [
            {'buyAmount': '2000000000'},
          ],
        });
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(buyAmount).data, '0.0');
        expect(client.crossChainPriceRequests, hasLength(2));
        expect(selectedLabels(), selected);
        expect(find.text('SOL'), findsWidgets);
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'swap and open pickers follow theme without losing state on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final database = await _openNonEvmSwapDatabase(tester);
        addTearDown(database.close);
        final client = _ControlledSwapClient();
        final container = await _pumpMainnetSwap(
          tester,
          client,
          database: database,
        );
        final controller = container.read(
          appThemeProvider.notifier,
        ) as _SwapTestThemeController;
        controller.choose(AppThemeChoice.light);
        client.requests.single.result.complete([_usdc]);
        await tester.pumpAndSettle();
        Color cardColor() =>
            (tester
                        .widget<Container>(
                          find
                              .descendant(
                                of: find.byKey(const Key('swap-sell-card')),
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .color!;
        expect(cardColor(), Colors.white);
        final initialCardSize = tester.getSize(
          find.byKey(const Key('swap-sell-card')),
        );
        await _selectNetwork(
          tester,
          const Key('swap-buy-chain-selector'),
          'Solana',
        );
        client.requests.last.result.complete(_nonEvmTokens('Solana'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('swap-sell-amount')),
          '0.5',
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(client.crossChainPriceRequests, hasLength(1));
        client.crossChainPriceRequests.single.complete({
          'liquidityAvailable': true,
          'quotes': [
            {'buyAmount': '1000000000'},
          ],
        });
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
          '≈ 1',
        );
        final actionFinder = find.byKey(const Key('swap-submit-button'));
        expect(
          tester.widget<WalletBottomAction>(actionFinder).onPressed,
          isNotNull,
        );
        expect(tester.widget<WalletBottomAction>(actionFinder).light, isTrue);
        final actionDecoration =
            tester
                    .widget<Ink>(
                      find.descendant(
                        of: actionFinder,
                        matching: find.byType(Ink),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        expect((actionDecoration.gradient! as LinearGradient).colors, const [
          Color(0xFF000000),
          Color(0xFF000000),
        ]);
        final priceCalls = client.crossChainPriceCalls.length;
        final cardSize = tester.getSize(
          find.byKey(const Key('swap-sell-card')),
        );
        expect(cardSize.width, initialCardSize.width);
        await tester.tap(find.byKey(const Key('swap-buy-chain-selector')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('swap-network-search')),
          'Sol',
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Solana'),
          ),
          findsOneWidget,
        );
        expect(
          Theme.of(tester.element(find.byKey(const Key('swap-network-search'))))
              .brightness,
          Brightness.light,
        );
        controller.choose(AppThemeChoice.dark);
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byKey(const Key('swap-network-search'))))
              .brightness,
          Brightness.dark,
        );
        expect(
          tester
                  .widget<TextField>(
                    find.byKey(const Key('swap-network-search')),
                  )
                  .controller
                  ?.text ??
              tester
                  .widget<EditableText>(
                    find.descendant(
                      of: find.byKey(const Key('swap-network-search')),
                      matching: find.byType(EditableText),
                    ),
                  )
                  .controller
                  .text,
          'Sol',
        );
        controller.choose(AppThemeChoice.light);
        await tester.pumpAndSettle();
        Navigator.of(
          tester.element(find.byKey(const Key('swap-network-search'))),
        ).pop();
        await tester.pumpAndSettle();
        expect(cardColor(), Colors.white);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('swap-sell-amount')))
              .controller!
              .text,
          '0.5',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
          '≈ 1',
        );
        expect(client.crossChainPriceCalls.length, priceCalls);
        expect(
          tester.getSize(find.byKey(const Key('swap-sell-card'))),
          cardSize,
        );
        await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('swap-token-search')),
          'SOL',
        );
        await tester.pumpAndSettle();
        expect(find.byType(ListTile), findsOneWidget);
        controller.choose(AppThemeChoice.dark);
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byKey(const Key('swap-token-search'))))
              .brightness,
          Brightness.dark,
        );
        expect(
          tester
              .widget<EditableText>(
                find.descendant(
                  of: find.byKey(const Key('swap-token-search')),
                  matching: find.byType(EditableText),
                ),
              )
              .controller
              .text,
          'SOL',
        );
        tester.widget<ListTile>(find.byType(ListTile)).onTap!();
        await tester.pump(const Duration(milliseconds: 450));
        client.crossChainPriceRequests.last.complete({
          'liquidityAvailable': true,
          'quotes': [
            {'buyAmount': '1000000000'},
          ],
        });
        await tester.pumpAndSettle();
        expect(cardColor(), const Color(0xFF181818));
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('swap-sell-amount')))
              .controller!
              .text,
          '0.5',
        );
        final style = tester
            .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
              find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .last
            .value;
        expect(style.statusBarIconBrightness, Brightness.light);
        expect(style.statusBarBrightness, Brightness.dark);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets(
    'empty-address SOL remains selected through both catalog responses',
    (tester) async {
      final database = await _openNonEvmSwapDatabase(tester);
      addTearDown(() => database.close());
      final client = _NativeCatalogSwapClient();
      await _pumpMainnetSwap(tester, client, database: database);
      client.requests.single.result.complete([_usdc]);
      await tester.pumpAndSettle();
      const native = SwapCatalogToken(
        chainId: 'SOLANA',
        coinId: 1,
        name: 'Solana',
        symbol: 'SOL',
        address: '',
        decimals: 9,
        nativeAsset: true,
        icon: 'https://example.invalid/sol.png',
      );
      const dhrx = SwapCatalogToken(
        chainId: 'SOLANA',
        coinId: 2,
        name: 'DHRX',
        symbol: 'DHRX',
        address: 'DHRX-token-address',
        decimals: 9,
        nativeAsset: false,
      );
      const wrapped = SwapCatalogToken(
        chainId: 'SOLANA',
        coinId: 3,
        name: 'Solana',
        symbol: 'SOL',
        address: 'So11111111111111111111111111111111111111112',
        decimals: 9,
        nativeAsset: false,
      );
      void expectNative(String side) {
        expect(
          find.descendant(
            of: find.byKey(Key('swap-$side-asset-selector')),
            matching: find.text('SOL'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(Key('swap-$side-asset-selector')),
            matching: find.text('DHRX'),
          ),
          findsNothing,
        );
      }

      await _selectNetwork(
        tester,
        const Key('swap-sell-chain-selector'),
        'Solana',
      );
      expectNative('sell');
      client.requests.last.result.complete([dhrx, wrapped, native]);
      await tester.pump(const Duration(milliseconds: 400));
      expectNative('sell');
      client.solanaCatalog.complete([dhrx, wrapped, native]);
      await tester.pumpAndSettle();
      expectNative('sell');
      final icon = tester.widget<WalletTokenIcon>(
        find
            .descendant(
              of: find.byKey(const Key('swap-sell-asset-selector')),
              matching: find.byType(WalletTokenIcon),
            )
            .first,
      );
      expect(icon.primaryUrl, native.icon);
      await _selectNetwork(
        tester,
        const Key('swap-buy-chain-selector'),
        'Solana',
      );
      expectNative('sell');
      expectNative('buy');
      if (!client.requests.last.result.isCompleted) {
        client.requests.last.result.complete([dhrx, wrapped, native]);
      }
      await tester.pumpAndSettle();
      expectNative('sell');
      expectNative('buy');
      await _selectToken(tester, const Key('swap-buy-asset-selector'), 'WSOL');
      expect(
        find.descendant(
          of: find.byKey(const Key('swap-buy-asset-selector')),
          matching: find.text('WSOL'),
        ),
        findsOneWidget,
      );
      expectNative('sell');
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
      await tester.pump(const Duration(milliseconds: 450));
      expect(client.solanaPriceRequests, hasLength(1));
      expect(
        client.solanaPriceTokens.single.sell,
        'So11111111111111111111111111111111111111111',
      );
      expect(
        client.solanaPriceTokens.single.buy,
        'So11111111111111111111111111111111111111112',
      );
      client.solanaPriceRequests.single.complete({'buyAmount': '1000000000'});
      await tester.pumpAndSettle();
      await _selectToken(tester, const Key('swap-buy-asset-selector'), 'DHRX');
      await tester.pump(const Duration(milliseconds: 450));
      expect(client.solanaPriceRequests, hasLength(2));
      client.solanaPriceRequests.last.complete({'buyAmount': '1000000'});
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'TON same-chain pair requests a quote and uses the network icon',
    (tester) async {
      sqfliteFfiInit();
      final database = await tester.runAsync(() async {
        final holder = await WalletDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        );
        await WalletRepository(holder.database).save(
          WalletRecord(
            id: 'ton-swap-wallet',
            cardType: WalletCardType.singleNonce,
            publicKeyHex: 'public-key',
            createdAt: DateTime(2026),
            isCurrent: true,
          ),
        );
        await CacheRepository(holder.database)
            .put('wallet_balance_summary:ton-swap-wallet:mainnet', {
              'balances': [
                _balanceJson(
                  chainId: 'TON',
                  chainCode: 'TON',
                  address: '',
                  symbol: 'TON',
                  decimals: 9,
                  assetType: 'NATIVE',
                  balance: '10',
                ),
              ],
            });
        await CacheRepository(holder.database).put('network_catalog:v2', [
          _networkJson(
            code: 'EVM',
            chainId: '1',
            name: 'Ethereum',
            coinSymbol: 'ETH',
            isEvm: true,
          ),
          {
            ..._networkJson(
              code: 'TON',
              chainId: 'TON',
              name: 'Ton',
              coinSymbol: 'TON',
            ),
            'icon': 'https://example.invalid/ton.png',
          },
        ]);
        return holder;
      });
      addTearDown(() => database!.close());
      final client = _ControlledSwapClient();
      await _pumpMainnetSwap(tester, client, database: database);
      client.requests.single.result.complete([_usdc]);
      await tester.pumpAndSettle();
      await _selectNetwork(
        tester,
        const Key('swap-sell-chain-selector'),
        'Ton',
      );
      final request = client.requests.last;
      request.result.complete([
        const SwapCatalogToken(
          chainId: 'TON',
          coinId: 1,
          name: 'TON',
          symbol: 'TON',
          address: '',
          decimals: 9,
          nativeAsset: true,
        ),
        const SwapCatalogToken(
          chainId: 'TON',
          coinId: 2,
          name: 'Tether',
          symbol: 'USDT',
          address: 'EQ-token-address',
          decimals: 6,
          nativeAsset: false,
        ),
      ]);
      await tester.pumpAndSettle();
      await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Ton');
      if (client.requests.length > 2 &&
          !client.requests.last.result.isCompleted) {
        client.requests.last.result.complete([
          const SwapCatalogToken(
            chainId: 'TON',
            coinId: 1,
            name: 'TON',
            symbol: 'TON',
            address: '',
            decimals: 9,
            nativeAsset: true,
          ),
          const SwapCatalogToken(
            chainId: 'TON',
            coinId: 2,
            name: 'Tether',
            symbol: 'USDT',
            address: 'EQ-token-address',
            decimals: 6,
            nativeAsset: false,
          ),
        ]);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
      await tester.pumpAndSettle();
      final nativeTile = find.widgetWithText(ListTile, 'TON').last;
      expect(
        tester
            .widget<WalletTokenIcon>(
              find.descendant(
                of: nativeTile,
                matching: find.byType(WalletTokenIcon),
              ),
            )
            .primaryUrl,
        'https://example.invalid/ton.png',
      );
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await _selectToken(tester, const Key('swap-buy-asset-selector'), 'USDT');
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
      await tester.pump(const Duration(milliseconds: 500));
      expect(client.priceCalls, hasLength(1));
      expect(client.priceCalls.single.chainId, 607);
      expect(client.priceCalls.single.sellToken, zeroXNativeTokenAddress);
      expect(client.priceCalls.single.buyToken, 'EQ-token-address');
    },
  );

  testWidgets('destination token picker puts native coins first', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await CacheRepository(holder.database).put('network_catalog:v2', [
        _networkJson(
          code: 'EVM',
          chainId: '1',
          name: 'Ethereum',
          coinSymbol: 'ETH',
          isEvm: true,
        ),
        _networkJson(
          code: 'SUI',
          chainId: 'SUI',
          name: 'Sui',
          coinSymbol: 'SUI',
        ),
        _networkJson(
          code: 'SOL',
          chainId: 'SOLANA',
          name: 'Solana',
          coinSymbol: 'SOL',
        ),
        _networkJson(
          code: 'TON',
          chainId: 'TON',
          name: 'Ton',
          coinSymbol: 'TON',
        ),
      ]);
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pumpAndSettle();

    for (final (network, chainId, nativeAddress, nativeSymbol) in [
      ('Sui', 'SUI', '0x2::sui::SUI', 'SUI'),
      (
        'Solana',
        'SOLANA',
        'So11111111111111111111111111111111111111111',
        'SOL',
      ),
      ('Ton', 'TON', 'native-ton-address', 'TON'),
    ]) {
      await _selectNetwork(
        tester,
        const Key('swap-buy-chain-selector'),
        network,
      );
      final request = client.requests.last;
      expect(request.chainId, chainId);
      request.result.complete([
        SwapCatalogToken(
          chainId: chainId,
          coinId: 1,
          name: 'USD Coin',
          symbol: 'USDC',
          address: 'token-address',
          decimals: 6,
          nativeAsset: false,
        ),
        SwapCatalogToken(
          chainId: chainId,
          coinId: 2,
          name: network,
          symbol: nativeSymbol,
          address: nativeAddress,
          decimals: 9,
          nativeAsset: false,
        ),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.byType(ListView).last);
      final builder = list.childrenDelegate as SliverChildBuilderDelegate;
      final context = tester.element(find.byType(ListView).last);
      expect(
        ((builder.builder(context, 0)! as ListTile).title as Text).data,
        nativeSymbol,
      );
      expect(
        ((builder.builder(context, 1)! as ListTile).title as Text).data,
        'USDC',
      );
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'Swap network picker orders preferred chains and unsupported networks',
    (tester) async {
      sqfliteFfiInit();
      final database = await tester.runAsync(() async {
        final holder = await WalletDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        );
        await CacheRepository(holder.database).put('network_catalog:v2', [
          _networkJson(
            code: 'DOGE',
            chainId: 'DOGE',
            name: 'Dogecoin',
            coinSymbol: 'DOGE',
          ),
          _networkJson(
            code: 'BTC',
            chainId: 'bitcoin',
            name: 'Bitcoin',
            coinSymbol: 'BTC',
          ),
          _networkJson(
            code: 'EVM',
            chainId: '42161',
            name: 'Arbitrum One',
            coinSymbol: 'ETH',
            isEvm: true,
          ),
          _networkJson(
            code: 'APTOS',
            chainId: 'APTOS',
            name: 'Aptos',
            coinSymbol: 'APT',
          ),
          _networkJson(
            code: 'TON',
            chainId: 'TON',
            name: 'Ton',
            coinSymbol: 'TON',
          ),
          _networkJson(
            code: 'SUI',
            chainId: 'SUI',
            name: 'Sui',
            coinSymbol: 'SUI',
          ),
          _networkJson(
            code: 'TRON',
            chainId: 'TRON',
            name: 'Tron',
            coinSymbol: 'TRX',
          ),
          _networkJson(
            code: 'SOL',
            chainId: 'SOLANA',
            name: 'Solana',
            coinSymbol: 'SOL',
          ),
          _networkJson(
            code: 'EVM',
            chainId: '56',
            name: 'BNB Chain',
            coinSymbol: 'BNB',
            isEvm: true,
          ),
          _networkJson(
            code: 'EVM',
            chainId: '1',
            name: 'Ethereum',
            coinSymbol: 'ETH',
            isEvm: true,
          ),
        ]);
        return holder;
      });
      addTearDown(() => database!.close());
      final client = _ControlledSwapClient();
      await _pumpMainnetSwap(tester, client, database: database);
      client.requests.single.result.complete([_usdc]);
      await tester.pumpAndSettle();

      final expectedOrder = [
        'Ethereum',
        'BNB Chain',
        'Solana',
        'Tron',
        'Sui',
        'Ton',
        'Aptos',
        'Arbitrum One',
        'Bitcoin',
        'Dogecoin',
      ];
      for (final selector in [
        const Key('swap-sell-chain-selector'),
        const Key('swap-buy-chain-selector'),
      ]) {
        await tester.tap(find.byKey(selector));
        await tester.pumpAndSettle();
        final list = tester.widget<ListView>(find.byType(ListView).last);
        final builder = list.childrenDelegate as SliverChildBuilderDelegate;
        final context = tester.element(find.byType(ListView).last);
        expect([
          for (var i = 0; i < expectedOrder.length; i++)
            ((builder.builder(context, i)! as ListTile).title as Text).data,
        ], expectedOrder);
        await tester.enterText(
          find.byKey(const Key('swap-network-search')),
          'o',
        );
        await tester.pump();
        final filtered = tester.widget<ListView>(find.byType(ListView).last);
        final filteredBuilder =
            filtered.childrenDelegate as SliverChildBuilderDelegate;
        final filteredContext = tester.element(find.byType(ListView).last);
        expect(
          [
            for (var i = 0; i < (filteredBuilder.estimatedChildCount ?? 0); i++)
              ((filteredBuilder.builder(filteredContext, i)! as ListTile).title
                      as Text)
                  .data,
          ],
          [
            'Solana',
            'Tron',
            'Ton',
            'Aptos',
            'Arbitrum One',
            'Bitcoin',
            'Dogecoin',
          ],
        );
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('Sui token picker waits for the pending server catalog', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await CacheRepository(holder.database).put('network_catalog:v2', [
        _networkJson(
          code: 'EVM',
          chainId: '1',
          name: 'Ethereum',
          coinSymbol: 'ETH',
          isEvm: true,
        ),
        _networkJson(code: 'SUI', chainId: '', name: 'Sui', coinSymbol: 'SUI'),
      ]);
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    client.crossChainNetworks = const [
      ZeroXCrossChainNetwork(
        chainId: '784',
        name: 'Sui',
        walletChainCode: 'SUI',
        executable: false,
      ),
    ];
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pumpAndSettle();
    await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Sui');
    final request = client.requests.last;
    expect(request.chainId, 'SUI');
    await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
    await tester.pump();
    expect(find.byKey(const Key('swap-token-search')), findsNothing);
    request.result.complete([
      const SwapCatalogToken(
        chainId: 'SUI',
        coinId: 12903204,
        name: 'USD Coin',
        symbol: 'USDC',
        address: '0xdba34672e30cb065b1f93e3ab55318768fd6fef66c15942c9f7cb846e2f900e7::usdc::USDC',
        decimals: 6,
        nativeAsset: false,
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('swap-token-search')), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'USDC'), findsOneWidget);
    expect(
      client.requests.where((item) => item.chainId == 'SUI'),
      hasLength(1),
    );
  });

  testWidgets('Sui same-chain requests OKX quote without cached address', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await CacheRepository(holder.database).put('network_catalog:v2', [
        _networkJson(
          code: 'EVM',
          chainId: '1',
          name: 'Ethereum',
          coinSymbol: 'ETH',
          isEvm: true,
        ),
        _networkJson(code: 'SUI', chainId: '', name: 'Sui', coinSymbol: 'SUI'),
      ]);
      await WalletRepository(holder.database).save(
        WalletRecord(
          id: 'sui-quote-wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public-key',
          createdAt: DateTime(2026),
          isCurrent: true,
        ),
      );
      await CacheRepository(holder.database)
          .put('wallet_balance_summary:sui-quote-wallet:mainnet', {
            'balances': [
              _balanceJson(
                chainId: 'SUI',
                chainCode: 'SUI',
                address: '',
                symbol: 'USDT',
                decimals: 6,
                balance: '100',
                contractAddress: '0x1::usdt::USDT',
              ),
            ],
          });
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pumpAndSettle();
    await _selectNetwork(tester, const Key('swap-sell-chain-selector'), 'Sui');
    await tester.pump();
    expect(client.requests.last.chainId, 'SUI');
    const suiTokens = <SwapCatalogToken>[
      SwapCatalogToken(
        chainId: 'SUI',
        coinId: 1,
        name: 'Tether',
        symbol: 'USDT',
        address: '0x1::usdt::USDT',
        decimals: 6,
        nativeAsset: false,
      ),
      SwapCatalogToken(
        chainId: 'SUI',
        coinId: 2,
        name: 'MemeFi',
        symbol: 'MEMEFI',
        address: '0x2::memefi::MEMEFI',
        decimals: 9,
        nativeAsset: false,
      ),
    ];
    client.requests.last.result.complete(suiTokens);
    await tester.pumpAndSettle();
    await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Sui');
    await tester.pump(const Duration(milliseconds: 400));
    expect(client.requests.last.chainId, 'SUI');
    if (!client.requests.last.result.isCompleted) {
      client.requests.last.result.complete(suiTokens);
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byKey(const Key('swap-network-search')), findsNothing);
    await _selectToken(tester, const Key('swap-sell-asset-selector'), 'USDT');
    await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('swap-token-search')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('swap-token-search')),
      'MEMEFI',
    );
    await tester.pump();
    tester.widget<ListTile>(find.byType(ListTile).first).onTap!();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '100');
    await tester.pump(const Duration(milliseconds: 450));

    expect(client.priceCalls, hasLength(1));
    expect(client.priceCalls.single.chainId, 784);
    expect(client.priceCalls.single.sellToken, '0x1::usdt::USDT');
    expect(client.priceCalls.single.buyToken, '0x2::memefi::MEMEFI');
    expect(client.priceCalls.single.taker, isEmpty);
    client.priceRequests.single.complete({
      'provider': 'okx',
      'liquidityAvailable': true,
      'buyAmount': '2500000000',
    });
    await tester.pumpAndSettle();
    expect(find.text('OKX 聚合报价'), findsOneWidget);
  });

  testWidgets('balance and catalog updates preserve unchanged quotes', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await WalletRepository(holder.database).save(
        WalletRecord(
          id: 'swap-wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public-key',
          createdAt: DateTime(2026),
          isCurrent: true,
        ),
      );
      return holder;
    });
    addTearDown(() => database!.close());
    Future<void> setBalance(
      String balance, {
      String address = '0x2222222222222222222222222222222222222222',
    }) async {
      await tester.runAsync(
        () =>
            CacheRepository(database!.database)
                .put('wallet_balance_summary:swap-wallet:mainnet', {
                  'balances': [
                    {
                      'chainId': '1',
                      'chainCode': 'ETH',
                      'network': 'mainnet',
                      'address': address,
                      'assetType': 'NATIVE',
                      'symbol': 'ETH',
                      'balance': balance,
                      'decimals': 18,
                    },
                  ],
                }),
      );
    }

    await setBalance('2');
    final client = _ControlledSwapClient();
    final container = await _pumpMainnetSwap(
      tester,
      client,
      database: database,
    );
    client.requests.single.result.complete([_usdc]);
    await tester.pumpAndSettle();
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'USDC');
    expect(find.text('USDC'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, hasLength(1));
    client.priceRequests.single.complete({'buyAmount': '1000000'});
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 1',
    );
    expect(
      tester
          .widget<WalletBottomAction>(
            find.byKey(const Key('swap-submit-button')),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.byKey(const Key('swap-quote-status')), findsNothing);

    await setBalance('3');
    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    expect(find.text('2'), findsNothing);
    expect(find.text('USDC'), findsOneWidget);
    expect(client.requests, hasLength(1));
    expect(find.byKey(const Key('swap-catalog-unavailable')), findsNothing);
    expect(client.priceRequests, hasLength(1));
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 1',
    );

    await tester.tap(find.byKey(const Key('swap-refresh-button')));
    await tester.pump();
    await tester.pump();
    expect(client.requests, hasLength(1));
    expect(client.priceRequests, hasLength(1));
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 1',
    );

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '2');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, hasLength(2));
    await setBalance('4');
    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    await tester.pump();
    client.priceRequests.last.complete({'buyAmount': '2000000'});
    await tester.pumpAndSettle();
    expect(client.priceRequests, hasLength(2));
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 2',
    );

    await setBalance(
      '4',
      address: '0x3333333333333333333333333333333333333333',
    );
    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, hasLength(3));
    client.priceRequests.last.complete({'buyAmount': '3000000'});
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 3',
    );

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '3');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, hasLength(4));
    await _selectNetwork(
      tester,
      const Key('swap-sell-chain-selector'),
      'BNB Chain',
    );
    await tester.pump();
    client.requests.last.result.complete([]);
    client.priceRequests.last.complete({'buyAmount': '99000000'});
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '0.0',
    );
  });

  testWidgets('balance notifications do not reload the token catalog', (
    tester,
  ) async {
    final client = _ControlledSwapClient();
    final container = await _pumpMainnetSwap(tester, client);
    expect(client.requests, hasLength(1));

    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    await tester.pump();
    expect(client.requests, hasLength(1));

    client.requests.single.result.complete([_usdc]);
    await tester.pump();
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'USDC');
    expect(find.text('USDC'), findsOneWidget);

    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    container.read(walletBalanceVersionProvider.notifier).notifyChanged();
    await tester.pump();
    expect(client.requests, hasLength(1));
    expect(find.text('USDC'), findsOneWidget);
    expect(find.byKey(const Key('swap-catalog-unavailable')), findsNothing);
  });

  testWidgets(
    'fast chain switches coalesce requests and ignore old chain failures',
    (tester) async {
      final client = _ControlledSwapClient();
      await _pumpMainnetSwap(tester, client);
      Future<void> selectChain(String chainKey) async {
        await _selectNetwork(
          tester,
          const Key('swap-sell-chain-selector'),
          chainKey == 'eip155:56' ? 'BNB Chain' : 'Ethereum',
        );
      }

      await selectChain('eip155:56');
      await tester.pump();
      await selectChain('eip155:1');
      await tester.pump();
      expect(client.requests.map((request) => request.chainId), [
        'ethereum',
        'BSC',
      ]);

      client.requests.first.result.complete([_usdc]);
      await tester.pump();
      await _selectToken(tester, const Key('swap-buy-asset-selector'), 'USDC');
      expect(find.text('USDC'), findsOneWidget);
      client.requests.last.result.completeError(
        const ZeroXSwapException('Old chain failed'),
      );
      await tester.pump();
      expect(find.text('USDC'), findsOneWidget);
      expect(find.byKey(const Key('swap-catalog-unavailable')), findsNothing);
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('swap-refresh-button')))
            .onPressed,
        isNotNull,
      );
    },
  );

  test('converts decimal swap amounts without losing precision', () {
    expect(swapAmountToBaseUnits('1.25', 6), '1250000');
    expect(swapAmountToBaseUnits('0.000001', 6), '1');
    expect(swapAmountToBaseUnits('0.0000001', 6), isNull);
    expect(swapAmountFromBaseUnits('1250000', 6), '1.25');
    expect(swapAmountFromBaseUnits('1', 18), '0.000000000000000001');
  });

  test('formats swap quote amounts by value magnitude without rounding', () {
    expect(
      formatSwapQuoteAmount('1358011548.020318795699286458'),
      '1,358,011,548.02',
    );
    expect(formatSwapQuoteAmount('12.999'), '12.99');
    expect(formatSwapQuoteAmount('0.123456'), '0.1234');
    expect(formatSwapQuoteAmount('0.00123456'), '0.001234');
    expect(formatSwapQuoteAmount('0.00001234567'), '0.00001234');
    expect(formatSwapQuoteAmount('0.00000001'), '0.00000001');
    expect(formatSwapQuoteAmount('0.000000009999'), '< 0.00000001');
    expect(formatSwapQuoteAmount('0.0000'), '0');
  });

  test('uses the same stepped font sizes for long swap amounts', () {
    expect(swapAmountFontSize('12345678'), 27);
    expect(swapAmountFontSize('123456789'), 23);
    expect(swapAmountFontSize('1234567890123'), 19);
    expect(swapAmountFontSize('12345678901234567'), 16);
  });

  test('calculates quote rates without floating-point precision loss', () {
    expect(
      swapQuoteRate(
        sellAmount: '2000000000000000000',
        sellDecimals: 18,
        buyAmount: '357573152054',
        buyDecimals: 8,
      ),
      '1787.86576027',
    );
  });

  test('formats the swap input USD value like the assets screen', () {
    expect(formatSwapUsdValue(4981.94), '\$4981.94');
    expect(formatSwapUsdValue(0), '\$0.00');
  });

  testWidgets('shows the swap layout and Sepolia limitation on testnet', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          appConfigProvider.overrideWithValue(
            AppConfig(
              environment: AppEnvironment.development,
              apiBaseUri: Uri.parse('https://example.invalid'),
              network: 'testnet',
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SwapScreen())),
      ),
    );

    expect(find.text('兑换'), findsOneWidget);
    expect(find.text('ETH'), findsWidgets);
    expect(find.text('--'), findsOneWidget);
    expect(find.byKey(const Key('swap-testnet-notice')), findsOneWidget);
    expect(find.byKey(const Key('swap-direction-button')), findsOneWidget);
    expect(find.byKey(const Key('swap-submit-button')), findsOneWidget);
    expect(find.text('测试网暂不支持兑换'), findsOneWidget);

    final action = tester.widget<WalletBottomAction>(
      find.byKey(const Key('swap-submit-button')),
    );
    expect(action.onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('swap-sell-amount')),
      '1234567890123',
    );
    await tester.pump();

    final amountField = tester.widget<TextField>(
      find.byKey(const Key('swap-sell-amount')),
    );
    expect(amountField.style?.fontSize, 19);
  });

  testWidgets('shows all network tokens only for the swap destination', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          appConfigProvider.overrideWithValue(
            AppConfig(
              environment: AppEnvironment.development,
              apiBaseUri: Uri.parse('https://example.invalid'),
              network: 'testnet',
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SwapScreen())),
      ),
    );

    await tester.tap(find.byKey(const Key('swap-sell-asset-selector')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ListTile), findsNothing);
    expect(find.text('暂无可用于兑换的代币，请先转入资产'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
    await tester.pump(const Duration(milliseconds: 500));

    final search = find.byKey(const Key('swap-token-search'));
    expect(search, findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(2));

    await tester.enterText(search, 'tH');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('ETH'), findsWidgets);

    await tester.enterText(search, 'not-a-token');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ListTile), findsNothing);
    expect(find.byKey(const Key('swap-token-no-results')), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(search, findsNothing);

    await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ListTile), findsNWidgets(2));
  });

  testWidgets('uses cross-chain quotes after selecting a destination network', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await WalletRepository(holder.database).save(
        WalletRecord(
          id: 'cross-chain-wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public-key',
          createdAt: DateTime(2026),
          isCurrent: true,
        ),
      );
      await CacheRepository(holder.database)
          .put('wallet_balance_summary:cross-chain-wallet:mainnet', {
            'balances': [
              {
                'chainId': '1',
                'chainCode': 'ETH',
                'network': 'mainnet',
                'address': '0x2222222222222222222222222222222222222222',
                'assetType': 'NATIVE',
                'symbol': 'ETH',
                'balance': '2',
                'decimals': 18,
              },
              {
                'chainId': '1',
                'chainCode': 'ETH',
                'network': 'mainnet',
                'address': '0x2222222222222222222222222222222222222222',
                'assetType': 'TOKEN',
                'symbol': 'USDC',
                'contractAddress': '0x9999999999999999999999999999999999999999',
                'balance': '5',
                'decimals': 6,
              },
              {
                'chainId': '56',
                'chainCode': 'BSC',
                'network': 'mainnet',
                'address': '0x2222222222222222222222222222222222222222',
                'assetType': 'NATIVE',
                'symbol': 'BNB',
                'balance': '1',
                'decimals': 18,
              },
              {
                'chainId': '42161',
                'chainCode': 'EVM:42161',
                'network': 'mainnet',
                'address': '0x2222222222222222222222222222222222222222',
                'assetType': 'NATIVE',
                'symbol': 'ETH',
                'balance': '2',
                'decimals': 18,
              },
            ],
          });
      await CacheRepository(holder.database).put('network_catalog:v2', [
        {
          'code': 'EVM',
          'chainId': '196',
          'name': 'X Layer',
          'coinSymbol': 'OKB',
          'isEvm': true,
          'visible': true,
        },
        {
          'code': 'EVM',
          'chainId': '1',
          'name': 'Ethereum',
          'coinSymbol': 'ETH',
          'isEvm': true,
          'visible': true,
        },
        {
          'code': 'EVM',
          'chainId': '56',
          'name': 'BNB Chain',
          'coinSymbol': 'BNB',
          'isEvm': true,
          'visible': true,
        },
        {
          'code': 'EVM',
          'chainId': '137',
          'name': 'Polygon',
          'coinSymbol': 'POL',
          'isEvm': true,
          'visible': true,
        },
        {
          'code': 'EVM',
          'chainId': '42161',
          'name': 'Arbitrum One',
          'coinSymbol': 'ETH',
          'isEvm': true,
          'visible': true,
        },
        {
          'code': 'TRON',
          'chainId': 'TRON',
          'name': 'Tron',
          'coinSymbol': 'TRX',
          'isEvm': false,
          'visible': true,
        },
      ]);
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    await _selectToken(tester, const Key('swap-sell-asset-selector'), 'USDC');
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1.0');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceCalls.last.sellToken, _usdc.address);
    client.priceRequests.last.complete({'buyAmount': '1000000'});
    await tester.pump();
    await _selectToken(tester, const Key('swap-sell-asset-selector'), 'ETH');
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
    await tester.pump();
    client.priceRequests.clear();
    client.priceCalls.clear();

    await tester.tap(find.byKey(const Key('swap-sell-chain-selector')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('swap-network-search')), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(4));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('swap-buy-chain-selector')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('swap-network-search')), findsOneWidget);
    for (final networkName in ['Polygon', 'Arbitrum One', 'X Layer', 'Tron']) {
      await tester.enterText(
        find.byKey(const Key('swap-network-search')),
        networkName,
      );
      await tester.pump();
      expect(find.byType(ListTile), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text(networkName),
        ),
        findsOneWidget,
      );
    }
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await _selectNetwork(
      tester,
      const Key('swap-buy-chain-selector'),
      'BNB Chain',
    );
    await tester.pump();
    expect(client.requests.map((request) => request.chainId), [
      'ethereum',
      'BSC',
    ]);
    client.requests.last.result.complete([
      const SwapCatalogToken(
        chainId: 'BSC',
        coinId: 3,
        name: 'USD Coin',
        symbol: 'USDC',
        address: '0x3333333333333333333333333333333333333333',
        decimals: 18,
        nativeAsset: false,
      ),
    ]);
    await tester.pump();

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, isEmpty);
    expect(client.crossChainPriceRequests, hasLength(1));
    client.crossChainPriceRequests.single.complete({
      'liquidityAvailable': true,
      'quotes': [
        {
          'buyAmount': '995000000000000000',
          'estimatedTimeSeconds': 12,
          'steps': [
            {'type': 'bridge', 'provider': 'relay'},
          ],
          'fees': {
            'zeroExFee': {'amount': '1500000000000000'},
          },
          'gasCosts': {'totalNetworkFee': '100000000000000'},
        },
      ],
    });
    await tester.pumpAndSettle();

    expect(find.text('≈ 0.995'), findsOneWidget);
    expect(find.text('relay'), findsOneWidget);
    expect(find.text('12 s'), findsOneWidget);

    await _selectNetwork(
      tester,
      const Key('swap-buy-chain-selector'),
      'Polygon',
    );
    await tester.pump();
    expect(client.requests.map((request) => request.chainId), [
      'ethereum',
      'BSC',
      '137',
    ]);
    client.requests.last.result.complete([_usdc]);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('swap-quote-status')), findsOneWidget);
    expect(find.text('暂未找到从 Ethereum 到 Polygon 的跨链路线。'), findsOneWidget);
    expect(client.crossChainPriceRequests, hasLength(1));

    await _selectNetwork(
      tester,
      const Key('swap-buy-chain-selector'),
      'Arbitrum One',
    );
    await tester.pump();
    expect(client.requests.map((request) => request.chainId), [
      'ethereum',
      'BSC',
      '137',
      '42161',
    ]);
    client.requests.last.result.complete([
      const SwapCatalogToken(
        chainId: '42161',
        coinId: 4,
        name: 'USD Coin',
        symbol: 'USDC',
        address: '0x4444444444444444444444444444444444444444',
        decimals: 6,
        nativeAsset: false,
      ),
    ]);
    await tester.pump();
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1.0');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.crossChainPriceRequests, hasLength(2));
    client.crossChainPriceRequests.last.complete({
      'liquidityAvailable': true,
      'quotes': [
        {'buyAmount': '1000000'},
      ],
    });
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
    await tester.pump();
    await tester.tap(find.byKey(const Key('swap-buy-asset-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USDC').last);
    await tester.pumpAndSettle();
    expect(client.crossChainPriceRequests, hasLength(2));
    expect(find.byKey(const Key('swap-quote-status')), findsNothing);

    await _selectNetwork(
      tester,
      const Key('swap-sell-chain-selector'),
      'Arbitrum One',
    );
    await tester.pump();
    expect(client.requests.last.chainId, '42161');
    client.requests.last.result.complete([
      const SwapCatalogToken(
        chainId: '42161',
        coinId: 4,
        name: 'USD Coin',
        symbol: 'USDC',
        address: '0x4444444444444444444444444444444444444444',
        decimals: 6,
        nativeAsset: false,
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1.0');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.priceRequests, hasLength(1));
    client.priceRequests.single.complete({'buyAmount': '1000000'});
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('swap-quote-status')), findsNothing);
  });

  testWidgets('keeps ETH and BNB when network rows use native chain codes', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await CacheRepository(holder.database).put('network_catalog:v2', [
        {
          'code': 'ETHEREUM',
          'name': 'Ethereum',
          'coinSymbol': 'ETH',
          'isEvm': false,
          'visible': true,
        },
        {
          'code': 'BSC',
          'name': 'BNB Chain',
          'coinSymbol': 'BNB',
          'isEvm': false,
          'visible': true,
        },
      ]);
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    for (final key in [
      const Key('swap-sell-chain-selector'),
      const Key('swap-buy-chain-selector'),
    ]) {
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('swap-network-search')),
        'Ethereum',
      );
      await tester.pump();
      expect(find.byType(ListTile), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('swap-network-search')),
        'BNB Chain',
      );
      await tester.pump();
      expect(find.byType(ListTile), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Bitcoin and Stellar same-chain swaps remain unsupported', (
    tester,
  ) async {
    sqfliteFfiInit();
    final database = await tester.runAsync(() async {
      final holder = await WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      await WalletRepository(holder.database).save(
        WalletRecord(
          id: 'non-evm-swap-wallet',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public-key',
          createdAt: DateTime(2026),
          isCurrent: true,
        ),
      );
      await CacheRepository(holder.database)
          .put('wallet_balance_summary:non-evm-swap-wallet:mainnet', {
            'balances': [
              _balanceJson(
                chainId: 'TRON',
                chainCode: 'TRON',
                address: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
                symbol: 'USDT',
                contractAddress: 'TXLAQ63Xg1NAzckPwKHvzw7CSEmLMEqcdj',
                decimals: 6,
              ),
              _balanceJson(
                chainId: 'SOLANA',
                chainCode: 'SOL',
                address: '7D4mN6LwQKc9qLJbDUfMc9p4VtNRo1nXk2oR5h8n9QeA',
                symbol: 'USDT',
                contractAddress: 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkYcrGvXr5KckQFD',
                decimals: 6,
              ),
              _balanceJson(
                chainId: 'bitcoin',
                chainCode: 'BTC',
                address: 'bc1qswapwalletaddress0000000000000000000000',
                symbol: 'BTC',
                assetType: 'NATIVE',
                decimals: 8,
              ),
              _balanceJson(
                chainId: 'STELLAR',
                chainCode: 'XLM',
                address: 'GASWAPWALLETADDRESS000000000000000000000000000000000',
                symbol: 'XLM',
                assetType: 'NATIVE',
                decimals: 7,
              ),
            ],
          });
      await CacheRepository(holder.database).put('network_catalog:v2', [
        _networkJson(
          code: 'EVM',
          chainId: '1',
          name: 'Ethereum',
          coinSymbol: 'ETH',
          isEvm: true,
        ),
        _networkJson(
          code: 'TRON',
          chainId: 'TRON',
          name: 'Tron',
          coinSymbol: 'TRX',
        ),
        _networkJson(
          code: 'SOL',
          chainId: 'SOLANA',
          name: 'Solana',
          coinSymbol: 'SOL',
        ),
        _networkJson(
          code: 'BTC',
          chainId: 'bitcoin',
          name: 'Bitcoin',
          coinSymbol: 'BTC',
        ),
        _networkJson(
          code: 'XLM',
          chainId: 'STELLAR',
          name: 'Stellar',
          coinSymbol: 'XLM',
        ),
      ]);
      return holder;
    });
    addTearDown(() => database!.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    for (final chainName in ['Bitcoin', 'Stellar']) {
      await _selectNetwork(
        tester,
        const Key('swap-sell-chain-selector'),
        chainName,
      );
      await tester.pump();
      if (!client.requests.last.result.isCompleted) {
        client.requests.last.result.complete(_nonEvmTokens(chainName));
      }
      await tester.pump();
      await _selectNetwork(
        tester,
        const Key('swap-buy-chain-selector'),
        chainName,
      );
      await tester.pump();
      if (!client.requests.last.result.isCompleted) {
        client.requests.last.result.complete(_nonEvmTokens(chainName));
      }
      await tester.pump();

      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
      await tester.pump(const Duration(milliseconds: 450));

      expect(client.priceRequests, isEmpty);
      expect(client.crossChainPriceRequests, isEmpty);
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
      await tester.pump();
    }
  });

  testWidgets('Tron same-chain swaps request an OKX quote on chain 195', (
    tester,
  ) async {
    final database = await _openNonEvmSwapDatabase(tester);
    addTearDown(() => database.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    await _selectNetwork(tester, const Key('swap-sell-chain-selector'), 'Tron');
    await tester.pump();
    client.requests.last.result.complete(const [
      _tronNative,
      ..._tronTokens,
      _tronJstCatalog,
      _tronHtCatalog,
      _tronUsdtCatalog,
    ]);
    await tester.pump();
    await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Tron');
    await tester.pump();
    client.requests.last.result.complete(const [
      _tronNative,
      ..._tronTokens,
      _tronJstCatalog,
      _tronHtCatalog,
      _tronUsdtCatalog,
    ]);
    await tester.pump();

    await _selectToken(tester, const Key('swap-sell-asset-selector'), 'USDT');
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'HT');
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));

    expect(client.priceCalls, hasLength(1));
    expect(client.priceCalls.single.chainId, 195);
    expect(client.priceCalls.single.sellToken, startsWith('T'));
    expect(client.priceCalls.single.buyToken, startsWith('T'));
    expect(client.crossChainPriceRequests, isEmpty);

    client.priceRequests.single.complete({
      'provider': 'okx',
      'liquidityAvailable': true,
      'buyAmount': '3000000000000000000',
    });
    await tester.pumpAndSettle();

    expect(find.text('OKX 聚合报价'), findsOneWidget);
    expect(find.textContaining('单链兑换报价'), findsNothing);
    expect(
      tester
          .widget<WalletBottomAction>(
            find.byKey(const Key('swap-submit-button')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('Solana same-chain swaps use the 0x Solana price endpoint', (
    tester,
  ) async {
    final database = await _openNonEvmSwapDatabase(tester);
    addTearDown(() => database.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    await _selectNetwork(
      tester,
      const Key('swap-sell-chain-selector'),
      'Solana',
    );
    await tester.pump();
    client.requests.last.result.complete(_nonEvmTokens('Solana'));
    await tester.pump();
    await _selectNetwork(
      tester,
      const Key('swap-buy-chain-selector'),
      'Solana',
    );
    await tester.pump();

    if (!client.requests.last.result.isCompleted) {
      client.requests.last.result.complete(_nonEvmTokens('Solana'));
    }
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('swap-sell-asset-selector')),
        matching: find.text('SOL'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('swap-buy-asset-selector')),
        matching: find.text('SOL'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('swap-refresh-button')));
    await tester.pump();
    client.requests.last.result.complete(_nonEvmTokens('Solana'));
    await tester.pumpAndSettle();
    for (final side in ['sell', 'buy']) {
      expect(
        find.descendant(
          of: find.byKey(Key('swap-$side-asset-selector')),
          matching: find.text('SOL'),
        ),
        findsOneWidget,
      );
    }
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'WIF');
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.solanaPriceRequests, hasLength(1));
    expect(client.priceRequests, isEmpty);
    expect(client.crossChainPriceRequests, isEmpty);

    client.solanaPriceRequests.single.complete({
      'buyAmount': '2500000',
      'route_plan': [
        {'dex_label': 'Raydium'},
      ],
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '≈ 2.5',
    );
    expect(find.text('Raydium'), findsOneWidget);
    expect(find.textContaining('跨链路线'), findsNothing);
    expect(
      client.solanaPriceTokens.single.sell,
      'So11111111111111111111111111111111111111111',
    );
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
    await _selectToken(tester, const Key('swap-sell-asset-selector'), 'USDT');
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'SOL');
    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));
    expect(
      client.solanaPriceTokens.last.buy,
      'So11111111111111111111111111111111111111111',
    );
    client.solanaPriceRequests.last.complete({
      'buyAmount': '1000000000',
      'route_plan': [
        {'dex_label': 'Raydium'},
      ],
    });
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cross-chain quotes use non-EVM destination addresses', (
    tester,
  ) async {
    final database = await _openNonEvmSwapDatabase(tester);
    addTearDown(() => database.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    for (final caseData in [
      (
        network: 'Tron',
        address: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
        chainId: '999999999993',
      ),
      (
        network: 'Solana',
        address: '7D4mN6LwQKc9qLJbDUfMc9p4VtNRo1nXk2oR5h8n9QeA',
        chainId: '999999999991',
      ),
    ]) {
      await _selectNetwork(
        tester,
        const Key('swap-buy-chain-selector'),
        caseData.network,
      );
      await tester.pump();
      if (!client.requests.last.result.isCompleted) {
        client.requests.last.result.complete(
          caseData.network == 'Tron'
              ? const [_tronNative, ..._tronTokens]
              : _nonEvmTokens(caseData.network),
        );
      }
      await tester.pump();
      if (caseData.network == 'Tron') {
        await _selectToken(tester, const Key('swap-buy-asset-selector'), 'TRX');
      }

      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        client.crossChainPriceCalls.last.destinationChainId,
        caseData.chainId,
      );
      expect(
        client.crossChainPriceCalls.last.destinationAddress,
        caseData.address,
      );
      if (caseData.network == 'Tron') {
        expect(
          client.crossChainPriceCalls.last.buyToken,
          'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb',
        );
      }
      if (caseData.network == 'Solana') {
        expect(
          client.crossChainPriceCalls.last.buyToken,
          'So11111111111111111111111111111111111111111',
        );
      }
      client.crossChainPriceRequests.last.complete({
        'liquidityAvailable': true,
        'quotes': [
          {'buyAmount': '1000000'},
        ],
      });
      await tester.pump();
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
      await tester.pump();
    }
  });

  testWidgets('rejects cross-chain quotes far below market value', (
    tester,
  ) async {
    final database = await _openNonEvmSwapDatabase(tester);
    addTearDown(() => database.close());
    final client = _ControlledSwapClient();
    final container = await _pumpMainnetSwap(
      tester,
      client,
      database: database,
    );
    container.read(marketQuotesProvider.notifier).apply({
      'eth': {'usd': 1.0},
      'trx': {'usd': 0.33},
    }, true);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Tron');
    await tester.pump();
    client.requests.last.result.complete(const [_tronNative, ..._tronTokens]);
    await tester.pump();
    await _selectToken(tester, const Key('swap-buy-asset-selector'), 'TRX');

    await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
    await tester.pump(const Duration(milliseconds: 450));
    expect(client.crossChainPriceRequests, hasLength(1));
    client.crossChainPriceRequests.single.complete({
      'liquidityAvailable': true,
      'quotes': [
        {'buyAmount': '61520'},
      ],
    });
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('swap-buy-amount'))).data,
      '0.0',
    );
    expect(find.textContaining('净到账价值明显低于市场价'), findsOneWidget);
  });

  testWidgets('Tron cross-chain quotes use backend catalog token addresses', (
    tester,
  ) async {
    final database = await _openNonEvmSwapDatabase(tester);
    addTearDown(() => database.close());
    final client = _ControlledSwapClient();
    await _pumpMainnetSwap(tester, client, database: database);
    client.requests.single.result.complete([_usdc]);
    await tester.pump();

    await _selectNetwork(tester, const Key('swap-buy-chain-selector'), 'Tron');
    await tester.pump();
    client.requests.last.result.complete(const [
      _tronJstCatalog,
      _tronHtCatalog,
      _tronUsdtCatalog,
    ]);
    await tester.pump();

    for (final caseData in const [
      (symbol: 'JST', address: 'TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9'),
      (symbol: 'HT', address: 'TDyvndWuvX5xTBwHPYJi7J3Yq8pq8yh62h'),
      (symbol: 'USDT', address: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t'),
    ]) {
      await _selectToken(
        tester,
        const Key('swap-buy-asset-selector'),
        caseData.symbol,
      );
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '1');
      await tester.pump(const Duration(milliseconds: 450));

      expect(client.crossChainPriceCalls.last.buyToken, caseData.address);
      client.crossChainPriceRequests.last.complete({
        'liquidityAvailable': true,
        'quotes': [
          {'buyAmount': '1000000'},
        ],
      });
      await tester.pump();
      await tester.enterText(find.byKey(const Key('swap-sell-amount')), '');
      await tester.pump();
    }
  });
}

const _usdc = SwapCatalogToken(
  chainId: 'ethereum',
  coinId: 2,
  name: 'USD Coin',
  symbol: 'USDC',
  address: '0x1111111111111111111111111111111111111111',
  decimals: 6,
  nativeAsset: false,
);

Map<String, Object?> _balanceJson({
  required String chainId,
  required String chainCode,
  required String address,
  required String symbol,
  required int decimals,
  String assetType = 'TOKEN',
  String balance = '30',
  String? contractAddress,
}) => {
  'chainId': chainId,
  'chainCode': chainCode,
  'network': 'mainnet',
  'address': address,
  'assetType': assetType,
  'symbol': symbol,
  'balance': balance,
  'decimals': decimals,
  ...contractAddress == null
      ? const <String, Object?>{}
      : {'contractAddress': contractAddress},
};

Map<String, Object?> _networkJson({
  required String code,
  required String chainId,
  required String name,
  required String coinSymbol,
  bool isEvm = false,
}) => {
  'code': code,
  'chainId': chainId,
  'name': name,
  'coinSymbol': coinSymbol,
  'coinDecimal': isEvm ? 18 : 9,
  'isEvm': isEvm,
  'visible': true,
};

List<SwapCatalogToken> _nonEvmTokens(String chainName) => switch (chainName) {
  'Tron' => _tronTokens,
  'Solana' => const [
    SwapCatalogToken(
      chainId: 'SOLANA',
      coinId: 11,
      name: 'dogwifhat',
      symbol: 'WIF',
      address: 'EKpQGSJtjMFqKZ9KQanSqYXRcF8fBopzL4AJS6Q1Qan',
      decimals: 6,
      nativeAsset: false,
    ),
  ],
  'Bitcoin' => const [],
  'Stellar' => const [],
  _ => const [],
};

const _tronNative = SwapCatalogToken(
  chainId: 'TRON',
  coinId: 9,
  name: 'TRON',
  symbol: 'TRX',
  address: '',
  decimals: 6,
  nativeAsset: true,
);

const _tronTokens = [
  SwapCatalogToken(
    chainId: 'TRON',
    coinId: 10,
    name: 'Molecular Future',
    symbol: 'MOF',
    address: 'TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf',
    decimals: 6,
    nativeAsset: false,
  ),
];

const _tronJstCatalog = SwapCatalogToken(
  chainId: 'TRON',
  coinId: 11,
  name: 'JUST GOV v1.0',
  symbol: 'JST',
  address: 'TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9',
  decimals: 18,
  nativeAsset: false,
);

const _tronHtCatalog = SwapCatalogToken(
  chainId: 'TRON',
  coinId: 12,
  name: 'HuobiToken',
  symbol: 'HT',
  address: 'TDyvndWuvX5xTBwHPYJi7J3Yq8pq8yh62h',
  decimals: 18,
  nativeAsset: false,
);

const _tronUsdtCatalog = SwapCatalogToken(
  chainId: 'TRON',
  coinId: 13,
  name: 'Tether',
  symbol: 'USDT',
  address: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
  decimals: 6,
  nativeAsset: false,
);

Future<WalletDatabase> _openNonEvmSwapDatabase(WidgetTester tester) async {
  sqfliteFfiInit();
  final holder = await tester.runAsync(() async {
    final holder = await WalletDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    await WalletRepository(holder.database).save(
      WalletRecord(
        id: 'non-evm-swap-wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: 'public-key',
        createdAt: DateTime(2026),
        isCurrent: true,
      ),
    );
    await CacheRepository(holder.database)
        .put('wallet_balance_summary:non-evm-swap-wallet:mainnet', {
          'balances': [
            _balanceJson(
              chainId: '1',
              chainCode: 'ETH',
              address: '0x2222222222222222222222222222222222222222',
              symbol: 'ETH',
              assetType: 'NATIVE',
              decimals: 18,
            ),
            _balanceJson(
              chainId: 'TRON',
              chainCode: 'TRON',
              address: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
              symbol: 'USDT',
              contractAddress: 'TXLAQ63Xg1NAzckPwKHvzw7CSEmLMEqcdj',
              decimals: 6,
            ),
            _balanceJson(
              chainId: 'TRON',
              chainCode: 'TRON',
              address: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
              symbol: 'JST',
              contractAddress: 'TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf',
              decimals: 18,
            ),
            _balanceJson(
              chainId: 'TRON',
              chainCode: 'TRON',
              address: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
              symbol: 'HT',
              contractAddress: 'TDyvndWuxX5xTBwHPYJi7J3Yq8pg8yh62h',
              decimals: 18,
            ),
            _balanceJson(
              chainId: 'SOLANA',
              chainCode: 'SOL',
              address: '7D4mN6LwQKc9qLJbDUfMc9p4VtNRo1nXk2oR5h8n9QeA',
              symbol: 'USDT',
              contractAddress: 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkYcrGvXr5KckQFD',
              decimals: 6,
            ),
            _balanceJson(
              chainId: 'bitcoin',
              chainCode: 'BTC',
              address: 'bc1qswapwalletaddress0000000000000000000000',
              symbol: 'BTC',
              assetType: 'NATIVE',
              decimals: 8,
            ),
            _balanceJson(
              chainId: 'STELLAR',
              chainCode: 'XLM',
              address: 'GASWAPWALLETADDRESS000000000000000000000000000000000',
              symbol: 'XLM',
              assetType: 'NATIVE',
              decimals: 7,
            ),
          ],
        });
    await CacheRepository(holder.database).put('network_catalog:v2', [
      _networkJson(
        code: 'EVM',
        chainId: '1',
        name: 'Ethereum',
        coinSymbol: 'ETH',
        isEvm: true,
      ),
      _networkJson(
        code: 'TRON',
        chainId: 'TRON',
        name: 'Tron',
        coinSymbol: 'TRX',
      ),
      _networkJson(
        code: 'SOL',
        chainId: 'SOLANA',
        name: 'Solana',
        coinSymbol: 'SOL',
      ),
      _networkJson(
        code: 'BTC',
        chainId: 'bitcoin',
        name: 'Bitcoin',
        coinSymbol: 'BTC',
      ),
      _networkJson(
        code: 'XLM',
        chainId: 'STELLAR',
        name: 'Stellar',
        coinSymbol: 'XLM',
      ),
    ]);
    return holder;
  });
  return holder!;
}

Future<ProviderContainer> _pumpMainnetSwap(
  WidgetTester tester,
  _ControlledSwapClient client, {
  WalletDatabase? database,
  NavigatorObserver? observer,
  bool pendingSwap = false,
}) async {
  final pendingDatabase = Completer<WalletDatabase>();
  final container = ProviderContainer(
    overrides: [
      if (pendingSwap) pendingSwapsProvider.overrideWith(_ExistingSwap.new),
      appThemeProvider.overrideWith(_SwapTestThemeController.new),
      walletDatabaseProvider.overrideWith(
        (ref) =>
            database == null ? pendingDatabase.future : Future.value(database),
      ),
      zeroXSwapClientProvider.overrideWithValue(client),
      appConfigProvider.overrideWithValue(
        AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: Uri.parse('https://example.invalid'),
          network: 'mainnet',
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorObservers: [?observer],
        home: const Scaffold(body: SwapScreen()),
      ),
    ),
  );
  await tester.pump();
  return container;
}

class _SwapRouteObserver extends NavigatorObserver {
  Route<dynamic>? lastRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    lastRoute = route;
  }
}

Future<void> _selectNetwork(
  WidgetTester tester,
  Key selectorKey,
  String networkName,
) async {
  await tester.tap(find.byKey(selectorKey));
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('swap-network-search')),
    networkName,
  );
  await tester.pump();
  final option = find.byType(ListTile).first;
  tester.widget<ListTile>(option).onTap!();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _selectToken(
  WidgetTester tester,
  Key selectorKey,
  String symbol,
) async {
  await tester.tap(find.byKey(selectorKey));
  await tester.pump();
  await tester.enterText(find.byKey(const Key('swap-token-search')), symbol);
  await tester.pump();
  final option = find.byType(ListTile).first;
  tester.widget<ListTile>(option).onTap!();
  await tester.pump(const Duration(milliseconds: 300));
}

class _ControlledSwapClient extends ZeroXSwapClient {
  _ControlledSwapClient()
    : super(baseUri: Uri.parse('https://example.invalid'));

  final maximumRequests = <Completer<Map<String, Object?>>>[];
  @override
  Future<Map<String, Object?>> maximumNativeSwap({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
    String provider = 'auto',
  }) {
    final result = Completer<Map<String, Object?>>();
    maximumRequests.add(result);
    return result.future;
  }

  final requests =
      <({String chainId, Completer<List<SwapCatalogToken>> result})>[];
  final priceRequests = <Completer<Map<String, Object?>>>[];
  final priceCalls =
      <
        ({
          int chainId,
          String sellToken,
          String buyToken,
          String sellAmount,
          String taker,
        })
      >[];
  final solanaPriceRequests = <Completer<Map<String, Object?>>>[];
  final solanaPriceTokens = <({String sell, String buy})>[];
  final crossChainPriceRequests = <Completer<Map<String, Object?>>>[];
  final crossChainPriceCalls =
      <
        ({
          String originChainId,
          String destinationChainId,
          String sellToken,
          String buyToken,
          String sellAmount,
          String originAddress,
          String destinationAddress,
        })
      >[];
  List<ZeroXCrossChainNetwork> crossChainNetworks = const [];

  @override
  Future<ZeroXCrossChainSources> crossChainSources() async =>
      ZeroXCrossChainSources(
        enabledChainIds: {'1', '56', '137', '42161', '999999999993'},
        pairs: {
          ZeroXCrossChainPair(originChainId: '1', destinationChainId: '56'),
          ZeroXCrossChainPair(originChainId: '56', destinationChainId: '1'),
          ZeroXCrossChainPair(originChainId: '1', destinationChainId: '42161'),
          ZeroXCrossChainPair(
            originChainId: '1',
            destinationChainId: '999999999993',
          ),
          ZeroXCrossChainPair(
            originChainId: '1',
            destinationChainId: '999999999991',
          ),
          ZeroXCrossChainPair(
            originChainId: '999999999993',
            destinationChainId: '42161',
          ),
        },
        chains: crossChainNetworks,
      );

  @override
  Future<Map<String, Object?>> crossChainPrice({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
  }) {
    final result = Completer<Map<String, Object?>>();
    crossChainPriceRequests.add(result);
    crossChainPriceCalls.add((
      originChainId: originChainId,
      destinationChainId: destinationChainId,
      sellToken: sellToken,
      buyToken: buyToken,
      sellAmount: sellAmount,
      originAddress: originAddress,
      destinationAddress: destinationAddress,
    ));
    return result.future;
  }

  @override
  Future<Map<String, Object?>> price({
    required int chainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
  }) {
    final result = Completer<Map<String, Object?>>();
    priceRequests.add(result);
    priceCalls.add((
      chainId: chainId,
      sellToken: sellToken,
      buyToken: buyToken,
      sellAmount: sellAmount,
      taker: taker,
    ));
    return result.future;
  }

  @override
  Future<Map<String, Object?>> solanaPrice({
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
  }) {
    final result = Completer<Map<String, Object?>>();
    solanaPriceRequests.add(result);
    solanaPriceTokens.add((sell: sellToken, buy: buyToken));
    return result.future;
  }

  @override
  Future<List<SwapCatalogToken>> catalogTokens({required String chainId}) {
    final result = Completer<List<SwapCatalogToken>>();
    requests.add((chainId: chainId, result: result));
    return result.future;
  }
}

class _NativeCatalogSwapClient extends _ControlledSwapClient {
  final solanaCatalog = Completer<List<SwapCatalogToken>>();

  @override
  Future<List<SwapCatalogToken>> crossChainTokens({required String chainId}) =>
      chainId == '999999999991' ? solanaCatalog.future : Future.value([]);
}

class _SwapTestThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
  void choose(AppThemeChoice value) => state = value;
}

class _ExistingSwap extends PendingSwapController {
  @override
  List<PendingSwap> build() => [
    PendingSwap(
      walletId: 'wallet',
      network: 'mainnet',
      chainCode: 'BSC',
      address: 'owner',
      sellContract: 'DOGE',
      sellSymbol: 'DOGE',
      buyChainCode: 'EVM:1',
      buyAddress: 'owner',
      buyContract: 'USDC',
      buySymbol: 'USDC',
      buyIcon: '',
      createdAt: 1,
      txid: 'pending-transaction',
      frozenBalances: const [],
    ),
  ];
}
