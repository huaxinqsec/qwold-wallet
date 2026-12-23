import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/zero_x_settler_registry_client.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:qwold/features/wallet/data/swap_settlement_repository.dart';
import 'package:qwold/features/wallet/presentation/cross_chain_swap_confirm_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const response = <String, Object?>{
  'quote': {'buyAmount': '4800000', 'minBuyAmount': '4700000'},
  'transaction': {
    'to': '0x1111111111111111111111111111111111111111',
    'data': '0x',
  },
  'transactionFee': '0.001',
};
const verified = <String, Object?>{
  'rawTx': {'signDataHex': 'aabb'},
  'signDataHex': 'aabb',
  'transactionFee': '0.001',
};
void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'MAX verifies the funded execution and uses its exact sell amount: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(tester, maximum: true);
        expect(h.client.requests, isEmpty);
        expect(h.client.maximumLimits, ['9000000000000000']);
        h.client.maximumRequests.single.complete({
          'sellAmount': '1900000000000000',
          'execution': response,
        });
        await h.flush(tester);
        expect(h.sdk.lastIntent!['sellAmount'], '1900000000000000');
        expect(h.sdk.lastIntent!['maximumFee'], '0.001');
        expect(h.client.requests, isEmpty);
        expect(find.textContaining('0.0019'), findsWidgets);
        await h.close(tester);
      },
    );
    testWidgets('MAX requires an executable funded transaction: $platform', (
      tester,
    ) async {
      final h = await _Harness.open(tester, platform);
      await h.mount(tester, maximum: true);
      h.client.maximumRequests.single.complete({
        'sellAmount': '1900000000000000',
      });
      await h.flush(tester);
      expect(h.sdk.calls, 0);
      expect(h.client.requests, isEmpty);
      expect(find.byType(WalletCardPinSheet), findsNothing);
      await h.close(tester);
    });
    testWidgets(
      'MAX fee changes resize before funding and require consent: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(tester, maximum: true, locale: const Locale('en'));
        h.client.maximumRequests.single.complete({
          'sellAmount': '1900000000000000',
          'execution': response,
        });
        await h.flush(tester);
        await tester.tap(find.byType(WalletBottomAction));
        await h.flush(tester);
        expect(h.client.maximumRequests, hasLength(2));
        expect(h.fundingChecks, 0);
        h.client.maximumRequests.last.complete({
          'sellAmount': '1800000000000000',
          'execution': response,
        });
        await h.flush(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(h.fundingChecks, 1);
        expect(h.sdk.lastIntent!['sellAmount'], '1800000000000000');
        Navigator.of(tester.element(find.byType(WalletCardPinSheet)))
            .pop('123456');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Confirm swap changes'), findsOneWidget);
        expect(
          find.textContaining('Updated payment: 0.0018 ETH'),
          findsOneWidget,
        );
        expect(h.client.requests, isEmpty);
        expect(h.client.maximumLimits, [
          '9000000000000000',
          '9000000000000000',
        ]);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await h.close(tester);
      },
    );
    testWidgets(
      'Solana native output matches quote and offline intent: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(
          tester,
          solana: true,
          sellIsNative: false,
          buyIsNative: true,
        );
        expect(
          h.client.requestTokens.single.buy,
          'So11111111111111111111111111111111111111111',
        );
        expect(
          h.client.requestTokens.single.sell,
          'So11111111111111111111111111111111111111112',
        );
        h.client.requests.single.complete(response);
        await h.flush(tester);
        expect(
          h.sdk.lastIntent!['buyToken'],
          h.client.requestTokens.single.buy,
        );
        expect(
          h.sdk.lastIntent!['sellToken'],
          h.client.requestTokens.single.sell,
        );
        await h.close(tester);
      },
    );
    for (final native in [true, false]) {
      testWidgets(
        'Solana funding preserves native=$native identity: $platform',
        (tester) async {
          final h = await _Harness.open(tester, platform);
          await h.mount(tester, solana: true, sellIsNative: native);
          h.client.requests.single.complete(response);
          await h.flush(tester);
          await tester.tap(find.byType(WalletBottomAction));
          await h.flush(tester);
          await tester.pump(const Duration(seconds: 1));
          expect(h.fundingContracts, [
            native ? '' : 'So11111111111111111111111111111111111111112',
          ]);
          expect(find.byType(WalletCardPinSheet), findsOneWidget);
          Navigator.of(tester.element(find.byType(WalletCardPinSheet))).pop();
          await h.flush(tester);
          await h.close(tester);
        },
      );
    }
    for (final locale in [
      const Locale('en'),
      const Locale('zh'),
      const Locale('zh', 'TW'),
    ]) {
      for (final reason in SwapFundingFailure.values) {
        testWidgets(
          'Solana funding error $reason localized in $locale: $platform',
          (tester) async {
            final h = await _Harness.open(tester, platform);
            h.fundingError = SwapFundingException(reason);
            await h.mount(
              tester,
              solana: true,
              sellIsNative: false,
              locale: locale,
            );
            h.client.requests.single.complete(response);
            await h.flush(tester);
            await tester.tap(find.byType(WalletBottomAction));
            await h.flush(tester);
            await tester.pump(const Duration(milliseconds: 300));
            final expected = switch ((
              locale.languageCode,
              locale.countryCode,
              reason,
            )) {
              ('en', _, SwapFundingFailure.balanceUnavailable) => 'Unable to retrieve the latest on-chain balances. Please retry shortly.',
              ('en', _, SwapFundingFailure.insufficientSellAsset) =>
                'Insufficient WSOL balance for this swap.',
              ('en', _, SwapFundingFailure.insufficientNativeFee) =>
                'Insufficient SOL to pay the network fee.',
              (_, 'TW', SwapFundingFailure.balanceUnavailable) =>
                '無法取得最新鏈上餘額，請稍後重試。',
              (_, 'TW', SwapFundingFailure.insufficientSellAsset) =>
                'WSOL 餘額不足以支付兌換數量。',
              (_, 'TW', SwapFundingFailure.insufficientNativeFee) =>
                'SOL 餘額不足以支付網路費用。',
              (_, _, SwapFundingFailure.balanceUnavailable) =>
                '无法获取最新链上余额，请稍后重试。',
              (_, _, SwapFundingFailure.insufficientSellAsset) =>
                'WSOL 余额不足以支付兑换数量。',
              (_, _, SwapFundingFailure.insufficientNativeFee) =>
                'SOL 余额不足以支付网络费用。',
            };
            expect(find.text(expected), findsOneWidget);
            expect(find.byType(WalletCardPinSheet), findsNothing);
            expect(h.fundingContracts, [
              'So11111111111111111111111111111111111111112',
            ]);
            await tester.pump(const Duration(seconds: 5));
            await h.close(tester);
          },
        );
      }
    }
    testWidgets('unavailable funding blocks PIN and approval: $platform', (
      tester,
    ) async {
      final h = await _Harness.open(tester, platform);
      h.fundingError = const SwapBalanceRequestException(
        404,
        path: 'swap-asset/refresh',
        httpStatus: 404,
      );
      await h.mount(tester, buySymbol: 'ADA', chainId: 56);
      h.client.requests.single.complete(response);
      await h.flush(tester);
      await tester.tap(find.byType(WalletBottomAction));
      await h.flush(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(h.fundingChecks, 1);
      expect(find.byType(WalletCardPinSheet), findsNothing);
      expect(h.client.requests, hasLength(1));
      expect(h.action(tester).onPressed, isNotNull);
      expect(find.byType(CrossChainSwapConfirmScreen), findsOneWidget);
      expect(
        find.byKey(const Key('swap-funding-request-error')),
        findsOneWidget,
      );
      expect(find.text('兑换服务暂未就绪，请稍后重试。'), findsOneWidget);
      expect(tester.takeException(), isNull);
      h.fundingError = null;
      await tester.tap(find.byType(WalletBottomAction));
      await h.flush(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(h.fundingChecks, 2);
      expect(find.byKey(const Key('swap-funding-request-error')), findsNothing);
      expect(find.byType(WalletCardPinSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(WalletCardPinSheet))).pop();
      await tester.pumpAndSettle();
      await h.close(tester);
    });
    testWidgets(
      'refreshed fee requires consent before card signing: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(tester, locale: const Locale('en'));
        h.client.requests.single.complete(response);
        await h.flush(tester);
        await tester.tap(find.byType(WalletBottomAction));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        // Supply the PIN result without invoking hardware in this regression test.
        Navigator.of(tester.element(find.byType(WalletCardPinSheet)))
            .pop('123456');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(h.client.requests, hasLength(2));
        h.sdk.fee = '0.002';
        h.client.requests.last.complete({
          ...response,
          'transactionFee': '0.002',
        });
        await h.flush(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Confirm updated network fee'), findsOneWidget);
        expect(h.sdk.lastIntent!['maximumFee'], '0.002');
        expect(h.sdk.lastIntent!['minBuyAmount'], '4700000');
        expect(h.sdk.calls, 2);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(h.action(tester).onPressed, isNotNull);
        expect(h.client.requests, hasLength(2));
        expect(tester.takeException(), isNull);
        await h.close(tester);
      },
    );
    for (final preservesFloor in [true, false]) {
      testWidgets(
        'constrained quote preserves floor=$preservesFloor: $platform',
        (tester) async {
          final h = await _Harness.open(tester, platform);
          await h.mount(tester, locale: const Locale('en'));
          h.client.requests.single.complete(response);
          await h.flush(tester);
          await tester.tap(find.byType(WalletBottomAction));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          Navigator.of(tester.element(find.byType(WalletCardPinSheet)))
              .pop('123456');
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          h.client.requests.last.complete({
            ...response,
            'quote': {'buyAmount': '4710000', 'minBuyAmount': '4662900'},
          });
          await h.flush(tester);
          expect(h.client.requests, hasLength(3));
          expect(h.client.slippages.last, 21);
          expect(find.byType(AlertDialog), findsNothing);
          h.sdk.fee = '0.002';
          h.client.requests.last.complete({
            ...response,
            'quote': {
              'buyAmount': '4710000',
              'minBuyAmount': preservesFloor ? '4700109' : '4699999',
            },
            'transactionFee': '0.002',
          });
          await h.flush(tester);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(
            h.sdk.lastIntent!['minBuyAmount'],
            preservesFloor ? '4700000' : '4699999',
          );
          expect(h.sdk.lastIntent!['slippageBps'], '21');
          expect(find.text('Confirm updated swap quote'), findsNothing);
          expect(
            find.text('Confirm swap changes'),
            preservesFloor ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('Confirm updated network fee'),
            preservesFloor ? findsOneWidget : findsNothing,
          );
          await tester.tap(find.text('Cancel'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(h.action(tester).onPressed, isNotNull);
          await h.close(tester);
        },
      );
    }
    for (final accept in [false, true]) {
      testWidgets(
        'lower refreshed minimum requires consent before signing ($accept): $platform',
        (tester) async {
          final h = await _Harness.open(tester, platform);
          await h.mount(tester, locale: const Locale('en'));
          h.client.requests.single.complete(response);
          await h.flush(tester);
          await tester.tap(find.byType(WalletBottomAction));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          Navigator.of(tester.element(find.byType(WalletCardPinSheet)))
              .pop('123456');
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          h.sdk.fee = '0.002';
          h.client.requests.last.complete({
            ...response,
            'quote': {'buyAmount': '4699999', 'minBuyAmount': '4600000'},
            'transactionFee': '0.002',
          });
          await h.flush(tester);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          // Both changed limits must be accepted before any hardware action.
          expect(h.sdk.lastIntent!['minBuyAmount'], '4600000');
          expect(find.text('Confirm swap changes'), findsOneWidget);
          expect(
            find.textContaining('Previous minimum: 4.7 USDT'),
            findsOneWidget,
          );
          expect(find.textContaining('New minimum: 4.6 USDT'), findsOneWidget);
          expect(find.text('Confirm updated network fee'), findsNothing);
          var signingAttempts = 0;
          const nfcChannel = MethodChannel('com.huaxin.wallet.qwold/nfc');
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            nfcChannel,
            (_) async {
              signingAttempts++;
              throw PlatformException(code: 'NFC_CANCELLED');
            },
          );
          addTearDown(
            () => tester.binding.defaultBinaryMessenger
                .setMockMethodCallHandler(nfcChannel, null),
          );
          await tester.tap(find.text(accept ? 'Confirm' : 'Cancel'));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          // Price and fee increases were accepted together, never in sequence.
          expect(find.text('Confirm updated network fee'), findsNothing);
          expect(signingAttempts, accept ? 1 : 0);
          expect(h.action(tester).onPressed, isNotNull);
          expect(h.sdk.calls, 2);
          expect(h.client.requests, hasLength(2));
          expect(tester.takeException(), isNull);
          await h.close(tester);
        },
      );
    }
    testWidgets('compact swap and formatted fee fit one screen: $platform', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      final h = await _Harness.open(tester, platform);
      h.sdk.fee = '0.00003333997642905';
      await h.mount(tester, buySymbol: 'SHIB', locale: const Locale('en'));
      h.client.requests.single.complete({
        ...response,
        'quote': {'buyAmount': '966311810000', 'minBuyAmount': '956648690000'},
      });
      await h.flush(tester);
      expect(find.text('≈ 966,311.81'), findsOneWidget);
      expect(find.text('0.00003334 ETH'), findsOneWidget);
      expect(find.text('956,648.69 SHIB'), findsOneWidget);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        0,
      );
      expect(h.action(tester).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      await h.close(tester);
    });
    testWidgets(
      'prepared quote follows live theme on narrow screens: $platform',
      (tester) async {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = await _Harness.open(tester, platform);
        await h.mount(tester);
        h.client.requests.single.complete(response);
        await h.flush(tester);
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .maxScrollExtent,
          0,
        );
        final controller =
            h.container.read(appThemeProvider.notifier) as _ThemeController;
        for (final choice in [
          AppThemeChoice.dark,
          AppThemeChoice.light,
          AppThemeChoice.dark,
        ]) {
          controller.choose(choice);
          await tester.pumpAndSettle();
          final light = choice == AppThemeChoice.light;
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            Color(light ? 0xFFF4F4F4 : 0xFF0B0B0B),
          );
          expect(
            tester.widget<Text>(find.text('≈ 4.8')).style!.color,
            Color(light ? 0xFF000000 : 0xFFF5F5F5),
          );
          final card = tester.widget<Container>(
            find
                .ancestor(
                  of: find.text('≈ 4.8'),
                  matching: find.byType(Container),
                )
                .first,
          );
          expect(
            (card.decoration! as BoxDecoration).color,
            Color(light ? 0xFFFFFFFF : 0xFF181818),
          );
          expect(find.text('4.7 USDT'), findsOneWidget);
          expect(h.action(tester).light, light);
          expect(h.action(tester).subdued, isTrue);
          expect(h.action(tester).onPressed, isNotNull);
          final style = tester
              .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
                find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .last
              .value;
          expect(
            style.systemNavigationBarIconBrightness,
            light ? Brightness.dark : Brightness.light,
          );
          expect(tester.takeException(), isNull);
        }
        expect(h.client.requests, hasLength(1));
        await h.close(tester);
      },
    );
    testWidgets('wallet read failure is reloaded on retry: $platform', (
      tester,
    ) async {
      final h = await _Harness.open(tester, platform);
      h.storage.failOnce = true;
      await h.mount(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(h.client.requests, isEmpty);
      await tester.tap(find.text('重试'));
      await h.flush(tester);
      expect(h.client.requests, hasLength(1));
      h.client.requests.single.complete(response);
      await h.flush(tester);
      expect(h.storage.reads, 2);
      expect(h.action(tester).onPressed, isNotNull);
      await h.close(tester);
    });
    testWidgets('unavailable service blocks signing and can retry: $platform', (
      tester,
    ) async {
      final h = await _Harness.open(tester, platform);
      await h.mount(tester);
      h.client.requests.single.completeError(
        const ZeroXSwapException(
          'Node swap build API request failed',
          code: 'SWAP_SERVICE_UNAVAILABLE',
        ),
      );
      await h.flush(tester);
      expect(find.text('兑换服务暂时不可用，请稍后重试。'), findsOneWidget);
      expect(h.action(tester).onPressed, isNull);
      expect(h.sdk.calls, 0);
      await tester.tap(find.text('重试'));
      await h.flush(tester);
      h.client.requests.last.complete(response);
      await h.flush(tester);
      expect(h.action(tester).onPressed, isNotNull);
      await h.close(tester);
    });
    testWidgets(
      'server timeout ends loading and isolates old response from retry: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(tester);
        expect(h.client.requests, hasLength(1));
        await tester.pump(const Duration(seconds: 46));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('准备兑换超时，请检查网络连接后重试。'), findsOneWidget);
        expect(h.action(tester).onPressed, isNull);
        await tester.tap(find.text('重试'));
        await h.flush(tester);
        expect(h.client.requests, hasLength(2));
        h.client.requests.first.complete(response);
        await h.flush(tester);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(h.registry.calls, 0);
        h.client.requests.last.complete(response);
        await h.flush(tester);
        expect(h.registry.calls, 1);
        expect(h.sdk.calls, 1);
        expect(h.action(tester).onPressed, isNotNull);
        await h.close(tester);
      },
    );
    testWidgets(
      'stalled verification ends loading and cannot overwrite retry: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        h.sdk.pending = Completer<Map<String, Object?>>();
        await h.mount(tester);
        h.client.requests.single.complete(response);
        await h.flush(tester);
        expect(h.sdk.calls, 1);
        await tester.pump(const Duration(seconds: 46));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await tester.tap(find.text('重试'));
        await h.flush(tester);
        final old = h.sdk.pending!;
        h.sdk.pending = null;
        h.client.requests.last.complete(response);
        await h.flush(tester);
        expect(h.action(tester).onPressed, isNotNull);
        old.complete({
          'rawTx': {},
          'signDataHex': 'INVALID',
          'transactionFee': '1000',
        });
        await h.flush(tester);
        expect(h.action(tester).onPressed, isNotNull);
        expect(
          find.byKey(const Key('swap-preparation-error-reason')),
          findsNothing,
        );
        await h.close(tester);
      },
    );
    testWidgets(
      'page disposal prevents follow-up work from late response: $platform',
      (tester) async {
        final h = await _Harness.open(tester, platform);
        await h.mount(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        h.client.requests.single.complete(response);
        await h.flush(tester);
        expect(h.registry.calls, 0);
        expect(h.sdk.calls, 0);
        expect(tester.takeException(), isNull);
        await h.close(tester);
      },
    );
  }
}

