/// Presentation only: stored asset identities and signing symbols stay unchanged.
bool isTonNativeAsset({
  required String chainCode,
  required String symbol,
  required bool isToken,
}) =>
    !isToken &&
    const {'TON', 'TONCOIN'}.contains(chainCode.trim().toUpperCase()) &&
    const {'TON', 'TONCOIN', 'GRAM'}.contains(symbol.trim().toUpperCase());

String walletAssetDisplaySymbol({
  required String chainCode,
  required String symbol,
  required bool isToken,
}) => isTonNativeAsset(chainCode: chainCode, symbol: symbol, isToken: isToken)
    ? 'GRAM'
    : symbol;
