import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final aaveEarnRepositoryProvider = Provider<AaveEarnRepository>((ref) {
  final preferences = ref.watch(appPreferencesProvider);
  final config = ref.watch(appConfigProvider);
  return AaveEarnRepository(
    readCache: () => preferences.getString(AppPreferenceKeys.aaveEarnCatalog),
    writeCache: (value) =>
        preferences.setString(AppPreferenceKeys.aaveEarnCatalog, value),
    catalogLoader: () => AaveEarnRepository.fetchCatalog(config),
  );
});

class AaveEarnRepository {
  AaveEarnRepository({
    required this.readCache,
    required this.writeCache,
    required this.catalogLoader,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<String?> Function() readCache;
  final Future<void> Function(String) writeCache;
  final Future<Map<String, dynamic>> Function() catalogLoader;
  final DateTime Function() _now;
  EarnCatalog? _memory;
  Future<EarnCatalog>? _pending;

  Future<EarnCatalog?> readCached() async {
    if (_memory != null) return _memory;
    final raw = await readCache();
    if (raw == null) return null;
    try {
      _memory = EarnCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      return null; // Invalid persisted data must be replaced by an API query.
    } on TypeError {
      return null;
    }
    return _memory;
  }

  Future<EarnCatalog> load({bool force = false}) {
    final active = _pending;
    if (active != null) return active;
    final task = _load(force);
    _pending = task;
    return task.whenComplete(() => _pending = null);
  }

  Future<EarnCatalog> _load(bool force) async {
    final cached = await readCached();
    if (!force && cached != null && cached.isFresh(_now())) return cached;
    final catalog = EarnCatalog.fromJson(await catalogLoader());
    await writeCache(jsonEncode(catalog.toJson()));
    _memory = catalog;
    return catalog;
  }

  static Future<Map<String, dynamic>> fetchCatalog(AppConfig config) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final input = '$timestamp$authKey';
    final token = sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
    final path =
        '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-earn/aave/catalog';
    final uri = config.apiBaseUri.replace(
      path: path,
      queryParameters: {'timestamp': timestamp},
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.headers.set('token', token);
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final body = jsonDecode(
        await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 30)),
      );
      if (response.statusCode != HttpStatus.ok ||
          body is! Map ||
          int.tryParse(body['code']?.toString() ?? '') != HttpStatus.ok ||
          body['data'] is! Map) {
        throw HttpException(
          'Aave catalog server request failed (${response.statusCode})',
        );
      }
      return Map<String, dynamic>.from(body['data'] as Map);
    } finally {
      client.close(force: true);
    }
  }
}
