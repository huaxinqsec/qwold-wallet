import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/earn/application/earn_supply_pending.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/presentation/earn_supply_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class EarnPendingSupplies extends ConsumerWidget {
  const EarnPendingSupplies({required this.walletId, super.key});
  final String walletId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Detail pages own their status polling while they are on top.
    if (ModalRoute.isCurrentOf(context) != false) {
      ref.watch(earnSupplyTrackingProvider(walletId));
    }
    final pending = ref.watch(earnPendingSuppliesProvider(walletId));
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    if (pending.hasError) {
      return TextButton.icon(
        onPressed: () => ref.invalidate(earnPendingSuppliesProvider(walletId)),
        icon: const Icon(Icons.info_outline, size: 18),
        label: Text(
          t(
            '待确认存入读取失败，点击重试',
            'Pending supplies unavailable. Retry.',
            '待確認存入讀取失敗，點擊重試',
          ),
        ),
      );
    }
    final entries = pending.value ?? const [];
    if (entries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Column(
        children: [for (final entry in entries) _entry(context, ref, entry, t)],
      ),
    );
  }

  Widget _entry(
    BuildContext context,
    WidgetRef ref,
    Map<String, Object?> entry,
    String Function(String, String, String) t,
  ) {
    final asset = EarnAsset.fromJson(
      Map<String, dynamic>.from(entry['asset']! as Map),
    );
    final confirmed = entry['status'] == 'confirmed';
    final reverted = entry['status'] == 'reverted';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: assetColor(context, 0xFF181818),
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: Icon(
            confirmed
                ? Icons.check_circle_outline
                : reverted
                ? Icons.error_outline
                : Icons.schedule_outlined,
          ),
          title: Text(
            confirmed
                ? t(
                    '${asset.symbol} 存入成功',
                    '${asset.symbol} supply successful',
                    '${asset.symbol} 存入成功',
                  )
                : reverted
                ? t(
                    '${asset.symbol} 存入失败',
                    '${asset.symbol} supply failed',
                    '${asset.symbol} 存入失敗',
                  )
                : t(
                    '${asset.symbol} 存入待确认',
                    '${asset.symbol} supply pending',
                    '${asset.symbol} 存入待確認',
                  ),
          ),
          subtitle: Text(
            confirmed
                ? t(
                    '资产已存入 Aave，点击查看',
                    'Assets supplied. View details.',
                    '資產已存入 Aave，點擊查看',
                  )
                : reverted
                ? t(
                    '链上执行失败，点击查看',
                    'Reverted on-chain. View details.',
                    '鏈上執行失敗，點擊查看',
                  )
                : t(
                    '后台自动确认，无需等待',
                    'Confirming in the background',
                    '背景自動確認，無需等待',
                  ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            await Navigator.push<EarnSupplyResult>(
              context,
              MaterialPageRoute(
                builder: (_) => EarnSupplyConfirmScreen(
                  walletId: walletId,
                  asset: asset,
                  networkName: entry['networkName']! as String,
                  amount: entry['amount']! as String,
                  balance: WalletAssetBalanceRecord.fromJson(
                    Map<String, Object?>.from(entry['balanceSnapshot']! as Map),
                  ),
                ),
              ),
            );
            if (context.mounted) {
              ref.invalidate(earnPendingSuppliesProvider(walletId));
            }
          },
        ),
      ),
    );
  }
}