class _Harness {
  _Harness(this.database, this.platform);
  final WalletDatabase database;
  final TargetPlatform platform;
  final storage = _Storage();
  final client = _SwapClient();
  final registry = _Registry();
  final sdk = _Sdk();
  Object? fundingError;
  int fundingChecks = 0;
  final fundingContracts = <String>[];
  late ProviderContainer container;
  static Future<_Harness> open(
    WidgetTester tester,
    TargetPlatform platform,
  ) async {
    sqfliteFfiInit();
    final database = (await tester.runAsync(
      () => WalletDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      ),
    ))!;
    await tester.runAsync(
      () => WalletRepository(database.database).save(
        WalletRecord(
          id: 'swap-test',
          cardType: WalletCardType.singleNonce,
          publicKeyHex: 'public-key',
          createdAt: DateTime(2026),
          isCurrent: true,
        ),
      ),
    );
    return _Harness(database, platform);
  }

  Future<void> mount(
    WidgetTester tester, {
    String buySymbol = 'USDT',
    Locale locale = const Locale('zh'),
    int chainId = 1,
    bool solana = false,
    bool sellIsNative = true,
    bool buyIsNative = false,
    bool maximum = false,
  }) async {
    await tester.runAsync(() async {
      await AddressRepository(database.database).upsert(
        AddressRecord(
          walletId: 'swap-test',
          tokenCode: solana ? 'SOLANA' : 'EVM:$chainId',
          network: WalletNetwork.mainnet,
          address: 'sender',
          addressType: AddressType.defaultAddress,
        ),
      );
    });
    container = ProviderContainer(
      overrides: [
        swapSettlementRepositoryProvider.overrideWith(
          (ref) async =>
              _Funding(CacheRepository(database.database), (contract) {
                fundingChecks++;
                fundingContracts.add(contract);
                if (fundingError != null) throw fundingError!;
              }),
        ),
        appThemeProvider.overrideWith(_ThemeController.new),
        walletDatabaseProvider.overrideWith((ref) async => database),
        secureStorageProvider.overrideWithValue(storage),
        zeroXSwapClientProvider.overrideWithValue(client),
        zeroXSettlerRegistryClientProvider.overrideWithValue(registry),
        blockchainSdkApiProvider.overrideWithValue(BlockchainSdkApi(sdk)),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(platform: platform),
          home: CrossChainSwapConfirmScreen(
            originChainId: chainId,
            providerChainId: solana ? 501 : chainId,
            provider: '0x',
            originCrossChainId: solana ? '999999999991' : '$chainId',
            destinationChainId: solana ? '999999999991' : '$chainId',
            originChainName: chainId == 56 ? 'BNB Chain' : 'Ethereum',
            destinationChainName: chainId == 56 ? 'BNB Chain' : 'Ethereum',
            originNativeSymbol: solana
                ? 'SOL'
                : chainId == 56
                ? 'BNB'
                : 'ETH',
            sellToken: solana
                ? (sellIsNative
                      ? 'So11111111111111111111111111111111111111111'
                      : 'So11111111111111111111111111111111111111112')
                : '0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
            buyToken: buyIsNative
                ? 'So11111111111111111111111111111111111111111'
                : 'USDT',
            sellIsNative: sellIsNative,
            buyIsNative: buyIsNative,
            sellSymbol: solana
                ? (sellIsNative ? 'SOL' : 'WSOL')
                : chainId == 56
                ? 'BNB'
                : 'ETH',
            buySymbol: buySymbol,
            sellDecimals: 18,
            buyDecimals: 6,
            sellAmount: '2000000000000000',
            sellAmountDisplay: '0.002',
            nativeMaximumBalanceLimit: maximum ? '9000000000000000' : null,
            previewBuyAmountDisplay: '4.8',
            originAddress: 'sender',
            destinationAddress: 'sender',
            sourceBalance: 0.009,
          ),
        ),
      ),
    );
    await flush(tester);
  }

  Future<void> flush(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }

  WalletBottomAction action(WidgetTester tester) =>
      tester.widget(find.byType(WalletBottomAction));
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.runAsync(database.close);
  }
}

