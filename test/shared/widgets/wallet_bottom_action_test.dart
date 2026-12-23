import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('bottom action shares size and states on $platform', (
      tester,
    ) async {
      var presses = 0;
      Future<void> pumpAction({bool enabled = true, bool loading = false}) =>
          tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light.copyWith(platform: platform),
              home: Scaffold(
                body: Center(
                  child: WalletBottomAction(
                    label: 'Continue',
                    onPressed: enabled ? () => presses++ : null,
                    loading: loading,
                  ),
                ),
              ),
            ),
          );

      await pumpAction();
      expect(tester.getSize(find.byType(WalletBottomAction)).height, 52);
      expect(_radius(tester), BorderRadius.circular(14));
      expect(_colors(tester), [AppColors.primary, AppColors.secondary]);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(WalletBottomAction)),
      );
      await tester.pump();
      expect(_colors(tester), [
        const Color(0xFF333333),
        const Color(0xFF333333),
      ]);
      await gesture.up();
      await tester.pump();
      expect(presses, 1);

      await pumpAction(enabled: false);
      expect(_colors(tester), [
        const Color(0xFFBDBDBD),
        const Color(0xFFBDBDBD),
      ]);
      await tester.tap(find.text('Continue'));
      expect(presses, 1);

      await pumpAction(loading: true);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_colors(tester), [
        const Color(0xFFBDBDBD),
        const Color(0xFFBDBDBD),
      ]);
      await tester.tap(find.byType(WalletBottomAction));
      expect(presses, 1);
    });
  }
}

BoxDecoration _decoration(WidgetTester tester) =>
    tester
            .widget<Ink>(
              find.descendant(
                of: find.byType(WalletBottomAction),
                matching: find.byType(Ink),
              ),
            )
            .decoration
        as BoxDecoration;

BorderRadius? _radius(WidgetTester tester) =>
    _decoration(tester).borderRadius as BorderRadius?;

List<Color> _colors(WidgetTester tester) =>
    (_decoration(tester).gradient! as LinearGradient).colors;
