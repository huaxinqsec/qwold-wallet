import 'dart:async';

import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/domain/earn_activity.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/transaction_history_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class EarnActivityList extends ConsumerStatefulWidget {
  const EarnActivityList({required this.walletId, super.key});
  final String walletId;
  @override
  ConsumerState<EarnActivityList> createState() => _EarnActivityState();
}

class _EarnActivityState extends ConsumerState<EarnActivityList> {
  final List<EarnSupplyActivity> _records = [];
  Timer? _poll;
  bool _refreshing = false, _coverageIncomplete = false;
  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  bool _busy = true, _failed = false, _more = true;
  int _offset = 0, _generation = 0;
  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy && !reset && _offset != 0) return;
    _poll?.cancel();
    final generation = reset ? ++_generation : _generation;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final page = await ref.read(earnActivityPageLoaderProvider)(
        widget.walletId,
        reset ? 0 : _offset,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) {
          _records.clear();
          _offset = 0;
        }
        _records.addAll(page.items);
        _offset += page.items.length;
        _more = page.hasMore;
        _refreshing = page.refreshing;
        _coverageIncomplete = page.coverageIncomplete;
        if (page.refreshing) {
          _poll = Timer(const Duration(seconds: 2), () => _load(reset: true));
        }
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      earnActivityRefreshProvider,
      (_, _) => unawaited(_load(reset: true)),
    );
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    final secondary = assetColor(context, 0xFFA4A4A4);
    final activities = _records;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('存币记录', 'Earn activity', '存幣紀錄'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _failed
                      ? t('更新失败', 'Update failed', '更新失敗')
                      : _busy || _refreshing
                      ? t('更新中…', 'Updating…', '更新中…')
                      : _coverageIncomplete
                      ? t('部分市场待同步', 'Some markets pending', '部分市場待同步')
                      : t(
                          '链上存入与提取记录',
                          'On-chain supplies & withdrawals',
                          '鏈上存入與提取紀錄',
                        ),
                  key: const Key('earn-activity-status'),
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
                ),
              ),
              if (_coverageIncomplete && !_failed && !_busy && !_refreshing)
                Tooltip(
                  message: t(
                    '部分市场信息尚未同步，已显示的存币记录不受影响。',
                    'Some market information is pending. Displayed records are unaffected.',
                    '部分市場資訊尚未同步，已顯示的存幣紀錄不受影響。',
                  ),
                  triggerMode: TooltipTriggerMode.tap,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.info_outline, color: secondary, size: 16),
                  ),
                ),
              if (_failed)
                TextButton(
                  onPressed: _busy ? null : () => unawaited(_load(reset: true)),
                  child: Text(t('重试', 'Retry', '重試')),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (final activity in activities) _tile(context, activity),
          if (activities.isEmpty && !_failed && !_busy && !_refreshing)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 32,
                      color: secondary,
                    ),
                    const SizedBox(height: 12),
                    Text(t('暂无已同步记录', 'No synced activity', '暫無已同步紀錄')),
                  ],
                ),
              ),
            ),
          if (_more && !_failed && !_busy)
            Center(
              child: TextButton(
                onPressed: () => _load(),
                child: Text(t('加载更早记录', 'Load earlier activity', '載入更早紀錄')),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, EarnSupplyActivity activity) {
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    final row = activity.transfer;
    final secondary = assetColor(context, 0xFFA4A4A4);
    return InkWell(
      key: ValueKey('earn-activity-${row.id}'),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: assetColor(context, 0xFF181818),
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  activity.withdrawal
                      ? t('提取记录', 'Withdrawal activity', '提取紀錄')
                      : t('存币记录', 'Supply activity', '存幣紀錄'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  '${compactCryptoText(row.amount)} ${activity.asset.symbol}',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                Text('Aave V3 · ${transactionHistoryNetworkName(row)}'),
                const SizedBox(height: 12),
                Text(
                  transactionHistoryFormattedTimestamp(context, row.sendTime),
                ),
                const SizedBox(height: 12),
                Text(
                  activity.confirmed
                      ? t('链上已确认', 'Confirmed on-chain', '鏈上已確認')
                      : t('等待确认', 'Awaiting confirmation', '等待確認'),
                ),
                const SizedBox(height: 24),
                Text(
                  activity.withdrawal
                      ? t('接收账户', 'Receiving account', '接收帳戶')
                      : t('存币账户', 'Supply account', '存幣帳戶'),
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  activity.withdrawal ? row.toAddress : row.sendAddress,
                ),
                const SizedBox(height: 24),
                Text(
                  t('交易哈希', 'Transaction hash', '交易雜湊'),
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(height: 8),
                SelectableText(row.txid),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: row.txid));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            t('已复制交易哈希', 'Transaction hash copied', '已複製交易雜湊'),
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: Text(t('复制哈希', 'Copy hash', '複製雜湊')),
                ),
              ],
            ),
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: assetColor(context, 0xFF292929),
              width: .5,
            ),
          ),
        ),
        child: Row(
          children: [
            WalletTokenIcon(
              primarySymbol: activity.asset.symbol,
              primaryAsset: earnTokenIconAsset(
                activity.asset.networkId,
                activity.asset.address,
              ),
              size: 36,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${activity.withdrawal ? t('提取', 'Withdraw', '提取') : t('存入', 'Supply', '存入')} ${activity.asset.symbol}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    transactionHistoryNetworkName(row),
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    transactionHistoryFormattedTimestamp(context, row.sendTime),
                    style: TextStyle(fontSize: 11, color: secondary),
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
                    compactCryptoText(row.amount),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    activity.confirmed
                        ? t('已确认', 'Confirmed', '已確認')
                        : t('待确认', 'Pending', '待確認'),
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
