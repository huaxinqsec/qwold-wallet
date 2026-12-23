import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnWalletBalanceClientProvider = Provider<WalletBalanceClient>((ref) {
  return WalletBalanceClient(ref.watch(appConfigProvider).apiBaseUri);
});

/// Always query the wallet's server snapshot when entering the page or receiving
/// a balance notification. Missing cache entries must not hide an existing asset.
final earnDepositBalanceProvider = FutureProvider.autoDispose
    .family<WalletAssetBalanceRecord?, EarnAsset>((ref, asset) async {
      final network = ref.watch(walletNetworkProvider);
      ref.watch(walletBalanceVersionProvider);
      // The current Aave catalog contains mainnet markets only.
      if (network != WalletNetwork.mainnet) {
        throw const EarnBalanceException(EarnBalanceIssue.networkMismatch);
      }
      final wallet = await ref.watch(activeWalletProvider.future);
      if (wallet == null) {
        throw const EarnBalanceException(EarnBalanceIssue.noWallet);
      }
      final addresses = await ref.watch(addressRepositoryProvider.future);
      final owned = await addresses.listForWallet(wallet.id, network: network);
      final owners = earnEvmOwnerAddresses(owned, network);
      if (owners.isEmpty) {
        throw const EarnBalanceException(EarnBalanceIssue.noAddress);
      }
      final records = await ref
          .watch(earnWalletBalanceClientProvider)
          .summary(
            walletId: wallet.id,
            network: network,
            chainCode: 'EVM:${asset.networkId}',
          );
      final balance = matchEarnDepositBalance(
        asset,
        network,
        records,
        ownerAddresses: owners,
      );
      final cachedBalanceIsUsable =
          balance != null &&
          balance.status.toUpperCase() == 'SUCCESS' &&
          isEarnDecimal(balance.balance) &&
          balance.decimals != null;
      final resolvedBalance = cachedBalanceIsUsable
          ? balance
          : await ref
                .watch(earnWalletBalanceClientProvider)
                .earnAssetBalance(
                  walletId: wallet.id,
                  chainId: asset.networkId,
                  contractAddress: asset.address,
                  owner: owners.single,
                );
      if (earnBalanceChainId(resolvedBalance.chainCode, network) !=
              asset.networkId ||
          resolvedBalance.network.trim().toLowerCase() != network.name ||
          resolvedBalance.contractAddress?.trim().toLowerCase() !=
              asset.address.trim().toLowerCase() ||
          !owners.contains(resolvedBalance.address.trim().toLowerCase())) {
        throw const EarnBalanceException(EarnBalanceIssue.unavailable);
      }
      if (resolvedBalance.status.toUpperCase() != 'SUCCESS' ||
          !isEarnDecimal(resolvedBalance.balance) ||
          resolvedBalance.decimals == null) {
        throw const EarnBalanceException(EarnBalanceIssue.unavailable);
      }
      return resolvedBalance;
    }, retry: (retryCount, error) => null);

enum EarnBalanceIssue { networkMismatch, noWallet, noAddress, unavailable }

class EarnBalanceException implements Exception {
  const EarnBalanceException(this.issue);
  final EarnBalanceIssue issue;
}

/// Server summaries identify chains by chainCode, not an optional RPC chainId.
/// Keep environment handling explicit; ETH and BSC aliases on testnet must not
/// be mistaken for their mainnet Aave reserves.
int? earnBalanceChainId(String code, WalletNetwork network) {
  final canonical = canonicalWalletChainCode(code);
  if (canonical == 'BSC' || canonical == 'EVM:56') {
    return network == WalletNetwork.mainnet ? 56 : 97;
  }
  if (canonical == 'EVM:1') {
    return network == WalletNetwork.mainnet ? 1 : 11155111;
  }
  return canonical.startsWith('EVM:')
      ? int.tryParse(canonical.substring(4))
      : null;
}

