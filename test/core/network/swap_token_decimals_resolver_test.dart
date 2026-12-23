import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/swap_token_decimals_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads ERC-20 decimals with eth_call', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      final request = await server.first;
      final body = jsonDecode(
        await request.cast<List<int>>().transform(utf8.decoder).join(),
      );
      expect(body['method'], 'eth_call');
      expect(body['params'][0]['data'], '0x313ce567');
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'jsonrpc': '2.0', 'result': '0x6'}));
      await request.response.close();
    }());

    final decimals = await SwapTokenDecimalsResolver().resolve(
      chainType: 'EVM',
      rpcUrl: 'http://127.0.0.1:${server.port}',
      tokenAddress: '0x0000000000000000000000000000000000000001',
    );

    expect(decimals, 6);
  });

  test('reads TRC-20 decimals with triggerconstantcontract', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      final request = await server.first;
      final body = jsonDecode(
        await request.cast<List<int>>().transform(utf8.decoder).join(),
      );
      expect(request.uri.path, '/wallet/triggerconstantcontract');
      expect(body['contract_address'], 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t');
      expect(body['owner_address'], 'TJRabPrwbZy45sbavfcjinPJC18kjpRTv8');
      expect(body['function_selector'], 'decimals()');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'result': {'result': true},
          'constant_result': ['06'],
        }),
      );
      await request.response.close();
    }());

    final decimals = await SwapTokenDecimalsResolver().resolve(
      chainType: 'TRON',
      rpcUrl: 'http://127.0.0.1:${server.port}/',
      tokenAddress: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
      ownerAddress: 'TJRabPrwbZy45sbavfcjinPJC18kjpRTv8',
    );

    expect(decimals, 6);
  });

  test('reads SPL mint decimals from the mint account layout', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final mintData = List<int>.filled(82, 0)..[44] = 9;
    unawaited(() async {
      final request = await server.first;
      final body = jsonDecode(
        await request.cast<List<int>>().transform(utf8.decoder).join(),
      );
      expect(body['method'], 'getAccountInfo');
      expect(body['params'][1]['encoding'], 'base64');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'result': {
            'value': {
              'data': [base64Encode(mintData), 'base64'],
            },
          },
        }),
      );
      await request.response.close();
    }());

    final decimals = await SwapTokenDecimalsResolver().resolve(
      chainType: 'SOLANA',
      rpcUrl: 'http://127.0.0.1:${server.port}',
      tokenAddress: 'So11111111111111111111111111111111111111112',
    );

    expect(decimals, 9);
  });
}
