import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/wallet/domain/post_transfer_refresh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native asset identity ignores address differences on the same chain',
    () {
      expect(
        walletNativeAssetIdentity('bitcoin', 'btc'),
        walletNativeAssetIdentity('BTC', 'BTC'),
      );
    },
  );

  test('post-transfer chain refresh matches EVM storage and catalog ids', () {
    expect(walletChainCodesMatch('42161', 'EVM:42161'), isTrue);
    expect(walletChainCodesMatch('8453', 'EVM:8453'), isTrue);
    expect(walletChainCodesMatch('42161', 'EVM:10'), isFalse);
  });

  test('Solana native balance matches SOL and SOLANA chain aliases', () {
    expect(walletChainCodesMatch('SOL', 'SOLANA'), isTrue);
    final record = walletServerAssetRecord(
      records: [
        _balance(
          chainCode: 'SOLANA',
          symbol: 'SOL',
          balance: '0.001',
          address: '37hRG3KFxZLenACkbHb8CGxyKQnHhTRBW6y31UA57ywb',
        ),
      ],
      chainCode: 'SOL',
      address: '37hRG3KFxZLenACkbHb8CGxyKQnHhTRBW6y31UA57ywb',
      symbol: 'SOL',
      isToken: false,
    );

    expect(record?.balance, '0.001');
  });
  test('post-transfer chain refresh preserves balances from other chains', () {
    final merged = mergePostTransferChainBalances(
      existing: [
        _balance(chainCode: 'TRON', symbol: 'TRX', balance: '100'),
        _balance(chainCode: 'SOLANA', symbol: 'SOL', balance: '5'),
        _balance(chainCode: 'ETH', symbol: 'ETH', balance: '2'),
      ],
      refreshed: [_balance(chainCode: 'SOLANA', symbol: 'SOL', balance: '4')],
      chainCode: 'SOLANA',
    );

    expect(merged.map((record) => record.symbol), ['TRX', 'ETH', 'SOL']);
    expect(merged.last.balance, '4');
  });

  test('empty chain refresh clears stale records for that chain only', () {
    final merged = mergePostTransferChainBalances(
      existing: [
        _balance(chainCode: 'EVM:1', symbol: 'ETH', balance: '2'),
        _balance(
          chainCode: 'EVM:1',
          symbol: 'ETHG',
          balance: '2000000',
          assetType: 'TOKEN',
          contractAddress: '0xspam',
        ),
        _balance(chainCode: 'SOLANA', symbol: 'SOL', balance: '1'),
      ],
      refreshed: const [],
      chainCode: 'EVM:1',
    );

    expect(merged.map((record) => record.symbol), ['SOL']);
  });

  test('post-transfer chain refresh recognizes native chain aliases', () {
    final merged = mergePostTransferChainBalances(
      existing: [
        _balance(chainCode: 'BSC', symbol: 'BNB', balance: '3'),
        _balance(chainCode: 'BTC', symbol: 'BTC', balance: '1'),
      ],
      refreshed: [_balance(chainCode: 'BNB', symbol: 'BNB', balance: '2')],
      chainCode: 'BSC',
    );

    expect(merged.map((record) => record.symbol), ['BTC', 'BNB']);
    expect(merged.last.balance, '2');
  });

  test('post-transfer chain refresh recognizes Ethereum EVM storage code', () {
    expect(walletChainCodesMatch('ETH', 'EVM:1'), isTrue);
    expect(walletChainCodesMatch('ETHEREUM', 'EVM:1'), isTrue);
  });

  test('precise post-transfer refresh preserves other chain tokens', () {
    final existing = [
      _balance(chainCode: 'EVM:1', symbol: 'ETH', balance: '2'),
      _balance(
        chainCode: 'EVM:1',
        symbol: 'USDC',
        balance: '100',
        assetType: 'TOKEN',
        contractAddress: '0xusdc',
      ),
      _balance(
        chainCode: 'EVM:1',
        symbol: 'USDT',
        balance: '50',
        assetType: 'TOKEN',
        contractAddress: '0xusdt',
      ),
    ];
    final merged = mergePostTransferAssetBalances(
      existing: existing,
      refreshed: [
        _balance(chainCode: 'EVM:1', symbol: 'ETH', balance: '1.99'),
        _balance(
          chainCode: 'EVM:1',
          symbol: 'USDC',
          balance: '90',
          assetType: 'TOKEN',
          contractAddress: '0xusdc',
        ),
      ],
    );

    expect(merged, hasLength(3));
    expect(merged.singleWhere((item) => item.symbol == 'USDT').balance, '50');
    expect(merged.singleWhere((item) => item.symbol == 'USDC').balance, '90');
    expect(merged.singleWhere((item) => item.symbol == 'ETH').balance, '1.99');
  });

  test('server asset matching follows chain, address, and asset identity', () {
    final records = [
      _balance(
        chainCode: 'TRON',
        symbol: 'TRX',
        balance: '977.6268',
        address: 'TWallet',
      ),
      _balance(
        chainCode: 'SOLANA',
        symbol: 'SOL',
        balance: '3.909963',
        address: 'SolWallet',
      ),
    ];

    final trx = walletServerAssetRecord(
      records: records,
      chainCode: 'TRX',
      address: 'TWallet',
      symbol: 'TRX',
      isToken: false,
    );

    expect(trx?.balance, '977.6268');
  });

  test('server token matching requires the transferred contract', () {
    final records = [
      _balance(
        chainCode: 'TRON',
        symbol: 'USDT',
        balance: '940.65',
        address: 'TWallet',
        assetType: 'TOKEN',
        contractAddress: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
      ),
      _balance(
        chainCode: 'TRON',
        symbol: 'USDT',
        balance: '12',
        address: 'TWallet',
        assetType: 'TOKEN',
        contractAddress: 'TOtherContract',
      ),
    ];

    final usdt = walletServerAssetRecord(
      records: records,
      chainCode: 'TRON',
      address: 'TWallet',
      symbol: 'USDT',
      isToken: true,
      contractAddress: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
    );

    expect(usdt?.balance, '940.65');
  });

  test('post-transfer chain total does not replace the wallet total', () {
    final total = walletTotalAfterBalanceRefresh(
      existingTotalUsd: 1449.73,
      refreshedTotalUsd: 450.13,
      chainCode: 'SOLANA',
    );

    expect(total, 1449.73);
  });

  test('displayed wallet total follows valued asset balances', () {
    final total = walletDisplayedTotalUsd(
      assets: const [(balance: 2.0, usd: 3000.0), (balance: 100.0, usd: 1.0)],
    );

    expect(total, 6100);
  });

  test('displayed wallet total excludes unpriced balances', () {
    final total = walletDisplayedTotalUsd(
      assets: const [(balance: 2.0, usd: 0.0)],
    );

    expect(total, 0);
  });
}

WalletAssetBalanceRecord _balance({
  required String chainCode,
  required String symbol,
  required String balance,
  String? address,
  String assetType = 'NATIVE',
  String? contractAddress,
}) => WalletAssetBalanceRecord(
  chainCode: chainCode,
  network: 'mainnet',
  address: address ?? '$chainCode-address',
  assetType: assetType,
  symbol: symbol,
  balance: balance,
  status: 'SUCCESS',
  contractAddress: contractAddress,
);
