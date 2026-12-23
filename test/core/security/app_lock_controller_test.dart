import 'dart:async';
import 'dart:typed_data';

import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class LockTestStorage implements SecureStorage {
  Uint8List? policy;
  bool failRead = false;
  bool failWrite = false;
  @override
  Future<Uint8List?> read(String key) async {
    if (failRead) throw StateError('storage unavailable');
    return policy;
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    if (failWrite) throw StateError('storage unavailable');
    policy = value;
  }

  @override
  Future<void> delete(String key) async => policy = null;
  @override
  Future<bool> containsKey(String key) async => policy != null;
}

class LockTestAuth implements AppLockAuthenticator {
  bool supported = true;
  bool result = true;
  bool biometrics = true;
  int calls = 0;
  Completer<bool>? pending;
  @override
  Future<bool> isSupported() async => supported;
  @override
  Future<bool> hasBiometrics() async => biometrics;
  @override
  Future<bool> authenticate(String reason) async {
    calls++;
    return pending == null ? result : pending!.future;
  }
}

void main() {
  late LockTestStorage storage;
  late LockTestAuth auth;
  late AppLockController controller;
  late DateTime now;
  late List<bool> protection;

  setUp(() {
    storage = LockTestStorage();
    auth = LockTestAuth();
    now = DateTime(2026, 10, 26);
    protection = [];
    controller = AppLockController(
      storage: storage,
      authenticator: auth,
      setProtection: (value) async => protection.add(value),
      now: () => now,
    );
  });
  tearDown(() => controller.dispose());

  Future<void> enabledSession() async {
    await controller.initialize();
    expect(await controller.setEnabled(true, 'test'), isTrue);
  }

  test('policy errors fail closed and can be retried', () async {
    storage.failRead = true;
    await controller.initialize();
    expect(controller.ready, isFalse);
    expect(controller.issue, AppLockIssue.storage);
    storage.failRead = false;
    await controller.initialize();
    expect(controller.ready, isTrue);
  });

  test('invalid persisted policy cannot silently disable lock', () async {
    storage.policy = Uint8List.fromList([2]);
    await controller.initialize();
    expect(controller.ready, isFalse);
  });

  test('enabling verifies identity and next process starts locked', () async {
    await enabledSession();
    expect(controller.unlocked, isTrue);
    final next = AppLockController(
      storage: storage,
      authenticator: auth,
      setProtection: (_) async {},
    );
    addTearDown(next.dispose);
    await next.initialize();
    expect(next.enabled, isTrue);
    expect(next.unlocked, isFalse);
  });

  test('no biometrics still permits verified system credentials', () async {
    auth.biometrics = false;
    await controller.initialize();
    await controller.refreshCapabilities();
    expect(controller.biometrics, isFalse);
    expect(await controller.setEnabled(true, 'test'), isTrue);
  });

  test('unsupported device can skip without any authentication', () async {
    auth.supported = false;
    await controller.initialize();
    expect(await controller.setEnabled(true, 'test'), isFalse);
    expect(controller.issue, AppLockIssue.unavailable);
    await controller.skipSetup();
    expect(controller.configured, isTrue);
    expect(controller.enabled, isFalse);
    expect(auth.calls, 0);
  });

  test(
    'cancelled unlock stays locked and cannot skip an existing policy',
    () async {
      await enabledSession();
      controller.deviceLocked();
      auth.result = false;
      expect(await controller.unlock('test'), isFalse);
      await controller.skipSetup();
      expect(controller.enabled, isTrue);
      expect(controller.unlocked, isFalse);
    },
  );

  test(
    'disabling requires fresh verification and preserves policy on cancel',
    () async {
      await enabledSession();
      auth.result = false;
      expect(await controller.setEnabled(false, 'test'), isFalse);
      expect(controller.enabled, isTrue);
      expect(storage.policy, [1]);
      auth.result = true;
      expect(await controller.setEnabled(false, 'test'), isTrue);
      expect(storage.policy, [0]);
    },
  );

  test(
    'failed persistence rolls native protection back and retains policy',
    () async {
      await enabledSession();
      storage.failWrite = true;
      expect(await controller.setEnabled(false, 'test'), isFalse);
      expect(controller.enabled, isTrue);
      expect(protection.last, isTrue);
      expect(storage.policy, [1]);
    },
  );

  test(
    'short interruption preserves session; 30 seconds background locks',
    () async {
      await enabledSession();
      controller.lifecycle(AppLifecycleState.inactive);
      expect(controller.obscured, isFalse);
      now = now.add(const Duration(minutes: 1));
      controller.lifecycle(AppLifecycleState.resumed);
      expect(
        controller.unlocked,
        isTrue,
      ); // inactive NFC/permission UI, not background
      controller.lifecycle(AppLifecycleState.hidden);
      expect(controller.obscured, isTrue);
      controller.lifecycle(AppLifecycleState.paused);
      controller.lifecycle(AppLifecycleState.inactive);
      expect(controller.obscured, isTrue);
      now = now.add(const Duration(seconds: 29));
      controller.lifecycle(AppLifecycleState.resumed);
      expect(controller.unlocked, isTrue);
      expect(controller.obscured, isFalse);
      controller.lifecycle(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 30));
      controller.lifecycle(AppLifecycleState.resumed);
      expect(controller.unlocked, isFalse);
    },
  );

  test(
    'system authentication activity does not start its own lock timer',
    () async {
      await enabledSession();
      controller.deviceLocked();
      auth.pending = Completer<bool>();
      final verification = controller.unlock('test');
      await Future<void>.delayed(Duration.zero);
      controller.lifecycle(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 1));
      controller.lifecycle(AppLifecycleState.resumed);
      auth.pending!.complete(true);
      expect(await verification, isTrue);
    },
  );

  test('device lock invalidates an authentication already in flight', () async {
    await enabledSession();
    controller.deviceLocked();
    auth.pending = Completer<bool>();
    final verification = controller.unlock('test');
    await Future<void>.delayed(Duration.zero);
    controller.deviceLocked();
    auth.pending!.complete(true);
    expect(await verification, isFalse);
    expect(controller.unlocked, isFalse);
  });

  test('independent key authentication shares lifecycle guard and releases busy on error', () async {
    await enabledSession();
    final pending = Completer<bool>();
    final operation = controller.runSystemAuthentication(() => pending.future);
    expect(controller.busy, isTrue);
    controller.lifecycle(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 1));
    controller.lifecycle(AppLifecycleState.resumed);
    expect(controller.unlocked, isTrue);
    pending.complete(true);
    expect(await operation, isTrue);
    expect(controller.busy, isFalse);
    await expectLater(
      controller.runSystemAuthentication<bool>(
        () async => throw StateError('key unavailable'),
      ),
      throwsStateError,
    );
    expect(controller.busy, isFalse);
    expect(controller.unlocked, isTrue);
    controller.deviceLocked();
    await expectLater(
      controller.runSystemAuthentication(() async => true),
      throwsStateError,
    );
  });

  test('parallel prompts are rejected', () async {
    await enabledSession();
    controller.deviceLocked();
    auth.pending = Completer<bool>();
    final first = controller.unlock('test');
    expect(await controller.unlock('test'), isFalse);
    auth.pending!.complete(true);
    expect(await first, isTrue);
    expect(auth.calls, 2); // one enrollment confirmation, one unlock
  });
}
