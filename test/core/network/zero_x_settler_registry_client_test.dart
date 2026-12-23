import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/network/zero_x_settler_registry_client.dart';
import 'package:flutter_test/flutter_test.dart';

const settler = '0x1111111111111111111111111111111111111111';
const other = '0x2222222222222222222222222222222222222222';
const zero = '0x0000000000000000000000000000000000000000';

void main() {
  late HttpServer server;
  late ZeroXSettlerRegistryClient client;
  late List<Map<String, dynamic>> calls;
  late String current;
  late String previous;
  late bool paused;
  late bool stall;
  late String chain;
  late bool malformed;
  late bool wrongId;

  setUp(() async {
    calls = [];
    current = settler;
    previous = other;
    paused = false;
    stall = false;
    malformed = false;
    wrongId = false;
    chain = '0x1';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = ZeroXSettlerRegistryClient(
      rpcUris: {1: 'http://127.0.0.1:${server.port}'},
      timeout: const Duration(seconds: 2),
    );
    server.listen((request) async {
      final body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      calls.add(body);
      final method = body['method'];
      final currentCall =
          method == 'eth_call' &&
          (body['params'][0]['data'] as String).startsWith('0x6352211e');
      if (stall && method == 'eth_call') return;
      final Object result = switch (method) {
        'eth_chainId' => chain,
        'eth_blockNumber' => '0x1234',
        _ =>
          malformed
              ? '0x01'
              : '0x${(currentCall ? current : previous).substring(2).padLeft(64, '0')}',
      };
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': wrongId ? 'different' : body['id'],
          if (paused && currentCall)
            'error': {'code': -32000, 'message': 'reverted'}
          else
            'result': result,
        }),
      );
      await request.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<Map<String, Object?>> verify([Map<String, Object?>? transaction]) =>
      client.verify(
        chainId: 1,
        transaction: transaction ?? {'to': settler, 'data': '0x'},
      );
  Matcher code(String expected) => throwsA(
    isA<ZeroXSettlerRegistryException>().having(
      (e) => e.code,
      'code',
      expected,
    ),
  );

  test(
    'verifies current deployment via native HTTP without requesting previous',
    () async {
      final proof = await verify();
      expect(proof, {
        'chainId': '1',
        'blockNumber': '0x1234',
        'current': settler,
        'previous': null,
      });
      expect(calls.where((c) => c['method'] == 'eth_call'), hasLength(1));
    },
  );
  test('validates AllowanceHolder target and reads previous at the same block', () async {
    current = other;
    previous = settler;
    final data =
        '0x2213bc0b${other.substring(2).padLeft(64, '0')}${'0'.padLeft(64, '0')}${'1000'.padLeft(64, '0')}${settler.substring(2).padLeft(64, '0')}${'a0'.padLeft(64, '0')}';
    final proof = await verify({
      'to': '0x0000000000001ff3684f28c67538d4d072c22734',
      'data': data,
    });
    expect(proof['previous'], settler);
    final reads = calls.where((c) => c['method'] == 'eth_call').toList();
    expect(reads, hasLength(2));
    for (final read in reads) {
      expect(read['params'][0]['to'], ZeroXSettlerRegistryClient.registry);
      expect(read['params'][1], '0x1234');
    }
    expect(reads.last['params'][0]['data'], startsWith('0xe2603dc2'));
  });
  test('rejects a retired deployment', () async {
    current = other;
    previous = zero;
    await expectLater(verify(), code('SETTLER_MISMATCH'));
  });
  test('paused registry cannot be bypassed with previous deployment', () async {
    paused = true;
    previous = settler;
    await expectLater(verify(), code('REGISTRY_RESPONSE'));
    expect(calls.where((c) => c['method'] == 'eth_call'), hasLength(1));
  });
  test('rejects zero current owner', () async {
    current = zero;
    previous = settler;
    await expectLater(verify(), code('REGISTRY_PAUSED'));
  });
  test('rejects a different RPC chain before contract reads', () async {
    chain = '0x38';
    await expectLater(verify(), code('REGISTRY_CHAIN_MISMATCH'));
    expect(calls.where((c) => c['method'] == 'eth_call'), isEmpty);
  });
  test('rejects malformed address result and mismatched response ID', () async {
    malformed = true;
    await expectLater(verify(), code('REGISTRY_RESPONSE'));
    malformed = false;
    wrongId = true;
    await expectLater(verify(), code('REGISTRY_RESPONSE'));
  });
  test('closes stalled HTTP reads at the overall deadline', () async {
    stall = true;
    client = ZeroXSettlerRegistryClient(
      rpcUris: {1: 'http://127.0.0.1:${server.port}'},
      timeout: const Duration(milliseconds: 100),
    );
    await expectLater(verify(), code('REGISTRY_TIMEOUT'));
  });
  test('rejects malformed wrapper without making network requests', () async {
    await expectLater(
      verify({
        'to': '0x0000000000001ff3684f28c67538d4d072c22734',
        'data': '0x',
      }),
      code('INVALID_SETTLER_TARGET'),
    );
    expect(calls, isEmpty);
  });
}
