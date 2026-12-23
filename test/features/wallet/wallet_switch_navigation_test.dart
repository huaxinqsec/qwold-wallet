import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/presentation/swap_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_shell_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../core/wallet/wallet_session_test.dart'
    show MemorySecrets, MainnetSelection;

class _App extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: ref.watch(appRouterProvider),
  );
}

class _Catalog implements NetworkCatalogRepository {
  @override
  Future<List<Map<String, dynamic>>> load({bool forceRefresh = false}) async =>
      [];
  @override
  Future<List<Map<String, dynamic>>> loadCached() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NetworkSelection implements NetworkSelectionRepository {
  @override
  Future<WalletNetwork> getCurrent() async => WalletNetwork.mainnet;
  @override
  Future<void> select(WalletNetwork network) async {}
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
}

void main() {
  testWidgets(
    'switching drops the old wallet navigation and shows the new identity',
    (tester) async {
      sqfliteFfiInit();
      final db = await tester.runAsync(
        () => WalletDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        ),
      );
      final repository = WalletRepository(db!.database);
      final secrets = MemorySecrets();
      await tester.runAsync(() async {
        for (final id in ['A', 'B']) {
          await repository.save(
            WalletRecord(
              id: id,
              name: 'Wallet $id',
              cardType: WalletCardType.singleNonce,
              publicKeyHex: id,
              createdAt: DateTime(2026),
            ),
          );
          await secrets.write('wallet-secrets-v1:$id', Uint8List.fromList([1]));
        }
        await repository.setCurrent('A');
      });
      final container = ProviderContainer(
        overrides: [
          walletDatabaseProvider.overrideWith((ref) async => db),
          walletNetworkProvider.overrideWith(MainnetSelection.new),
          networkSelectionRepositoryProvider.overrideWithValue(
            _NetworkSelection(),
          ),
          secureStorageProvider.overrideWithValue(secrets),
          networkCatalogRepositoryProvider.overrideWith(
            (ref) async => _Catalog(),
          ),
          realtimeWebSocketClientProvider.overrideWithValue(_Realtime()),
        ],
      );
      container.read(appRouterProvider).go(AppRoutes.wallets);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: _App()),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WalletManagementScreen), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('walletNameField')),
        'Daily wallet',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(
        (await tester.runAsync(() => repository.getById('A')))?.name,
        'Daily wallet',
      );
      await tester.tap(find.byKey(const ValueKey('selectWallet:B')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(WalletShellScreen), findsOneWidget);
      expect(find.byType(WalletManagementScreen), findsNothing);
      expect(find.text('Wallet B'), findsOneWidget);
      expect(container.read(appRouterProvider).canPop(), isFalse);
      expect((await tester.runAsync(repository.getCurrent))?.id, 'B');
      final swapFinder = find.byType(SwapScreen, skipOffstage: false);
      final oldSwap = tester.state(swapFinder);
      await tester.runAsync(
        () => container
            .read(walletNetworkProvider.notifier)
            .select(WalletNetwork.testnet),
      );
      await tester.pump();
      expect(tester.state(swapFinder), isNot(same(oldSwap)));
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(db.close);
    },
  );
}
