import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final earnWithdrawClientProvider = Provider<EarnWithdrawClient>(
  (ref) => EarnWithdrawClient(ref.watch(appConfigProvider).apiBaseUri),
);

class EarnWithdrawClient {
  const EarnWithdrawClient(this.baseUri);
  final Uri baseUri;

  Future<Map<String, Object?>> request(Map<String, Object?> intent) async {
    final params = intent.map((key, value) => MapEntry(key, value.toString()))
      ..['timestamp'] = DateTime.now().millisecondsSinceEpoch.toString();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = baseUri.replace(
        path:
            '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-earn/aave/withdraw',
        query: null,
        fragment: null,
      );
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 20));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'UTF-8',
      );
      request.headers.set('Token', walletServerToken(params));
      request.write(
        params.entries
            .map(
              (e) =>
                  '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 45),
      );
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw StateError('Withdrawal service HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map ||
          decoded['code'] != 200 ||
          decoded['data'] is! Map) {
        throw StateError(
          decoded is Map
              ? '${decoded['msg'] ?? 'Withdrawal preparation failed'}'
              : 'Invalid withdrawal response',
        );
      }
      return Map<String, Object?>.from(decoded['data'] as Map);
    } finally {
      client.close(force: true);
    }
  }
}
