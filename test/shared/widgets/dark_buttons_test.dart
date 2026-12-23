import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Theme extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
  void choose(AppThemeChoice choice) => state = choice;
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'standard and custom dark buttons render dark and retain tap/disabled behavior on $platform',
      (tester) async {
        var presses = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark.copyWith(platform: platform),
            home: Scaffold(
              body: Column(
                children: [
                  FilledButton(
                    onPressed: () => presses++,
                    child: const Text('Filled'),
                  ),
                  ElevatedButton(
                    onPressed: () => presses++,
                    child: const Text('Elevated'),
                  ),
                  OutlinedButton(
                    onPressed: () => presses++,
                    child: const Text('Outlined'),
                  ),
                  FilledButton(onPressed: null, child: const Text('Disabled')),
                  WalletBottomAction(
                    label: 'Bottom',
                    onPressed: () => presses++,
                  ),
                  WalletButton(
                    label: 'Legacy light',
                    variant: WalletButtonVariant.light,
                    onPressed: () => presses++,
                  ),
                  WalletPrimaryAction(
                    label: 'Primary',
                    onPressed: () => presses++,
                  ),
                ],
              ),
            ),
          ),
        );
        for (final type in [FilledButton, ElevatedButton, OutlinedButton]) {
          final button = find.byType(type).first;
          final material = tester.widget<Material>(
            find.descendant(of: button, matching: find.byType(Material)).first,
          );
          expect(material.color, DarkButtonStyle.background);
          expect(
            Theme.of(tester.element(button)).splashFactory,
            InkSparkle.splashFactory,
          );
        }
        final disabled = find.widgetWithText(FilledButton, 'Disabled');
        final material = tester.widget<Material>(
          find.descendant(of: disabled, matching: find.byType(Material)).first,
        );
        expect(material.color, DarkButtonStyle.disabledBackground);
        await tester.tap(find.text('Disabled'));
        expect(presses, 0);
        for (final label in [
          'Filled',
          'Elevated',
          'Outlined',
          'Bottom',
          'Legacy light',
          'Primary',
        ]) {
          final gesture = await tester.startGesture(
            tester.getCenter(find.text(label)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          await gesture.up();
          await tester.pumpAndSettle();
        }
        expect(presses, 6);
        final ink = tester.widget<Ink>(
          find.descendant(
            of: find.byType(WalletBottomAction),
            matching: find.byType(Ink),
          ),
        );
        expect(
          ((ink.decoration! as BoxDecoration).gradient! as LinearGradient)
              .colors,
          [DarkButtonStyle.background, DarkButtonStyle.background],
        );
        final legacy = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(WalletButton),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect(
          (legacy.decoration as BoxDecoration).color,
          DarkButtonStyle.background,
        );
        expect(
          tester.widget<Text>(find.text('Legacy light')).style!.color,
          DarkButtonStyle.foreground,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'captured dark modal switches button appearance back to light on $platform',
      (tester) async {
        final container = ProviderContainer(
          overrides: [appThemeProvider.overrideWith(_Theme.new)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.dark.copyWith(platform: platform),
              home: const CardFlowThemeScope(
                child: Scaffold(
                  body: FilledButton(onPressed: null, child: Text('Action')),
                ),
              ),
            ),
          ),
        );
        ThemeData theme() =>
            Theme.of(tester.element(find.byType(FilledButton)));
        expect(
          theme().filledButtonTheme.style!.backgroundColor!.resolve({}),
          DarkButtonStyle.background,
        );
        expect(theme().splashFactory, InkSparkle.splashFactory);
        (container.read(appThemeProvider.notifier) as _Theme).choose(
          AppThemeChoice.light,
        );
        await tester.pumpAndSettle();
        expect(
          theme().filledButtonTheme.style!.backgroundColor!.resolve({}),
          AppColors.primary,
        );
        expect(theme().splashFactory, AppTheme.light.splashFactory);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
