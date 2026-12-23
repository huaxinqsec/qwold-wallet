import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnEarningsProvider = FutureProvider.autoDispose
    .family<EarnEarnings, String>((ref, walletId) async {
      final network = ref.watch(walletNetworkProvider);
      ref.watch(walletBalanceVersionProvider);
      final data = await ref
          .watch(earnPositionsClientProvider)
          .earnings(walletId, network.name);
      if (ref.mounted) {
        final timer = Timer(
          Duration(
            seconds: data.failed
                ? 30
                : data.untracked || data.ready
                ? 60
                : 15,
          ),
          ref.invalidateSelf,
        );
        ref.onDispose(timer.cancel);
      }
      return data;
    }, retry: (_, _) => null);
