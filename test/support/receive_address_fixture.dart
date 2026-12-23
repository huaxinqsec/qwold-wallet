import 'dart:convert';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:qwold/core/security/receive_address_protection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class ReceiveAddressFixture {
  static const channel = MethodChannel(
    'com.huaxin.wallet.qwold/receive_address',
  );
  static const defaultAddress = '0x02D7C7d8B9b75c760b20d96d102c5B51562d9E24';
  late WalletDatabase database;
  late CacheRepository cache;
  final storage = ReceiveMemoryStorage();
  late ReceiveAddressProtection protection;
  late WalletRecord wallet;
  late Map<String, Object?> payload;
  late ReceiveSdkTransport transport;
  bool allow = true;
  bool nativeUnlocked = false;
  bool failMac = false;
  int authCalls = 0;
  int macCalls = 0;

  static Future<ReceiveAddressFixture> create({
    String walletId = 'wallet-1',
    bool legacy = false,
    bool memoryCache = false,
  }) async {
    final fixture = ReceiveAddressFixture();
    sqfliteFfiInit();
    fixture.database = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    fixture.cache = memoryCache
        ? _MemoryCache(fixture.database.database)
        : CacheRepository(fixture.database.database);
    fixture.wallet = WalletRecord(
      id: walletId,
      cardType: WalletCardType.singleNonce,
      publicKeyHex: 'untrusted-db-public-key',
      createdAt: DateTime(2026),
    );
    await WalletRepository(fixture.database.database).save(fixture.wallet);
    fixture.payload = {
      'ethereum': {'address': defaultAddress},
    };
    await fixture.cache.put('addressJson:$walletId', fixture.payload);
    await fixture.storage.write(
      'wallet-secrets-v1:$walletId',
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'publicKeyHex': 'trusted-ed-key',
            'secp256k1PublicKeyHex': 'trusted-secp-key',
            if (!legacy)
              'receiveAddressDigestsV2': receiveAddressEntriesV2(
                fixture.payload,
                walletId,
              ).keys.toList(),
          }),
        ),
      ),
    );
    if (memoryCache && !legacy) {
      final entries = receiveAddressEntriesV2(fixture.payload, walletId);
      await fixture.storage.write(
        ReceiveAddressProtection.entryKey(walletId),
        Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'version': 2,
              'walletId': walletId,
              'digests': entries.keys.toList(),
              'proofs': {
                for (final entry in entries.entries)
                  entry.key: base64Encode(
                    Hmac(
                      sha256,
                      List.filled(32, 7),
                    ).convert(utf8.encode(entry.value)).bytes,
                  ),
              },
            }),
          ),
        ),
      );
    }
    fixture.transport = ReceiveSdkTransport(fixture.payload);
    fixture.protection = ReceiveAddressProtection(
      storage: fixture.storage,
      cache: Future.value(fixture.cache),
      sdk: BlockchainSdkApi(fixture.transport),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'authenticate':
              fixture.authCalls++;
              fixture.nativeUnlocked = fixture.allow;
              return fixture.allow;
            case 'endSession':
              fixture.nativeUnlocked = false;
              return null;
            case 'mac':
              fixture.macCalls++;
              if (fixture.failMac || !fixture.nativeUnlocked) {
                throw PlatformException(code: 'LOCKED');
              }
              return Uint8List.fromList(
                Hmac(
                  sha256,
                  List.filled(32, 7),
                ).convert((call.arguments as Map)['data'] as Uint8List).bytes,
              );
          }
          throw UnsupportedError(call.method);
        });
    return fixture;
  }

  List<Override> get overrides => [
    activeWalletProvider.overrideWith((ref) async => wallet),
    walletNetworkProvider.overrideWith(_Mainnet.new),
    receiveAddressProtectionProvider.overrideWithValue(protection),
  ];

  Future<void> close() async {
    protection.dispose();
    await database.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}

class _Mainnet extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class ReceiveMemoryStorage implements SecureStorage {
  final values = <String, Uint8List>{};
  String? failWriteKey;
  bool readOnly = false;
  @override
  Future<Uint8List?> read(String key) async => values[key] == null
      ? null
      : readOnly
      ? Uint8List.fromList(values[key]!).asUnmodifiableView()
      : Uint8List.fromList(values[key]!);
  @override
  Future<void> write(String key, Uint8List value) async {
    if (key == failWriteKey) throw StateError('Secure store write unavailable');
    values[key] = Uint8List.fromList(value);
  }

  @override
  Future<bool> containsKey(String key) async => values.containsKey(key);
  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class ReceiveSdkTransport implements BlockchainSdkTransport {
  ReceiveSdkTransport(this.payload);
  final Object payload;
  int calls = 0;
  Map<String, Object?>? lastRequest;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (handler != 'getAccountAddrsByPublicKey') {
      throw UnsupportedError(handler);
    }
    calls++;
    lastRequest = request;
    return {'addressObj': payload};
  }
}

class _MemoryCache extends CacheRepository {
  _MemoryCache(super.database);
  final values = <String, Object>{};
  @override
  Future<void> put(String key, Object value) async {
    values[key] = jsonDecode(jsonEncode(value)) as Object;
  }

  @override
  Future<Object?> get(String key) async => values[key];
  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }
}
