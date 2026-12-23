import 'dart:async';

import 'package:qwold/features/earn/application/sui_staking_provider.dart';
import 'package:qwold/features/earn/domain/sui_staking.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sui_staking_action_screen.dart';

String suiStakingText(BuildContext context, String zh, String en, String tw) =>
    walletText(context, zh: zh, en: en, zhTw: tw);

class SuiStakingEntry extends ConsumerWidget {
  const SuiStakingEntry({this.onlyFunded = false, super.key});
  final bool onlyFunded;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onlyFunded) {
      final snapshot = ref.watch(suiStakingSnapshotProvider).asData?.value;
      if (snapshot == null ||
          BigInt.parse(snapshot.balanceMist) == BigInt.zero &&
              snapshot.positions.isEmpty) {
        return const SizedBox.shrink();
      }
    }
    return Material(
      color: assetColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const Key('solana-staking-entry'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SuiStakingScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const WalletTokenIcon(primarySymbol: 'SUI', size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      suiStakingText(
                        context,
                        'SUI 原生质押',
                        'SUI native staking',
                        'SUI 原生質押',
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      suiStakingText(
                        context,
                        '链上生息 · 自主持有提款权限',
                        'On-chain rewards · You control withdrawals',
                        '鏈上生息 · 自主持有提款權限',
                      ),
                      style: TextStyle(
                        color: assetColor(context, 0xFFA4A4A4),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

class SuiStakingScreen extends ConsumerStatefulWidget {
  const SuiStakingScreen({super.key});
  @override
  ConsumerState<SuiStakingScreen> createState() => _SuiStakingScreenState();
}

class _SuiStakingScreenState extends ConsumerState<SuiStakingScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) _refresh();
    });
  }

  void _refresh({bool publicData = false}) {
    ref.invalidate(suiStakingSnapshotProvider);
    ref.invalidate(suiStakingCachedSnapshotProvider);
    ref.invalidate(suiStakingPendingProvider);
    if (publicData) {
      for (final s in ['validators', 'catalog']) {
        ref.invalidate(suiStakingPublicProvider(s));
        ref.invalidate(suiStakingCachedPublicProvider(s));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _refresh();
      _start();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open(
    SuiStakingWallet wallet,
    SuiStakingSnapshot? snapshot,
    String action, [
    SuiStakePosition? position,
  ]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SuiStakingActionScreen(
          wallet: wallet,
          snapshot: snapshot,
          action: action,
          position: position,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _page));
  Widget _page(BuildContext context) {
    String t(String zh, String en, String tw) =>
        suiStakingText(context, zh, en, tw);
    final walletState = ref.watch(suiStakingWalletProvider),
        state = ref.watch(suiStakingSnapshotProvider);
    final wallet = walletState.asData?.value;
    final cached = ref.watch(suiStakingCachedSnapshotProvider).value;
    final candidate = state.value ?? cached;
    final account =
        wallet != null &&
            candidate?.owner == wallet.owner &&
            candidate?.network == wallet.network
        ? candidate
        : null;
    final validatorsState = ref.watch(suiStakingPublicProvider('validators'));
    final catalogState = ref.watch(suiStakingPublicProvider('catalog'));
    final cachedValidators = ref
        .watch(suiStakingCachedPublicProvider('validators'))
        .value;
    final cachedCatalog = ref
        .watch(suiStakingCachedPublicProvider('catalog'))
        .value;
    final validators = validatorsState.value ?? cachedValidators;
    final catalog = catalogState.value ?? cachedCatalog;
    final rates = {
      for (final v in catalog?['validators'] as List? ?? [])
        (v as Map)['validatorAddress']: v['estimatedApy'],
    };
    final rows = validators?['network'] == wallet?.network
        ? (validators?['validators'] as List? ?? [])
        : <dynamic>[];
    final merged = <String, Object?>{
      'validators': [
        for (final v in rows)
          {
            ...Map<String, Object?>.from(v as Map),
            'estimatedApy': catalog?['network'] == wallet?.network
                ? rates[v['validatorAddress']]
                : null,
          },
      ],
    };
    final rewardData = ref.watch(suiStakingRewardsProvider).value;
    final rewards = <String, Map<String, dynamic>>{
      if (rewardData?['owner'] == wallet?.owner &&
          rewardData?['network'] == wallet?.network)
        for (final p in rewardData?['positions'] as List? ?? [])
          (p as Map)['stakeObjectId'] as String: Map<String, dynamic>.from(p),
    };
    final enriched = account == null
        ? null
        : SuiStakingSnapshot.fromJson({
            ...account.raw,
            'positions': [
              for (final p in account.raw['positions'] as List)
                {
                  ...Map<String, dynamic>.from(p as Map),
                  if (rewards[p['stakeObjectId']]?['principalMist'] ==
                      p['principalMist'])
                    'estimatedRewardMist':
                        rewards[p['stakeObjectId']]?['estimatedRewardMist'],
                },
            ],
          });
    final snapshot = enriched?.withCatalog(merged);
    final allRates = (merged['validators'] as List)
        .map(
          (v) =>
              SuiStakeValidator.fromJson(Map<String, dynamic>.from(v as Map)),
        )
        .map((v) => v.estimatedApy)
        .whereType<double>()
        .toList();
    final apy = allRates.isEmpty
        ? null
        : allRates.reduce((a, b) => a > b ? a : b);
    final pending = ref.watch(suiStakingPendingProvider).value;
    final secondary = assetColor(context, 0xFFA4A4A4);
    final canStake =
        wallet != null &&
        snapshot != null &&
        snapshot.validators.isNotEmpty &&
        BigInt.parse(snapshot.balanceMist) >= BigInt.from(1050000000) &&
        pending == null;
    return WalletPageScaffold(
      key: const Key('sui-staking-screen'),
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      topBar: WalletTopBar(
        title: t('SUI 原生质押', 'SUI native staking', 'SUI 原生質押'),
        onBack: () => Navigator.maybePop(context),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        titleColor: assetColor(context, 0xFFF5F5F5),
        navigationIconColor: secondary,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          _refresh(publicData: true);
          try {
            await ref.read(suiStakingSnapshotProvider.future);
          } catch (_) {
            /* Error displayed below. */
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
          children: [
            Row(
              children: [
                const WalletTokenIcon(primarySymbol: 'SUI', size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t(
                          '让 SUI 参与网络质押',
                          'Stake SUI to secure the network',
                          '讓 SUI 參與網路質押',
                        ),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        wallet?.network == 'testnet'
                            ? 'SUI / TESTNET'
                            : 'SUI / MAINNET',
                        style: TextStyle(
                          color: secondary,
                          fontSize: 11,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _panel(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t(
                      '历史年化 APY · 最高',
                      'Historical APY · up to',
                      '歷史年化 APY · 最高',
                    ),
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    apy == null ? '—' : '${(apy * 100).toStringAsFixed(2)}%',
                    key: const Key('sui-staking-apy'),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t(
                      '依据过去约 30 个 epoch 的质押池兑换率估算，已扣验证者佣金；未来收益浮动。',
                      'Based on roughly 30 epochs of pool exchange rates, net of validator commission. Future returns vary.',
                      '依據過去約 30 個 epoch 的質押池兌換率估算，已扣驗證者佣金；未來收益浮動。',
                    ),
                    style: TextStyle(
                      color: secondary,
                      fontSize: 12,
                      height: 1.6,
                    ),
                  ),
                  if (catalogState.isLoading && apy == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(),
                    ),
                  if (catalogState.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        t(
                          '年化暂不可用，不影响持仓赎回。',
                          'APY unavailable. Position redemption remains available.',
                          '年化暫不可用，不影響持倉贖回。',
                        ),
                        style: TextStyle(color: secondary, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (account != null)
              _panel(
                context,
                Column(
                  children: [
                    _row(
                      context,
                      t('可用余额', 'Available', '可用餘額'),
                      '${suiFromMist(account.balanceMist)} SUI',
                    ),
                    const SizedBox(height: 16),
                    _row(
                      context,
                      t('质押本金', 'Staked principal', '質押本金'),
                      '${account.totalStaked} SUI',
                    ),
                    if (state.value == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          t(
                            '当前显示本地缓存，正在刷新链上数据。',
                            'Showing cached data while refreshing.',
                            '目前顯示本地快取，正在重新整理鏈上資料。',
                          ),
                          style: TextStyle(color: secondary, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              )
            else if (state.isLoading)
              const Center(child: CircularProgressIndicator()),
            if (state.hasError || walletState.hasError)
              TextButton(
                onPressed: () {
                  ref.invalidate(suiStakingWalletProvider);
                  _refresh();
                },
                child: Text(
                  t(
                    '持仓查询失败，点击重试',
                    'Positions unavailable. Tap to retry.',
                    '持倉查詢失敗，點擊重試',
                  ),
                ),
              ),
            if (validatorsState.hasError)
              TextButton(
                onPressed: () => _refresh(publicData: true),
                child: Text(
                  t(
                    '验证者查询失败，点击重试',
                    'Validators unavailable. Tap to retry.',
                    '驗證者查詢失敗，點擊重試',
                  ),
                ),
              ),
            const SizedBox(height: 20),
            WalletBottomAction(
              key: const Key('sui-staking-start'),
              monochrome: true,
              light: assetLight(context),
              label: t('质押 SUI', 'Stake SUI', '質押 SUI'),
              onPressed: canStake
                  ? () => _open(wallet, snapshot, 'stake')
                  : null,
            ),
            if (snapshot != null &&
                BigInt.parse(snapshot.balanceMist) < BigInt.from(1050000000))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  t(
                    '最低质押 1 SUI，另需预留 0.05 SUI Gas 上限。',
                    'Minimum 1 SUI plus a 0.05 SUI gas reserve.',
                    '最低質押 1 SUI，另需預留 0.05 SUI Gas 上限。',
                  ),
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
                ),
              ),
            if (pending != null && wallet != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: OutlinedButton.icon(
                  onPressed: () =>
                      _open(wallet, snapshot, pending['action'].toString()),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: Text(
                    t('查看上次交易', 'View previous transaction', '檢視上次交易'),
                  ),
                ),
              ),
            const SizedBox(height: 32),
            Text(
              t('我的质押持仓', 'My staking positions', '我的質押持倉'),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            if (snapshot != null && snapshot.positions.isEmpty)
              Text(
                t('暂无 SUI 质押持仓', 'No SUI staking positions yet', '暫無 SUI 質押持倉'),
                style: TextStyle(color: secondary, fontSize: 13),
              ),
            for (final p in snapshot?.positions ?? <SuiStakePosition>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _panel(
                  context,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              p.validatorName ?? shortSuiAddress(p.poolId),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            p.state == 'activating'
                                ? t('待生效', 'Pending', '待生效')
                                : p.state == 'inactive'
                                ? t('验证者已退出', 'Validator inactive', '驗證者已退出')
                                : t('质押中', 'Staking', '質押中'),
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _row(
                        context,
                        t('本金', 'Principal', '本金'),
                        '${suiFromMist(p.principalMist)} SUI',
                      ),
                      const SizedBox(height: 12),
                      _row(
                        context,
                        t('预计累计奖励', 'Estimated rewards', '預計累計獎勵'),
                        p.estimatedRewardMist == null
                            ? '—'
                            : '${suiFromMist(p.estimatedRewardMist!)} SUI',
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${t('质押凭证', 'Stake receipt', '質押憑證')} · ${shortSuiAddress(p.objectId)}',
                        style: TextStyle(color: secondary, fontSize: 11),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: pending == null && wallet != null
                              ? () => _open(wallet, snapshot, 'withdraw', p)
                              : null,
                          child: Text(t('赎回', 'Redeem', '贖回')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 24),
            _panel(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('收益与赎回', 'Rewards and redemption', '收益與贖回'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t(
                      '仅支持 SUI 原生币。新质押在下个 epoch 生效，奖励按 epoch 累计。每笔持仓可整笔赎回，本金和已结算奖励通过一笔交易返回本钱包，无需 SOL 式的两步操作。赎回以链上模拟和执行结果为准。',
                      'Native SUI only. Stake activates next epoch and rewards accrue by epoch. Each position redeems in full: principal and settled rewards return in one transaction, subject to on-chain simulation and execution.',
                      '僅支援 SUI 原生幣。新質押在下個 epoch 生效，獎勵按 epoch 累計。每筆持倉可整筆贖回，本金與已結算獎勵透過一筆交易返回本錢包，無需 SOL 式的兩步操作。贖回以鏈上模擬與執行結果為準。',
                    ),
                    style: TextStyle(
                      color: secondary,
                      fontSize: 12,
                      height: 1.7,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel(BuildContext c, Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: assetColor(c, 0xFF181818),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
  Widget _row(BuildContext c, String label, String value) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(color: assetColor(c, 0xFFA4A4A4), fontSize: 13),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 14),
        ),
      ),
    ],
  );
}
