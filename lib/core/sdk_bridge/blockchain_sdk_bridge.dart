import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

abstract interface class BlockchainSdkTransport {
  Future<void> initialize();
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout,
  });
  Future<void> dispose();
}

abstract final class BlockchainSdkHandlers {
  static const active = <String>{
    'verifyCommonServerTransaction',
    'verifyZeroXCrossChainTransaction',
    'verifyZeroXSwapTransaction',
    'broadcastCommonSignedTx',
    'buildCommonSignedTx',
    'buildCommonRawTx',
    'buildCommonTokenTx',
    'buildCommonTx',
    'buildSolanaTxForCard',
    'createWalletId',
    'finalizeSolanaTxWithCardSignature',
    'generateMnemonic',
    'getAccountAddrs',
    'getAccountAddrsByPublicKey',
    'getChainPrivateKey',
    'getCommonBalance',
    'getCommonRecommFee',
    'getCommonTokenBalance',
    'getPrice',
    'getSolanaAddressFromPublicKey',
    'getTokenDetailList',
    'recoveryMnemonic',
    'sendCommonTokenTx',
    'sendCommonTx',
    'shardingMnemonic',
    'signCommonRawData',
    'verifyAddress',
    'verifyCommonAddress',
  };

  // These methods remain in the old Kotlin ApiUtil but are absent from the
  // bundled SDK. Their chain-generic replacements above are the migration API.
  static const retiredLegacy = <String>{
    'buildAndSendEthTokenTx',
    'buildAndSendEthTx',
    'buildBtcTx',
    'buildEthTokenTx',
    'buildEthTx',
    'buildFbTx',
    'buildTronTokenTx',
    'buildTronTx',
    'getBtcBalance',
    'getBtcGasFeeList',
    'getEthBalance',
    'getEthTokenList',
    'getFbBalance',
    'getFbGasFeeList',
    'getTronBalance',
    'sendBtcTx',
    'sendFbTx',
    'sendTronTokenTx',
    'sendTronTx',
  };

  static const all = {...active, ...retiredLegacy};
}

class BlockchainSdkApi {
  const BlockchainSdkApi(this._transport);

  final BlockchainSdkTransport _transport;

  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    if (!BlockchainSdkHandlers.active.contains(handler)) {
      throw ArgumentError.value(
        handler,
        'handler',
        'Unknown ApiUtil contract.',
      );
    }
    return _transport.call(
      handler,
      _normalizeRequestChainCode(request),
      timeout: timeout,
    );
  }

  Map<String, Object?>? _normalizeRequestChainCode(
    Map<String, Object?>? request,
  ) {
    final code = request?['code'];
    if (code is! String) return request;
    final normalized = code.trim().toUpperCase();
    if (normalized != 'TRON' && normalized != 'TRX') return request;
    return {...request!, 'code': 'tron'};
  }
}

class BlockchainSdkException implements Exception {
  const BlockchainSdkException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'BlockchainSdkException(code=$code, message=$message)';
}

Future<T> retryOnceOnBlockchainSdkHandlerError<T>(
  Future<T> Function() operation, {
  void Function(BlockchainSdkException error)? onRetry,
}) async {
  try {
    return await operation();
  } on BlockchainSdkException catch (error) {
    if (error.code != 'SDK_HANDLER_ERROR') rethrow;
    onRetry?.call(error);
    return operation();
  }
}

typedef JavaScriptCommandRunner = Future<void> Function(String command);

class BlockchainSdkMessageBroker {
  final Map<String, Completer<Map<String, Object?>>> _callbacks = {};
  int _nextCallbackId = 0;
  bool _disposed = false;

  int get pendingCallCount => _callbacks.length;

