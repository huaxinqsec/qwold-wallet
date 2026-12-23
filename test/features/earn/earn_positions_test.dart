import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_position_valuation.dart';
import 'package:qwold/features/earn/presentation/earn_position_screen.dart';
import 'package:qwold/features/earn/presentation/earn_positions_widgets.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '0x455492BE9594d774B35B9d2D7a98b0585B7efBb5';
const receipt = '0x1212121212121212121212121212121212121212';
Map<String, dynamic> positionJson() => {
  'asset': {
    'networkId': 56,
    'market': 'AaveV3BNB',
    'marketAddress': '0x6807dc923806fE8Fd134338EABCA509979a7e0cB',
    'address': '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d',
    'symbol': 'USDC',
    'name': 'USD Coin',
    'imageUrl': '',
    'apy': '0.0329',
    'paused': false,
    'frozen': false,
  },
  'owner': owner,
  'receiptAddress': receipt,
  'receiptSymbol': 'aBnbUSDC',
  'balance': '7.371438',
  'decimals': 18,
  'networkName': 'BNB Chain',
  'updatedAt': '2026-10-23T05:37:00Z',
  'blockNumber': 123,
};
Map<String, dynamic> snapshotJson({bool empty = false, bool failed = false}) =>
    {
      'positions': empty ? <Map<String, dynamic>>[] : [positionJson()],
      'verifiedReceipts': [
        {'networkId': 56, 'receiptAddress': receipt},
      ],
      'failures': failed
          ? [
              {'networkId': '56'},
            ]
          : <Map<String, dynamic>>[],
      'updatedAt': '2026-10-23T05:37:00Z',
    };
const quotes = <String, Object?>{
  'usdc': {'usd': 1.0},
};

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

void main() {
  test('verified receipts deduplicate only the exact chain and contract; pricing uses underlying', () {
    final snapshot = EarnPositionsSnapshot.fromJson(snapshotJson());
    expect(snapshot.containsReceipt(56, receipt.toUpperCase()), isTrue);
    expect(snapshot.containsReceipt(1, receipt), isFalse);
    expect(snapshot.containsReceipt(56, owner), isFalse);
    expect(
      earnPositionUsd(snapshot.positions.single, quotes),
      closeTo(7.371438, 1e-10),
    );
    expect(earnPositionUsd(snapshot.positions.single, const {}), isNull);
    final duplicate = snapshotJson()
      ..['positions'] = [positionJson(), positionJson()];
    expect(
      () => EarnPositionsSnapshot.fromJson(duplicate),
      throwsFormatException,
    );
  });
  test('partial queries preserve the affected position; a successful empty scan clears it', () {
    final previous = EarnPositionsSnapshot.fromJson(snapshotJson());
    final partial = EarnPositionsSnapshot.fromJson(
      snapshotJson(empty: true, failed: true),
    ).retainUnavailable(previous);
    expect(partial.positions.single.balance, '7.371438');
    expect(partial.partial, isTrue);
    final empty = EarnPositionsSnapshot.fromJson(snapshotJson(empty: true))
        .retainUnavailable(previous);
    expect(empty.positions, isEmpty);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets(
        'positions group opens full details on $platform light=$light at large text',
        (tester) async {
          tester.view.physicalSize = const Size(360, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final snapshot = EarnPositionsSnapshot.fromJson(snapshotJson());
          await tester.pumpWidget(
            ProviderScope(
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
                if (light) appThemeProvider.overrideWith(_Light.new),
                earnPositionsProvider.overrideWith((ref, id) async {
                  expect(id, 'wallet');
                  return snapshot;
                }),
                marketQuotesProvider.overrideWith(_Quotes.new),
              ],
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(1.6)),
                  child: child!,
                ),
                home: Scaffold(
                  body: AssetFlowTheme(
                    child: SingleChildScrollView(
                      child: EarnPositionsGroup(
                        walletId: 'wallet',
                        snapshot: AsyncData(snapshot),
                        onRefresh: () {},
                        visible: true,
                        quotes: quotes,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('理财资产'), findsOneWidget);
          expect(find.text('APY 3.29%'), findsNothing);
          final icon = tester.widget<WalletTokenIcon>(
            find.byType(WalletTokenIcon),
          );
          expect(icon.primaryAsset, 'assets/native_wallet/usdc_icon.png');
          await tester.tap(
            find.byKey(
              ValueKey('earn-position-${snapshot.positions.single.id}'),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(EarnPositionScreen), findsOneWidget);
          expect(
            find.byKey(const Key('earn-position-balance')),
            findsOneWidget,
          );
          expect(find.text('3.29%'), findsOneWidget);
          expect(find.text('0.00006 USDC'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('凭证币合约'),
            300,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('earn-position-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(find.text(receipt), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
    testWidgets(
      'refresh failure retains position and complete zero scan closes it on $platform',
      (tester) async {
        final initial = EarnPositionsSnapshot.fromJson(snapshotJson())
            .positions
            .single;
        var fail = true;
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
            earnPositionsProvider.overrideWith((ref, id) async {
              if (fail) throw StateError('offline');
              return EarnPositionsSnapshot.fromJson(snapshotJson(empty: true));
            }),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnPositionScreen(walletId: 'wallet', initial: initial),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-position-balance')))
              .data,
          '7.371438',
        );
        fail = false;
        container.invalidate(earnPositionsProvider('wallet'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-position-balance')))
              .data,
          '0',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

class _Quotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => quotes;
}
