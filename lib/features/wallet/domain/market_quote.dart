import 'asset_display.dart';

Map<String, Object?>? walletMarketQuote(
  Map<String, Object?> quotes,
  String symbol,
) {
  final keys = <String>[symbol.trim().toLowerCase()];
  if (symbol.trim().toUpperCase() == 'BNB') keys.add('binancecoin');
  if (symbol.trim().toUpperCase() == 'ETH') keys.add('ethereum');
  if (symbol.trim().toUpperCase() == 'BTC') keys.add('bitcoin');
  for (final key in keys) {
    final value =
        quotes[key] ??
        quotes.entries
            .where((entry) => entry.key.toLowerCase() == key)
            .firstOrNull
            ?.value;
    if (value is Map) return Map<String, Object?>.from(value);
  }
  return null;
}

/// Tokens use their own symbol, except canonical WSOL, redeemable 1:1 for SOL.
/// Resolve that identity by chain and case-sensitive mint, never symbol alone.
Map<String, Object?>? walletAssetMarketQuote(
  Map<String, Object?> quotes, {
  required String symbol,
  required bool isToken,
  String? nativeSymbol,
  String? chainCode,
  String? contractAddress,
}) {
  if (isToken) {
    // Gate's GRAM quote belongs to TON's native coin, not a same-symbol token.
    if (symbol.trim().toUpperCase() == 'GRAM') return null;
    final isWrappedSol =
        const {'SOL', 'SOLANA'}.contains(chainCode?.trim().toUpperCase()) &&
        contractAddress?.trim() ==
            'So11111111111111111111111111111111111111112';
    final quote = walletMarketQuote(quotes, isWrappedSol ? 'SOL' : symbol);
    final usd = walletMarketQuoteNumber(quote?['usd']);
    return usd != null && usd.isFinite && usd > 0 ? quote : null;
  }
  if (isTonNativeAsset(
    chainCode: chainCode ?? '',
    symbol: symbol,
    isToken: false,
  )) {
    return walletMarketQuote(quotes, 'GRAM');
  }
  return walletMarketQuote(quotes, symbol) ??
      walletMarketQuote(quotes, nativeSymbol ?? symbol);
}

double? walletMarketQuoteNumber(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

double walletUsdPrice({
  required Map<String, Object?> quotes,
  required String symbol,
  required double fallback,
}) =>
    walletMarketQuoteNumber(walletMarketQuote(quotes, symbol)?['usd']) ??
    fallback;
