import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';

class EarnPositionsClient {
  EarnPositionsClient(this.baseUri);
  final Uri baseUri;
  final _last = <String, EarnPositionsSnapshot>{};
  final _pending = <String, Future<EarnPositionsSnapshot>>{};

  Future<EarnPositionsSnapshot> load(String walletId, String network) {
    final scope = '$walletId:$network';
    return _pending.putIfAbsent(
      scope,
      () => _load(walletId, network).whenComplete(() {
        _pending.remove(scope);
      }),
    );
  }

  Future<EarnPositionsSnapshot> _load(String walletId, String network) async {
    final json = await _get('positions', walletId, network);
    final snapshot = EarnPositionsSnapshot.fromJson(json)
        .retainUnavailable(_last['$walletId:$network']);
    _last['$walletId:$network'] = snapshot;
    return snapshot;
  }

  Future<EarnEarnings> earnings(String walletId, String network) async =>
      EarnEarnings.fromJson(await _get('earnings', walletId, network));

  Future<Map<String, dynamic>> activity(
    String walletId,
    String network,
    int start,
  ) => _get('activity', walletId, network, {'start': '$start', 'limit': '50'});

  Future<Map<String, dynamic>> _get(
    String endpoint,
    String walletId,
    String network, [
    Map<String, String> extra = const {},
  ]) async {
    final params = {
      'walletId': walletId,
      'network': network,
      ...extra,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = baseUri.replace(
        path:
            '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-earn/aave/$endpoint',
        queryParameters: params,
        fragment: null,
      );
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 15));
      request.headers.set('Token', walletServerToken(params));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = jsonDecode(
        await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode != 200 ||
          body is! Map ||
          body['code'] != 200 ||
          body['data'] is! Map) {
        throw const HttpException('Unable to load Aave positions');
      }
      return Map<String, dynamic>.from(body['data'] as Map);
    } finally {
      client.close(force: true);
    }
  }
}
