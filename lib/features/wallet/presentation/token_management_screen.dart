import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/data/asset_selection_repository.dart';
import 'package:qwold/features/wallet/data/native_management_catalog.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TokenManagementScreen extends StatelessWidget {
  const TokenManagementScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: _TokenManagementScreenContent());
}

class _TokenManagementScreenContent extends ConsumerStatefulWidget {
  const _TokenManagementScreenContent();

  @override
  ConsumerState<_TokenManagementScreenContent> createState() =>
      _TokenManagementScreenState();
}

class _TokenManagementScreenState
    extends WalletBoundState<_TokenManagementScreenContent> {
  final _searchController = TextEditingController();
  Set<String> _selected = {};
  List<_ManagedAsset> _assets = const [];
  bool _loading = true;
  String? _networkFilter;
  Set<String> _originalSelected = {};

  WalletNetwork get _network => ref.read(appConfigProvider).isMainnet
      ? WalletNetwork.mainnet
      : WalletNetwork.testnet;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final holder = await ref.read(walletDatabaseProvider.future);
    final database = holder.database;
    final wallet = await walletSession.wallet;
    if (wallet == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final storedAddresses = await AddressRepository(database)
        .listForWallet(wallet.id, network: _network);
    final cache = CacheRepository(database);
    final cachedCatalogs = [
      await _loadCatalog(cache),
      await (await ref.read(networkCatalogRepositoryProvider.future)).load(),
    ];
    final addresses = reconcileContractTokenMetadata(
      storedAddresses,
      cachedCatalogs[0],
    );
    final assets = _buildAssets(
      addresses,
      cachedCatalogs[0],
      cachedCatalogs[1],
    );
    final repository = AssetSelectionRepository(cache);
    final stored = await repository.get(wallet.id, _network.name);
    final selected =
        stored ??
        assets
            .where(
              (asset) =>
                  !asset.isToken &&
                  walletDefaultAssetSymbols.contains(asset.symbol),
            )
            .map((asset) => assetSelectionId(asset.chainCode, asset.symbol))
            .toSet();
    final balancedIds = balancedAssetSelectionIds(
      addresses,
      cachedCatalogs[0],
      _network,
    );
    final selectedCount = selected.length;
    selected.addAll(balancedIds);
    if (selected.length != selectedCount) {
      await repository.save(wallet.id, _network.name, selected);
    }
    if (!mounted) return;
    setState(() {
      _assets = assets;
      _selected = selected;
      _originalSelected = Set.of(_selected);
      _loading = false;
    });
  }

  List<_ManagedAsset> _buildAssets(
    List<AddressRecord> addresses,
    List<Map<String, dynamic>> rawCatalog,
    List<Map<String, dynamic>> networkCatalog,
  ) {
    final assets = <String, _ManagedAsset>{};
    final catalog = mergeNativeManagementCatalog(rawCatalog, _network);
    final nativeCoins = catalog.where(
      (item) => (item['address']?.toString() ?? '').isEmpty,
    );
    for (final coin in nativeCoins) {
      final code = nativeManagementCatalogChainCode(coin['chainId'].toString());
      for (final item in [
        coin,
        ...catalog.where(
          (item) =>
              item['chainId'] == coin['chainId'] &&
              (item['address']?.toString() ?? '').isNotEmpty,
        ),
      ]) {
        final symbol = item['symbol']?.toString() ?? '';
        final isToken = (item['address']?.toString() ?? '').isNotEmpty;
        final networkIcon = nativeManagementNetworkIcon(
          networkCatalog,
          coin,
          code,
        );
        final asset = _ManagedAsset(
          chainCode: code,
          networkName: coin['chainName']?.toString() ?? '',
          name: item['name']?.toString() ?? symbol,
          symbol: symbol,
          icon: !isToken && networkIcon.isNotEmpty
              ? networkIcon
              : item['icon']?.toString() ?? '',
          isToken: isToken,
          networkSymbol: coin['symbol']?.toString() ?? '',
          networkIcon: networkIcon,
          tokenType: item['tokenType']?.toString() ?? '',
        );
        assets[assetSelectionId(code, symbol)] = asset;
      }
    }
    for (final address in addresses) {
      if (address.addressType != AddressType.contract ||
          address.symbol.trim().isEmpty) {
        continue;
      }
      final coin = nativeManagementCoinForChain(catalog, address.tokenCode);
      if (coin == null) continue;
      final code = nativeManagementCatalogChainCode(coin['chainId'].toString());
      final symbol = address.symbol;
      final networkIcon = nativeManagementNetworkIcon(
        networkCatalog,
        coin,
        code,
      );
      assets.putIfAbsent(
        assetSelectionId(code, symbol),
        () => _ManagedAsset(
          chainCode: code,
          networkName: coin['chainName']?.toString() ?? '',
          networkSymbol: coin['symbol']?.toString() ?? '',
          name: address.name,
          isToken: true,
          symbol: symbol,
          icon: address.logoUrl,
          networkIcon: networkIcon,
        ),
      );
    }
    for (final symbol in const ['USDG', 'USDT', 'USDC']) {
      assets.putIfAbsent(
        assetSelectionId('DEFAULT_STABLECOIN', symbol),
        () => _ManagedAsset(
          chainCode: 'DEFAULT_STABLECOIN',
          networkName: symbol,
          symbol: symbol,
          icon: symbol == 'USDG' ? 'usdg_icon.png' : '',
        ),
      );
    }
    return assets.values.toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _loadCatalog(
    CacheRepository cache, {
    String endpoint = 'nova-chain-registry/assets',
    bool refresh = true,
  }) async {
    final key = endpoint == 'nova-chain-registry/assets'
        ? 'coin_management_catalog:${_network.name}'
        : 'coin_management_network_catalog:${_network.name}';
    final cached = await cache.get(key);
    final cachedValues = cached is List
        ? cached.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    if (!refresh) return cachedValues;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
      final signature = sha1
          .convert(utf8.encode(base64Encode(utf8.encode(timestamp + authKey))))
          .toString();
      final config = ref.read(appConfigProvider);
      final response = await client.getUrl(
        config.apiBaseUri.replace(
          path:
              '${config.apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/$endpoint',
          queryParameters: {'timestamp': timestamp},
        ),
      );
      response.headers.set('token', signature);
      final result = await response.close();
      final decoded = jsonDecode(await result.transform(utf8.decoder).join());
      if (decoded is! Map || decoded['data'] is! List) {
        throw const FormatException('Invalid asset catalog');
      }
      final values = (decoded['data'] as List)
          .whereType<Map<String, dynamic>>()
          .toList();
      await cache.put(key, values);
      return values;
    } catch (_) {
      return cachedValues;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _save() async {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            walletText(
              context,
              zh: '请至少选择一个币种',
              en: 'Select at least one asset',
              zhTw: '請至少選擇一個幣種',
            ),
          ),
        ),
      );
      return;
    }
    final holder = await ref.read(walletDatabaseProvider.future);
    final wallet = await walletSession.wallet;
    if (wallet == null) return;
    await AssetSelectionRepository(CacheRepository(holder.database))
        .save(wallet.id, _network.name, _selected);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final orderedAssets = _assets.indexed.toList()
      ..sort((left, right) {
        final priority = _managementSortRank(left.$2.symbol)
            .compareTo(_managementSortRank(right.$2.symbol));
        return priority != 0 ? priority : left.$1.compareTo(right.$1);
      });
    final filtered = orderedAssets
        .map((entry) => entry.$2)
        .where(
          (asset) =>
              query.isEmpty ||
              asset.symbol.toLowerCase().contains(query) ||
              asset.displaySymbol.toLowerCase().contains(query) ||
              asset.name.toLowerCase().contains(query) ||
              asset.networkName.toLowerCase().startsWith(query) ||
              asset.tokenType.toLowerCase().startsWith(query),
        )
        .where(
          (asset) =>
              _networkFilter == null || asset.networkName == _networkFilter,
        )
        .toList();
    final added = filtered
        .where(
          (asset) => _originalSelected.contains(
            assetSelectionId(asset.chainCode, asset.symbol),
          ),
        )
        .toList();
    final unadded = filtered
        .where(
          (asset) => !_originalSelected.contains(
            assetSelectionId(asset.chainCode, asset.symbol),
          ),
        )
        .toList();
    final groups = <String, List<_ManagedAsset>>{};
    for (final asset in unadded) {
      groups
          .putIfAbsent(
            asset.symbol.isEmpty ? '#' : asset.symbol[0].toUpperCase(),
            () => [],
          )
          .add(asset);
    }
    final groupNames = sortNativeManagementGroupNames(groups.keys);
    final modified = !_setEquals(_selected, _originalSelected);
    return Scaffold(
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      body: SafeArea(
        child: _loading
            ? Center(
                child: CircularProgressIndicator(
                  color: assetColor(context, 0xFFA4A4A4),
                  strokeWidth: 2,
                ),
              )
            : Column(
                children: [
                  WalletTopBar.compact(
                    title: walletText(
                      context,
                      zh: '币种管理',
                      en: 'Manage assets',
                      zhTw: '幣種管理',
                    ),
                    onBack: () => Navigator.of(context).maybePop(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              walletText(
                                context,
                                zh: '资产配置',
                                en: 'ASSET CONFIGURATION',
                                zhTw: '資產配置',
                              ),
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 1.5,
                                color: assetColor(context, 0xFF626262),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '${_selected.length}/${_assets.length}',
                              style: TextStyle(
                                fontSize: 12,
                                color: assetColor(context, 0xFFA4A4A4),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _networkButton(context),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 48,
                          child: TextField(
                            keyboardAppearance: assetLight(context)
                                ? Brightness.light
                                : Brightness.dark,
                            controller: _searchController,
                            style: TextStyle(
                              fontSize: 14,
                              color: assetColor(context, 0xFFF5F5F5),
                            ),
                            maxLines: 1,
                            cursorColor: assetColor(context, 0xFFF5F5F5),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: walletText(
                                context,
                                zh: '搜索币种： BTC, ERC-20',
                                en: 'Search assets: BTC, ERC-20',
                                zhTw: '搜尋幣種： BTC, ERC-20',
                              ),
                              prefixIcon: Icon(
                                Icons.search,
                                size: 24,
                                color: assetColor(context, 0xFF626262),
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 48,
                              ),
                              suffixIcon: _searchController.text.isEmpty
                                  ? null
                                  : IconButton(
                                      onPressed: () => setState(
                                        () => _searchController.clear(),
                                      ),
                                      icon: Icon(
                                        Icons.close,
                                        size: 24,
                                        color: assetColor(context, 0xFF626262),
                                      ),
                                    ),
                              filled: true,
                              fillColor: assetColor(context, 0xFF181818),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: assetColor(context, 0xFF626262),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        if (filtered.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.radar_outlined,
                                  size: 32,
                                  color: assetColor(context, 0xFF626262),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  walletText(
                                    context,
                                    zh: '没有匹配的资产',
                                    en: 'No matching assets',
                                    zhTw: '沒有符合的資產',
                                  ),
                                  style: TextStyle(
                                    color: assetColor(context, 0xFFA4A4A4),
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  walletText(
                                    context,
                                    zh: '尝试搜索其他币种或切换网络',
                                    en: 'Try another search or network',
                                    zhTw: '請嘗試其他搜尋或切換網路',
                                  ),
                                  style: TextStyle(
                                    color: assetColor(context, 0xFF626262),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (added.isNotEmpty)
                          _groupTitle(
                            context,
                            walletText(
                              context,
                              zh: '已添加',
                              en: 'Added',
                              zhTw: '已新增',
                            ),
                          ),
                        ...added.map((asset) => _assetTile(asset)),
                        for (final groupName in groupNames) ...[
                          _groupTitle(context, groupName),
                          ...groups[groupName]!.map(
                            (asset) => _assetTile(asset),
                          ),
                        ],
                      ],
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: modified
                        ? Container(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                  color: assetColor(context, 0xFF292929),
                                ),
                              ),
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: assetColor(
                                    context,
                                    0xFF1A1A1A,
                                  ),
                                  foregroundColor: assetLight(context)
                                      ? Colors.white
                                      : assetColor(context, 0xFFF5F5F5),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: BorderSide(
                                      color: assetColor(context, 0xFF292929),
                                    ),
                                  ),
                                ),
                                onPressed: _save,
                                child: Text(
                                  walletText(
                                    context,
                                    zh: '保存更改',
                                    en: 'Save changes',
                                    zhTw: '儲存變更',
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _groupTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: assetColor(context, 0xFF626262),
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _assetTile(_ManagedAsset asset) {
    final id = assetSelectionId(asset.chainCode, asset.symbol);
    return Semantics(
      selected: _selected.contains(id),
      button: true,
      child: InkWell(
        onTap: () => setState(
          () =>
              _selected.contains(id) ? _selected.remove(id) : _selected.add(id),
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          color: _selected.contains(id)
              ? assetColor(context, 0xFF181818)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              WalletTokenIcon(
                primaryAsset: _iconAsset(asset),
                primaryUrl: asset.icon.startsWith('http') ? asset.icon : null,
                primarySymbol: asset.symbol,
                secondarySymbol: asset.isToken ? asset.networkSymbol : null,
                secondaryUrl:
                    asset.isToken && asset.networkIcon.startsWith('http')
                    ? asset.networkIcon
                    : null,
                secondaryAsset: asset.isToken
                    ? nativeTokenIconAsset(
                        asset.networkSymbol,
                        asset.networkIcon,
                      )
                    : null,
                size: 32,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          asset.displaySymbol,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: assetColor(context, 0xFFF5F5F5),
                          ),
                        ),
                        if (asset.isToken)
                          Text(
                            asset.networkName,
                            style: TextStyle(
                              fontSize: 12,
                              color: assetColor(context, 0xFFA4A4A4),
                            ),
                          ),
                        if (asset.tokenType.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: assetColor(context, 0xFF222222),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              asset.tokenType,
                              style: TextStyle(
                                fontSize: 10,
                                color: assetColor(context, 0xFFA4A4A4),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      asset.name.isEmpty ? asset.symbol : asset.name,
                      style: TextStyle(
                        fontSize: 13,
                        color: assetColor(context, 0xFF626262),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _selected.contains(id)
                      ? assetColor(context, 0xFFF5F5F5)
                      : Colors.transparent,
                  border: Border.all(
                    color: _selected.contains(id)
                        ? assetColor(context, 0xFFF5F5F5)
                        : assetColor(context, 0xFF626262),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  _selected.contains(id) ? Icons.check : Icons.add,
                  color: _selected.contains(id)
                      ? assetColor(context, 0xFF0B0B0B)
                      : assetColor(context, 0xFFA4A4A4),
                  size: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _iconAsset(_ManagedAsset asset) {
    return nativeTokenIconAsset(asset.symbol, asset.icon);
  }

  Widget _networkButton(BuildContext context) => InkWell(
    onTap: () async {
      final networks = <String, _ManagedAsset>{};
      final sorted = _assets.toList()
        ..sort((left, right) {
          final selectedOrder =
              (_originalSelected.contains(
                        assetSelectionId(right.chainCode, right.symbol),
                      )
                      ? 1
                      : 0)
                  .compareTo(
                    _originalSelected.contains(
                          assetSelectionId(left.chainCode, left.symbol),
                        )
                        ? 1
                        : 0,
                  );
          if (selectedOrder != 0) return selectedOrder;
          return (left.isToken ? 1 : 0).compareTo(right.isToken ? 1 : 0);
        });
      for (final asset in sorted) {
        if (asset.chainCode == 'DEFAULT_STABLECOIN') continue;
        networks.putIfAbsent(asset.networkName, () => asset);
      }
      final values = networks.values.toList()
        ..sort(
          (left, right) =>
              (left.networkName.isEmpty
                      ? '#'
                      : left.networkName[0].toUpperCase())
                  .compareTo(
                    right.networkName.isEmpty
                        ? '#'
                        : right.networkName[0].toUpperCase(),
                  ),
        );
      final selected = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        sheetAnimationStyle: const AnimationStyle(
          duration: Duration(milliseconds: 220),
          reverseDuration: Duration(milliseconds: 180),
        ),
        backgroundColor: Colors.transparent,
        builder: (context) => _TokenNetworkSheet(
          networks: values,
          selected: _networkFilter,
          iconAsset: _iconAsset,
        ),
      );
      if (mounted && selected != null) {
        setState(() => _networkFilter = selected.isEmpty ? null : selected);
      }
    },
    child: Container(
      height: 48,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: assetColor(context, 0xFF181818),
        border: Border.all(color: assetColor(context, 0xFF292929)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_networkFilter == null)
            Icon(
              Icons.hub_outlined,
              size: 22,
              color: assetColor(context, 0xFFA4A4A4),
            )
          else
            WalletTokenIcon(
              primaryUrl:
                  _assets
                      .firstWhere(
                        (asset) => asset.networkName == _networkFilter,
                      )
                      .icon
                      .startsWith('http')
                  ? _assets
                        .firstWhere(
                          (asset) => asset.networkName == _networkFilter,
                        )
                        .icon
                  : null,
              primaryAsset: _iconAsset(
                _assets.firstWhere(
                  (asset) => asset.networkName == _networkFilter,
                ),
              ),
              primarySymbol: _assets
                  .firstWhere((asset) => asset.networkName == _networkFilter)
                  .symbol,
              size: 24,
            ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              _networkFilter ??
                  walletText(
                    context,
                    zh: '所有网络',
                    en: 'All networks',
                    zhTw: '所有網路',
                  ),
              style: TextStyle(
                fontSize: 12,
                color: assetColor(context, 0xFFF5F5F5),
              ),
            ),
          ),
          Icon(
            Icons.expand_more,
            color: assetColor(context, 0xFFA4A4A4),
            size: 24,
          ),
        ],
      ),
    ),
  );
}

bool _setEquals(Set<String> left, Set<String> right) =>
    left.length == right.length && left.containsAll(right);

int _managementSortRank(String symbol) {
  const order = walletDefaultAssetSymbols;
  final rank = order.indexOf(symbol.trim().toUpperCase());
  return rank < 0 ? order.length : rank;
}

class _TokenNetworkSheet extends StatelessWidget {
  const _TokenNetworkSheet({
    required this.networks,
    required this.selected,
    required this.iconAsset,
  });
  final List<_ManagedAsset> networks;
  final String? selected;
  final String? Function(_ManagedAsset) iconAsset;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: _TokenNetworkSheetContent(
      networks: networks,
      selected: selected,
      iconAsset: iconAsset,
    ),
  );
}

class _TokenNetworkSheetContent extends StatefulWidget {
  const _TokenNetworkSheetContent({
    required this.networks,
    required this.selected,
    required this.iconAsset,
  });

  final List<_ManagedAsset> networks;
  final String? selected;
  final String? Function(_ManagedAsset) iconAsset;

  @override
  State<_TokenNetworkSheetContent> createState() =>
      _TokenNetworkSheetContentState();
}

class _TokenNetworkSheetContentState extends State<_TokenNetworkSheetContent> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _networkRow(_ManagedAsset? asset) {
    final selected = widget.selected == asset?.networkName;
    return InkWell(
      onTap: () => Navigator.of(context).pop(asset?.networkName ?? ''),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
        child: Row(
          children: [
            if (asset == null)
              SizedBox.square(
                dimension: 32,
                child: Icon(
                  Icons.hub_outlined,
                  size: 24,
                  color: assetColor(context, 0xFFA4A4A4),
                ),
              )
            else
              WalletTokenIcon(
                primaryAsset: widget.iconAsset(asset),
                primaryUrl: asset.icon.startsWith('http') ? asset.icon : null,
                primarySymbol: asset.symbol,
                size: 32,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                asset == null
                    ? walletText(
                        context,
                        zh: '所有网络',
                        en: 'All networks',
                        zhTw: '所有網路',
                      )
                    : asset.networkName,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: assetColor(context, 0xFFF5F5F5),
                ),
              ),
            ),
            if (selected)
              Icon(
                Icons.check_circle_outline,
                size: 24,
                color: assetColor(context, 0xFFF5F5F5),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _controller.text.toLowerCase();
    final filtered = widget.networks
        .where(
          (asset) =>
              asset.name.toLowerCase().contains(query) ||
              asset.symbol.toLowerCase().contains(query) ||
              asset.displaySymbol.toLowerCase().contains(query) ||
              asset.networkName.toLowerCase().startsWith(query),
        )
        .toList();
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).top -
        MediaQuery.viewInsetsOf(context).bottom;
    final contentHeight =
        16 +
        44 +
        15 +
        48 +
        64 +
        1 +
        (filtered.isEmpty ? 1 : filtered.length) * 64 +
        16 +
        MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: assetColor(context, 0xFF111111),
        borderRadius: BorderRadius.circular(25),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: contentHeight.clamp(0, availableHeight).toDouble(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close,
                            size: 24,
                            color: assetColor(context, 0xFFF5F5F5),
                          ),
                        ),
                      ),
                      Text(
                        walletText(
                          context,
                          zh: '选择网络',
                          en: 'Select network',
                          zhTw: '選擇網路',
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: assetColor(context, 0xFFF5F5F5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 15),
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: assetColor(context, 0xFF181818),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: 24,
                        color: assetColor(context, 0xFF626262),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          keyboardAppearance: assetLight(context)
                              ? Brightness.light
                              : Brightness.dark,
                          controller: _controller,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(
                            fontSize: 14,
                            color: assetColor(context, 0xFFF5F5F5),
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            hintText: walletText(
                              context,
                              zh: '搜索网络名称',
                              en: 'Search network name',
                              zhTw: '搜尋網路名稱',
                            ),
                            hintStyle: TextStyle(
                              fontSize: 16,
                              color: assetColor(context, 0xFF626262),
                            ),
                          ),
                        ),
                      ),
                      if (query.isNotEmpty)
                        IconButton(
                          onPressed: () => setState(() => _controller.clear()),
                          icon: Icon(
                            Icons.close,
                            size: 24,
                            color: assetColor(context, 0xFF626262),
                          ),
                        ),
                    ],
                  ),
                ),
                _networkRow(null),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: assetColor(context, 0xFF292929),
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (filtered.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            walletText(
                              context,
                              zh: '没有匹配的网络',
                              en: 'No matching networks',
                              zhTw: '沒有符合的網路',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: assetColor(context, 0xFFA4A4A4),
                            ),
                          ),
                        ),
                      ...filtered.map(_networkRow),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ManagedAsset {
  const _ManagedAsset({
    required this.chainCode,
    required this.networkName,
    required this.symbol,
    this.icon = '',
    this.name = '',
    this.isToken = false,
    this.networkSymbol = '',
    this.networkIcon = '',
    this.tokenType = '',
  });

  String get displaySymbol => walletAssetDisplaySymbol(
    chainCode: chainCode,
    symbol: symbol,
    isToken: isToken,
  );

  final String chainCode;
  final String networkName;
  final String symbol;
  final String icon;
  final String name;
  final bool isToken;
  final String networkSymbol;
  final String networkIcon;
  final String tokenType;
}
