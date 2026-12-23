import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:crypto/crypto.dart';

Future<Map<String, String>> loadNetworkIcons(AppConfig config) async {
  final cached = _networkIconsFuture;
  if (cached != null) return cached;
  final future = _loadNetworkIcons(config);
  _networkIconsFuture = future;
  return future;
}

Future<Map<String, String>>? _networkIconsFuture;

Future<Map<String, String>> _loadNetworkIcons(AppConfig config) async {
  try {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final input = base64Encode(utf8.encode(timestamp + authKey));
    final token = sha1.convert(utf8.encode(input)).toString();
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-network/list',
          queryParameters: {'timestamp': timestamp},
        ),
      );
      request.headers.set('token', token);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final values = decoded is Map ? decoded['data'] : null;
      if (values is! List) return const {};
      return {
        for (final value in values)
          if (value is Map &&
              value['coinSymbol'] != null &&
              value['icon'] is String)
            value['coinSymbol'].toString().toUpperCase():
                value['icon'] as String,
      };
    } finally {
      client.close(force: true);
    }
  } catch (_) {
    return const {};
  }
}
