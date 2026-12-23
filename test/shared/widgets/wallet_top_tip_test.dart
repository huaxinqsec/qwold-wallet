import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows and dismisses the native-style success tip', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => WalletTopTip.showSuccess(context, '地址已复制'),
            child: const Text('show'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('show'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('wallet_top_tip')), findsOneWidget);
    expect(find.text('地址已复制'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('wallet_top_tip')), findsNothing);
  });
}
