import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/domain/earn_activity.dart';
import 'package:qwold/features/earn/presentation/earn_activity_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_management_test.dart' show transfer, asset;

EarnActivityPage page({bool coverage = false}) => EarnActivityPage(
  items: [EarnSupplyActivity(transfer(), transfer(mint: true), asset)],
  hasMore: false,
  coverageIncomplete: coverage,
);

void main() {
  test(
    'market coverage remains distinct and understands previous API field',
    () {
      for (final key in ['coverageIncomplete', 'incomplete']) {
        expect(
          EarnActivityPage.fromJson({
            'items': <Map<String, dynamic>>[],
            key: true,
          }).coverageIncomplete,
          isTrue,
        );
      }
    },
  );
  testWidgets(
    'verified withdrawal appears as incoming activity with its receiving account',
    (tester) async {
      final activity = EarnSupplyActivity.fromJson({
        'id': 'withdraw:1',
        'chain': 'EVM:56',
        'network': 'mainnet',
        'sendAddress': asset.marketAddress,
        'toAddress': "0x${'11' * 20}",
        'amount': '5',
        'contractAddress': asset.address,
        'txid': "0x${'ab' * 32}",
        'sendTime': 1792990000000,
        'confirmed': true,
        'receiptConfirmed': true,
        'receiptAddress': '',
        'action': 'withdraw',
        'asset': asset.toJson(),
      });
      expect(activity.withdrawal, true);
      expect(activity.transfer.direction, 1);
      expect(activity.confirmed, true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            earnActivityPageLoaderProvider.overrideWithValue(
              (_, _) async =>
                  EarnActivityPage(items: [activity], hasMore: false),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: EarnActivityList(walletId: 'wallet'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('提取 USDC'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('earn-activity-withdraw:1')));
      await tester.pumpAndSettle();
      expect(find.text('提取记录'), findsOneWidget);
      expect(find.text('接收账户'), findsOneWidget);
      expect(find.text("0x${'11' * 20}"), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('market coverage shows one short status without error or retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          earnActivityPageLoaderProvider.overrideWithValue(
            (_, _) async => page(coverage: true),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: EarnActivityList(walletId: 'w')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('部分市场待同步'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(find.text('更新失败'), findsNothing);
    expect(find.byKey(const ValueKey('earn-activity-supply')), findsOneWidget);
    expect(find.textContaining('已同步的链上转账识别'), findsNothing);
    expect(find.text('已显示全部已同步记录'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('real refresh failure retains records and retry recovers', (
    tester,
  ) async {
    var calls = 0;
    final container = ProviderContainer(
      overrides: [
        earnActivityPageLoaderProvider.overrideWithValue((_, _) async {
          if (++calls == 2) throw Exception('API failed');
          return page();
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: EarnActivityList(walletId: 'w')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    container.invalidate(earnActivityRefreshProvider);
    await tester.pumpAndSettle();
    expect(find.text('更新失败'), findsOneWidget);
    expect(find.byKey(const ValueKey('earn-activity-supply')), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('更新失败'), findsNothing);
    expect(find.text('链上存入与提取记录'), findsOneWidget);
    expect(find.byKey(const ValueKey('earn-activity-supply')), findsOneWidget);
    expect(calls, 3);
    expect(tester.takeException(), isNull);
  });
}
