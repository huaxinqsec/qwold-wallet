import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _AvailableSession extends WalletSessionController {
  @override
  WalletSession build() => const WalletSession();
  @override
  void ensureCanChange() {}
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

void main() {
  final wallets = [
    WalletRecord(
      id: 'HX1-AAAAAAAAAAAAAAAAA',
      name: 'Main wallet',
      cardType: WalletCardType.singleNonce,
      publicKeyHex: 'aa',
      createdAt: DateTime(2026),
      isCurrent: true,
    ),
    WalletRecord(
      id: 'HX1-BBBBBBBBBBBBBBBBB',
      name: '用于长期资产保存的钱包 / Vault',
      cardType: WalletCardType.singleNonce,
      publicKeyHex: 'bb',
      createdAt: DateTime(2026),
    ),
  ];
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      for (final locale in [
        const Locale('zh'),
        const Locale('zh', 'TW'),
        const Locale('en'),
      ]) {
        testWidgets(
          'wallet identity, safe areas and large text: $platform light=$light $locale',
          (tester) async {
            tester.view.physicalSize = const Size(360, 780);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  walletListProvider.overrideWith((ref) async => wallets),
                  walletSessionProvider.overrideWith(_AvailableSession.new),
                  if (light) appThemeProvider.overrideWith(_Light.new),
                ],
                child: MaterialApp(
                  locale: locale,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: ThemeData(platform: platform),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(1.6)),
                    child: child!,
                  ),
                  home: const WalletManagementScreen(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(find.text('Main wallet'), findsOneWidget);
            expect(find.text('HX1-AAAAAAAAAAAAAAAAA'), findsOneWidget);
            expect(
              find.byKey(const ValueKey('selectWallet:HX1-BBBBBBBBBBBBBBBBB')),
              findsOneWidget,
            );
            expect(find.byIcon(Icons.check), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.scrollUntilVisible(
              find.byKey(const Key('addWallet')),
              200,
            );
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('addWallet:/wallet/create')),
              findsNothing,
            );
            expect(
              find.byKey(const ValueKey('addWallet:/wallet/recover')),
              findsNothing,
            );
            await tester.tap(find.byKey(const Key('addWallet')));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('addWallet:/wallet/create')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('addWallet:/wallet/recover')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
            await tester.tap(find.byKey(const Key('walletSheetCloseButton')));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('addWallet:/wallet/create')),
              findsNothing,
            );
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }
  for (final destination in [AppRoutes.createWallet, AppRoutes.recoverWallet]) {
    testWidgets('add wallet selection opens only $destination', (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const WalletManagementScreen()),
          for (final route in [AppRoutes.createWallet, AppRoutes.recoverWallet])
            GoRoute(
              path: route,
              builder: (_, _) => Scaffold(body: Text('destination:$route')),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletListProvider.overrideWith((ref) async => wallets),
            walletSessionProvider.overrideWith(_AvailableSession.new),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('addWallet')), 200);
      await tester.tap(find.byKey(const Key('addWallet')));
      await tester.pumpAndSettle();
      expect(find.text('destination:$destination'), findsNothing);
      await tester.tap(find.byKey(ValueKey('addWallet:$destination')));
      await tester.pumpAndSettle();
      expect(find.text('destination:$destination'), findsOneWidget);
      expect(find.byKey(const Key('walletSheetCloseButton')), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('addWallet')), findsOneWidget);
    });
  }
  testWidgets(
    'list load failure exposes retry instead of an empty wallet list',
    (tester) async {
      var reads = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletListProvider.overrideWith((ref) async {
              if (++reads == 1) throw StateError('database unavailable');
              return wallets;
            }),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WalletManagementScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Unable to load. Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Main wallet'), findsOneWidget);
    },
  );
}
