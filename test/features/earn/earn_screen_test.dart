import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_balance_filter.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/presentation/earn_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_catalog_test.dart' show fixture;

class _Theme extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
  void choose(AppThemeChoice value) => state = value;
}

void main() {
  setUpAll(() async {
    if (const bool.fromEnvironment('EARN_PREVIEWS')) {
      const font = String.fromEnvironment('EARN_PREVIEW_FONT');
      const icons = String.fromEnvironment('EARN_PREVIEW_ICONS');
      for (final entry in {
        'EarnPreview': font,
        'MaterialIcons': icons,
      }.entries) {
        if (entry.value.isEmpty) continue;
        final loader = FontLoader(entry.key);
        loader.addFont(
          Future.value(
            ByteData.sublistView(await File(entry.value).readAsBytes()),
          ),
        );
        await loader.load();
      }
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('unavailable zero APY assets remain hidden on $platform', (
      tester,
    ) async {
      final base = fixture(DateTime.now());
      final catalog = EarnCatalog(
        networks: base.networks,
        updatedAt: base.updatedAt,
        assets: [
          EarnAsset.fromJson({
            ...base.assets.first.toJson(),
            'symbol': 'ZERO',
            'apy': 0,
            'frozen': true,
          }),
        ],
      );
      var queries = 0;
      final repository = AaveEarnRepository(
        readCache: () async => jsonEncode(catalog.toJson()),
        writeCache: (_) async {},
        catalogLoader: () async {
          queries++;
          return catalog.toJson();
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [aaveEarnRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: const EarnScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ZERO'), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
      expect(queries, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
      'Earn filters locally and retains selection across themes on $platform',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final catalog = fixture(DateTime.now());
        var queries = 0;
        final repository = AaveEarnRepository(
          readCache: () async => jsonEncode(catalog.toJson()),
          writeCache: (_) async {},
          catalogLoader: () async {
            queries++;
            throw StateError('fresh cache must not query');
          },
        );
        final container = ProviderContainer(
          overrides: [
            aaveEarnRepositoryProvider.overrideWithValue(repository),
            appThemeProvider.overrideWith(_Theme.new),
          ],
        );
        addTearDown(container.dispose);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(
                platform: platform,
                fontFamily: const bool.fromEnvironment('EARN_PREVIEWS')
                    ? 'EarnPreview'
                    : null,
              ),
              home: RepaintBoundary(key: boundary, child: const EarnScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('3.87%'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('3.87%'), findsOneWidget);
        expect(tester.getBottomRight(find.text('3.87%')).dx, closeTo(346, .1));
        expect(tester.getBottomRight(find.text('1.30%')).dx, closeTo(346, .1));
        expect(find.text('3.29%'), findsNothing);
        expect(find.text('USDC'), findsOneWidget);
        expect(find.byKey(const Key('earn-network-filter')), findsNothing);
        expect(find.textContaining('Borrow'), findsNothing);
        for (final theme in AppThemeChoice.values) {
          (container.read(appThemeProvider.notifier) as _Theme).choose(theme);
          await tester.pumpAndSettle();
          if (const bool.fromEnvironment('EARN_PREVIEWS')) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          if (const bool.fromEnvironment('EARN_PREVIEWS') &&
              platform == TargetPlatform.iOS) {
            await tester.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 2);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('docs/earn-${theme.name}.png')
                  .writeAsBytes(data!.buffer.asUint8List());
              image.dispose();
            });
          }
        }
        await tester.tap(find.byKey(const ValueKey('earn-group-USDC')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('3.87%'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('3.87%'), findsOneWidget);
        expect(find.text('3.29%'), findsOneWidget);
        expect(tester.getBottomRight(find.text('3.87%')).dx, closeTo(366, .1));
        expect(tester.getBottomRight(find.text('3.29%')).dx, closeTo(366, .1));
        expect(find.text('Ethereum'), findsOneWidget);
        expect(find.text('BSC'), findsOneWidget);
        expect(find.text('WETH'), findsNothing);
        expect(find.byKey(const Key('earn-search')), findsNothing);
        expect(find.text('USDC / AAVE'), findsNothing);
        expect(find.text('Choose a supply network'), findsNothing);
        expect(tester.getTopLeft(find.text('3.87%')).dy, lessThan(240));
        await tester.tap(find.byKey(const Key('walletBackButton')).last);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('3.87%'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('3.87%'), findsOneWidget);
        expect(find.text('USDC'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('earn-search')), 'missing');
        await tester.pumpAndSettle();
        expect(find.text('3.87%'), findsNothing);
        expect(queries, 0);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets(
        'funded filter shares selection and handles loading, error and empty $platform light=$light',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final catalog = fixture(DateTime.now());
          final repository = AaveEarnRepository(
            readCache: () async => jsonEncode(catalog.toJson()),
            writeCache: (_) async {},
            catalogLoader: () async => catalog.toJson(),
          );
          var pending = Completer<EarnFundedAssetsSnapshot>();
          var queries = 0;
          final container = ProviderContainer(
            overrides: [
              aaveEarnRepositoryProvider.overrideWithValue(repository),
              appThemeProvider.overrideWith(_Theme.new),
              earnFundedAssetsProvider.overrideWith((ref) {
                ref.watch(walletBalanceVersionProvider);
                queries++;
                return pending.future;
              }),
            ],
          );
          addTearDown(container.dispose);
          EarnFundedAssetsSnapshot result(Set<String> keys) =>
              EarnFundedAssetsSnapshot(
                network: WalletNetwork.mainnet.name,
                sessionGeneration: container
                    .read(walletSessionProvider)
                    .generation,
                assetKeys: keys,
              );
          (container.read(appThemeProvider.notifier) as _Theme).choose(
            light ? AppThemeChoice.light : AppThemeChoice.dark,
          );
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                home: const EarnScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(queries, 0); // Disabled filtering must not query wallet data.
          await tester.tap(find.byKey(const Key('earn-balance-filter')));
          await tester.pumpAndSettle();
          expect(find.text('正在查询钱包余额…'), findsOneWidget);
          expect(find.text('暂无有余额的匹配币种'), findsNothing);
          pending.complete(result({'56:0xtoken56'}));
          await tester.pumpAndSettle();
          expect(find.text('3.29%'), findsOneWidget);
          expect(find.text('3.87%'), findsNothing);
          expect(find.text('WETH'), findsNothing);
          await tester.tap(find.byKey(const ValueKey('earn-group-USDC')));
          await tester.pumpAndSettle();
          expect(find.text('BSC'), findsOneWidget);
          expect(find.text('Ethereum'), findsNothing);
          expect(find.textContaining('网络与市场'), findsNothing);
          expect(find.textContaining('更新于'), findsNothing);
          expect(find.text('存款 APY'), findsNothing);
          expect(container.read(earnOnlyFundedProvider), true);
          expect(queries, 1);
          (container.read(appThemeProvider.notifier) as _Theme).choose(
            light ? AppThemeChoice.dark : AppThemeChoice.light,
          );
          await tester.pumpAndSettle();
          expect(find.text('BSC'), findsOneWidget);
          pending = Completer<EarnFundedAssetsSnapshot>();
          container.read(walletBalanceVersionProvider.notifier).notifyChanged();
          await tester.pumpAndSettle();
          expect(find.text('BSC'), findsOneWidget);
          pending.completeError(StateError('offline'));
          await tester.pumpAndSettle();
          expect(find.textContaining('暂时无法查询钱包余额'), findsOneWidget);
          expect(find.text('BSC'), findsOneWidget);
          expect(find.text('暂无有余额的匹配币种'), findsNothing);
          pending = Completer<EarnFundedAssetsSnapshot>();
          await tester.tap(find.byKey(const Key('earn-balance-retry')));
          await tester.pumpAndSettle();
          pending.complete(result({}));
          await tester.pumpAndSettle();
          expect(find.text('暂无有余额的匹配币种'), findsOneWidget);
          await tester.tap(find.byKey(const Key('earn-show-all')));
          await tester.pumpAndSettle();
          expect(find.text('Ethereum'), findsOneWidget);
          expect(find.text('BSC'), findsOneWidget);
          await tester.tap(find.byKey(const Key('walletBackButton')).last);
          await tester.pumpAndSettle();
          expect(container.read(earnOnlyFundedProvider), false);
          await tester.scrollUntilVisible(
            find.text('3.87%'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text('3.87%'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
  for (final cached in [false, true]) {
    testWidgets('failed API exposes retry with cached=$cached', (tester) async {
      var queries = 0;
      final old = fixture(DateTime.now().subtract(const Duration(minutes: 6)));
      final repository = AaveEarnRepository(
        readCache: () async => cached ? jsonEncode(old.toJson()) : null,
        writeCache: (_) async {},
        catalogLoader: () async {
          queries++;
          throw const FormatException('API unavailable');
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [aaveEarnRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(home: EarnScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(queries, 1);
      if (cached) {
        await tester.scrollUntilVisible(
          find.text('3.87%'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('3.87%'), findsOneWidget);
        expect(find.textContaining('更新失败'), findsOneWidget);
        await tester.ensureVisible(find.text('重试'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('重试'));
      } else {
        await tester.scrollUntilVisible(
          find.text('暂时无法获取收益数据'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('暂时无法获取收益数据'), findsOneWidget);
        await tester.ensureVisible(find.text('重新加载'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('重新加载'));
      }
      await tester.pumpAndSettle();
      expect(queries, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final locale in [const Locale('en'), const Locale('zh', 'TW')]) {
    testWidgets('small viewport and 2x text with $locale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final catalog = fixture(DateTime.now());
      final repository = AaveEarnRepository(
        readCache: () async => jsonEncode(catalog.toJson()),
        writeCache: (_) async {},
        catalogLoader: () async => catalog.toJson(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [aaveEarnRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const EarnScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('earn-group-USDC')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('earn-group-USDC')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
