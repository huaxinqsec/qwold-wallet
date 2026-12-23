import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/features/earn/data/earn_withdraw_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('withdraw intent is signed and posted without local construction; errors stay explicit', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final params = Uri.splitQueryString(body);
      expect(request.uri.path, '/nova-earn/aave/withdraw');
      expect(request.method, 'POST');
      expect(request.headers.value('Token'), walletServerToken(params));
      expect(params['chainId'], '56');
      expect(params['amount'], '7.371438');
      expect(params['withdrawAll'], 'true');
      expect(params['marketAddress'], 'pool');
      expect(params['contractAddress'], 'token');
      requests++;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode(
          requests == 1
              ? {
                  'code': 200,
                  'data': {'action': 'withdraw'},
                }
              : {'code': 500, 'msg': 'RPC unavailable'},
        ),
      );
      await request.response.close();
    });
    final client = EarnWithdrawClient(
      Uri.parse('http://127.0.0.1:${server.port}'),
    );
    const intent = {
      'operation': 'prepare',
      'chainId': '56',
      'marketAddress': 'pool',
      'contractAddress': 'token',
      'senderAddr': 'owner',
      'amount': '7.371438',
      'decimals': 18,
      'withdrawAll': true,
    };
    expect((await client.request(intent))['action'], 'withdraw');
    await expectLater(
      client.request(intent),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'RPC unavailable',
        ),
      ),
    );
  });
}
