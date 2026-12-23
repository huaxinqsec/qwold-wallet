import 'dart:async';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/data/transaction_history_repository.dart';
import 'package:qwold/features/wallet/presentation/transaction_history_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native history artwork is bound to chain identity, not remote metadata',
    () {
      for (final (chain, symbol, file) in [
        ('Bitcoin', 'BTC', 'btc_icon.png'),
        ('BTC', 'BTC', 'btc_icon.png'),
        ('Ethereum', 'ETH', 'eth_icon.png'),
        ('Solana', 'SOL', 'sol_icon.png'),
        ('Tron', 'TRX', 'trx_icon.png'),
        ('BNB Chain', 'BNB', 'bnb_icon.png'),
        ('Sui', 'SUI', 'sui_icon.png'),
      ]) {
        final record = _iconRecord(
          chain: chain,
          symbol: symbol,
          contract: null,
        ).copyWith(iconUrl: 'https://example.com/usdt.png');
        final expected = 'assets/native_wallet/$file';
        final resolved = resolvedTransactionRecordIcon(
          record,
          [
            AddressRecord(
              walletId: 'wallet',
              tokenCode: chain,
              network: WalletNetwork.mainnet,
              address: 'wallet-address',
              addressType: AddressType.defaultAddress,
              symbol: symbol,
              logoUrl: 'https://example.com/usdt.png',
            ),
          ],
          {symbol: 'https://example.com/usdt.png'},
        );
        expect(resolved, expected, reason: chain);
        expect(transactionHistoryAssetIcon(record), expected, reason: chain);
        expect(
          transactionHistoryAssetIcon(record.copyWith(iconUrl: resolved)),
          expected,
        );
      }
    },
  );

  test(
    'contract BTC retains its token artwork instead of the native chain icon',
    () {
      final record = _iconRecord(
        chain: 'Ethereum',
        symbol: 'BTC',
      ).copyWith(iconUrl: 'https://example.com/wrapped-btc.png');
      expect(transactionRecordNativeIcon(record), isNull);
      expect(
        transactionHistoryAssetIcon(record),
        'https://example.com/wrapped-btc.png',
      );
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('BTC uses bundled Bitcoin artwork on $platform', (
      tester,
    ) async {
      final record = _iconRecord(
        chain: 'Bitcoin',
        symbol: 'BTC',
        contract: null,
      ).copyWith(iconUrl: 'https://example.com/usdt.png');
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
            body: WalletTokenIcon(
              primaryAsset: transactionHistoryAssetIcon(record),
              primarySymbol: record.displaySymbol,
              size: 40,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      expect(
        image.image,
        isA<AssetImage>().having(
          (image) => image.assetName,
          'assetName',
          'assets/native_wallet/btc_icon.png',
        ),
      );
      expect(find.byKey(const Key('wallet-token-network-badge')), findsNothing);
    });
  }

  test(
    'unknown token history never inherits a chain or same-name contract icon',
    () {
      for (final chain in [
        'Ethereum',
        'Tron',
        'Solana',
        'Arbitrum',
        'BNB Chain',
      ]) {
        final record = _iconRecord(chain: chain, symbol: 'PVC');
        expect(
          transactionRecordTokenIcon(record, const [], {
            chain.toUpperCase(): 'eth_icon.png',
            'PVC': 'https://example.com/unrelated-pvc.png',
          }),
          isNull,
        );
        expect(transactionHistoryAssetIcon(record), isNull);
      }
      final record = _iconRecord(chain: 'Ethereum', symbol: 'PVC');
      final assets = [
        const AddressRecord(
          walletId: 'wallet',
          tokenCode: 'ETH',
          network: WalletNetwork.mainnet,
          address: 'wallet-address',
          addressType: AddressType.contract,
          symbol: 'PVC',
          contractAddress: '0xother',
          logoUrl: 'eth_icon.png',
        ),
        const AddressRecord(
          walletId: 'wallet',
          tokenCode: 'ETH',
          network: WalletNetwork.testnet,
          address: 'wallet-address',
          addressType: AddressType.contract,
          symbol: 'PVC',
          contractAddress: '0xcontract',
          logoUrl: 'eth_icon.png',
        ),
      ];
      expect(transactionRecordTokenIcon(record, assets), isNull);
      expect(
        transactionRecordNetworkIcon(record, const {'ETH': 'eth_icon.png'}),
        'eth_icon.png',
      );
    },
  );

  test('token history retains its own icon and native history retains ETH', () {
    final record = _iconRecord(chain: 'Ethereum', symbol: 'PVC');
    final icon = transactionRecordTokenIcon(record, const [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'ETH',
        network: WalletNetwork.mainnet,
        address: 'wallet-address',
        addressType: AddressType.contract,
        symbol: 'PVC',
        contractAddress: '0xCONTRACT',
        logoUrl: 'https://example.com/pvc.png',
      ),
    ]);
    expect(icon, 'https://example.com/pvc.png');
    expect(transactionHistoryAssetIcon(record.copyWith(iconUrl: icon)), icon);
    expect(
      transactionHistoryAssetIcon(
        _iconRecord(chain: 'Ethereum', symbol: 'USDT'),
      ),
      'assets/native_wallet/usdt_icon.png',
    );
    expect(
      transactionHistoryAssetIcon(
        _iconRecord(chain: 'Ethereum', symbol: 'ETH', contract: null),
      ),
      'assets/native_wallet/eth_icon.png',
    );
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'PVC uses its P placeholder and a separate ETH badge on $platform',
      (tester) async {
        final record = _iconRecord(chain: 'Ethereum', symbol: 'PVC');
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Scaffold(
              body: WalletTokenIcon(
                primaryAsset: transactionHistoryAssetIcon(record),
                primarySymbol: record.displaySymbol,
                secondaryAsset: transactionRecordNetworkIcon(record, const {
                  'ETH': 'assets/native_wallet/eth_icon.png',
                }),
                secondarySymbol: 'ETH',
                size: 40,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('P'), findsOneWidget);
        final badge = find.byKey(const Key('wallet-token-network-badge'));
        expect(badge, findsOneWidget);
        expect(find.byType(Image), findsOneWidget);
        expect(
          find.descendant(of: badge, matching: find.byType(Image)),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test('history fee and total values are rounded for display only', () {
    expect(compactCryptoText('0.0000002449668'), '0.00000024');
    expect(compactCryptoText('0.0002700252'), '0.00027003');
    expect(compactCryptoText('3.055800000000000072'), '3.0558');
    expect(compactCryptoText('0.0000000001'), '<0.00000001');
  });

  test('Tron token history uses the matching asset icon', () {
    const transaction = TransactionRecord(
      id: '1',
      chain: 'Tron',
      network: 'mainnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'JUST',
      symbol: 'JST',
      amount: '1',
      gasFee: '1',
      totalAmount: '1',
      contractAddress: 'contract',
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 0,
      confirmed: true,
    );
    const assets = [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'TRX',
        network: WalletNetwork.mainnet,
        address: 'wallet-address',
        addressType: AddressType.contract,
        contractAddress: 'contract',
        symbol: 'JST',
        logoUrl: 'https://example.com/jst.png',
      ),
    ];

    expect(
      transactionRecordTokenIcon(transaction, assets),
      'https://example.com/jst.png',
    );
  });

  test('Flow EVM testnet history uses the matching asset icon', () {
    const transaction = TransactionRecord(
      id: '1',
      chain: 'Flow EVM Testnet',
      network: 'testnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'Flow',
      symbol: 'FLOW',
      amount: '1',
      gasFee: '0.001',
      totalAmount: '1.001',
      contractAddress: null,
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 0,
      confirmed: true,
    );
    const assets = [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'FLOW',
        network: WalletNetwork.testnet,
        address: 'wallet-address',
        addressType: AddressType.defaultAddress,
        name: 'Flow',
        symbol: 'FLOW',
        logoUrl: 'https://example.com/flow.png',
      ),
    ];

    expect(
      transactionRecordTokenIcon(transaction, assets),
      'https://example.com/flow.png',
    );
  });

  test('Flow history uses the asset list catalog icon', () {
    const transaction = TransactionRecord(
      id: '1',
      chain: 'Flow EVM Testnet',
      network: 'testnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'Flow',
      symbol: 'FLOW',
      amount: '1',
      gasFee: '0.001',
      totalAmount: '1.001',
      contractAddress: null,
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 0,
      confirmed: true,
    );
    const assets = [
      AddressRecord(
        walletId: 'wallet',
        tokenCode: 'FLOW',
        network: WalletNetwork.testnet,
        address: 'wallet-address',
        addressType: AddressType.defaultAddress,
        name: 'Flow',
        symbol: 'FLOW',
        logoUrl: 'https://example.com/old-flow.png',
      ),
    ];

    expect(
      transactionRecordTokenIcon(transaction, assets, const {
        'FLOW': 'https://example.com/asset-list-flow.png',
      }),
      'https://example.com/asset-list-flow.png',
    );
  });

  test('Aptos token history uses the Aptos network icon', () {
    const transaction = TransactionRecord(
      id: '1',
      chain: 'Aptos',
      network: 'mainnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'USD Coin',
      symbol: 'USDC',
      amount: '1',
      gasFee: '0.001',
      totalAmount: '1.001',
      contractAddress: '0xa::coin::USDC',
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 0,
      confirmed: true,
    );

    expect(
      transactionRecordNetworkIcon(transaction, const {
        'APT': 'https://example.com/aptos.png',
      }),
      'https://example.com/aptos.png',
    );
  });

  test('Aptos native history prefers the asset catalog icon', () {
    const transaction = TransactionRecord(
      id: '1',
      chain: 'Aptos',
      network: 'testnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'Aptos Coin',
      symbol: 'APT',
      amount: '10',
      gasFee: '0',
      totalAmount: '10',
      contractAddress: '',
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 1,
      confirmed: true,
      iconUrl: 'apt_icon.png',
    );

    expect(
      resolvedTransactionRecordIcon(transaction, const [], const {
        'APT': 'https://example.com/assets-table-aptos.png',
      }),
      'https://example.com/assets-table-aptos.png',
    );
  });

  test('contract history uses native fee symbols across supported chains', () {
    final cases = <String, String>{
      'Solana': 'SOL',
      'Aptos': 'APT',
      'Sui': 'SUI',
      'Ethereum': 'ETH',
      'BNB Chain': 'BNB',
      'Tron': 'TRX',
      'TON': 'TON',
      'Cardano': 'ADA',
      'XRP': 'XRP',
      'Stellar': 'XLM',
      'Flow': 'FLOW',
      'Flow EVM Testnet': 'FLOW',
      'Cosmos': 'ATOM',
      'Bitcoin Cash': 'BCH',
      'Bitcoin SV': 'BSV',
      'Bell': 'BELL',
      'Bitcoin': 'BTC',
      'Dogecoin': 'DOGE',
      'Litecoin': 'LTC',
      'Near': 'NEAR',
      'Stacks': 'STX',
      'Fractal Bitcoin': 'FB',
      'Polygon': 'POL',
      'Arbitrum': 'ETH',
      'EVM:56': 'BNB',
      'EVM:137': 'POL',
      'EVM:42161': 'ETH',
      'Avalanche': 'AVAX',
      'Mantle': 'MNT',
      'EVM:999999': 'EVM:999999',
    };

    for (final entry in cases.entries) {
      final transaction = TransactionRecord(
        id: entry.key,
        chain: entry.key,
        network: 'mainnet',
        sendAddress: 'from',
        toAddress: 'to',
        walletId: 'wallet',
        tokenName: 'USD Coin',
        symbol: 'USDC',
        amount: '1',
        gasFee: '0.001',
        totalAmount: '1',
        contractAddress: 'token-contract',
        sendTime: 0,
        successed: true,
        txid: 'txid',
        direction: 0,
        confirmed: true,
      );

      expect(transactionHistoryFeeSymbol(transaction), entry.value);
    }
  });

  test(
    'native history keeps the transferred native symbol as the fee symbol',
    () {
      const transaction = TransactionRecord(
        id: 'native',
        chain: 'Solana',
        network: 'mainnet',
        sendAddress: 'from',
        toAddress: 'to',
        walletId: 'wallet',
        tokenName: 'Solana',
        symbol: 'SOL',
        amount: '1',
        gasFee: '0.000005',
        totalAmount: '1.000005',
        contractAddress: null,
        sendTime: 0,
        successed: true,
        txid: 'txid',
        direction: 0,
        confirmed: true,
      );

      expect(transactionHistoryFeeSymbol(transaction), 'SOL');
    },
  );

  test('history amounts always expose transfer direction', () {
    const sent = TransactionRecord(
      id: 'sent',
      chain: 'Ethereum',
      network: 'mainnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'USD Coin',
      symbol: 'USDC',
      amount: '1.25000000',
      gasFee: '0.001',
      totalAmount: '1.251',
      contractAddress: 'contract',
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 0,
      confirmed: true,
    );
    const received = TransactionRecord(
      id: 'received',
      chain: 'Ethereum',
      network: 'mainnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'USD Coin',
      symbol: 'USDC',
      amount: '-2.5',
      gasFee: '0',
      totalAmount: '2.5',
      contractAddress: 'contract',
      sendTime: 0,
      successed: true,
      txid: 'txid',
      direction: 1,
      confirmed: true,
    );

    expect(transactionHistorySignedAmount(sent), '-1.25');
    expect(transactionHistorySignedAmount(received), '+2.5');
    expect(transactionHistoryDisplayAmount(sent), '-1.25 USDC');
    expect(transactionHistoryDisplayAmount(received), '+2.5 USDC');
    expect(transactionHistoryNetworkName(sent), 'Ethereum');
  });

  testWidgets('history timestamp follows the active locale', (tester) async {
    final timestamp = DateTime(2026, 10, 8, 15, 3).millisecondsSinceEpoch;
    String? englishTimestamp;
    String? chineseTimestamp;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            englishTimestamp = transactionHistoryFormattedTimestamp(
              context,
              timestamp,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            chineseTimestamp = transactionHistoryFormattedTimestamp(
              context,
              timestamp,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(englishTimestamp, isNotNull);
    expect(chineseTimestamp, isNotNull);
    expect(englishTimestamp, isNot(chineseTimestamp));
  });

  test('XRP history uses the correct network explorer', () {
    const mainnet = TransactionRecord(
      id: '1',
      chain: 'XRP',
      network: 'mainnet',
      sendAddress: 'from',
      toAddress: 'to',
      walletId: 'wallet',
      tokenName: 'XRP',
      symbol: 'XRP',
      amount: '1',
      gasFee: '0.000012',
      totalAmount: '1.000012',
      contractAddress: '',
      sendTime: 0,
      successed: true,
      txid: 'ABC123',
      direction: 0,
      confirmed: true,
    );

    expect(
      transactionExplorerUrl(mainnet),
      'https://livenet.xrpl.org/transactions/ABC123',
    );
    expect(
      transactionExplorerUrl(
        TransactionRecord(
          id: mainnet.id,
          chain: mainnet.chain,
          network: 'testnet',
          sendAddress: mainnet.sendAddress,
          toAddress: mainnet.toAddress,
          walletId: mainnet.walletId,
          tokenName: mainnet.tokenName,
          symbol: mainnet.symbol,
          amount: mainnet.amount,
          gasFee: mainnet.gasFee,
          totalAmount: mainnet.totalAmount,
          contractAddress: mainnet.contractAddress,
          sendTime: mainnet.sendTime,
          successed: mainnet.successed,
          txid: mainnet.txid,
          direction: mainnet.direction,
          confirmed: mainnet.confirmed,
        ),
      ),
      'https://testnet.xrpl.org/transactions/ABC123',
    );
  });

  testWidgets('initial load uses the pull refresh indicator', (tester) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TransactionHistoryScreen(refreshSignal: 1)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('history uses a page title instead of direction tabs', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: TransactionHistoryScreen()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Transaction History'), findsOneWidget);
    expect(find.text('All'), findsNothing);
    expect(find.text('Sent'), findsNothing);
    expect(find.text('Received'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pull refresh only shows the floating refresh indicator', (
    tester,
  ) async {
    final pendingDatabase = Completer<WalletDatabase>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TransactionHistoryScreen()),
        ),
      ),
    );

    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(const Duration(milliseconds: 1501));
    await tester.pump(const Duration(milliseconds: 1501));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

TransactionRecord _iconRecord({
  required String chain,
  required String symbol,
  String? contract = '0xcontract',
}) => TransactionRecord(
  id: 'icon',
  chain: chain,
  network: 'mainnet',
  sendAddress: 'from',
  toAddress: 'to',
  walletId: 'wallet',
  tokenName: symbol,
  symbol: symbol,
  amount: '1000000',
  gasFee: '0',
  totalAmount: '1000000',
  contractAddress: contract,
  sendTime: 0,
  successed: true,
  txid: 'txid',
  direction: 1,
  confirmed: true,
);