class _Storage implements SecureStorage {
  bool failOnce = false;
  int reads = 0;
  @override
  Future<Uint8List?> read(String key) async {
    reads++;
    if (failOnce) {
      failOnce = false;
      throw StateError('temporarily unavailable');
    }
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'secp256k1AppShares': <String, Object?>{},
          'appSharesLeHex': <String, Object?>{},
          'secp256k1PublicKeyHex': 'public-key',
          'publicKeyHex': 'public-key',
        }),
      ),
    );
  }

  @override
  Future<void> write(String key, Uint8List value) async {}
  @override
  Future<void> delete(String key) async {}
  @override
  Future<bool> containsKey(String key) async => true;
}

class _SwapClient extends ZeroXSwapClient {
  _SwapClient() : super(baseUri: Uri.parse('https://unused.invalid'));
  final requests = <Completer<Map<String, Object?>>>[];
  final maximumRequests = <Completer<Map<String, Object?>>>[];
  final maximumLimits = <String>[];
  @override
  Future<Map<String, Object?>> maximumNativeSwap({
    required String originChainId,
    required String destinationChainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String originAddress,
    required String destinationAddress,
    String provider = 'auto',
  }) {
    maximumLimits.add(sellAmount);
    final result = Completer<Map<String, Object?>>();
    maximumRequests.add(result);
    return result.future;
  }

