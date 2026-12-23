import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/address_risk_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('testnet skips networking entirely', () async {
    final result = await AddressRiskClient(
      baseUri: Uri.parse('invalid://host'),
    ).check(network: 'testnet', code: 'EVM', chainId: '1', address: 'address');
    expect(result['status'], 'skipped');
  });

  test(
    'returns risk result and tolerates invalid, rejected and offline server',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var scenario = 0;
      server.listen((request) async {
        expect(request.uri.path, '/api/nova-chain-gateway/address-risk/check');
        final form = Uri.splitQueryString(
          await utf8.decoder.bind(request).join(),
        );
        expect(form['address'], 'address+with/special');
        expect(request.headers.value('Token'), isNotEmpty);
        if (scenario == 2) request.response.statusCode = 500;
        request.response.write(
          scenario == 1
              ? 'invalid'
              : jsonEncode({
                  'code': 200,
                  'data': {
                    'status': 'checked',
                    'risks': ['phishing_activities'],
                  },
                }),
        );
        await request.response.close();
      });
      final client = AddressRiskClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}/api'),
      );
      Future<Map<String, Object?>> check() => client.check(
        network: 'mainnet',
        code: 'EVM',
        chainId: '1',
        address: 'address+with/special',
      );
      try {
        expect((await check())['risks'], ['phishing_activities']);
        scenario = 1;
        expect((await check())['status'], 'unavailable');
        scenario = 2;
        expect((await check())['status'], 'unavailable');
      } finally {
        await server.close(force: true);
      }
      expect((await check())['status'], 'unavailable');
    },
  );
}
