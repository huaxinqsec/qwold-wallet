import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/features/wallet/data/swap_settlement_repository.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late WalletDatabase db;
  late HttpServer server;
  late SwapSettlementRepository repository;
  late PendingSwap swap;
  late List<WalletAssetBalanceRecord> destination;
  late List<WalletAssetBalanceRecord> funding;
  var monitorStatus = 'BALANCE_CHANGED';
  var delivered = false;
  var missingMonitor = false;
  var destinationHash = 'destination-tx';
  var destinationChain = '1';
  var sourceHash = 'source-tx';
  var refreshUnavailable = false;
  final paths = <String>[];
  final refreshedAssets = <String>[];
  WalletAssetBalanceRecord record(
    String chain,
    String symbol,
    String amount, {
    String? contract,
    String network = 'mainnet',
    String address = '0xowner',
  }) => WalletAssetBalanceRecord(
    chainCode: chain,
    network: network,
    address: address,
    assetType: contract == null ? 'NATIVE' : 'TOKEN',
    symbol: symbol,
    contractAddress: contract,
    balance: amount,
    status: 'SUCCESS',
  );

  setUp(() async {
    db = await WalletDatabase.open(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await WalletRepository(db.database).save(
      WalletRecord(
        id: 'wallet',
        cardType: WalletCardType.singleNonce,
        publicKeyHex: '00',
        createdAt: DateTime(2026),
        isCurrent: true,
      ),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    repository = SwapSettlementRepository(
      CacheRepository(db.database),
      Uri.parse('http://127.0.0.1:${server.port}'),
    );
    paths.clear();
    refreshedAssets.clear();
    monitorStatus = 'BALANCE_CHANGED';
    missingMonitor = false;
    delivered = false;
    destinationHash = 'destination-tx';
    destinationChain = '1';
    sourceHash = 'source-tx';
    refreshUnavailable = false;
    destination = [record('ethereum', 'USDC', '1.420522', contract: '0xUSDC')];
    funding = [
      record('BSC', 'DOGE', '0', contract: '0xDOGE'),
      record('BSC', 'BNB', '0.01'),
    ];
    swap = PendingSwap(
      walletId: 'wallet',
      network: 'mainnet',
      chainCode: 'BSC',
      address: '0xowner',
      sellContract: '0xDOGE',
      sellSymbol: 'DOGE',
      buyChainCode: 'EVM:1',
      buyAddress: '0xowner',
      buyContract: '0xUSDC',
      buySymbol: 'USDC',
      buyIcon: '',
      createdAt: 1,
      txid: 'source-tx',
      provider: 'okx',
      originChainId: '56',
      destinationChainId: '1',
      frozenBalances: [record('ethereum', 'USDC', '2', contract: '0xUSDC')],
    );
    server.listen((request) async {
      final fields = request.method == 'POST'
          ? Uri.splitQueryString(await utf8.decoder.bind(request).join())
          : request.uri.queryParameters;
      expect(request.headers.value('token'), walletServerToken(fields));
      final path = request.uri.path;
      paths.add(path);
      Object? data;
      if (path.endsWith('cross-chain-balance/monitor')) {
        final monitor = jsonDecode(fields['monitor']!) as Map;
        expect(monitor['originTxid'], swap.txid);
        expect(
          monitor['provider'],
          swap.provider.isEmpty ? 'auto' : swap.provider,
        );
        expect(monitor['destinationAddress'], swap.buyAddress);
        data = {
          'status':
              delivered &&
                  sourceHash == swap.txid &&
                  destinationChain == '1' &&
                  destinationHash.isNotEmpty
              ? 'SETTLED'
              : 'WAITING',
          'balanceChanged': true,
          'destinationBalances': destination.map(swapBalanceJson).toList(),
        };
      } else if (path.contains('cross-chain/status')) {
        expect(fields['originTxHash'], swap.txid);
        expect(
          fields['provider'],
          swap.provider.isEmpty ? 'auto' : swap.provider,
        );
        data = {
          'status': delivered ? 'bridge_filled' : 'bridge_pending',
          'transactions': [
            {'chainId': '56', 'txHash': sourceHash},
            {'chainId': destinationChain, 'txHash': destinationHash},
          ],
        };
      } else if (path.endsWith('swap-asset/refresh')) {
        refreshedAssets.add(fields['asset']!);
        if (refreshUnavailable) {
          request.response.statusCode = 404;
          request.response.write(
            jsonEncode({'code': 404, 'msg': 'No handler found'}),
          );
          await request.response.close();
          return;
        }
        if (delivered && fields['chainCode'] == swap.buyChainCode) {
          expect(fields['txid'], destinationHash);
        }
        data = (fields['chainCode'] == swap.chainCode ? funding : destination)
            .map(swapBalanceJson)
            .toList();
      } else {
        if (missingMonitor && path.endsWith('/status')) {
          request.response.write(jsonEncode({'code': 404}));
          await request.response.close();
          return;
        }
        if (path.endsWith('/retry')) {
          expect(fields['assetBalanceBefore'], '0');
          expect(fields.containsKey('receiveAsset'), isFalse);
        }
        data = {
          'status': monitorStatus == 'TIMED_OUT' && path.endsWith('/retry')
              ? 'WAITING'
              : monitorStatus,
          'fundingBalanceChanged': true,
          'settledBalances': funding.map(swapBalanceJson).toList(),
        };
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'code': 200, 'data': data}));
      await request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  test('unrelated deposits cannot complete a pending bridge', () async {
    destination = [record('ETH', 'USDC', '100', contract: '0xUSDC')];
    final pending = await repository.poll(swap);
    expect(pending.settled, isFalse);
    expect(pending.originBalances.first.balance, '0');
    expect(paths.where((p) => p.endsWith('swap-asset/refresh')), hasLength(1));
  });
  test('SOL receive balance updates before bridge proof and only server verification completes it', () async {
    swap = PendingSwap.fromJson({
      ...swap.toJson(),
      'buyChainCode': 'SOLANA',
      'buyAddress': 'SolOwner',
      'buyContract': '',
      'buySymbol': 'SOL',
      'destinationChainId': '999999999991',
    });
    destination = [record('SOLANA', 'SOL', '2', address: 'SolOwner')];
    final pending = await repository.poll(swap);
    expect(pending.settled, isFalse);
    expect(pending.receiveBalanceChanged, isTrue);
    expect(
      PendingSwap.fromJson(pending.toJson()).receiveBalanceChanged,
      isTrue,
    );
    final cached = await CacheRepository(db.database)
        .get('wallet_balance_summary:wallet:mainnet');
    expect(
      swapBalances((cached as Map)['balances'])
          .any((r) => r.symbol == 'SOL' && r.balance == '2'),
      isTrue,
    );
    expect(paths.any((p) => p.contains('cross-chain/status')), isFalse);
    delivered = true;
    final settled = await repository.poll(pending);
    expect(settled.settled, isTrue);
    expect(settled.settledBalances!.any((r) => r.symbol == 'SOL'), isTrue);
  });

  test(
    'SOL monitor rejects a different receive address and keeps task pending',
    () async {
      swap = PendingSwap.fromJson({
        ...swap.toJson(),
        'buyChainCode': 'SOLANA',
        'buyAddress': 'SolOwner',
        'buyContract': '',
        'buySymbol': 'SOL',
        'destinationChainId': '999999999991',
      });
      destination = [record('SOLANA', 'SOL', '2', address: 'solowner')];
      await expectLater(repository.poll(swap), throwsStateError);
    },
  );

  test('delivered DOGE to USDC settles even after another spend and missing origin monitor', () async {
    delivered = true;
    missingMonitor = true;
    final ready = await repository.poll(swap);
    expect(ready.settled, isTrue);
    expect(ready.settledBalances!.last.balance, '1.420522');
    expect(paths.any((p) => p.contains('post-transfer-balance')), isFalse);
    await repository.applySettlement(ready);
    final cache = await CacheRepository(db.database)
        .get('wallet_balance_summary:wallet:mainnet');
    expect(swapBalances((cache as Map)['balances']).last.balance, '1.420522');
  });
  test(
    'delivery requires correct source, destination chain and destination hash',
    () async {
      delivered = true;
      destinationHash = '';
      expect((await repository.poll(swap)).settled, isFalse);
      destinationHash = 'destination-tx';
      destinationChain = '10';
      expect((await repository.poll(swap)).settled, isFalse);
      destinationChain = '1';
      sourceHash = 'other-source';
      expect((await repository.poll(swap)).settled, isFalse);
    },
  );
  test(
    'fresh destination balance must match network, address and contract',
    () async {
      delivered = true;
      for (final invalid in [
        record('ETH', 'USDC', '3', contract: '0xUSDC', network: 'testnet'),
        record('ETH', 'USDC', '3', contract: '0xUSDC', address: 'other'),
        record('ETH', 'USDC', '3', contract: 'other'),
      ]) {
        destination = [invalid];
        await expectLater(repository.poll(swap), throwsStateError);
      }
      destination = [
        record('ETH', 'USDC', '0', contract: '0xusdc', address: '0xOWNER'),
      ];
      expect((await repository.poll(swap)).settled, isTrue);
    },
  );
  test('expired and missing origin monitors can be resumed while delivery is pending', () async {
    monitorStatus = 'TIMED_OUT';
    expect((await repository.poll(swap)).settled, isFalse);
    expect(paths.any((p) => p.endsWith('/retry')), isTrue);
    monitorStatus = 'WAITING';
    missingMonitor = true;
    paths.clear();
    expect((await repository.poll(swap)).settled, isFalse);
    expect(paths.any((p) => p.endsWith('/retry')), isTrue);
  });
  test(
    'legacy task migrates alongside concurrent new swaps and survives restart',
    () async {
      await CacheRepository(db.database)
          .put('pending_swap:v1:wallet:mainnet', swap.toJson());
      final second = swap.update(txid: 'second-tx');
      await Future.wait([repository.save(second), repository.save(swap)]);
      final restored = SwapSettlementRepository(
        CacheRepository(db.database),
        repository.baseUri,
      );
      expect((await restored.loadAll('wallet', 'mainnet')).map((s) => s.txid), [
        'source-tx',
        'second-tx',
      ]);
      await restored.remove(swap);
      expect(
        (await restored.loadAll('wallet', 'mainnet')).single.txid,
        'second-tx',
      );
      expect(await restored.loadAll('wallet', 'testnet'), isEmpty);
      expect(await restored.loadAll('other', 'mainnet'), isEmpty);
      expect(
        await CacheRepository(db.database)
            .get('pending_swap:v1:wallet:mainnet'),
        isNull,
      );
    },
  );
  test('missing funding endpoint is explicit and cannot authorize from cached balances', () async {
    refreshUnavailable = true;
    await expectLater(
      repository.validateFunding(
        walletId: 'wallet',
        network: 'mainnet',
        chainCode: 'EVM:56',
        address: '0xowner',
        contract: '',
        sellAmount: '1',
        sellDecimals: 18,
        fee: '0.001',
      ),
      throwsA(
        isA<SwapBalanceRequestException>()
            .having((e) => e.missingRefreshEndpoint, 'missing endpoint', isTrue)
            .having((e) => e.httpStatus, 'HTTP status', 404)
            .having((e) => e.path, 'path', 'swap-asset/refresh'),
      ),
    );
  });
  test('funding check refreshes current balances and rejects spent tokens or missing gas', () async {
    Future<void> check() => repository.validateFunding(
      walletId: 'wallet',
      network: 'mainnet',
      chainCode: 'BSC',
      address: '0xowner',
      contract: '0xDOGE',
      sellAmount: '1000000000000000000',
      sellDecimals: 18,
      fee: '0.001',
    );
    await expectLater(
      check(),
      throwsA(
        isA<SwapFundingException>().having(
          (e) => e.reason,
          'reason',
          SwapFundingFailure.insufficientSellAsset,
        ),
      ),
    );
    funding = [
      record('BSC', 'DOGE', '1', contract: '0xdoge'),
      record('BSC', 'BNB', '0.0001'),
    ];
    await expectLater(
      check(),
      throwsA(
        isA<SwapFundingException>().having(
          (e) => e.reason,
          'reason',
          SwapFundingFailure.insufficientNativeFee,
        ),
      ),
    );
    funding = [
      record('BSC', 'DOGE', '1', contract: '0xdoge'),
      record('BSC', 'BNB', '0.001'),
    ];
    await check();
  });
  test('full WSOL balance is checked separately from SOL gas using reported on-chain amounts', () async {
    const owner = 'GY9DwvGkwjSs91cYceBrirbnZBRtJqd2zGGUk8q9EdzL';
    const mint = 'So11111111111111111111111111111111111111112';
    swap = PendingSwap.fromJson({...swap.toJson(), 'chainCode': 'SOLANA'});
    funding = [
      record('SOLANA', 'WSOL', '0.05110784', address: owner, contract: mint),
      record('SOLANA', 'SOL', '0.045338457', address: owner),
    ];
    Future<void> check(String contract) => repository.validateFunding(
      walletId: 'wallet',
      network: 'mainnet',
      chainCode: 'SOLANA',
      address: owner,
      contract: contract,
      sellAmount: '51107840',
      sellDecimals: 9,
      fee: '0.000005',
    );
    await check(mint);
    expect(refreshedAssets.single, mint);
    // The same amount really is unaffordable when selling native SOL.
    await expectLater(
      check(''),
      throwsA(
        isA<SwapFundingException>().having(
          (e) => e.reason,
          'reason',
          SwapFundingFailure.insufficientSellAsset,
        ),
      ),
    );
    funding[1] = record('SOLANA', 'SOL', '0.000004999', address: owner);
    await expectLater(
      check(mint),
      throwsA(
        isA<SwapFundingException>().having(
          (e) => e.reason,
          'reason',
          SwapFundingFailure.insufficientNativeFee,
        ),
      ),
    );
    funding.removeAt(0);
    await expectLater(
      check(mint),
      throwsA(
        isA<SwapFundingException>().having(
          (e) => e.reason,
          'reason',
          SwapFundingFailure.balanceUnavailable,
        ),
      ),
    );
  });

  test('late settlement responses cannot overwrite a newer balance', () async {
    WalletAssetBalanceRecord version(String balance, int timestamp) =>
        WalletAssetBalanceRecord.fromJson({
          ...swapBalanceJson(destination.single),
          'balance': balance,
          'lastSuccessTime': timestamp,
        });
    await repository.applyBalances(swap, [version('9', 20)]);
    await repository.applyBalances(swap, [version('1', 10)]);
    final cached = await CacheRepository(db.database)
        .get('wallet_balance_summary:wallet:mainnet');
    expect(swapBalances((cached as Map)['balances']).single.balance, '9');
  });
  test(
    'legacy pending records resolve their provider by origin transaction',
    () async {
      final json = swap.toJson()
        ..remove('provider')
        ..remove('originChainId')
        ..remove('destinationChainId');
      swap = PendingSwap.fromJson(json);
      delivered = true;
      expect((await repository.poll(swap)).settled, isTrue);
    },
  );

  test(
    'funding comparison preserves exact decimals and includes native gas',
    () {
      expect(
        swapBalanceCovers(
          balance: '2.000000000000000001',
          amountBaseUnits: '2000000000000000001',
          decimals: 18,
          fee: '0',
        ),
        isTrue,
      );
      expect(
        swapBalanceCovers(
          balance: '2',
          amountBaseUnits: '2000000000000000001',
          decimals: 18,
          fee: '0',
        ),
        isFalse,
      );
      expect(
        swapBalanceCovers(
          balance: '1e-3',
          amountBaseUnits: '900',
          decimals: 6,
          fee: '0.0001',
        ),
        isTrue,
      );
      expect(
        swapBalanceCovers(
          balance: '0.001',
          amountBaseUnits: '901',
          decimals: 6,
          fee: '0.0001',
        ),
        isFalse,
      );
    },
  );
}
