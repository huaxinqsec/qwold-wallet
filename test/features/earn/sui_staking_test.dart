import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/earn/application/sui_staking_provider.dart';
import 'package:qwold/features/earn/data/sui_staking_client.dart';
import 'package:qwold/features/earn/domain/sui_staking.dart';
import 'package:qwold/features/earn/presentation/sui_staking_action_screen.dart';
import 'package:qwold/features/earn/presentation/sui_staking_screen.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const owner =
    '0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const validator =
    '0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const receipt =
    '0xcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
const wallet = SuiStakingWallet(
  walletId: 'sui-wallet',
  network: 'testnet',
  owner: owner,
);
Map<String, dynamic> fixture() => {
  'owner': owner,
  'network': 'testnet',
  'balanceMist': '10000000000',
  'epoch': 100,
  'positions': [
    {
      'stakeObjectId': receipt,
      'poolId': validator,
      'state': 'staking',
      'principalMist': '2000000000',
      'activationEpoch': 99,
      'estimatedRewardMist': '123456',
      'validatorName': 'Example validator',
      'validatorAddress': validator,
    },
  ],
  'catalog': {
    'network': 'testnet',
    'validators': [
      {
        'validatorAddress': validator,
        'name': 'Example validator',
        'commission': 5,
        'estimatedApy': .0123,
      },
    ],
  },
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
    fontFamily: const bool.fromEnvironment('SUI_STAKING_PREVIEWS')
        ? 'SuiPreview'
        : null,
  ),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(textScale),
      viewInsets: viewInsets,
    ),
    child: RepaintBoundary(key: const Key('sui-preview'), child: child),
  ),
);

