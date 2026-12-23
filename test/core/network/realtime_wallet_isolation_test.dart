import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a socket only accepts its bound wallet/network and reconnects with a new context', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    final requests = <String>[];
    final subscriptions = <Map<String, dynamic>>[];
    final connections = StreamController<WebSocket>.broadcast();
    final events = <String>[];
    final completions = <String>[];
    final connected = server.listen((request) async {
      requests.add(
        '${request.uri.queryParameters['walletId']}:${request.uri.queryParameters['network']}',
      );
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((message) {
        final subscription =
            jsonDecode(message.toString()) as Map<String, dynamic>;
        subscriptions.add(subscription);
        socket.add(
          jsonEncode({
            'version': '1.0',
            'type': 'system.subscription.updated',
            'data': {
              'accepted': subscription['topics'],
              'rejected': <String>[],
            },
          }),
        );
      });
      connections.add(socket);
    });
    final client = RealtimeWebSocketClient(
      config: AppConfig(
        environment: AppEnvironment.development,
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        network: 'mainnet',
      ),
      walletContextProvider: () => null,
      onMarketQuotes: (_, _) {},
      onWalletBalances: (_, wallet, network, _, _) =>
          events.add('$wallet:$network'),
      onWalletRefreshCompleted: (wallet, network, job) =>
          completions.add('$wallet:$network:${job['status']}'),
    );
    addTearDown(() async {
      client.disconnect();
      for (final socket in sockets) {
        await socket.close();
      }
      await connected.cancel();
      await server.close(force: true);
      await connections.close();
    });
    Map<String, Object?> event(String wallet, String network) => {
      'version': '1.0',
      'type': 'wallet.balances.updated',
      'data': {'walletId': wallet, 'network': network, 'balances': <Object?>[]},
    };
    client.setWalletContext(
      const RealtimeWalletContext(
        walletId: 'A',
        network: 'mainnet',
        timestamp: '',
        token: '',
      ),
    );
    final first = connections.stream.first;
    client.connect();
    final a = await first.timeout(const Duration(seconds: 2));
    await client.waitForWalletSubscription();
    expect(subscriptions.single['balanceSnapshot'], isFalse);
    a.add(jsonEncode(event('B', 'mainnet')));
    a.add(jsonEncode(event('A', 'testnet')));
    a.add(jsonEncode(event('A', 'mainnet')));
    Map<String, Object?> completion(String wallet, String network) => {
      'version': '1.0',
      'type': 'wallet.balances.refresh.completed',
      'data': {
        'walletId': wallet,
        'network': network,
        'job': {'jobId': 'job-1', 'status': 'PARTIAL', 'completedAt': 123},
      },
    };
    a.add(jsonEncode(completion('B', 'mainnet')));
    a.add(jsonEncode(completion('A', 'testnet')));
    a.add(jsonEncode(completion('A', 'mainnet')));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(events, ['A:mainnet']);
    expect(completions, ['A:mainnet:PARTIAL']);
    final next = connections.stream.first;
    client.setWalletContext(
      const RealtimeWalletContext(
        walletId: 'B',
        network: 'testnet',
        timestamp: '',
        token: '',
      ),
    );
    final b = await next.timeout(const Duration(seconds: 2));
    await client.waitForWalletSubscription();
    expect(subscriptions.last['balanceSnapshot'], isFalse);
    b.add(jsonEncode(event('A', 'mainnet')));
    b.add(jsonEncode(event('B', 'testnet')));
    b.add(jsonEncode(completion('A', 'mainnet')));
    b.add(jsonEncode(completion('B', 'testnet')));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(events, ['A:mainnet', 'B:testnet']);
    expect(completions, ['A:mainnet:PARTIAL', 'B:testnet:PARTIAL']);
    expect(requests, ['A:mainnet', 'B:testnet']);
    client.setWalletContext(
      const RealtimeWalletContext(
        walletId: 'B',
        network: 'testnet',
        timestamp: '',
        token: '',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(requests, hasLength(2));
    final reconnect = connections.stream.first;
    client.refreshSubscriptions();
    await reconnect.timeout(const Duration(seconds: 2));
    await client.waitForWalletSubscription();
    expect(subscriptions.last['balanceSnapshot'], isTrue);
  });
}
