import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:crypto/crypto.dart';

/// Reads the same server balance summary consumed by the wallet assets screen.
/// A summary is a server snapshot, not proof of spendable on-chain funds.
class WalletBalanceClient {
  const WalletBalanceClient(this.baseUri);
  final Uri baseUri;

  Future<WalletAssetBalanceRecord> earnAssetBalance({
    required String walletId,
    required int chainId,
    required String contractAddress,
    required String owner,
  }) async {
    final params = <String, String>{
      'walletId': walletId,
      'chainId': chainId.toString(),
      'contractAddress': contractAddress,
      'owner': owner,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = baseUri.replace(
        path:
            '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-earn/aave/balance',
        query: null,
        fragment: null,
      );
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'UTF-8',
      );
      request.headers.set('Token', walletServerToken(params));
      request.write(
        params.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Earn balance query failed (${response.statusCode})',
        );
      }
      final envelope = jsonDecode(body);
      if (envelope is! Map<String, dynamic> ||
          int.tryParse(envelope['code']?.toString() ?? '') != HttpStatus.ok ||
          envelope['data'] is! Map<String, dynamic>) {
        throw const FormatException('Earn balance query was rejected');
      }
      return WalletAssetBalanceRecord.fromJson(
        Map<String, Object?>.from(envelope['data'] as Map),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<List<WalletAssetBalanceRecord>> summary({
    required String walletId,
    required WalletNetwork network,
    required String chainCode,
  }) async {
    final params = {
      'walletId': walletId,
      'network': network.name,
      'chainCode': chainCode,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final keys = params.keys.toList()..sort();
    final input = keys.map((key) => params[key]!).join() + authKey;
    final token = sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = baseUri.replace(
        path:
            '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-wallet-assets/balances/summary',
        queryParameters: params,
      );
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.headers.set('token', token);
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Wallet balance query failed (${response.statusCode})',
        );
      }
      final envelope = jsonDecode(body);
      if (envelope is! Map<String, dynamic> ||
          int.tryParse(envelope['code']?.toString() ?? '') != HttpStatus.ok) {
        throw const FormatException('Wallet balance query was rejected');
      }
      final data = envelope['data'];
      if (data is! Map<String, dynamic> || data['balances'] is! List) {
        throw const FormatException('Invalid wallet balance summary');
      }
      return (data['balances'] as List)
          .map((value) {
            if (value is! Map<String, dynamic>) {
              throw const FormatException('Invalid wallet balance record');
            }
            return WalletAssetBalanceRecord.fromJson(value);
          })
          .toList(growable: false);
    } finally {
      client.close(force: true);
    }
  }
}
