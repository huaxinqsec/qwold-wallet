import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only public device tokens are persisted. Provider private keys never enter the App.
class WalletPushRegistration {
  WalletPushRegistration(
    this._wallets,
    this._client, {
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tokenChanged') await synchronize();
    });
  }
  static const _channel = MethodChannel('com.huaxin.wallet.qwold/push');
  static const _preferenceKey = 'wallet_push_registrations_v2';
  static const _legacyKey = 'wallet_push_registration_v1';
  final Future<WalletRepository> _wallets;
  final HttpWalletAddressSyncClient _client;
  final SharedPreferencesAsync _preferences;
  bool _again = false;
  Future<void>? _running;
  Timer? _timer;
  bool _disposed = false;

  void start() {
    if (_disposed) return;
    _timer ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(synchronize()),
    );
    unawaited(synchronize());
  }

  Future<void> synchronize() {
    if (_disposed) return Future.value();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _drain().whenComplete(() => _running = null);
  }

  Future<void> _drain() async {
    do {
      _again = false;
      try {
        await _synchronize();
      } on PushDeviceSyncException catch (error) {
        AppLogger.warning(
          'Push device synchronization deferred',
          context: {
            'operation': error.operation,
            'httpStatus': error.statusCode,
            'businessCode': error.businessCode,
            'contentType': error.contentType,
            'reason': error.reason,
          },
        );
      } catch (error, stackTrace) {
        AppLogger.error(
          'Push device synchronization failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    } while (_again && !_disposed);
  }

  Future<void> _synchronize() async {
    final repository = await _wallets;
    final wallets = await repository.list();
    final raw = await _preferences.getString(_preferenceKey);
    final legacy = await _preferences.getString(_legacyKey);
    final bindings = <Map<String, dynamic>>[
      if (raw != null)
        ...(jsonDecode(raw) as List).map(
          (v) => Map<String, dynamic>.from(v as Map),
        ),
      if (raw == null && legacy != null)
        Map<String, dynamic>.from(jsonDecode(legacy) as Map),
    ];
    Future<void> persist() async {
      if (bindings.isEmpty) {
        await _preferences.remove(_preferenceKey);
      } else {
        await _preferences.setString(_preferenceKey, jsonEncode(bindings));
      }
      await _preferences.remove(_legacyKey);
    }

    Map<String, dynamic>? native;
    if (wallets.isNotEmpty) {
      native = await _channel
          .invokeMapMethod<String, dynamic>('register')
          .timeout(const Duration(seconds: 20));
      if (_disposed) return;
      if (!(native?['token'] is String && native?['provider'] is String) &&
          native?['status'] != 'denied') {
        return;
      }
    }
    if (_disposed) return;
    final latest = await repository.list();
    final ids = latest.map((w) => w.id).toSet();
    if (ids.length != wallets.length ||
        !wallets.every((w) => ids.contains(w.id))) {
      _again = true;
      return;
    }
    final desired = <Map<String, dynamic>>[
      if (native?['token'] is String && native?['provider'] is String)
        for (final wallet in latest)
          {
            'walletId': wallet.id,
            'provider': native!['provider'],
            'token': native['token'],
          },
    ];
    bool same(Map<String, dynamic> a, Map<String, dynamic> b) =>
        a['walletId'] == b['walletId'] &&
        a['provider'] == b['provider'] &&
        a['token'] == b['token'];
    for (final previous in bindings.toList()) {
      if (desired.any((b) => same(previous, b))) continue;
      await _client.updatePushDevice(
        walletId: previous['walletId'] as String,
        provider: previous['provider'] as String,
        deviceToken: previous['token'] as String,
        register: false,
      );
      bindings.remove(previous);
      await persist();
    }
    for (final binding in desired) {
      if (_disposed) return;
      if (!(await repository.list()).any((w) => w.id == binding['walletId'])) {
        _again = true;
        continue;
      }
      await _client.updatePushDevice(
        walletId: binding['walletId'] as String,
        provider: binding['provider'] as String,
        deviceToken: binding['token'] as String,
        register: true,
      );
      if (!bindings.any((b) => same(binding, b))) bindings.add(binding);
      await persist();
    }
    final after = await repository.list();
    if (after.length != ids.length || !after.every((w) => ids.contains(w.id))) {
      _again = true;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _channel.setMethodCallHandler(null);
  }
}
