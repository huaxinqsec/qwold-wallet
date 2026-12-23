import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'call deadline includes SDK initialization instead of waiting indefinitely',
    () async {
      final transport = _NeverReadyTransport();
      await expectLater(
        transport.call(
          'verifyZeroXSwapTransaction',
          {},
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(
          isA<BlockchainSdkException>().having(
            (error) => error.code,
            'code',
            'SDK_CALL_TIMEOUT',
          ),
        ),
      );
    },
  );

  test('concurrent initialization shares one WebView and waits for bridge readiness', () async {
    final platform = _SdkWebPlatform();
    WebViewPlatform.instance = platform;
    final transport = WebViewBlockchainSdkTransport(
      serverBaseUri: Uri.parse('https://wallet.example'),
    );
    final first = transport.initialize();
    final second = transport.initialize();
    platform.controller.configured.complete();
    await Future<void>.delayed(Duration.zero);
    expect(platform.controller.loads, 1);
    platform.controller.loaded.complete();
    platform.delegate.finished(
      'file:///flutter_assets/assets/blockchain_sdk/blockchain-sdk.html',
    );
    await Future.wait([first, second]);
    await transport.initialize();
    expect(platform.controller.loads, 1);
    await transport.dispose();
  });

  test(
    'restoring the selected network preserves the warming SDK transport',
    () async {
      final platform = _SdkWebPlatform();
      WebViewPlatform.instance = platform;
      final container = ProviderContainer(
        overrides: [walletNetworkProvider.overrideWith(_SelectedNetwork.new)],
      );
      final transport = container.read(blockchainSdkTransportProvider);
      final pending = transport.initialize();
      final stopped = expectLater(
        pending,
        throwsA(isA<BlockchainSdkException>()),
      );
      (container.read(walletNetworkProvider.notifier) as _SelectedNetwork)
          .restoreTestnet();
      await container.pump();
      expect(container.read(appConfigProvider).network, 'testnet');
      expect(container.read(blockchainSdkTransportProvider), same(transport));
      // Endpoint changes still invalidate the transport; only network selection
      // is excluded from its dependencies.
      container.dispose();
      await stopped;
      platform.controller.configured.complete();
      await Future<void>.delayed(Duration.zero);
    },
  );

  test(
    'dispose during native setup reports one handled initialization error',
    () async {
      final platform = _SdkWebPlatform();
      WebViewPlatform.instance = platform;
      final transport = WebViewBlockchainSdkTransport(
        serverBaseUri: Uri.parse('https://wallet.example'),
      );
      final initializing = transport.initialize();
      final failed = expectLater(
        initializing,
        throwsA(isA<BlockchainSdkException>()),
      );
      await transport.dispose();
      await failed;
      // Let the native setup complete after disposal. It must not resurrect
      // the controller or start loading assets.
      platform.controller.configured.complete();
      await Future<void>.delayed(Duration.zero);
      expect(platform.controller.loads, 0);
      await expectLater(
        transport.initialize(),
        throwsA(isA<BlockchainSdkException>()),
      );
    },
  );

  test(
    'early WebView load failure is handled while asset loading is pending',
    () async {
      final platform = _SdkWebPlatform();
      WebViewPlatform.instance = platform;
      final transport = WebViewBlockchainSdkTransport(
        serverBaseUri: Uri.parse('https://wallet.example'),
      );
      final initializing = transport.initialize();
      final failed = expectLater(
        initializing,
        throwsA(isA<BlockchainSdkException>()),
      );
      platform.controller.configured.complete();
      await Future<void>.delayed(Duration.zero);
      platform.delegate.error(
        WebResourceError(
          errorCode: -1,
          description: 'Asset failed',
          isForMainFrame: true,
        ),
      );
      await failed;
      platform.controller.loaded.complete();
      await Future<void>.delayed(Duration.zero);
      await transport.dispose();
    },
  );

  test(
    'dispose interrupts a call while JavaScript dispatch is pending',
    () async {
      final broker = BlockchainSdkMessageBroker();
      final dispatched = Completer<void>();
      final pending = broker.call(
        handler: 'verifyAddress',
        request: null,
        runJavaScript: (_) => dispatched.future,
      );
      final failed = expectLater(
        pending,
        throwsA(isA<BlockchainSdkException>()),
      );
      broker.dispose();
      await failed;
      dispatched.complete();
      expect(broker.pendingCallCount, 0);
    },
  );

  test(
    'synchronous dispatch errors do not leave an unobserved callback',
    () async {
      final broker = BlockchainSdkMessageBroker();
      await expectLater(
        broker.call(
          handler: 'verifyAddress',
          request: null,
          runJavaScript: (_) => throw StateError('Native dispatch failed'),
        ),
        throwsStateError,
      );
      broker.dispose();
      expect(broker.pendingCallCount, 0);
    },
  );

  test('SDK exceptions include handler details in diagnostic output', () {
    const error = BlockchainSdkException(
      'SDK_HANDLER_ERROR',
      'Network fee exceeds confirmed maximum',
    );

    expect(
      error.toString(),
      'BlockchainSdkException(code=SDK_HANDLER_ERROR, '
      'message=Network fee exceeds confirmed maximum)',
    );
  });

  test('retries an SDK handler failure exactly once', () async {
    var calls = 0;
    BlockchainSdkException? retriedError;

    final result = await retryOnceOnBlockchainSdkHandlerError(() async {
      calls++;
      if (calls == 1) {
        throw const BlockchainSdkException(
          'SDK_HANDLER_ERROR',
          'Transient verification failure',
        );
      }
      return 'verified';
    }, onRetry: (error) => retriedError = error);

    expect(result, 'verified');
    expect(calls, 2);
    expect(retriedError?.message, 'Transient verification failure');
  });

  test('does not retry non-handler SDK failures', () async {
    var calls = 0;

    await expectLater(
      retryOnceOnBlockchainSdkHandlerError(() async {
        calls++;
        throw const BlockchainSdkException('SDK_CALL_TIMEOUT', 'Timed out');
      }),
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_CALL_TIMEOUT',
        ),
      ),
    );
    expect(calls, 1);
  });

  test(
    'correlates concurrent callbacks even when responses are reversed',
    () async {
      final broker = BlockchainSdkMessageBroker();
      final commands = <String>[];
      Future<void> run(String command) async => commands.add(command);

      final first = broker.call(
        handler: 'getPrice',
        request: const {'network': 'MAINNET'},
        runJavaScript: run,
      );
      final second = broker.call(
        handler: 'getBalance',
        request: const {'address': 'abc'},
        runJavaScript: run,
      );
      await Future<void>.delayed(Duration.zero);

      final firstEnvelope = _commandEnvelope(commands[0]);
      final secondEnvelope = _commandEnvelope(commands[1]);
      broker.handleMessage(
        jsonEncode({
          'responseId': secondEnvelope['callbackId'],
          'responseData': jsonEncode({'data': 2}),
        }),
      );
      broker.handleMessage(
        jsonEncode({
          'responseId': firstEnvelope['callbackId'],
          'responseData': jsonEncode({'data': 1}),
        }),
      );

      expect(await first, {'data': 1});
      expect(await second, {'data': 2});
      expect(firstEnvelope['handlerName'], 'getPrice');
      expect(jsonDecode(firstEnvelope['data']! as String), {
        'network': 'MAINNET',
      });
      expect(broker.pendingCallCount, 0);
    },
  );

  test('propagates handler errors, malformed responses, and timeout', () async {
    final broker = BlockchainSdkMessageBroker();
    String? command;
    final handlerError = broker.call(
      handler: 'verifyAddress',
      request: null,
      runJavaScript: (value) async => command = value,
    );
    await Future<void>.delayed(Duration.zero);
    final callbackId = _commandEnvelope(command!)['callbackId'];
    broker.handleMessage(
      jsonEncode({
        'responseId': callbackId,
        'responseData': jsonEncode({'err': 'invalid address'}),
      }),
    );
    await expectLater(
      handlerError,
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_HANDLER_ERROR',
        ),
      ),
    );

    final invalid = broker.call(
      handler: 'getPrice',
      request: null,
      runJavaScript: (value) async => command = value,
    );
    await Future<void>.delayed(Duration.zero);
    broker.handleMessage(
      jsonEncode({
        'responseId': _commandEnvelope(command!)['callbackId'],
        'responseData': '[]',
      }),
    );
    await expectLater(
      invalid,
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_INVALID_RESPONSE',
        ),
      ),
    );

    await expectLater(
      broker.call(
        handler: 'getPrice',
        request: null,
        timeout: const Duration(milliseconds: 1),
        runJavaScript: (_) async {},
      ),
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_CALL_TIMEOUT',
        ),
      ),
    );
    expect(broker.pendingCallCount, 0);
  });

  test('times out when dispatching JavaScript never completes', () async {
    final broker = BlockchainSdkMessageBroker();

    await expectLater(
      broker.call(
        handler: 'getPrice',
        request: null,
        timeout: const Duration(milliseconds: 10),
        runJavaScript: (_) => Completer<void>().future,
      ),
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_CALL_TIMEOUT',
        ),
      ),
    );
    expect(broker.pendingCallCount, 0);
  });

  test('dispose fails outstanding calls and rejects new calls', () async {
    final broker = BlockchainSdkMessageBroker();
    final pending = broker.call(
      handler: 'getPrice',
      request: null,
      runJavaScript: (_) async {},
    );
    await Future<void>.delayed(Duration.zero);
    broker.dispose();

    await expectLater(
      pending,
      throwsA(
        isA<BlockchainSdkException>().having(
          (error) => error.code,
          'code',
          'SDK_DISPOSED',
        ),
      ),
    );
    await expectLater(
      broker.call(
        handler: 'getPrice',
        request: null,
        runJavaScript: (_) async {},
      ),
      throwsA(isA<BlockchainSdkException>()),
    );
  });

  test(
    'ApiUtil contract catalog forwards every migrated handler unchanged',
    () async {
      final transport = _RecordingTransport();
      final api = BlockchainSdkApi(transport);
      for (final handler in BlockchainSdkHandlers.active) {
        final response = await api.call(handler, {'contract': handler});
        expect(response, {'handler': handler});
      }
      expect(transport.handlers.toSet(), BlockchainSdkHandlers.active);
      expect(transport.requests, [
        for (final handler in BlockchainSdkHandlers.active)
          {'contract': handler},
      ]);
      expect(BlockchainSdkHandlers.all, hasLength(47));
      expect(BlockchainSdkHandlers.active, hasLength(28));
      expect(BlockchainSdkHandlers.retiredLegacy, hasLength(19));
      expect(() => api.call('unknownHandler', null), throwsArgumentError);
    },
  );

  test('normalizes the Flutter TRON aliases to the SDK code', () async {
    final transport = _RecordingTransport();
    final api = BlockchainSdkApi(transport);
    final tronRequest = <String, Object?>{'code': 'TRON', 'network': 'mainnet'};

    await api.call('buildCommonTx', tronRequest);
    await api.call('verifyCommonAddress', const {'code': 'TRX'});
    await api.call('buildCommonTx', const {'code': 'SOLANA'});

    expect(transport.requests[0], {'code': 'tron', 'network': 'mainnet'});
    expect(transport.requests[1], {'code': 'tron'});
    expect(transport.requests[2], {'code': 'SOLANA'});
    expect(tronRequest['code'], 'TRON');
  });

  test('bundled SDK contains every migrated ApiUtil handler', () async {
    final sdk = await rootBundle.loadString(
      'assets/blockchain_sdk/main.min.js',
    );
    for (final handler in BlockchainSdkHandlers.active) {
      expect(sdk, contains(handler), reason: 'Missing JS handler $handler');
    }
    for (final handler in BlockchainSdkHandlers.retiredLegacy) {
      expect(
        sdk,
        isNot(contains(handler)),
        reason: 'Legacy handler returned: $handler',
      );
    }
  });
}

