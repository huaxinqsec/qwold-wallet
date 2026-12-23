import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/earn/application/solana_staking_provider.dart';
import 'package:qwold/features/earn/data/solana_staking_client.dart';
import 'package:qwold/features/earn/domain/solana_staking.dart';
import 'package:qwold/features/earn/presentation/solana_staking_action_screen.dart';
import 'package:qwold/features/earn/presentation/solana_staking_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const owner = '11111111111111111111111111111111';
const vote = 'Vote111111111111111111111111111111111111111';
const wallet = SolanaStakingWallet(
  walletId: 'sol-wallet',
  network: 'testnet',
  owner: owner,
);

Map<String, dynamic> fixture({bool catalog = true, bool positions = true}) => {
  'owner': owner,
  'network': 'testnet',
  'balanceLamports': '10000000000',
  'epoch': 100,
  'positions': positions
      ? [
          for (final state in ['staking', 'deactivating', 'withdrawable'])
            {
              'stakeAccount': '${state}Account',
              'voteAccount': vote,
              'state': state,
              'canDeactivate': true,
              'balanceLamports': '2002282880',
              'stakeLamports': '2000000000',
              'rentLamports': '2282880',
              'lastEpochRewardLamports': '123456',
            },
        ]
      : <Map<String, Object?>>[],
  'catalog': catalog
      ? {
          'network': 'testnet',
          'minimumLamports': '1000000000',
          'rentLamports': '2282880',
          'epochRemainingSeconds': 3600,
          'validators': [
            {'voteAccount': vote, 'commission': 5, 'estimatedApr': .0499},
          ],
        }
      : null,
};

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.testnet;
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

class _Dark extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
}

class _Storage implements SecureStorage {
  @override
  Future<Uint8List?> read(String key) async =>
      Uint8List.fromList(utf8.encode(jsonEncode({'publicKeyHex': '00' * 32})));
  @override
  Future<void> write(String key, Uint8List value) async {}
  @override
  Future<void> delete(String key) async {}
  @override
  Future<bool> containsKey(String key) async => true;
}

class _Client extends SolanaStakingClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  final requests = <Map<String, Object?>>[];
  String status = 'pending';
  bool fail = false;
  @override
  Future<Map<String, Object?>> request(Map<String, Object?> intent) async {
    requests.add({...intent});
    if (fail) throw StateError('unavailable');
    if (intent['operation'] == 'status') return {'status': status};
    return {
      'action': intent['action'],
      'stakeAccount': 'derived-account',
      'rentLamports': '2282880',
      'transactionFee': '0.000005',
      'networkFee': '0.000005',
      'totalDebit': '2.00228788',
      'expectedAmount': '2.00228288',
      'lastValidBlockHeight': 1000,
      'balanceBefore': '10',
      'transaction': <String, Object?>{},
    };
  }
}

class _Transport implements BlockchainSdkTransport {
  final intents = <Map<Object?, Object?>>[];
  bool reject = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? data, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    expect(handler, 'verifyCommonServerTransaction');
    final intent = data!['intent'] as Map;
    expect(intent['purpose'], 'solanaStake');
    expect(intent['network'], 'testnet');
    expect(intent['senderAddr'], owner);
    expect(intent['publicKey'], '00' * 32);
    intents.add(intent);
    if (reject) throw const FormatException('Tampered server response');
    return {'signDataHex': 'ab' * 32, 'rawTx': <String, Object?>{}};
  }
}

class _Broadcast extends WalletServerBuildClient {
  _Broadcast() : super(baseUri: Uri.parse('https://example.invalid'));
  int calls = 0;
  @override
  Future<Map<String, Object?>> broadcastSignedTransaction({
    required String code,
    required String network,
    required Object signedTx,
    String? chainId,
    String? walletId,
    String? address,
    String? contractAddress,
    double? assetBalanceBefore,
    String? assetBalanceBeforeExact,
    String? requestId,
    String? receiveAsset,
    String? receiveBalanceBefore,
    Map<String, String>? crossChainMonitor,
  }) async {
    calls++;
    expect(code, 'SOLANA');
    expect(network, 'testnet');
    expect(walletId, wallet.walletId);
    expect(address, owner);
    expect(signedTx, 'saved-signed-transaction');
    return {
      'data': {'success': true, 'txid': '2' * 88},
    };
  }
}

