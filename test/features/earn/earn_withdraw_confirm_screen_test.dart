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
import 'package:qwold/features/earn/application/earn_withdraw_pending.dart';
import 'package:qwold/features/earn/data/earn_withdraw_client.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_confirm_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'earn_positions_test.dart' show owner, positionJson;

class _Network extends WalletNetworkController {
  @override
  WalletNetwork build() => WalletNetwork.mainnet;
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

class _Storage implements SecureStorage {
  @override
  Future<Uint8List?> read(String key) async => Uint8List.fromList(
    utf8.encode(jsonEncode({'secp256k1PublicKeyHex': 'public'})),
  );
  @override
  Future<void> write(String key, Uint8List value) async {}
  @override
  Future<void> delete(String key) async {}
  @override
  Future<bool> containsKey(String key) async => true;
}

class _Transport implements BlockchainSdkTransport {
  _Transport(this.chainId);
  final int chainId;
  final calls = <Map<String, Object?>>[];
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    expect(handler, 'verifyCommonServerTransaction');
    final intent = request!['intent'] as Map;
    expect(intent['purpose'], 'aaveWithdraw');
    expect(intent['action'], 'withdraw');
    expect(intent['chainId'], chainId.toString());
    expect(intent['receiverAddr'], owner);
    expect(intent['amount'], '5');
    calls.add(request);
    return {
      'rawTx': {'signDataHex': 'ab' * 32},
      'signDataHex': 'ab' * 32,
    };
  }
}

class _Client extends EarnWithdrawClient {
  _Client() : super(Uri.parse('https://example.invalid'));
  bool fail = false;
  String status = 'pending';
  String fee = '0.00012';
  String expectedAmount = '5';
  final operations = <String>[];
  @override
  Future<Map<String, Object?>> request(Map<String, Object?> intent) async {
    operations.add(intent['operation'].toString());
    if (fail) throw StateError('RPC unavailable');
    if (intent['operation'] == 'status') {
      return {'status': status, 'amount': '5'};
    }
    return {
      'action': 'withdraw',
      'networkFee': fee,
      'transactionFee': fee,
      'nativeSymbol': 'BNB',
      'expectedAmount': expectedAmount,
      'remainingBalance': '0',
      'assetBalanceBefore': '7.25',
      'transaction': <String, Object?>{},
    };
  }
}

class _Broadcast extends WalletServerBuildClient {
  _Broadcast() : super(baseUri: Uri.parse('https://example.invalid'));
  bool mismatch = false;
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
  }) async => {'txid': '0x${(mismatch ? 'aa' : 'cd') * 32}'};
}

