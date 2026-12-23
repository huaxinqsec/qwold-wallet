import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/swap_theme_scope.dart';
import 'package:qwold/features/wallet/presentation/transfer_result_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'dismisses swap result above the existing wallet on $platform',
      (tester) async {
        Object? walletExtra;
        final router = GoRouter(
          initialLocation: '/wallet',
          routes: [
            GoRoute(
              path: '/wallet',
              builder: (context, state) {
                walletExtra = state.extra;
                return Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (context) => Scaffold(
                          body: TextButton(
                            onPressed: () =>
                                Navigator.of(context)
                                    .pushReplacement<void, void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => const SwapThemeScope(
                                          preserveDarkTheme: true,
                                          child: TransferResultScreen(
                                            success: true,
                                            message: '0.002 ETH → 4.86 USDT',
                                          ),
                                        ),
                                      ),
                                    ),
                            child: const Text('broadcast-swap'),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('wallet-home'),
                  ),
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              theme: ThemeData(platform: platform),
              routerConfig: router,
            ),
          ),
        );
        await tester.tap(find.text('wallet-home'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('broadcast-swap'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();

        expect(find.text('wallet-home'), findsOneWidget);
        expect(find.byType(TransferResultScreen), findsNothing);
        expect(walletExtra, isA<int>());
        expect(
          router.routerDelegate.navigatorKey.currentState!.canPop(),
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'swap result changes appearance without restarting its return timer',
    (tester) async {
      final container = ProviderContainer(
        overrides: [appThemeProvider.overrideWith(_ResultThemeController.new)],
      );
      addTearDown(container.dispose);
      Object? extra;
      final router = GoRouter(
        initialLocation: '/result',
        routes: [
          GoRoute(
            path: '/result',
            builder: (_, _) => const SwapThemeScope(
              preserveDarkTheme: true,
              child: TransferResultScreen(
                success: true,
                message: '1 ETH → 3 BNB',
              ),
            ),
          ),
          GoRoute(
            path: '/wallet',
            builder: (_, state) {
              extra = state.extra;
              return const Scaffold(body: Text('wallet-home'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFFF4F4F4),
      );
      await tester.pump(const Duration(milliseconds: 900));
      final controller =
          container.read(appThemeProvider.notifier) as _ResultThemeController;
      controller.choose(AppThemeChoice.dark);
      await tester.pump();
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFF0B0B0B),
      );
      expect(
        find.byKey(const Key('transfer-result-success-mark')),
        findsOneWidget,
      );
      controller.choose(AppThemeChoice.light);
      await tester.pump();
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFFF4F4F4),
      );
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(find.text('wallet-home'), findsOneWidget);
      expect(extra, isA<int>());
    },
  );

  testWidgets('shows the loading-to-success sequence before returning home', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const TransferResultScreen(success: true, message: '0.5 ETH'),
        ),
      ),
    );

    expect(find.byKey(const Key('transfer-result-loading')), findsOneWidget);
    expect(find.text('3 秒后自动返回首页'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump(const Duration(milliseconds: 520));

    expect(
      find.byKey(const Key('transfer-result-success-mark')),
      findsOneWidget,
    );
    expect(find.text('已提交至区块链'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('returns to the wallet route after the countdown', (
    tester,
  ) async {
    Object? walletExtra;
    final router = GoRouter(
      initialLocation: '/result',
      routes: [
        GoRoute(
          path: '/result',
          builder: (_, _) =>
              const TransferResultScreen(success: true, message: '0.5 ETH'),
        ),
        GoRoute(
          path: '/wallet',
          builder: (_, state) {
            walletExtra = state.extra;
            return const Scaffold(body: Text('wallet-home'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );

    await tester.pump(const Duration(milliseconds: 2700));
    await tester.pump();

    expect(find.text('wallet-home'), findsOneWidget);
    expect(walletExtra, isA<int>());
  });

  testWidgets('does not request the submitted banner after failure', (
    tester,
  ) async {
    Object? walletExtra;
    final router = GoRouter(
      initialLocation: '/result',
      routes: [
        GoRoute(
          path: '/result',
          builder: (_, _) =>
              const TransferResultScreen(success: false, message: 'failed'),
        ),
        GoRoute(
          path: '/wallet',
          builder: (_, state) {
            walletExtra = state.extra;
            return const Scaffold(body: Text('wallet-home'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );

    await tester.tap(find.text('返回钱包'));
    await tester.pumpAndSettle();

    expect(find.text('wallet-home'), findsOneWidget);
    expect(walletExtra, isNull);
  });
}

class _ResultThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}
