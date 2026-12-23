import 'package:qwold/features/wallet/presentation/address_risk_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final proceed in [false, true]) {
      testWidgets('risk dialog respects user choice $platform $proceed', (
        tester,
      ) async {
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await confirmAddressRisk(
                      context,
                      address: '0xrecipient',
                      risks: ['phishing_activities', 'sanctioned'],
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('0xrecipient'), findsOneWidget);
        expect(find.byType(AlertDialog), findsOneWidget);
        final buttons = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextButton),
        );
        await tester.tap(buttons.at(proceed ? 1 : 0));
        await tester.pumpAndSettle();
        expect(result, proceed);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
