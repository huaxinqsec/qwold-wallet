import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/features/wallet/data/native_management_catalog.dart';

const walletDefaultAssetSymbols = [
  'USDT',
  'USDC',
  'BTC',
  'ETH',
  'SOL',
  'BNB',
  'TRX',
];

class AssetSelectionRepository {
  const AssetSelectionRepository(this._cache);

  final CacheRepository _cache;

  String _key(String walletId, String network) =>
      'selected_assets:$walletId:$network';

  Future<Set<String>?> get(String walletId, String network) async {
    final value = await _cache.get(_key(walletId, network));
    if (value is! List) return null;
    return value
        .map((item) => normalizeAssetSelectionId(item.toString()))
        .toSet();
  }

  Future<void> save(String walletId, String network, Set<String> selected) =>
      _cache.put(
        _key(walletId, network),
        selected.map(normalizeAssetSelectionId).toSet().toList(growable: false),
      );
}

String assetSelectionId(String chainCode, String symbol) =>
    '${_canonicalSelectionChain(chainCode)}|${symbol.trim().toUpperCase()}';

String normalizeAssetSelectionId(String id) {
  final separator = id.contains('|')
      ? id.lastIndexOf('|')
      : id.lastIndexOf('-');
  if (separator <= 0 || separator == id.length - 1) {
    return id.trim().toUpperCase();
  }
  return assetSelectionId(
    id.substring(0, separator),
    id.substring(separator + 1),
  );
}

String _canonicalSelectionChain(String value) {
  final code = value.trim().toUpperCase();
  if (code.startsWith('EVM:')) return code.substring(4);
  return switch (code) {
    'BNB' ||
    'BNB CHAIN' ||
    'BINANCE SMART CHAIN' ||
    'BIANECE SMART CHAIN' => 'BSC',
    'SOL' => 'SOLANA',
    'TRX' => 'TRON',
    'ETHEREUM' => 'ETH',
    'ADA' => 'CARDANO',
    'APT' || 'APTOS' => 'APTOS',
    'BITCOIN' => 'BTC',
    'DOGECOIN' => 'DOGE',
    'LITECOIN' => 'LTC',
    'NEAR PROTOCOL' => 'NEAR',
    'STX' => 'STACKS',
    'RIPPLE' => 'XRP',
    'XLM' => 'STELLAR',
    'POL' || 'POLYGON' => '137',
    _ => code,
  };
}

Set<String> balancedAssetSelectionIds(
  List<AddressRecord> addresses,
  List<Map<String, dynamic>> rawCatalog,
  WalletNetwork network,
) {
  final catalog = mergeNativeManagementCatalog(rawCatalog, network);
  final selected = <String>{};
  for (final address in addresses.where((item) => item.balance > 0)) {
    final coin = nativeManagementCoinForChain(catalog, address.tokenCode);
    if (coin == null) continue;
    final symbol = address.addressType == AddressType.contract
        ? address.symbol.trim()
        : coin['symbol']?.toString().trim() ?? '';
    if (symbol.isEmpty) continue;
    selected.add(
      assetSelectionId(
        nativeManagementCatalogChainCode(coin['chainId'].toString()),
        symbol,
      ),
    );
  }
  return selected;
}
