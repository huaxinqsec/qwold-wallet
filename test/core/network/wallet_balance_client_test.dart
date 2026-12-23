import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wallet summary contract accepts server chainCode without RPC chainId and signs all query parameters', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final serving = server.first.then((request) async {
      expect(request.uri.path, '/api/nova-wallet-assets/balances/summary');
      final params = request.uri.queryParameters;
      expect(params['walletId'], 'wallet');
      expect(params['network'], 'mainnet');
      expect(params['chainCode'], 'EVM:56');
      final keys = params.keys.toList()..sort();
      const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
      final expected = sha1
          .convert(
            utf8.encode(
              base64Encode(
                utf8.encode(keys.map((k) => params[k]!).join() + authKey),
              ),
            ),
          )
          .toString();
      expect(request.headers.value('token'), expected);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {
            'balances': [
              {
                'chainCode': 'BSC',
                'network': 'mainnet',
                'address': '0xowner',
                'assetType': 'TOKEN',
                'symbol': 'USDC',
                'balance': '1.25',
                'contractAddress': '0xtoken',
                'decimals': 18,
                'status': 'SUCCESS',
              },
            ],
          },
        }),
      );
      await request.response.close();
    });
    final client = WalletBalanceClient(
      Uri.parse('http://127.0.0.1:${server.port}/api'),
    );
    final result = await client.summary(
      walletId: 'wallet',
      network: WalletNetwork.mainnet,
      chainCode: 'EVM:56',
    );
    await serving;
    expect(result.single.chainCode, 'BSC');
    expect(result.single.chainId, isNull);
    expect(result.single.balance, '1.25');
  });
}
