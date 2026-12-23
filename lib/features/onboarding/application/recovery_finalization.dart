import 'dart:async';

import 'package:qwold/core/logging/app_logger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum RecoveryFinalizationStatus { idle, running, completed, failed }

/// App-scoped: leaving onboarding must not cancel local recovery persistence.
final recoveryFinalizationProvider =
    NotifierProvider<
      RecoveryFinalizationController,
      RecoveryFinalizationStatus
    >(RecoveryFinalizationController.new);

/// Uses the same app-scoped task runner, with separate creation state and retry.
final creationFinalizationProvider =
    NotifierProvider<
      RecoveryFinalizationController,
      RecoveryFinalizationStatus
    >(RecoveryFinalizationController.new);

class RecoveryFinalizationController
    extends Notifier<RecoveryFinalizationStatus> {
  Future<void> Function()? _work;

  @override
  RecoveryFinalizationStatus build() => RecoveryFinalizationStatus.idle;

  void start(Future<void> Function() work) {
    if (state == RecoveryFinalizationStatus.running ||
        state == RecoveryFinalizationStatus.failed) {
      throw StateError('A wallet finalization is already pending.');
    }
    _work = work;
    _run();
  }

  void retry() {
    if (state == RecoveryFinalizationStatus.failed) _run();
  }

  void _run() {
    final work = _work;
    if (work == null) return;
    state = RecoveryFinalizationStatus.running;
    // Queue after the NFC result, rather than adding work to its Future chain.
    unawaited(
      Future<void>(() async {
        try {
          await work();
          _work = null;
          if (ref.mounted) state = RecoveryFinalizationStatus.completed;
        } catch (error, stackTrace) {
          AppLogger.error(
            'Background wallet finalization failed',
            error: error,
            stackTrace: stackTrace,
          );
          // Retain the captured task for retry without scanning the cards again.
          if (ref.mounted) state = RecoveryFinalizationStatus.failed;
        }
      }),
    );
  }
}
