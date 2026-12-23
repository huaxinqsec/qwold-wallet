import 'dart:async';

import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'creation and recovery keep independent background tasks and retries',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final creation = container.read(creationFinalizationProvider.notifier);
      final recovery = container.read(recoveryFinalizationProvider.notifier);
      final pendingCreation = Completer<void>();
      var creationCalls = 0;
      var recoveryCalls = 0;
      creation.start(() async {
        creationCalls++;
        if (creationCalls == 1) await pendingCreation.future;
      });
      recovery.start(() async {
        recoveryCalls++;
      });
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(creationFinalizationProvider),
        RecoveryFinalizationStatus.running,
      );
      expect(
        container.read(recoveryFinalizationProvider),
        RecoveryFinalizationStatus.completed,
      );
      pendingCreation.completeError(StateError('creation storage failure'));
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(creationFinalizationProvider),
        RecoveryFinalizationStatus.failed,
      );
      creation.retry();
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(creationFinalizationProvider),
        RecoveryFinalizationStatus.completed,
      );
      expect(creationCalls, 2);
      expect(recoveryCalls, 1);
    },
  );

  test('background work starts outside the scan chain and retains its captured task for retry', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(recoveryFinalizationProvider.notifier);
    final pending = Completer<void>();
    var calls = 0;
    controller.start(() async {
      calls++;
      if (calls == 1) await pending.future;
    });
    expect(calls, 0);
    expect(
      container.read(recoveryFinalizationProvider),
      RecoveryFinalizationStatus.running,
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    controller.retry();
    expect(calls, 1);
    pending.completeError(StateError('injected storage error'));
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(recoveryFinalizationProvider),
      RecoveryFinalizationStatus.failed,
    );
    controller.retry();
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(recoveryFinalizationProvider),
      RecoveryFinalizationStatus.completed,
    );
    expect(calls, 2);
    controller.retry();
    expect(calls, 2);
  });
}