/// Wallet setup derives ethereum, BSC and EVM from the same secp256k1 key.
/// The repository stores the generic EVM account as EVM:1, not one native
/// address per network. Account ownership is therefore shared across EVM
/// chains; balances remain scoped by chain, environment and token contract.
/// Only locally generated native accounts establish ownership, never token
/// rows populated from server balance discovery.
Set<String> earnEvmOwnerAddresses(
  Iterable<AddressRecord> addresses,
  WalletNetwork network,
) => addresses
    .where(
      (address) =>
          address.network == network &&
          address.addressType == AddressType.defaultAddress &&
          address.contractAddress.trim().isEmpty &&
          earnBalanceChainId(address.tokenCode, network) != null &&
          RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(address.address.trim()),
    )
    .map((address) => address.address.trim().toLowerCase())
    .toSet();

/// Symbols are deliberately excluded: the chain and token contract identify
/// the reserve. Ambiguous accounts must be selected explicitly in a later flow.
WalletAssetBalanceRecord? matchEarnDepositBalance(
  EarnAsset asset,
  WalletNetwork network,
  Iterable<WalletAssetBalanceRecord> records, {
  Set<String>? ownerAddresses,
}) {
  final matches = records.where(
    (record) =>
        earnBalanceChainId(record.chainCode, network) == asset.networkId &&
        (record.chainId == null ||
            int.tryParse(record.chainId!.trim()) == asset.networkId) &&
        record.network.trim().toLowerCase() == network.name &&
        record.contractAddress?.trim().toLowerCase() ==
            asset.address.trim().toLowerCase() &&
        (ownerAddresses == null ||
            ownerAddresses.contains(record.address.trim().toLowerCase())),
  );
  return matches.length == 1 ? matches.single : null;
}

bool isEarnDepositAmount(String value) =>
    isEarnDecimal(value) &&
    BigInt.parse(value.replaceAll('.', '')) > BigInt.zero;

bool isEarnDecimal(String value) => RegExp(r'^\d+(\.\d+)?$').hasMatch(value);

/// Remove redundant fraction zeros without changing the token amount.
String normalizeEarnAmount(String value) => value.contains('.')
    ? value.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
    : value;

/// Shared six-decimal truncation for balance display and Max input.
/// String operations ensure the result never exceeds the available balance.
String truncateEarnAmount(String value) {
  final parts = value.split('.');
  if (parts.length == 1 || parts[1].length <= 6) {
    return normalizeEarnAmount(value);
  }
  return normalizeEarnAmount('${parts[0]}.${parts[1].substring(0, 6)}');
}

String formatEarnBalance(String value) {
  final compact = truncateEarnAmount(value);
  return compareEarnAmounts(compact, '0') == 0 && isEarnDepositAmount(value)
      ? '<0.000001'
      : compact;
}

/// Decimal comparison without converting token amounts to floating point.
int compareEarnAmounts(String a, String b) {
  final left = a.split('.');
  final right = b.split('.');
  final leftFraction = left.length == 2 ? left[1] : '';
  final rightFraction = right.length == 2 ? right[1] : '';
  final scale = leftFraction.length > rightFraction.length
      ? leftFraction.length
      : rightFraction.length;
  return BigInt.parse(
    '${left[0]}${leftFraction.padRight(scale, '0')}',
  ).compareTo(BigInt.parse('${right[0]}${rightFraction.padRight(scale, '0')}'));
}

/// Exact subtraction for amount previews; never rounds a token balance upward.
String subtractEarnAmounts(String balance, String amount) {
  if (!isEarnDecimal(balance) ||
      !isEarnDecimal(amount) ||
      compareEarnAmounts(balance, amount) < 0) {
    throw const FormatException('Invalid balance subtraction');
  }
  final left = balance.split('.');
  final right = amount.split('.');
  final leftFraction = left.length > 1 ? left[1] : '';
  final rightFraction = right.length > 1 ? right[1] : '';
  final scale = leftFraction.length > rightFraction.length
      ? leftFraction.length
      : rightFraction.length;
  final result =
      BigInt.parse('${left[0]}${leftFraction.padRight(scale, '0')}') -
      BigInt.parse('${right[0]}${rightFraction.padRight(scale, '0')}');
  if (scale == 0) return result.toString();
  final digits = result.toString().padLeft(scale + 1, '0');
  return normalizeEarnAmount(
    '${digits.substring(0, digits.length - scale)}.${digits.substring(digits.length - scale)}',
  );
}
