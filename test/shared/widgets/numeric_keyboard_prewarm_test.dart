import 'package:qwold/shared/widgets/numeric_keyboard_prewarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('prepares hidden decimal input on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(const SizedBox());
      tester.testTextInput.log.clear();
      final preparation = prewarmNumericKeyboard();
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await tester.pump();
      await preparation;
      expect(tester.testTextInput.isVisible, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
