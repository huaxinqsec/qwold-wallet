import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/language_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('updates language theme and system bars on $platform', (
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
            home: const LanguageScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final options = find.byKey(const Key('languageOptionsCard'));
      final originalRect = tester.getRect(options);
      for (final choice in [AppThemeChoice.light, AppThemeChoice.dark]) {
        await container
            .read(appThemeProvider.notifier)
            .select(choice, AppPreferences());
        await tester.pumpAndSettle();
        final light = choice == AppThemeChoice.light;
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          light ? const Color(0xFFF4F4F4) : const Color(0xFF0B0B0B),
        );
        expect(
          (tester.widget<Container>(options).decoration as BoxDecoration).color,
          light ? Colors.white : const Color(0xFF181818),
        );
        final selected = tester.widget<Icon>(
          find.byKey(const ValueKey('selected')),
        );
        expect(
          selected.color,
          light ? const Color(0xFF000000) : const Color(0xFFF5F5F5),
        );
        final style = tester
            .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
              find
                  .descendant(
                    of: find.byType(LanguageScreen),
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
        expect(
          style.systemNavigationBarIconBrightness,
          light ? Brightness.dark : Brightness.light,
        );
        expect(tester.getRect(options), originalRect);
        expect(
          find.byKey(const ValueKey('languageOption-en')).hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('renders the native language choices and selected state', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: LanguageScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('选择语言'), findsOneWidget);
    expect(find.text('您可以随时在设置中更改语言。'), findsOneWidget);
    expect(find.text('英语'), findsNWidgets(2));
    expect(find.text('简体中文'), findsNWidgets(2));
    expect(find.text('繁体中文'), findsNWidgets(2));
    expect(find.text('安全与隐私'), findsOneWidget);
    expect(find.text('语言偏好仅保存在本地，不会被共享。'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNWidgets(2));
    expect(tester.getSize(find.byType(WalletTopBar)).height, 64);

    final infoCard = tester.getRect(find.byKey(const Key('languageInfoCard')));
    final optionsCard = tester.getRect(
      find.byKey(const Key('languageOptionsCard')),
    );
    final privacyFooter = tester.getRect(
      find.byKey(const Key('languagePrivacyFooter')),
    );
    expect(infoCard.height, lessThan(140));
    expect(optionsCard.top, greaterThan(infoCard.bottom));
    expect(optionsCard.height, inInclusiveRange(250, 270));
    expect(privacyFooter.height, lessThan(100));
    expect(
      privacyFooter.bottom,
      tester.getSize(find.byType(Scaffold)).height - 16,
    );
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('keeps language options visible on $platform', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const LanguageScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final footer = tester.getRect(
        find.byKey(const Key('languagePrivacyFooter')),
      );
      final options = tester.getRect(
        find.byKey(const Key('languageOptionsCard')),
      );
      expect(footer.height, lessThan(120));
      expect(footer.top, greaterThan(options.bottom));
      for (final code in ['en', 'zh', 'zh-TW']) {
        expect(
          find.byKey(ValueKey('languageOption-$code')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('switches language immediately and persists the user choice', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final preferences = AppPreferences();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appPreferencesProvider.overrideWithValue(preferences)],
        child: Consumer(
          builder: (context, ref, child) => MaterialApp(
            locale: ref.watch(localeControllerProvider),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const LanguageScreen(),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('languageOption-zh')));
    await tester.pumpAndSettle();

    expect(find.text('语言'), findsOneWidget);
    expect(find.text('简体中文'), findsNWidgets(2));
    expect(
      await preferences.getString(AppPreferenceKeys.selectedLanguage),
      'zh',
    );
    expect(
      await preferences.getString(AppPreferenceKeys.languageSource),
      AppPreferenceKeys.languageSourceUser,
    );
  });
}
