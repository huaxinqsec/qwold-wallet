import 'package:qwold/core/di/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Resolve the active wallet afresh when wallet balances notify a context change.
final earnManagementWalletProvider = FutureProvider.autoDispose<String?>((
  ref,
) async {
  ref.watch(walletBalanceVersionProvider);
  return (await ref.watch(activeWalletProvider.future))?.id;
}, retry: (_, _) => null);
