import 'package:qwold/features/onboarding/presentation/hardware_key_visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _visual({bool disableAnimations = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: disableAnimations),
  child: const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: HardwareKeyVisual()),
  ),
);

void main() {
  testWidgets('signals continue beyond two full animation cycles', (
    tester,
  ) async {
    await tester.pumpWidget(_visual());
    await tester.pump();
    for (var cycle = 0; cycle < 3; cycle++) {
      await tester.pump(const Duration(milliseconds: 4800));
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.binding.hasScheduledFrame, isTrue);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion stops the loop and can resume it', (
    tester,
  ) async {
    await tester.pumpWidget(_visual(disableAnimations: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(_visual());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(_visual(disableAnimations: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
