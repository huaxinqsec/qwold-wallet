import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/features/earn/data/solana_staking_client.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '11111111111111111111111111111111';
void main() {
  test('HTTP client signs the correct endpoint and preserves the devnet request without secrets', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final served = server.first.then((request) async {
      expect(request.uri.path, '/api/nova-earn/solana/staking');
      final params = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      expect(params['network'], 'testnet');
      expect(params['senderAddr'], owner);
      expect(request.headers.value('Token'), walletServerToken(params));
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {'status': 'pending'},
        }),
      );
      await request.response.close();
    });
    final client = SolanaStakingClient(
      Uri.parse('http://127.0.0.1:${server.port}/api'),
    );
    expect(
      await client.request({
        'operation': 'status',
        'senderAddr': owner,
        'network': 'testnet',
      }),
      {'status': 'pending'},
    );
    await served;
  });
}
