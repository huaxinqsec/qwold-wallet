import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:qwold/features/wallet/domain/post_transfer_refresh.dart';
import 'package:sqflite/sqflite.dart';

class SwapSettlementRepository {
  SwapSettlementRepository(this.cache, this.baseUri);
  final CacheRepository cache;
  final Uri baseUri;
  String _key(String walletId, String network) =>
      'pending_swap:v1:$walletId:$network';

  Future<void> _writes = Future.value();
  String _queueKey(String walletId, String network) =>
      'pending_swaps:v2:$walletId:$network';

  List<PendingSwap> _decodeQueue(Object? raw, Object? legacy) {
    final values = raw is List
        ? raw
              .whereType<Map<Object?, Object?>>()
              .map((r) => PendingSwap.fromJson(Map<String, Object?>.from(r)))
              .toList()
        : <PendingSwap>[];
    if (legacy is Map) {
      final swap = PendingSwap.fromJson(Map<String, Object?>.from(legacy));
      if (!values.any((s) => s.txid == swap.txid)) values.add(swap);
    }
    return values;
  }

  Future<List<PendingSwap>> _readAll(String walletId, String network) async =>
      _decodeQueue(
        await cache.get(_queueKey(walletId, network)),
        await cache.get(_key(walletId, network)),
      );

  Future<List<PendingSwap>> loadAll(String walletId, String network) async {
    await _writes;
    return _readAll(walletId, network);
  }

  Future<PendingSwap?> load(String walletId, String network) async =>
      (await loadAll(walletId, network)).firstOrNull;

