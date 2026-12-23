import 'dart:developer' as developer;

import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/security/receive_address_manifest.dart';
import 'package:qwold/core/security/receive_address_protection.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/receive_address_detail_screen.dart';
import 'package:qwold/features/wallet/presentation/receive_address_guard.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ReceiveAddressListScreen extends StatelessWidget {
  const ReceiveAddressListScreen({super.key});

  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: ReceiveAddressGuard(
      builder: (_, payload) =>
          _ReceiveAddressListScreenContent(payload: payload),
    ),
  );
}

class _ReceiveAddressListScreenContent extends ConsumerStatefulWidget {
  const _ReceiveAddressListScreenContent({required this.payload});
  final Object payload;
  @override
  ConsumerState<_ReceiveAddressListScreenContent> createState() =>
      _ReceiveAddressListScreenState();
}

class _NetworkMetadata {
  const _NetworkMetadata({
    required this.icon,
    required this.sno,
    required this.code,
    required this.chainId,
    required this.name,
    required this.coinSymbol,
  });

  final String icon;
  final int sno;
  final String code;
  final String chainId;
  final String name;
  final String coinSymbol;
}

class _ReceiveAddressListScreenState
    extends WalletBoundState<_ReceiveAddressListScreenContent> {
  static const _stellarIconUrl =
      'https://www.okx.com/cdn/assets/imgs/221/981829683E838EC1.png';
  static const _xrpIconUrl =
      'https://www.okx.com/cdn/announce/20230419/1681875637926ca623341-1b36-4572-b1f7-8132abf5aa38.png';
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _iconFor(String code) {
    final value = code.toLowerCase();
    if (value.contains('chiliz') || value.contains('chz')) {
      return 'assets/native_wallet/chiliz_icon.webp';
    }
    if (value.contains('apechain') || value.contains('ape chain')) {
      return 'assets/native_wallet/apechain_icon.webp';
    }
    if (value.contains('btc')) return 'assets/native_wallet/btc_icon.png';
    if (value.contains('eth')) return 'assets/native_wallet/eth_icon.png';
    if (value.contains('tron') || value.contains('trx')) {
      return 'assets/native_wallet/trx_icon.png';
    }
    if (value.contains('bnb') || value == 'bsc') {
      return 'assets/native_wallet/bnb_icon.png';
    }
    if (value == 'evm' ||
        value.startsWith('evm:') ||
        value.contains('ethereum')) {
      return 'assets/native_wallet/eth_icon.png';
    }
    if (value.contains('doge')) {
      return 'https://assets.coingecko.com/coins/images/5/large/dogecoin.png';
    }
    if (value.contains('ltc')) {
      return 'https://assets.coingecko.com/coins/images/2/large/litecoin.png';
    }
    if (value.contains('xrp')) {
      return 'assets/native_wallet/xrp_network_icon.png';
    }
    if (value.contains('bsv')) {
      return 'https://assets.coingecko.com/coins/images/679/large/bitcoinsv.png';
    }
    if (value.contains('sui')) return 'assets/native_wallet/sui_icon.png';
    if (value.contains('sol')) return 'assets/native_wallet/sol_icon.png';
    if (value.contains('stellar') || value.contains('xlm')) {
      return 'assets/native_wallet/stellar_network_icon.png';
    }
    if (value.contains('fb')) return 'assets/native_wallet/fb_icon.png';
    return '';
  }

  String _iconForItem(AddressRecord item) {
    final supplied = item.logoUrl.trim();
    final code = item.tokenCode.trim().toUpperCase();
    if (code == 'BTC' || code == 'BITCOIN') {
      return 'assets/native_wallet/btc_icon.png';
    }
    if (supplied.split('?').first == _stellarIconUrl) {
      return 'assets/native_wallet/stellar_network_icon.png';
    }
    if (supplied.split('?').first == _xrpIconUrl) {
      return 'assets/native_wallet/xrp_network_icon.png';
    }
    final networkDescription = '${item.tokenCode} ${item.name} ${item.symbol}'
        .toLowerCase();
    if (networkDescription.contains('chiliz') || code == 'CHZ') {
      return 'assets/native_wallet/chiliz_icon.webp';
    }
    if (networkDescription.contains('apechain') ||
        networkDescription.contains('ape chain') ||
        code == 'APE') {
      return 'assets/native_wallet/apechain_icon.webp';
    }
    final usable =
        supplied.isNotEmpty &&
        supplied.toLowerCase() != 'null' &&
        (supplied.startsWith('http') || supplied.startsWith('assets/'));
    if (usable) return supplied;
    return _iconFor('${item.tokenCode} ${item.name} ${item.symbol}');
  }

  Future<Map<String, _NetworkMetadata>> _loadNetworkIcons() async {
    // Startup preloads the catalog; receiving must not wait for a refresh.
    final catalog = await (await ref.read(
      networkCatalogRepositoryProvider.future,
    )).loadCached();
    final result = <String, _NetworkMetadata>{};
    for (final value in catalog) {
      if (value['icon'] is! String || value['icon'].toString().trim().isEmpty) {
        continue;
      }
      final metadata = _NetworkMetadata(
        icon: value['icon'].toString().trim(),
        sno: int.tryParse(value['sno']?.toString() ?? '') ?? 1 << 30,
        code: value['code']?.toString().trim() ?? '',
        chainId: value['chainId']?.toString().trim() ?? '',
        name: value['name']?.toString().trim() ?? '',
        coinSymbol: value['coinSymbol']?.toString().trim() ?? '',
      );
      for (final field in [metadata.coinSymbol, metadata.code, metadata.name]) {
        if (field.isNotEmpty) result[field.toUpperCase()] = metadata;
      }
      if (metadata.code.toUpperCase() == 'EVM' && metadata.chainId.isNotEmpty) {
        result['EVM:${metadata.chainId}'.toUpperCase()] = metadata;
      }
    }
    return result;
  }

  AddressRecord _withNetworkIcon(
    AddressRecord item,
    Map<String, _NetworkMetadata> icons,
  ) {
    final supplied = item.logoUrl.trim();
    if (supplied.isNotEmpty && supplied.toLowerCase() != 'null') return item;
    final keys = [item.tokenCode, item.symbol, item.name]
        .map((value) => value.trim().toUpperCase())
        .where((value) => value.isNotEmpty);
    final icon = keys
        .map((key) => icons[key]?.icon)
        .firstWhere(
          (value) => value != null && value.isNotEmpty,
          orElse: () => null,
        );
    if (icon == null) return item;
    return AddressRecord(
      id: item.id,
      walletId: item.walletId,
      tokenCode: item.tokenCode,
      network: item.network,
      address: item.address,
      addressType: item.addressType,
      publicKey: item.publicKey,
      compressedPublicKey: item.compressedPublicKey,
      balance: item.balance,
      name: item.name,
      symbol: item.symbol,
      usd: item.usd,
      usd24hChange: item.usd24hChange,
      precision: item.precision,
      logoUrl: icon,
    );
  }

  AddressRecord _normalizeEvmAddress(AddressRecord item) {
    final code = item.tokenCode.trim();
    if (!RegExp(
      r'^(0x[0-9a-f]+|[0-9]+)$',
      caseSensitive: false,
    ).hasMatch(code)) {
      return item;
    }
    return AddressRecord(
      id: item.id,
      walletId: item.walletId,
      tokenCode: 'EVM',
      network: item.network,
      address: item.address,
      addressType: item.addressType,
      publicKey: item.publicKey,
      compressedPublicKey: item.compressedPublicKey,
      balance: item.balance,
      name: item.name.isEmpty ? 'EVM' : item.name,
      symbol: item.symbol.isEmpty ? 'ETH' : item.symbol,
      usd: item.usd,
      usd24hChange: item.usd24hChange,
      precision: item.precision,
      logoUrl: item.logoUrl,
    );
  }

  String _displaySymbol(AddressRecord item) {
    // Presentation only. EVM rows share a code, so use their network name
    // to distinguish native coins without changing the address record.
    final code = canonicalWalletChainCode(
      item.tokenCode.trim().toUpperCase() == 'EVM' &&
              item.name.trim().isNotEmpty
          ? item.name
          : item.tokenCode,
    );
    final symbol = switch (code) {
      'BTC' => 'BTC',
      'TRON' => 'TRX',
      'SOLANA' => 'SOL',
      'CARDANO' => 'ADA',
      'APTOS' => 'APT',
      'COSMOS' => 'ATOM',
      'STELLAR' => 'XLM',
      'STACKS' => 'STX',
      'DOGE' => 'DOGE',
      'LTC' => 'LTC',
      'XRP' || 'XRP LEDGER' => 'XRP',
      'BCH' || 'BITCOIN CASH' => 'BCH',
      'BSV' || 'BITCOIN SV' => 'BSV',
      'BELL' || 'BELLSCOIN' => 'BELL',
      'FB' || 'FRACTALBITCOIN' => 'FB',
      'NEAR' => 'NEAR',
      'SUI' => 'SUI',
      'TON' || 'TONCOIN' => 'TON',
      'FLOW' || 'FLOW EVM TESTNET' || 'EVM:747' || 'EVM:545' => 'FLOW',
      'AVAX' || 'EVM:43114' || 'EVM:43113' => 'AVAX',
      'BSC' || 'EVM:56' || 'EVM:97' || 'OPBNB' || 'EVM:204' => 'BNB',
      'EVM:137' || 'EVM:80002' => 'POL',
      'MNT' || 'EVM:5000' => 'MNT',
      'METIS' || 'METIS ANDROMEDA' || 'EVM:1088' => 'METIS',
      'CHZ' || 'CHILIZ' || 'EVM:88888' => 'CHZ',
      'APE' || 'APECHAIN' || 'APE CHAIN' || 'EVM:33139' => 'APE',
      'EVM:1' ||
      'EVM:11155111' ||
      'EVM:42161' ||
      'EVM:421614' ||
      'OPTIMISM' ||
      'EVM:10' ||
      'EVM:11155420' ||
      'BASE' ||
      'EVM:8453' ||
      'EVM:84532' ||
      'LINEA' ||
      'EVM:59144' ||
      'SCROLL' ||
      'EVM:534352' ||
      'ZKSYNC ERA' ||
      'ZKSYNC' ||
      'EVM:324' ||
      'BLAST' ||
      'EVM:81457' ||
      'POLYGON ZKEVM' ||
      'EVM:1101' ||
      'MODE' ||
      'EVM:34443' ||
      'ZORA' ||
      'EVM:7777777' ||
      'MANTA PACIFIC' ||
      'EVM:169' => 'ETH',
      _ => item.symbol.isEmpty ? item.tokenCode : item.symbol,
    };
    return walletAssetDisplaySymbol(
      chainCode: item.tokenCode,
      symbol: symbol,
      isToken: false,
    );
  }

  String _chainName(AddressRecord item) {
    switch (item.tokenCode.trim().toUpperCase()) {
      case 'ETH':
      case 'ETHEREUM':
        return 'Ethereum';
      case 'EVM':
        final name = item.name.trim();
        return name.isEmpty || name.toLowerCase() == 'evm' ? 'Ethereum' : name;
      case 'BSC':
      case 'BNB':
        return 'BNB Chain';
      case 'BTC':
      case 'BITCOIN':
        return 'Bitcoin';
      case 'FB':
      case 'FRACTALBITCOIN':
        return 'Fractal Bitcoin';
      case 'DOGE':
        return 'Dogecoin';
      case 'FLOW':
        return 'Flow';
      case 'NEAR':
        return 'Near';
      case 'STELLAR':
      case 'XLM':
        return 'Stellar';
      case 'SOL':
      case 'SOLANA':
        return 'Solana';
      case 'SUI':
        return 'Sui';
      case 'LTC':
        return 'Litecoin';
      case 'BCH':
        return 'Bitcoin Cash';
      case 'BSV':
        return 'Bitcoin SV';
      case 'XRP':
      case 'RIPPLE':
        return 'XRP';
      case 'POL':
      case 'POLYGON':
        return 'Polygon';
      case 'TON':
        return 'TON';
      case 'ADA':
      case 'CARDANO':
        return 'Cardano';
      case 'APT':
      case 'APTOS':
        return 'Aptos';
      case 'TRX':
      case 'TRON':
        return 'Tron';
      default:
        return item.name.isEmpty ? _displaySymbol(item) : item.name;
    }
  }

  String _networkKey(AddressRecord item) {
    final code = item.tokenCode.trim().toUpperCase();
    switch (code) {
      case 'ETH':
      case 'ETHEREUM':
      case 'EVM':
        final name = item.name.trim().toLowerCase();
        return name.isEmpty || name == 'evm' ? 'evm' : 'evm:$name';
      case 'BSC':
      case 'BNB':
        return 'bsc';
      case 'BTC':
      case 'BITCOIN':
        return 'bitcoin';
      case 'TRON':
      case 'TRX':
        return 'tron';
      default:
        return code.toLowerCase();
    }
  }

  List<AddressRecord> _nativeNetworks(List<AddressRecord> records) {
    final byNetwork = <String, AddressRecord>{};
    for (final record in records) {
      final key = '${_networkKey(record)}|${record.address}';
      byNetwork.putIfAbsent(key, () => record);
    }
    return byNetwork.values.toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final title = walletText(
      context,
      zh: '接收资产',
      en: 'Receive assets',
      zhTw: '接收資產',
    );
    final background = assetColor(context, 0xFF0B0B0B);
    final primaryText = assetColor(context, 0xFFF5F5F5);
    final secondaryText = assetColor(context, 0xFFA4A4A4);
    final tertiaryText = assetColor(context, 0xFF626262);
    final searchPlaceholder = walletText(
      context,
      zh: '搜索加密货币',
      en: 'Search crypto',
      zhTw: '搜尋加密貨幣',
    );

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        backgroundColor: background,
        toolbarHeight: 64,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: WalletBackButton(
            onPressed: () => Navigator.of(context).pop(),
            containerColor: Colors.transparent,
            iconColor: secondaryText,
          ),
        ),
        titleSpacing: 0,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: primaryText,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        actions: const [SizedBox(width: 60)],
      ),
      body: ref
          .watch(addressRepositoryProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) {
              developer.log(
                'address repository provider failed',
                name: 'ReceiveAddresses',
                error: error,
                stackTrace: stack,
              );
              return const SizedBox.shrink();
            },
            data: (addressRepository) => ref
                .watch(walletRepositoryProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, stack) {
                    developer.log(
                      'wallet repository provider failed',
                      name: 'ReceiveAddresses',
                      error: error,
                      stackTrace: stack,
                    );
                    return const SizedBox.shrink();
                  },
                  data: (walletRepository) => FutureBuilder<WalletRecord?>(
                    future: walletSession.wallet,
                    builder: (context, accountSnapshot) {
                      final account = accountSnapshot.data;
                      if (accountSnapshot.hasError) {
                        developer.log(
                          'current wallet query failed',
                          name: 'ReceiveAddresses',
                          error: accountSnapshot.error,
                          stackTrace: accountSnapshot.stackTrace,
                        );
                      }
                      return FutureBuilder<List<AddressRecord>>(
                        future: account == null
                            ? Future.value(const [])
                            : addressRepository
                                  .listForWallet(
                                    account.id,
                                    network:
                                        ref.read(appConfigProvider).network ==
                                            'testnet'
                                        ? WalletNetwork.testnet
                                        : WalletNetwork.mainnet,
                                  )
                                  .then((items) async {
                                    final networkIcons =
                                        await _loadNetworkIcons();
                                    final cachedItems = receiveAddressRecords(
                                      widget.payload,
                                      account.id,
                                      ref.read(appConfigProvider).network ==
                                              'testnet'
                                          ? WalletNetwork.testnet
                                          : WalletNetwork.mainnet,
                                    );
                                    final source = cachedItems
                                        .map(
                                          (item) => _withNetworkIcon(
                                            _normalizeEvmAddress(item),
                                            networkIcons,
                                          ),
                                        )
                                        .toList(growable: false);
                                    final evmAddress = source
                                        .where(
                                          (item) =>
                                              item.tokenCode
                                                      .trim()
                                                      .toUpperCase() ==
                                                  'EVM' ||
                                              RegExp(
                                                r'^(0x[0-9a-f]+|[0-9]+)$',
                                                caseSensitive: false,
                                              ).hasMatch(item.tokenCode.trim()),
                                        )
                                        .map((item) => item.address)
                                        .firstWhere(
                                          (address) => address.isNotEmpty,
                                          orElse: () => source
                                              .map(
                                                (item) => item.address.trim(),
                                              )
                                              .firstWhere(
                                                (address) => RegExp(
                                                  r'^0x[0-9a-f]{40}$',
                                                  caseSensitive: false,
                                                ).hasMatch(address),
                                                orElse: () => '',
                                              ),
                                        );
                                    final expanded = <AddressRecord>[...source];
                                    if (evmAddress.isNotEmpty) {
                                      final existing = expanded
                                          .map(
                                            (item) =>
                                                '${item.tokenCode}:${item.name}:${item.address}',
                                          )
                                          .toSet();
                                      final evmNetworks = networkIcons.values
                                          .where(
                                            (metadata) =>
                                                metadata.code.toUpperCase() ==
                                                    'EVM' &&
                                                metadata.chainId.isNotEmpty &&
                                                metadata.name.isNotEmpty,
                                          )
                                          .fold<Map<String, _NetworkMetadata>>(
                                            {},
                                            (result, metadata) {
                                              result[metadata.chainId] =
                                                  metadata;
                                              return result;
                                            },
                                          )
                                          .values;
                                      for (final metadata in evmNetworks) {
                                        final item = AddressRecord(
                                          walletId: account.id,
                                          tokenCode: 'EVM',
                                          network:
                                              ref
                                                      .read(appConfigProvider)
                                                      .network ==
                                                  'testnet'
                                              ? WalletNetwork.testnet
                                              : WalletNetwork.mainnet,
                                          address: evmAddress,
                                          addressType:
                                              AddressType.defaultAddress,
                                          name: metadata.name,
                                          symbol: metadata.coinSymbol.isEmpty
                                              ? 'ETH'
                                              : metadata.coinSymbol,
                                          logoUrl: metadata.icon,
                                        );
                                        if (existing.add(
                                          '${item.tokenCode}:${item.name}:${item.address}',
                                        )) {
                                          expanded.add(item);
                                        }
                                      }
                                    }
                                    final displaySource = expanded;
                                    final seen = <String>{};
                                    final networks = _nativeNetworks(displaySource)
                                        .where(
                                          (item) => seen.add(
                                            '${_networkKey(item)}|${item.address}|${item.addressType.name}',
                                          ),
                                        )
                                        .toList();
                                    networks.sort((left, right) {
                                      int order(AddressRecord item) {
                                        final keys =
                                            [
                                              item.tokenCode,
                                              item.symbol,
                                              item.name,
                                            ].map(
                                              (value) =>
                                                  value.trim().toUpperCase(),
                                            );
                                        for (final key in keys) {
                                          final metadata = networkIcons[key];
                                          if (metadata != null) {
                                            return metadata.sno;
                                          }
                                        }
                                        return 1 << 30;
                                      }

                                      final bySno = order(left)
                                          .compareTo(order(right));
                                      if (bySno != 0) return bySno;
                                      return _chainName(left)
                                          .compareTo(_chainName(right));
                                    });
                                    return networks;
                                  }),
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            developer.log(
                              'address list query failed',
                              name: 'ReceiveAddresses',
                              error: snapshot.error,
                              stackTrace: snapshot.stackTrace,
                            );
                          }
                          final values =
                              (snapshot.data ?? const <AddressRecord>[])
                                  .where((item) => item.address.isNotEmpty)
                                  .where(
                                    (item) =>
                                        _query.isEmpty ||
                                        item.tokenCode.toLowerCase().contains(
                                          _query.toLowerCase(),
                                        ) ||
                                        item.name.toLowerCase().contains(
                                          _query.toLowerCase(),
                                        ) ||
                                        item.address.toLowerCase().contains(
                                          _query.toLowerCase(),
                                        ),
                                  )
                                  .toList();
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  18,
                                  24,
                                  0,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    walletText(
                                      context,
                                      zh: '选择对应链地址收款',
                                      en: 'Choose a chain address to receive',
                                      zhTw: '選擇對應鏈地址收款',
                                    ),
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  18,
                                  24,
                                  16,
                                ),
                                child: Container(
                                  height: 48,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: assetColor(context, 0xFF181818),
                                    border: Border.all(
                                      color: assetColor(context, 0xFF222222),
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.search,
                                        color: secondaryText,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TextField(
                                          keyboardAppearance:
                                              assetLight(context)
                                              ? Brightness.light
                                              : Brightness.dark,
                                          controller: _searchController,
                                          onChanged: (value) =>
                                              setState(() => _query = value),
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: primaryText,
                                            fontSize: 14,
                                          ),
                                          decoration: InputDecoration(
                                            isCollapsed: true,
                                            border: InputBorder.none,
                                            filled: false,
                                            hintText: searchPlaceholder,
                                            hintStyle: TextStyle(
                                              color: tertiaryText,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (_query.isNotEmpty)
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 48,
                                            minHeight: 48,
                                          ),
                                          icon: Icon(
                                            Icons.close,
                                            color: secondaryText,
                                            size: 24,
                                          ),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() => _query = '');
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      color: assetColor(context, 0xFF111111),
                                      child: ListView.separated(
                                        itemCount: values.length,
                                        separatorBuilder: (_, _) => Divider(
                                          height: 1,
                                          indent: 32,
                                          endIndent: 16,
                                          color: assetColor(
                                            context,
                                            0xFF1A1A1A,
                                          ),
                                        ),
                                        itemBuilder: (context, index) {
                                          final item = values[index];
                                          final name = _chainName(item);
                                          final icon = _iconForItem(item);
                                          return TweenAnimationBuilder<double>(
                                            tween: Tween(begin: 0, end: 1),
                                            duration: Duration(
                                              milliseconds:
                                                  180 +
                                                  (index.clamp(0, 6) * 35),
                                            ),
                                            curve: Curves.easeOutCubic,
                                            builder: (context, value, child) =>
                                                Opacity(
                                                  opacity: value,
                                                  child: Transform.translate(
                                                    offset: Offset(
                                                      0,
                                                      (1 - value) * 6,
                                                    ),
                                                    child: child,
                                                  ),
                                                ),
                                            child: InkWell(
                                              onTap: () =>
                                                  Navigator.of(context).push(
                                                    MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          ReceiveAddressDetailScreen(
                                                            address: item,
                                                            networkName: name,
                                                            icon: icon,
                                                          ),
                                                    ),
                                                  ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                      16,
                                                      16,
                                                      8,
                                                      16,
                                                    ),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    WalletTokenIcon(
                                                      primaryAsset:
                                                          icon.startsWith(
                                                            'assets/',
                                                          )
                                                          ? icon
                                                          : null,
                                                      primaryUrl:
                                                          icon.startsWith(
                                                            'http',
                                                          )
                                                          ? icon
                                                          : null,
                                                      primarySymbol:
                                                          _displaySymbol(item),
                                                      size: 36,
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Row(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .center,
                                                            children: [
                                                              Expanded(
                                                                child: Text(
                                                                  name,
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: TextStyle(
                                                                    color:
                                                                        primaryText,
                                                                    fontSize:
                                                                        14,
                                                                    height:
                                                                        1.25,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w600,
                                                                    letterSpacing:
                                                                        -0.15,
                                                                  ),
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                width: 8,
                                                              ),
                                                              Text(
                                                                _displaySymbol(
                                                                  item,
                                                                ).toUpperCase(),
                                                                style: TextStyle(
                                                                  color:
                                                                      tertiaryText,
                                                                  fontSize: 10,
                                                                  height: 1,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  letterSpacing:
                                                                      0.8,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                          const SizedBox(
                                                            height: 4,
                                                          ),
                                                          Text(
                                                            item.address,
                                                            style: TextStyle(
                                                              color:
                                                                  secondaryText,
                                                              fontFamily:
                                                                  'monospace',
                                                              fontSize: 11.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w400,
                                                              height: 1.35,
                                                              letterSpacing:
                                                                  0.05,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    IconButton(
                                                      onPressed: () async {
                                                        if (!ref
                                                                .read(
                                                                  receiveAddressProtectionProvider,
                                                                )
                                                                .authorized ||
                                                            !walletSession
                                                                .isActive) {
                                                          return;
                                                        }
                                                        await Clipboard.setData(
                                                          ClipboardData(
                                                            text: item.address,
                                                          ),
                                                        );
                                                        if (mounted) {
                                                          WalletTopTip.showSuccess(
                                                            this.context,
                                                            walletText(
                                                              this.context,
                                                              zh: '地址已复制',
                                                              en: 'Address copied',
                                                              zhTw: '地址已複製',
                                                            ),
                                                          );
                                                        }
                                                      },
                                                      icon: Icon(
                                                        Icons.copy,
                                                        color: secondaryText,
                                                        size: 20,
                                                      ),
                                                      constraints:
                                                          const BoxConstraints.tightFor(
                                                            width: 32,
                                                            height: 32,
                                                          ),
                                                      padding: EdgeInsets.zero,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  30,
                                  14,
                                  24,
                                  10,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.info_outline,
                                      color: tertiaryText,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        walletText(
                                          context,
                                          zh: '请确认收款网络与转账网络一致',
                                          en: 'Make sure the receive and sending networks match',
                                          zhTw: '請確認收款網路與轉帳網路一致',
                                        ),
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
          ),
    );
  }
}
