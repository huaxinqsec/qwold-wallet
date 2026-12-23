import 'package:qwold/features/wallet/presentation/explore_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final width in [320.0, 360.0, 375.0, 390.0]) {
      for (final scale in [1.0, 1.15, 1.25, 1.5, 2.0]) {
        testWidgets(
          'services fit $platform width $width at text scale $scale',
          (tester) async {
            tester.view.physicalSize = Size(width, 844);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            var openedSwap = false;
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: ThemeData(platform: platform),
                  locale: const Locale('en'),
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                      disableAnimations: scale > 1,
                    ),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: ExploreScreen(onOpenSwap: () => openedSwap = true),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            for (final key in ['explore-swap-tile', 'explore-earn-tile']) {
              final size = tester.getSize(find.byKey(Key(key)));
              expect(size.height, greaterThanOrEqualTo(size.width));
            }
            final swapRect = tester.getRect(
              find.byKey(const Key('explore-swap-tile')),
            );
            final earnRect = tester.getRect(
              find.byKey(const Key('explore-earn-tile')),
            );
            if (scale <= 1.25) {
              expect(earnRect.top, swapRect.top);
              expect(earnRect.left - swapRect.right, closeTo(12, .01));
            } else {
              expect(earnRect.top, greaterThan(swapRect.bottom));
            }
            expect(tester.takeException(), isNull);
            await tester.ensureVisible(
              find.byKey(const Key('explore-swap-tile')),
            );
            await tester.tap(find.byKey(const Key('explore-swap-tile')));
            await tester.pumpAndSettle();
            expect(openedSwap, isTrue);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
