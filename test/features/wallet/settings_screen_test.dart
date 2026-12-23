import 'package:qwold/features/wallet/presentation/settings_screen.dart';
import 'package:qwold/features/wallet/presentation/terms_of_service_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Qwold',
      packageName: 'com.huaxin.wallet.android',
      version: '9.8.7',
      buildNumber: '42',
      buildSignature: '',
    );
  });
  testWidgets('groups preferences and card security in a dark layout', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final listView = tester.widget<ListView>(find.byType(ListView).first);
    expect(listView.padding, const EdgeInsets.fromLTRB(16, 24, 16, 24));
    expect(
      tester.getSize(find.byKey(const Key('languageItem'))).height,
      greaterThanOrEqualTo(60),
    );
    expect(find.byKey(const Key('addressBookItem')), findsOneWidget);
    expect(find.text('Preferences'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Wallet & Security'), findsOneWidget);
    expect(find.text('Erases card data. Proceed with care.'), findsOneWidget);
    expect(find.text('Unblock Card'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('privacyPolicyItem')),
      200,
    );
    expect(find.text('Privacy Policy'), findsOneWidget);
  });

  testWidgets('shows package version and has no network switch', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('networkEnvironmentItem')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('appVersionItem')),
      200,
    );
    expect(find.text('9.8.7 (42)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens FAQ from settings', (tester) async {
    final observer = _RecordingNavigatorObserver();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final item = find.byKey(const Key('faqItem'));
    await tester.scrollUntilVisible(item, 200);
    await tester.pumpAndSettle();
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: item, matching: find.byType(InkWell)),
    );

    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(observer.pushCount, 2);
  });

  testWidgets('opens reset card screen from settings', (tester) async {
    final observer = _RecordingNavigatorObserver();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final item = find.byKey(const Key('resetCardItem'));
    await tester.scrollUntilVisible(item, 200);
    await tester.pumpAndSettle();
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: item, matching: find.byType(InkWell)),
    );

    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(observer.pushCount, 2);
  });

  testWidgets('opens unblock card screen from settings', (tester) async {
    final observer = _RecordingNavigatorObserver();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final item = find.byKey(const Key('unblockCardItem'));
    await tester.scrollUntilVisible(item, 200);
    await tester.pumpAndSettle();
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: item, matching: find.byType(InkWell)),
    );
    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(observer.pushCount, 2);
  });

  testWidgets('opens lost card recovery from settings', (tester) async {
    final observer = _RecordingNavigatorObserver();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final item = find.byKey(const Key('recoverLostCardItem'));
    await tester.scrollUntilVisible(item, 200);
    await tester.pumpAndSettle();
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: item, matching: find.byType(InkWell)),
    );
    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(observer.pushCount, 2);
  });

  testWidgets('opens terms of service from settings', (tester) async {
    final observer = _RecordingNavigatorObserver();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();
    final item = find.byKey(const Key('termsOfServiceItem'));
    await tester.scrollUntilVisible(item, 200);
    await tester.pumpAndSettle();
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: item, matching: find.byType(InkWell)),
    );

    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(observer.pushCount, 2);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('settings stays usable with large text on $platform', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            locale: const Locale('zh', 'TW'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('termsOfServiceItem')),
        250,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('termsOfServiceItem')), findsOneWidget);
      expect(find.byIcon(Icons.logout), findsNothing);
      expect(find.text('退出登入'), findsNothing);
    });
  }

  test('uses the native terms of service address', () {
    expect(termsOfServiceUrl, 'https://example.invalid/terms.html');
  });
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushCount += 1;
    super.didPush(route, previousRoute);
  }
}