Widget app(
  Widget child, {
  TargetPlatform platform = TargetPlatform.iOS,
  double textScale = 1,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: ThemeData(
    platform: platform,
    fontFamily: const bool.fromEnvironment('SOL_STAKING_PREVIEWS')
        ? 'SolPreview'
        : null,
  ),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(textScale),
      viewInsets: viewInsets,
    ),
    child: RepaintBoundary(key: const Key('sol-preview'), child: child),
  ),
);

Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('SOL_STAKING_PREVIEWS')) return;
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/native_wallet/sol_icon.png'),
      tester.element(find.byKey(const Key('sol-preview'))),
    ),
  );
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('sol-preview')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('docs/tasks/sol-staking-$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  sqfliteFfiInit();
  setUpAll(() async {
    if (!const bool.fromEnvironment('SOL_STAKING_PREVIEWS')) return;
    for (final entry in {
      'SolPreview': const String.fromEnvironment('PREVIEW_FONT'),
      'MaterialIcons': const String.fromEnvironment('PREVIEW_ICONS'),
    }.entries) {
      if (entry.value.isEmpty) continue;
      final loader = FontLoader(entry.key)
        ..addFont(
          Future.value(
            ByteData.sublistView(await File(entry.value).readAsBytes()),
          ),
        );
      await loader.load();
    }
  });
  test('SOL amounts retain nine decimals and reject exponent/rounding/negative inputs', () {
    expect(solToLamports('0.000000001'), BigInt.one);
    expect(solFromLamports('1000000001'), '1.000000001');
    expect(solFromLamports('0'), '0');
    for (final value in ['1.0000000001', '-1', 'NaN', '1e9', '1.2.3']) {
      expect(() => solToLamports(value), throwsFormatException);
    }
    final snapshot = SolanaStakingSnapshot.fromJson(fixture());
    expect(snapshot.totalStaked, '6');
    expect(snapshot.positions[0].canUnstake, isTrue);
    expect(snapshot.positions[1].canUnstake, isFalse);
    expect(snapshot.positions[1].canWithdraw, isFalse);
    expect(snapshot.positions[2].canWithdraw, isTrue);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets('dashboard states and theme on $platform light=$light', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final snapshot = SolanaStakingSnapshot.fromJson(fixture());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appThemeProvider.overrideWith(light ? _Light.new : _Dark.new),
              solanaStakingWalletProvider.overrideWith((ref) async => wallet),
              solanaStakingSnapshotProvider.overrideWith(
                (ref) async => snapshot,
              ),
              solanaStakingPublicProvider.overrideWith(
                (ref, section) async => section == 'catalog'
                    ? {'network': 'testnet', 'baseApr': .0499 / .95}
                    : Map<String, Object?>.from(fixture()['catalog'] as Map),
              ),
              solanaStakingCachedPublicProvider.overrideWith(
                (ref, section) async => null,
              ),
              solanaStakingCachedSnapshotProvider.overrideWith(
                (ref) async => null,
              ),
              solanaStakingPendingProvider.overrideWith((ref) async => null),
            ],
            child: app(const SolanaStakingScreen(), platform: platform),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('SOLANA / DEVNET'), findsOneWidget);
        expect(find.text('4.99%'), findsOneWidget);
        expect(find.textContaining('Variable; excludes'), findsOneWidget);
        await capture(tester, '${light ? 'light' : 'dark'}-${platform.name}');
        await tester.scrollUntilVisible(
          find.text('Staking'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Staking'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Unstaking'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Unstaking'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Ready to withdraw'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Ready to withdraw'), findsOneWidget);
        expect(find.text('0.000123456 SOL'), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
  testWidgets(
    'catalog outage keeps withdrawal controls and does not display a made-up rate',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            solanaStakingWalletProvider.overrideWith((ref) async => wallet),
            solanaStakingSnapshotProvider.overrideWith(
              (ref) async =>
                  SolanaStakingSnapshot.fromJson(fixture(catalog: false)),
            ),
            solanaStakingPublicProvider.overrideWith(
              (ref, section) async => throw StateError('unavailable'),
            ),
            solanaStakingCachedPublicProvider.overrideWith(
              (ref, section) async => null,
            ),
            solanaStakingCachedSnapshotProvider.overrideWith(
              (ref) async => null,
            ),
            solanaStakingPendingProvider.overrideWith((ref) async => null),
          ],
          child: app(const SolanaStakingScreen(), textScale: 1.4),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('sol-stake-apr'))).data,
        '—',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('sol-stake-start')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<WalletBottomAction>(
              find.byKey(const Key('sol-stake-start')),
            )
            .onPressed,
        isNull,
      );
      await tester.scrollUntilVisible(
        find.text('Withdraw'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Withdraw'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('balances and validators render before slow APR on $platform', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final rate = Completer<Map<String, Object?>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            solanaStakingWalletProvider.overrideWith((ref) async => wallet),
            solanaStakingSnapshotProvider.overrideWith(
              (ref) async =>
                  SolanaStakingSnapshot.fromJson(fixture(catalog: false)),
            ),
            solanaStakingCachedSnapshotProvider.overrideWith(
              (ref) async => null,
            ),
            solanaStakingPublicProvider.overrideWith((ref, section) async {
              if (section == 'catalog') return rate.future;
              return Map<String, Object?>.from(fixture()['catalog'] as Map);
            }),
            solanaStakingCachedPublicProvider.overrideWith(
              (ref, section) async => null,
            ),
            solanaStakingPendingProvider.overrideWith((ref) async => null),
          ],
          child: app(const SolanaStakingScreen(), platform: platform),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10 SOL'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('sol-stake-apr'))).data,
        '—',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('sol-stake-start')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<WalletBottomAction>(
              find.byKey(const Key('sol-stake-start')),
            )
            .onPressed,
        isNotNull,
      );
      rate.complete({'network': 'testnet', 'baseApr': .06});
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('sol-stake-apr')),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('5.70%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'cached balances remain visible while fresh positions are pending',
    (tester) async {
      final positions = Completer<SolanaStakingSnapshot>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            solanaStakingWalletProvider.overrideWith((ref) async => wallet),
            solanaStakingSnapshotProvider.overrideWith(
              (ref) => positions.future,
            ),
            solanaStakingCachedSnapshotProvider.overrideWith(
              (ref) async => SolanaStakingSnapshot.fromJson(fixture()),
            ),
            solanaStakingPublicProvider.overrideWith(
              (ref, section) async => section == 'catalog'
                  ? {'network': 'testnet', 'baseApr': .0499 / .95}
                  : Map<String, Object?>.from(fixture()['catalog'] as Map),
            ),
            solanaStakingCachedPublicProvider.overrideWith(
              (ref, section) async => null,
            ),
            solanaStakingPendingProvider.overrideWith((ref) async => null),
          ],
          child: app(const SolanaStakingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('10 SOL'), findsOneWidget);
      expect(find.textContaining('Showing recent cached data'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      positions.complete(
        SolanaStakingSnapshot.fromJson({
          ...fixture(),
          'balanceLamports': '9000000000',
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('9 SOL'), findsOneWidget);
      expect(find.textContaining('Showing recent cached data'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('live balances stay visible while the foreground refresh runs', (
    tester,
  ) async {
    final refresh = Completer<SolanaStakingSnapshot>();
    var requests = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          solanaStakingWalletProvider.overrideWith((ref) async => wallet),
          solanaStakingSnapshotProvider.overrideWith((ref) {
            requests++;
            return requests == 1
                ? Future.value(SolanaStakingSnapshot.fromJson(fixture()))
                : refresh.future;
          }),
          solanaStakingCachedSnapshotProvider.overrideWith((ref) async => null),
          solanaStakingPublicProvider.overrideWith(
            (ref, section) async => section == 'catalog'
                ? {'network': 'testnet', 'baseApr': .0499 / .95}
                : Map<String, Object?>.from(fixture()['catalog'] as Map),
          ),
          solanaStakingCachedPublicProvider.overrideWith(
            (ref, section) async => null,
          ),
          solanaStakingPendingProvider.overrideWith((ref) async => null),
        ],
        child: app(const SolanaStakingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10 SOL'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.text('10 SOL'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(requests, 2);
    refresh.complete(SolanaStakingSnapshot.fromJson(fixture()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('APR stays visible while public staking data refreshes', (
    tester,
  ) async {
    final refreshes = {
      for (final section in ['validators', 'catalog', 'parameters'])
        section: Completer<Map<String, Object?>>(),
    };
    final requests = <String, int>{};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          solanaStakingWalletProvider.overrideWith((ref) async => wallet),
          solanaStakingSnapshotProvider.overrideWith(
            (ref) async => SolanaStakingSnapshot.fromJson(fixture()),
          ),
          solanaStakingCachedSnapshotProvider.overrideWith((ref) async => null),
          solanaStakingPublicProvider.overrideWith((ref, section) {
            final count = (requests[section] ?? 0) + 1;
            requests[section] = count;
            if (count > 1) return refreshes[section]!.future;
            return Future.value(
              section == 'catalog'
                  ? {'network': 'testnet', 'baseApr': .0522 / .95}
                  : Map<String, Object?>.from(fixture()['catalog'] as Map),
            );
          }),
          solanaStakingCachedPublicProvider.overrideWith(
            (ref, section) async => null,
          ),
          solanaStakingPendingProvider.overrideWith((ref) async => null),
        ],
        child: app(const SolanaStakingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('5.22%'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.text('5.22%'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    for (final section in refreshes.keys) {
      refreshes[section]!.complete(
        section == 'catalog'
            ? {'network': 'testnet', 'baseApr': .0522 / .95}
            : Map<String, Object?>.from(fixture()['catalog'] as Map),
      );
    }
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets('Aave-style SOL amount card on $platform light=$light', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final db = (await tester.runAsync(
          () => WalletDatabase.open(
            factory: databaseFactoryFfiNoIsolate,
            databasePath: inMemoryDatabasePath,
          ),
        ))!;
        addTearDown(db.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheRepositoryProvider.overrideWith(
                (ref) async => CacheRepository(db.database),
              ),
              appThemeProvider.overrideWith(light ? _Light.new : _Dark.new),
            ],
            child: app(
              SolanaStakingActionScreen(
                wallet: wallet,
                snapshot: SolanaStakingSnapshot.fromJson(
                  fixture(positions: false),
                ),
                action: 'stake',
              ),
              platform: platform,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Wallet balance  10 SOL'), findsOneWidget);
        expect(find.text('How much SOL?'), findsNothing);
        expect(find.byKey(const Key('sol-stake-amount-panel')), findsOneWidget);
        await capture(
          tester,
          'amount-${light ? 'light' : 'dark'}-${platform.name}',
        );
        await tester.tap(find.byKey(const Key('sol-stake-max')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('sol-stake-amount')))
              .controller!
              .text,
          '9.99769712',
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('sol-stake-review')))
              .onPressed,
          isNull,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('sol-stake-validator')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sol-stake-validator')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(shortSolAddress(vote)));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('sol-stake-review')))
              .onPressed,
          isNotNull,
        );
        expect(find.text('4.99%'), findsOneWidget);
        await capture(
          tester,
          'amount-selected-${light ? 'light' : 'dark'}-${platform.name}',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
    testWidgets('SOL amount input fits keyboard and large text on $platform', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = (await tester.runAsync(
        () => WalletDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          databasePath: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheRepositoryProvider.overrideWith(
              (ref) async => CacheRepository(db.database),
            ),
          ],
          child: app(
            SolanaStakingActionScreen(
              wallet: wallet,
              snapshot: SolanaStakingSnapshot.fromJson(
                fixture(positions: false),
              ),
              action: 'stake',
            ),
            platform: platform,
            textScale: 1.4,
            viewInsets: const EdgeInsets.only(bottom: 260),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(find.byKey(const Key('sol-stake-review'))).dy,
        lessThanOrEqualTo(440),
      );
      await tester.enterText(find.byKey(const Key('sol-stake-amount')), '0.5');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('sol-stake-amount-error')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Minimum stake is 1 SOL'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('sol-stake-review')))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final mode in [
    'review',
    'tampered',
    'pending',
    'confirmed',
    'failedStatus',
  ]) {
    testWidgets(
      '$mode flow keeps exact intent and recovers without a second signature',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final db = (await tester.runAsync(() async {
          final db = await WalletDatabase.open(
            factory: databaseFactoryFfiNoIsolate,
            databasePath: inMemoryDatabasePath,
          );
          await WalletRepository(db.database).save(
            WalletRecord(
              id: wallet.walletId,
              cardType: WalletCardType.singleNonce,
              publicKeyHex: '00' * 32,
              createdAt: DateTime.now(),
              isCurrent: true,
            ),
          );
          return db;
        }))!;
        addTearDown(db.close);
        final cache = CacheRepository(db.database);
        final restoring = [
          'pending',
          'confirmed',
          'failedStatus',
        ].contains(mode);
        if (restoring) {
          await tester.runAsync(
            () => cache.put(wallet.pendingKey, {
              'senderAddr': owner,
              'network': 'testnet',
              'action': 'deactivate',
              'txid': '2' * 88,
              'signedTx': 'saved-signed-transaction',
              'lastValidBlockHeight': 1000,
              'balanceBefore': '10',
              'broadcastAccepted': false,
              'status': 'pending',
            }),
          );
        }
        final client = _Client()
          ..status = mode == 'confirmed' ? 'confirmed' : 'pending';
        final transport = _Transport()..reject = mode == 'tampered';
        final broadcaster = _Broadcast();
        if (mode == 'failedStatus') client.fail = true;
        final container = ProviderContainer(
          overrides: [
            walletDatabaseProvider.overrideWith((ref) async => db),
            walletNetworkProvider.overrideWith(_Network.new),
            secureStorageProvider.overrideWithValue(_Storage()),
            solanaStakingWalletProvider.overrideWith((ref) async => wallet),
            solanaStakingClientProvider.overrideWithValue(client),
            blockchainSdkApiProvider.overrideWithValue(
              BlockchainSdkApi(transport),
            ),
            walletServerBuildClientProvider.overrideWithValue(broadcaster),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: app(
              SolanaStakingActionScreen(
                wallet: wallet,
                snapshot: SolanaStakingSnapshot.fromJson(
                  fixture(positions: false),
                ),
                action: 'stake',
              ),
            ),
          ),
        );
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
        if (!restoring) {
          await tester.enterText(
            find.byKey(const Key('sol-stake-amount')),
            '1.0000000001',
          );
          await tester.pump();
          expect(
            tester
                .widget<FilledButton>(find.byKey(const Key('sol-stake-review')))
                .onPressed,
            isNull,
          );
          await tester.enterText(
            find.byKey(const Key('sol-stake-amount')),
            '2',
          );
          await tester.tap(find.byKey(const Key('sol-stake-validator')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(shortSolAddress(vote)));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(const Key('sol-stake-review')));
          await tester.tap(find.byKey(const Key('sol-stake-review')));
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pumpAndSettle();
          expect(client.requests.single['amount'], '2');
          expect(
            client.requests.single['seed'],
            matches(RegExp(r'^stake-[0-9a-f]{26}$')),
          );
          expect(client.requests.single.containsKey('publicKeyHex'), isFalse);
          if (mode == 'tampered') {
            expect(find.byKey(const Key('sol-stake-sign')), findsNothing);
            expect(find.byKey(const Key('sol-stake-error')), findsOneWidget);
          } else {
            expect(find.text('0.00228288 SOL'), findsOneWidget);
            expect(find.text('0.000005 SOL'), findsOneWidget);
            await capture(tester, 'review');
            await tester.scrollUntilVisible(
              find.byKey(const Key('sol-stake-sign')),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byKey(const Key('sol-stake-sign')), findsOneWidget);
          }
        } else {
          expect(find.byKey(const Key('sol-stake-sign')), findsNothing);
          expect(transport.intents, isEmpty);
          expect(
            client.requests.every((r) => r['operation'] == 'status'),
            isTrue,
          );
          if (mode == 'pending') {
            await tester.ensureVisible(
              find.text('Resend original transaction (no signing)'),
            );
            await tester.tap(
              find.text('Resend original transaction (no signing)'),
            );
            await tester.runAsync(
              () async =>
                  Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pumpAndSettle();
            expect(broadcaster.calls, 1);
            final saved = await tester.runAsync(
              () => cache.get(wallet.pendingKey),
            ) as Map;
            expect(saved['signedTx'], 'saved-signed-transaction');
            expect(saved['broadcastAccepted'], isTrue);
          } else if (mode == 'confirmed') {
            expect(find.text('Confirmed on-chain'), findsOneWidget);
            expect(
              find.textContaining('Return to your position'),
              findsOneWidget,
            );
            expect(broadcaster.calls, 0);
          } else {
            expect(
              find.textContaining('Your transaction is saved'),
              findsOneWidget,
            );
            final saved = await tester.runAsync(
              () => cache.get(wallet.pendingKey),
            ) as Map;
            expect(saved['status'], 'pending');
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
