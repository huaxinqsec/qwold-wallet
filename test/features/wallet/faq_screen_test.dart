import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/faq_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('theme switching preserves FAQ search and expansion', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appThemeProvider.overrideWith(_TestThemeController.new)],
        child: const MaterialApp(home: FaqScreen()),
      ),
    );
    await tester.enterText(find.byKey(const Key('faqSearchField')), '冷钱包');
    await tester.pumpAndSettle();
    await tester.tap(find.text('什么是冷钱包？它如何保护我的资产？'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FaqScreen)),
    );
    for (final choice in [AppThemeChoice.light, AppThemeChoice.dark]) {
      (container.read(appThemeProvider.notifier) as _TestThemeController)
          .setChoice(choice);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        choice == AppThemeChoice.light
            ? const Color(0xFFF4F4F4)
            : const Color(0xFF0B0B0B),
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('faqSearchField')))
            .controller!
            .text,
        '冷钱包',
      );
      expect(find.textContaining('冷钱包让用于授权交易'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('expands an answer and filters questions and answers', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(child: const MaterialApp(home: FaqScreen())),
    );

    expect(find.text('常见问题'), findsNWidgets(2));
    expect(find.byType(AppBar), findsNothing);
    expect(find.byKey(const Key('walletBackButton')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    expect(find.textContaining('官方支持绝不会索要'), findsNothing);

    await tester.tap(find.text('什么是冷钱包？它如何保护我的资产？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('冷钱包让用于授权交易'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('faqSearchField')), '签名凭证');
    await tester.pumpAndSettle();
    expect(find.text('没有网络时可以使用钱包吗？'), findsOneWidget);
    expect(find.text('什么是冷钱包？它如何保护我的资产？'), findsNothing);

    await tester.enterText(find.byKey(const Key('faqSearchField')), '不存在的问题');
    await tester.pumpAndSettle();
    expect(find.text('没有找到相关问题'), findsOneWidget);

    await tester.tap(find.byKey(const Key('faqClearSearch')));
    await tester.pumpAndSettle();
    expect(find.text('什么是冷钱包？它如何保护我的资产？'), findsOneWidget);
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('supports large English text on $platform', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const FaqScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Frequently asked questions'), findsOneWidget);
      expect(find.text('FAQ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('faqSearchField')),
        180,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.enterText(
        find.byKey(const Key('faqSearchField')),
        'xyzmissing',
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Clear search'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Clear search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

class _TestThemeController extends AppThemeController {
  void setChoice(AppThemeChoice choice) => state = choice;
}