class _Client extends SuiStakingClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  final requests = <Map<String, Object?>>[];
  String status = 'pending';
  @override
  Future<Map<String, Object?>> request(Map<String, Object?> i) async {
    requests.add({...i});
    if (i['operation'] == 'status') return {'status': status};
    return {
      'action': i['action'],
      'transactionFee': '0.05',
      'networkFee': '0.05',
      'estimatedGas': '0.002',
      'totalDebit': '2.05',
      'expectedAmount': '2.000123456',
      'expirationEpoch': '101',
      'balanceBefore': '10',
      'txid': '2' * 44,
      'stakeObjectId': receipt,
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
    final i = data!['intent'] as Map;
    expect(i['purpose'], 'suiStake');
    expect(i['code'], 'SUI');
    expect(i['network'], 'testnet');
    expect(i['senderAddr'], owner);
    intents.add(i);
    if (reject) throw const FormatException('Tampered');
    return {'signDataHex': 'ab' * 32, 'rawTx': <String, Object?>{}};
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    if (const bool.fromEnvironment('SUI_STAKING_PREVIEWS')) {
      for (final e in {
        'SuiPreview': const String.fromEnvironment('PREVIEW_FONT'),
        'MaterialIcons': const String.fromEnvironment('PREVIEW_ICONS'),
      }.entries) {
        if (e.value.isEmpty) continue;
        final loader = FontLoader(e.key)
          ..addFont(
            Future.value(
              ByteData.sublistView(await File(e.value).readAsBytes()),
            ),
          );
        await loader.load();
      }
    }
  });
  test('SUI precision and independent wallet/network cache keys', () {
    expect(suiToMist('0.000000001'), BigInt.one);
    expect(suiFromMist('9007199254740993'), '9007199.254740993');
    for (final v in ['1e3', '-1', '1.0000000001', 'NaN']) {
      expect(() => suiToMist(v), throwsFormatException);
    }
    expect(SuiStakingSnapshot.fromJson(fixture()).totalStaked, '2');
    expect(
      wallet.pendingKey,
      isNot(
        const SuiStakingWallet(
          walletId: 'sui-wallet',
          network: 'mainnet',
          owner: owner,
        ).pendingKey,
      ),
    );
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      testWidgets(
        'SUI amount panel, Max, validator and verified review $platform light=$light',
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
          final client = _Client(), transport = _Transport();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                walletDatabaseProvider.overrideWith((ref) async => db),
                walletNetworkProvider.overrideWith(_Network.new),
                appThemeProvider.overrideWith(light ? _Light.new : _Dark.new),
                secureStorageProvider.overrideWithValue(_Storage()),
                suiStakingWalletProvider.overrideWith((ref) async => wallet),
                suiStakingClientProvider.overrideWithValue(client),
                blockchainSdkApiProvider.overrideWithValue(
                  BlockchainSdkApi(transport),
                ),
              ],
              child: app(
                SuiStakingActionScreen(
                  wallet: wallet,
                  snapshot: SuiStakingSnapshot.fromJson(fixture()),
                  action: 'stake',
                ),
                platform: platform,
              ),
            ),
          );
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('sui-stake-amount-panel')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<Material>(
                  find.byKey(const Key('sui-stake-amount-panel')),
                )
                .color,
            light ? Colors.white : const Color(0xFF181818),
          );
          await tester.enterText(
            find.byKey(const Key('sui-stake-amount')),
            '1.0000000001',
          );
          await tester.pump();
          expect(
            find.byKey(const Key('sui-stake-amount-error')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const Key('sui-stake-max')));
          await tester.pump();
          expect(
            tester
                .widget<TextField>(find.byKey(const Key('sui-stake-amount')))
                .controller!
                .text,
            '9.95',
          );
          await tester.enterText(
            find.byKey(const Key('sui-stake-amount')),
            '2',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('sui-stake-validator')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Example validator').last);
          await tester.pumpAndSettle();
          if (const bool.fromEnvironment('SUI_STAKING_PREVIEWS')) {
            await tester.runAsync(() async {
              await precacheImage(
                const AssetImage('assets/native_wallet/sui_icon.png'),
                tester.element(find.byKey(const Key('sui-preview'))),
              );
            });
            await tester.pumpAndSettle();
            await tester.runAsync(() async {
              final image = await tester
                  .renderObject<RenderRepaintBoundary>(
                    find.byKey(const Key('sui-preview')),
                  )
                  .toImage(pixelRatio: 2);
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                'docs/tasks/sui-staking-amount-${light ? 'light' : 'dark'}-${platform.name}.png',
              ).writeAsBytes(png!.buffer.asUint8List());
              image.dispose();
            });
          }
          await tester.tap(find.byKey(const Key('sui-stake-review')));
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pumpAndSettle();
          expect(transport.intents.single['validatorAddress'], validator);
          expect(transport.intents.single['amount'], '2');
          expect(find.text('Gas budget limit'), findsOneWidget);
          expect(find.text('Estimated gas'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.byKey(const Key('sui-stake-sign')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.byKey(const Key('sui-stake-sign')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
    testWidgets('slow APY/rewards do not block balances or staking $platform', (
      tester,
    ) async {
      final rate = Completer<Map<String, Object?>>(),
          rewards = Completer<Map<String, Object?>?>();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            suiStakingWalletProvider.overrideWith((ref) async => wallet),
            suiStakingSnapshotProvider.overrideWith(
              (ref) async => SuiStakingSnapshot.fromJson(fixture()),
            ),
            suiStakingCachedSnapshotProvider.overrideWith((ref) async => null),
            suiStakingCachedPublicProvider.overrideWith(
              (ref, section) async => null,
            ),
            suiStakingPublicProvider.overrideWith(
              (ref, section) async => section == 'catalog'
                  ? rate.future
                  : Map<String, Object?>.from(fixture()['catalog'] as Map),
            ),
            suiStakingRewardsProvider.overrideWith((ref) => rewards.future),
            suiStakingPendingProvider.overrideWith((ref) async => null),
          ],
          child: app(const SuiStakingScreen(), platform: platform),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('10 SUI'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('sui-staking-apy'))).data,
        '—',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('sui-staking-start')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<WalletBottomAction>(
              find.byKey(const Key('sui-staking-start')),
            )
            .onPressed,
        isNotNull,
      );
      rate.complete(Map<String, Object?>.from(fixture()['catalog'] as Map));
      rewards.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('1.23%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('APY stays visible while public staking data refreshes', (
    tester,
  ) async {
    final refresh = Completer<Map<String, Object?>>();
    var catalogRequests = 0;
    final container = ProviderContainer(
      overrides: [
        suiStakingWalletProvider.overrideWith((ref) async => wallet),
        suiStakingSnapshotProvider.overrideWith(
          (ref) async => SuiStakingSnapshot.fromJson(fixture()),
        ),
        suiStakingCachedSnapshotProvider.overrideWith((ref) async => null),
        suiStakingCachedPublicProvider.overrideWith(
          (ref, section) async => null,
        ),
        suiStakingPublicProvider.overrideWith((ref, section) {
          if (section != 'catalog') {
            return Future.value(
              Map<String, Object?>.from(fixture()['catalog'] as Map),
            );
          }
          catalogRequests++;
          return catalogRequests == 1
              ? Future.value(
                  Map<String, Object?>.from(fixture()['catalog'] as Map),
                )
              : refresh.future;
        }),
        suiStakingRewardsProvider.overrideWith((ref) async => null),
        suiStakingPendingProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: app(const SuiStakingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1.23%'), findsOneWidget);

    container.invalidate(suiStakingPublicProvider('catalog'));
    await tester.pump();

    expect(find.text('1.23%'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(catalogRequests, 2);
    refresh.complete(Map<String, Object?>.from(fixture()['catalog'] as Map));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final mode in ['withdraw', 'tampered', 'restore', 'missing']) {
    testWidgets('redemption and durable recovery: $mode', (tester) async {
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
      if (mode == 'restore') {
        await tester.runAsync(
          () => CacheRepository(db.database).put(wallet.pendingKey, {
            'senderAddr': owner,
            'network': 'testnet',
            'action': 'withdraw',
            'txid': '2' * 44,
            'signedTx': <String, Object?>{},
            'expirationEpoch': '101',
            'status': 'pending',
            'broadcastAccepted': true,
          }),
        );
      }
      final client = _Client()..status = 'confirmed',
          transport = _Transport()..reject = mode == 'tampered';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletDatabaseProvider.overrideWith((ref) async => db),
            walletNetworkProvider.overrideWith(_Network.new),
            secureStorageProvider.overrideWithValue(_Storage()),
            suiStakingWalletProvider.overrideWith((ref) async => wallet),
            suiStakingClientProvider.overrideWithValue(client),
            blockchainSdkApiProvider.overrideWithValue(
              BlockchainSdkApi(transport),
            ),
            suiStakingSnapshotProvider.overrideWith(
              (ref) async => SuiStakingSnapshot.fromJson(fixture()),
            ),
          ],
          child: app(
            SuiStakingActionScreen(
              wallet: wallet,
              snapshot: SuiStakingSnapshot.fromJson(fixture()),
              action: 'withdraw',
              position: mode == 'missing'
                  ? null
                  : SuiStakingSnapshot.fromJson(fixture()).positions.single,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
      if (mode == 'missing') {
        expect(
          find.text('Position unavailable. Go back and refresh.'),
          findsOneWidget,
        );
        expect(transport.intents, isEmpty);
      } else if (mode == 'restore') {
        expect(find.text('Confirmed on-chain'), findsOneWidget);
        expect(transport.intents, isEmpty);
        expect(client.requests.single['expirationEpoch'], '101');
      } else {
        await tester.tap(find.byKey(const Key('sui-stake-review')));
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pumpAndSettle();
        expect(transport.intents.single['stakeObjectId'], receipt);
        expect(transport.intents.single['principalMist'], '2000000000');
        if (mode == 'tampered') {
          expect(find.byKey(const Key('sui-stake-error')), findsOneWidget);
          expect(find.byKey(const Key('sui-stake-sign')), findsNothing);
        } else {
          expect(find.text('2.000123456 SUI'), findsOneWidget);
          expect(find.text('Expected return, before gas'), findsOneWidget);
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
