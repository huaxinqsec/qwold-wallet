import 'package:qwold/shared/widgets/nfc_scan_visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _visual({bool reducedMotion = false, bool processing = false}) =>
    MediaQuery(
      data: MediaQueryData(disableAnimations: reducedMotion),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 272,
            height: 144,
            child: NfcScanVisual(processing: processing),
          ),
        ),
      ),
    );

void main() {
  testWidgets('scan signal repeats and remains animated during card I/O', (
    tester,
  ) async {
    await tester.pumpWidget(_visual());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 9600));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_visual(processing: true));
    await tester.pump(const Duration(milliseconds: 6400));
    expect(tester.hasRunningAnimations, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion pauses and resumes the scan signal', (
    tester,
  ) async {
    await tester.pumpWidget(_visual(reducedMotion: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(_visual());
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_visual(reducedMotion: true, processing: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
