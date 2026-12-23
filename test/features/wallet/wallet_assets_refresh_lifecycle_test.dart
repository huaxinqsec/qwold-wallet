import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/wallet/wallet_session_test.dart'
    show MemorySecrets, MainnetSelection;

const _refreshPath = '/nova-wallet-assets/balances/summary/refresh';
const _statusPath = '/nova-wallet-assets/balances/refresh/status';
const _summaryPath = '/nova-wallet-assets/balances/summary';

class _Client extends Fake implements HttpClient {
  _Client(this.blockedPath);
  final String blockedPath;
  final response = Completer<String>();
  final paths = <String>[];
  bool closed = false;

  @override
  set connectionTimeout(Duration? value) {}

  Future<HttpClientRequest> _request(Uri uri) async {
    paths.add(uri.path);
    final data = switch (uri.path) {
      _refreshPath => {'jobId': 'job-A', 'status': 'RUNNING'},
      _statusPath => {'status': 'SUCCEEDED'},
      _ => {'balances': <Object?>[], 'totalUsd': 0},
    };
    final body = uri.path == blockedPath
        ? response.future
        : Future.value(jsonEncode({'code': 200, 'data': data}));
    return _Request(body);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri url) => _request(url);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _request(url);
  @override
  void close({bool force = false}) => closed = true;
}

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  set contentType(ContentType? value) {}
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.body);
  final Future<String> body;
  @override
  final headers = _Headers();
  @override
  void write(Object? object) {}
  @override
  Future<HttpClientResponse> close() async => _Response(body);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.body);
  final Future<String> body;
  @override
  int get statusCode => HttpStatus.ok;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.fromFuture(body.then(utf8.encode)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Catalog extends Fake implements NetworkCatalogRepository {
  @override
  Future<List<Map<String, dynamic>>> load({bool forceRefresh = false}) async =>
      [];
}

class _Realtime extends RealtimeWebSocketClient {
  _Realtime()
    : super(
        config: AppConfig.fromEnvironment(),
        walletContextProvider: () => null,
        onMarketQuotes: (_, _) {},
        onWalletBalances: (_, _, _, _, _) {},
      );
  @override
  void connect() {}
  @override
  Future<void> waitForWalletSubscription() async {}
}

Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

void main() {
  for (final (pullRefresh, cached, emptyCache) in [
    (false, false, false),
    (false, true, false),
    (false, true, true),
    (true, false, false),
  ]) {
    for (final path
        in ((pullRefresh || (cached && !emptyCache))
            ? [_refreshPath]
            : [_refreshPath, _summaryPath])) {
      for (final action in ['switch', 'unmount', 'active']) {
        testWidgets(
          '${pullRefresh ? 'pull' : 'initial'} cached=$cached empty=$emptyCache $action while refresh waits on $path',
          (tester) async {
            sqfliteFfiInit();
            final db = (await tester.runAsync(
              () => WalletDatabase.open(
                factory: databaseFactoryFfiNoIsolate,
                databasePath: inMemoryDatabasePath,
              ),
            ))!;
            final secrets = MemorySecrets();
            await tester.runAsync(() async {
              final wallets = WalletRepository(db.database);
              for (final id in ['A', 'B']) {
                await wallets.save(
                  WalletRecord(
                    id: id,
                    publicKeyHex: id,
                    cardType: WalletCardType.singleNonce,
                    createdAt: DateTime(2026),
                  ),
                );
                await secrets.write(
                  'wallet-secrets-v1:$id',
                  Uint8List.fromList([1]),
                );
              }
              await wallets.setCurrent('A');
              if (cached) {
                await CacheRepository(db.database)
                    .put('wallet_balance_summary:A:mainnet', {
                      'balances': emptyCache
                          ? <Object?>[]
                          : [
                              {
                                'chainCode': 'SUI',
                                'network': 'mainnet',
                                'address': '0xowner',
                                'assetType': 'NATIVE',
                                'symbol': 'SUI',
                                'balance': '2',
                                'status': 'SUCCESS',
                              },
                            ],
                      'totalUsd': 0,
                    });
              }
              await CacheRepository(db.database).put(
                'wallet_balance_summary:B:mainnet',
                {'balances': <Object?>[], 'totalUsd': 123},
              );
            });
            final container = ProviderContainer(
              overrides: [
                walletDatabaseProvider.overrideWith((ref) async => db),
                walletNetworkProvider.overrideWith(MainnetSelection.new),
                secureStorageProvider.overrideWithValue(secrets),
                networkCatalogRepositoryProvider.overrideWith(
                  (ref) async => _Catalog(),
                ),
                realtimeWebSocketClientProvider.overrideWithValue(_Realtime()),
              ],
            );
            final client = _Client(path);
            final logs = <String>[];
            final originalPrint = debugPrint;
            debugPrint = (message, {wrapWidth}) {
              if (message != null) logs.add(message);
            };
            addTearDown(() async {
              debugPrint = originalPrint;
              container.dispose();
              await db.close();
            });
            await HttpOverrides.runZoned(() async {
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: MaterialApp(
                    home: Scaffold(
                      body: WalletAssetsScreen(
                        forceNetworkRefresh: true,
                        skipInitialRefresh: pullRefresh,
                      ),
                    ),
                  ),
                ),
              );
              if (pullRefresh) {
                for (var i = 0; i < 10; i++) {
                  await _flush(tester);
                }
                final indicator = tester.widget<RefreshIndicator>(
                  find.byType(RefreshIndicator),
                );
                var gestureCompleted = false;
                unawaited(
                  indicator.onRefresh().then((_) => gestureCompleted = true),
                );
                await tester.pump(const Duration(milliseconds: 1499));
                expect(gestureCompleted, isFalse);
                await tester.pump(const Duration(milliseconds: 1));
                expect(gestureCompleted, isTrue);
                expect(client.response.isCompleted, isFalse);

                // A second gesture must finish too, without starting another job.
                unawaited(indicator.onRefresh());
                await tester.pump(const Duration(milliseconds: 1500));
              }
              for (var i = 0; i < 30 && !client.paths.contains(path); i++) {
                await _flush(tester);
                await tester.pump(const Duration(milliseconds: 100));
              }
              expect(client.paths, contains(path));
              if (pullRefresh) {
                expect(
                  client.paths.where((p) => p == _refreshPath),
                  hasLength(1),
                );
              }
              if (action == 'unmount') {
                await tester.pumpWidget(const SizedBox.shrink());
              } else if (action == 'switch') {
                await tester.runAsync(
                  () => container
                      .read(walletSessionProvider.notifier)
                      .select('B'),
                );
              }
              final requestsBefore = client.paths.length;
              client.response.complete(
                jsonEncode({
                  'code': 200,
                  'data': path == _refreshPath
                      ? {'jobId': 'job-A', 'status': 'RUNNING'}
                      : path == _statusPath
                      ? {'status': 'SUCCEEDED'}
                      : {'balances': <Object?>[], 'totalUsd': 0},
                }),
              );
              await tester.pump();
              await tester.pump(const Duration(seconds: 2));
              await _flush(tester);
              if (action == 'active') {
                expect(
                  client.paths.where((p) => p == _refreshPath),
                  hasLength(1),
                );
                expect(
                  client.paths.where((p) => p == _summaryPath),
                  hasLength(pullRefresh || (cached && !emptyCache) ? 0 : 1),
                );
              } else if (action == 'unmount') {
                expect(client.paths.length, requestsBefore);
              }
              expect(client.paths, isNot(contains(_statusPath)));
              expect(client.closed, isTrue);
              expect(tester.takeException(), isNull);
              expect(logs.where((line) => line.contains('failed')), isEmpty);
              expect(
                await tester.runAsync(
                  () =>
                      CacheRepository(db.database)
                          .get('wallet_balance_summary:B:mainnet'),
                ),
                {'balances': <Object?>[], 'totalUsd': 123},
              );
              await tester.pumpWidget(const SizedBox.shrink());
            }, createHttpClient: (_) => client);
            debugPrint = originalPrint;
          },
        );
      }
    }
  }
}
