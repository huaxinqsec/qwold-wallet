import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:qwold/core/notifications/wallet_push_registration.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences implements SharedPreferencesAsync {
  final _values = <String, String>{};
  String? get saved => _values['wallet_push_registrations_v2'];
  @override
  Future<String?> getString(String key) async => _values[key];
  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallets implements WalletRepository {
  WalletRecord? current;
  @override
  Future<WalletRecord?> getCurrent() async => current;
  List<WalletRecord>? all;
  @override
  Future<List<WalletRecord>> list({bool includeDeleting = false}) async =>
      all ?? [if (current != null) current!];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements HttpWalletAddressSyncClient {
  final calls = <String>[];
  bool failUnregister = false;
  bool failRegister = false;
  @override
  Future<void> updatePushDevice({
    required String walletId,
    required String provider,
    required String deviceToken,
    required bool register,
  }) async {
    calls.add('${register ? 'register' : 'unregister'}:$walletId:$deviceToken');
    if (register && failRegister) {
      throw const PushDeviceSyncException(
        operation: 'register',
        statusCode: 502,
        contentType: 'text/html',
        reason: 'http_error',
      );
    }
    if (!register && failUnregister) throw StateError('offline');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.huaxin.wallet.qwold/push');
  late _Preferences preferences;
  late _Wallets wallets;
  late _Client client;
  late WalletPushRegistration service;
  Object? response;
  setUp(() {
    preferences = _Preferences();
    wallets = _Wallets();
    client = _Client();
    wallets.current = WalletRecord(
      id: 'wallet',
      cardType: WalletCardType.values.first,
      publicKeyHex: 'public',
      createdAt: DateTime(2026),
    );
    response = {'provider': 'FCM', 'token': 'old'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => response);
    service = WalletPushRegistration(
      Future.value(wallets),
      client,
      preferences: preferences,
    );
  });
  tearDown(() {
    service.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test(
    'failed HTTP registration is not saved and retries after recovery',
    () async {
      client.failRegister = true;
      await service.synchronize();
      expect(preferences.saved, isNull);
      client.failRegister = false;
      await service.synchronize();
      expect(preferences.saved, isNotNull);
      expect(client.calls, ['register:wallet:old', 'register:wallet:old']);
    },
  );
  test(
    'rotates tokens by unregistering old binding before registering new',
    () async {
      await service.synchronize();
      response = {'provider': 'FCM', 'token': 'new'};
      await service.synchronize();
      expect(client.calls, [
        'register:wallet:old',
        'unregister:wallet:old',
        'register:wallet:new',
      ]);
    },
  );
  test('keeps old binding pending when unregister fails and retries after recovery', () async {
    await service.synchronize();
    final saved = preferences.saved;
    client.failUnregister = true;
    wallets.current = null;
    await service.synchronize();
    expect(preferences.saved, saved);
    client.failUnregister = false;
    await service.synchronize();
    expect(preferences.saved, isNull);
    expect(client.calls.last, 'unregister:wallet:old');
  });
  test('wallet removal during native permission request cannot register stale wallet', () async {
    final registration = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => registration.future);
    final pending = service.synchronize();
    await Future<void>.delayed(Duration.zero);
    wallets.current = null;
    final removal = service.synchronize();
    registration.complete({'provider': 'APNS', 'token': 'new'});
    await pending;
    await removal;
    expect(client.calls, isEmpty);
    expect(preferences.saved, isNull);
  });
  test('revoked notification permission removes server binding', () async {
    await service.synchronize();
    response = {'status': 'denied'};
    await service.synchronize();
    expect(client.calls.last, 'unregister:wallet:old');
    expect(preferences.saved, isNull);
  });
  test('retained wallets share the device token and switching does not unregister either', () async {
    final a = wallets.current!;
    final b = WalletRecord(
      id: 'second',
      cardType: a.cardType,
      publicKeyHex: 'other',
      createdAt: a.createdAt,
    );
    wallets.all = [a, b];
    await service.synchronize();
    wallets.current = b;
    await service.synchronize();
    expect(client.calls, [
      'register:wallet:old',
      'register:second:old',
      'register:wallet:old',
      'register:second:old',
    ]);
    wallets.all = [b];
    await service.synchronize();
    expect(client.calls.sublist(4), [
      'unregister:wallet:old',
      'register:second:old',
    ]);
  });
  test(
    'upgrades the legacy binding without losing its unregister retry',
    () async {
      await preferences.setString(
        'wallet_push_registration_v1',
        '{"walletId":"wallet","provider":"FCM","token":"legacy"}',
      );
      client.failUnregister = true;
      await service.synchronize();
      expect(
        await preferences.getString('wallet_push_registration_v1'),
        isNotNull,
      );
      client.failUnregister = false;
      await service.synchronize();
      expect(client.calls.last, 'register:wallet:old');
      expect(
        await preferences.getString('wallet_push_registration_v1'),
        isNull,
      );
      expect(preferences.saved, isNotNull);
    },
  );
}
