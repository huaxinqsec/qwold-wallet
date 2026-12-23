import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('broadcast rejection prints server cause and the signed request correlation', () async {
    final lines = <String>[];
    final previous = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      lines.add(message ?? '');
    };
    addTearDown(() => debugPrint = previous);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final handling = server.first.then((request) async {
      final parameters = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      expect(parameters['requestId'], 'swap-http-test');
      expect(jsonDecode(parameters['crossChainMonitor']!), {
        'destinationChainId': '501',
        'destinationAddress': 'SolOwner',
      });
      expect(
        parameters['receiveAsset'],
        '0xdac17f958d2ee523a2206206994597c13d831ec7',
      );
      expect(request.headers.value('Token'), walletServerToken(parameters));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 602,
          'msg': 'CHAIN_NOT_CONFIGURED [swap-http-test]',
        }),
      );
      await request.response.close();
    });
    final client = WalletServerBuildClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    );
    await expectLater(
      client.broadcastSignedTransaction(
        code: 'EVM',
        network: 'mainnet',
        signedTx: '0x${'ab' * 100}',
        chainId: '1',
        requestId: 'swap-http-test',
        crossChainMonitor: const {
          'destinationChainId': '501',
          'destinationAddress': 'SolOwner',
        },
        receiveAsset: '0xdac17f958d2ee523a2206206994597c13d831ec7',
      ),
      throwsA(isA<WalletServerBuildException>()),
    );
    await handling;
    expect(lines.join(), contains('CHAIN_NOT_CONFIGURED'));
    expect(lines.join(), contains('swap-http-test'));
    expect(lines.join(), contains('http_broadcast'));
    expect(lines.join(), isNot(contains('ab' * 100)));
  });

  test('matches the SDK build parameters and token', () {
    final parameters = walletServerBuildParameters(const {
      'code': 'tron',
      'network': 'mainnet',
      'senderAddr': 'sender',
      'receiverAddr': 'receiver',
      'amount': 0.1,
      'feePerB': 0.0,
      'rpcUrl': null,
    });

    expect(parameters, {
      'assetType': 'native',
      'code': 'tron',
      'network': 'mainnet',
      'senderAddr': 'sender',
      'receiverAddr': 'receiver',
      'amount': '0.1',
      'includeSigningPayload': 'false',
      'feePerB': '0',
    });
    expect(
      walletServerToken(parameters),
      'de448a15cce6e4201d4e7cc5c690412103e92ec4',
    );
  });

  test('requests signing payload when preparing a transaction', () {
    final parameters = walletServerBuildParameters(const {
      'code': 'ethereum',
      'network': 'mainnet',
      'senderAddr': 'sender',
      'receiverAddr': 'receiver',
      'amount': 1,
      'publicKey': 'public-key',
    }, includeSigningPayload: true);

    expect(parameters['includeSigningPayload'], 'true');
    expect(parameters['publicKey'], 'public-key');
  });

  test('preserves the EVM provider fields for token transfers', () {
    final parameters = walletServerBuildParameters(const {
      'code': 'EVM',
      'network': 'mainnet',
      'senderAddr': '0xaBcE9867B8e0B128563779d174C8249183c8E937',
      'receiverAddr': '0x0000000000000000000000000000000000000002',
      'amount': '1.25',
      'contractAddress': '0xA0b86991c6218b36c1d19d4a2e9eb0ce3606eb48',
      'chainId': '1',
      'rpcUrl': 'https://rpc.example',
    }, includeSigningPayload: true);

    expect(parameters, containsPair('assetType', 'token'));
    expect(parameters, containsPair('code', 'EVM'));
    expect(parameters, containsPair('chainId', '1'));
    expect(parameters, containsPair('rpcUrl', 'https://rpc.example'));
    expect(
      parameters,
      containsPair(
        'contractAddress',
        '0xA0b86991c6218b36c1d19d4a2e9eb0ce3606eb48',
      ),
    );
  });

  test('builds native ETH as EVM without a token contract', () {
    final parameters = walletServerBuildParameters(const {
      'code': 'EVM',
      'network': 'testnet',
      'senderAddr': '0xaBcE9867B8e0B128563779d174C8249183c8E937',
      'receiverAddr': '0x0000000000000000000000000000000000000002',
      'amount': '0.1',
      'chainId': '11155111',
      'rpcUrl': 'https://rpc.example',
      'contractAddress': '',
    });

    expect(parameters['assetType'], 'native');
    expect(parameters['code'], 'EVM');
    expect(parameters['chainId'], '11155111');
    expect(parameters['rpcUrl'], 'https://rpc.example');
    expect(parameters.containsKey('contractAddress'), isFalse);
  });

  test('reads a fee estimate directly from the wallet server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestFuture = server.first.then((request) async {
      expect(request.uri.path, '/nova-chain-gateway/build/prepare');
      expect(request.headers.value('Token'), isNotEmpty);
      final body = await utf8.decoder.bind(request).join();
      expect(body, contains('code=tron'));
      expect(body, contains('includeSigningPayload=false'));
      expect(body, contains('timestamp='));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {'transactionFee': 1.1},
        }),
      );
      await request.response.close();
    });
    final client = WalletServerBuildClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    );

    final response = await client.estimateFee(const {
      'code': 'tron',
      'network': 'mainnet',
      'senderAddr': 'sender',
      'receiverAddr': 'receiver',
      'amount': 0.1,
      'feePerB': 0.0,
    });

    expect(response['transactionFee'], 1.1);
    await requestFuture;
  });

  test('reads signing payload directly from the wallet server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestFuture = server.first.then((request) async {
      final body = await utf8.decoder.bind(request).join();
      expect(body, contains('code=ethereum'));
      expect(body, contains('includeSigningPayload=true'));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': '200',
          'data': {'rawTx': 'raw-transaction', 'messageHex': 'deadbeef'},
        }),
      );
      await request.response.close();
    });
    final client = WalletServerBuildClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    );

    final response = await client.prepareForSigning(const {
      'code': 'ethereum',
      'network': 'mainnet',
      'senderAddr': 'sender',
      'receiverAddr': 'receiver',
      'amount': 1,
    });

    expect(response['rawTx'], 'raw-transaction');
    expect(response['messageHex'], 'deadbeef');
    await requestFuture;
  });

  test('broadcasts an assembled signed transaction directly', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestFuture = server.first.then((request) async {
      expect(request.uri.path, '/nova-chain-gateway/broadcast/submit');
      expect(request.headers.value('Token'), isNotEmpty);
      final body = await utf8.decoder.bind(request).join();
      expect(body, contains('code=ethereum'));
      expect(body, contains('network=testnet'));
      expect(body, contains('signedTx='));
      expect(body, contains('chainId=8453'));
      expect(body, contains('timestamp='));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {'success': true, 'txid': '0x1234'},
        }),
      );
      await request.response.close();
    });
    final client = WalletServerBuildClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    );

    final response = await client.broadcastSignedTransaction(
      code: 'ethereum',
      network: 'testnet',
      signedTx: const {'signedTx': '0xdeadbeef'},
      chainId: '8453',
    );

    expect(response['txid'], '0x1234');
    await requestFuture;
  });
}
