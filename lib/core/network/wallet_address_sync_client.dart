import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

abstract class WalletAddressSyncClient {
  Future<void> synchronize({
    required String walletId,
    required String publicKey,
    required WalletNetwork network,
    required Object? addressPayload,
  });
}

abstract interface class WalletRegistrationClient {
  Future<void> registerWallet({
    required String walletId,
    required String publicKey,
    required WalletNetwork? network,
    required Object? addressPayload,
  }) async {}
}

class WalletRegistrationService {
  WalletRegistrationService(this._cache, this._client);

  static const pendingKey = 'pendingWalletRegistrations';
  final Future<CacheRepository> _cache;
  final WalletRegistrationClient _client;
  Future<void> _operations = Future<void>.value();
  Future<void>? _retrying;

  Future<void> enqueue({
    required String walletId,
    required String publicKey,
    required WalletNetwork network,
    required Object? addressPayload,
  }) {
    return _serialize(() async {
      final cache = await _cache;
      final pending = _decodePending(await cache.get(pendingKey));
      pending[walletId] = <String, Object?>{
        'walletId': walletId,
        'publicKey': publicKey,
        'network': network.name,
        'addressPayload': addressPayload,
      };
      await cache.put(pendingKey, pending);
    });
  }

  Future<void> retryPending() {
    final active = _retrying;
    if (active != null) return active;
    final retry = _retryPending();
    _retrying = retry;
    return retry.whenComplete(() {
      if (identical(_retrying, retry)) _retrying = null;
    });
  }

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _operations.then((_) => operation());
    _operations = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return result;
  }

  Future<void> _retryPending() async {
    final pending = await _serialize(() async {
      final cache = await _cache;
      return _decodePending(await cache.get(pendingKey));
    });
    for (final entry in pending.entries.toList()) {
      final task = entry.value;
      try {
        await _client.registerWallet(
          walletId: task['walletId']! as String,
          publicKey: task['publicKey']! as String,
          network: _parseNetwork(task['network']),
          addressPayload: task['addressPayload'],
        );
        await _serialize(() async {
          final cache = await _cache;
          final latest = _decodePending(await cache.get(pendingKey));
          if (_deepEquals(latest[entry.key], task)) {
            latest.remove(entry.key);
            if (latest.isEmpty) {
              await cache.remove(pendingKey);
            } else {
              await cache.put(pendingKey, latest);
            }
          }
        });
      } catch (error) {
        debugPrint('Wallet registration deferred: $error');
      }
    }
  }

  Map<String, Map<String, Object?>> _decodePending(Object? value) {
    if (value is! Map) return <String, Map<String, Object?>>{};
    return value.map((key, task) {
      return MapEntry(key.toString(), Map<String, Object?>.from(task! as Map));
    });
  }

  WalletNetwork? _parseNetwork(Object? value) {
    for (final network in WalletNetwork.values) {
      if (network.name == value) return network;
    }
    return null;
  }

  bool _deepEquals(Object? left, Object? right) {
    if (identical(left, right)) return true;
    if (left is Map && right is Map) {
      if (left.length != right.length) return false;
      for (final entry in left.entries) {
        if (!right.containsKey(entry.key) ||
            !_deepEquals(entry.value, right[entry.key])) {
          return false;
        }
      }
      return true;
    }
    if (left is List && right is List) {
      if (left.length != right.length) return false;
      for (var index = 0; index < left.length; index++) {
        if (!_deepEquals(left[index], right[index])) return false;
      }
      return true;
    }
    return left == right;
  }
}

/// A rejected HTTP response or an invalid API envelope, without response bodies
/// that could contain device tokens or gateway diagnostics with sensitive data.
class PushDeviceSyncException implements Exception {
  const PushDeviceSyncException({
    required this.operation,
    required this.statusCode,
    required this.contentType,
    required this.reason,
    this.businessCode,
  });

  final String operation;
  final int statusCode;
  final String? contentType;
  final String reason;
  final int? businessCode;

  @override
  String toString() =>
      'Push device $operation failed: $reason '
      '(HTTP $statusCode, code=$businessCode, contentType=$contentType)';
}