  Future<Map<String, Object?>> call({
    required String handler,
    required Map<String, Object?>? request,
    required JavaScriptCommandRunner runJavaScript,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_disposed) {
      throw const BlockchainSdkException(
        'SDK_DISPOSED',
        'Blockchain SDK transport is disposed.',
      );
    }
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(handler)) {
      throw ArgumentError.value(
        handler,
        'handler',
        'Invalid SDK handler name.',
      );
    }
    final callbackId = 'DART_CB_${++_nextCallbackId}';
    final completer = Completer<Map<String, Object?>>();
    _callbacks[callbackId] = completer;
    final envelope = <String, Object?>{
      'handlerName': handler,
      'callbackId': callbackId,
      if (request != null) 'data': jsonEncode(request),
    };
    final quotedEnvelope = jsonEncode(jsonEncode(envelope));
    try {
      // Listen to the response before asynchronous dispatch can deliver an
      // error (or disposal). Both operations share the caller's deadline.
      final response = completer.future;
      final results =
          await Future.wait<Object?>([
            response,
            Future<void>.sync(
              () => runJavaScript(
                'WebViewJavascriptBridge._handleMessageFromNative($quotedEnvelope);',
              ),
            ),
          ], eagerError: true).timeout(
            timeout,
            onTimeout: () => throw BlockchainSdkException(
              'SDK_CALL_TIMEOUT',
              'Handler $handler did not respond in time.',
            ),
          );
      return results.first! as Map<String, Object?>;
    } finally {
      _callbacks.remove(callbackId);
    }
  }

  void handleMessage(String message) {
    String? responseId;
    try {
      final envelope = jsonDecode(message);
      if (envelope is! Map) {
        return;
      }
      responseId = envelope['responseId'] as String?;
      if (responseId == null) {
        return;
      }
      final completer = _callbacks[responseId];
      if (completer == null || completer.isCompleted) {
        return;
      }
      final responseData = envelope['responseData'];
      final decoded = responseData is String
          ? jsonDecode(responseData)
          : responseData;
      if (decoded is! Map) {
        throw const FormatException('SDK response is not a JSON object.');
      }
      final response = decoded.map(
        (key, value) => MapEntry(key.toString(), value as Object?),
      );
      final error = response['err'];
      if (error != null) {
        completer.completeError(
          BlockchainSdkException('SDK_HANDLER_ERROR', error.toString()),
        );
      } else {
        completer.complete(response);
      }
    } on Object catch (error, stackTrace) {
      final completer = responseId == null ? null : _callbacks[responseId];
      if (completer != null && !completer.isCompleted) {
        completer.completeError(
          BlockchainSdkException('SDK_INVALID_RESPONSE', error.toString()),
          stackTrace,
        );
      }
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    for (final completer in _callbacks.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const BlockchainSdkException(
            'SDK_DISPOSED',
            'Blockchain SDK transport was disposed.',
          ),
        );
      }
    }
    _callbacks.clear();
  }
}

class WebViewBlockchainSdkTransport implements BlockchainSdkTransport {
  WebViewBlockchainSdkTransport({required this.serverBaseUri});

  static const _initializationTimeout = Duration(seconds: 30);
  final Uri serverBaseUri;
  final BlockchainSdkMessageBroker _broker = BlockchainSdkMessageBroker();
  Completer<void>? _ready;
  Future<void>? _initializing;
  WebViewController? _controller;
  bool _disposed = false;

  @override
  Future<void> initialize() {
    if (_disposed) {
      return Future<void>.error(
        const BlockchainSdkException(
          'SDK_DISPOSED',
          'Blockchain SDK transport is disposed.',
        ),
      );
    }
    final ready = _ready;
    if (_controller != null && ready != null && ready.isCompleted) {
      return ready.future;
    }
    final active = _initializing;
    if (active != null) return active;
    final attempt = _initialize();
    _initializing = attempt;
    return attempt.whenComplete(() {
      if (identical(_initializing, attempt)) _initializing = null;
    });
  }

  Future<void> _initialize() async {
    final controller = WebViewController();
    final ready = Completer<void>();
    _ready = ready;
    _controller = controller;
    try {
      // Native WebView callbacks and dispose() may finish readiness while a
      // configuration call is still pending. Subscribe before either runs.
      await Future.wait<void>([
        ready.future.timeout(
          _initializationTimeout,
          onTimeout: () => throw const BlockchainSdkException(
            'SDK_LOAD_TIMEOUT',
            'Bundled blockchain SDK did not initialize in time.',
          ),
        ),
        _configureController(controller, ready),
      ], eagerError: true);
    } catch (error, stackTrace) {
      if (!ready.isCompleted) ready.completeError(error, stackTrace);
      if (identical(_controller, controller)) _controller = null;
      if (identical(_ready, ready)) _ready = null;
      rethrow;
    }
  }

