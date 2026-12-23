import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final receiveAddressProtectionProvider = Provider<ReceiveAddressProtection>((
  ref,
) {
  final protection = ReceiveAddressProtection(
    storage: ref.read(secureStorageProvider),
    cache: ref.read(cacheRepositoryProvider.future),
    sdk: ref.read(blockchainSdkApiProvider),
    authenticate: (reason) => ref
        .read(appLockProvider)
        .runSystemAuthentication(
          () async =>
              await const MethodChannel(
                'com.huaxin.wallet.qwold/receive_address',
              ).invokeMethod<bool>('authenticate', {'reason': reason}) ??
              false,
        ),
  );
  ref.onDispose(protection.dispose);
  return protection;
});

/// This vault never changes balances, signing keys, address derivation or the DB
/// schema. Its session is independent of whether the optional app lock is on.
class ReceiveAddressProtection extends ChangeNotifier {
  ReceiveAddressProtection({
    required this.storage,
    required this.cache,
    required this.sdk,
    MethodChannel? channel,
    this.authenticate,
  }) : channel =
           channel ??
           const MethodChannel('com.huaxin.wallet.qwold/receive_address') {
    this.channel.setMethodCallHandler((call) async {
      if (call.method == 'deviceLocked') await endSession();
    });
  }

  final SecureStorage storage;
  final Future<CacheRepository> cache;
  final BlockchainSdkApi sdk;
  final MethodChannel channel;
  final Future<bool> Function(String reason)? authenticate;
  static const sessionDuration = Duration(minutes: 1);
  bool authorized = false;
  bool authenticating = false;
  int _generation = 0;
  String? _wallet;
  WalletNetwork? _network;
  Timer? _expiry;
  bool _disposed = false;

  Future<void> authorize(
    String wallet,
    WalletNetwork network,
    String reason,
  ) async {
    if (authorized && _wallet == wallet && _network == network) return;
    if (authenticating) throw StateError('Authentication already active');
    authenticating = true;
    try {
      await endSession();
      final generation = _generation;
      final success = authenticate != null
          ? await authenticate!(reason)
          : await channel.invokeMethod<bool>('authenticate', {
              'reason': reason,
            });
      if (success != true || generation != _generation || _disposed) {
        throw StateError('Receive address authentication cancelled');
      }
      authorized = true;
      _wallet = wallet;
      _network = network;
      _expiry = Timer(sessionDuration, () {
        unawaited(endSession().catchError((Object _) {}));
      });
    } finally {
      authenticating = false;
    }
  }

  void _check(int generation, String wallet, WalletNetwork network) {
    if (_disposed ||
        !authorized ||
        generation != _generation ||
        _wallet != wallet ||
        _network != network) {
      throw ReceiveAddressFailure('sessionExpired');
    }
  }

  static String migrationKey(String wallet) => 'receive-baseline-v1:$wallet';

  Future<T> _stage<T>(String code, Future<T> Function() operation) async {
    try {
      return await operation();
    } on ReceiveAddressFailure {
      rethrow;
    } catch (error) {
      // Preserve only the type; exception messages may contain wallet data.
      throw ReceiveAddressFailure(
        code,
        causeType: error.runtimeType.toString(),
      );
    }
  }

  Future<Object> load(
    String wallet,
    WalletNetwork network, {
    AddressRecord? address,
  }) => _stage('addressData', () => _load(wallet, network, address: address));

  static String entryKey(String wallet) => 'receive-entries-v2:$wallet';

