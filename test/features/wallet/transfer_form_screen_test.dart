import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/address_risk_client.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'APT shortage blocks continue and retry restores real estimate: $platform',
      (tester) async {
        final fee = _AptosFeeClient();
        const asset = TransferFormAsset(
          symbol: 'USDC',
          chainCode: 'APTOS',
          network: 'testnet',
          networkName: 'Aptos',
          networkSymbol: 'APT',
          senderAddress: 'owner',
          balance: 20,
          decimals: 6,
          isToken: true,
          contractAddress: '0xmetadata',
        );
        await tester.pumpWidget(
          _testApp(asset, platform: platform, feeClient: fee),
        );
        await tester.pumpAndSettle();
        expect(find.text('APT 余额不足，无法支付网络手续费。请补充 APT 后重试。'), findsOneWidget);
        expect(find.text('网络费预估失败'), findsNothing);
        expect(find.text('≈0 APT'), findsNothing);
        expect(find.text('— APT'), findsOneWidget);
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'recipient');
        await tester.enterText(fields.at(1), '1');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('transfer-continue-button')),
              )
              .onPressed,
          isNull,
        );
        fee.funded = true;
        final retry = find.byKey(const Key('transfer-retry-fee-button'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.text('— APT'), findsNothing);
        expect(find.text('≈0.00045 APT'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('transfer-continue-button')),
              )
              .onPressed,
          isNotNull,
        );
        expect(fee.calls, 2);
        expect(fee.senders, everyElement('owner'));
      },
    );
  }
  test(
    'only explicit gas-payer shortage is classified as native fee shortage',
    () {
      expect(
        isInsufficientNativeFeeError(
          const WalletServerBuildException(
            'INSUFFICIENT_BALANCE_FOR_TRANSACTION_FEE',
          ),
        ),
        isTrue,
      );
      expect(
        isInsufficientNativeFeeError(Exception('insufficient token balance')),
        isFalse,
      );
      expect(isInsufficientNativeFeeError(Exception('HTTP 503')), isFalse);
      expect(
        isInsufficientNativeFeeError(
          Exception('BELOW_MIN_TRANSACTION_GAS_UNITS'),
        ),
        isFalse,
      );
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'USDC with absent artwork uses the bundled image across chains: $platform',
      (tester) async {
        for (final chain in ['SOLANA', 'SUI', 'TRON', 'EVM:1', 'EVM:56']) {
          final token = TransferFormAsset(
            symbol: 'USDC',
            chainCode: chain,
            networkName: chain,
            networkSymbol: chain,
            senderAddress: 'owner',
            balance: 20,
            decimals: 6,
            isToken: true,
            contractAddress: 'contract',
            primaryAsset: walletTokenLocalAsset(''),
          );
          await tester.pumpWidget(_testApp(token, platform: platform));
          await tester.pumpAndSettle();
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is AssetImage &&
                  (widget.image as AssetImage).assetName ==
                      'assets/native_wallet/usdc_icon.png',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('native EVM artwork renders locally on $platform', (
      tester,
    ) async {
      for (final entry in [
        ('1', 'ETH', 'eth_icon.png'),
        ('11155111', 'ETH', 'eth_icon.png'),
        ('42161', 'ETH', 'eth_icon.png'),
        ('10', 'ETH', 'eth_icon.png'),
        ('8453', 'ETH', 'eth_icon.png'),
        ('59144', 'ETH', 'eth_icon.png'),
        ('534352', 'ETH', 'eth_icon.png'),
        ('324', 'ETH', 'eth_icon.png'),
        ('81457', 'ETH', 'eth_icon.png'),
        ('1101', 'ETH', 'eth_icon.png'),
        ('34443', 'ETH', 'eth_icon.png'),
        ('7777777', 'ETH', 'eth_icon.png'),
        ('169', 'ETH', 'eth_icon.png'),
        ('56', 'BNB', 'bnb_icon.png'),
        ('204', 'BNB', 'bnb_icon.png'),
        ('137', 'POL', 'pol_6000_new.png'),
      ]) {
        final asset = TransferFormAsset(
          symbol: entry.$2,
          chainCode: 'EVM:${entry.$1}',
          networkName: 'Network display name',
          networkSymbol: entry.$2,
          senderAddress: '0x1234',
          balance: 1,
          decimals: 18,
          primaryAsset: 'assets/native_wallet/',
          primaryUrl: 'https://example.invalid/unavailable.png',
        );
        await tester.pumpWidget(_testApp(asset, platform: platform));
        await tester.pumpAndSettle();
        final icon = tester.widget<WalletTokenIcon>(
          find.byType(WalletTokenIcon),
        );
        expect(icon.primaryAsset, 'assets/native_wallet/${entry.$3}');
        expect(icon.primaryUrl, isNull);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Image &&
                widget.image is AssetImage &&
                (widget.image as AssetImage).assetName == icon.primaryAsset,
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        expect(asset.primaryUrl, 'https://example.invalid/unavailable.png');
        expect(asset.primaryAsset, 'assets/native_wallet/');
      }
    });
  }

  test('contract token and unsupported native artwork stay unchanged', () {
    for (final entry in [('ETH', true), ('AVAX', false), ('MNT', false)]) {
      final asset = TransferFormAsset(
        symbol: entry.$1,
        networkName: 'Network',
        networkSymbol: entry.$1,
        senderAddress: '0x1234',
        balance: 1,
        decimals: 18,
        isToken: entry.$2,
        primaryAsset: 'assets/custom.png',
        primaryUrl: 'https://example.invalid/custom.png',
      );
      expect(asset.displayPrimaryAsset, asset.primaryAsset);
      expect(asset.displayPrimaryUrl, asset.primaryUrl);
    }
  });

  test('only amounts above the displayed balance are rejected', () {
    expect(exceedsSpendableBalance(amount: 877.0, balance: 877.1841), isFalse);
    expect(exceedsSpendableBalance(amount: 877.2, balance: 877.1841), isTrue);
    expect(
      exceedsSpendableBalance(amount: 2.2684, balance: 2.26848656),
      isFalse,
    );
    expect(
      exceedsSpendableBalance(amount: 2.2683, balance: 2.26848656),
      isFalse,
    );
    expect(
      exceedsSpendableBalance(amount: 877.1841, balance: 877.1841),
      isFalse,
    );
  });

  test('native amount near the balance switches to maximum transfer', () {
    expect(
      shouldUseMaximumNativeTransfer(
        amount: 2.2684,
        balance: 2.26848656,
        networkFee: 0.000005,
        reserveAmount: 0.0001,
        isToken: false,
      ),
      isTrue,
    );
    expect(
      shouldUseMaximumNativeTransfer(
        amount: 2.2683,
        balance: 2.26848656,
        networkFee: 0.000005,
        reserveAmount: 0.0001,
        isToken: false,
      ),
      isFalse,
    );
    expect(
      shouldUseMaximumNativeTransfer(
        amount: 2.2684,
        balance: 2.26848656,
        networkFee: 0.000005,
        reserveAmount: 0.0001,
        isToken: true,
      ),
      isFalse,
    );
  });

  test('prewarm amount matches native eight-decimal truncation', () {
    expect(prewarmTransferAmount(0.123456789, 8), 0.06172839);
    expect(prewarmTransferAmount(10, 8), 0.1);
    expect(prewarmTransferAmount(0.5, 0), 0);
    expect(prewarmTransferAmount(2, 0), 1);
  });

  test('maximum amount never rounds above the precise balance', () {
    expect(maximumTransferAmountText(0.000112889), '0.00011288');
    expect(maximumTransferAmountText(1.234567891), '1.23456789');
    expect(maximumTransferAmountText(1.2), '1.2');
  });

  test('rounds network fees for display without hiding tiny fees', () {
    expect(formatNetworkFee(0.0000002449668), '0.00000024');
    expect(formatNetworkFee(0.0000000252), '0.00000003');
    expect(formatNetworkFee(0.000000000000021), '<0.00000001');
    expect(formatNetworkFee(0.00045), '0.00045');
  });

  test('does not expose binary floating-point tails in network fees', () {
    expect(formatNetworkFee(3.0558), '3.0558');
    expect(formatNetworkFee(1.26e-7), '0.00000013');
    expect(formatNetworkFee(1200.0), '1200');
  });

  test('only balance-related prewarm failures are user-visible', () {
    expect(isBalanceRelatedFeeError(Exception('insufficient balance')), isTrue);
    expect(
      isBalanceRelatedFeeError(Exception('TRON validation error')),
      isFalse,
    );
  });

  testWidgets(
    'mainnet next checks recipient; cancel keeps transfer form usable',
    (tester) async {
      final risk = _RiskClient();
      const transfer = TransferFormAsset(
        symbol: 'ETH',
        networkName: 'ETHEREUM',
        networkSymbol: 'ETH',
        senderAddress: '0x1234',
        balance: 2,
        decimals: 18,
      );
      await tester.pumpWidget(_testApp(transfer, riskClient: risk));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('transfer-recipient-field')),
        '0xabcd',
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(
        find.byKey(const Key('transfer-amount-field')),
        '0.1',
      );
      await tester.pumpAndSettle();
      final next = find.byKey(const Key('transfer-continue-button'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(risk.address, '0xabcd');
      expect(find.byType(AlertDialog), findsOneWidget);
      final cancel = find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          )
          .first;
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  const asset = TransferFormAsset(
    symbol: 'ETH',
    networkName: 'ETHEREUM',
    networkSymbol: 'ETH',
    senderAddress: '0x1234',
    balance: 1.234567891,
    decimals: 18,
    primaryAsset: 'assets/native_wallet/eth_icon.png',
    estimatedNetworkFee: 0.00045,
  );
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'input menus survive repeated opening and field switches on $platform',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => switch (call.method) {
            'Clipboard.hasStrings' => {'value': true},
            'Clipboard.getData' => {'text': '0.25'},
            _ => null,
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });
        await tester.pumpWidget(
          _testApp(asset, platform: platform, supportsSystemContextMenu: true),
        );
        await tester.pumpAndSettle();
        final recipient = find.byKey(const Key('transfer-recipient-field'));
        final amount = find.byKey(const Key('transfer-amount-field'));
        await tester.enterText(recipient, '0xabcd');

        for (final field in [recipient, amount, recipient, amount]) {
          await tester.ensureVisible(field);
          await tester.tap(field);
          await tester.pumpAndSettle();
          final state = tester.state<EditableTextState>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          );
          for (var opening = 0; opening < 2; opening++) {
            state.showToolbar();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
            expect(find.byType(SystemContextMenu), findsNothing);
          }
        }

        final amountState = tester.state<EditableTextState>(
          find.descendant(of: amount, matching: find.byType(EditableText)),
        );
        final paste = amountState.contextMenuButtonItems.singleWhere(
          (item) => item.type == ContextMenuButtonType.paste,
        );
        paste.onPressed!();
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(amount).controller!.text, '0.25');
        expect(tester.widget<TextField>(recipient).controller!.text, '0xabcd');
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant({platform}),
    );

    testWidgets('theme switch keeps recipient, amount and fee on $platform', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          appThemeProvider.overrideWith(_FormThemeController.new),
          walletServerBuildClientProvider.overrideWithValue(_FeeClient()),
          blockchainSdkApiProvider.overrideWithValue(
            BlockchainSdkApi(_AddressTransport()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light.copyWith(platform: platform),
            home: const TransferFormScreen(asset: asset),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '0xrecipient');
      await tester.enterText(fields.at(1), '0.25');
      await tester.pumpAndSettle();
      final controller =
          container.read(appThemeProvider.notifier) as _FormThemeController;
      for (final choice in [AppThemeChoice.dark, AppThemeChoice.light]) {
        controller.choose(choice);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(fields.at(0)).controller!.text,
          '0xrecipient',
        );
        expect(tester.widget<TextField>(fields.at(1)).controller!.text, '0.25');
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          choice == AppThemeChoice.light
              ? const Color(0xFFF4F4F4)
              : const Color(0xFF0B0B0B),
        );
        expect(
          tester.widget<TextField>(fields.at(1)).keyboardAppearance,
          choice == AppThemeChoice.light ? Brightness.light : Brightness.dark,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('uses the native SDK chain codes for ETH and SOL', () {
    expect(sdkChainCode('ETH', 'ETH'), 'EVM');
    expect(sdkChainCode('ETHEREUM', 'ETH'), 'EVM');
    expect(sdkChainCode('', 'ETH'), 'EVM');
    expect(sdkChainCode('BSC', 'BNB'), 'BSC');
    expect(sdkChainCode('BNB', 'BNB'), 'BSC');
    expect(sdkChainCode('EVM:8453', 'ETH'), 'EVM');
    expect(sdkChainCode('42161', 'ETH'), 'EVM');
    expect(sdkChainCode('ARB_ETH', 'ETH'), 'EVM');
    expect(sdkChainCode('OP_ETH', 'ETH'), 'EVM');
    expect(sdkChainCode('BASE_ETH', 'ETH'), 'EVM');
    expect(sdkChainCode('POL', 'POL'), 'EVM');
    expect(sdkChainCode('TRON', 'TRX'), 'tron');
    expect(sdkChainCode('TRX', 'TRX'), 'tron');
    expect(sdkChainCode('SOLANA', 'SOL'), 'SOLANA');
    expect(sdkChainCode('', 'SOL'), 'SOLANA');
  });

  test('normalizes EVM chain ids for L2 aliases', () {
    expect(sdkChainId('ARB_ETH', 'ETH', null), '42161');
    expect(sdkChainId('OP_ETH', 'ETH', null), '10');
    expect(sdkChainId('BASE_ETH', 'ETH', null), '8453');
    expect(sdkChainId('EVM:534352', 'ETH', null), '534352');
    expect(sdkChainId('ETH', 'ETH', '8453'), '8453');
    expect(sdkChainId('ethereum', 'USDC', '1', network: 'testnet'), '11155111');
    expect(sdkChainId('EVM:1', 'ETH', null, network: 'testnet'), '11155111');
    expect(sdkChainId('ethereum', 'USDC', '1', network: 'mainnet'), '1');
    expect(sdkChainId('ethereum', 'PVC', null, network: 'mainnet'), '1');
    expect(sdkChainId('ETH', 'ETH', null, network: 'testnet'), '11155111');
  });

  test('card signing algorithm uses normalized chain aliases', () {
    for (final chain in const [
      ('ETH', 'ETH'),
      ('BSC', 'BNB'),
      ('EVM:8453', 'ETH'),
      ('42161', 'ETH'),
      ('TRON', 'TRX'),
      ('BTC', 'BTC'),
    ]) {
      expect(usesSecp256k1CardSigning(chain.$1, chain.$2), isTrue);
    }
    for (final chain in const [
      ('SOL', 'SOL'),
      ('APT', 'APT'),
      ('SUI', 'SUI'),
      ('NEAR', 'NEAR'),
      ('TON', 'TON'),
      ('STELLAR', 'XLM'),
      ('CARDANO', 'ADA'),
    ]) {
      expect(usesSecp256k1CardSigning(chain.$1, chain.$2), isFalse);
    }
  });

  test('EVM broadcast hex matches the native adapter contract', () {
    for (final chainCode in const ['ethereum', 'BSC', 'EVM', 'FLOW']) {
      expect(normalizeCardBroadcastHex(chainCode, 'A1B2'), '0xA1B2');
      expect(normalizeCardBroadcastHex(chainCode, '0xa1b2'), '0xa1b2');
    }
    expect(normalizeCardBroadcastHex('tron', 'A1B2'), 'A1B2');
    expect(normalizeCardBroadcastHex('BITCOIN', 'A1B2'), 'A1B2');
  });

  test('SUI uses the signing payload built by the server', () {
    expect(usesServerBuiltSigningPayload('SUI'), isTrue);
    expect(usesServerBuiltSigningPayload(' sui '), isTrue);
    expect(usesServerBuiltSigningPayload('SOLANA'), isFalse);
    expect(usesServerBuiltSigningPayload('ethereum'), isFalse);
  });

  testWidgets('renders the native transfer form and validates amount', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp(asset));
    await tester.pumpAndSettle();

    expect(find.text('\u53d1\u9001 ETH'), findsOneWidget);
    expect(find.text('Ethereum'), findsOneWidget);
    expect(find.text('转账资产'), findsOneWidget);
    expect(find.text('\u63a5\u6536\u5730\u5740'), findsOneWidget);
    expect(find.text('\u8f6c\u8d26\u989d'), findsOneWidget);
    expect(find.text('\u53ef\u7528\uff1a 1.23456789 ETH'), findsOneWidget);
    expect(
      find.text('\u7f51\u7edc\u8d39\u7528\uff08\u9884\u4f30\uff09'),
      findsOneWidget,
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '0xabcd');
    await tester.enterText(fields.at(1), '2');
    await tester.pump();
    expect(
      find.text('\u8d85\u8fc7\u6700\u5927\u8f6c\u8d26\u989d'),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.widgetWithText(FilledButton, '\u6700\u5927'),
    );
    await tester.tap(find.widgetWithText(FilledButton, '\u6700\u5927'));
    await tester.pump();
    expect(
      tester.widget<TextField>(fields.at(1)).controller?.text,
      '1.23456789',
    );
    expect(
      find.text('\u8d85\u8fc7\u6700\u5927\u8f6c\u8d26\u989d'),
      findsNothing,
    );

    await tester.enterText(fields.at(1), '1');
    await tester.pump();
    expect(
      find.text('\u8d85\u8fc7\u6700\u5927\u8f6c\u8d26\u989d'),
      findsNothing,
    );

    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('transfer-continue-button')),
    );
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('displays Ripple as the XRP network name', (tester) async {
    const xrpAsset = TransferFormAsset(
      symbol: 'XRP',
      chainCode: 'XRP',
      networkName: 'XRP',
      networkSymbol: 'XRP',
      senderAddress: 'rsWNRGF5SCWFuyLhLJtx9hGQwVsfBMLxnv',
      balance: 10,
      decimals: 6,
    );

    await tester.pumpWidget(_testApp(xrpAsset));
    await tester.pumpAndSettle();

    expect(find.text('Ripple'), findsOneWidget);
  });

  testWidgets('focuses amount input when tapped', (tester) async {
    await tester.pumpWidget(_testApp(asset));
    await tester.pumpAndSettle();

    final amountFieldFinder = find.byKey(const Key('transfer-amount-field'));
    await tester.ensureVisible(amountFieldFinder);
    await tester.pumpAndSettle();
    final amountField = tester.widget<TextField>(amountFieldFinder);
    expect(amountField.focusNode?.hasFocus, isFalse);
    final gesture = await tester.startGesture(
      tester.getCenter(amountFieldFinder),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(amountField.focusNode?.hasFocus, isTrue);
  });

  testWidgets('shows the complete idle form on one phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_testApp(asset));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable.first).position.maxScrollExtent,
      0,
    );
    final tip = find.text('请确认接收地址正确，转账一旦发出将无法撤销。');
    final action = find.byKey(const Key('transfer-continue-button'));
    expect(
      tester.getBottomRight(tip).dy,
      lessThan(tester.getTopLeft(action).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps own-address and async invalid-address warnings', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp(asset));
    await tester.pumpAndSettle();
    final recipient = find.byKey(const Key('transfer-recipient-field'));
    await tester.enterText(recipient, asset.senderAddress);
    await tester.pumpAndSettle();
    expect(find.text('您正在向自己的地址发送代币'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('transfer-continue-button')),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(recipient, 'invalid');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('请输入有效的ETHEREUM地址'), findsOneWidget);
    await tester.enterText(recipient, '0xabcd');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('请输入有效的ETHEREUM地址'), findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'small screen, large text and keyboard remain usable on $platform',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          _testApp(
            asset,
            platform: platform,
            textScale: 1.6,
            reduceMotion: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final amount = find.byKey(const Key('transfer-amount-field'));
        await tester.ensureVisible(amount);
        await tester.tap(amount);
        await tester.enterText(amount, '99999999999999');
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final action = find.byKey(const Key('transfer-continue-button'));
        expect(tester.getBottomRight(action).dy, lessThanOrEqualTo(360));
        await tester.ensureVisible(find.text('超过最大转账额'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('请确认接收地址正确，转账一旦发出将无法撤销。'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Widget _testApp(
  TransferFormAsset asset, {
  TargetPlatform platform = TargetPlatform.android,
  double textScale = 1,
  bool reduceMotion = false,
  bool supportsSystemContextMenu = false,
  AddressRiskClient? riskClient,
  WalletServerBuildClient? feeClient,
}) => ProviderScope(
  overrides: [
    walletServerBuildClientProvider.overrideWithValue(
      feeClient ?? _FeeClient(),
    ),
    if (riskClient != null)
      addressRiskClientProvider.overrideWithValue(riskClient),
    blockchainSdkApiProvider.overrideWithValue(
      BlockchainSdkApi(_AddressTransport()),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.light.copyWith(platform: platform),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: reduceMotion,
        supportsShowingSystemContextMenu: supportsSystemContextMenu,
      ),
      child: child!,
    ),
    home: TransferFormScreen(asset: asset),
  ),
);

class _FeeClient extends WalletServerBuildClient {
  _FeeClient() : super(baseUri: Uri.parse('https://example.invalid'));

  @override
  Future<Map<String, Object?>> estimateFee(
    Map<String, Object?> request,
  ) async => {'transactionFee': 0.00045};
}

class _AddressTransport implements BlockchainSdkTransport {
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async => {'data': request?['address'] != 'invalid'};
}

class _FormThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}

class _RiskClient extends AddressRiskClient {
  _RiskClient() : super(baseUri: Uri.parse('https://example.invalid'));
  String? address;
  @override
  Future<Map<String, Object?>> check({
    required String network,
    required String code,
    required String chainId,
    required String address,
  }) async {
    this.address = address;
    return {
      'status': 'checked',
      'risks': ['phishing_activities'],
    };
  }
}

class _AptosFeeClient extends WalletServerBuildClient {
  _AptosFeeClient() : super(baseUri: Uri.parse('https://example.invalid'));
  bool funded = false;
  int calls = 0;
  final senders = <Object?>[];
  @override
  Future<Map<String, Object?>> estimateFee(Map<String, Object?> request) async {
    calls++;
    senders.add(request['senderAddr']);
    if (!funded) {
      throw const WalletServerBuildException(
        'INSUFFICIENT_BALANCE_FOR_TRANSACTION_FEE',
      );
    }
    return {'transactionFee': 0.00045};
  }
}
