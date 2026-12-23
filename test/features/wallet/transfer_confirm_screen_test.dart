import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/features/wallet/presentation/transfer_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: ThemeData(platform: platform),
                home: TransferConfirmScreen(
                  asset: token,
                  recipient: 'recipient',
                  amount: 1,
                  networkFee: 0.001,
                ),
              ),
            ),
          );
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

  const asset = TransferFormAsset(
    symbol: 'ETH',
    networkName: 'Ethereum',
    networkSymbol: 'ETH',
    senderAddress: '0x1234567890abcdef',
    balance: 1.5,
    decimals: 18,
    usd: 2500,
  );

  test('converts a SUI gas budget from MIST without losing precision', () {
    expect(suiGasBudgetToFeeText('5000000'), '0.005');
    expect(suiGasBudgetToFeeText('1'), '0.000000001');
    expect(() => suiGasBudgetToFeeText('0'), throwsFormatException);
  });

  test('XRP verification uses the fee confirmed by the user', () {
    expect(
      transactionVerificationMaximumFee(
        chainCode: 'XRP',
        confirmedFee: 0.000012,
        serverFee: '10',
      ),
      '0.000012',
    );
    expect(
      transactionVerificationMaximumFee(
        chainCode: 'ethereum',
        confirmedFee: 0.000012,
        serverFee: '0.00002',
      ),
      '0.00002',
    );
  });

  test('rejects token transfers without a contract address', () {
    const invalidToken = TransferFormAsset(
      symbol: 'BTT',
      chainCode: 'TRON',
      networkName: 'Tron',
      networkSymbol: 'TRX',
      senderAddress: 'TAEEr9NQiypGnHLWSNjDjmaFUKooq6mmaL',
      balance: 121546.817,
      decimals: 18,
      isToken: true,
    );

    expect(() => validateTokenContractAddress(invalidToken), throwsStateError);
  });

  test(
    'uses chain names for confirmation labels while keeping fee symbols',
    () {
      const tronAsset = TransferFormAsset(
        symbol: 'USDT',
        chainCode: 'TRX',
        networkName: 'TRX',
        networkSymbol: 'TRX',
        senderAddress: 'TExample',
        balance: 1,
        decimals: 6,
        isToken: true,
        contractAddress: 'TContract',
      );

      expect(transferConfirmNetworkName(tronAsset), 'Tron');
      expect(tronAsset.networkSymbol, 'TRX');
    },
  );

  testWidgets('renders the native confirmation transfer hierarchy', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const TransferConfirmScreen(
            asset: asset,
            recipient: '0xabcdef1234567890',
            amount: 0.5,
            networkFee: 0.0004,
          ),
        ),
      ),
    );

    expect(find.text('确认发送'), findsOneWidget);
    expect(find.text('发送'), findsOneWidget);
    expect(find.text('至'), findsOneWidget);
    expect(find.text('从'), findsOneWidget);
    expect(find.text('预估网络费'), findsOneWidget);
    expect(find.text('0.5 ETH'), findsOneWidget);
    expect(find.text('≈ \$1250'), findsOneWidget);
    expect(find.text('0xabcdef1234567890'), findsOneWidget);
    expect(find.text('0x123...bcdef'), findsOneWidget);
    expect(find.text('确认'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows the shared top tip after copying an address', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const TransferConfirmScreen(
            asset: asset,
            recipient: '0xabcdef1234567890',
            amount: 0.5,
            networkFee: 0.0004,
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.content_copy).first);
    await tester.idle();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('wallet_top_tip')), findsOneWidget);
    expect(find.text('地址已复制'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
  });
}