  Future<Map<String, dynamic>?> _readRecord(String key) async {
    final stored = await _stage('identityStorage', () => storage.read(key));
    if (stored == null) return null;
    final bytes = Uint8List.fromList(stored);
    try {
      return await _stage(
        'identityDecode',
        () async =>
            Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map),
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<String> _mac(String identity) async {
    final mac = await _stage(
      'deviceKey',
      () => channel.invokeMethod<Uint8List>('mac', {
        'data': Uint8List.fromList(utf8.encode(identity)),
      }),
    );
    if (mac == null || mac.length != 32) {
      throw ReceiveAddressFailure('deviceKey');
    }
    return base64Encode(mac);
  }

  Future<Object> _derive(Map<String, dynamic> secrets) async {
    final secp = secrets['secp256k1PublicKeyHex'];
    final ed = secrets['publicKeyHex'];
    if (secp is! String || secp.isEmpty || ed is! String || ed.isEmpty) {
      throw ReceiveAddressFailure('publicKeysMissing');
    }
    final response = await _stage(
      'derivation',
      () => sdk.call('getAccountAddrsByPublicKey', {
        'secp256k1PubKey': secp,
        'ed25519PubKey': ed,
      }),
    );
    return response['addressObj'] ?? response['data'] ?? response;
  }

  Future<Object> _load(
    String wallet,
    WalletNetwork network, {
    AddressRecord? address,
  }) async {
    final generation = _generation;
    _check(generation, wallet, network);
    final secrets = await _readRecord('wallet-secrets-v1:$wallet');
    if (secrets == null) throw ReceiveAddressFailure('identityMissing');
    final repository = await _stage('cacheReady', () => cache);
    Object? payload = await _stage(
      'addressStorage',
      () => repository.get('addressJson:$wallet'),
    );
    final registry = await _readRecord(entryKey(wallet));
    final proofs = <String, String>{};
    if (registry != null) {
      if (registry['version'] != 2 ||
          registry['walletId'] != wallet ||
          registry['proofs'] is! Map ||
          registry['digests'] is! List ||
          (registry['digests'] as List).any((value) => value is! String)) {
        throw ReceiveAddressFailure('baselineInvalid');
      }
      for (final entry in (registry['proofs'] as Map).entries) {
        if (entry.key is! String || entry.value is! String) {
          throw ReceiveAddressFailure('baselineInvalid');
        }
        proofs[entry.key as String] = entry.value as String;
      }
    }
    final seed = secrets['receiveAddressDigestsV2'];
    if (seed != null &&
        (seed is! List || seed.any((value) => value is! String))) {
      throw ReceiveAddressFailure('baselineInvalid');
    }
    final trustedDigests = <String>{
      if (seed is List) ...seed.cast<String>(),
      ...proofs.keys,
      if (registry != null) ...(registry['digests'] as List).cast<String>(),
    };
    Object? derived;
    final cacheMissing = payload == null;
    var migrated = false;

    // Version 1 is read only for the one-time upgrade. Never regenerate a
    // mismatched existing proof or rewrite wallet signing secrets.
    if (registry == null && seed == null) {
      Object? baseline = secrets['receiveAddressDigestV1'];
      if (baseline == null) {
        final old = await _readRecord(migrationKey(wallet));
        if (old != null) {
          if (old['version'] != 1 ||
              old['walletId'] != wallet ||
              old['digest'] is! String) {
            throw ReceiveAddressFailure('baselineInvalid');
          }
          baseline = old['digest'];
        }
      }
      if (baseline != null) {
        if (baseline is! String ||
            payload == null ||
            !constantTimeTextEquals(
              baseline,
              await _stage(
                'addressManifest',
                () async => receiveAddressDigest(payload),
              ),
            )) {
          throw ReceiveAddressFailure('addressMismatch');
        }
      } else {
        derived = await _derive(secrets);
        if (payload != null &&
            !await _stage(
              'legacyComparison',
              () async =>
                  legacyReceiveAddressesMatch(payload!, derived!, wallet),
            )) {
          throw ReceiveAddressFailure('addressMismatch');
        }
        payload ??= derived;
      }
      final oldProof = await _stage(
        'proofStorage',
        () => repository.get('receive-proof:v1:$wallet:${network.name}'),
      );
      if (oldProof != null) {
        final oldMac = await _mac(
          jsonEncode([
            1,
            wallet,
            network.name,
            receiveAddressManifest(payload),
          ]),
        );
        if (oldProof is! String || !constantTimeTextEquals(oldProof, oldMac)) {
          throw ReceiveAddressFailure('proofMismatch');
        }
      }
      trustedDigests.addAll(receiveAddressEntriesV2(payload, wallet).keys);
      migrated = true;
    }
    if (payload == null) throw ReceiveAddressFailure('addressMissing');
    final entries = await _stage(
      'addressManifest',
      () async => receiveAddressEntriesV2(payload, wallet, network: network),
    );
    if (address != null) {
      if (address.walletId != wallet || address.network != network) {
        throw ReceiveAddressFailure('addressMismatch');
      }
      final chain = canonicalWalletChainCode(address.tokenCode);
      entries.removeWhere((key, identity) {
        final values = jsonDecode(identity) as List;
        return values[4] != chain || values[6] != address.address;
      });
      if (entries.isEmpty) throw ReceiveAddressFailure('addressMismatch');
    }
    final unknown = entries.keys
        .where((id) => !trustedDigests.contains(id))
        .toSet();
    if (unknown.isNotEmpty) {
      derived ??= await _derive(secrets);
      final expected = await _stage(
        'derivation',
        () async => receiveAddressEntriesV2(derived, wallet, network: network),
      );
      if (!unknown.every(expected.containsKey)) {
        throw ReceiveAddressFailure('addressMismatch');
      }
    }
    var changed = registry == null;
    for (final entry in entries.entries) {
      _check(generation, wallet, network);
      final mac = await _mac(entry.value);
      final saved = proofs[entry.key];
      if (saved != null && !constantTimeTextEquals(saved, mac)) {
        throw ReceiveAddressFailure('proofMismatch');
      }
      if (saved == null) {
        proofs[entry.key] = mac;
        changed = true;
      }
    }
    _check(generation, wallet, network);
    if (changed) {
      if (!await _stage(
        'walletState',
        () => walletCanWrite(repository.database, wallet),
      )) {
        throw ReceiveAddressFailure('identityMissing');
      }
      if (cacheMissing) {
        await _stage(
          'addressStorage',
          () => repository.put('addressJson:$wallet', payload!),
        );
      }
      await _stage(
        'baselineStorage',
        () => storage.write(
          entryKey(wallet),
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'version': 2,
                'walletId': wallet,
                'proofs': proofs,
                'digests': {...trustedDigests, ...entries.keys}.toList(),
              }),
            ),
          ),
        ),
      );
      if (!await _stage(
        'walletState',
        () => walletCanWrite(repository.database, wallet),
      )) {
        await storage.delete(entryKey(wallet));
        throw ReceiveAddressFailure('identityMissing');
      }
    }
    _check(generation, wallet, network);
    if (migrated) {
      AppLogger.info('Receive address per-entry migration completed');
    }
    return payload;
  }

  void verifyAddress(Object payload, AddressRecord candidate) {
    if (!authorized ||
        candidate.walletId != _wallet ||
        candidate.network != _network) {
      throw StateError('Receive address context mismatch');
    }
    final records = receiveAddressRecords(
      payload,
      candidate.walletId,
      candidate.network,
    );
    final code = canonicalWalletChainCode(candidate.tokenCode);
    final matches = records.any(
      (record) =>
          record.address == candidate.address &&
          record.addressType == candidate.addressType &&
          canonicalWalletChainCode(record.tokenCode) == code,
    );
    if (!matches) {
      throw StateError('Receive address is not in the verified manifest');
    }
  }

  Future<void> endSession() async {
    _generation++;
    authorized = false;
    _wallet = null;
    _network = null;
    _expiry?.cancel();
    _expiry = null;
    if (!_disposed) notifyListeners();
    await channel.invokeMethod<void>('endSession');
  }

  @override
  void dispose() {
    _disposed = true;
    channel.setMethodCallHandler(null);
    _expiry?.cancel();
    _generation++;
    unawaited(
      channel.invokeMethod<void>('endSession').catchError((Object _) {}),
    );
    super.dispose();
  }
}

