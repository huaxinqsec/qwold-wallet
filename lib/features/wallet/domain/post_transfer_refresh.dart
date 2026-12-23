import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';

class PostTransferRefreshRequest {
  const PostTransferRefreshRequest({
    required this.chainCode,
    required this.address,
    this.assetContractAddress,
    this.assetBalanceBefore,
  });

  final String chainCode;
  final String address;
  final String? assetContractAddress;
  final double? assetBalanceBefore;
}

class WalletSubmittedSignal {
  const WalletSubmittedSignal({required this.id, required this.refreshRequest});

  final int id;
  final PostTransferRefreshRequest refreshRequest;
}

List<WalletAssetBalanceRecord> mergePostTransferChainBalances({
  required List<WalletAssetBalanceRecord> existing,
  required List<WalletAssetBalanceRecord> refreshed,
  required String chainCode,
}) {
  return List.unmodifiable([
    ...existing.where(
      (record) => !walletChainCodesMatch(record.chainCode, chainCode),
    ),
    ...refreshed,
  ]);
}

List<WalletAssetBalanceRecord> mergePostTransferAssetBalances({
  required List<WalletAssetBalanceRecord> existing,
  required List<WalletAssetBalanceRecord> refreshed,
}) {
  if (refreshed.isEmpty) return List.unmodifiable(existing);
  bool sameAsset(
    WalletAssetBalanceRecord left,
    WalletAssetBalanceRecord right,
  ) =>
      walletChainCodesMatch(left.chainCode, right.chainCode) &&
      left.address.trim().toLowerCase() == right.address.trim().toLowerCase() &&
      left.assetType.trim().toUpperCase() ==
          right.assetType.trim().toUpperCase() &&
      (left.contractAddress ?? '').trim().toLowerCase() ==
          (right.contractAddress ?? '').trim().toLowerCase();

  return List.unmodifiable([
    ...existing.where(
      (record) => !refreshed.any((updated) => sameAsset(record, updated)),
    ),
    ...refreshed,
  ]);
}

bool walletChainCodesMatch(String left, String right) {
  return walletChainCodesEquivalent(left, right);
}

WalletAssetBalanceRecord? walletServerAssetRecord({
  required Iterable<WalletAssetBalanceRecord> records,
  required String chainCode,
  required String address,
  required String symbol,
  required bool isToken,
  String? contractAddress,
}) {
  final expectedAddress = address.trim().toLowerCase();
  final expectedSymbol = symbol.trim().toUpperCase();
  final expectedContract = contractAddress?.trim().toLowerCase() ?? '';
  for (final record in records) {
    final recordIsToken = record.assetType.trim().toUpperCase() == 'TOKEN';
    if (!walletChainCodesMatch(record.chainCode, chainCode) ||
        record.address.trim().toLowerCase() != expectedAddress ||
        record.symbol.trim().toUpperCase() != expectedSymbol ||
        recordIsToken != isToken) {
      continue;
    }
    if (isToken &&
        expectedContract.isNotEmpty &&
        record.contractAddress?.trim().toLowerCase() != expectedContract) {
      continue;
    }
    return record;
  }
  return null;
}

double? walletTotalAfterBalanceRefresh({
  required double? existingTotalUsd,
  required double? refreshedTotalUsd,
  required String? chainCode,
}) {
  final isChainRefresh = chainCode != null && chainCode.trim().isNotEmpty;
  return isChainRefresh
      ? existingTotalUsd
      : refreshedTotalUsd ?? existingTotalUsd;
}

double walletDisplayedTotalUsd({
  required Iterable<({double balance, double usd})> assets,
}) {
  var total = 0.0;
  for (final asset in assets) {
    if (!asset.balance.isFinite || !asset.usd.isFinite) continue;
    total += asset.balance * asset.usd;
  }
  // A cached server total may include hidden/unverified tokens. Only the
  // currently visible, priced balances are eligible for the displayed total.
  return total.isFinite ? total : 0;
}
