import 'dart:async';

import 'package:qwold/features/earn/application/solana_staking_provider.dart';
import 'package:qwold/features/earn/domain/solana_staking.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'solana_staking_action_screen.dart';

String stakingText(BuildContext context, String zh, String en, String tw) =>
    walletText(context, zh: zh, en: en, zhTw: tw);

class SolanaStakingEntry extends ConsumerWidget {
  const SolanaStakingEntry({this.onlyFunded = false, super.key});
  final bool onlyFunded;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onlyFunded) {
      final snapshot = ref.watch(solanaStakingSnapshotProvider).asData?.value;
      if (snapshot == null ||
          BigInt.parse(snapshot.balanceLamports) == BigInt.zero) {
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
          MaterialPageRoute<void>(builder: (_) => const SolanaStakingScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const WalletTokenIcon(primarySymbol: 'SOL', size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stakingText(
                        context,
                        'SOL 原生质押',
                        'SOL native staking',
                        'SOL 原生質押',
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      stakingText(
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

class SolanaStakingScreen extends ConsumerStatefulWidget {
  const SolanaStakingScreen({super.key});
  @override
  ConsumerState<SolanaStakingScreen> createState() =>
      _SolanaStakingScreenState();
}

class _SolanaStakingScreenState extends ConsumerState<SolanaStakingScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _refresh(publicData: true);
      }
    });
  }

  void _refresh({bool publicData = false}) {
    if (publicData) {
      for (final section in ['validators', 'catalog', 'parameters']) {
        ref.invalidate(solanaStakingPublicProvider(section));
        ref.invalidate(solanaStakingCachedPublicProvider(section));
      }
    }
    ref.invalidate(solanaStakingCachedSnapshotProvider);
    ref.invalidate(solanaStakingSnapshotProvider);
    ref.invalidate(solanaStakingPendingProvider);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _open(
    SolanaStakingWallet wallet,
    SolanaStakingSnapshot? snapshot,
    String action, [
    SolanaStakePosition? position,
  ]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SolanaStakingActionScreen(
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
        stakingText(context, zh, en, tw);
    final walletState = ref.watch(solanaStakingWalletProvider);
    final wallet = walletState.asData?.value;
    final state = ref.watch(solanaStakingSnapshotProvider);
    final cachedSnapshot = ref.watch(solanaStakingCachedSnapshotProvider).value;
    // Keep the last snapshot visible while a foreground refresh is in flight.
    final candidate = state.value ?? cachedSnapshot;
    final accountSnapshot =
        wallet != null &&
            candidate?.owner == wallet.owner &&
            candidate?.network == wallet.network
        ? candidate
        : null;
    final sections = <String, Map<String, Object?>?>{};
    var publicLoading = false;
    var publicError = false;
    var cachedPublic = false;
    for (final section in ['validators', 'catalog', 'parameters']) {
      final live = ref.watch(solanaStakingPublicProvider(section));
      final cached = ref
          .watch(solanaStakingCachedPublicProvider(section))
          .value;
      final value = live.value ?? cached;
      sections[section] = value?['network'] == wallet?.network ? value : null;
      publicLoading = publicLoading || live.isLoading;
      publicError = publicError || live.hasError;
      cachedPublic = cachedPublic || (!live.hasValue && cached != null);
    }
    final baseApr = (sections['catalog']?['baseApr'] as num?)?.toDouble();
    final publicCatalog = sections.values.every((v) => v == null)
        ? null
        : <String, Object?>{
            ...?sections['parameters'],
            'validators': [
              for (final v
                  in (sections['validators']?['validators'] as List? ?? []))
                {
                  ...Map<String, Object?>.from(v as Map),
                  'estimatedApr': baseApr == null
                      ? null
                      : baseApr * (1 - (v['commission'] as num) / 100),
                },
            ],
          };
    final snapshot = accountSnapshot?.withCatalog(publicCatalog);
    final showingCached = state.value == null && cachedSnapshot != null;
    final pending = ref.watch(solanaStakingPendingProvider).value;
    final secondary = assetColor(context, 0xFFA4A4A4);
    final validators = (publicCatalog?['validators'] as List? ?? [])
        .map(
          (v) => SolanaStakeValidator.fromJson(
            Map<String, dynamic>.from(v as Map),
          ),
        )
        .toList();
    final rates = validators.map((v) => v.estimatedApr).whereType<double>();
    final apr = rates.isEmpty ? null : rates.reduce((a, b) => a > b ? a : b);
    final canStake =
        wallet != null &&
        snapshot != null &&
        validators.isNotEmpty &&
        snapshot.minimumLamports != null &&
        snapshot.rentLamports != null &&
        pending == null &&
        BigInt.parse(snapshot.balanceLamports) > BigInt.zero;
    return WalletPageScaffold(
      key: const Key('solana-staking-screen'),
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      topBar: WalletTopBar(
        title: t('SOL 原生质押', 'SOL native staking', 'SOL 原生質押'),
        onBack: () => Navigator.maybePop(context),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        titleColor: assetColor(context, 0xFFF5F5F5),
        navigationIconColor: secondary,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(solanaStakingWalletProvider);
          _refresh(publicData: true);
          try {
            await ref.read(solanaStakingSnapshotProvider.future);
          } catch (_) {
            /* Inline error. */
          }
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              wallet?.network == 'testnet'
                  ? 'SOLANA / DEVNET'
                  : 'SOLANA / MAINNET',
              style: TextStyle(
                color: secondary,
                fontSize: 11,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            const Align(
              alignment: Alignment.centerLeft,
              child: WalletTokenIcon(primarySymbol: 'SOL', size: 48),
            ),
            const SizedBox(height: 20),
            Text(
              t(
                '让 SOL 参与网络，获得奖励',
                'Put SOL to work securing the network',
                '讓 SOL 參與網路，獲得獎勵',
              ),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: -.5,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              t(
                '预计基础年化 APR（最高）',
                'Estimated base APR · up to',
                '預計基礎年化 APR（最高）',
              ),
              style: TextStyle(color: secondary),
            ),
            const SizedBox(height: 8),
            Text(
              apr == null ? '—' : '${(apr * 100).toStringAsFixed(2)}%',
              key: const Key('sol-stake-apr'),
              style: const TextStyle(
                fontSize: 42,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              t(
                '按当前通胀与验证者佣金估算，非固定收益，不含额外 MEV 奖励。',
                'Estimated from inflation and validator commission. Variable; excludes extra MEV rewards.',
                '按目前通膨與驗證者佣金估算，非固定收益，不含額外 MEV 獎勵。',
              ),
              style: TextStyle(color: secondary, fontSize: 12, height: 1.6),
            ),
            const SizedBox(height: 24),
            if (state.isLoading && snapshot == null)
              const Center(child: CircularProgressIndicator()),
            if (showingCached || cachedPublic)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  t(
                    '当前显示最近缓存；操作前会重新核验链上状态。',
                    'Showing recent cached data. Operations recheck on-chain state.',
                    '目前顯示最近快取；操作前會重新核驗鏈上狀態。',
                  ),
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
              ),
            if (publicLoading && apr == null)
              Text(
                t(
                  '年化与验证者数据正在独立更新…',
                  'Rates and validators are updating independently…',
                  '年化與驗證者資料正在獨立更新…',
                ),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
            if (publicError)
              TextButton(
                onPressed: () => _refresh(publicData: true),
                child: Text(t('重试质押数据', 'Retry staking data', '重試質押資料')),
              ),
            if (state.hasError || walletState.hasError) ...[
              Text(
                t(
                  '暂时无法读取质押数据。请确认本钱包已添加 Solana 地址，然后重试。',
                  'Unable to load staking data. Add a Solana address to this wallet and retry.',
                  '暫時無法讀取質押資料。請確認本錢包已新增 Solana 地址，然後重試。',
                ),
                style: TextStyle(color: secondary),
              ),
              TextButton(
                onPressed: () {
                  ref.invalidate(solanaStakingWalletProvider);
                  _refresh();
                },
                child: Text(t('重新加载', 'Reload', '重新載入')),
              ),
            ],
            if (snapshot != null) ...[
              if (snapshot.epochRemainingSeconds != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    '${t('距下个周期约', 'Next epoch in about', '距下個週期約')} '
                    '${(snapshot.epochRemainingSeconds! / 3600).ceil()} ${t('小时', 'hours', '小時')} · '
                    '${t('不代表保证解锁时间', 'not a guaranteed unlock time', '不代表保證解鎖時間')}',
                    style: TextStyle(
                      color: secondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              _panel(context, [
                _row(
                  context,
                  t('可用余额', 'Available', '可用餘額'),
                  '${solFromLamports(snapshot.balanceLamports)} SOL',
                ),
                const SizedBox(height: 16),
                _row(
                  context,
                  t('质押权益', 'Staking balance', '質押權益'),
                  '${snapshot.totalStaked} SOL',
                ),
                const SizedBox(height: 12),
                Text(
                  t(
                    '权益包含已复投奖励及解除中的持仓，不含可退回的账户租金。',
                    'Includes compounded rewards and unstaking positions. Excludes refundable account rent.',
                    '權益包含已複投獎勵及解除中的持倉，不含可退回的帳戶租金。',
                  ),
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
                ),
              ]),
              if (!publicLoading &&
                  (snapshot.catalog == null ||
                      validators.isEmpty ||
                      apr == null))
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    t(
                      '部分质押数据暂不可用。年化未知不影响已有持仓管理。',
                      'Some staking data is unavailable. Existing positions can still be managed.',
                      '部分質押資料暫不可用。年化未知不影響既有持倉管理。',
                    ),
                    style: TextStyle(color: secondary),
                  ),
                ),
            ],
            if (pending != null && wallet != null)
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: _panel(context, [
                  Text(
                    t(
                      '有一笔交易待确认',
                      'A transaction needs confirmation',
                      '有一筆交易待確認',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    t(
                      '继续查询原交易，避免重复签名。',
                      'Resume the original transaction to avoid duplicates.',
                      '繼續查詢原交易，避免重複簽名。',
                    ),
                    style: TextStyle(color: secondary, fontSize: 12),
                  ),
                  TextButton(
                    onPressed: () =>
                        _open(wallet, snapshot, pending['action'].toString()),
                    child: Text(t('查看交易', 'View transaction', '查看交易')),
                  ),
                ]),
              ),
            const SizedBox(height: 24),
            WalletBottomAction(
              key: const Key('sol-stake-start'),
              label: t('质押 SOL', 'Stake SOL', '質押 SOL'),
              monochrome: true,
              light: assetLight(context),
              onPressed: canStake
                  ? () => _open(wallet, snapshot, 'stake')
                  : null,
            ),
            const SizedBox(height: 32),
            Text(
              t('我的质押', 'My staking positions', '我的質押'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            if (snapshot != null && snapshot.positions.isEmpty)
              Text(
                t(
                  '还没有质押持仓。每笔质押独立管理，可分别解除和提取。',
                  'No staking positions yet. Each deposit can be unstaked and withdrawn separately.',
                  '還沒有質押持倉。每筆質押獨立管理，可分別解除和提取。',
                ),
                style: TextStyle(color: secondary, fontSize: 13, height: 1.6),
              ),
            for (final position
                in snapshot?.positions ?? <SolanaStakePosition>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _panel(context, [
                  _row(
                    context,
                    shortSolAddress(position.account),
                    _status(context, position.state),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${solFromLamports(position.stakeLamports)} SOL',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _row(
                    context,
                    t('上周期奖励', 'Last epoch reward', '上週期獎勵'),
                    position.lastRewardLamports == null
                        ? '—'
                        : '${solFromLamports(position.lastRewardLamports!)} SOL',
                  ),
                  const SizedBox(height: 12),
                  if (position.voteAccount != null)
                    Text(
                      '${t('验证者', 'Validator', '驗證者')} ${shortSolAddress(position.voteAccount!)}',
                      style: TextStyle(color: secondary, fontSize: 12),
                    ),
                  TextButton(
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: position.account),
                    ),
                    child: Text(
                      t('复制质押账户地址', 'Copy stake account address', '複製質押帳戶地址'),
                    ),
                  ),
                  if (position.state == 'deactivating')
                    Text(
                      t(
                        '等待链上解除完成后，可提取本金、奖励及租金。',
                        'Withdraw principal, rewards and rent once cooldown completes on-chain.',
                        '等待鏈上解除完成後，可提取本金、獎勵及租金。',
                      ),
                      style: TextStyle(
                        color: secondary,
                        fontSize: 12,
                        height: 1.6,
                      ),
                    ),
                  if (position.state == 'unknown')
                    Text(
                      t(
                        '提取资格暂未确认，请保留少量 SOL 支付手续费后刷新。',
                        'Withdrawal eligibility is not confirmed. Keep some SOL for fees and refresh.',
                        '提取資格暫未確認，請保留少量 SOL 支付手續費後重新整理。',
                      ),
                      style: TextStyle(color: secondary, fontSize: 12),
                    ),
                  if (position.canUnstake || position.canWithdraw)
                    WalletBottomAction(
                      monochrome: true,
                      light: assetLight(context),
                      label: position.canWithdraw
                          ? t('提取到钱包', 'Withdraw', '提取到錢包')
                          : t('解除质押', 'Unstake', '解除質押'),
                      onPressed: pending != null || wallet == null
                          ? null
                          : () => _open(
                              wallet,
                              snapshot,
                              position.canWithdraw ? 'withdraw' : 'deactivate',
                              position,
                            ),
                    ),
                ]),
              ),
            const SizedBox(height: 16),
            _panel(context, [
              Text(
                t('收益与赎回规则', 'Rewards and withdrawals', '收益與贖回規則'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text(
                t(
                  '仅支持原生 SOL。质押生效后按 epoch 获奖并自动复投，并非每秒到账。解除质押与提取各需一次卡片签名及手续费，等待时间以链上状态为准。',
                  'Native SOL only. Rewards accrue by epoch after activation and compound automatically, not every second. Unstaking and withdrawal each require a card signature and network fee. Cooldown depends on on-chain state.',
                  '僅支援原生 SOL。質押生效後按 epoch 獲獎並自動複投，並非每秒到帳。解除質押與提取各需一次卡片簽名及手續費，等待時間以鏈上狀態為準。',
                ),
                style: TextStyle(color: secondary, fontSize: 13, height: 1.7),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _panel(BuildContext context, List<Widget> children) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
  Widget _row(BuildContext context, String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(
            fontSize: 13,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
  String _status(BuildContext context, String state) => switch (state) {
    'activating' => stakingText(context, '等待生效', 'Activating', '等待生效'),
    'staking' => stakingText(context, '质押中', 'Staking', '質押中'),
    'deactivating' => stakingText(context, '解除中', 'Unstaking', '解除中'),
    'withdrawable' => stakingText(context, '可提取', 'Ready to withdraw', '可提取'),
    'locked' => stakingText(context, '链上锁定', 'Locked on-chain', '鏈上鎖定'),
    _ => stakingText(context, '状态待更新', 'Refresh needed', '狀態待更新'),
  };
}
