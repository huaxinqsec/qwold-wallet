import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final solanaStakingClientProvider = Provider<SolanaStakingClient>(
  (ref) => SolanaStakingClient(ref.watch(appConfigProvider).apiBaseUri),
);

class SolanaStakingClient {
  const SolanaStakingClient(this.baseUri);
  final Uri baseUri;
  Future<Map<String, Object?>> request(Map<String, Object?> intent) async {
    final params = intent.map((k, v) => MapEntry(k, v.toString()))
      ..['timestamp'] = DateTime.now().millisecondsSinceEpoch.toString();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client
          .postUrl(
            baseUri.replace(
              path:
                  '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-earn/solana/staking',
              query: null,
              fragment: null,
            ),
          )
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
        const Duration(seconds: 60),
      );
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(body);
      if (response.statusCode != 200 ||
          decoded is! Map ||
          decoded['code'] != 200 ||
          decoded['data'] is! Map) {
        throw StateError('Solana staking request failed');
      }
      return Map<String, Object?>.from(decoded['data'] as Map);
    } finally {
      client.close(force: true);
    }
  }
}
