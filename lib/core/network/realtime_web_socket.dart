import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class RealtimeWalletContext {
  const RealtimeWalletContext({
    required this.walletId,
    required this.network,
    required this.timestamp,
    required this.token,
  });
  final String walletId, network, timestamp, token;
}

typedef MarketQuotesCallback = void Function(
  Map<String, Object?> quotes,
  bool replace,
);
typedef WalletBalancesCallback = void Function(
  String? eventId,
  String walletId,
  String network,
  String? chainCode,
  List<WalletAssetBalanceRecord> balances,
);

class RealtimeWebSocketClient {
  RealtimeWebSocketClient({
    required this.config,
    required this.walletContextProvider,
    required this.onMarketQuotes,
    required this.onWalletBalances,
    this.onWalletRefreshCompleted,
  });
  final AppConfig config;
  final RealtimeWalletContext? Function() walletContextProvider;
  final MarketQuotesCallback onMarketQuotes;
  final WalletBalancesCallback onWalletBalances;
  final void Function(
    String walletId,
    String network,
    Map<String, Object?> job,
  )?
  onWalletRefreshCompleted;
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Timer? _reconnectTimer;
  Timer? _contextRetryTimer;
  bool _shouldBeConnected = false;
  int _reconnectAttempt = 0, _balanceRetryAttempt = 0;
  RealtimeWalletContext? _walletContext;
  Completer<void>? _walletSubscribed;
  String? _lastSubscribedScope;

  Future<void> waitForWalletSubscription() async {
    connect();
    final ready = _walletSubscribed;
    if (ready == null) {
      throw StateError('Wallet subscription is not configured');
    }
    await ready.future.timeout(const Duration(seconds: 15));
  }

  void setWalletContext(RealtimeWalletContext? context) {
    if (_walletContext?.walletId == context?.walletId &&
        _walletContext?.network == context?.network) {
      return;
    }
    if (_walletContext?.walletId != context?.walletId ||
        _walletContext?.network != context?.network) {
      _lastSubscribedScope = null;
    }
    _walletContext = context;
    if (_shouldBeConnected) refreshSubscriptions();
  }

  void connect() {
    _shouldBeConnected = true;
    if (_channel == null) _openSocket();
  }

  void disconnect() {
    _shouldBeConnected = false;
    _reconnectTimer?.cancel();
    _contextRetryTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _reconnectAttempt = 0;
    _balanceRetryAttempt = 0;
  }

  void refreshSubscriptions() {
    if (!_shouldBeConnected) return;
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _reconnectAttempt = 0;
    _openSocket();
  }

