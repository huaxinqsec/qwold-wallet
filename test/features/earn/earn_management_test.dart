import 'dart:convert';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_management_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/application/earn_withdraw_pending.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_activity.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_management_screen.dart';
import 'package:qwold/features/earn/presentation/earn_screen.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_screen.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_positions_test.dart' show owner, receipt, snapshotJson, quotes;

final snapshot = EarnPositionsSnapshot.fromJson(snapshotJson());
final asset = snapshot.positions.single.asset;
final catalog = EarnCatalog(
  networks: const [EarnNetwork(id: 56, name: 'BNB Chain')],
  assets: [asset],
  updatedAt: DateTime.now(),
);
TransactionRecord transfer({
  bool mint = false,
  Map<String, Object?> changes = const {},
}) => TransactionRecord.fromJson({
  'id': mint ? 'receipt' : 'supply',
  'chain': 'BSC',
  'network': 'mainnet',
  'walletId': 'wallet',
  'sendAddress': mint ? '0x0000000000000000000000000000000000000000' : owner,
  'toAddress': mint ? owner : receipt,
  'contractAddress': mint ? receipt : asset.address,
  'symbol': mint ? 'aBnbUSDC' : 'USDC',
  'amount': '7.371438',
  'gasFee': '0',
  'totalAmount': '7.371438',
  'sendTime': 1792733812000,
  'successed': true,
  'confirmed': true,
  'txid': '0x${'ab' * 32}',
  'direction': mint ? 1 : 0,
  ...changes,
});

class _Quotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => quotes;
}

class _NoQuotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => {};
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

void main() {
  test('withdraw previews subtract exactly without floating-point loss', () {
    expect(
      subtractEarnAmounts('7.371438632433954957', '7.371438'),
      '0.000000632433954957',
    );
    expect(
      subtractEarnAmounts('1', '0.999999999999999999'),
      '0.000000000000000001',
    );
    expect(subtractEarnAmounts('7.371438', '7.371438'), '0');
    expect(() => subtractEarnAmounts('1', '2'), throwsFormatException);
  });
  for (final missingPrice in [false, true]) {
    testWidgets(
      'partial portfolio keeps available estimates, missingPrice=$missingPrice',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final partial = snapshotJson()
          ..['failures'] = [
            {'networkId': '1'},
          ];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnWithdrawPendingLoaderProvider.overrideWithValue(
                (_) async => null,
              ),
              earnPendingWithdrawalsProvider.overrideWith(
                (ref, id) async => [],
              ),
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
              earnManagementWalletProvider.overrideWith(
                (ref) async => 'wallet',
              ),
              earnPositionsProvider.overrideWith(
                (ref, id) async => EarnPositionsSnapshot.fromJson(partial),
              ),
              marketQuotesProvider.overrideWith(
                missingPrice ? _NoQuotes.new : _Quotes.new,
              ),
            ],
            child: const MaterialApp(home: EarnManagementScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final daily = tester.widget<Text>(
          find.byKey(const Key('earn-management-daily')),
        );
        final total = tester.widget<Text>(
          find.byKey(const Key('earn-management-total')),
        );
        expect(daily.data, missingPrice ? '—' : '≈ \$0.000654');
        expect(total.data, missingPrice ? '—' : '≈ \$ 7.37');
        expect(find.byKey(const Key('earn-positions-status')), findsOneWidget);
        expect(find.textContaining('Some balances or prices'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets(
        'management to activity and withdrawal entry on $platform light=$light',
        (tester) async {
          tester.view.physicalSize = const Size(390, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                earnWithdrawPendingLoaderProvider.overrideWithValue(
                  (_) async => null,
                ),
                earnPendingWithdrawalsProvider.overrideWith(
                  (ref, id) async => [],
                ),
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
                aaveEarnRepositoryProvider.overrideWithValue(
                  AaveEarnRepository(
                    readCache: () async => jsonEncode(catalog.toJson()),
                    writeCache: (_) async {},
                    catalogLoader: () async => catalog.toJson(),
                  ),
                ),
                earnManagementWalletProvider.overrideWith(
                  (ref) async => 'wallet',
                ),
                earnPositionsProvider.overrideWith((ref, id) async => snapshot),
                marketQuotesProvider.overrideWith(_Quotes.new),
                earnActivityPageLoaderProvider.overrideWithValue((
                  id,
                  start,
                ) async {
                  expect(id, 'wallet');
                  expect(start, 0);
                  return EarnActivityPage(
                    items: [
                      EarnSupplyActivity(
                        transfer(),
                        transfer(mint: true),
                        asset,
                      ),
                    ],
                    hasMore: false,
                  );
                }),
              ],
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(light ? 1.6 : 1)),
                  child: child!,
                ),
                home: const EarnScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('最高存款 APY'), findsNothing);
          await tester.tap(find.byKey(const Key('earn-management-entry')));
          await tester.pumpAndSettle();
          expect(find.byType(EarnManagementScreen), findsOneWidget);
          expect(find.text('\$ 7.37'), findsOneWidget);

          expect(
            tester
                .widget<Text>(find.byKey(const Key('earn-management-earned')))
                .data,
            '≈ \$0.00006',
          );
          await tester.scrollUntilVisible(
            find.text('USDC 存款'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('USDC 存款'), findsOneWidget);
          await tester.ensureVisible(
            find.byKey(const Key('earn-management-tab-1')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('earn-management-tab-1')));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('earn-activity-supply')),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('earn-activity-supply')),
            findsOneWidget,
          );
          expect(find.text('aBnbUSDC'), findsNothing);
          await tester.ensureVisible(
            find.byKey(const ValueKey('earn-activity-supply')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('earn-activity-supply')));
          await tester.pumpAndSettle();
          expect(find.text('链上已确认'), findsOneWidget);
          Navigator.of(tester.element(find.text('链上已确认'))).pop();
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('earn-management-tab-0')));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(
              ValueKey('earn-position-${snapshot.positions.single.id}'),
            ),
            180,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(
              ValueKey('earn-position-${snapshot.positions.single.id}'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(const Key('earn-position-withdraw')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('earn-position-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('earn-position-withdraw')));
          await tester.pumpAndSettle();
          expect(find.byType(EarnWithdrawScreen), findsOneWidget);
          await tester.tap(find.byKey(const Key('earn-withdraw-max')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('earn-withdraw-received')));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TextField>(
                  find.byKey(const Key('earn-withdraw-amount')),
                )
                .controller!
                .text,
            '7.371438',
          );
          await tester.enterText(
            find.byKey(const Key('earn-withdraw-amount')),
            '8',
          );
          await tester.pumpAndSettle();
          expect(find.text('提取金额超过当前存款余额'), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('earn-withdraw-amount')),
            '5',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.byKey(const Key('earn-withdraw-review')),
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('earn-withdraw-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<WalletBottomAction>(
                  find.byKey(const Key('earn-withdraw-review')),
                )
                .onPressed,
            isNotNull,
          );
          expect(find.text('仅供预览，尚未提交交易。'), findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
