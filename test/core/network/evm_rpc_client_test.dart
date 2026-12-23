import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/evm_rpc_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Flow RPC endpoints follow the selected network', () {
    expect(flowEvmRpcUri('mainnet').host, 'mainnet.evm.nodes.onflow.org');
    expect(flowEvmRpcUri('testnet').host, 'testnet.evm.nodes.onflow.org');
  });

  test(
    'returns immediately from eth_sendRawTransaction hash response',
    () async {
      final expectedTxid = '0x${List.filled(32, 'ab').join()}';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestFuture = server.first.then((request) async {
        final payload =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(payload['method'], 'eth_sendRawTransaction');
        expect(payload['params'], ['0xdeadbeef']);
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': expectedTxid}),
        );
        await request.response.close();
      });

      final txid = await const EvmRpcClient().sendRawTransaction(
        Uri.parse('http://127.0.0.1:${server.port}'),
        '0xdeadbeef',
      );

      expect(txid, expectedTxid);
      await requestFuture;
    },
  );
}
