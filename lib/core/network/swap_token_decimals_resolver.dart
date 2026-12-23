import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class SwapTokenDecimalsResolver {
  SwapTokenDecimalsResolver({HttpClient? httpClient})
    : _httpClient = httpClient ?? HttpClient();

  final HttpClient _httpClient;
  final Map<String, Future<int>> _pending = {};

  void dispose() {
    _httpClient.close(force: true);
    _pending.clear();
  }

  Future<int> resolve({
    required String chainType,
    required String rpcUrl,
    required String tokenAddress,
    String ownerAddress = '',
  }) {
    final normalizedRpc = rpcUrl.trim();
    final normalizedAddress = tokenAddress.trim();
    if (normalizedRpc.isEmpty || normalizedAddress.isEmpty) {
      return Future.error(
        const FormatException('RPC URL or token address is missing.'),
      );
    }
    final key =
        '${chainType.toLowerCase()}:$normalizedRpc:${normalizedAddress.toLowerCase()}';
    return _pending.putIfAbsent(key, () {
      final request = switch (chainType.toUpperCase()) {
        'EVM' => _resolveEvm(normalizedRpc, normalizedAddress),
        'TRON' => _resolveTron(
          normalizedRpc,
          normalizedAddress,
          ownerAddress.trim(),
        ),
        'SOL' || 'SOLANA' => _resolveSolana(normalizedRpc, normalizedAddress),
        _ => Future<int>.error(
          FormatException('Unsupported RPC chain: $chainType'),
        ),
      };
      return request
          .then((decimals) {
            if (decimals < 0 || decimals > 36) {
              throw const FormatException('Token decimals are out of range.');
            }
            return decimals;
          })
          .catchError((Object error) {
            _pending.remove(key);
            throw error;
          });
    });
  }

  Future<int> _resolveEvm(String rpcUrl, String address) async {
    if (!RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(address)) {
      throw const FormatException('Invalid EVM token address.');
    }
    final response = await _rpc(rpcUrl, 'eth_call', [
      {'to': address, 'data': '0x313ce567'},
      'latest',
    ]);
    final value = _hexInt(response);
    if (value > 36) throw const FormatException('Invalid EVM token decimals.');
    return value;
  }

  Future<int> _resolveTron(
    String rpcUrl,
    String address,
    String ownerAddress,
  ) async {
    if (!_isValidTronBase58Check(address) ||
        !_isValidTronBase58Check(ownerAddress)) {
      throw const FormatException('Invalid Tron contract or owner address.');
    }
    final endpoint = Uri.parse(rpcUrl)
        .resolve('wallet/triggerconstantcontract');
    final rawResponse = await _post(endpoint, {
      'contract_address': address,
      'owner_address': ownerAddress,
      'function_selector': 'decimals()',
      'visible': true,
    });
    if (rawResponse is! Map) {
      throw const FormatException('Invalid Tron RPC response.');
    }
    final response = Map<String, Object?>.from(rawResponse);
    final result = response['result'];
    if (result is Map && result['result'] == false) {
      throw const FormatException('Tron RPC rejected decimals() call.');
    }
    final values = response['constant_result'];
    if (values is! List || values.isEmpty) {
      throw const FormatException('Tron RPC returned no decimals value.');
    }
    return _hexInt(values.first);
  }

  Future<int> _resolveSolana(String rpcUrl, String address) async {
    final response = await _rpc(rpcUrl, 'getAccountInfo', [
      address,
      {'encoding': 'base64', 'commitment': 'confirmed'},
    ]);
    if (response is! Map) {
      throw const FormatException('Solana RPC returned invalid mint data.');
    }
    final result = response['value'];
    if (result is! Map || result['data'] is! List) {
      throw const FormatException('Solana RPC returned invalid mint data.');
    }
    final encodedData = (result['data'] as List).first;
    if (encodedData is! String) {
      throw const FormatException('Solana RPC returned invalid mint data.');
    }
    final bytes = base64Decode(encodedData);
    if (bytes.length < 45) {
      throw const FormatException('Solana account is not a valid SPL mint.');
    }
    return bytes[44];
  }

  Future<Object?> _rpc(
    String rpcUrl,
    String method,
    List<Object?> params,
  ) async {
    final response = await _post(Uri.parse(rpcUrl), {
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': params,
    });
    if (response is! Map) {
      throw const FormatException('Invalid token metadata RPC response.');
    }
    if (response['error'] != null) {
      throw FormatException('Token metadata RPC error: ${response['error']}');
    }
    return response['result'];
  }

  Future<Object?> _post(Uri uri, Map<String, Object?> body) async {
    final request = await _httpClient
        .postUrl(uri)
        .timeout(const Duration(seconds: 12));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    final response = await request.close().timeout(const Duration(seconds: 12));
    final decoded = jsonDecode(await response.transform(utf8.decoder).join());
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Token metadata RPC returned ${response.statusCode}');
    }
    if (decoded is! Map) {
      throw const FormatException('Invalid token metadata RPC response.');
    }
    return decoded;
  }

  int _hexInt(Object? value) {
    final text = value?.toString() ?? '';
    final normalized = text.startsWith('0x') ? text.substring(2) : text;
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) {
      throw const FormatException('RPC returned invalid token decimals.');
    }
    return parsed;
  }

  bool _isValidTronBase58Check(String value) {
    const alphabet =
        '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
    var number = BigInt.zero;
    for (final character in value.split('')) {
      final digit = alphabet.indexOf(character);
      if (digit < 0) return false;
      number = number * BigInt.from(58) + BigInt.from(digit);
    }
    final payload = <int>[];
    while (number > BigInt.zero) {
      payload.insert(0, (number & BigInt.from(255)).toInt());
      number >>= 8;
    }
    for (final character in value.split('')) {
      if (character != '1') break;
      payload.insert(0, 0);
    }
    if (payload.length != 25 || payload.first != 0x41) return false;
    final body = payload.sublist(0, 21);
    final checksum = payload.sublist(21);
    final firstHash = sha256.convert(body).bytes;
    final expected = sha256.convert(firstHash).bytes.sublist(0, 4);
    for (var index = 0; index < 4; index++) {
      if (checksum[index] != expected[index]) return false;
    }
    return true;
  }
}
