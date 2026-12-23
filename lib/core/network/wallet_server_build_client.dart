import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../logging/app_logger.dart';

class WalletServerBuildException implements Exception {
  const WalletServerBuildException(this.message);

  final String message;

  @override
  String toString() => 'WalletServerBuildException($message)';
}

class WalletServerBuildClient {
  const WalletServerBuildClient({
    required this.baseUri,
    this.timeout = const Duration(seconds: 30),
  });

  final Uri baseUri;
  final Duration timeout;

  Future<Map<String, Object?>> estimateFee(Map<String, Object?> request) =>
      _prepare(request, includeSigningPayload: false);

  Future<Map<String, Object?>> prepareForSigning(
    Map<String, Object?> request,
  ) => _prepare(request, includeSigningPayload: true);

  Future<Map<String, Object?>> broadcastSignedTransaction({
    required String code,
    required String network,
    required Object signedTx,
    String? chainId,
    String? walletId,
    String? address,
    String? contractAddress,
    double? assetBalanceBefore,
    String? assetBalanceBeforeExact,
    String? requestId,
    String? receiveAsset,
    String? receiveBalanceBefore,
    Map<String, String>? crossChainMonitor,
  }) async {
    final traceId =
        requestId ?? 'broadcast-${DateTime.now().microsecondsSinceEpoch}';
    final started = Stopwatch()..start();
    final logContext = <String, Object?>{
      'requestId': traceId,
      'stage': 'http_broadcast',
      'code': code,
      'network': network,
      'chainId': chainId,
    };
    final parameters = <String, String>{
      'requestId': traceId,
      'code': code,
      'network': network,
      'signedTx': jsonEncode(signedTx),
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      if (receiveAsset != null && receiveAsset.trim().isNotEmpty)
        'receiveAsset': receiveAsset,
      'receiveBalanceBefore': ?receiveBalanceBefore,
      if (crossChainMonitor != null)
        'crossChainMonitor': jsonEncode(crossChainMonitor),
      if (chainId != null && chainId.trim().isNotEmpty) 'chainId': chainId,
      if (walletId != null && walletId.trim().isNotEmpty) 'walletId': walletId,
      if (address != null && address.trim().isNotEmpty) 'address': address,
      if (contractAddress != null && contractAddress.trim().isNotEmpty)
        'contractAddress': contractAddress,
      if (assetBalanceBeforeExact != null || assetBalanceBefore != null)
        'assetBalanceBefore':
            assetBalanceBeforeExact ?? assetBalanceBefore.toString(),
    };
    final uri = baseUri.replace(
      path:
          '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-chain-gateway/broadcast/submit',
      query: null,
      fragment: null,
    );
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'UTF-8',
      );
      request.headers.set('Token', walletServerToken(parameters));
      request.write(
        parameters.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(timeout);
      AppLogger.info(
        'Broadcast HTTP response',
        context: {...logContext, 'httpStatus': response.statusCode},
      );
      final responseText = await utf8.decoder
          .bind(response)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw WalletServerBuildException(
          'HTTP ${response.statusCode}: $responseText',
        );
      }
      final decoded = jsonDecode(responseText);
      if (decoded is! Map) {
        throw const WalletServerBuildException('Invalid response envelope.');
      }
      final responseCode = int.tryParse(decoded['code'].toString());
      AppLogger.info(
        'Broadcast server response',
        context: {
          ...logContext,
          'responseCode': responseCode,
          'elapsedMs': started.elapsedMilliseconds,
        },
      );
      if (responseCode != HttpStatus.ok && responseCode != 0) {
        throw WalletServerBuildException(
          (decoded['msg'] ?? decoded['message'] ?? decoded['err'])
                  ?.toString() ??
              'Server returned code ${decoded['code']}.',
        );
      }
      final data = decoded['data'];
      if (data is! Map) {
        throw const WalletServerBuildException('Invalid broadcast response.');
      }
      return data.map(
        (key, value) => MapEntry(key.toString(), value as Object?),
      );
    } on TimeoutException catch (error, stackTrace) {
      AppLogger.error(
        'Broadcast HTTP timed out',
        error: error,
        stackTrace: stackTrace,
        context: {...logContext, 'elapsedMs': started.elapsedMilliseconds},
      );
      throw WalletServerBuildException(
        'Transaction broadcast timed out [$traceId].',
      );
    } catch (error, stackTrace) {
      AppLogger.error(
        'Broadcast HTTP failed',
        error: error,
        stackTrace: stackTrace,
        context: {...logContext, 'elapsedMs': started.elapsedMilliseconds},
      );
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _prepare(
    Map<String, Object?> request, {
    required bool includeSigningPayload,
  }) async {
    final parameters = walletServerBuildParameters(
      request,
      includeSigningPayload: includeSigningPayload,
    )..['timestamp'] = DateTime.now().millisecondsSinceEpoch.toString();
    final uri = baseUri.replace(
      path:
          '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-chain-gateway/build/prepare',
      query: null,
      fragment: null,
    );
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final httpRequest = await client.postUrl(uri).timeout(timeout);
      httpRequest.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'UTF-8',
      );
      httpRequest.headers.set('Token', walletServerToken(parameters));
      httpRequest.write(
        parameters.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await httpRequest.close().timeout(timeout);
      final responseText = await utf8.decoder
          .bind(response)
          .join()
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw WalletServerBuildException(
          'HTTP ${response.statusCode}: $responseText',
        );
      }
      final decoded = jsonDecode(responseText);
      if (decoded is! Map) {
        throw const WalletServerBuildException('Invalid response envelope.');
      }
      final code = decoded['code'];
      final responseCode = int.tryParse(code.toString());
      if (responseCode != HttpStatus.ok && responseCode != 0) {
        throw WalletServerBuildException(
          (decoded['msg'] ?? decoded['message'] ?? decoded['err'])
                  ?.toString() ??
              'Server returned code $code.',
        );
      }
      final data = decoded['data'];
      if (data is! Map) {
        throw const WalletServerBuildException('Invalid build response.');
      }
      return data.map(
        (key, value) => MapEntry(key.toString(), value as Object?),
      );
    } on TimeoutException {
      throw const WalletServerBuildException(
        'Transaction preparation timed out.',
      );
    } finally {
      client.close(force: true);
    }
  }
}

