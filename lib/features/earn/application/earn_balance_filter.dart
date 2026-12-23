import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnOnlyFundedProvider = NotifierProvider<EarnOnlyFundedController, bool>(
  EarnOnlyFundedController.new,
);

/// A browsing preference shared by the asset list and its network pages.
class EarnOnlyFundedController extends Notifier<bool> {
  @override
  bool build() => false;
  void select(bool value) => state = value;
}

String earnBalanceAssetKey(int chainId, String contract) =>
    '$chainId:${contract.trim().toLowerCase()}';

class EarnFundedAssetsSnapshot {
  const EarnFundedAssetsSnapshot({
    required this.network,
    required this.sessionGeneration,
    required this.assetKeys,
  });

  final String network;
  final int sessionGeneration;
  final Set<String> assetKeys;
}

/// Query all chains once. Do not multiply requests by reserve or market count.
final earnFundedAssetsProvider =
    FutureProvider.autoDispose<EarnFundedAssetsSnapshot>((ref) async {
      final session = ref.watch(walletSessionProvider);
      ref.watch(walletBalanceVersionProvider);
      final network = ref.watch(walletNetworkProvider);
      if (network != WalletNetwork.mainnet) {
        throw const EarnBalanceException(EarnBalanceIssue.networkMismatch);
      }
      final wallet = await ref.watch(activeWalletProvider.future);
      if (wallet == null) {
        throw const EarnBalanceException(EarnBalanceIssue.noWallet);
      }
      final addresses = await (await ref.watch(
        addressRepositoryProvider.future,
      )).listForWallet(wallet.id, network: network);
      final records = await ref
          .watch(earnWalletBalanceClientProvider)
          .summary(walletId: wallet.id, network: network, chainCode: '');
      return EarnFundedAssetsSnapshot(
        network: network.name,
        sessionGeneration: session.generation,
        assetKeys: fundedEarnAssetKeys(records, addresses, network),
      );
    }, retry: (_, _) => null);

Set<String> fundedEarnAssetKeys(
  Iterable<WalletAssetBalanceRecord> records,
  Iterable<AddressRecord> addresses,
  WalletNetwork network,
) {
  final owners = earnEvmOwnerAddresses(addresses, network);
  final result = <String>{};
  for (final record in records) {
    final chain = earnBalanceChainId(record.chainCode, network);
    final contract = record.contractAddress?.trim();
    if (chain == null ||
        contract == null ||
        contract.isEmpty ||
        record.network.trim().toLowerCase() != network.name ||
        !owners.contains(record.address.trim().toLowerCase())) {
      continue;
    }
    if ((record.chainId != null &&
            int.tryParse(record.chainId!.trim()) != chain) ||
        record.status.toUpperCase() != 'SUCCESS' ||
        !isEarnDecimal(record.balance)) {
      throw const EarnBalanceException(EarnBalanceIssue.unavailable);
    }
    if (isEarnDepositAmount(record.balance)) {
      result.add(earnBalanceAssetKey(chain, contract));
    }
  }
  return result;
}
