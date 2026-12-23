import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/data/sui_staking_client.dart';
import 'package:qwold/features/earn/data/sui_staking_read_repository.dart';
import 'package:qwold/features/earn/domain/sui_staking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final suiStakingWalletProvider = FutureProvider.autoDispose<SuiStakingWallet>((
  ref,
) async {
  final network = ref.watch(walletNetworkProvider);
  final wallet = await ref.watch(activeWalletProvider.future);
  if (wallet == null) throw StateError('No active wallet');
  final addresses = await (await ref.watch(addressRepositoryProvider.future))
      .listForWallet(wallet.id, network: network);
  final owners = addresses
      .where(
        (a) =>
            canonicalWalletChainCode(a.tokenCode) == 'SUI' &&
            a.contractAddress.isEmpty,
      )
      .map((a) => a.address)
      .toSet();
  if (owners.length != 1) {
    throw StateError('A unique Sui wallet address is required');
  }
  return SuiStakingWallet(
    walletId: wallet.id,
    network: network.name,
    owner: owners.single,
  );
}, retry: (_, _) => null);

final suiStakingReadRepositoryProvider = Provider<SuiStakingReadRepository>((
  ref,
) {
  return SuiStakingReadRepository(
    read: (key) async =>
        (await ref.read(cacheRepositoryProvider.future)).get(key),
    write: (key, value) async =>
        (await ref.read(cacheRepositoryProvider.future)).put(key, value),
    request: (intent) => ref.read(suiStakingClientProvider).request(intent),
  );
});

final suiStakingCachedSnapshotProvider =
    FutureProvider.autoDispose<SuiStakingSnapshot?>((ref) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      final data = await ref
          .watch(suiStakingReadRepositoryProvider)
          .cached(
            SuiStakingReadRepository.snapshotKey(wallet),
            'snapshot',
            wallet.network,
            owner: wallet.owner,
          );
      return data == null
          ? null
          : SuiStakingSnapshot.fromJson(Map<String, dynamic>.from(data));
    }, retry: (_, _) => null);

final suiStakingSnapshotProvider =
    FutureProvider.autoDispose<SuiStakingSnapshot>((ref) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      final data = await ref
          .watch(suiStakingReadRepositoryProvider)
          .snapshot(wallet);
      if (ref.mounted) ref.invalidate(suiStakingCachedSnapshotProvider);
      return SuiStakingSnapshot.fromJson(Map<String, dynamic>.from(data));
    }, retry: (_, _) => null);

// Independent validator/APY sections: slow rates never block a validator choice
// or account balances. Public cache keys include network, but no wallet data.
final suiStakingPublicProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>, String>((ref, section) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      final result = await ref
          .watch(suiStakingReadRepositoryProvider)
          .publicData(wallet, section);
      if (ref.mounted) {
        ref.invalidate(suiStakingCachedPublicProvider(section));
      }
      return result;
    }, retry: (_, _) => null);

final suiStakingCachedPublicProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>?, String>((ref, section) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      return ref
          .watch(suiStakingReadRepositoryProvider)
          .cached(
            SuiStakingReadRepository.publicKey(wallet.network, section),
            section,
            wallet.network,
          );
    }, retry: (_, _) => null);

// Separate local submissions from chain positions: a missing RPC receipt is not a failed transaction.
final suiStakingPendingProvider =
    FutureProvider.autoDispose<Map<String, Object?>?>((ref) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      final value = await (await ref.watch(cacheRepositoryProvider.future))
          .get(wallet.pendingKey);
      return value is Map ? Map<String, Object?>.from(value) : null;
    }, retry: (_, _) => null);

// Optional rewards never block the balance/receipt list. Cache is scoped to wallet and network.
final suiStakingRewardsProvider =
    FutureProvider.autoDispose<Map<String, Object?>?>((ref) async {
      final wallet = await ref.watch(suiStakingWalletProvider.future);
      final snapshot = await ref.watch(suiStakingSnapshotProvider.future);
      if (snapshot.positions.isEmpty) return null;
      return ref.read(suiStakingClientProvider).request({
        'operation': 'rewards',
        'network': wallet.network,
        'senderAddr': wallet.owner,
      });
    }, retry: (_, _) => null);
