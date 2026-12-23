import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

abstract interface class AppLockAuthenticator {
  Future<bool> isSupported();
  Future<bool> hasBiometrics();
  Future<bool> authenticate(String reason);
}

class SystemAppLockAuthenticator implements AppLockAuthenticator {
  final _auth = LocalAuthentication();

  @override
  Future<bool> isSupported() => _auth.isDeviceSupported();
  @override
  Future<bool> hasBiometrics() async =>
      (await _auth.getAvailableBiometrics()).isNotEmpty;
  @override
  Future<bool> authenticate(String reason) =>
      AddressBookStore().authenticate(reason);
}

final appLockProvider = Provider<AppLockController>((ref) {
  final controller = AppLockController(
    storage: ref.read(secureStorageProvider),
    authenticator: SystemAppLockAuthenticator(),
    endAddressBookSession: ref.read(addressBookStoreProvider).endSession,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

enum AppLockIssue { cancelled, unavailable, lockedOut, failed, storage }

/// Device-scoped policy, with an exclusively in-memory unlocked session.
class AppLockController extends ChangeNotifier {
  AppLockController({
    required this.storage,
    required this.authenticator,
    Future<void> Function(bool enabled)? setProtection,
    DateTime Function()? now,
    this.endAddressBookSession,
  }) : _setProtection = setProtection ?? _nativeProtection,
       _now = now ?? _monotonicNow;

  static const policyKey = 'app_lock_policy_v1';
  static const channel = MethodChannel('com.huaxin.wallet.qwold/app_lock');
  static final _uptime = Stopwatch()..start();
  static DateTime _monotonicNow() => DateTime.fromMillisecondsSinceEpoch(
    _uptime.elapsedMilliseconds,
    isUtc: true,
  );
  static const backgroundTimeout = Duration(seconds: 30);
  final Future<void> Function()? endAddressBookSession;
  final SecureStorage storage;
  final AppLockAuthenticator authenticator;
  final Future<void> Function(bool) _setProtection;
  final DateTime Function() _now;
  bool ready = false;
  bool enabled = false;
  bool configured = false;
  bool unlocked = false;
  bool busy = false;
  bool obscured = false;
  bool supported = false;
  bool biometrics = false;
  AppLockIssue? issue;
  DateTime? _backgroundAt;
  int _lockGeneration = 0;
  bool _disposed = false;
  bool _backgrounded = false;
  Future<void>? _loading;

  static Future<void> _nativeProtection(bool enabled) async {
    await channel.invokeMethod<void>('setProtection', enabled);
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() => _loading ??= _initialize();

  Future<void> _initialize() async {
    try {
      final value = await storage.read(policyKey);
      if (value != null &&
          (value.length != 1 || (value.single != 0 && value.single != 1))) {
        throw StateError('Invalid app lock policy');
      }
      configured = value != null;
      enabled = value?.single == 1;
      await _setProtection(enabled);
      ready = true;
      issue = null;
    } catch (_) {
      // A policy read failure must never be interpreted as "lock disabled".
      issue = AppLockIssue.storage;
      _loading = null;
    }
    _emit();
  }

  Future<void> refreshCapabilities() async {
    try {
      supported = await authenticator.isSupported();
      biometrics = await authenticator.hasBiometrics();
    } catch (_) {
      supported = false;
      biometrics = false;
    }
    _emit();
  }

  Future<bool> _verify(String reason) async {
    final generation = _lockGeneration;
    try {
      if (!await authenticator.isSupported()) {
        issue = AppLockIssue.unavailable;
        return false;
      }
      final success = await authenticator.authenticate(reason);
      if (!success || generation != _lockGeneration) {
        issue = AppLockIssue.cancelled;
        return false;
      }
      issue = null;
      return true;
    } on LocalAuthException catch (error) {
      issue = switch (error.code) {
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => AppLockIssue.lockedOut,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware => AppLockIssue.unavailable,
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled => AppLockIssue.cancelled,
        _ => AppLockIssue.failed,
      };
      return false;
    } catch (_) {
      issue = AppLockIssue.failed;
      return false;
    }
  }

  Future<bool> unlock(String reason) async {
    if (!ready || !enabled || busy) return false;
    busy = true;
    _emit();
    try {
      final success = await _verify(reason);
      if (success) {
        final generation = _lockGeneration;
        if (generation != _lockGeneration) return false;
        unlocked = true;
      }
      return success;
    } finally {
      busy = false;
      if (_backgrounded && issue != null) deviceLocked();
      _emit();
    }
  }

  /// Both enabling and disabling require a fresh system authentication.
  Future<bool> setEnabled(bool value, String reason) async {
    if (!ready || busy) return false;
    final generation = _lockGeneration;
    busy = true;
    _emit();
    try {
      if (!await _verify(reason)) return false;
      try {
        await _setProtection(value);
        await storage.write(policyKey, Uint8List.fromList([value ? 1 : 0]));
      } catch (_) {
        await _setProtection(enabled);
        rethrow;
      }
      enabled = value;
      configured = true;
      unlocked = value && generation == _lockGeneration;
      return true;
    } catch (_) {
      issue = AppLockIssue.storage;
      return false;
    } finally {
      busy = false;
      if (_backgrounded && issue != null) deviceLocked();
      _emit();
    }
  }

  /// A fresh authentication for address-book writes; uses the same busy and
  /// lifecycle guard as app unlock so the system prompt does not lock itself.
  Future<bool> authorizeAddressBookChange(
    String reason, {
    bool forceAuthentication = false,
  }) async {
    if (!ready || busy || (enabled && !unlocked)) return false;
    if (!enabled && !forceAuthentication) return true;
    busy = true;
    _emit();
    try {
      return await _verify(reason);
    } finally {
      busy = false;
      if (_backgrounded && issue != null) deviceLocked();
      _emit();
    }
  }

  /// Keep an independent, native authentication prompt under the same lifecycle
  /// guard as app unlock. The operation must enforce its own key access policy.
  Future<T> runSystemAuthentication<T>(Future<T> Function() operation) async {
    if (!ready || busy || (enabled && !unlocked)) {
      throw StateError('App authentication is unavailable');
    }
    busy = true;
    _emit();
    try {
      return await operation();
    } finally {
      busy = false;
      _emit();
    }
  }

  Future<void> skipSetup() async {
    if (!ready || configured || busy) return;
    busy = true;
    _emit();
    try {
      await storage.write(policyKey, Uint8List.fromList([0]));
      configured = true;
      issue = null;
    } catch (_) {
      issue = AppLockIssue.storage;
    } finally {
      busy = false;
      _emit();
    }
  }

  void deviceLocked() {
    _lockGeneration++;
    unlocked = false;
    final endSession = endAddressBookSession;
    if (endSession != null) unawaited(endSession().catchError((Object _) {}));
    _emit();
  }

  void endSession() => deviceLocked();

  void lifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        // NFC, biometrics and permission sheets can take focus while the app
        // remains visible. Keep the current surface; only hide when not visible.
        // Do not clear an existing background cover before resumed either.
        break;
      case AppLifecycleState.hidden:
        obscured = enabled;
      case AppLifecycleState.paused:
        _backgrounded = true;
        obscured = enabled;
        if (!busy) _backgroundAt ??= _now();
      case AppLifecycleState.resumed:
        _backgrounded = false;
        final since = _backgroundAt;
        if (enabled &&
            since != null &&
            _now().difference(since) >= backgroundTimeout) {
          deviceLocked();
        }
        _backgroundAt = null;
        obscured = false;
      case AppLifecycleState.detached:
        break;
    }
    _emit();
  }

  Future<void> openSettings() async {
    try {
      await channel.invokeMethod<void>('openSecuritySettings');
    } catch (_) {
      issue = AppLockIssue.unavailable;
      _emit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