  final slippages = <int>[];
  final requestTokens = <({String sell, String buy})>[];
  @override
  Future<Map<String, Object?>> prepareSolanaSwap({
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
    int slippageBps = 100,
  }) => prepareSwap(
    chainId: 501,
    sellToken: sellToken,
    buyToken: buyToken,
    sellAmount: sellAmount,
    taker: taker,
    provider: '0x',
    slippageBps: slippageBps,
  );
  @override
  Future<Map<String, Object?>> prepareSwap({
    required int chainId,
    required String sellToken,
    required String buyToken,
    required String sellAmount,
    required String taker,
    required String provider,
    int slippageBps = 100,
  }) {
    final result = Completer<Map<String, Object?>>();
    requests.add(result);
    slippages.add(slippageBps);
    requestTokens.add((sell: sellToken, buy: buyToken));
    return result.future;
  }
}

class _Registry extends ZeroXSettlerRegistryClient {
  int calls = 0;
  @override
  Future<Map<String, Object?>> verify({
    required int chainId,
    required Map<String, Object?> transaction,
  }) async {
    calls++;
    return {
      'chainId': '$chainId',
      'blockNumber': '0x100',
      'current': transaction['to'],
    };
  }
}

class _Sdk implements BlockchainSdkTransport {
  int calls = 0;
  String fee = '0.001';
  Map<Object?, Object?>? lastIntent;
  Completer<Map<String, Object?>>? pending;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls++;
    lastIntent = request!['intent'] as Map;
    if (lastIntent!['chainCode'] != 'SOLANA') {
      expect(lastIntent!['zeroXSettlerRegistry'], isNotNull);
    }
    return pending?.future ?? {...verified, 'transactionFee': fee};
  }
}

class _ThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
  void choose(AppThemeChoice choice) => state = choice;
}

class _Funding extends SwapSettlementRepository {
  _Funding(CacheRepository cache, this.check)
    : super(cache, Uri.parse('http://localhost'));
  final void Function(String) check;
  @override
  Future<void> validateFunding({
    required String walletId,
    required String network,
    required String chainCode,
    required String address,
    required String contract,
    required String sellAmount,
    required int sellDecimals,
    required String fee,
  }) async => check(contract);
}