  Future<void> _write(PendingSwap swap, {required bool remove}) {
    final operation = _writes.then(
      (_) => cache.database.transaction((txn) async {
        if (!await walletCanWrite(txn, swap.walletId)) return;
        final queueKey = _queueKey(swap.walletId, swap.network);
        final legacyKey = _key(swap.walletId, swap.network);
        Future<Object?> read(String key) async {
          final rows = await txn.query(
            'app_state',
            columns: ['value'],
            where: 'key = ?',
            whereArgs: [key],
            limit: 1,
          );
          return rows.isEmpty
              ? null
              : jsonDecode(rows.single['value']! as String);
        }

        final values = _decodeQueue(
          await read(queueKey),
          await read(legacyKey),
        );
        final index = values.indexWhere((s) => s.txid == swap.txid);
        if (index >= 0) {
          if (remove) {
            values.removeAt(index);
          } else {
            values[index] = swap;
          }
        } else if (!remove) {
          values.add(swap);
        }
        // Migration and removal are atomic: a crash must not resurrect v1 tasks.
        await txn.insert('app_state', {
          'key': queueKey,
          'value': jsonEncode(values.map((s) => s.toJson()).toList()),
          'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await txn.delete('app_state', where: 'key = ?', whereArgs: [legacyKey]);
      }),
    );
    _writes = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> save(PendingSwap swap) => _write(swap, remove: false);
  Future<void> remove(PendingSwap swap) => _write(swap, remove: true);

  Future<List<WalletAssetBalanceRecord>> snapshot(
    String walletId,
    String network,
  ) async {
    final raw = await cache.get('wallet_balance_summary:$walletId:$network');
    final balances = swapBalances(raw is Map ? raw['balances'] : null);
    final addresses = await AddressRepository(cache.database).listForWallet(
      walletId,
      network: network == 'mainnet'
          ? WalletNetwork.mainnet
          : WalletNetwork.testnet,
    );
    // Include address-backed assets when a summary has not been cached yet.
    return mergePostTransferAssetBalances(
      existing: addresses
          .map(
            (a) => WalletAssetBalanceRecord(
              chainCode: a.tokenCode,
              network: network,
              address: a.address,
              assetType: a.addressType == AddressType.contract
                  ? 'TOKEN'
                  : 'NATIVE',
              symbol: a.symbol,
              balance: a.balance.toString(),
              status: 'SUCCESS',
              name: a.name,
              contractAddress: a.contractAddress,
              icon: a.logoUrl,
              decimals: a.precision,
            ),
          )
          .toList(),
      refreshed: balances,
    );
  }

  Future<PendingSwap> poll(PendingSwap swap, {bool retry = false}) async {
    if (swap.usesServerReceiveMonitor) {
      return _pollCrossChain(swap, retry: retry);
    }
    final deliveryTxid = swap.crossChain
        ? await _deliveryTransaction(swap)
        : null;
    if (deliveryTxid != null) {
      final funding = await _refreshAsset(swap, receive: false);
      final destination = await _refreshAsset(
        swap,
        receive: true,
        txid: deliveryTxid,
      );
      return swap.update(
        syncing: true,
        settledBalances: mergePostTransferAssetBalances(
          existing: funding,
          refreshed: destination,
        ),
      );
    }
    final params = {
      'walletId': swap.walletId,
      'network': swap.network,
      'chainCode': swap.chainCode,
      'address': swap.address,
      'txid': swap.txid,
      if (swap.sellContract.isNotEmpty) 'contractAddress': swap.sellContract,
      if (retry) ...{
        'assetBalanceBefore': swap.baseline(receive: false),
        if (!swap.crossChain)
          'receiveAsset': swap.buyContract.isEmpty
              ? 'NATIVE'
              : swap.buyContract,
        if (!swap.crossChain)
          'receiveBalanceBefore': swap.baseline(receive: true),
      },
    };
    Object? raw;
    try {
      raw = await _request(
        retry ? 'post-transfer-balance/retry' : 'post-transfer-balance/status',
        params,
        post: retry,
      );
    } on SwapBalanceRequestException catch (error) {
      if (error.code != 404 || retry) rethrow;
      return poll(swap, retry: true);
    }
    if (!retry && raw is Map && raw['status'] == 'TIMED_OUT') {
      return poll(swap, retry: true);
    }
    if (raw is! Map) return swap;
    final syncing = raw['fundingBalanceChanged'] == true;
    if (swap.crossChain) {
      // Delivery is associated with this origin transaction, never inferred
      // from an unrelated deposit or a wallet-wide balance delta.
      var origin = swap.originBalances;
      if (raw['status'] == 'BALANCE_CHANGED' && origin.isEmpty) {
        origin = await _refreshAsset(swap, receive: false);
        await applyBalances(swap, origin);
      }
      return swap.update(syncing: syncing, originBalances: origin);
    }
    if (raw['status'] != 'BALANCE_CHANGED') {
      return swap.update(syncing: syncing);
    }
    final funding = await _refreshAsset(swap, receive: false);
    final received = await _refreshAsset(swap, receive: true);
    return swap.update(
      syncing: true,
      settledBalances: mergePostTransferAssetBalances(
        existing: funding,
        refreshed: received,
      ),
    );
  }

  String _chainId(String code) {
    final canonical = canonicalWalletChainCode(code);
    if (canonical.startsWith('EVM:')) return canonical.substring(4);
    return switch (canonical) {
      'BSC' => '56',
      'TRON' => '999999999993',
      'SOLANA' => '999999999991',
      _ => throw StateError('Unsupported swap settlement chain: $code'),
    };
  }

  Future<String?> _deliveryTransaction(PendingSwap swap) async {
    final status = await ZeroXSwapClient(baseUri: baseUri).crossChainStatus(
      originChainId: swap.originChainId.isEmpty
          ? _chainId(swap.chainCode)
          : swap.originChainId,
      originTxHash: swap.txid,
      provider: swap.provider.isEmpty ? 'auto' : swap.provider,
      quoteId: swap.quoteId,
      bridgeId: swap.bridgeId,
    );
    final destinationId = swap.destinationChainId.isEmpty
        ? _chainId(swap.buyChainCode)
        : swap.destinationChainId;
    if (status['status'] != 'bridge_filled') return null;
    final transactions = status['transactions'];
    if (transactions is! List) return null;
    final entries = transactions.whereType<Map<Object?, Object?>>();
    final originId = swap.originChainId.isEmpty
        ? _chainId(swap.chainCode)
        : swap.originChainId;
    final evm =
        canonicalWalletChainCode(swap.chainCode).startsWith('EVM:') ||
        canonicalWalletChainCode(swap.chainCode) == 'BSC';
    final sourceMatches = entries.any(
      (tx) =>
          _sameChainId(tx['chainId'], originId) &&
          (evm
              ? tx['txHash']?.toString().toLowerCase() ==
                    swap.txid.toLowerCase()
              : tx['txHash']?.toString().replaceFirst(RegExp(r'^0x'), '') ==
                    swap.txid.replaceFirst(RegExp(r'^0x'), '')),
    );
    if (!sourceMatches) return null;
    return entries
        .where(
          (tx) =>
              _sameChainId(tx['chainId'], destinationId) &&
              (tx['txHash']?.toString().trim().isNotEmpty ?? false),
        )
        .firstOrNull?['txHash']
        ?.toString();
  }

  bool _sameChainId(Object? value, String expected) {
    num? normalize(Object? raw) => switch (num.tryParse(raw.toString())) {
      195 => 999999999993,
      501 => 999999999991,
      final id => id,
    };
    final actual = normalize(value);
    return actual != null && actual == normalize(expected);
  }

  Future<PendingSwap> _pollCrossChain(
    PendingSwap swap, {
    required bool retry,
  }) async {
    final raw = await _request('cross-chain-balance/monitor', {
      'monitor': jsonEncode(swap.crossChainMonitor),
      if (retry) 'retry': 'true',
    }, post: true);
    if (raw is! Map) throw StateError('Invalid cross-chain monitor response');
    final received = swapBalances(raw['destinationBalances']);
    if (received.isNotEmpty) {
      final nativeSwap = PendingSwap.fromJson({
        ...swap.toJson(),
        'buyContract': '',
      });
      if (received.any(
        (r) =>
            !_assetMatches(r, swap, true) &&
            !_assetMatches(r, nativeSwap, true),
      )) {
        throw StateError(
          'Cross-chain monitor returned mismatched destination balances',
        );
      }
      // Reflect real balances while the bridge/history index is still catching up.
      await applyBalances(swap, received);
    }
    var origin = swap.originBalances;
    var syncing = swap.syncing;
    if (raw['status'] != 'SETTLED' && origin.isEmpty) {
      try {
        final params = {
          'walletId': swap.walletId,
          'network': swap.network,
          'chainCode': swap.chainCode,
          'address': swap.address,
          'txid': swap.txid,
          if (swap.sellContract.isNotEmpty)
            'contractAddress': swap.sellContract,
          if (retry) 'assetBalanceBefore': swap.baseline(receive: false),
        };
        var source = await _request(
          retry
              ? 'post-transfer-balance/retry'
              : 'post-transfer-balance/status',
          params,
          post: retry,
        );
        if (source is Map && source['status'] == 'TIMED_OUT' && !retry) {
          source = await _request('post-transfer-balance/retry', {
            ...params,
            'assetBalanceBefore': swap.baseline(receive: false),
          }, post: true);
        }
        if (source is Map) {
          syncing = source['fundingBalanceChanged'] == true;
          if (source['status'] == 'BALANCE_CHANGED') {
            origin = await _refreshAsset(swap, receive: false);
            await applyBalances(swap, origin);
          }
        }
      } on SwapBalanceRequestException catch (error) {
        if (error.code == 404 && !retry) {
          try {
            await _request('post-transfer-balance/retry', {
              'walletId': swap.walletId,
              'network': swap.network,
              'chainCode': swap.chainCode,
              'address': swap.address,
              'txid': swap.txid,
              if (swap.sellContract.isNotEmpty)
                'contractAddress': swap.sellContract,
              'assetBalanceBefore': swap.baseline(receive: false),
            }, post: true);
          } catch (_) {
            AppLogger.warning('Swap source balance synchronization delayed');
          }
        } else {
          AppLogger.warning('Swap source balance synchronization delayed');
        }
      } catch (error) {
        AppLogger.warning('Swap source balance synchronization delayed');
      }
    }
    if (raw['status'] == 'SETTLED' &&
        !received.any((r) => _assetMatches(r, swap, true))) {
      throw StateError(
        'Verified cross-chain settlement has no destination balance',
      );
    }
    return swap.update(
      syncing: syncing,
      receiveBalanceChanged: raw['balanceChanged'] == true,
      originBalances: origin,
      settledBalances: raw['status'] == 'SETTLED'
          ? mergePostTransferAssetBalances(
              existing: origin,
              refreshed: received,
            )
          : null,
    );
  }

  bool _assetMatches(
    WalletAssetBalanceRecord record,
    PendingSwap swap,
    bool receive,
  ) {
    final code = receive ? swap.buyChainCode : swap.chainCode;
    final address = receive ? swap.buyAddress : swap.address;
    final contract = receive ? swap.buyContract : swap.sellContract;
    final evm =
        canonicalWalletChainCode(code).startsWith('EVM:') ||
        canonicalWalletChainCode(code) == 'BSC';
    bool equal(String a, String b) =>
        evm ? a.toLowerCase() == b.toLowerCase() : a == b;
    return record.network == swap.network &&
        walletChainCodesEquivalent(record.chainCode, code) &&
        equal(record.address, address) &&
        record.status == 'SUCCESS' &&
        (contract.isEmpty
            ? record.assetType == 'NATIVE'
            : record.assetType == 'TOKEN' &&
                  equal(record.contractAddress ?? '', contract));
  }

  Future<List<WalletAssetBalanceRecord>> _refreshAsset(
    PendingSwap swap, {
    required bool receive,
    String? txid,
  }) async {
    final records = swapBalances(
      await _request('swap-asset/refresh', {
        'walletId': swap.walletId,
        'network': swap.network,
        if (txid != null || !receive || !swap.crossChain)
          'txid': txid ?? swap.txid,
        'chainCode': receive ? swap.buyChainCode : swap.chainCode,
        'address': receive ? swap.buyAddress : swap.address,
        'asset': (receive ? swap.buyContract : swap.sellContract).isEmpty
            ? 'NATIVE'
            : (receive ? swap.buyContract : swap.sellContract),
      }, post: true),
    );
    if (!records.any((r) => _assetMatches(r, swap, receive))) {
      throw StateError('Swap asset refresh did not return current balances');
    }
    return records;
  }

  Future<void> validateFunding({
    required String walletId,
    required String network,
    required String chainCode,
    required String address,
    required String contract,
    required String sellAmount,
    required int sellDecimals,
    required String fee,
  }) async {
    final records = swapBalances(
      await _request('swap-asset/refresh', {
        'walletId': walletId,
        'network': network,
        'chainCode': chainCode,
        'address': address,
        'asset': contract.isEmpty ? 'NATIVE' : contract,
      }, post: true),
    );
    bool equal(String a, String b) {
      final code = canonicalWalletChainCode(chainCode);
      return code.startsWith('EVM:') || code == 'BSC'
          ? a.toLowerCase() == b.toLowerCase()
          : a == b;
    }

    final selected = records.where(
      (r) =>
          r.network == network &&
          walletChainCodesEquivalent(r.chainCode, chainCode) &&
          equal(r.address, address),
    );
    final native = selected
        .where((r) => r.assetType == 'NATIVE' && r.status == 'SUCCESS')
        .firstOrNull;
    final asset = contract.isEmpty
        ? native
        : selected
              .where(
                (r) =>
                    r.assetType == 'TOKEN' &&
                    r.status == 'SUCCESS' &&
                    equal(r.contractAddress ?? '', contract),
              )
              .firstOrNull;
    await _applyRecords(walletId, network, records);
    if (asset == null || native == null) {
      throw const SwapFundingException(SwapFundingFailure.balanceUnavailable);
    }
    if (!swapBalanceCovers(
      balance: asset.balance,
      amountBaseUnits: sellAmount,
      decimals: sellDecimals,
      fee: contract.isEmpty ? fee : '0',
    )) {
      throw const SwapFundingException(
        SwapFundingFailure.insufficientSellAsset,
      );
    }
    if (!swapBalanceCovers(
      balance: native.balance,
      amountBaseUnits: '0',
      decimals: 0,
      fee: fee,
    )) {
      throw const SwapFundingException(
        SwapFundingFailure.insufficientNativeFee,
      );
    }
  }

  Future<void> refreshSettlement(PendingSwap swap) async {
    final funding = await _refreshAsset(swap, receive: false);
    final received = await _refreshAsset(swap, receive: true);
    await _applyRecords(
      swap.walletId,
      swap.network,
      mergePostTransferAssetBalances(existing: funding, refreshed: received),
    );
  }

  Future<void> applySettlement(PendingSwap swap) =>
      applyBalances(swap, swap.settledBalances!);

  Future<void> applyBalances(
    PendingSwap swap,
    List<WalletAssetBalanceRecord> records,
  ) => _applyRecords(swap.walletId, swap.network, records);

  bool _sameRecord(WalletAssetBalanceRecord a, WalletAssetBalanceRecord b) {
    final code = canonicalWalletChainCode(a.chainCode);
    final evm = code.startsWith('EVM:') || code == 'BSC';
    bool equal(String a, String b) =>
        evm ? a.toLowerCase() == b.toLowerCase() : a == b;
    return a.network == b.network &&
        walletChainCodesEquivalent(a.chainCode, b.chainCode) &&
        a.assetType == b.assetType &&
        equal(a.address, b.address) &&
        equal(a.contractAddress ?? '', b.contractAddress ?? '');
  }

  Future<void> _balanceWrites = Future.value();
  Future<void> _applyRecords(
    String walletId,
    String network,
    List<WalletAssetBalanceRecord> records,
  ) {
    final operation = _balanceWrites.then((_) async {
      final key = 'wallet_balance_summary:$walletId:$network';
      final old = await cache.get(key);
      final existing = swapBalances(old is Map ? old['balances'] : null);
      // Concurrent swaps may finish RPC requests out of order. Do not replace
      // newer persisted balances with an older transaction's response.
      final fresh = records
          .where(
            (record) => !existing.any(
              (r) =>
                  _sameRecord(r, record) &&
                  (r.lastSuccessTime ?? 0) > (record.lastSuccessTime ?? 0),
            ),
          )
          .toList();
      final repository = AddressRepository(cache.database);
      final selected = network == 'mainnet'
          ? WalletNetwork.mainnet
          : WalletNetwork.testnet;
      for (final record in fresh) {
        await repository.upsertServerAsset(walletId, selected, record);
        await repository.applyRealtimeBalance(walletId, selected, record);
      }
      await cache.put(key, {
        'balances': mergePostTransferAssetBalances(
          existing: existing,
          refreshed: fresh,
        ).map(swapBalanceJson).toList(),
      });
    });
    _balanceWrites = operation.catchError((Object _) {});
    return operation;
  }

  Future<Object?> _request(
    String path,
    Map<String, String> params, {
    bool post = false,
  }) async {
    final fields = {
      ...params,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
    };
    final uri = baseUri.replace(
      path:
          '${baseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-wallet-assets/$path',
      queryParameters: post ? null : fields,
    );
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await (post ? client.postUrl(uri) : client.getUrl(uri))
          .timeout(const Duration(seconds: 15));
      request.headers.set('token', walletServerToken(fields));
      if (post) {
        request.headers.contentType = ContentType(
          'application',
          'x-www-form-urlencoded',
        );
        request.write(
          fields.entries
              .map(
                (e) =>
                    '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
              )
              .join('&'),
        );
      }
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final json = jsonDecode(
        await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode != 200 || json is! Map || json['code'] != 200) {
        throw SwapBalanceRequestException(
          json is Map ? json['code'] : response.statusCode,
          path: path,
          httpStatus: response.statusCode,
        );
      }
      return json['data'];
    } finally {
      client.close(force: true);
    }
  }
}

enum SwapFundingFailure {
  balanceUnavailable,
  insufficientSellAsset,
  insufficientNativeFee,
}

class SwapFundingException implements Exception {
  const SwapFundingException(this.reason);
  final SwapFundingFailure reason;

  @override
  String toString() => 'Swap funding validation failed: ${reason.name}';
}

class SwapBalanceRequestException implements Exception {
  const SwapBalanceRequestException(
    this.code, {
    required this.path,
    required this.httpStatus,
  });
  final Object? code;
  final String path;
  final int httpStatus;
  bool get missingRefreshEndpoint =>
      path == 'swap-asset/refresh' && (httpStatus == 404 || code == 404);
  @override
  String toString() =>
      'Swap balance request failed (path=$path, http=$httpStatus, code=$code)';
}

/// Exact decimal comparison; wallet funding must never pass through double.
bool swapBalanceCovers({
  required String balance,
  required String amountBaseUnits,
  required int decimals,
  required String fee,
}) {
  (BigInt, int) decimal(String value) {
    final match = RegExp(r'^\+?(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
        .firstMatch(value);
    if (match == null) {
      throw const FormatException('Invalid swap funding amount');
    }
    final fraction = match[2] ?? '';
    return (
      BigInt.parse('${match[1]}$fraction'),
      fraction.length - int.parse(match[3] ?? '0'),
    );
  }

  if (decimals < 0 || decimals > 255) {
    throw const FormatException('Invalid token decimals');
  }
  final available = decimal(balance);
  final networkFee = decimal(fee);
  final amount = BigInt.parse(amountBaseUnits);
  if (amount.isNegative) return false;
  final scale = [
    0,
    decimals,
    available.$2,
    networkFee.$2,
  ].reduce((a, b) => a > b ? a : b);
  BigInt scaled((BigInt, int) value) =>
      value.$1 * BigInt.from(10).pow(scale - value.$2);
  return scaled(available) >= scaled((amount, decimals)) + scaled(networkFee);
}
