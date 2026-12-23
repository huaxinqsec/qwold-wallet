import 'dart:async';

import 'package:qwold/features/earn/application/earn_management_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/earn/presentation/earn_position_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A confirmed supply may precede the server's position snapshot. Never invent
/// an initial balance from the supplied amount or interpret a stale scan as zero.
class EarnSuppliedPositionScreen extends ConsumerStatefulWidget {
  const EarnSuppliedPositionScreen({
    required this.walletId,
    required this.owner,
    required this.asset,
    required this.networkName,
    super.key,
  });
  final String walletId, owner, networkName;
  final EarnAsset asset;
  @override
  ConsumerState<EarnSuppliedPositionScreen> createState() =>
      _SuppliedPositionState();
}

class _SuppliedPositionState extends ConsumerState<EarnSuppliedPositionScreen> {
  Timer? _timer;
  int _attempts = 0;
  EarnPosition? _position;

  @override
  void initState() {
    super.initState();
    _startRefresh();
  }

  void _startRefresh() {
    _timer?.cancel();
    _attempts = 0;
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (_position != null || _attempts >= 20) {
        timer.cancel();
        if (mounted) setState(() {});
        return;
      }
      final currentWallet = ref.read(earnManagementWalletProvider);
      if (!currentWallet.hasValue || currentWallet.value != widget.walletId) {
        return;
      }
      _attempts++;
      final snapshot = ref.read(earnPositionsProvider(widget.walletId));
      if (!snapshot.isLoading) {
        ref.invalidate(earnPositionsProvider(widget.walletId));
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wallet = ref.watch(earnManagementWalletProvider);
    final sameWallet = wallet.hasValue && wallet.value == widget.walletId;
    final snapshot = sameWallet
        ? ref.watch(earnPositionsProvider(widget.walletId))
        : null;
    final current = snapshot?.hasValue == true
        ? snapshot!.value?.positions
              .where(
                (p) =>
                    p.asset.id.toLowerCase() == widget.asset.id.toLowerCase() &&
                    p.owner.toLowerCase() == widget.owner.toLowerCase(),
              )
              .firstOrNull
        : null;
    // Keep the last real snapshot while a refresh is in flight.
    if (current != null) _position = current;
    if (sameWallet && _position != null) {
      return EarnPositionScreen(walletId: widget.walletId, initial: _position!);
    }
    return AssetFlowTheme(
      child: Builder(
        builder: (context) {
          String t(String zh, String en, String tw) =>
              walletText(context, zh: zh, en: en, zhTw: tw);
          final changed = wallet.hasValue && !sameWallet;
          final failed = wallet.hasError || snapshot?.hasError == true;
          final stopped = _attempts >= 20;
          final secondary = assetColor(context, 0xFFA4A4A4);
          return WalletPageScaffold(
            key: const Key('earn-supplied-position-sync'),
            backgroundColor: assetColor(context, 0xFF0B0B0B),
            topBar: WalletTopBar(
              title: t('持仓详情', 'Position details', '持倉詳情'),
              onBack: () => Navigator.maybePop(context),
              backgroundColor: assetColor(context, 0xFF0B0B0B),
              titleColor: assetColor(context, 0xFFF5F5F5),
              navigationIconColor: secondary,
            ),
            body: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Row(
                  children: [
                    WalletTokenIcon(
                      primaryAsset: earnTokenIconAsset(
                        widget.asset.networkId,
                        widget.asset.address,
                      ),
                      primarySymbol: widget.asset.symbol,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.asset.symbol,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Aave · ${widget.networkName}',
                            style: TextStyle(color: secondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                Row(
                  children: [
                    Icon(
                      changed
                          ? Icons.account_balance_wallet_outlined
                          : failed || stopped
                          ? Icons.info_outline
                          : Icons.sync_outlined,
                      size: 20,
                      color: secondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        changed
                            ? t('钱包已切换', 'Wallet changed', '錢包已切換')
                            : failed || stopped
                            ? t('持仓暂未同步', 'Position not synced yet', '持倉暫未同步')
                            : t('正在同步持仓', 'Syncing position', '正在同步持倉'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    changed
                        ? t(
                            '请切回原钱包查看这笔存入的持仓。',
                            'Switch back to the original wallet to view this position.',
                            '請切回原錢包查看這筆存入的持倉。',
                          )
                        : failed || stopped
                        ? t(
                            '链上存入已确认，持仓数据暂未同步。请稍后刷新，无需再次存入。',
                            'Your supply is confirmed on-chain. Position data is not synced yet. Refresh shortly; do not supply again.',
                            '鏈上存入已確認，持倉資料暫未同步。請稍後重新整理，無需再次存入。',
                          )
                        : t(
                            '链上已确认，正在同步持仓余额。你可以离开此页，稍后在我的理财查看，无需再次存入。',
                            'Confirmed on-chain. Syncing your position balance. You can leave and check My Earn later; do not supply again.',
                            '鏈上已確認，正在同步持倉餘額。你可以離開此頁，稍後在我的理財查看，無需再次存入。',
                          ),
                    style: TextStyle(color: secondary, height: 1.6),
                  ),
                ),
                if (!changed && (failed || stopped))
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: TextButton.icon(
                      key: const Key('earn-supplied-position-refresh'),
                      onPressed: snapshot?.isLoading == true
                          ? null
                          : () {
                              ref.invalidate(earnManagementWalletProvider);
                              ref.invalidate(
                                earnPositionsProvider(widget.walletId),
                              );
                              setState(_startRefresh);
                            },
                      icon: const Icon(Icons.refresh, size: 20),
                      label: Text(t('刷新持仓', 'Refresh position', '重新整理持倉')),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
