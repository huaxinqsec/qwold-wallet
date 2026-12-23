import 'dart:async';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_shell_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late WalletDatabase database;
  late RealtimeWebSocketClient realtimeClient;

  setUp(() async {
    database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    realtimeClient = _NoopRealtimeWebSocketClient();
  });

  tearDown(() async {
    realtimeClient.disconnect();
    await database.close();
  });

  testWidgets('shows submitted banner when the retained wallet route updates', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    Widget app(Object? submittedSignal) => ProviderScope(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
      ],
      child: _localizedApp(WalletShellScreen(submittedSignal: submittedSignal)),
    );

    await tester.pumpWidget(app(null));
    expect(find.byKey(const Key('transaction-submitted-banner')), findsNothing);
    await tester.tap(_findSvgAsset('nav_explore_inactive.svg'));
    await tester.pump();
    expect(_findSvgAsset('nav_explore_active.svg'), findsOneWidget);

    await tester.pumpWidget(app(1));
    await tester.pump(const Duration(milliseconds: 350));
    expect(_findSvgAsset('nav_assets_active.svg'), findsOneWidget);
    expect(_findSvgAsset('nav_explore_active.svg'), findsNothing);

    expect(
      find.byKey(const Key('transaction-submitted-banner')),
      findsOneWidget,
    );
    expect(find.text('交易已提交'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('network change returns to assets and forces a fresh load', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    final container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
        walletNetworkProvider.overrideWith(_TestNetworkController.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _localizedApp(const WalletShellScreen()),
      ),
    );
    await tester.tap(_findSvgAsset('nav_settings_inactive.svg'));
    await tester.pump();
    expect(_findSvgAsset('nav_settings_active.svg'), findsOneWidget);

    await container
        .read(walletNetworkProvider.notifier)
        .select(WalletNetwork.testnet);
    await tester.pump();

    expect(_findSvgAsset('nav_assets_active.svg'), findsOneWidget);
    final assetsScreen = tester.widget<WalletAssetsScreen>(
      find.byType(WalletAssetsScreen),
    );
    expect(assetsScreen.forceNetworkRefresh, isTrue);
    expect(assetsScreen.skipInitialRefresh, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('navigation and status icons follow theme on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      final pendingDatabase = Completer<WalletDatabase>();
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
          appThemeProvider.overrideWith(_TestThemeController.new),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _localizedApp(const WalletShellScreen()),
        ),
      );

      SystemUiOverlayStyle shellStyle() => tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find
                .descendant(
                  of: find.byType(WalletShellScreen),
                  matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
                )
                .first,
          )
          .value;

      final assetsState = tester.state(
        find
            .descendant(
              of: find.byType(WalletAssetsScreen, skipOffstage: false),
              matching: find.byWidgetPredicate(
                (w) => w is ConsumerStatefulWidget,
                skipOffstage: false,
              ),
            )
            .first,
      );
      final navigation = find.byKey(const Key('wallet-bottom-navigation'));
      BoxDecoration navigationStyle() =>
          tester.widget<Container>(navigation).decoration! as BoxDecoration;
      final bottom = tester.getBottomLeft(navigation).dy;
      await tester.tap(_findSvgAsset('nav_settings_inactive.svg'));
      await tester.pump();
      expect(navigationStyle().color, const Color(0xFF111111));
      expect(shellStyle().statusBarIconBrightness, Brightness.light);
      final controller =
          container.read(appThemeProvider.notifier) as _TestThemeController;
      controller.setChoice(AppThemeChoice.light);
      await tester.pump();
      expect(shellStyle().statusBarIconBrightness, Brightness.dark);
      expect(shellStyle().statusBarBrightness, Brightness.light);
      expect(shellStyle().systemNavigationBarColor, const Color(0xFFF4F4F4));
      expect(shellStyle().systemNavigationBarIconBrightness, Brightness.dark);
      expect(navigationStyle().color, Colors.white);
      expect(tester.getBottomLeft(navigation).dy, bottom);
      final selectedIcon = tester.widget<SvgPicture>(
        _findSvgAsset('nav_settings_inactive.svg'),
      );
      expect(
        selectedIcon.colorFilter,
        const ColorFilter.mode(Color(0xFF000000), BlendMode.srcIn),
      );

      await tester.tap(_findSvgAsset('nav_explore_inactive.svg'));
      await tester.pump();
      expect(shellStyle().statusBarIconBrightness, Brightness.dark);
      expect(shellStyle().statusBarBrightness, Brightness.light);

      await tester.tap(_findSvgAsset('nav_history_inactive.svg'));
      await tester.pump();
      expect(shellStyle().statusBarIconBrightness, Brightness.dark);
      expect(shellStyle().statusBarBrightness, Brightness.light);

      await tester.tap(_findSvgAsset('nav_assets_inactive.svg'));
      await tester.pump();
      expect(shellStyle().statusBarIconBrightness, Brightness.dark);
      expect(navigationStyle().color, Colors.white);
      expect(
        tester.state(
          find
              .descendant(
                of: find.byType(WalletAssetsScreen, skipOffstage: false),
                matching: find.byWidgetPredicate(
                  (w) => w is ConsumerStatefulWidget,
                  skipOffstage: false,
                ),
              )
              .first,
        ),
        same(assetsState),
      );
      controller.setChoice(AppThemeChoice.dark);
      await tester.pump();
      expect(navigationStyle().color, const Color(0xFF111111));
      expect(shellStyle().systemNavigationBarIconBrightness, Brightness.light);
      expect(tester.getBottomLeft(navigation).dy, bottom);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('submitted banner follows live theme and opens history', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    final container = ProviderContainer(
      overrides: [
        walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
        appThemeProvider.overrideWith(_TestThemeController.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _localizedApp(const WalletShellScreen(submittedSignal: 1)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 220));
    final banner = find.byKey(const Key('transaction-submitted-banner'));
    Color? bannerColor() =>
        (tester.widget<Container>(banner).decoration! as BoxDecoration).color;
    expect(bannerColor(), const Color(0xFF181818));
    (container.read(appThemeProvider.notifier) as _TestThemeController)
        .setChoice(AppThemeChoice.light);
    await tester.pump();
    expect(bannerColor(), Colors.white);
    await tester.tap(find.text('查看'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(banner, findsNothing);
    expect(_findSvgAsset('nav_history_active.svg'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('contains parseable bottom navigation state assets', (
    tester,
  ) async {
    const assetNames = [
      'nav_assets_active.svg',
      'nav_assets_inactive.svg',
      'nav_history_active.svg',
      'nav_history_inactive.svg',
      'nav_explore_active.svg',
      'nav_explore_inactive.svg',
      'nav_settings_active.svg',
      'nav_settings_inactive.svg',
    ];

    for (final assetName in assetNames) {
      final source = await rootBundle.loadString(
        'assets/native_wallet/$assetName',
      );
      final picture = await vg.loadPicture(SvgStringLoader(source), null);
      picture.picture.dispose();
    }
  });

  testWidgets('keeps the assets tab mounted when selecting settings', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
        ],
        child: _localizedApp(const WalletShellScreen()),
      ),
    );
    final assetsScreen = find
        .descendant(
          of: find.byType(WalletAssetsScreen, skipOffstage: false),
          matching: find.byWidgetPredicate(
            (w) => w is ConsumerStatefulWidget,
            skipOffstage: false,
          ),
        )
        .first;
    final assetsState = tester.state(assetsScreen);

    await tester.tap(_findSvgAsset('nav_settings_inactive.svg'));
    await tester.pump();

    expect(tester.state(assetsScreen), same(assetsState));
    expect(_findSvgAsset('nav_settings_active.svg'), findsOneWidget);
    final darkNavigation = tester.widget<Container>(
      find.byKey(const Key('wallet-bottom-navigation')),
    );
    expect(
      (darkNavigation.decoration! as BoxDecoration).color,
      const Color(0xFF111111),
    );
    await tester.tap(_findSvgAsset('nav_assets_inactive.svg'));
    await tester.pump();
    final assetsNavigation = tester.widget<Container>(
      find.byKey(const Key('wallet-bottom-navigation')),
    );
    expect(
      (assetsNavigation.decoration! as BoxDecoration).color,
      const Color(0xFF111111),
    );
    await tester.tap(_findSvgAsset('nav_history_inactive.svg'));
    await tester.pump();
    final historyNavigation = tester.widget<Container>(
      find.byKey(const Key('wallet-bottom-navigation')),
    );
    expect(
      (historyNavigation.decoration! as BoxDecoration).color,
      const Color(0xFF111111),
    );
    expect(_findSvgAsset('nav_history_active.svg'), findsOneWidget);
    expect(_findSvgAsset('nav_settings_inactive.svg'), findsOneWidget);
    expect(_findSvgAsset('nav_settings_active.svg'), findsNothing);
  });

  testWidgets('explore shows app tiles and opens swap from its tile', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
        ],
        child: _localizedApp(const WalletShellScreen()),
      ),
    );

    await tester.tap(_findSvgAsset('nav_explore_inactive.svg'));
    await tester.pump();

    expect(find.text('探索'), findsOneWidget);
    expect(find.byKey(const Key('explore-swap-tile')), findsOneWidget);
    expect(find.byKey(const Key('explore-earn-tile')), findsOneWidget);
    expect(find.text('存币生息'), findsOneWidget);
    expect(find.text('Aave 存币收益'), findsOneWidget);
    expect(find.byKey(const Key('swap-sell-card')), findsNothing);
    await tester.tap(find.byKey(const Key('explore-swap-tile')));
    await tester.pump();
    expect(find.text('兑换'), findsOneWidget);
    expect(find.byKey(const Key('swap-sell-card')), findsOneWidget);
    expect(find.byKey(const Key('swap-back-button')), findsOneWidget);
    expect(_findSvgAsset('nav_explore_active.svg'), findsOneWidget);
    await tester.tap(find.byKey(const Key('swap-back-button')));
    await tester.pump();
    expect(find.byKey(const Key('explore-swap-tile')), findsOneWidget);
    expect(find.byKey(const Key('swap-sell-card')), findsNothing);
  });

  testWidgets('uses the compact iOS bottom navigation gap', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          realtimeWebSocketClientProvider.overrideWithValue(realtimeClient),
        ],
        child: _localizedApp(const WalletShellScreen()),
      ),
    );

    final navigation = find.byKey(const Key('wallet-bottom-navigation'));
    expect(tester.getSize(navigation).height, 62);
    expect(tester.getBottomLeft(navigation).dy, 844 - 34);
    await tester.tap(_findSvgAsset('nav_settings_inactive.svg'));
    await tester.pump();
    expect(tester.getBottomLeft(navigation).dy, 844 - 34);
    debugDefaultTargetPlatformOverride = null;
  });
}

class _TestNetworkController extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;

  @override
  Future<void> select(WalletNetwork network) async => state = network;
}

class _TestThemeController extends AppThemeController {
  void setChoice(AppThemeChoice choice) => state = choice;
}

Finder _findSvgAsset(String fileName) => find.byWidgetPredicate((widget) {
  if (widget is! SvgPicture || widget.bytesLoader is! SvgAssetLoader) {
    return false;
  }
  return (widget.bytesLoader as SvgAssetLoader).assetName.endsWith(fileName);
});

Widget _localizedApp(Widget home) => MaterialApp(
  locale: const Locale('zh', 'CN'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

class _NoopRealtimeWebSocketClient extends RealtimeWebSocketClient {
  _NoopRealtimeWebSocketClient()
    : super(
        config: AppConfig(
          environment: AppEnvironment.development,
          apiBaseUri: Uri.parse('https://example.invalid'),
          network: 'testnet',
        ),
        walletContextProvider: () => null,
        onMarketQuotes: (quotes, replace) {},
        onWalletBalances: (eventId, walletId, network, chainCode, balances) {},
      );

  @override
  void connect() {}

  @override
  void disconnect() {}
}
