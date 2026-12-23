String canonicalWalletChainCode(String value) {
  final code = value.trim().toUpperCase();
  if (code.isEmpty) return '';
  if (code.startsWith('EVM:')) {
    final chainId = code.substring(4);
    return chainId.isEmpty ? code : 'EVM:$chainId';
  }
  if (RegExp(r'^\d+$').hasMatch(code)) return 'EVM:$code';
  if (code == 'EVM') return 'EVM:1';

  return switch (code) {
    'BITCOIN' => 'BTC',
    'ETH' || 'ETHEREUM' => 'EVM:1',
    'BNB' || 'BNB CHAIN' || 'BINANCE' || 'BINANCE SMART CHAIN' => 'BSC',
    'TRX' => 'TRON',
    'XLM' => 'STELLAR',
    'SOL' => 'SOLANA',
    'ADA' => 'CARDANO',
    'APT' => 'APTOS',
    'SUI' => 'SUI',
    'TON' => 'TON',
    'ATOM' => 'COSMOS',
    'BCH' => 'BCH',
    'BSV' => 'BSV',
    'BELL' => 'BELL',
    'DOGECOIN' => 'DOGE',
    'LITECOIN' => 'LTC',
    'RIPPLE' => 'XRP',
    'FRACTAL BITCOIN' => 'FB',
    'AVALANCHE' => 'AVAX',
    'MANTLE' => 'MNT',
    'ARBITRUM' => 'EVM:42161',
    'POL' || 'POLYGON' => 'EVM:137',
    'STX' => 'STACKS',
    'NEAR PROTOCOL' => 'NEAR',
    final value => value,
  };
}

bool walletChainCodesEquivalent(String left, String right) {
  final canonicalLeft = canonicalWalletChainCode(left);
  final canonicalRight = canonicalWalletChainCode(right);
  if (canonicalLeft == canonicalRight) return true;

  // Native symbols identify the chain when the server returns a symbol
  // instead of its canonical chain code.
  return switch ((canonicalLeft, canonicalRight)) {
    ('ETH', 'EVM:1') ||
    ('EVM:1', 'ETH') ||
    ('ETH', 'EVM:11155111') ||
    ('EVM:11155111', 'ETH') ||
    ('EVM:1', 'EVM:11155111') ||
    ('EVM:11155111', 'EVM:1') => true,
    ('BTC', 'BITCOIN') || ('BITCOIN', 'BTC') => true,
    ('BSC', 'EVM:56') || ('EVM:56', 'BSC') => true,
    ('EVM:137', 'POL') || ('POL', 'EVM:137') => true,
    _ => false,
  };
}

String walletNativeSymbolForChain(String value) {
  final code = canonicalWalletChainCode(value);
  return switch (code) {
    'BTC' => 'BTC',
    'EVM:1' || 'ETH' => 'ETH',
    'BSC' || 'EVM:56' => 'BNB',
    'TRON' => 'TRX',
    'SOLANA' => 'SOL',
    'CARDANO' => 'ADA',
    'APTOS' => 'APT',
    'STELLAR' => 'XLM',
    'STACKS' => 'STX',
    'DOGE' => 'DOGE',
    'LTC' => 'LTC',
    'XRP' => 'XRP',
    'COSMOS' => 'ATOM',
    'BITCOIN CASH' => 'BCH',
    'BITCOIN SV' => 'BSV',
    'BELL' => 'BELL',
    'NEAR' => 'NEAR',
    'SUI' => 'SUI',
    'TON' => 'TON',
    'FRACTAL BITCOIN' => 'FB',
    'AVALANCHE' => 'AVAX',
    'MANTLE' => 'MNT',
    'EVM:137' => 'POL',
    'EVM:5000' => 'MNT',
    'EVM:42161' || 'EVM:10' || 'EVM:8453' => 'ETH',
    'FLOW' || 'FLOW EVM TESTNET' => 'FLOW',
    final value => value,
  };
}

String walletNativeAssetIdentity(String chainCode, String symbol) =>
    '${canonicalWalletChainCode(chainCode)}|${symbol.trim().toUpperCase()}';
