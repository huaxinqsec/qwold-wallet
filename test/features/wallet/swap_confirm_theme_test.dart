import 'dart:async';

import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/cross_chain_swap_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/swap_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  for (final crossChain in [false, true]) {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets(
        'confirmation theme and safe retry: crossChain=$crossChain platform=$platform',
        (tester) async {
          sqfliteFfiInit();
          final database = await tester.runAsync(
            () => WalletDatabase.open(
              factory: databaseFactoryFfiNoIsolate,
              databasePath: inMemoryDatabasePath,
            ),
          );
          addTearDown(database!.close);
          final pending = Completer<WalletDatabase>();
          final container = ProviderContainer(
            overrides: [
              appThemeProvider.overrideWith(_ThemeController.new),
              walletDatabaseProvider.overrideWith((ref) => pending.future),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: AppTheme.light.copyWith(platform: platform),
                home: SwapThemeScope(
                  preserveDarkTheme: true,
                  child: CrossChainSwapConfirmScreen(
                    originChainId: 1,
                    providerChainId: 1,
                    provider: '0x',
                    originCrossChainId: '1',
                    destinationChainId: crossChain ? '56' : '1',
                    originChainName: 'Ethereum',
                    destinationChainName: 'BNB Chain',
                    originNativeSymbol: 'ETH',
                    sellToken: 'native',
                    buyToken: 'native',
                    sellIsNative: true,
                    buyIsNative: true,
                    sellSymbol: 'ETH',
                    buySymbol: 'BNB',
                    sellDecimals: 18,
                    buyDecimals: 18,
                    sellAmount: '1000000000000000000',
                    sellAmountDisplay: '1',
                    previewBuyAmountDisplay: '3',
                    originAddress: 'origin',
                    destinationAddress: 'destination',
                    sourceBalance: 2,
                  ),
                ),
              ),
            ),
          );
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            const Color(0xFFF4F4F4),
          );
          expect(
            tester.widget<WalletTopBar>(find.byType(WalletTopBar)).titleColor,
            Colors.black,
          );
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          final controller =
              container.read(appThemeProvider.notifier) as _ThemeController;
          controller.choose(AppThemeChoice.dark);
          await tester.pump();
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            const Color(0xFF0B0B0B),
          );
          expect(
            tester.widget<WalletTopBar>(find.byType(WalletTopBar)).titleColor,
            const Color(0xFFF5F5F5),
          );
          controller.choose(AppThemeChoice.light);
          await tester.pump();
          pending.complete(database);
          await tester.pumpAndSettle();
          expect(
            find.text(
              crossChain
                  ? '无法安全准备跨链交易，请返回检查兑换信息后重试。'
                  : '无法安全准备兑换交易，请返回检查兑换信息后重试。',
            ),
            findsOneWidget,
          );
          final action = tester.widget<WalletBottomAction>(
            find.byType(WalletBottomAction),
          );
          expect(action.onPressed, isNull);
          expect(action.light, isTrue);
          await tester.tap(find.text('重试'));
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<WalletBottomAction>(find.byType(WalletBottomAction))
                .onPressed,
            isNull,
          );
          expect(
            find.text(
              crossChain
                  ? '无法安全准备跨链交易，请返回检查兑换信息后重试。'
                  : '无法安全准备兑换交易，请返回检查兑换信息后重试。',
            ),
            findsOneWidget,
          );
          final style = tester
              .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
                find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .last
              .value;
          expect(style.statusBarIconBrightness, Brightness.dark);
          expect(style.statusBarBrightness, Brightness.light);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}

class _ThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}
