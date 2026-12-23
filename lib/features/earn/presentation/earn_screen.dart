import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_balance_filter.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'earn_deposit_screen.dart';
import 'earn_management_screen.dart';
import 'solana_staking_screen.dart';
import 'sui_staking_screen.dart';

class EarnScreen extends ConsumerStatefulWidget {
  const EarnScreen({super.key, this.symbol});

  final String? symbol;

  @override
  ConsumerState<EarnScreen> createState() => _EarnScreenState();
}

class _EarnScreenState extends ConsumerState<EarnScreen>
    with WidgetsBindingObserver {
  Timer? _expiryTimer;
  bool _requestActive = false;
  EarnCatalog? _catalog;
  bool _loading = true;
  bool _failed = false;
  String _query = '';
  final _search = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiryTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (ref.read(earnOnlyFundedProvider)) {
        ref.invalidate(earnFundedAssetsProvider);
      }
      final catalog = _catalog;
      if (catalog == null || !catalog.isFresh(DateTime.now())) {
        _load();
      } else {
        _scheduleExpiry(catalog);
      }
    } else {
      _expiryTimer?.cancel();
    }
  }

  void _scheduleExpiry(EarnCatalog catalog) {
    _expiryTimer?.cancel();
    final delay = catalog.updatedAt
        .add(EarnCatalog.cacheDuration)
        .difference(DateTime.now());
    _expiryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () => _load(),
    );
  }

  Future<void> _load({bool force = false}) async {
    if (_requestActive) return;
    _requestActive = true;
    _expiryTimer?.cancel();
    final repository = ref.read(aaveEarnRepositoryProvider);
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final cached = await repository.readCached();
      if (mounted && cached != null) setState(() => _catalog = cached);
      final fresh = await repository.load(force: force);
      if (mounted) {
        setState(() => _catalog = fresh);
        _scheduleExpiry(fresh);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _requestActive = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  String _text(BuildContext context, String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _buildPage));

  Widget _buildPage(BuildContext context) {
    final light = assetLight(context);
    final background = light
        ? const Color(0xFFF4F4F4)
        : const Color(0xFF0B0B0B);
    final surface = light ? Colors.white : const Color(0xFF181818);
    final divider = light ? const Color(0xFFE6E6E6) : const Color(0xFF191919);
    final secondary = light ? const Color(0xFF525252) : const Color(0xFFA4A4A4);
    final catalog = _catalog;
    final detail = widget.symbol != null;
    final onlyFunded = ref.watch(earnOnlyFundedProvider);
    final balances = onlyFunded ? ref.watch(earnFundedAssetsProvider) : null;
    final walletSession = ref.watch(walletSessionProvider);
    final network = ref.watch(walletNetworkProvider);
    final previousBalances = balances?.value;
    final funded =
        previousBalances != null &&
            !walletSession.changing &&
            !walletSession.signedOut &&
            previousBalances.sessionGeneration == walletSession.generation &&
            previousBalances.network == network.name
        ? previousBalances.assetKeys
        : null;
    final balanceLoading = balances?.isLoading == true && funded == null;
    final balanceFailed = balances?.hasError == true && funded == null;
    final visibleCatalog = catalog == null
        ? null
        : EarnCatalog(
            networks: catalog.networks,
            updatedAt: catalog.updatedAt,
            assets: onlyFunded
                ? catalog.assets
                      .where(
                        (a) =>
                            funded?.contains(
                              earnBalanceAssetKey(a.networkId, a.address),
                            ) ==
                            true,
                      )
                      .toList()
                : catalog.assets,
          );
    final assets =
        (visibleCatalog?.filter(query: _query) ?? <EarnAsset>[])
            .where(
              (a) =>
                  !detail ||
                  a.symbol.trim().toLowerCase() ==
                      widget.symbol!.trim().toLowerCase(),
            )
            .toList()
          ..sort((a, b) {
            final apy = b.apy.compareTo(a.apy);
            return apy != 0 ? apy : a.id.compareTo(b.id);
          });
    final groups = visibleCatalog?.groups(query: _query) ?? <EarnAssetGroup>[];
    final count = detail ? assets.length : groups.length;
    final networks = catalog?.networks ?? [];
    final marketsByAsset = <String, Set<String>>{};
    for (final asset in assets) {
      final key = '${asset.networkId}:${asset.symbol.toLowerCase()}';
      (marketsByAsset[key] ??= <String>{}).add(
        asset.marketAddress.toLowerCase(),
      );
    }

    return WalletPageScaffold(
      key: const Key('earn-screen'),
      backgroundColor: background,
      topBar: WalletTopBar(
        title: widget.symbol ?? 'Earn',
        onBack: () => Navigator.maybePop(context),
        backgroundColor: background,
        titleColor: Theme.of(context).colorScheme.onSurface,
        navigationIconColor: secondary,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          if (onlyFunded) ref.invalidate(earnFundedAssetsProvider);
          await _load(force: true);
        },
        color: Theme.of(context).colorScheme.onSurface,
        backgroundColor: surface,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(24, detail ? 16 : 24, 24, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!detail) ...[
                      Text(
                        'ON-CHAIN / EARN',
                        style: TextStyle(
                          color: secondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _text(
                          context,
                          '让资产，持续生息',
                          'Put your assets to work',
                          '讓資產，持續生息',
                        ),
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -.8,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _text(
                          context,
                          '探索链上存币与原生质押收益',
                          'Explore on-chain lending and native staking',
                          '探索鏈上存幣與原生質押收益',
                        ),
                        style: TextStyle(color: secondary, fontSize: 14),
                      ),
                      const SizedBox(height: 24),
                      Material(
                        color: surface,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          key: const Key('earn-management-entry'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const EarnManagementScreen(),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _text(
                                          context,
                                          '我的理财',
                                          'My Earn',
                                          '我的理財',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _text(
                                          context,
                                          '管理持仓 · 查看存币记录',
                                          'Positions & supply activity',
                                          '管理持倉 · 查看存幣紀錄',
                                        ),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: secondary,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        key: const Key('earn-search'),
                        controller: _search,
                        onChanged: (value) => setState(() => _query = value),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: _text(
                            context,
                            '搜索币种或合约地址',
                            'Search assets or contract address',
                            '搜尋幣種或合約地址',
                          ),
                          hintStyle: TextStyle(color: secondary, fontSize: 14),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 22,
                            color: secondary,
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: _text(context, '清除', 'Clear', '清除'),
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _query = '');
                                  },
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: secondary,
                                    size: 20,
                                  ),
                                ),
                          filled: true,
                          fillColor: surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: secondary),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 20,
                          color: secondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _text(
                              context,
                              '仅显示有余额',
                              'Only assets with balance',
                              '僅顯示有餘額',
                            ),
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          key: const Key('earn-balance-filter'),
                          value: onlyFunded,
                          activeTrackColor: assetColor(context, 0xFF626262),
                          activeThumbColor: assetColor(context, 0xFFF5F5F5),
                          inactiveTrackColor: surface,
                          onChanged: (value) => ref
                              .read(earnOnlyFundedProvider.notifier)
                              .select(value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (onlyFunded &&
                        balances?.hasError == true &&
                        funded != null)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _text(
                                context,
                                '暂时无法查询钱包余额，显示上次成功结果',
                                'Unable to refresh balances. Showing the last successful results.',
                                '暫時無法查詢錢包餘額，顯示上次成功結果',
                              ),
                              style: TextStyle(color: secondary, fontSize: 12),
                            ),
                          ),
                          TextButton(
                            key: const Key('earn-balance-retry'),
                            onPressed: () =>
                                ref.invalidate(earnFundedAssetsProvider),
                            child: Text(_text(context, '重试', 'Retry', '重試')),
                          ),
                        ],
                      ),
                    if (_failed && catalog != null)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _text(
                                context,
                                '更新失败，当前收益率可能已变化',
                                'Refresh failed. Yields may have changed.',
                                '更新失敗，目前收益率可能已變化',
                              ),
                              style: TextStyle(color: secondary, fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => _load(force: true),
                            child: Text(_text(context, '重试', 'Retry', '重試')),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            if ((!detail || widget.symbol?.toUpperCase() == 'SOL') &&
                (_query.trim().isEmpty ||
                    'sol solana 质押 質押 staking'.contains(
                      _query.trim().toLowerCase(),
                    )))
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                sliver: SliverToBoxAdapter(
                  child: SolanaStakingEntry(onlyFunded: onlyFunded),
                ),
              ),
            if ((!detail || widget.symbol?.toUpperCase() == 'SUI') &&
                (_query.trim().isEmpty ||
                    'sui 质押 質押 staking'.contains(_query.trim().toLowerCase())))
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                sliver: SliverToBoxAdapter(
                  child: SuiStakingEntry(onlyFunded: onlyFunded),
                ),
              ),
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 12),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'AAVE / LENDING',
                  style: TextStyle(fontSize: 11, letterSpacing: 1.5),
                ),
              ),
            ),
            if (catalog == null && _loading)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverList.builder(
                  itemCount: 6,
                  itemBuilder: (_, _) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: surface,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: Container(height: 16, color: surface)),
                        const SizedBox(width: 48),
                        Container(width: 56, height: 20, color: surface),
                      ],
                    ),
                  ),
                ),
              )
            else if (catalog == null || count == 0)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _failed || balanceFailed
                            ? Icons.cloud_off_outlined
                            : Icons.search_off_rounded,
                        size: 32,
                        color: secondary,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        balanceLoading
                            ? _text(
                                context,
                                '正在查询钱包余额…',
                                'Checking wallet balances…',
                                '正在查詢錢包餘額…',
                              )
                            : balanceFailed
                            ? _text(
                                context,
                                '暂时无法查询钱包余额',
                                'Unable to load wallet balances',
                                '暫時無法查詢錢包餘額',
                              )
                            : onlyFunded && catalog != null && !_failed
                            ? _text(
                                context,
                                '暂无有余额的匹配币种',
                                'No matching assets with balance',
                                '暫無有餘額的符合幣種',
                              )
                            : _failed
                            ? _text(
                                context,
                                '暂时无法获取收益数据',
                                'Unable to load yields',
                                '暫時無法取得收益資料',
                              )
                            : _text(
                                context,
                                '没有匹配的资产',
                                'No matching assets',
                                '沒有符合的資產',
                              ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      if (!onlyFunded &&
                          !detail &&
                          catalog != null &&
                          !_failed &&
                          count == 0)
                        Text(
                          _text(
                            context,
                            '可调整搜索条件',
                            'Adjust the search.',
                            '可調整搜尋條件',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: secondary, fontSize: 12),
                        ),
                      if (onlyFunded && !balanceLoading) ...[
                        if (balanceFailed)
                          TextButton(
                            key: const Key('earn-balance-retry'),
                            onPressed: () =>
                                ref.invalidate(earnFundedAssetsProvider),
                            child: Text(
                              _text(
                                context,
                                '重试查询余额',
                                'Retry balance query',
                                '重試查詢餘額',
                              ),
                            ),
                          ),
                        TextButton(
                          key: const Key('earn-show-all'),
                          onPressed: () => ref
                              .read(earnOnlyFundedProvider.notifier)
                              .select(false),
                          child: Text(
                            _text(
                              context,
                              '查看全部币种',
                              'Show all assets',
                              '查看全部幣種',
                            ),
                          ),
                        ),
                      ],
                      if (_failed)
                        FilledButton(
                          onPressed: () => _load(force: true),
                          child: Text(
                            _text(context, '重新加载', 'Try again', '重新載入'),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverList.builder(
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final group = detail ? null : groups[index];
                    final asset = group?.best ?? assets[index];
                    final localIcon =
                        earnTokenIconAsset(asset.networkId, asset.address) ??
                        group?.assets
                            .map(
                              (a) => earnTokenIconAsset(a.networkId, a.address),
                            )
                            .whereType<String>()
                            .firstOrNull;
                    final network =
                        networks
                            .where((n) => n.id == asset.networkId)
                            .firstOrNull
                            ?.name ??
                        '${asset.networkId}';
                    final rawMarket = asset.market.replaceFirst('AaveV3', '');
                    final core =
                        rawMarket == network ||
                        (network == 'BSC' && rawMarket == 'BNB');
                    final market = core
                        ? _text(context, '主市场', 'Core', '主市場')
                        : rawMarket
                              .replaceFirst(network, '')
                              .replaceAllMapped(
                                RegExp(r'([a-z])([A-Z])'),
                                (match) => '${match[1]} ${match[2]}',
                              );
                    final multipleMarkets =
                        marketsByAsset['${asset.networkId}:${asset.symbol.toLowerCase()}']!
                            .length >
                        1;
                    return InkWell(
                      key: ValueKey(
                        detail ? asset.id : 'earn-group-${group!.symbol}',
                      ),
                      onTap: detail
                          ? () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => EarnDepositScreen(
                                  asset: asset,
                                  networkName: network,
                                ),
                              ),
                            )
                          : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    EarnScreen(symbol: group!.symbol),
                              ),
                            ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: divider, width: .5),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            WalletTokenIcon(
                              primarySymbol: asset.symbol,
                              primaryAsset: localIcon,
                              primaryUrl: localIcon == null
                                  ? (group?.imageUrl ?? asset.imageUrl)
                                  : null,
                              size: 40,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    asset.symbol,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    detail
                                        ? (multipleMarkets
                                              ? '$network · $market'
                                              : network)
                                        : _text(
                                            context,
                                            '${group!.networkCount} 个网络',
                                            '${group.networkCount} ${group.networkCount == 1 ? 'network' : 'networks'}',
                                            '${group.networkCount} 個網路',
                                          ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    asset.apyLabel,
                                    maxLines: 1,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (!detail) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: secondary,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            SliverToBoxAdapter(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  child: Text(
                    _text(
                      context,
                      '年化收益随市场变化，不代表收益保证。',
                      'APY varies with market conditions and is not guaranteed.',
                      '年化收益隨市場變化，不代表收益保證。',
                    ),
                    style: TextStyle(
                      color: secondary,
                      fontSize: 11,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
