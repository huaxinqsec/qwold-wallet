import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/data/earn_withdraw_client.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String earnWithdrawCacheKey(String walletId, EarnPosition position) =>
    'earn_withdraw:v2:$walletId:mainnet:${position.id}';

final earnWithdrawPendingLoaderProvider =
    Provider<Future<Map<String, Object?>?> Function(String)>(
      (ref) => (key) async {
        final cache = await ref.read(cacheRepositoryProvider.future);
        final data = await cache.get(key);
        if (data == null) return null;
        if (data is! Map) {
          throw const FormatException('Invalid pending withdrawal');
        }
        return Map<String, Object?>.from(data);
      },
    );

// Query persisted transactions directly: a fully redeemed position may already
// have disappeared from the holdings list while its receipt is still pending.
final earnPendingWithdrawalsProvider = FutureProvider.autoDispose
    .family<List<Map<String, Object?>>, String>((ref, walletId) async {
      if (ref.watch(walletNetworkProvider) != WalletNetwork.mainnet) return [];
      final prefix = 'earn_withdraw:v2:$walletId:mainnet:';
      final cache = await ref.read(cacheRepositoryProvider.future);
      final rows = await cache.database.query(
        'app_state',
        columns: ['value'],
        where: 'substr(key, 1, ?) = ?',
        whereArgs: [prefix.length, prefix],
      );
      return rows.map((row) {
        final entry = Map<String, Object?>.from(
          jsonDecode(row['value']! as String) as Map,
        );
        EarnPosition.fromJson(
          Map<String, dynamic>.from(entry['position']! as Map),
        );
        if (entry['amount'] is! String ||
            entry['withdrawAll'] is! bool ||
            entry['txid'] is! String) {
          throw const FormatException('Invalid pending withdrawal');
        }
        return entry;
      }).toList();
    });

// Reconcile independently: slow RPC reads must not hide local submissions.
final earnWithdrawalTrackingProvider = FutureProvider.autoDispose
    .family<void, String>((ref, walletId) async {
      if (ref.watch(walletNetworkProvider) != WalletNetwork.mainnet) return;
      final entries = await ref.watch(
        earnPendingWithdrawalsProvider(walletId).future,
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
          final position = EarnPosition.fromJson(
            Map<String, dynamic>.from(entry['position']! as Map),
          );
          final response = await ref.read(earnWithdrawClientProvider).request({
            'operation': 'status',
            'chainId': position.asset.networkId.toString(),
            'marketAddress': position.asset.marketAddress,
            'contractAddress': position.asset.address,
            'senderAddr': position.owner,
            'amount': entry['amount'],
            'decimals': entry['decimals'] ?? position.decimals,
            'withdrawAll': entry['withdrawAll'],
            'txid': entry['txid'],
          });
          final status = response['status'];
          if (status != 'confirmed' && status != 'reverted') continue;
          final amount = response['amount']?.toString() ?? '';
          if (status == 'confirmed' &&
              (!isEarnDepositAmount(amount) ||
                  (entry['withdrawAll'] != true &&
                      compareEarnAmounts(amount, entry['amount']! as String) !=
                          0))) {
            throw const FormatException('Invalid confirmed withdrawal amount');
          }
          final key = earnWithdrawCacheKey(walletId, position);
          final current = await cache.get(key);
          // Never recreate an entry acknowledged while this request was in flight.
          if (current is! Map || current['txid'] != entry['txid']) continue;
          final updated = <String, Object?>{
            ...Map<String, Object?>.from(current),
            'status': status,
            if (status == 'confirmed') 'confirmedAmount': amount,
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
            ref.invalidate(earnPendingWithdrawalsProvider(walletId));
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
