import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/features/wallet/presentation/unblock_card_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'unblock theme changes preserve layout and initial step on $platform',
      (tester) async {
        final container = ProviderContainer(
          overrides: [appThemeProvider.overrideWith(_TestThemeController.new)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const UnblockCardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final action = find.byKey(const Key('unblockCardActionButton'));
        final originalRect = tester.getRect(action);
        for (final choice in [
          AppThemeChoice.light,
          AppThemeChoice.dark,
          AppThemeChoice.light,
        ]) {
          (container.read(appThemeProvider.notifier) as _TestThemeController)
              .setChoice(choice);
          await tester.pumpAndSettle();
          final light = choice == AppThemeChoice.light;
          final background = light
              ? const Color(0xFFF4F4F4)
              : const Color(0xFF0B0B0B);
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            background,
          );
          final header = tester.widget<WalletTopBar>(find.byType(WalletTopBar));
          expect(header.backgroundColor, background);
          expect(
            header.titleColor,
            light ? Colors.black : const Color(0xFFF5F5F5),
          );
          final button = tester.widget<FilledButton>(action);
          expect(button.onPressed, isNotNull);
          expect(
            button.style!.backgroundColor!.resolve({}),
            light ? const Color(0xFF000000) : const Color(0xFF181818),
          );
          expect(tester.getRect(action), originalRect);
          expect(find.text('Step 1 of 3'), findsOneWidget);
          expect(find.text('Scan blocked card'), findsOneWidget);
          final style = tester
              .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
                find
                    .descendant(
                      of: find.byType(UnblockCardScreen),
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
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test('treats closing or timing out the NFC prompt as a silent dismissal', () {
    expect(
      isWalletNfcUserCancellation(PlatformException(code: 'NFC_CANCELLED')),
      isTrue,
    );
    expect(
      isUnblockCardScanDismissal(PlatformException(code: 'NFC_CANCELLED')),
      isTrue,
    );
    expect(
      isUnblockCardScanDismissal(PlatformException(code: 'NFC_TIMEOUT')),
      isTrue,
    );
    expect(
      isUnblockCardScanDismissal(PlatformException(code: 'NFC_CONNECT_FAILED')),
      isFalse,
    );
  });

  testWidgets('uses the shared page background for the header', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light,
          home: const UnblockCardScreen(),
        ),
      ),
    );

    final topBar = tester.widget<WalletTopBar>(find.byType(WalletTopBar));
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));

    expect(topBar.backgroundColor, const Color(0xFF0B0B0B));
    expect(scaffold.backgroundColor, const Color(0xFF0B0B0B));
    expect(find.text('解冻卡片'), findsOneWidget);
  });
}

class _TestThemeController extends AppThemeController {
  void setChoice(AppThemeChoice choice) => state = choice;
}
