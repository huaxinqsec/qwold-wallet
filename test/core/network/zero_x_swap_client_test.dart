import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MAX posts native intent and reads reduced sell amount', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.uri.path, '/nova-swap/0x/swap/maximum');
      final fields = Uri.splitQueryString(
        await utf8.decoder.bind(request).join(),
      );
      expect(fields['originChainId'], '56');
      expect(fields['destinationChainId'], '999999999991');
      expect(fields['sellAmount'], '1000000');
      expect(fields['originAddress'], 'sender');
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {'sellAmount': '985500'},
        }),
      );
      await request.response.close();
    });
    final result =
        await ZeroXSwapClient(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        ).maximumNativeSwap(
          originChainId: '56',
          destinationChainId: '999999999991',
          sellToken: 'native',
          buyToken: 'SOL',
          sellAmount: '1000000',
          originAddress: 'sender',
          destinationAddress: 'receiver',
        );
    expect(result['sellAmount'], '985500');
  });

  test(
    'approval status validates states and posts exact approval identity',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var status = 'pending';
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        expect(request.uri.path, endsWith('/approval/status'));
        final fields = Uri.splitQueryString(body);
        expect(fields['txid'], 'approval-hash');
        expect(fields['spender'], 'spender');
        expect(fields['amount'], '100');
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': {'status': status},
          }),
        );
        await request.response.close();
      });
      final client = ZeroXSwapClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );
      Future<String> query() => client.approvalStatus(
        chainId: 56,
        senderAddr: 'sender',
        token: 'token',
        spender: 'spender',
        amount: '100',
        txid: 'approval-hash',
      );
      for (final state in ['pending', 'confirmed', 'reverted']) {
        status = state;
        expect(await query(), state);
      }
      status = 'unknown';
      await expectLater(query(), throwsA(isA<ZeroXSwapException>()));
    },
  );

  for (final status in [200, 503]) {
    test(
      'logs and classifies unavailable Node service, HTTP $status',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final lines = <String>[];
        final originalPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message != null) lines.add(message);
        };
        addTearDown(() => debugPrint = originalPrint);
        server.listen((request) async {
          await request.drain<void>();
          request.response.statusCode = status;
          request.response.write(
            jsonEncode({
              'code': 500,
              'msg': '0x swap preparation failed: Node swap build API request failed',
            }),
          );
          await request.response.close();
        });
        final client = ZeroXSwapClient(
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        );
        await expectLater(
          client.prepareSwap(
            chainId: 1,
            sellToken: 'SHIB',
            buyToken: 'ETH',
            sellAmount: '1000',
            taker: 'wallet-address',
            provider: '0x',
          ),
          throwsA(
            isA<ZeroXSwapException>().having(
              (error) => error.code,
              'code',
              'SWAP_SERVICE_UNAVAILABLE',
            ),
          ),
        );
        expect(lines.join(' '), contains('Swap HTTP request failed'));
        expect(lines.join(' '), contains('SWAP_SERVICE_UNAVAILABLE'));
        expect(lines.join(' '), contains('swap/prepare'));
        expect(lines.join(' '), isNot(contains('wallet-address')));
      },
    );
  }
  test('preparation deadline includes a stalled response body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"code":200,"data":');
      await request.response.flush();
      // Keep the body open: a headers-only deadline would never finish.
    });
    final client = ZeroXSwapClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      preparationTimeout: const Duration(milliseconds: 150),
    );
    await expectLater(
      client.prepareSwap(
        provider: '0x',
        chainId: 1,
        sellToken: zeroXNativeTokenForTest,
        buyToken: '0x0000000000000000000000000000000000000001',
        sellAmount: '2000000000000000',
        taker: '0x0000000000000000000000000000000000000002',
      ),
      throwsA(
        isA<ZeroXSwapException>().having(
          (error) => error.code,
          'code',
          'SWAP_REQUEST_TIMEOUT',
        ),
      ),
    );
  });

  test(
    'posts a signed indicative price request to the wallet server',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final received = <String, String>{};
      server.listen((request) async {
        expect(request.method, 'POST');
        expect(request.uri.path, '/nova-swap/0x/price');
        final body = await utf8.decoder.bind(request).join();
        received.addAll(Uri.splitQueryString(body));
        expect(request.headers.value('Token'), walletServerToken(received));
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': {
              'buyAmount': '2500000',
              'sellAmount': '1000000000000000000',
              'liquidityAvailable': true,
            },
          }),
        );
        await request.response.close();
      });

      final client = ZeroXSwapClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );
      final price = await client.price(
        chainId: 1,
        sellToken: zeroXNativeTokenForTest,
        buyToken: '0x0000000000000000000000000000000000000001',
        sellAmount: '1000000000000000000',
        taker: '0x0000000000000000000000000000000000000002',
      );

      expect(received['chainId'], '1');
      expect(received['timestamp'], isNotEmpty);
      expect(price['buyAmount'], '2500000');
    },
  );

  test('posts the selected provider for same-chain swap preparation', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final received = <String, String>{};
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/nova-swap/0x/swap/prepare');
      final body = await utf8.decoder.bind(request).join();
      received.addAll(Uri.splitQueryString(body));
      expect(request.headers.value('Token'), walletServerToken(received));
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {'quote': <String, Object?>{}},
        }),
      );
      await request.response.close();
    });

    await ZeroXSwapClient(baseUri: Uri.parse('http://127.0.0.1:${server.port}'))
        .prepareSwap(
          chainId: 195,
          sellToken: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
          buyToken: 'TDyvndWuvX5xTBwHPYJi7J3Yq8pq8yh62h',
          sellAmount: '1000000',
          taker: 'TAUN6FwrnwwmaEqYcckffC7wYmbaS6cBiX',
          provider: 'okx',
        );

    expect(received['chainId'], '195');
    expect(received['provider'], 'okx');
    expect(received['timestamp'], isNotEmpty);
  });

  test('reads the current network crypto coin catalog', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/nova-swap/0x/tokens');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': [
            {
              'chainId': 1,
              'coinId': 10,
              'name': 'USD Coin',
              'symbol': 'USDC',
              'address': '0xA0b86991c6218b36c1d19d4a2e9eb0ce3606eb48',
              'decimals': 6,
              'nativeAsset': false,
            },
          ],
        }),
      );
      await request.response.close();
    });

    final tokens = await ZeroXSwapClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    ).tokens(chainId: 1);

    expect(tokens, hasLength(1));
    expect(tokens.single.symbol, 'USDC');
    expect(tokens.single.decimals, 6);
    expect(tokens.single.coinId, 10);
  });

  test(
    'keeps catalog assets with missing decimals for RPC resolution',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      unawaited(() async {
        final request = await server.first;
        expect(request.method, 'GET');
        expect(request.uri.path, '/nova-chain-registry/assets');
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': [
              {
                'chainId': 'TRON',
                'coinId': 1,
                'name': 'TRON',
                'symbol': 'TRX',
                'address': null,
                'decimals': null,
                'nativeAsset': true,
              },
              {
                'chainId': 'TRON',
                'coinId': 2,
                'name': 'Tether',
                'symbol': 'USDT',
                'address': 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
                'decimals': 6,
                'nativeAsset': false,
              },
            ],
          }),
        );
        await request.response.close();
      }());

      final tokens = await ZeroXSwapClient(
        baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      ).catalogTokens(chainId: 'TRON');

      expect(tokens, hasLength(2));
      expect(tokens.first.symbol, 'TRX');
      expect(tokens.first.decimals, -1);
      expect(tokens.last.symbol, 'USDT');
      expect(tokens.last.decimals, 6);
    },
  );

  test('reads cross-chain pairs from the wallet server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      final request = await server.first;
      expect(request.uri.path, '/nova-swap/0x/cross-chain/sources');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'data': {
            'enabledChainIds': [1, 56],
            'chains': [
              {
                'chainId': 784,
                'name': 'Sui',
                'walletChainCode': 'SUI',
                'executable': false,
              },
            ],
            'bridges': [
              {
                'name': 'relay',
                'chainPairs': [
                  {'originChainId': 1, 'destinationChainId': 56},
                ],
              },
            ],
          },
        }),
      );
      await request.response.close();
    }());

    final sources = await ZeroXSwapClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
    ).crossChainSources();

    expect(sources.enabledChainIds, {'1', '56', '784'});
    expect(sources.pairs, hasLength(1));
    expect(sources.pairs.single.originChainId, '1');
    expect(sources.pairs.single.destinationChainId, '56');
    expect(sources.chains.single.chainId, '784');
    expect(sources.chains.single.name, 'Sui');
    expect(sources.chains.single.walletChainCode, 'SUI');
    expect(sources.chains.single.executable, isFalse);
  });
}

const zeroXNativeTokenForTest = '0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE';
