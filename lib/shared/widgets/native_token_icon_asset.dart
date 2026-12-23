/// Empty artwork must stay absent so WalletTokenIcon can resolve bundled icons.
String? walletTokenLocalAsset(String icon) {
  final source = icon.trim();
  if (source.isEmpty || source.startsWith('http')) return null;
  return source.startsWith('assets/') ? source : 'assets/native_wallet/$source';
}

String? nativeTokenIconAsset(String symbol, [String icon = '']) {
  const icons = {
    'BTC': 'btc_icon.png',
    'ETH': 'eth_icon.png',
    'FB': 'fb_icon.png',
    'TRX': 'trx_icon.png',
    'TRON': 'trx_icon.png',
    'BNB': 'bnb_icon.png',
    'SOL': 'sol_icon.png',
    'XLM': 'stellar_network_icon.png',
    'STELLAR': 'stellar_network_icon.png',
    'XRP': 'xrp_network_icon.png',
    'RIPPLE': 'xrp_network_icon.png',
    'ATOM': 'atom_icon.svg',
    'COSMOS': 'atom_icon.svg',
    'SUI': 'sui_icon.png',
    'POL': 'pol_6000_new.png',
    'POLYGON': 'pol_6000_new.png',
    'USDT': 'usdt_icon.png',
    'USDC': 'usdc_icon.png',
    'USDG': 'usdg_icon.png',
  };
  final local = icons[symbol.trim().toUpperCase()];
  if (local != null) return 'assets/native_wallet/$local';
  const urlIcons = {
    'https://www.okx.com/cdn/assets/imgs/221/981829683E838EC1.png':
        'stellar_network_icon.png',
    'https://www.okx.com/cdn/announce/20230419/1681875637926ca623341-1b36-4572-b1f7-8132abf5aa38.png':
        'xrp_network_icon.png',
  };
  final urlIcon = urlIcons[icon.split('?').first];
  if (urlIcon != null) return 'assets/native_wallet/$urlIcon';
  if (icon.startsWith('assets/')) return icon;
  if (Uri.tryParse(icon)?.hasScheme ?? false) return null;
  if (icon.endsWith('.png') || icon.endsWith('.svg')) {
    return 'assets/native_wallet/$icon';
  }
  return null;
}
