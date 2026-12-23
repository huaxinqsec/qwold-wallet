import 'dart:async';
import 'dart:convert';
import 'dart:io';

class EvmRpcException implements Exception {
  const EvmRpcException(this.message);

  final String message;

  @override
  String toString() => 'EvmRpcException($message)';
}

class EvmRpcClient {
  const EvmRpcClient({this.timeout = const Duration(seconds: 30)});

  final Duration timeout;

  Future<String> sendRawTransaction(Uri rpcUri, String rawTransaction) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.postUrl(rpcUri).timeout(timeout);
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': 'eth_sendRawTransaction',
          'params': [rawTransaction],
          'id': 1,
        }),
      );
      final response = await request.close().timeout(timeout);
      final responseText = await utf8.decoder
          .bind(response)
          .join()
          .timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EvmRpcException('HTTP ${response.statusCode}: $responseText');
      }
      final decoded = jsonDecode(responseText);
      if (decoded is! Map) {
        throw const EvmRpcException('Invalid JSON-RPC response.');
      }
      final error = decoded['error'];
      if (error != null) {
        final message = error is Map
            ? error['message']?.toString() ?? error.toString()
            : error.toString();
        throw EvmRpcException(message);
      }
      final txid = decoded['result']?.toString() ?? '';
      if (!RegExp(r'^0x[0-9a-fA-F]{64}$').hasMatch(txid)) {
        throw const EvmRpcException('JSON-RPC returned no transaction hash.');
      }
      return txid;
    } on TimeoutException {
      throw const EvmRpcException('EVM RPC request timed out.');
    } finally {
      client.close(force: true);
    }
  }
}

Uri flowEvmRpcUri(String network) => Uri.parse(
  network.trim().toLowerCase() == 'mainnet'
      ? 'https://mainnet.evm.nodes.onflow.org'
      : 'https://testnet.evm.nodes.onflow.org',
);
