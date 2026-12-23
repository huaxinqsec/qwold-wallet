import 'dart:convert';
import 'dart:io';

import 'package:qwold/features/earn/data/earn_positions_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_positions_test.dart' show snapshotJson;

void main() {
  test('client sends wallet scope and retains holdings on partial replies, without trusting error envelopes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var count = 0;
    server.listen((request) async {
      expect(request.uri.path, '/nova-earn/aave/positions');
      expect(request.uri.queryParameters['walletId'], 'wallet');
      expect(request.uri.queryParameters['network'], 'mainnet');
      expect(request.headers.value('Token'), isNotEmpty);
      count++;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode(
          count == 3
              ? {'code': 500, 'data': snapshotJson(empty: true)}
              : {
                  'code': 200,
                  'data': snapshotJson(empty: count == 2, failed: count == 2),
                },
        ),
      );
      await request.response.close();
    });
    final client = EarnPositionsClient(
      Uri.parse('http://127.0.0.1:${server.port}'),
    );
    expect((await client.load('wallet', 'mainnet')).positions.length, 1);
    expect((await client.load('wallet', 'mainnet')).positions.length, 1);
    await expectLater(
      client.load('wallet', 'mainnet'),
      throwsA(isA<HttpException>()),
    );
  });
  test(
    'concurrent balance notifications share the same server snapshot read',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var calls = 0;
      server.listen((request) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': {...snapshotJson(), 'refreshing': true},
          }),
        );
        await request.response.close();
      });
      final client = EarnPositionsClient(
        Uri.parse('http://127.0.0.1:${server.port}'),
      );
      final pending = List.generate(8, (_) => client.load('wallet', 'mainnet'));
      final results = await Future.wait(pending);
      expect(calls, 1);
      expect(results.every((s) => s.refreshing), isTrue);
      await client.load('wallet', 'mainnet');
      expect(calls, 2);
    },
  );
  test(
    'activity requests the backend Earn endpoint with wallet-scoped pagination',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(request.uri.path, '/nova-earn/aave/activity');
        expect(request.uri.queryParameters['walletId'], 'wallet');
        expect(request.uri.queryParameters['start'], '50');
        expect(request.headers.value('Token'), isNotEmpty);
        request.response.write(
          jsonEncode({
            'code': 200,
            'data': {
              'items': <Object?>[],
              'hasMore': false,
              'refreshing': true,
            },
          }),
        );
        await request.response.close();
      });
      final client = EarnPositionsClient(
        Uri.parse('http://127.0.0.1:${server.port}'),
      );
      expect(
        (await client.activity('wallet', 'mainnet', 50))['refreshing'],
        isTrue,
      );
    },
  );
}
