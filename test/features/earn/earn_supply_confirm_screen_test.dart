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
import 'package:qwold/features/earn/application/earn_supply_pending.dart';
import 'package:qwold/features/earn/data/earn_supply_client.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/presentation/earn_supply_confirm_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'earn_deposit_balance_test.dart' as fixtures show asset;
import 'earn_deposit_balance_test.dart' show record, owner;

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
  _Transport(this.asset);
  final EarnAsset asset;
  final calls = <String>[];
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
    calls.add(handler);
    expect(handler, 'verifyCommonServerTransaction');
    final intent = request!['intent'] as Map;
    expect(intent['purpose'], 'aaveSupply');
    expect(intent['chainId'], asset.networkId.toString());
    expect(intent['marketAddress'], asset.marketAddress);
    expect(intent['contractAddress'], asset.address);
    expect(intent['amount'], '5');
    return {
      'rawTx': {'signDataHex': 'ab' * 32},
      'signDataHex': 'ab' * 32,
    };
  }
}

class _Client extends EarnSupplyClient {
  _Client(this.chainId) : super(Uri.parse('https://example.invalid'));
  final int chainId;
  String action = 'approval';
  bool fail = false;
  String status = 'pending';
  final operations = <String>[];
  @override
  Future<Map<String, Object?>> request(Map<String, Object?> intent) async {
    operations.add(intent['operation'].toString());
    if (fail) throw StateError('RPC unavailable');
    if (intent['operation'] == 'status') return {'status': status};
    return {
      'action': action,
      'networkFee': '0.00012',
      'transactionFee': '0.00012',
      'nativeSymbol': chainId == 1 ? 'ETH' : 'BNB',
      'assetBalanceBefore': '7.25',
      'transaction': <String, Object?>{},
    };
  }
}

class _Broadcast extends WalletServerBuildClient {
  _Broadcast() : super(baseUri: Uri.parse('https://example.invalid'));
  bool fail = false;
  bool mismatch = false;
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
    if (fail) throw TimeoutException('Broadcast timed out');
    return {'txid': '0x${(mismatch ? 'aa' : 'cd') * 32}'};
  }
}

