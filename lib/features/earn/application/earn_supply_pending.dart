import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/data/earn_supply_client.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String earnSupplyCacheKey(String walletId, EarnAsset asset) =>
    'earn_supply:v2:$walletId:mainnet:${asset.id}';

// Pending supplies must be visible before a confirmed position exists.
final earnPendingSuppliesProvider = FutureProvider.autoDispose
    .family<List<Map<String, Object?>>, String>((ref, walletId) async {
      if (ref.watch(walletNetworkProvider) != WalletNetwork.mainnet) return [];
      final prefix = 'earn_supply:v2:$walletId:mainnet:';
      final cache = await ref.read(cacheRepositoryProvider.future);
      final rows = await cache.database.query(
        'app_state',
        columns: ['value'],
        where: 'substr(key, 1, ?) = ?',
        whereArgs: [prefix.length, prefix],
      );
      return rows
          .map((row) {
            final entry = Map<String, Object?>.from(
              jsonDecode(row['value']! as String) as Map,
            );
            return entry;
          })
          .where(
            (entry) => entry['action'] == 'supply' && entry['asset'] is Map,
          )
          .map((entry) {
            EarnAsset.fromJson(
              Map<String, dynamic>.from(entry['asset']! as Map),
            );
            if (entry['amount'] is! String ||
                entry['senderAddr'] is! String ||
                entry['networkName'] is! String ||
                entry['balanceSnapshot'] is! Map ||
                entry['decimals'] is! int ||
                entry['txid'] is! String) {
              throw const FormatException('Invalid pending supply');
            }
            return entry;
          })
          .toList();
    });

// Reconcile independently: slow RPC reads must not hide local submissions.
final earnSupplyTrackingProvider = FutureProvider.autoDispose
    .family<void, String>((ref, walletId) async {
      if (ref.watch(walletNetworkProvider) != WalletNetwork.mainnet) return;
      final entries = await ref.watch(
        earnPendingSuppliesProvider(walletId).future,
      );
      if (!ref.mounted) return;
      final cache = await ref.read(cacheRepositoryProvider.future);
      var tracking = false;
      for (var index = 0; index < entries.length; index++) {
        if (!ref.mounted) return;
        final entry = entries[index];
        if (entry['status'] == 'confirmed' || entry['status'] == 'reverted') {
          continue;
        }
        tracking = true;
        try {
          final asset = EarnAsset.fromJson(
            Map<String, dynamic>.from(entry['asset']! as Map),
          );
          final response = await ref.read(earnSupplyClientProvider).request({
            'operation': 'status',
            'chainId': asset.networkId.toString(),
            'marketAddress': asset.marketAddress,
            'contractAddress': asset.address,
            'senderAddr': entry['senderAddr'],
            'amount': entry['amount'],
            'decimals': entry['decimals'],
            'action': 'supply',
            'txid': entry['txid'],
          });
          final status = response['status'];
          if (status != 'confirmed' && status != 'reverted') continue;
          final key = earnSupplyCacheKey(walletId, asset);
          final current = await cache.get(key);
          // Never recreate an entry acknowledged while this request was in flight.
          if (current is! Map || current['txid'] != entry['txid']) continue;
          final updated = <String, Object?>{
            ...Map<String, Object?>.from(current),
            'status': status,
          };
          // Compare-and-update avoids resurrecting a dismissed transaction or
          // overwriting a newly signed one during an in-flight status request.
          final changed = await cache.database.update(
            'app_state',
            {
              'value': jsonEncode(updated),
              'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'key = ? AND value = ?',
            whereArgs: [key, jsonEncode(current)],
          );
          if (changed == 0) continue;
          if (ref.mounted) {
            ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
            ref.invalidate(earnPositionsProvider(walletId));
            ref.invalidate(earnEarningsProvider(walletId));
            ref.invalidate(earnActivityRefreshProvider);
            ref.invalidate(earnPendingSuppliesProvider(walletId));
          }
        } catch (_) {
          // Failed status reads do not turn an unknown transaction into a failure.
        }
      }
      if (ref.mounted && tracking) {
        final timer = Timer(const Duration(seconds: 4), ref.invalidateSelf);
        ref.onDispose(timer.cancel);
      }
    });
