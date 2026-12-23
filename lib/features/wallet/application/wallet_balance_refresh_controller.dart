import 'package:qwold/core/di/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final walletBalanceRefreshJobsProvider =
    NotifierProvider<
      WalletBalanceRefreshJobs,
      Map<String, Map<String, Object?>>
    >(WalletBalanceRefreshJobs.new);

/// Tracks acceptance and completion independently of the pull gesture.
class WalletBalanceRefreshJobs
    extends Notifier<Map<String, Map<String, Object?>>> {
  @override
  Map<String, Map<String, Object?>> build() {
    ref.watch(walletSessionProvider);
    ref.watch(walletNetworkProvider);
    return const {};
  }

  void apply(String walletId, String network, Map<String, Object?> job) {
    final active = ref.read(activeWalletProvider);
    if (active.isLoading ||
        active.value?.id != walletId ||
        ref.read(walletNetworkProvider).name != network ||
        ref.read(walletSessionProvider).changing) {
      return;
    }
    final id = job['jobId']?.toString();
    if (id == null || id.isEmpty) return;
    // A fast job can finish over WS before its POST response arrives.
    if (state[id]?['completedAt'] != null && job['completedAt'] == null) return;
    state = {
      for (final entry
          in state.entries.toList().reversed.take(19).toList().reversed)
        entry.key: entry.value,
      id: job,
    };
  }
}
