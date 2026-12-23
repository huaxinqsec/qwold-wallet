import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_position_valuation.dart';
import 'package:qwold/features/earn/domain/earn_yield_estimate.dart';
import 'package:qwold/features/earn/presentation/earn_deposit_screen.dart';
import 'package:qwold/features/earn/presentation/earn_position_icon.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class EarnPositionScreen extends ConsumerWidget {
  const EarnPositionScreen({
    required this.walletId,
    required this.initial,
    super.key,
  });
  final String walletId;
  final EarnPosition initial;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earnings = ref.watch(earnEarningsProvider(walletId));
    final earned = earnings.hasValue
        ? earnings.value?.items
              .where((e) => e.id.toLowerCase() == initial.id.toLowerCase())
              .firstOrNull
        : null;
    final snapshot = ref.watch(earnPositionsProvider(walletId));
    final data = snapshot.hasValue ? snapshot.value : null;
    final current = data?.positions
        .where((p) => p.id.toLowerCase() == initial.id.toLowerCase())
        .firstOrNull;
    // Absence is a closed position only after a complete successful scan.
    final closed =
        data != null && !data.partial && !snapshot.hasError && current == null;
    final position = current ?? initial;
    final amount = closed ? '0' : position.balance;
    final daily = estimateEarnDailyYield(amount, position.asset.apy);
    final annual = double.parse(amount) * position.asset.apy;
    final usd = closed
        ? 0.0
        : earnPositionUsd(position, ref.watch(marketQuotesProvider));
    return AssetFlowTheme(
      child: Builder(
        builder: (context) {
          String t(String zh, String en, String tw) =>
              walletText(context, zh: zh, en: en, zhTw: tw);
          final secondary = assetColor(context, 0xFFA4A4A4);
          Widget row(String label, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          );
          Widget contract(String label, String value) => Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: secondary)),
                const SizedBox(height: 6),
                SelectableText(
                  value,
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
          );
          Widget panel(Widget child) => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: assetColor(context, 0xFF181818),
              borderRadius: BorderRadius.circular(16),
            ),
            child: child,
          );
          return WalletPageScaffold(
            key: const Key('earn-position-screen'),
            backgroundColor: assetColor(context, 0xFF0B0B0B),
            topBar: WalletTopBar(
              title: t('持仓详情', 'Position details', '持倉詳情'),
              onBack: () => Navigator.maybePop(context),
              backgroundColor: assetColor(context, 0xFF0B0B0B),
              titleColor: assetColor(context, 0xFFF5F5F5),
              navigationIconColor: secondary,
            ),
            body: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(earnPositionsProvider(walletId));
                ref.invalidate(earnEarningsProvider(walletId));
                try {
                  await ref.read(earnPositionsProvider(walletId).future);
                } catch (_) {
                  // The provider renders the failure beside the retained data.
                }
              },
              child: ListView(
                key: const Key('earn-position-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                children: [
                  Row(
                    children: [
                      EarnPositionIcon(position: position),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${position.asset.symbol} · Aave V3',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              position.networkName,
                              style: TextStyle(fontSize: 13, color: secondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('earn-position-refresh'),
                        onPressed: snapshot.isLoading
                            ? null
                            : () {
                                ref.invalidate(earnPositionsProvider(walletId));
                                ref.invalidate(earnEarningsProvider(walletId));
                              },
                        tooltip: t('刷新持仓', 'Refresh position', '重新整理持倉'),
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('当前存款余额', 'Supplied balance', '目前存款餘額'),
                          style: TextStyle(fontSize: 13, color: secondary),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(
                              formatEarnBalance(amount),
                              key: const Key('earn-position-balance'),
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              position.asset.symbol,
                              style: TextStyle(fontSize: 16, color: secondary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          usd == null
                              ? t('估值暂不可用', 'Valuation unavailable', '估值暫不可用')
                              : '≈ \$${usd.toStringAsFixed(2)}',
                          style: TextStyle(color: secondary, fontSize: 14),
                        ),
                        const SizedBox(height: 16),
                        Divider(
                          color: assetColor(context, 0xFF292929),
                          height: 1,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t(
                            '包含已计入余额的收益',
                            'Includes interest accrued in the balance',
                            '包含已計入餘額的收益',
                          ),
                          style: TextStyle(fontSize: 12, color: secondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        row(
                          t('累计收益', 'Total earned', '累計收益'),
                          earned?.ready == true && earned?.earned != null
                              ? '${formatEarnedAmount(earned!.earned!)} ${position.asset.symbol}'
                              : earned?.untracked == true ||
                                    earnings.value?.untracked == true
                              ? t('暂无可核算记录', 'No tracked supplies', '暫無可核算記錄')
                              : earnings.hasError ||
                                    earned?.failed == true ||
                                    earnings.value?.failed == true
                              ? t(
                                  '暂未更新，下拉重试',
                                  'Pull down to retry',
                                  '暫未更新，下拉重試',
                                )
                              : t('收益核算中', 'Calculating earnings', '收益核算中'),
                        ),
                        row(
                          t('当前 APY', 'Current APY', '目前 APY'),
                          position.asset.apyLabel,
                        ),
                        row(
                          t('预计每日收益', 'Estimated daily earnings', '預計每日收益'),
                          closed
                              ? '0 ${position.asset.symbol}'
                              : daily == null
                              ? '—'
                              : '≈ ${compactCryptoValue(daily)} ${position.asset.symbol}',
                        ),
                        row(
                          t('预计年度收益', 'Estimated annual earnings', '預計年度收益'),
                          closed
                              ? '0 ${position.asset.symbol}'
                              : annual.isFinite
                              ? '≈ ${compactCryptoValue(annual)} ${position.asset.symbol}'
                              : '—',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          t(
                            '按当前 APY 估算，利率浮动，未扣除网络费用；预估收益不等于历史已赚收益。',
                            'Estimates use the current variable APY and exclude network fees. They are not historical earnings.',
                            '按目前 APY 估算，利率浮動，未扣除網路費用；預估收益不等於歷史已賺收益。',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('earn-position-add-supply'),
                          onPressed:
                              !position.asset.paused && !position.asset.frozen
                              ? () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => EarnDepositScreen(
                                      asset: position.asset,
                                      networkName: position.networkName,
                                    ),
                                  ),
                                )
                              : null,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(t('继续存入', 'Supply more', '繼續存入')),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('earn-position-withdraw'),
                          onPressed: closed
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => EarnWithdrawScreen(
                                      walletId: walletId,
                                      initial: position,
                                    ),
                                  ),
                                ),
                          icon: const Icon(
                            Icons.arrow_outward_rounded,
                            size: 18,
                          ),
                          label: Text(t('提取', 'Withdraw', '提取')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    t(
                      '提取功能当前提供流程预览，尚未接入链上提交。',
                      'Withdrawals currently offer a preview; on-chain submission is not connected.',
                      '提取功能目前提供流程預覽，尚未接入鏈上提交。',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: secondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (snapshot.isLoading)
                    Text(
                      t(
                        '正在更新链上持仓…',
                        'Updating on-chain position…',
                        '正在更新鏈上持倉…',
                      ),
                      style: TextStyle(color: secondary, fontSize: 12),
                    ),
                  if (snapshot.hasError || data?.partial == true)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        t(
                          '持仓未能完整更新，以下信息可能不是最新。请重试。',
                          'The position could not be fully updated. Displayed information may be out of date. Retry.',
                          '持倉未能完整更新，以下資訊可能不是最新。請重試。',
                        ),
                        style: TextStyle(fontSize: 12, color: secondary),
                      ),
                    ),
                  row(t('协议', 'Protocol', '協議'), 'Aave V3'),
                  row(
                    t('网络', 'Network', '網路'),
                    '${position.networkName} · ${position.asset.networkId}',
                  ),
                  row(t('市场', 'Market', '市場'), position.asset.market),
                  row(
                    t('持仓状态', 'Position status', '持倉狀態'),
                    closed
                        ? t('无持仓', 'No position', '無持倉')
                        : t('持有中', 'Active', '持有中'),
                  ),
                  row(
                    t('市场状态', 'Market status', '市場狀態'),
                    position.asset.paused
                        ? t('已暂停', 'Paused', '已暫停')
                        : position.asset.frozen
                        ? t('暂停新增存入', 'New supply frozen', '暫停新增存入')
                        : t('正常', 'Active', '正常'),
                  ),
                  row(t('凭证币', 'Receipt token', '憑證幣'), position.receiptSymbol),
                  row(
                    t('余额更新时间', 'Balance updated', '餘額更新時間'),
                    (current?.updatedAt ??
                            (closed ? data.updatedAt : initial.updatedAt))
                        .toLocal()
                        .toString()
                        .split('.')
                        .first,
                  ),
                  if (!closed)
                    row(
                      t('查询区块', 'Snapshot block', '查詢區塊'),
                      position.blockNumber.toString(),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    t(
                      '存款由 Aave 凭证币代表，不会与凭证币重复计入总资产。',
                      'Your receipt token represents this deposit; its value is counted once.',
                      '存款由 Aave 憑證幣代表，不會與憑證幣重複計入總資產。',
                    ),
                    style: TextStyle(
                      color: secondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  contract(
                    t('持仓账户', 'Position account', '持倉帳戶'),
                    position.owner,
                  ),
                  contract(
                    t('市场合约', 'Market contract', '市場合約'),
                    position.asset.marketAddress,
                  ),
                  contract(
                    t('底层资产合约', 'Underlying asset contract', '底層資產合約'),
                    position.asset.address,
                  ),
                  contract(
                    t('凭证币合约', 'Receipt token contract', '憑證幣合約'),
                    position.receiptAddress,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
