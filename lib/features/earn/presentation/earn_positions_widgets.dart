import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_position_valuation.dart';
import 'package:qwold/features/earn/presentation/earn_position_icon.dart';
import 'package:qwold/features/earn/presentation/earn_position_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class EarnPositionsGroup extends StatelessWidget {
  const EarnPositionsGroup({
    required this.walletId,
    required this.snapshot,
    required this.onRefresh,
    required this.visible,
    required this.quotes,
    this.padding = const EdgeInsets.fromLTRB(16, 24, 16, 8),
    super.key,
  });
  final String walletId;
  final EdgeInsets padding;
  final AsyncValue<EarnPositionsSnapshot> snapshot;
  final VoidCallback onRefresh;
  final bool visible;
  final Map<String, Object?> quotes;
  @override
  Widget build(BuildContext context) {
    final data = snapshot.hasValue ? snapshot.value : null;
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    final missingPrices =
        data?.positions.any(
          (position) => earnPositionUsd(position, quotes) == null,
        ) ??
        false;
    final secondary = assetColor(context, 0xFFA4A4A4);
    return Padding(
      key: const Key('earn-positions-group'),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                t('理财资产', 'Earn positions', '理財資產'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              if (snapshot.isLoading || data?.refreshing == true)
                Text(
                  t('更新中…', 'Updating…', '更新中…'),
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
              IconButton(
                key: const Key('earn-positions-refresh'),
                tooltip: t('刷新持仓', 'Refresh positions', '重新整理持倉'),
                onPressed: snapshot.isLoading || data?.refreshing == true
                    ? null
                    : onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (snapshot.hasError ||
              data?.refreshError == true ||
              ((data?.partial == true || missingPrices) &&
                  data?.refreshing != true))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Tooltip(
                key: const Key('earn-positions-status'),
                triggerMode: TooltipTriggerMode.tap,
                message: t(
                  '部分网络、持仓或价格未能更新。合计和每日预估收益仅按已获取的数据计算，可点击刷新重试。',
                  'Some networks, positions or prices could not be updated. Totals and daily estimates use available data. Refresh to retry.',
                  '部分網路、持倉或價格未能更新。合計和每日預估收益僅按已取得的資料計算，可點擊重新整理重試。',
                ),
                child: Text(
                  snapshot.hasError || data?.refreshError == true
                      ? t(
                          '持仓暂时无法更新，请重试',
                          'Positions could not be updated. Retry.',
                          '持倉暫時無法更新，請重試',
                        )
                      : t(
                          '当前为部分持仓估算 ⓘ',
                          'Estimates based on available positions ⓘ',
                          '目前為部分持倉估算 ⓘ',
                        ),
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
              ),
            ),
          if (data != null &&
              data.positions.isEmpty &&
              !snapshot.hasError &&
              !data.partial)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Icon(Icons.savings_outlined, color: secondary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      t(
                        '暂无 Aave 持仓，存入后将在这里显示',
                        'Your Aave deposits will appear here.',
                        '暫無 Aave 持倉，存入後將在此顯示',
                      ),
                      style: TextStyle(color: secondary, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          for (final position in data?.positions ?? <EarnPosition>[]) ...[
            Material(
              color: assetColor(context, 0xFF181818),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: ValueKey('earn-position-${position.id}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EarnPositionScreen(
                      walletId: walletId,
                      initial: position,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      EarnPositionIcon(position: position),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t(
                                '${position.asset.symbol} 存款',
                                '${position.asset.symbol} deposit',
                                '${position.asset.symbol} 存款',
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Aave V3 · ${position.networkName}',
                              style: TextStyle(fontSize: 12, color: secondary),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              t(
                                '当前 APY ${position.asset.apyLabel}',
                                'APY ${position.asset.apyLabel}',
                                '目前 APY ${position.asset.apyLabel}',
                              ),
                              style: TextStyle(fontSize: 12, color: secondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              visible
                                  ? formatEarnBalance(position.balance)
                                  : '••••',
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              visible
                                  ? (earnPositionUsd(position, quotes) == null
                                        ? '—'
                                        : '≈ \$${earnPositionUsd(position, quotes)!.toStringAsFixed(2)}')
                                  : '••••',
                              style: TextStyle(fontSize: 12, color: secondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: secondary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}
