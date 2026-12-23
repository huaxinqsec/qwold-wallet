import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/wallet/domain/market_quote.dart';

double? earnPositionUsd(EarnPosition position, Map<String, Object?> quotes) {
  final price = walletMarketQuoteNumber(
    walletAssetMarketQuote(
      quotes,
      symbol: position.asset.symbol,
      isToken: true,
      chainCode: 'EVM:${position.asset.networkId}',
      contractAddress: position.asset.address,
    )?['usd'],
  );
  final amount = double.tryParse(position.balance);
  final value = price != null && amount != null ? price * amount : null;
  return value != null && value.isFinite && value >= 0 ? value : null;
}
