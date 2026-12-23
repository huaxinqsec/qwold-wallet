import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class WalletSession {
  const WalletSession({
    this.generation = 0,
    this.changing = false,
    this.signedOut = false,
  });
  final int generation;
  final bool changing, signedOut;
}

final walletSessionProvider =
    NotifierProvider<WalletSessionController, WalletSession>(
      WalletSessionController.new,
    );
final walletListVersionProvider = NotifierProvider<WalletListVersion, int>(
  WalletListVersion.new,
);

class WalletListVersion extends Notifier<int> {
  @override
  int build() => 0;
  void changed() => state++;
}

final walletListProvider = FutureProvider<List<WalletRecord>>((ref) async {
  ref.watch(walletListVersionProvider);
  ref.watch(walletSessionProvider);
  return (await ref.watch(walletRepositoryProvider.future)).list();
});
final activeWalletProvider = FutureProvider<WalletRecord?>((ref) async {
  ref.watch(walletSessionProvider);
  ref.watch(walletListVersionProvider);
  return (await ref.watch(walletRepositoryProvider.future)).getCurrent();
}, retry: (_, _) => null);

class WalletSessionBusy implements Exception {
  const WalletSessionBusy();
}

/// Owns selection transitions. Public chain, token and price providers stay alive.
class WalletSessionController extends Notifier<WalletSession> {
  int _locks = 0;
  @override
  WalletSession build() => const WalletSession();

  void Function() hold() {
    if (state.changing) throw const WalletSessionBusy();
    _locks++;
    var released = false;
    return () {
      if (!released) {
        released = true;
        _locks--;
      }
    };
  }

  void ensureCanChange() {
    if (state.changing ||
        _locks > 0 ||
        [
          ref.read(creationFinalizationProvider),
          ref.read(recoveryFinalizationProvider),
        ].any(
          (s) =>
              s == RecoveryFinalizationStatus.running ||
              s == RecoveryFinalizationStatus.failed,
        )) {
      throw const WalletSessionBusy();
    }
  }

  Future<void> select(String id) async {
    ensureCanChange();
    state = WalletSession(
      generation: state.generation,
      changing: true,
      signedOut: state.signedOut,
    );
    try {
      final repository = await ref.read(walletRepositoryProvider.future);
      final wallet = await repository.getById(id);
      if (wallet == null ||
          !wallet.isReady ||
          wallet.isDeleting ||
          !await ref
              .read(secureStorageProvider)
              .containsKey('wallet-secrets-v1:$id')) {
        throw StateError('Wallet is not ready on this device.');
      }
      if ((await repository.getCurrent())?.id == id) return;
      await repository.setCurrent(id);
      _publish();
    } finally {
      if (state.changing) {
        state = WalletSession(
          generation: state.generation,
          signedOut: state.signedOut,
        );
      }
    }
  }

  /// Called after durable onboarding activation, never at the first card scan.
  void activated() => _publish();

  void _publish({bool signedOut = false}) {
    if (ref.exists(realtimeWebSocketClientProvider)) {
      final socket = ref.read(realtimeWebSocketClientProvider);
      socket.disconnect();
      socket.setWalletContext(null);
    }
    state = WalletSession(
      generation: state.generation + 1,
      signedOut: signedOut,
    );
    ref.read(walletListVersionProvider.notifier).changed();
    if (ref.exists(walletPushRegistrationProvider)) {
      unawaited(ref.read(walletPushRegistrationProvider).synchronize());
    }
  }

  Future<void> rename(String id, String name) async {
    await (await ref.read(walletRepositoryProvider.future)).rename(id, name);
    ref.read(walletListVersionProvider.notifier).changed();
  }

  Future<void> remove(String id) async {
    ensureCanChange();
    state = WalletSession(
      generation: state.generation,
      changing: true,
      signedOut: state.signedOut,
    );
    var wasCurrent = false;
    var tombstoned = false;
    try {
      final repository = await ref.read(walletRepositoryProvider.future);
      wasCurrent = (await repository.getCurrent())?.id == id;
      await repository.markDeleting(id);
      tombstoned = true;
      if (ref.exists(pendingSwapsProvider)) {
        ref.read(pendingSwapsProvider.notifier).forgetWallet(id);
      }
      // Tombstone precedes Keychain/Keystore deletion, so a crash can be resumed.
      await ref.read(secureStorageProvider).delete('wallet-secrets-v1:$id');
      await ref.read(secureStorageProvider).delete('receive-baseline-v1:$id');
      await ref.read(secureStorageProvider).delete('receive-entries-v2:$id');
      await (await ref.read(recoveryRepositoryProvider.future))
          .deleteWalletSecrets(id);
      await repository.removeLocalData(id);
      if (wasCurrent) {
        final remaining = await repository.list();
        if (remaining.isNotEmpty) {
          await repository.setCurrent(remaining.first.id);
        }
        _publish(signedOut: remaining.isEmpty);
      } else {
        ref.read(walletListVersionProvider.notifier).changed();
        if (ref.exists(walletPushRegistrationProvider)) {
          unawaited(ref.read(walletPushRegistrationProvider).synchronize());
        }
      }
    } catch (_) {
      if (tombstoned) {
        if (wasCurrent) {
          _publish(signedOut: true);
        } else {
          ref.read(walletListVersionProvider.notifier).changed();
        }
      }
      rethrow;
    } finally {
      if (state.changing) {
        state = WalletSession(
          generation: state.generation,
          signedOut: state.signedOut,
        );
      }
    }
  }
}

/// A page captures its wallet before any awaits; it never borrows a new selection.
class WalletSessionLease {
  WalletSessionLease({required this.wallet, required this._isActive});
  final Future<WalletRecord?> wallet;
  final bool Function() _isActive;
  bool get isActive => _isActive();
  void check() {
    if (!isActive) throw StateError('Wallet session has changed.');
  }
}

abstract class WalletBoundState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  late final WalletSessionLease walletSession;
  void Function()? _release;
  bool get locksWalletSession => false;
  @override
  void initState() {
    super.initState();
    final session = ref.read(walletSessionProvider);
    final network = ref.read(walletNetworkProvider);
    walletSession = WalletSessionLease(
      wallet: ref.read(activeWalletProvider.future)..ignore(),
      isActive: () =>
          mounted &&
          ref.read(walletSessionProvider).generation == session.generation &&
          !ref.read(walletSessionProvider).changing &&
          ref.read(walletNetworkProvider) == network,
    );
    if (locksWalletSession) {
      _release = ref.read(walletSessionProvider.notifier).hold();
    }
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }
}