Map<String, String> walletServerBuildParameters(
  Map<String, Object?> request, {
  bool includeSigningPayload = false,
}) {
  final parameters = <String, String>{
    'assetType': _hasValue(request['contractAddress']) ? 'token' : 'native',
    'code': _jsString(request['code']),
    'network': _jsString(request['network']),
    'senderAddr': _jsString(request['senderAddr']),
    'receiverAddr': _jsString(request['receiverAddr']),
    'amount': _jsString(request['amount']),
    'includeSigningPayload': includeSigningPayload.toString(),
  };
  for (final field in const [
    'contractAddress',
    'feePerB',
    'isMax',
    'maxReserveAmount',
    'publicKey',
    'seqno',
    'timeout',
    'chainId',
    'rpcUrl',
  ]) {
    final value = request[field];
    if (_hasValue(value)) parameters[field] = _jsString(value);
  }
  if (parameters['assetType'] == 'native') {
    parameters.remove('contractAddress');
  }
  return parameters;
}

String walletServerToken(Map<String, String> parameters) {
  final keys = parameters.keys.toList()..sort();
  final input =
      '${keys.map((key) => parameters[key]).join()}9\$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
  return sha1.convert(utf8.encode(base64Encode(utf8.encode(input)))).toString();
}

bool _hasValue(Object? value) =>
    value != null && (value is! String || value.trim().isNotEmpty);

String _jsString(Object? value) {
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}
