import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/data/earn_positions_client.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnPositionsClientProvider = Provider<EarnPositionsClient>(
  (ref) => EarnPositionsClient(ref.watch(appConfigProvider).apiBaseUri),
);

// The wallet ID is explicit so changing wallets cannot reuse another account's holdings.
final earnPositionsProvider = FutureProvider.autoDispose
    .family<EarnPositionsSnapshot, String>((ref, walletId) async {
      if (walletId.isEmpty) {
        return EarnPositionsSnapshot(
          positions: const [],
          receipts: const {},
          partial: false,
          updatedAt: DateTime.now(),
        );
      }
      final network = ref.watch(walletNetworkProvider);
      ref.watch(walletBalanceVersionProvider);
      if (network != WalletNetwork.mainnet) {
        return EarnPositionsSnapshot(
          positions: const [],
          receipts: const {},
          partial: false,
          updatedAt: DateTime.now(),
        );
      }
      final snapshot = await ref
          .watch(earnPositionsClientProvider)
          .load(walletId, network.name);
      if (ref.mounted) {
        // Refresh accrued interest while the wallet/detail remains subscribed.
        final timer = Timer(
          snapshot.refreshing
              ? const Duration(seconds: 2)
              : const Duration(minutes: 1),
          ref.invalidateSelf,
        );
        ref.onDispose(timer.cancel);
      }
      return snapshot;
    }, retry: (_, _) => null);
