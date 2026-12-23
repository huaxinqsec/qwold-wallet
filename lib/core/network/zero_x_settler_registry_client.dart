import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ZeroXSettlerRegistryException implements Exception {
  const ZeroXSettlerRegistryException(this.code);
  final String code;

  @override
  String toString() => 'ZeroXSettlerRegistryException($code)';
}

/// Reads the official registry independently of the wallet server. Keep network
/// work out of the offscreen SDK WebView; the SDK receives only this locally
/// verified trust context, alongside the user's transaction intent.
class ZeroXSettlerRegistryClient {
  const ZeroXSettlerRegistryClient({
    this.timeout = const Duration(seconds: 10),
    this.rpcUris = const {
      1: 'https://eth.drpc.org',
      56: 'https://bsc-dataseed.bnbchain.org/',
    },
  });

  static const registry = '0x00000000000004533fe15556b1e086bb1a72ceae';
  static const _holder = '0x0000000000001ff3684f28c67538d4d072c22734';
  static const _zero = '0x0000000000000000000000000000000000000000';
  final Duration timeout;
  final Map<int, String> rpcUris;

  Future<Map<String, Object?>> verify({
    required int chainId,
    required Map<String, Object?> transaction,
  }) async {
    final rpc = rpcUris[chainId];
    if (rpc == null) {
      throw const ZeroXSettlerRegistryException('UNSUPPORTED_CHAIN');
    }
    final target = _target(transaction);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _verify(
        client,
        Uri.parse(rpc),
        chainId,
        target,
      ).timeout(timeout);
    } on TimeoutException {
      throw const ZeroXSettlerRegistryException('REGISTRY_TIMEOUT');
    } on SocketException {
      throw const ZeroXSettlerRegistryException('REGISTRY_NETWORK');
    } on HandshakeException {
      throw const ZeroXSettlerRegistryException('REGISTRY_NETWORK');
    } on HttpException {
      throw const ZeroXSettlerRegistryException('REGISTRY_NETWORK');
    } on FormatException {
      throw const ZeroXSettlerRegistryException('REGISTRY_RESPONSE');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _verify(
    HttpClient client,
    Uri uri,
    int chainId,
    String target,
  ) async {
    final values = await Future.wait([
      _rpc(client, uri, 'eth_chainId', []),
      _rpc(client, uri, 'eth_blockNumber', []),
    ]);
    if (_quantity(values[0]) != BigInt.from(chainId)) {
      throw const ZeroXSettlerRegistryException('REGISTRY_CHAIN_MISMATCH');
    }
    final block = values[1];
    _quantity(block);
    // ownerOf(2) must succeed before checking prev(2), including on a paused
    // deployment. Both reads refer to the same block.
    final current = _addressResult(
      await _rpc(client, uri, 'eth_call', [
        {'to': registry, 'data': '0x6352211e${'2'.padLeft(64, '0')}'},
        block,
      ]),
    );
    if (current == _zero) {
      throw const ZeroXSettlerRegistryException('REGISTRY_PAUSED');
    }
    String? previous;
    if (current != target) {
      previous = _addressResult(
        await _rpc(client, uri, 'eth_call', [
          {
            'to': registry,
            'data': '0x$_previousSelector${'2'.padLeft(64, '0')}',
          },
          block,
        ]),
      );
      if (previous != target) {
        throw const ZeroXSettlerRegistryException('SETTLER_MISMATCH');
      }
    }
    return {
      'chainId': chainId.toString(),
      'blockNumber': block,
      'current': current,
      'previous': previous,
    };
  }

  // prev(uint128), independently checked against the official registry ABI.
  static const _previousSelector = 'e2603dc2';

  Future<String> _rpc(
    HttpClient client,
    Uri uri,
    String method,
    List<Object?> params,
  ) async {
    final request = await client.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': method,
        'method': method,
        'params': params,
      }),
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw const ZeroXSettlerRegistryException('REGISTRY_HTTP');
    }
    final decoded = jsonDecode(await utf8.decoder.bind(response).join());
    if (decoded is! Map ||
        decoded['id'] != method ||
        decoded['error'] != null ||
        decoded['result'] is! String) {
      throw const ZeroXSettlerRegistryException('REGISTRY_RESPONSE');
    }
    return decoded['result'] as String;
  }

  String _target(Map<String, Object?> transaction) {
    final to = transaction['to']?.toString().toLowerCase() ?? '';
    if (!RegExp(r'^0x[0-9a-f]{40}$').hasMatch(to)) {
      throw const ZeroXSettlerRegistryException('INVALID_SETTLER_TARGET');
    }
    if (to != _holder) return to;
    final data = transaction['data']?.toString().toLowerCase() ?? '';
    if (!data.startsWith('0x2213bc0b') ||
        data.length < 10 + 5 * 64 ||
        !RegExp(r'^0x[0-9a-f]+$').hasMatch(data)) {
      throw const ZeroXSettlerRegistryException('INVALID_SETTLER_TARGET');
    }
    // exec(operator, token, amount, target, data); full calldata validation
    // still happens in the SDK before the signing digest is released.
    return '0x${data.substring(10 + 3 * 64 + 24, 10 + 4 * 64)}';
  }

  BigInt _quantity(String value) {
    if (!RegExp(r'^0x[0-9a-fA-F]+$').hasMatch(value)) {
      throw const ZeroXSettlerRegistryException('REGISTRY_RESPONSE');
    }
    return BigInt.parse(value.substring(2), radix: 16);
  }

  String _addressResult(String value) {
    if (!RegExp(r'^0x0{24}[0-9a-fA-F]{40}$').hasMatch(value)) {
      throw const ZeroXSettlerRegistryException('REGISTRY_RESPONSE');
    }
    return '0x${value.substring(26).toLowerCase()}';
  }
}
