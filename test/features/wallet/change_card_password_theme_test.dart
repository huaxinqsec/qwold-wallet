import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/change_card_password_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('password form follows theme and retains input on $platform', (
      tester,
    ) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ChangeCardPasswordScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'old123');
      await tester.enterText(fields.at(1), 'new123');
      await tester.enterText(fields.at(2), 'new123');
      for (final choice in [
        AppThemeChoice.light,
        AppThemeChoice.dark,
        AppThemeChoice.light,
      ]) {
        await container
            .read(appThemeProvider.notifier)
            .select(choice, AppPreferences());
        await tester.pumpAndSettle();
        final light = choice == AppThemeChoice.light;
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          light ? const Color(0xFFF4F4F4) : const Color(0xFF0B0B0B),
        );
        final field = tester.widget<TextField>(fields.first);
        expect(field.controller!.text, 'old123');
        expect(field.obscureText, isTrue);
        expect(
          field.decoration!.fillColor,
          light ? Colors.white : const Color(0xFF181818),
        );
        final style = tester
            .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
              find
                  .descendant(
                    of: find.byType(ChangeCardPasswordScreen),
                    matching: find.byType(
                      AnnotatedRegion<SystemUiOverlayStyle>,
                    ),
                  )
                  .first,
            )
            .value;
        expect(
          style.statusBarIconBrightness,
          light ? Brightness.dark : Brightness.light,
        );
        expect(
          style.statusBarBrightness,
          light ? Brightness.light : Brightness.dark,
        );
      }
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Verify current password'), findsOneWidget);
      expect(find.text('Scan card and verify'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
