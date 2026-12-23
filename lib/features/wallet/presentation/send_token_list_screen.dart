import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/data/native_management_catalog.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/domain/market_quote.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SendTokenListScreen extends StatelessWidget {
  const SendTokenListScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: _SendTokenListScreenContent());
}

class _SendTokenListScreenContent extends ConsumerStatefulWidget {
  const _SendTokenListScreenContent();

  @override
  ConsumerState<_SendTokenListScreenContent> createState() =>
      _SendTokenListScreenState();
}

class _SendTokenListScreenState
    extends WalletBoundState<_SendTokenListScreenContent> {
  Future<List<_SendAsset>>? _assetsFuture;
  Map<String, Object?>? _loadedQuotes;

  Future<List<_SendAsset>> _load(
    WidgetRef ref,
    Map<String, Object?> quotes,
  ) async {
    final account = await walletSession.wallet;
    if (account == null) return const [];
    final network = ref.read(appConfigProvider).isMainnet
        ? WalletNetwork.mainnet
        : WalletNetwork.testnet;
    final tokens = await ref.read(tokenRepositoryProvider.future);
    await tokens.ensureDefaults(network);
    final tokenRows = await tokens.list(network);
    final addresses = await (await ref.read(addressRepositoryProvider.future))
        .listForWallet(account.id, network: network);
    final cached = await (await ref.read(cacheRepositoryProvider.future))
        .get('wallet_balance_summary:${account.id}:${network.name}');
    final rawBalances = cached is Map ? cached['balances'] : null;
    final balances = rawBalances is List
        ? rawBalances
              .whereType<Map<Object?, Object?>>()
              .map(
                (item) => WalletAssetBalanceRecord.fromJson(
                  Map<String, Object?>.from(item),
                ),
              )
              .toList(growable: false)
        : const <WalletAssetBalanceRecord>[];
    final reconciledAddresses = reconcileContractTokenMetadata(addresses, [
      for (final record in balances)
        if (record.contractAddress?.trim().isNotEmpty == true &&
            record.symbol.trim().isNotEmpty)
          <String, dynamic>{
            'chainId': record.chainCode,
            'address': record.contractAddress,
            'symbol': record.symbol,
            'name': record.name,
            'icon': record.icon,
          },
    ]);
    final result = <_SendAsset>[];
    for (final token in tokenRows) {
      final matching = reconciledAddresses.where(
        (item) =>
            walletChainCodesEquivalent(item.tokenCode, token.code) &&
            item.balance > 0,
      );
      final groups = <String, List<AddressRecord>>{};
      for (final item in matching) {
        final key = item.addressType == AddressType.contract
            ? (item.contractAddress.isNotEmpty
                  ? item.contractAddress.toLowerCase()
                  : (item.symbol.isEmpty ? token.code : item.symbol))
            : '__native__';
        groups.putIfAbsent(key, () => []).add(item);
      }
      for (final rows in groups.values) {
        final first = rows.first;
        final symbol = _symbol(token.code, first.symbol);
        final storedUsd = first.usd == 0 ? token.usd : first.usd;
        final usd = walletUsdPrice(
          quotes: quotes,
          symbol: symbol,
          fallback: storedUsd,
        );
        final serverRecord = balances.where((item) {
          final sameContract =
              first.addressType != AddressType.contract ||
              (item.contractAddress?.trim().toLowerCase() ?? '') ==
                  first.contractAddress.trim().toLowerCase();
          return sameContract &&
              walletChainCodesEquivalent(item.chainCode, token.code) &&
              item.symbol.toLowerCase() == symbol.toLowerCase() &&
              item.address.toLowerCase() == first.address.toLowerCase();
        }).firstOrNull;
        result.add(
          _SendAsset(
            symbol,
            first.addressType == AddressType.contract
                ? (first.name.isEmpty ? token.name : first.name)
                : token.name,
            rows.fold(0, (sum, item) => sum + item.balance),
            usd,
            first.address,
            first.precision,
            serverRecord?.icon?.trim().isNotEmpty == true
                ? serverRecord!.icon!
                : first.logoUrl.trim().isNotEmpty
                ? first.logoUrl
                : _icon(symbol),
            serverRecord?.chainCode ?? token.code,
            first.addressType == AddressType.contract,
            serverRecord?.contractAddress,
            serverRecord?.tokenType,
            serverRecord?.chainId,
            serverRecord?.rpcUrl,
          ),
        );
      }
    }
    result.sort((left, right) {
      final usdOrder = (right.balance * right.usd).compareTo(
        left.balance * left.usd,
      );
      if (usdOrder != 0) return usdOrder;
      final balanceOrder = right.balance.compareTo(left.balance);
      if (balanceOrder != 0) return balanceOrder;
      return (left.isToken ? 1 : 0).compareTo(right.isToken ? 1 : 0);
    });
    return result;
  }

  String _symbol(String code, String symbol) {
    if (symbol.isNotEmpty) return symbol;
    switch (code.toUpperCase()) {
      case 'BSC':
        return 'BNB';
      case 'SOLANA':
        return 'SOL';
      case 'TRON':
        return 'TRX';
      case 'APTOS':
        return 'APT';
      case 'CARDANO':
        return 'ADA';
      default:
        return code;
    }
  }

  String _icon(String symbol) {
    final s = symbol.toLowerCase();
    if (s.contains('jst')) {
      return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9/logo.png';
    }
    if (s.contains('btt')) {
      return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TAFjULxiVgT4qWk6UZwjqwZXTSaGaqnVp4/logo.png';
    }
    if (s.contains('btc')) {
      return 'assets/native_wallet/btc_icon.png';
    }
    if (s.contains('eth')) {
      return 'assets/native_wallet/eth_icon.png';
    }
    if (s.contains('sol')) {
      return 'assets/native_wallet/sol_icon.png';
    }
    if (s.contains('tron') || s == 'trx' || s.contains('usdt')) {
      return 'assets/native_wallet/${s.contains('usdt') ? 'usdt_icon.png' : 'trx_icon.png'}';
    }
    if (s.contains('usdc')) {
      return 'assets/native_wallet/usdc_icon.png';
    }
    return 'assets/native_wallet/usdc_icon.png';
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final quotes = ref.watch(marketQuotesProvider);
    if (_assetsFuture == null || !identical(_loadedQuotes, quotes)) {
      _loadedQuotes = quotes;
      _assetsFuture = _load(ref, quotes);
    }
    final background = assetColor(context, 0xFF0B0B0B);
    final near = assetColor(context, 0xFF111111);
    final deep = assetColor(context, 0xFF181818);
    final border = assetColor(context, 0xFF292929);
    final primary = assetColor(context, 0xFFF5F5F5);
    final secondary = assetColor(context, 0xFFA4A4A4);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: assetLight(context)
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: background,
        statusBarIconBrightness: assetLight(context)
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarIconBrightness: assetLight(context)
            ? Brightness.dark
            : Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: FutureBuilder<List<_SendAsset>>(
            future: _assetsFuture!,
            builder: (context, snapshot) {
              final allAssets = snapshot.data ?? const <_SendAsset>[];
              final assets = allAssets;
              final totalUsd = allAssets.fold<double>(
                0,
                (sum, asset) => sum + asset.balance * asset.usd,
              );
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: WalletTopBar.compact(
                      title: walletText(
                        context,
                        zh: '发送资产',
                        en: 'Send assets',
                        zhTw: '發送資產',
                      ),
                      onBack: () => context.pop(),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            walletText(
                              context,
                              zh: '选择资产，开始安全转账',
                              en: 'Choose an asset for a secure transfer',
                              zhTw: '選擇資產，開始安全轉帳',
                            ),
                            style: TextStyle(color: secondary, fontSize: 14),
                          ),
                          const SizedBox(height: 24),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: near,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: border),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: deep,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.account_balance_wallet_outlined,
                                    color: primary,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        walletText(
                                          context,
                                          zh: '可用资产',
                                          en: 'Available assets',
                                          zhTw: '可用資產',
                                        ),
                                        style: TextStyle(
                                          color: secondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        snapshot.hasData
                                            ? '\$${totalUsd.toStringAsFixed(2)}'
                                            : '—',
                                        style: TextStyle(
                                          color: primary,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '${allAssets.length}',
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  walletText(
                                    context,
                                    zh: '种',
                                    en: 'assets',
                                    zhTw: '種',
                                  ),
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          Row(
                            children: [
                              Text(
                                walletText(
                                  context,
                                  zh: '选择资产',
                                  en: 'Your assets',
                                  zhTw: '選擇資產',
                                ),
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                  if (snapshot.hasError)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Text(
                              walletText(
                                context,
                                zh: '资产加载失败，请重试',
                                en: 'Unable to load assets. Please retry.',
                                zhTw: '資產載入失敗，請重試',
                              ),
                              style: TextStyle(color: secondary),
                            ),
                            const SizedBox(height: 16),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: primary,
                                backgroundColor: deep,
                                minimumSize: const Size(96, 48),
                              ),
                              onPressed: () => setState(
                                () => _assetsFuture = _load(ref, quotes),
                              ),
                              child: Text(
                                walletText(
                                  context,
                                  zh: '重试',
                                  en: 'Retry',
                                  zhTw: '重試',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (!snapshot.hasData)
                    const SliverToBoxAdapter(child: _SendAssetLoading())
                  else if (assets.isEmpty)
                    SliverToBoxAdapter(child: const _SendAssetEmpty())
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                      sliver: SliverList.builder(
                        itemCount: assets.length,
                        itemBuilder: (context, index) => _SendAssetTile(
                          asset: assets[index],
                          index: index,
                          networkName: _networkName(assets[index].code),
                          networkSymbol: _networkSymbol(assets[index].code),
                          onTap: () => context.push(
                            AppRoutes.transferForm,
                            extra: TransferFormAsset(
                              symbol: assets[index].symbol,
                              chainCode: assets[index].code,
                              network: ref.read(appConfigProvider).network,
                              networkName: _networkName(assets[index].code),
                              networkSymbol: _networkSymbol(assets[index].code),
                              senderAddress: assets[index].address,
                              balance: assets[index].balance,
                              decimals: assets[index].decimals,
                              primaryAsset: walletTokenLocalAsset(
                                assets[index].icon,
                              ),
                              primaryUrl: assets[index].icon.startsWith('http')
                                  ? assets[index].icon
                                  : null,
                              isToken: assets[index].isToken,
                              contractAddress: assets[index].contractAddress,
                              chainId: assets[index].chainId,
                              rpcUrl: assets[index].rpcUrl,
                              usd: assets[index].usd,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _networkName(String code) => switch (code.toUpperCase()) {
    'TRON' => 'Tron',
    'ETH' || 'ETHEREUM' => 'Ethereum',
    'SOLANA' => 'Solana',
    'APTOS' => 'Aptos',
    'SUI' => 'Sui',
    'BSC' => 'BNB Chain',
    _ => code,
  };

  // Keep this page's badge input aligned with the local network icon catalog.
  // Server data may use either `ETH` or `ethereum` for the same network.
  String _networkSymbol(String code) => switch (code.toUpperCase()) {
    'ETH' || 'ETHEREUM' => 'ETH',
    _ => _symbol(code, ''),
  };
}

class _SendAssetTile extends StatelessWidget {
  const _SendAssetTile({
    required this.asset,
    required this.index,
    required this.networkName,
    required this.networkSymbol,
    required this.onTap,
  });
  final _SendAsset asset;
  final int index;
  final String networkName, networkSymbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final deep = assetColor(context, 0xFF181818);
    final border = assetColor(context, 0xFF292929);
    final primary = assetColor(context, 0xFFF5F5F5);
    final secondary = assetColor(context, 0xFFA4A4A4);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 180 + index.clamp(0, 3) * 20),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: child,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: deep,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            splashColor: assetLight(context)
                ? assetColor(context, 0x221F1F1F)
                : const Color(0x33FFFFFF),
            child: Container(
              constraints: const BoxConstraints(minHeight: 76),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  WalletTokenIcon(
                    primaryAsset: asset.icon.startsWith('http')
                        ? null
                        : asset.icon,
                    primaryUrl: asset.icon.startsWith('http')
                        ? asset.icon
                        : null,
                    primarySymbol: asset.displaySymbol,
                    secondarySymbol: asset.isToken ? networkSymbol : null,
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                asset.displaySymbol,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (asset.isToken) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  networkName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          asset.isToken && asset.tokenType?.isNotEmpty == true
                              ? '${asset.name} · ${asset.tokenType}'
                              : asset.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: secondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatAmount(asset.balance),
                        style: TextStyle(
                          color: primary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '\$${(asset.balance * asset.usd).toStringAsFixed(2)}',
                        style: TextStyle(color: secondary, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right,
                    color: assetColor(context, 0xFF626262),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatAmount(double value) => value
      .toStringAsFixed(8)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class _SendAssetLoading extends StatelessWidget {
  const _SendAssetLoading();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
    child: Column(
      children: [
        _LoadingBar(width: double.infinity),
        SizedBox(height: 8),
        _LoadingBar(width: double.infinity),
        SizedBox(height: 8),
        _LoadingBar(width: double.infinity),
      ],
    ),
  );
}

class _LoadingBar extends StatelessWidget {
  const _LoadingBar({required this.width});
  final double width;
  @override
  Widget build(BuildContext context) => Container(
    height: 76,
    width: width,
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: assetColor(context, 0xFF222222)),
    ),
  );
}

class _SendAssetEmpty extends StatelessWidget {
  const _SendAssetEmpty();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
    child: Column(
      children: [
        Icon(
          Icons.account_balance_wallet_outlined,
          color: assetColor(context, 0xFF626262),
          size: 30,
        ),
        const SizedBox(height: 12),
        Text(
          walletText(
            context,
            zh: '钱包中没有可发送的资产',
            en: 'No assets available to send',
            zhTw: '錢包中沒有可發送的資產',
          ),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 14,
          ),
        ),
      ],
    ),
  );
}

class _SendAsset {
  const _SendAsset(
    this.symbol,
    this.name,
    this.balance,
    this.usd,
    this.address,
    this.decimals,
    this.icon,
    this.code,
    this.isToken,
    this.contractAddress,
    this.tokenType,
    this.chainId,
    this.rpcUrl,
  );
  String get displaySymbol => walletAssetDisplaySymbol(
    chainCode: code,
    symbol: symbol,
    isToken: isToken,
  );

  final String symbol, name, address, icon, code;
  final double balance, usd;
  final int decimals;
  final bool isToken;
  final String? contractAddress, tokenType, chainId, rpcUrl;
}
