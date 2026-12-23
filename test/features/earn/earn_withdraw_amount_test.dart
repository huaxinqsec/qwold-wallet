import 'package:qwold/features/earn/presentation/earn_withdraw_amount.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('withdraw display truncates without rounding up or hiding dust', () {
    expect(compactWithdrawAmount('7.999999999999999999'), '7.999999');
    expect(withdrawAmountLabel('7.999999999999999999'), '≈ 7.999999');
    expect(withdrawAmountLabel('7.370000000000000000'), '7.37');
    expect(withdrawAmountLabel('0.0000001234'), '≈ 0.0000001');
    expect(withdrawAmountLabel('0.00000012'), '≈ 0.0000001');
    expect(withdrawAmountLabel('0.000000000000000001'), '0.000000000000000001');
    expect(withdrawAmountLabel('0'), '0');
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final entry in {
      '7.373325927512121127': '≈ 7.373325',
      '0.0000000000000000012': '≈ 0.000000000000000001',
      '12345678901234567890.123456789': '≈ 12345678901234567890.123456',
    }.entries) {
      testWidgets(
        'single line amount with exact detail $platform ${entry.key}',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(48),
                    child: EarnWithdrawAmount(
                      amount: entry.key,
                      symbol: 'USDC',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final text = tester.widget<Text>(
            find.byKey(const Key('earn-withdraw-received')),
          );
          expect(text.data, entry.value);
          expect(text.maxLines, 1);
          expect(text.softWrap, false);
          await tester.tap(find.byKey(const Key('earn-withdraw-exact-amount')));
          await tester.pumpAndSettle();
          expect(find.text('${entry.key} USDC'), findsOneWidget);
          expect(find.text('复制金额'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