  Future<void> _configureController(
    WebViewController controller,
    Completer<void> ready,
  ) async {
    await _withInitializationTimeout(
      controller.setJavaScriptMode(JavaScriptMode.unrestricted),
      'configuring JavaScript',
    );
    await _withInitializationTimeout(
      controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            final isBundledAsset =
                uri != null &&
                uri.scheme == 'file' &&
                uri.path.contains('/flutter_assets/assets/blockchain_sdk/');
            return isBundledAsset
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) async {
            if (_disposed || !identical(_ready, ready)) return;
            try {
              final result = await _withInitializationTimeout(
                controller.runJavaScriptReturningResult(
                  "typeof WebViewJavascriptBridge.callHandler === 'function' && "
                  "typeof HuaxinBc.setServerBaseUrl === 'function'",
                ),
                'checking the JavaScript bridge',
              );
              if (result == true || result.toString() == 'true') {
                await _withInitializationTimeout(
                  controller.runJavaScript(
                    'HuaxinBc.setServerBaseUrl('
                    '${jsonEncode(serverBaseUri.toString())});',
                  ),
                  'configuring the SDK endpoint',
                );
                if (!ready.isCompleted) ready.complete();
              } else if (!ready.isCompleted) {
                ready.completeError(
                  const BlockchainSdkException(
                    'SDK_NOT_READY',
                    'Bundled JavaScript bridge did not initialize.',
                  ),
                );
              }
            } catch (error, stackTrace) {
              if (!ready.isCompleted) {
                ready.completeError(error, stackTrace);
              }
            }
          },
          onWebResourceError: (error) {
            if (!ready.isCompleted && error.isForMainFrame == true) {
              ready.completeError(
                BlockchainSdkException('SDK_LOAD_FAILED', error.description),
              );
            }
          },
        ),
      ),
      'configuring navigation',
    );
    await _withInitializationTimeout(
      controller.addJavaScriptChannel(
        'QwoldBridge',
        onMessageReceived: _handleMessage,
      ),
      'adding the JavaScript channel',
    );
    await _withInitializationTimeout(
      controller.loadFlutterAsset('assets/blockchain_sdk/blockchain-sdk.html'),
      'loading the bundled SDK',
    );
  }

  Future<T> _withInitializationTimeout<T>(
    Future<T> operation,
    String stage,
  ) async {
    final result = await operation.timeout(
      _initializationTimeout,
      onTimeout: () => throw BlockchainSdkException(
        'SDK_LOAD_TIMEOUT',
        'Blockchain SDK timed out while $stage.',
      ),
    );
    if (_disposed) {
      throw const BlockchainSdkException(
        'SDK_DISPOSED',
        'Blockchain SDK transport was disposed.',
      );
    }
    return result;
  }

  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_disposed) {
      throw const BlockchainSdkException(
        'SDK_DISPOSED',
        'Blockchain SDK transport is disposed.',
      );
    }
    final stopwatch = Stopwatch()..start();
    await initialize().timeout(
      timeout,
      onTimeout: () => throw const BlockchainSdkException(
        'SDK_CALL_TIMEOUT',
        'SDK initialization exceeded the call deadline.',
      ),
    );
    final remaining = timeout - stopwatch.elapsed;
    if (remaining <= Duration.zero) {
      throw const BlockchainSdkException(
        'SDK_CALL_TIMEOUT',
        'SDK call deadline exceeded.',
      );
    }
    if (_disposed) {
      throw const BlockchainSdkException(
        'SDK_DISPOSED',
        'Blockchain SDK transport was disposed.',
      );
    }
    return _broker.call(
      handler: handler,
      request: request,
      timeout: remaining,
      runJavaScript: _controller!.runJavaScript,
    );
  }

  void _handleMessage(JavaScriptMessage message) =>
      _broker.handleMessage(message.message);

  @override
  Future<void> dispose() async {
    _disposed = true;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(
        const BlockchainSdkException(
          'SDK_DISPOSED',
          'Blockchain SDK transport was disposed.',
        ),
      );
    }
    _broker.dispose();
    _controller = null;
    _ready = null;
    _initializing = null;
  }
}
