import 'package:qwold/features/wallet/presentation/reset_card_success_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows success result and handles returning to settings', (
    tester,
  ) async {
    var returned = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ResetCardSuccessScreen(onBackToSettings: () => returned = true),
        ),
      ),
    );

    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('重置成功'), findsOneWidget);
    expect(find.byKey(const Key('resetCardSuccessBackButton')), findsOneWidget);

    await tester.tap(find.byKey(const Key('resetCardSuccessBackButton')));
    expect(returned, isTrue);
  });
}
