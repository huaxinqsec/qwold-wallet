import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/data/solana_staking_client.dart';
import 'package:qwold/features/earn/data/solana_staking_read_repository.dart';
import 'package:qwold/features/earn/domain/solana_staking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final solanaStakingWalletProvider =
    FutureProvider.autoDispose<SolanaStakingWallet>((ref) async {
      final network = ref.watch(walletNetworkProvider);
      final wallet = await ref.watch(activeWalletProvider.future);
      if (wallet == null) throw StateError('No active wallet');
      final addresses = await (await ref.watch(
        addressRepositoryProvider.future,
      )).listForWallet(wallet.id, network: network);
      final owners = addresses
          .where(
            (a) =>
                canonicalWalletChainCode(a.tokenCode) == 'SOLANA' &&
                a.contractAddress.isEmpty,
          )
          .map((a) => a.address)
          .toSet();
      if (owners.length != 1) {
        throw StateError('A unique Solana wallet address is required');
      }
      return SolanaStakingWallet(
        walletId: wallet.id,
        network: network.name,
        owner: owners.single,
      );
    }, retry: (_, _) => null);

final solanaStakingReadRepositoryProvider =
    Provider<SolanaStakingReadRepository>((ref) {
      return SolanaStakingReadRepository(
        read: (key) async =>
            (await ref.read(cacheRepositoryProvider.future)).get(key),
        write: (key, value) async =>
            (await ref.read(cacheRepositoryProvider.future)).put(key, value),
        request: (intent) =>
            ref.read(solanaStakingClientProvider).request(intent),
      );
    });

final solanaStakingCachedSnapshotProvider =
    FutureProvider.autoDispose<SolanaStakingSnapshot?>((ref) async {
      final wallet = await ref.watch(solanaStakingWalletProvider.future);
      final data = await ref
          .watch(solanaStakingReadRepositoryProvider)
          .cached(
            SolanaStakingReadRepository.snapshotKey(wallet),
            'snapshot',
            wallet.network,
            owner: wallet.owner,
          );
      return data == null
          ? null
          : SolanaStakingSnapshot.fromJson(Map<String, dynamic>.from(data));
    }, retry: (_, _) => null);

final solanaStakingSnapshotProvider =
    FutureProvider.autoDispose<SolanaStakingSnapshot>((ref) async {
      final wallet = await ref.watch(solanaStakingWalletProvider.future);
      final data = await ref
          .watch(solanaStakingReadRepositoryProvider)
          .snapshot(wallet);
      if (ref.mounted) ref.invalidate(solanaStakingCachedSnapshotProvider);
      return SolanaStakingSnapshot.fromJson(Map<String, dynamic>.from(data));
    }, retry: (_, _) => null);

// Three independent public sections: a slow APR never blocks a validator choice
// or account balances. Public cache keys include network, but no wallet data.
final solanaStakingPublicProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>, String>((ref, section) async {
      final wallet = await ref.watch(solanaStakingWalletProvider.future);
      final result = await ref
          .watch(solanaStakingReadRepositoryProvider)
          .publicData(wallet, section);
      if (ref.mounted) {
        ref.invalidate(solanaStakingCachedPublicProvider(section));
      }
      return result;
    }, retry: (_, _) => null);

final solanaStakingCachedPublicProvider = FutureProvider.autoDispose
    .family<Map<String, Object?>?, String>((ref, section) async {
      final wallet = await ref.watch(solanaStakingWalletProvider.future);
      return ref
          .watch(solanaStakingReadRepositoryProvider)
          .cached(
            SolanaStakingReadRepository.publicKey(wallet.network, section),
            section,
            wallet.network,
          );
    }, retry: (_, _) => null);

// Separate local submissions from chain positions: a missing RPC receipt is not a failed transaction.
final solanaStakingPendingProvider =
    FutureProvider.autoDispose<Map<String, Object?>?>((ref) async {
      final wallet = await ref.watch(solanaStakingWalletProvider.future);
      final value = await (await ref.watch(cacheRepositoryProvider.future))
          .get(wallet.pendingKey);
      return value is Map ? Map<String, Object?>.from(value) : null;
    }, retry: (_, _) => null);
