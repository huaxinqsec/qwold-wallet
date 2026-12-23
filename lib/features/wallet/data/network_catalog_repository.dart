import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:crypto/crypto.dart';

class NetworkCatalogRepository {
  NetworkCatalogRepository(this._cache, this._config);

  // v2 invalidates the old ETH/BNB-only catalog cached by early swap builds.
  static const _cacheKey = 'network_catalog:v2';
  final CacheRepository _cache;
  final AppConfig _config;
  Future<List<Map<String, dynamic>>>? _pending;

  Future<List<Map<String, dynamic>>> loadCached() async {
    final cached = await _cache.get(_cacheKey);
    return cached is List
        ? cached
              .whereType<Map<Object?, Object?>>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
        : <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> load() {
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final cachedValues = await loadCached();
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
      final token = sha1
          .convert(utf8.encode(base64Encode(utf8.encode(timestamp + authKey))))
          .toString();
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      try {
        final request = await client.getUrl(
          _config.apiBaseUri.replace(
            path:
                '${_config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-network/list',
            queryParameters: {'timestamp': timestamp},
          ),
        );
        request.headers.set('token', token);
        final response = await request.close();
        final decoded = jsonDecode(
          await response.transform(utf8.decoder).join(),
        );
        final values = decoded is Map<Object?, Object?>
            ? decoded['data']
            : null;
        if (values is! List) {
          throw const FormatException('Invalid network catalog');
        }
        final result = values
            .whereType<Map<Object?, Object?>>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        await _cache.put(_cacheKey, result);
        return result;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return cachedValues;
    }
  }
}
