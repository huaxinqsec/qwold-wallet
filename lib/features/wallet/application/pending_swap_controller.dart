import 'dart:async';

import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/features/wallet/data/swap_settlement_repository.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final swapSettlementRepositoryProvider =
    FutureProvider<SwapSettlementRepository>(
      (ref) async => SwapSettlementRepository(
        await ref.watch(cacheRepositoryProvider.future),
        ref.watch(appConfigProvider).apiBaseUri,
      ),
    );

final swapSubmissionInFlightProvider =
    NotifierProvider<SwapSubmissionController, bool>(
      SwapSubmissionController.new,
    );

class SwapSubmissionController extends Notifier<bool> {
  @override
  bool build() => false;
  bool acquire() {
    if (state) return false;
    state = true;
    return true;
  }

  void release() => state = false;
}

final pendingSwapsProvider =
    NotifierProvider<PendingSwapController, List<PendingSwap>>(
      PendingSwapController.new,
    );

class PendingSwapController extends Notifier<List<PendingSwap>> {
  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;
  String? _scope;
  int _restoreRevision = 0;
  Future<void>? _restoring;

  @override
  List<PendingSwap> build() {
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });
    return const [];
  }

  Future<void> restore() =>
      _restoring ??= _restore().whenComplete(() => _restoring = null);

  Future<void> _restore() async {
    final revision = _restoreRevision;
    final db = await ref.read(walletDatabaseProvider.future);
    if (_disposed) return;
    final wallets = await WalletRepository(db.database).list();
    final scope = wallets.map((w) => w.id).join('|');
    if (_disposed || _scope == scope) return;
    final repository = await ref.read(swapSettlementRepositoryProvider.future);
    final loaded = <PendingSwap>[];
    for (final wallet in wallets) {
      for (final network in const ['mainnet', 'testnet']) {
        loaded.addAll(await repository.loadAll(wallet.id, network));
      }
    }
    if (_disposed) return;
    if (revision != _restoreRevision) return _restore();
    _scope = scope;
    final ids = wallets.map((w) => w.id).toSet();
    state = [
      for (final item in state)
        if (ids.contains(item.walletId)) item,
      for (final item in loaded)
        if (!state.any(
          (s) =>
              s.walletId == item.walletId &&
              s.network == item.network &&
              s.txid == item.txid,
        ))
          item,
    ];
    if (state.isNotEmpty) _startPolling();
  }

  Future<void> track(PendingSwap swap) async {
    try {
      await restore();
    } catch (error, stack) {
      // Tracking happens after broadcast acceptance. Keep this transaction in
      // memory even if older tasks cannot currently be read from storage.
      AppLogger.error(
        'Pending swap restore failed',
        error: error,
        stackTrace: stack,
      );
    }
    if (_disposed) return;
    final db = await ref.read(walletDatabaseProvider.future);
    if (_disposed || !await walletCanWrite(db.database, swap.walletId)) return;
    state = [
      for (final s in state)
        if (s.walletId != swap.walletId ||
            s.network != swap.network ||
            s.txid != swap.txid)
          s,
      swap,
    ];
    // Broadcast has succeeded; persistence failure must not suggest resending.
    try {
      await (await ref.read(swapSettlementRepositoryProvider.future))
          .save(swap);
    } catch (e, stack) {
      AppLogger.error(
        'Pending swap persistence failed',
        error: e,
        stackTrace: stack,
      );
    }
    if (!_disposed) _startPolling();
  }

  void forgetWallet(String walletId) {
    if (_disposed) return;
    _restoreRevision++;
    state = state.where((s) => s.walletId != walletId).toList();
    _scope = null;
    if (state.isEmpty) _timer?.cancel();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => poll());
    unawaited(poll());
  }

  bool _active(PendingSwap swap) =>
      !_disposed &&
      state.any(
        (s) =>
            s.walletId == swap.walletId &&
            s.network == swap.network &&
            s.txid == swap.txid,
      );

  Future<void> poll({bool retry = false}) async {
    if (_polling || state.isEmpty) return;
    _polling = true;
    try {
      // Each transaction has its own progress and failure boundary.
      await Future.wait([
        for (final current in state) _pollOne(current, retry),
      ]);
    } finally {
      _polling = false;
      if (!_disposed && state.isEmpty) _timer?.cancel();
    }
  }

  Future<void> _pollOne(PendingSwap current, bool retry) async {
    try {
      final repository = await ref.read(
        swapSettlementRepositoryProvider.future,
      );
      final next = current.settled
          ? current
          : await repository.poll(current, retry: retry);
      if (!_active(current)) return;
      if (next.settled) {
        if (current.settled) {
          // A v1 completion may be restored long after later transfers.
          await repository.refreshSettlement(next);
        } else {
          await repository.applySettlement(next);
        }
        await repository.remove(next);
        if (!_active(current)) return;
        state = [
          for (final s in state)
            if (s.walletId != current.walletId ||
                s.network != current.network ||
                s.txid != current.txid)
              s,
        ];
        ref
            .read(walletBalanceVersionProvider.notifier)
            .notifyWalletChanged(current.walletId, current.network);
      } else {
        await repository.save(next);
        if (!_active(current)) return;
        state = [
          for (final s in state)
            s.walletId == current.walletId &&
                    s.network == current.network &&
                    s.txid == current.txid
                ? next
                : s,
        ];
        if (next.originBalances.isNotEmpty || next.receiveBalanceChanged) {
          ref
              .read(walletBalanceVersionProvider.notifier)
              .notifyWalletChanged(current.walletId, current.network);
        }
      }
    } catch (e, stack) {
      if (_active(current)) {
        ref
            .read(walletBalanceVersionProvider.notifier)
            .notifyWalletChanged(current.walletId, current.network);
      }
      AppLogger.error(
        'Swap balance synchronization delayed',
        error: e,
        stackTrace: stack,
      );
    }
  }
}