class _NeverReadyTransport extends WebViewBlockchainSdkTransport {
  _NeverReadyTransport()
    : super(serverBaseUri: Uri.parse('https://unused.invalid'));

  @override
  Future<void> initialize() => Completer<void>().future;
}

Map<String, Object?> _commandEnvelope(String command) {
  const prefix = 'WebViewJavascriptBridge._handleMessageFromNative(';
  expect(command, startsWith(prefix));
  final quoted = command.substring(prefix.length, command.length - 2);
  return (jsonDecode(jsonDecode(quoted) as String) as Map).map(
    (key, value) => MapEntry(key.toString(), value as Object?),
  );
}

class _RecordingTransport implements BlockchainSdkTransport {
  final handlers = <String>[];
  final requests = <Map<String, Object?>?>[];

  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    handlers.add(handler);
    requests.add(request);
    return {'handler': handler};
  }

  @override
  Future<void> dispose() async {}

  @override
  Future<void> initialize() async {}
}

class _SdkWebPlatform extends WebViewPlatform {
  late _SdkController controller;
  late _SdkDelegate delegate;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _SdkController(params);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _SdkDelegate(params);
}

class _SdkController extends PlatformWebViewController {
  _SdkController(super.params) : super.implementation();
  final configured = Completer<void>();
  final loaded = Completer<void>();
  int loads = 0;
  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) => configured.future;
  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {}
  @override
  Future<Object> runJavaScriptReturningResult(String script) async => true;
  @override
  Future<void> runJavaScript(String script) async {}
  @override
  Future<void> loadFlutterAsset(String key) {
    loads++;
    return loaded.future;
  }
}

class _SdkDelegate extends PlatformNavigationDelegate {
  _SdkDelegate(super.params) : super.implementation();
  late void Function(WebResourceError) error;
  late void Function(String) finished;
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnPageFinished(void Function(String) callback) async {
    finished = callback;
  }

  @override
  Future<void> setOnWebResourceError(
    void Function(WebResourceError) callback,
  ) async {
    error = callback;
  }
}

class _SelectedNetwork extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
  void restoreTestnet() => state = WalletNetwork.testnet;
}