class HttpWalletAddressSyncClient
    implements WalletAddressSyncClient, WalletRegistrationClient {
  const HttpWalletAddressSyncClient(this.config);

  static const _connectionTimeout = Duration(seconds: 15);
  static const _responseTimeout = Duration(seconds: 30);
  final AppConfig config;

  String get _sourceApp => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'A',
    TargetPlatform.iOS => 'I',
    _ => throw UnsupportedError('Wallet registration supports Android and iOS'),
  };

  String get _userAgent => 'Qwold ${_sourceApp == 'I' ? 'iPhone' : 'Android'}';

  @override
  Future<void> registerWallet({
    required String walletId,
    required String publicKey,
    required WalletNetwork? network,
    required Object? addressPayload,
  }) async {
    final params = <String, String>{
      'walletId': walletId,
      'addressJson': addressPayload is String
          ? addressPayload
          : jsonEncode(addressPayload),
      'sourceApp': _sourceApp,
      'cardSn1': '0',
      'cardSn2': '0',
      'cardSn3': '0',
      'publicKey': publicKey,
      if (network != null) 'network': network.name,
    };
    final client = HttpClient();
    client.connectionTimeout = _connectionTimeout;
    client.userAgent = _userAgent;
    try {
      final request = await client
          .postUrl(
            config.apiBaseUri.replace(
              path:
                  '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-app-client/register',
            ),
          )
          .timeout(_connectionTimeout);
      request.headers.set('token', _signRequest(params, authKey: 's2fnect'));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        params.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(_responseTimeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_responseTimeout);
      final envelope = jsonDecode(body);
      final code = envelope is Map<Object?, Object?>
          ? int.tryParse(envelope['code']?.toString() ?? '')
          : null;
      if (response.statusCode != HttpStatus.ok ||
          (code != null && code != HttpStatus.ok)) {
        throw HttpException(
          'Wallet registration failed (${response.statusCode}/$code)',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> synchronize({
    required String walletId,
    required String publicKey,
    required WalletNetwork network,
    required Object? addressPayload,
  }) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final params = <String, String>{
      'walletId': walletId,
      'network': network.name,
      'addressJson': addressPayload is String
          ? addressPayload
          : jsonEncode(addressPayload),
      'publicKey': publicKey,
      'timestamp': timestamp,
    };
    final client = HttpClient();
    client.connectionTimeout = _connectionTimeout;
    client.userAgent = _userAgent;
    try {
      final request = await client
          .postUrl(
            config.apiBaseUri.replace(
              path:
                  '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-wallet-assets/addresses/sync',
            ),
          )
          .timeout(_connectionTimeout);
      request.headers.set('token', _signRequest(params));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        params.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(_responseTimeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_responseTimeout);
      final envelope = jsonDecode(body);
      final code = envelope is Map<Object?, Object?>
          ? int.tryParse(envelope['code']?.toString() ?? '')
          : null;
      if (response.statusCode != HttpStatus.ok || code != HttpStatus.ok) {
        final message = envelope is Map<Object?, Object?>
            ? envelope['msg']?.toString()
            : null;
        throw HttpException(
          'Wallet address sync failed (${response.statusCode}/$code)${message == null ? '' : ': $message'}',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> updatePushDevice({
    required String walletId,
    required String provider,
    required String deviceToken,
    required bool register,
  }) async {
    final params = <String, String>{
      'walletId': walletId,
      'deviceToken': deviceToken,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      if (register) 'platform': provider,
    };
    final client = HttpClient()..connectionTimeout = _connectionTimeout;
    try {
      final request = await client
          .postUrl(
            config.apiBaseUri.replace(
              path:
                  '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-push/devices/${register ? 'register' : 'unregister'}',
            ),
          )
          .timeout(_connectionTimeout);
      request.headers.set('token', _signRequest(params));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Qwold ${Platform.isIOS ? "iPhone" : "Android"}',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        params.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(_responseTimeout);
      PushDeviceSyncException failure(String reason, {int? businessCode}) =>
          PushDeviceSyncException(
            operation: register ? 'register' : 'unregister',
            statusCode: response.statusCode,
            contentType: response.headers.contentType?.mimeType,
            reason: reason,
            businessCode: businessCode,
          );
      // Gateways can return HTML (e.g. 502/503) instead of the API envelope.
      // Preserve the HTTP cause before attempting to decode a success response.
      if (response.statusCode != HttpStatus.ok) {
        throw failure('http_error');
      }
      Object? body;
      try {
        body = jsonDecode(
          await response
              .transform(utf8.decoder)
              .join()
              .timeout(_responseTimeout),
        );
      } on FormatException {
        throw failure('invalid_json');
      }
      final code = body is Map
          ? int.tryParse(body['code']?.toString() ?? '')
          : null;
      if (code == null) {
        throw failure('invalid_envelope');
      }
      if (code != HttpStatus.ok) {
        throw failure('api_rejected', businessCode: code);
      }
    } finally {
      client.close(force: true);
    }
  }

  String _signRequest(Map<String, String> values, {String? authKey}) {
    authKey ??= r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final keys = values.keys.toList()..sort();
    final input = keys.map((key) => values[key]!).join() + authKey;
    return sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
  }
}
