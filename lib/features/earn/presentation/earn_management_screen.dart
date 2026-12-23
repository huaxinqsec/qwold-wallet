import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_management_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_earnings.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_position_valuation.dart';
import 'package:qwold/features/earn/domain/earn_yield_estimate.dart';
import 'package:qwold/features/earn/presentation/earn_activity_list.dart';
import 'package:qwold/features/earn/presentation/earn_pending_supplies.dart';
import 'package:qwold/features/earn/presentation/earn_pending_withdrawals.dart';
import 'package:qwold/features/earn/presentation/earn_positions_widgets.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'solana_staking_screen.dart';
import 'sui_staking_screen.dart';

class EarnManagementScreen extends ConsumerStatefulWidget {
  const EarnManagementScreen({super.key});
  @override
  ConsumerState<EarnManagementScreen> createState() => _EarnManagementState();
}

class _EarnManagementState extends ConsumerState<EarnManagementScreen> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _page));
  Widget _page(BuildContext context) {
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    final wallet = ref.watch(earnManagementWalletProvider);
    final walletId = wallet.hasValue ? wallet.value : null;
    final snapshot = ref.watch(earnPositionsProvider(walletId ?? ''));
    final data = walletId == null || !snapshot.hasValue ? null : snapshot.value;
    final earnings = walletId == null
        ? null
        : ref.watch(earnEarningsProvider(walletId));
    final earned = earnings?.hasValue == true ? earnings!.value : null;
    final quotes = ref.watch(marketQuotesProvider);
    final values = data?.positions
        .map((p) => earnPositionUsd(p, quotes))
        .toList();
    final unavailable =
        snapshot.hasError ||
        data?.partial == true ||
        (values?.any((v) => v == null) ?? false);
    final total = unavailable && (values?.whereType<double>().isEmpty ?? true)
        ? null
        : values?.fold<double>(0, (a, b) => a + (b ?? 0));
    double daily = 0;
    var estimatedPositions = 0;
    for (final p in data?.positions ?? <EarnPosition>[]) {
      final value = earnPositionUsd(p, quotes);
      if (value != null) {
        final estimate = value == 0
            ? 0.0
            : estimateEarnDailyYield(value.toString(), p.asset.apy);
        if (estimate != null) {
          daily += estimate;
          estimatedPositions++;
        }
      }
    }
    final hasDailyEstimate =
        data != null &&
        (estimatedPositions > 0 || (data.positions.isEmpty && !unavailable));
    final secondary = assetColor(context, 0xFFA4A4A4);
    return WalletPageScaffold(
      key: const Key('earn-management-screen'),
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      topBar: WalletTopBar(
        title: t('我的理财', 'My Earn', '我的理財'),
        onBack: () => Navigator.maybePop(context),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        titleColor: assetColor(context, 0xFFF5F5F5),
        navigationIconColor: secondary,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          if (walletId == null) {
            ref.invalidate(earnManagementWalletProvider);
            return;
          }
          ref.invalidate(earnPositionsProvider(walletId));
          ref.invalidate(earnActivityRefreshProvider);
          ref.invalidate(earnEarningsProvider(walletId));
          try {
            await ref.read(earnPositionsProvider(walletId).future);
          } catch (_) {
            /* Shown below. */
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 16, bottom: 32),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: SolanaStakingEntry(),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: SuiStakingEntry(),
            ),
            if (walletId != null) EarnPendingSupplies(walletId: walletId),
            if (walletId != null) EarnPendingWithdrawals(walletId: walletId),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: assetColor(context, 0xFF181818),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AAVE / PORTFOLIO',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 10,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      t('Aave 存款资产', 'Aave supplied assets', 'Aave 存款資產'),
                      style: TextStyle(color: secondary, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      total == null
                          ? '—'
                          : '${unavailable ? '≈ ' : ''}\$ ${total.toStringAsFixed(2)}',
                      key: const Key('earn-management-total'),
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      t('累计收益', 'Total earned', '累計收益'),
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      earned?.ready == true && earned?.totalUsd != null
                          ? formatEarnedUsd(earned!.totalUsd!)
                          : earned?.untracked == true
                          ? t('暂无可核算记录', 'No tracked supplies', '暫無可核算記錄')
                          : earnings?.hasError == true || earned?.failed == true
                          ? t(
                              '暂未更新，向下拉动重试',
                              'Pull down to retry',
                              '暫未更新，向下拉動重試',
                            )
                          : t('收益更新中', 'Updating earnings', '收益更新中'),
                      key: const Key('earn-management-earned'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (earned?.partial == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          t(
                            '已核算部分 · 数据更新中',
                            'Calculated portion · data updating',
                            '已核算部分 · 資料更新中',
                          ),
                          style: TextStyle(fontSize: 11, color: secondary),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      t(
                        '已记录存入的收益按当前价格折算，未扣除网络费',
                        'Tracked supply interest at current prices, before network fees',
                        '已記錄存入的收益按目前價格折算，未扣除網路費',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        color: secondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Divider(color: assetColor(context, 0xFF292929), height: 1),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t('预计每日收益', 'Est. daily earnings', '預計每日收益'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: secondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                !hasDailyEstimate
                                    ? '—'
                                    : daily > 0 && daily < .000001
                                    ? '< \$0.000001'
                                    : '≈ \$${daily.toStringAsFixed(6)}',
                                key: const Key('earn-management-daily'),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                t('持仓数', 'Positions', '持倉數'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: secondary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                data == null ||
                                        (data.positions.isEmpty && unavailable)
                                    ? '—'
                                    : '${data.positions.length}',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      t(
                        '按当前浮动 APY 估算，未扣除网络费用',
                        'At the current variable APY, before network fees',
                        '按目前浮動 APY 估算，未扣除網路費用',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        color: secondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  for (final (index, label) in [
                    t('当前持仓', 'Positions', '目前持倉'),
                    t('存币记录', 'Supply activity', '存幣紀錄'),
                  ].indexed)
                    Expanded(
                      child: TextButton(
                        key: Key('earn-management-tab-$index'),
                        onPressed: () => setState(() => _tab = index),
                        style: TextButton.styleFrom(
                          foregroundColor: _tab == index
                              ? assetColor(context, 0xFFF5F5F5)
                              : secondary,
                          backgroundColor: _tab == index
                              ? assetColor(context, 0xFF181818)
                              : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(label),
                      ),
                    ),
                ],
              ),
            ),
            if (wallet.isLoading && walletId == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(t('正在读取钱包…', 'Loading wallet…', '正在讀取錢包…')),
              )
            else if (wallet.hasError || walletId == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(
                      wallet.hasError
                          ? t(
                              '无法读取钱包，请重试',
                              'Unable to load wallet. Retry.',
                              '無法讀取錢包，請重試',
                            )
                          : t(
                              '请先添加钱包',
                              'Add a wallet to get started',
                              '請先新增錢包',
                            ),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(earnManagementWalletProvider),
                      child: Text(t('重试', 'Retry', '重試')),
                    ),
                  ],
                ),
              )
            else if (_tab == 0)
              EarnPositionsGroup(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                walletId: walletId,
                snapshot: snapshot,
                visible: true,
                quotes: quotes,
                onRefresh: () {
                  ref.invalidate(earnPositionsProvider(walletId));
                  ref.invalidate(earnEarningsProvider(walletId));
                },
              )
            else
              EarnActivityList(key: ValueKey(walletId), walletId: walletId),
          ],
        ),
      ),
    );
  }
}
