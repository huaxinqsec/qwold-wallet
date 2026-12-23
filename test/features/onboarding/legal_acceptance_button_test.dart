import 'package:qwold/features/onboarding/presentation/widgets/legal_acceptance_button.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('uses the shared bottom action and disables interaction', (
    tester,
  ) async {
    var presses = 0;
    Future<void> pumpButton(VoidCallback? onPressed) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LegalAcceptanceButton(label: 'Accept', onPressed: onPressed),
          ),
        ),
      );
    }

    await pumpButton(null);
    expect(find.byType(WalletBottomAction), findsOneWidget);
    await tester.tap(find.text('Accept'));
    expect(presses, 0);

    await pumpButton(() => presses++);
    await tester.tap(find.text('Accept'));
    expect(presses, 1);
  });
}