void main() {
  sqfliteFfiInit();
  setUpAll(() async {
    if (const bool.fromEnvironment('SUPPLY_PREVIEWS')) {
      for (final font in {
        'SupplyPreview': const String.fromEnvironment('PREVIEW_FONT'),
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
          'supply keeps approval separate and completes asynchronously after acceptance chain=$chainId on $platform light=$light',
          (tester) async {
            final asset = EarnAsset.fromJson({
              ...fixtures.asset.toJson(),
              if (chainId == 1) ...{
                'networkId': 1,
                'market': 'AaveV3EthereumHorizon',
                'marketAddress': '0xAe05Cd22df81871bc7cC2a04BeCfb516bFe332C8',
                'address': '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
              },
            });
            final balance = chainId == 56
                ? record()
                : WalletAssetBalanceRecord(
                    chainCode: 'ETH',
                    network: 'mainnet',
                    address: owner,
                    assetType: 'TOKEN',
                    symbol: 'USDC',
                    balance: '7.25',
                    status: 'SUCCESS',
                    contractAddress: asset.address,
                    chainId: '1',
                    decimals: 6,
                  );
            final nativeSymbol = chainId == 1 ? 'ETH' : 'BNB';
            final persistedAmount = chainId == 1 ? '3.500001' : '3.50000001';
            final database = (await tester.runAsync(() async {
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
            addTearDown(database.close);
            final client = _Client(chainId)..fail = true;
            final transport = _Transport(asset);
            final broadcaster = _Broadcast();
            final container = ProviderContainer(
              overrides: [
                if (light) appThemeProvider.overrideWith(_Light.new),
                walletDatabaseProvider.overrideWith((ref) async => database),
                walletNetworkProvider.overrideWith(_Network.new),
                secureStorageProvider.overrideWithValue(_Storage()),
                blockchainSdkApiProvider.overrideWithValue(
                  BlockchainSdkApi(transport),
                ),
                earnSupplyClientProvider.overrideWithValue(client),
                walletServerBuildClientProvider.overrideWithValue(broadcaster),
              ],
            );
            addTearDown(container.dispose);
            await tester.binding.setSurfaceSize(const Size(320, 740));
            addTearDown(() => tester.binding.setSurfaceSize(null));
            EarnSupplyResult? result;
            final preview = ValueNotifier(false);
            addTearDown(preview.dispose);
            Future<void> capture(String name) async {
              if (!const bool.fromEnvironment('SUPPLY_PREVIEWS') ||
                  platform != TargetPlatform.iOS) {
                return;
              }
              await tester.drag(
                find.byType(ListView).first,
                const Offset(0, 3000),
              );
              await tester.pumpAndSettle();
              preview.value = true;
              await tester.binding.setSurfaceSize(const Size(390, 844));
              await tester.pump();
              await tester.pumpAndSettle();
              await tester.runAsync(() async {
                final boundary = tester.renderObject<RenderRepaintBoundary>(
                  find.byKey(const Key('supply-preview')),
                );
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(
                  'docs/tasks/supply-$name-${light ? 'light' : 'dark'}.png',
                ).writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
              preview.value = false;
              await tester.binding.setSurfaceSize(const Size(320, 740));
              await tester.pumpAndSettle();
            }

            Future<void> open() async {
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: MaterialApp(
                    theme: ThemeData(
                      platform: platform,
                      fontFamily: const bool.fromEnvironment('SUPPLY_PREVIEWS')
                          ? 'SupplyPreview'
                          : null,
                    ),
                    builder: (context, child) => ValueListenableBuilder<bool>(
                      valueListenable: preview,
                      builder: (context, compact, _) => MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          disableAnimations: true,
                          textScaler: TextScaler.linear(compact ? 1 : 1.6),
                        ),
                        child: child!,
                      ),
                    ),
                    home: Builder(
                      builder: (context) => Scaffold(
                        body: TextButton(
                          onPressed: () async {
                            result = await Navigator.of(context)
                                .push<EarnSupplyResult>(
                                  MaterialPageRoute<EarnSupplyResult>(
                                    builder: (_) => RepaintBoundary(
                                      key: const Key('supply-preview'),
                                      child: EarnSupplyConfirmScreen(
                                        asset: asset,
                                        networkName: chainId == 1
                                            ? 'Ethereum'
                                            : 'BSC',
                                        amount: '5',
                                        balance: balance,
                                      ),
                                    ),
                                  ),
                                );
                          },
                          child: const Text('open supply'),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await tester.tap(find.text('open supply'));
              await tester.pump();
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 50)),
              );
              await tester.pumpAndSettle();
            }

            await open();
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-error')),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byKey(const Key('earn-supply-error')), findsOneWidget);
            expect(transport.calls, isEmpty);
            client.fail = false;
            await tester.tap(find.byKey(const Key('earn-supply-confirm')));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pumpAndSettle();
            expect(transport.calls, ['verifyCommonServerTransaction']);
            tester
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .jumpTo(0);
            await tester.pump();
            await tester.scrollUntilVisible(
              find.textContaining('刷卡 2 次'),
              150,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.textContaining('刷卡 2 次'), findsOneWidget);
            await tester.scrollUntilVisible(
              find.text('0.00012 $nativeSymbol'),
              150,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('0.00012 $nativeSymbol'), findsOneWidget);
            expect(
              tester
                  .widget<FilledButton>(
                    find.byKey(const Key('earn-supply-confirm')),
                  )
                  .onPressed,
              isNotNull,
            );
            expect(find.text('确认授权'), findsWidgets);
            await capture('review');
            expect(find.text('存入成功'), findsNothing);
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-contract-toggle')),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -120),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const Key('earn-supply-contract-toggle')),
            );
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text(asset.marketAddress),
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text(asset.marketAddress), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            final cache = await container.read(cacheRepositoryProvider.future);
            await cache.put('earn_supply:v2:wallet:mainnet:${asset.id}', {
              'amount': '5',
              'senderAddr': owner,
              'decimals': balance.decimals,
              'action': 'approval',
              'broadcastAccepted': true,
              'steps': ['resetApproval', 'approval', 'supply'],
              'txid': '0x${'ab' * 32}',
              'signedTx': '0x1234',
            });
            await open();
            expect(client.operations.last, 'status');
            expect(find.text('正在确认授权…'), findsOneWidget);
            expect(
              find.byKey(const Key('earn-supply-allowance-loading')),
              findsOneWidget,
            );
            expect(
              tester
                  .widget<FilledButton>(
                    find.byKey(const Key('earn-supply-confirm')),
                  )
                  .onPressed,
              isNull,
            );
            expect(
              find.byKey(const Key('earn-supply-rebroadcast')),
              findsNothing,
            );
            final broadcastsBeforeConfirmation = broadcaster.calls;
            // A pending receipt stays in loading and never rebroadcasts.
            await tester.pump(const Duration(seconds: 4));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 70)),
            );
            await tester.pumpAndSettle();
            expect(find.text('正在确认授权…'), findsOneWidget);
            expect(broadcaster.calls, broadcastsBeforeConfirmation);
            // A status outage offers query retry, not transaction retry.
            client.fail = true;
            await tester.pump(const Duration(seconds: 4));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 70)),
            );
            await tester.pumpAndSettle();
            expect(find.text('查询确认状态'), findsOneWidget);
            expect(
              find.byKey(const Key('earn-supply-rebroadcast')),
              findsNothing,
            );
            client.fail = false;
            await tester.tap(find.byKey(const Key('earn-supply-confirm')));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 70)),
            );
            await tester.pumpAndSettle();
            expect(find.text('正在确认授权…'), findsOneWidget);
            expect(broadcaster.calls, broadcastsBeforeConfirmation);
            expect(find.text('存入成功'), findsNothing);
            expect(find.text('查看持仓'), findsNothing);
            await capture('pending');
            final before = transport.calls.length;
            client.status = 'confirmed';
            client.action = 'supply';
            await tester.pump(const Duration(seconds: 4));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pumpAndSettle();
            expect(client.operations.sublist(client.operations.length - 2), [
              'status',
              'prepare',
            ]);
            expect(transport.calls.length, before + 1);
            expect(find.text('存入已在链上确认'), findsNothing);
            expect(find.text('确认存入'), findsWidgets);
            await tester.scrollUntilVisible(
              find.text('授权已完成，接下来确认存入'),
              -200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('授权已完成，接下来确认存入'), findsOneWidget);
            expect(
              find.byKey(const Key('earn-supply-allowance-loading')),
              findsNothing,
            );
            expect(broadcaster.calls, broadcastsBeforeConfirmation);
            expect(find.textContaining('刷卡 1 次'), findsOneWidget);
            await capture('sign');
            await tester.pumpWidget(const SizedBox.shrink());
            final key = earnSupplyCacheKey('wallet', asset);
            final pendingSupply = <String, Object?>{
              'amount': '5',
              'senderAddr': owner,
              'decimals': balance.decimals,
              'action': 'supply',
              'asset': asset.toJson(),
              'networkName': chainId == 1 ? 'Ethereum' : 'BSC',
              'balanceSnapshot': {
                'chainCode': nativeSymbol,
                'network': 'mainnet',
                'address': owner,
                'assetType': 'TOKEN',
                'symbol': 'USDC',
                'balance': '7.25',
                'status': 'SUCCESS',
                'decimals': balance.decimals,
              },
              'txid': '0x${'cd' * 32}',
              'signedTx': '0x1234',
              'assetBalanceBefore': '7.25',
            };
            await cache.put(key, pendingSupply);
            client.status = 'pending';
            await open();
            Future<void> settle() async {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 70)),
              );
              await tester.pump(const Duration(milliseconds: 250));
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 70)),
              );
              await tester.pump(const Duration(milliseconds: 250));
            }

            Future<void> retryBroadcast() async {
              await tester.scrollUntilVisible(
                find.byKey(const Key('earn-supply-rebroadcast')),
                180,
                scrollable: find.byType(Scrollable).first,
              );
              await Scrollable.ensureVisible(
                tester.element(
                  find.byKey(const Key('earn-supply-rebroadcast')),
                ),
                alignment: 0.5,
              );
              await tester.pump();
              await tester.tap(
                find.byKey(const Key('earn-supply-rebroadcast')),
              );
              await settle();
            }

            // Neither a timeout nor an unrelated hash can claim submission.
            broadcaster.fail = true;
            await retryBroadcast();
            expect(
              (await cache.get(key) as Map)['broadcastAccepted'],
              isNot(true),
            );
            expect(
              find.byKey(const Key('earn-supply-submitted')),
              findsNothing,
            );
            broadcaster.fail = false;
            broadcaster.mismatch = true;
            await retryBroadcast();
            expect(
              (await cache.get(key) as Map)['broadcastAccepted'],
              isNot(true),
            );
            broadcaster.mismatch = false;
            final operationsBeforeBroadcast = client.operations.length;
            final signaturesBeforeBroadcast = transport.calls.length;
            await retryBroadcast();
            expect(
              client.operations.length,
              operationsBeforeBroadcast + 1,
            ); // Status check before rebroadcast only.
            expect(transport.calls.length, signaturesBeforeBroadcast);
            expect((await cache.get(key) as Map)['broadcastAccepted'], true);
            expect(find.text('查看我的理财'), findsOneWidget);
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-submitted')),
              -200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byIcon(Icons.check_rounded), findsNothing);
            expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-confirm')),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('存入成功'), findsNothing);
            expect(find.byType(LinearProgressIndicator), findsNothing);
            await tester.tap(find.byKey(const Key('earn-supply-confirm')));
            await tester.pumpAndSettle();
            expect(result?.confirmed, false);
            expect(await cache.get(key), isNotNull);
            await tester.pumpWidget(const SizedBox.shrink());
            final statusCount = client.operations.length;
            await open();
            expect(
              client.operations.length,
              statusCount,
            ); // Accepted recovery never blocks on RPC.
            expect(find.text('查看我的理财'), findsOneWidget);
            expect(find.byIcon(Icons.check_rounded), findsNothing);
            expect(find.byIcon(Icons.schedule_outlined), findsWidgets);
            await tester.pumpWidget(const SizedBox.shrink());
            // My Earn can resolve a supply before any position card exists.
            for (final terminal in ['confirmed', 'reverted']) {
              await cache.put(key, {
                ...pendingSupply,
                'broadcastAccepted': true,
              });
              container.invalidate(earnPendingSuppliesProvider('wallet'));
              client.status = terminal;
              final subscription = container.listen(
                earnSupplyTrackingProvider('wallet'),
                (_, _) {},
              );
              await settle();
              await settle();
              expect((await cache.get(key) as Map)['status'], terminal);
              subscription.close();
              container.invalidate(earnSupplyTrackingProvider('wallet'));
              await settle();
            }
            client.fail = true;
            final beforeCachedResult = client.operations.length;
            await open();
            expect(client.operations.length, beforeCachedResult);
            expect(find.text('存入成功'), findsNothing);
            expect(await cache.get(key), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
            client.fail = false;
            client.status = 'confirmed';
            await cache.put('earn_supply:v2:wallet:mainnet:${asset.id}', {
              'amount': persistedAmount,
              'senderAddr': owner,
              'decimals': balance.decimals,
              'action': 'supply',
              'steps': ['approval', 'supply'],
              'txid': '0x${'cd' * 32}',
              'signedTx': '0x1234',
            });
            await open();
            await tester.scrollUntilVisible(
              find.text('存入已在链上确认'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('存入已在链上确认'), findsOneWidget);
            expect(find.text('查看持仓'), findsOneWidget);
            expect(find.text('存入成功'), findsOneWidget);
            expect(
              tester
                  .widget<Text>(find.byKey(const Key('earn-supply-amount')))
                  .data,
              persistedAmount,
            );
            expect(find.text('完成'), findsNothing);
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-success')),
              -200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.byIcon(Icons.check_rounded), findsOneWidget);
            expect(find.byIcon(Icons.schedule_outlined), findsNothing);
            await capture('success');
            expect(
              await cache.get('earn_supply:v2:wallet:mainnet:${asset.id}'),
              isNull,
            );
            expect(tester.takeException(), isNull);
            if (platform == TargetPlatform.android) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(find.byKey(const Key('earn-supply-confirm')));
            }
            await tester.pumpAndSettle();
            expect(result?.confirmed, true);
            expect(result?.walletId, 'wallet');
            expect(result?.owner, owner);
            expect(find.text('open supply'), findsOneWidget);
            await tester.pumpWidget(const SizedBox.shrink());
            for (final entry in {'supply': 1, 'resetApproval': 3}.entries) {
              client.action = entry.key;
              await open();
              await tester.scrollUntilVisible(
                find.textContaining('刷卡 ${entry.value} 次'),
                150,
                scrollable: find.byType(Scrollable).first,
              );
              expect(
                find.textContaining('刷卡 ${entry.value} 次'),
                findsOneWidget,
              );
              expect(find.text('存入成功'), findsNothing);
              await tester.pumpWidget(const SizedBox.shrink());
            }
            client.status = 'reverted';
            await cache.put('earn_supply:v2:wallet:mainnet:${asset.id}', {
              'amount': '5',
              'senderAddr': owner,
              'decimals': balance.decimals,
              'action': 'supply',
              'txid': '0x${'ef' * 32}',
              'signedTx': '0x1234',
            });
            await open();
            await tester.scrollUntilVisible(
              find.byKey(const Key('earn-supply-error')),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.textContaining('交易执行失败'), findsOneWidget);
            expect(find.text('存入成功'), findsNothing);
            expect(find.text('查看持仓'), findsNothing);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }
}
