import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_management_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_positions_test.dart' show snapshotJson;

class _Quotes extends MarketQuotesController {
  @override
  Map<String, Object?> build() => {
    'usdc': {'usd': 1},
  };
}

void main() {
  test('actual interest formatting preserves dust, zero and invalid data', () {
    expect(formatEarnedAmount('0'), '0');
    expect(formatEarnedAmount('0.0000000001'), '< 0.000001');
    expect(formatEarnedAmount('10.0100000000000001'), '10.01');
    expect(formatEarnedAmount('-1'), '—');
    expect(formatEarnedAmount('NaN'), '—');
    expect(formatEarnedUsd('0.0000000001'), '< \$0.000001');
  });
  for (final status in [
    'SYNCING',
    'PARTIAL',
    'READY',
    'ERROR',
    'RETRY',
    'UNTRACKED',
  ]) {
    testWidgets(
      'summary displays truthful cumulative earnings status $status',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnManagementWalletProvider.overrideWith(
                (ref) async => 'wallet',
              ),
              earnPositionsProvider.overrideWith(
                (ref, id) async =>
                    EarnPositionsSnapshot.fromJson(snapshotJson()),
              ),
              marketQuotesProvider.overrideWith(_Quotes.new),
              earnEarningsProvider.overrideWith((ref, id) async {
                if (status == 'ERROR') throw Exception('Backend unavailable');
                return EarnEarnings.fromJson({
                  'status': status == 'RETRY' ? 'ERROR' : status,
                  'items': <Map<String, dynamic>>[],
                  if (status != 'SYNCING') 'totalUsd': '0.0000001',
                });
              }),
            ],
            child: const MaterialApp(home: EarnManagementScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final text = tester
            .widget<Text>(find.byKey(const Key('earn-management-earned')))
            .data;
        expect(
          text,
          status == 'ERROR' || status == 'RETRY'
              ? '暂未更新，向下拉动重试'
              : status == 'SYNCING'
              ? '收益更新中'
              : status == 'UNTRACKED'
              ? '暂无可核算记录'
              : '< \$0.000001',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