  void _openSocket() {
    if (!_shouldBeConnected || _channel != null) return;
    final context = _freshWalletContext(
      _walletContext ?? walletContextProvider(),
    );
    final uri = context == null
        ? config.realtimeWebSocketUri
        : config.realtimeWebSocketUri.replace(
            queryParameters: {
              'walletId': context.walletId,
              'network': context.network,
              'timestamp': context.timestamp,
            },
          );
    try {
      final channel = IOWebSocketChannel.connect(
        uri,
        headers: {
          if (context != null) 'token': context.token,
          if (context != null) 'X-Realtime-Wallet-Id': context.walletId,
          if (context != null) 'X-Realtime-Network': context.network,
          if (context != null) 'X-Realtime-Timestamp': context.timestamp,
        },
      );
      _channel = channel;
      _walletSubscribed = Completer<void>();
      _subscription = channel.stream.listen(
        (message) {
          if (identical(_channel, channel)) {
            _handleMessage(message.toString(), context);
          }
        },
        onDone: () => _clearAndReconnect(channel),
        onError: (_, _) => _clearAndReconnect(channel),
        cancelOnError: true,
      );
      channel.ready
          .then((_) {
            if (!_shouldBeConnected || !identical(_channel, channel)) {
              channel.sink.close();
              return;
            }
            _reconnectAttempt = 0;
            _subscribe(channel, context);
          })
          .catchError((_) => _clearAndReconnect(channel));
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _subscribe(
    WebSocketChannel channel,
    RealtimeWalletContext? context, {
    bool includeMarket = true,
  }) {
    final topics = <String>[
      if (includeMarket) 'market.quotes',
      if (context != null) 'wallet.balances',
    ];
    if (topics.isEmpty) return;
    if (context == null) {
      _contextRetryTimer?.cancel();
      _contextRetryTimer = Timer(const Duration(seconds: 1), () {
        if (_shouldBeConnected && walletContextProvider() != null) {
          refreshSubscriptions();
        }
      });
    }
    channel.sink.add(
      jsonEncode({
        'action': 'subscribe',
        'requestId': _requestId(),
        'topics': topics,
        if (context != null) 'walletId': context.walletId,
        if (context != null) 'network': context.network,
        // Initial data comes from the local cache or HTTP bootstrap. A reconnect
        // requests a database snapshot to recover messages missed offline.
        if (context != null)
          'balanceSnapshot':
              _lastSubscribedScope == '${context.walletId}:${context.network}',
      }),
    );
  }

  void _handleMessage(String text, RealtimeWalletContext? context) {
    final envelope = _decode(text);
    if (envelope == null ||
        envelope['version']?.toString().split('.').first != '1') {
      return;
    }
    final type = envelope['type']?.toString() ?? '';
    final data = envelope['data'];
    if (data is! Map) return;
    final payload = Map<String, Object?>.from(data);
    switch (type) {
      case 'market.quotes.snapshot':
      case 'market.quotes.updated':
        final quotes = payload['quotes'];
        if (quotes is Map) {
          onMarketQuotes(
            Map<String, Object?>.from(quotes),
            payload['mode']?.toString() == 'snapshot',
          );
        }
        return;
      case 'wallet.balances.refresh.completed':
        if (context == null ||
            payload['walletId'] != context.walletId ||
            payload['network'] != context.network) {
          return;
        }
        final job = payload['job'];
        if (job is Map) {
          onWalletRefreshCompleted?.call(
            context.walletId,
            context.network,
            Map<String, Object?>.from(job),
          );
        }
        return;
      case 'wallet.balances.snapshot':
      case 'wallet.balances.updated':
        final walletId = payload['walletId']?.toString(),
            network = payload['network']?.toString();
        if (context == null ||
            walletId == null ||
            network == null ||
            walletId != context.walletId ||
            network != context.network) {
          return;
        }
        final values = payload['balances'];
        final balances = values is List
            ? values
                  .whereType<Map<Object?, Object?>>()
                  .map(
                    (item) => WalletAssetBalanceRecord.fromJson(
                      Map<String, Object?>.from(item),
                    ),
                  )
                  .toList(growable: false)
            : const <WalletAssetBalanceRecord>[];
        onWalletBalances(
          payload['eventId']?.toString() ?? envelope['id']?.toString(),
          walletId,
          network,
          payload['chainCode']?.toString(),
          balances,
        );
        return;
      case 'system.subscription.updated':
        final accepted =
            (payload['accepted'] as List?)?.map((e) => e.toString()).toList() ??
            const [];
        final rejected =
            (payload['rejected'] as List?)?.map((e) => e.toString()).toList() ??
            const [];
        if (accepted.contains('wallet.balances')) {
          if (_walletSubscribed?.isCompleted == false) {
            _walletSubscribed!.complete();
          }
          _lastSubscribedScope = '${context?.walletId}:${context?.network}';
          _balanceRetryAttempt = 0;
        } else if (rejected.contains('wallet.balances')) {
          _scheduleBalanceRetry();
        }
        return;
    }
  }

  Map<String, Object?>? _decode(String text) {
    try {
      final value = jsonDecode(text);
      return value is Map ? Map<String, Object?>.from(value) : null;
    } catch (error) {
      AppLogger.error('Invalid realtime message', error: error);
      return null;
    }
  }

  void _clearAndReconnect(WebSocketChannel channel) {
    if (!identical(_channel, channel)) return;
    _subscription?.cancel();
    _channel = null;
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!_shouldBeConnected) return;
    final delay =
        min(30000, 1000 * (1 << min(_reconnectAttempt, 5))) +
        Random().nextInt(750);
    _reconnectAttempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delay), _openSocket);
  }

  void _scheduleBalanceRetry() {
    if (!_shouldBeConnected || _balanceRetryAttempt >= 3) return;
    _balanceRetryAttempt++;
    Timer(Duration(seconds: _balanceRetryAttempt), refreshSubscriptions);
  }

  static String _requestId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';

  static RealtimeWalletContext? _freshWalletContext(
    RealtimeWalletContext? context,
  ) {
    if (context == null) return null;
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final input = context.network + timestamp + context.walletId + authKey;
    final token = sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
    return RealtimeWalletContext(
      walletId: context.walletId,
      network: context.network,
      timestamp: timestamp,
      token: token,
    );
  }
}
