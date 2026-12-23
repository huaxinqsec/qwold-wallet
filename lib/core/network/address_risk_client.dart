import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'wallet_server_build_client.dart';

/// Optional advisory screening. No unavailable result can block a transfer.
class AddressRiskClient {
  const AddressRiskClient({required this.baseUri});
  final Uri baseUri;

  Future<Map<String, Object?>> check({
    required String network,
    required String code,
    required String chainId,
    required String address,
  }) async {
    if (network.toLowerCase() != 'mainnet') {
      return const {'status': 'skipped'};
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      return await (() async {
        final parameters = <String, String>{
          'network': network,
          'code': code,
          'chainId': chainId,
          'address': address,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        };
        final uri = baseUri.replace(
          path:
              '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-chain-gateway/address-risk/check',
          query: null,
          fragment: null,
        );
        final request = await client.postUrl(uri);
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
          charset: 'UTF-8',
        );
        request.headers.set('Token', walletServerToken(parameters));
        request.write(Uri(queryParameters: parameters).query);
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          return <String, Object?>{'status': 'unavailable'};
        }
        final decoded = jsonDecode(await utf8.decoder.bind(response).join());
        if (decoded is! Map ||
            ![0, 200].contains(int.tryParse('${decoded['code']}')) ||
            decoded['data'] is! Map) {
          return <String, Object?>{'status': 'unavailable'};
        }
        return Map<String, Object?>.from(decoded['data'] as Map);
      })().timeout(const Duration(seconds: 5));
    } catch (_) {
      return const {'status': 'unavailable'};
    } finally {
      client.close(force: true);
    }
  }
}