bool constantTimeTextEquals(String left, String right) {
  final a = utf8.encode(left), b = utf8.encode(right);
  var difference = a.length ^ b.length;
  final length = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < length; i++) {
    difference |= (i < a.length ? a[i] : 0) ^ (i < b.length ? b[i] : 0);
  }
  return difference == 0;
}

/// Stable, non-sensitive diagnostic codes suitable for device logs and UI.
class ReceiveAddressFailure extends StateError {
  ReceiveAddressFailure(this.code, {this.causeType})
    : super('Receive address protection: $code');
  final String code;
  final String? causeType;
}

/// Every cached address must belong to the same chain and network derived from
/// the protected keys. New SDK chains need not exist in an older wallet cache.
bool legacyReceiveAddressesMatch(Object cached, Object trusted, String wallet) {
  // Reject malformed/injected nodes before considering their receive projection.
  receiveAddressManifest(cached);
  receiveAddressManifest(trusted);
  var checked = 0;
  for (final network in WalletNetwork.values) {
    final expected = receiveAddressRecords(trusted, wallet, network);
    for (final old in receiveAddressRecords(cached, wallet, network)) {
      checked++;
      final chain = _legacyChain(old.tokenCode);
      if (!expected.any(
        (record) =>
            _legacyChain(record.tokenCode) == chain &&
            record.address == old.address &&
            record.addressType == old.addressType,
      )) {
        return false;
      }
    }
  }
  return checked > 0;
}

String _legacyChain(String code) => switch (code.toUpperCase()) {
  'FRACTALBITCOIN' => 'FB',
  _ => canonicalWalletChainCode(code),
};
