import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('uses the dark button and submits a valid PIN', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showWalletCardPinSheet(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.text('The card is temporarily locked after 5 incorrect attempts'),
      findsOneWidget,
    );

    InkWell action() => tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('confirmPinButton')),
        matching: find.byType(InkWell),
      ),
    );
    expect(
      tester.getSize(find.byKey(const Key('confirmPinButton'))).height,
      52,
    );
    expect(action().onTap, isNull);

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    expect(action().onTap, isNotNull);
    final decoration =
        tester
                .widgetList<Ink>(
                  find.descendant(
                    of: find.byKey(const Key('confirmPinButton')),
                    matching: find.byType(Ink),
                  ),
                )
                .first
                .decoration
            as BoxDecoration;
    expect(decoration.color, const Color(0xFF1A1A1A));

    await tester.tap(find.byKey(const Key('confirmPinButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(result, '123456');
  });

  testWidgets('focuses after the sheet transition on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWalletCardPinSheet(context, newPin: true),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(find.byKey(const Key('cardPinField')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .focusNode!
            .hasFocus,
        isFalse,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('Password must contain 6 to 16 characters.'),
        findsOneWidget,
      );
      expect(
        find.text('The card is temporarily locked after 5 incorrect attempts'),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .focusNode!
            .hasFocus,
        isTrue,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
