import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_management_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_supplied_position_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_positions_test.dart' show snapshotJson, owner;

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

class _Quotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => const {};
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets(
        'confirmed supply waits for real position and isolates wallet on $platform light=$light',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final full = EarnPositionsSnapshot.fromJson(snapshotJson());
          final position = full.positions.single;
          var available = false;
          var fail = false;
          var wallet = 'wallet';
          var queries = 0;
          final container = ProviderContainer(
            overrides: [
              if (light) appThemeProvider.overrideWith(_Light.new),
              earnManagementWalletProvider.overrideWith((ref) async => wallet),
              earnPositionsProvider.overrideWith((ref, walletId) async {
                expect(walletId, 'wallet');
                queries++;
                if (fail) throw StateError('offline');
                return available
                    ? full
                    : EarnPositionsSnapshot.fromJson(snapshotJson(empty: true));
              }),
              earnEarningsProvider.overrideWith(
                (ref, walletId) async => EarnEarnings.fromJson({
                  'status': 'READY',
                  'items': <Object>[],
                  'totalUsd': '0',
                }),
              ),
              marketQuotesProvider.overrideWith(_Quotes.new),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: child!,
                ),
                home: EarnSuppliedPositionScreen(
                  walletId: 'wallet',
                  owner: owner,
                  asset: position.asset,
                  networkName: 'BSC',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('正在同步持仓'), findsOneWidget);
          expect(find.textContaining('链上已确认，正在同步持仓余额'), findsOneWidget);
          expect(find.byIcon(Icons.check_circle_outline), findsNothing);
          expect(find.byIcon(Icons.check_rounded), findsNothing);
          expect(
            find.byKey(const Key('earn-supplied-position-refresh')),
            findsNothing,
          );
          expect(find.byKey(const Key('earn-position-screen')), findsNothing);
          // A slow position index shows retry only when automatic sync ends.
          for (var i = 0; i < 21; i++) {
            await tester.pump(const Duration(seconds: 3));
            await tester.pumpAndSettle();
          }
          expect(find.text('持仓暂未同步'), findsOneWidget);
          await tester.tap(
            find.byKey(const Key('earn-supplied-position-refresh')),
          );
          await tester.pumpAndSettle();
          expect(find.text('正在同步持仓'), findsOneWidget);
          expect(
            find.byKey(const Key('earn-supplied-position-refresh')),
            findsNothing,
          );
          final queriesAfterRetry = queries;
          fail = true;
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.textContaining('持仓数据暂未同步'), findsOneWidget);
          expect(find.text('持仓暂未同步'), findsOneWidget);
          expect(
            find.byKey(const Key('earn-supplied-position-refresh')),
            findsOneWidget,
          );
          fail = false;
          available = true;
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('earn-position-screen')), findsOneWidget);
          expect(queries, queriesAfterRetry + 2);
          expect(tester.takeException(), isNull);
          wallet = 'other-wallet';
          container.invalidate(earnManagementWalletProvider);
          await tester.pumpAndSettle();
          expect(find.text('钱包已切换'), findsOneWidget);
          expect(find.byKey(const Key('earn-position-screen')), findsNothing);
          expect(queries, queriesAfterRetry + 2);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
