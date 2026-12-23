import 'dart:async';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('wallet assets page keeps its primary structure', (tester) async {
    final pendingDatabase = Completer<WalletDatabase>();
    final realtime = _NoopRealtimeWebSocketClient();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) => pendingDatabase.future),
          realtimeWebSocketClientProvider.overrideWithValue(realtime),
        ],
        child: MaterialApp(home: Scaffold(body: WalletAssetsScreen())),
      ),
    );
    expect(find.text('Qwold'), findsOneWidget);
    expect(find.text('总资产'), findsOneWidget);
    expect(find.text('发送'), findsOneWidget);
    expect(find.text('接收'), findsOneWidget);
    expect(find.text('我的资产'), findsOneWidget);
    realtime.disconnect();
  });
}

class _NoopRealtimeWebSocketClient extends RealtimeWebSocketClient {
  _NoopRealtimeWebSocketClient()
    : super(
        config: AppConfig.fromEnvironment(),
        walletContextProvider: () => null,
        onMarketQuotes: (_, _) {},
        onWalletBalances: (_, _, _, _, _) {},
      );

  @override
  void connect() {}

  @override
  void disconnect() {}
}