void main() {
  sqfliteFfiInit();
  setUpAll(() async {
    if (const bool.fromEnvironment('WITHDRAW_PREVIEWS')) {
      for (final font in {
        'WithdrawPreview': const String.fromEnvironment('PREVIEW_FONT'),
        'MaterialIcons': const String.fromEnvironment('PREVIEW_ICONS'),
      }.entries) {
        final loader = FontLoader(font.key);
        loader.addFont(
          Future.value(
            ByteData.sublistView(await File(font.value).readAsBytes()),
          ),
        );
        await loader.load();
      }
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final light in [false, true]) {
      for (final chainId in [1, 56]) {
        testWidgets(
          'withdraw review, fee reconfirmation and pending recovery chain=$chainId $platform light=$light',
          (tester) async {
            final json = positionJson();
            if (chainId == 1) {
              (json['asset'] as Map).addAll(<String, Object>{
                'networkId': 1,
                'market': 'AaveV3EthereumHorizon',
                'marketAddress': '0xAe05Cd22df81871bc7cC2a04BeCfb516bFe332C8',
                'address': '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
              });
              json['decimals'] = 6;
              json['networkName'] = 'Ethereum';
            }
            final position = EarnPosition.fromJson(json);
            final db = (await tester.runAsync(() async {
              final db = await WalletDatabase.open(
                factory: databaseFactoryFfiNoIsolate,
                databasePath: inMemoryDatabasePath,
              );
              await WalletRepository(db.database).save(
                WalletRecord(
                  id: 'wallet',
                  cardType: WalletCardType.singleNonce,
                  publicKeyHex: 'public',
                  createdAt: DateTime.now(),
                  isCurrent: true,
                ),
              );
              await AddressRepository(db.database).upsert(
                AddressRecord(
                  walletId: 'wallet',
                  tokenCode: 'EVM',
                  network: WalletNetwork.mainnet,
                  address: owner,
                  addressType: AddressType.defaultAddress,
                ),
              );
              return db;
            }))!;
            addTearDown(db.close);
            final client = _Client()..fail = true;
            final transport = _Transport(chainId);
            final broadcaster = _Broadcast();
            final container = ProviderContainer(
              overrides: [
                walletDatabaseProvider.overrideWith((ref) async => db),
                walletNetworkProvider.overrideWith(_Network.new),
                if (light) appThemeProvider.overrideWith(_Light.new),
                secureStorageProvider.overrideWithValue(_Storage()),
                blockchainSdkApiProvider.overrideWithValue(
                  BlockchainSdkApi(transport),
                ),
                earnWithdrawClientProvider.overrideWithValue(client),
                walletServerBuildClientProvider.overrideWithValue(broadcaster),
              ],
            );
            addTearDown(container.dispose);
            await tester.binding.setSurfaceSize(const Size(320, 740));
            addTearDown(() => tester.binding.setSurfaceSize(null));
            final boundary = GlobalKey();
            var preview = false;
            var allMode = true;
            Future<void> settle() async {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 60)),
              );
              await tester.pump(const Duration(milliseconds: 250));
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 60)),
              );
              await tester.pump(const Duration(milliseconds: 250));
            }

            final navigatorKey = GlobalKey<NavigatorState>();
            late Future<bool?> completion;
            Future<void> open() async {
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: MaterialApp(
                    navigatorKey: navigatorKey,
                    theme: ThemeData(
                      platform: platform,
                      fontFamily:
                          const bool.fromEnvironment('WITHDRAW_PREVIEWS')
                          ? 'WithdrawPreview'
                          : null,
                    ),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(preview ? 1 : 1.6),
                      ),
                      child: child!,
                    ),
                    home: const Scaffold(body: Text('positions-entry')),
                  ),
                ),
              );
              completion = navigatorKey.currentState!.push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => RepaintBoundary(
                    key: boundary,
                    child: EarnWithdrawConfirmScreen(
                      walletId: 'wallet',
                      position: position,
                      amount: '5',
                      withdrawAll: allMode,
                    ),
                  ),
                ),
              );
              await settle();
            }

            await open();
            expect(transport.calls, isEmpty);
            client.fail = false;
            await tester.tap(find.byKey(const Key('earn-withdraw-confirm')));
            await settle();
            expect(transport.calls.length, 1);
            expect(
              (transport.calls.single['intent'] as Map)['withdrawAll'],
              true,
            );
            expect(find.text('确认并贴卡签名'), findsOneWidget);
            if (const bool.fromEnvironment('WITHDRAW_PREVIEWS') &&
                platform == TargetPlatform.iOS) {
              preview = true;
              client.expectedAmount = '7.373325927512121127';
              await tester.binding.setSurfaceSize(const Size(390, 844));
              await tester.pumpWidget(const SizedBox.shrink());
              await open();
              await tester.runAsync(() async {
                final image =
                    await (boundary.currentContext!.findRenderObject()
                            as RenderRepaintBoundary)
                        .toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(
                  'docs/tasks/withdraw-fix-${light ? 'light' : 'dark'}.png',
                ).writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
              preview = false;
              client.expectedAmount = '5';
              await tester.binding.setSurfaceSize(const Size(320, 740));
              await tester.pumpWidget(const SizedBox.shrink());
              await open();
            }
            // A fee increase must return to review without opening PIN or NFC.
            client.fee = '0.00024';
            await tester.tap(find.byKey(const Key('earn-withdraw-confirm')));
            await settle();
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-withdraw-error')),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('网络费或预计到账金额已变化，请核对后再次确认。'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            final cache = await container.read(cacheRepositoryProvider.future);
            final key = earnWithdrawCacheKey('wallet', position);
            await cache.put(key, {
              'amount': '5',
              'senderAddr': owner,
              'decimals': position.decimals,
              'action': 'withdraw',
              'withdrawAll': true,
              'position': position.toJson(),
              'txid': '0x${'ab' * 32}',
              'signedTx': '0x1234',
              'broadcastAccepted': true,
            });
            expect(
              (await container.read(
                earnPendingWithdrawalsProvider('wallet').future,
              )).length,
              1,
            );
            final before = transport.calls.length;
            allMode = false; // Recover the persisted mode, independent of entry-page defaults.
            await open();
            // Accepted submissions render immediately without awaiting an RPC read.
            final previousStatusCalls = client.operations
                .where((op) => op == 'status')
                .length;
            expect(previousStatusCalls, 0);
            expect(find.text('提取已提交'), findsOneWidget);
            expect(find.text('资产已返回本钱包'), findsNothing);
            expect(find.byType(LinearProgressIndicator), findsNothing);
            expect(find.text('完成'), findsOneWidget);
            expect(find.text('查询确认状态'), findsNothing);
            expect(
              find.byKey(const Key('earn-withdraw-rebroadcast')),
              findsNothing,
            );
            expect(
              transport.calls.length,
              before,
            ); // No new construction or signature on recovery.
            // A transient status error must keep automatic tracking alive.
            client.fail = true;
            await tester.pump(const Duration(seconds: 4));
            await settle();
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-withdraw-error')),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(
              find.byKey(const Key('earn-withdraw-error')),
              findsOneWidget,
            );
            final pollsBeforeRecovery = client.operations.length;
            client.fail = false;
            await tester.pump(const Duration(seconds: 4));
            await settle();
            expect(client.operations.length, greaterThan(pollsBeforeRecovery));
            expect(find.byKey(const Key('earn-withdraw-error')), findsNothing);
            expect(find.text('提取成功'), findsNothing);
            // No tap: the next automatic poll must reveal the success result.
            client.status = 'confirmed';
            await tester.pump(const Duration(seconds: 4));
            await settle();
            expect(
              find.byKey(const Key('earn-withdraw-success-screen')),
              findsOneWidget,
            );
            expect(find.text('提取成功'), findsOneWidget);
            expect(find.text('实际到账'), findsOneWidget);
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-withdraw-explorer')),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(
              find.byKey(const Key('earn-withdraw-explorer')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('earn-withdraw-confirm')),
              findsNothing,
            );
            expect(
              find.byKey(const Key('earn-withdraw-rebroadcast')),
              findsNothing,
            );
            final completedOperations = client.operations.length;
            await tester.pump(const Duration(seconds: 8));
            await settle();
            expect(client.operations.length, completedOperations);
            expect(find.text('完成'), findsOneWidget);
            expect(await cache.get(key), isNull);
            expect(transport.calls.length, before);
            expect(tester.takeException(), isNull);
            if (platform == TargetPlatform.android) {
              await tester.binding.handlePopRoute();
            } else if (light) {
              await tester.tap(find.byKey(const Key('walletBackButton')));
            } else {
              await tester.tap(find.byKey(const Key('earn-withdraw-done')));
            }
            await settle();
            expect(await completion, true);
            expect(find.text('positions-entry'), findsOneWidget);
            await tester.pumpWidget(const SizedBox.shrink());
            await cache.put(key, {
              'amount': '5',
              'senderAddr': owner,
              'decimals': position.decimals,
              'action': 'withdraw',
              'withdrawAll': true,
              'position': position.toJson(),
              'txid': '0x${'cd' * 32}',
              'signedTx': '0x1234',
            });
            client.status = 'pending';
            client.fail = true;
            await open();
            expect(find.text('提取成功'), findsNothing);
            expect(await cache.get(key), isNotNull);
            client.fail = false;
            broadcaster.mismatch = true;
            final statusCalls = client.operations.length;
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-withdraw-rebroadcast')),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            await Scrollable.ensureVisible(
              tester.element(
                find.byKey(const Key('earn-withdraw-rebroadcast')),
              ),
              alignment: 0.5,
            );
            await tester.pump();
            await tester.tap(
              find.byKey(const Key('earn-withdraw-rebroadcast')),
            );
            await settle();
            expect(
              client.operations.length,
              statusCalls + 1,
            ); // Pre-broadcast recovery check only.
            expect(find.text('提取已提交'), findsNothing);
            expect(
              (await cache.get(key) as Map)['broadcastAccepted'],
              isNot(true),
            );
            broadcaster.mismatch = false;
            await Scrollable.ensureVisible(
              tester.element(
                find.byKey(const Key('earn-withdraw-rebroadcast')),
              ),
              alignment: 0.5,
            );
            await tester.pump();
            await tester.tap(
              find.byKey(const Key('earn-withdraw-rebroadcast')),
            );
            await settle();
            expect(find.text('提取已提交'), findsOneWidget);
            expect(find.text('提取成功'), findsNothing);
            expect(find.byType(LinearProgressIndicator), findsNothing);
            expect((await cache.get(key) as Map)['broadcastAccepted'], true);
            client.status = 'reverted';
            await tester.pump(const Duration(seconds: 4));
            await settle();
            expect(find.text('完成'), findsNothing);
            expect(find.text('重新查询'), findsOneWidget);
            expect(await cache.get(key), isNull);
            expect(transport.calls.length, before);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            // Once the detail is closed, My Earn's tracker persists both terminal
            // outcomes without requiring another signature or an open detail page.
            for (final terminal in ['confirmed', 'reverted']) {
              await cache.put(key, {
                'amount': '5',
                'senderAddr': owner,
                'decimals': position.decimals,
                'withdrawAll': true,
                'position': position.toJson(),
                'txid': '0x${'ef' * 32}',
                'signedTx': '0x1234',
                'broadcastAccepted': true,
              });
              container.invalidate(earnPendingWithdrawalsProvider('wallet'));
              client.status = terminal;
              final subscription = container.listen(
                earnWithdrawalTrackingProvider('wallet'),
                (_, _) {},
              );
              await settle();
              await settle();
              expect((await cache.get(key) as Map)['status'], terminal);
              subscription.close();
              container.invalidate(earnWithdrawalTrackingProvider('wallet'));
              await settle();
            }
          },
        );
      }
    }
  }
}
