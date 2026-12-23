import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/application/earn_withdraw_pending.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_pending_withdrawals.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_screen.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_positions_test.dart' show positionJson, snapshotJson;

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'Max preserves token precision and editing clears full-redemption mode on $platform',
      (tester) async {
        final json = snapshotJson();
        (json['positions'] as List).single['balance'] = '7.371438632433954957';
        final snapshot = EarnPositionsSnapshot.fromJson(json);
        final position = snapshot.positions.single;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnPositionsProvider.overrideWith((ref, id) async => snapshot),
              earnWithdrawPendingLoaderProvider.overrideWithValue(
                (_) async => null,
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnWithdrawScreen(walletId: 'wallet', initial: position),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('earn-withdraw-max')));
        await tester.pumpAndSettle();
        final amountField = find.byKey(const Key('earn-withdraw-amount'));
        expect(amountField, findsNothing);
        expect(find.text('≈ 7.371438'), findsOneWidget);
        expect(
          find.byKey(const Key('earn-withdraw-edit-amount')),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('earn-withdraw-received')));
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('earn-withdraw-amount')))
              .controller!
              .text,
          '7.371438632433954957',
        );
        expect(find.text('全部提取 · 包含执行时已累积的利息'), findsOneWidget);
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('≈ 7.371438'), findsOneWidget);
        expect(find.text('全部提取 · 包含执行时已累积的利息'), findsOneWidget);
        await tester.tap(find.byKey(const Key('earn-withdraw-received')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('earn-withdraw-amount')),
          '1.123456789012345678',
        );
        await tester.pumpAndSettle();
        expect(find.text('全部提取 · 包含执行时已累积的利息'), findsNothing);
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle();
        expect(find.text('≈ 1.123456'), findsOneWidget);
        await tester.tap(find.byKey(const Key('earn-withdraw-received')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(amountField).controller!.text,
          '1.123456789012345678',
          reason: 'Compact display never replaces the exact transaction amount',
        );
        FocusManager.instance.primaryFocus!.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('earn-withdraw-max')));
        await tester.pumpAndSettle();
        expect(amountField, findsNothing);
        expect(find.text('≈ 7.371438'), findsOneWidget);
        expect(find.text('全部提取 · 包含执行时已累积的利息'), findsOneWidget);
        await tester.tap(find.byKey(const Key('earn-withdraw-balance')));
        await tester.pumpAndSettle();
        expect(find.text('7.371438632433954957 USDC'), findsOneWidget);
        Navigator.of(
          tester.element(find.byKey(const Key('earn-withdraw-exact-value'))),
        ).pop();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<WalletBottomAction>(
                find.byKey(const Key('earn-withdraw-review')),
              )
              .onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'pending withdrawal remains accessible without a position on $platform',
      (tester) async {
        final position = EarnPosition.fromJson(positionJson());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnPendingWithdrawalsProvider.overrideWith(
                (ref, id) async => [
                  {
                    'position': position.toJson(),
                    'amount': '5',
                    'withdrawAll': true,
                    'txid': '0x${'ab' * 32}',
                  },
                ],
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: const Scaffold(
                body: EarnPendingWithdrawals(walletId: 'wallet'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('USDC 提取待确认'), findsOneWidget);
        expect(find.text('后台自动确认，无需等待'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
