import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/swap_token_decimals_resolver.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/features/wallet/domain/market_quote.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cross_chain_swap_confirm_screen.dart';
import 'swap_theme_scope.dart';

const zeroXNativeTokenAddress = '0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE';
const _tronNativeTokenAddress = 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb';
const _minimumCrossChainQuoteUsdRatio = 0.5;
const _minimumSameChainQuoteUsdRatio = 0.75;
const _maximumQuoteUsdRatio = 1.75;

String? swapAmountToBaseUnits(String value, int decimals) {
  final normalized = value.trim();
  if (!RegExp(r'^\d+(?:\.\d*)?$').hasMatch(normalized)) return null;
  final parts = normalized.split('.');
  final fraction = parts.length == 2 ? parts[1] : '';
  if (fraction.length > decimals) return null;
  final whole = parts.first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final raw = '$whole${fraction.padRight(decimals, '0')}'.replaceFirst(
    RegExp(r'^0+(?=\d)'),
    '',
  );
  return BigInt.tryParse(raw)?.toString();
}

bool _hasPositiveDecimalAmount(String value) {
  if (!RegExp(r'^\d+(?:\.\d*)?$').hasMatch(value)) return false;
  return value.replaceAll('.', '').contains(RegExp(r'[1-9]'));
}

_SwapAsset _assetWithDecimals(_SwapAsset asset, int decimals) => _SwapAsset(
  symbol: asset.symbol,
  name: asset.name,
  tokenAddress: asset.tokenAddress,
  walletAddress: asset.walletAddress,
  balance: asset.balance,
  decimals: decimals,
  icon: asset.icon,
);

String swapAmountFromBaseUnits(String value, int decimals) {
  final amount = BigInt.tryParse(value);
  if (amount == null || amount.isNegative) return '0';
  if (decimals <= 0) return amount.toString();
  final digits = amount.toString().padLeft(decimals + 1, '0');
  final whole = digits.substring(0, digits.length - decimals);
  final fraction = digits
      .substring(digits.length - decimals)
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? whole : '$whole.$fraction';
}

String formatSwapQuoteAmount(String value) {
  final normalized = _normalizedDecimal(value);
  if (normalized == null) return '0';
  final parts = normalized.split('.');
  final whole = parts.first;
  final fraction = parts.length == 2 ? parts[1] : '';
  if (whole != '0') {
    return _formatDecimalForDisplay(whole, fraction, 2, groupWhole: true);
  }
  if (fraction.isEmpty) return '0';
  final firstNonZero = fraction.indexOf(RegExp(r'[1-9]'));
  if (firstNonZero < 0) return '0';
  if (firstNonZero < 2) {
    return _formatDecimalForDisplay(whole, fraction, 4);
  }
  if (firstNonZero < 4) {
    return _formatDecimalForDisplay(whole, fraction, 6);
  }
  if (firstNonZero >= 8) return '< 0.00000001';
  return _formatDecimalForDisplay(whole, fraction, firstNonZero + 4);
}

String _formatDecimalForDisplay(
  String whole,
  String fraction,
  int fractionDigits, {
  bool groupWhole = false,
}) {
  final truncated = fraction
      .substring(0, fraction.length.clamp(0, fractionDigits))
      .replaceFirst(RegExp(r'0+$'), '');
  final displayedWhole = groupWhole
      ? whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')
      : whole;
  return truncated.isEmpty ? displayedWhole : '$displayedWhole.$truncated';
}

double swapAmountFontSize(String value) {
  final length = value.trim().length;
  if (length <= 8) return 27;
  if (length <= 12) return 23;
  if (length <= 16) return 19;
  return 16;
}

String swapQuoteRate({
  required String sellAmount,
  required int sellDecimals,
  required String buyAmount,
  required int buyDecimals,
  int fractionDigits = 8,
}) {
  final sell = BigInt.tryParse(sellAmount);
  final buy = BigInt.tryParse(buyAmount);
  if (sell == null || buy == null || sell <= BigInt.zero || buy < BigInt.zero) {
    return '0';
  }
  final scale = BigInt.from(10).pow(fractionDigits);
  final numerator = buy * BigInt.from(10).pow(sellDecimals) * scale;
  final denominator = sell * BigInt.from(10).pow(buyDecimals);
  final rate = numerator ~/ denominator;
  final digits = rate.toString().padLeft(fractionDigits + 1, '0');
  final whole = digits.substring(0, digits.length - fractionDigits);
  final fraction = digits
      .substring(digits.length - fractionDigits)
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? whole : '$whole.$fraction';
}

String formatSwapUsdValue(double value) {
  if (!value.isFinite || value <= 0) return '\$0.00';
  return '\$${value.toStringAsFixed(2)}';
}

class SwapScreen extends ConsumerStatefulWidget {
  const SwapScreen({this.onBack, super.key});

  final VoidCallback? onBack;

  @override
  ConsumerState<SwapScreen> createState() => _SwapScreenState();
}

class _SwapScreenState extends WalletBoundState<SwapScreen> {
  final _sellAmountController = TextEditingController();
  final _decimalsResolver = SwapTokenDecimalsResolver();
  Timer? _priceDebounce;
  int _priceRequestId = 0;
  int _balanceRequestId = 0;
  bool _maximumError = false;
  String? _maximumSellAmount;
  String? _maximumBalanceLimit;
  String _sellChainKey = _ethereumSwapChainKey;
  String _buyChainKey = _ethereumSwapChainKey;
  Map<String, _SwapChain> _chains = Map<String, _SwapChain>.of(
    _fallbackSwapChains,
  );
  final _catalogs = <String, List<SwapCatalogToken>>{};
  final _catalogLoads = <String, Future<void>>{};
  Set<String>? _crossChainPairs;
  Set<String> _executableCrossChainIds = const {};
  List<WalletAssetBalanceRecord> _balanceRecords = const [];
  late List<_SwapAsset> _sellAssets;
  late List<_SwapAsset> _buyAssets;
  late _SwapAsset _sellAsset;
  late _SwapAsset _buyAsset;
  String? _buyAmount;
  _SwapQuoteDetails? _quoteDetails;
  String? _priceError;
  bool _refreshingAssets = false;
  final Set<bool> _assetPickerOpen = <bool>{};
  bool _loadingPrice = false;
  bool _pairUnavailable = false;
  bool _catalogUnavailable = false;
  bool _catalogUnsupported = false;
  bool _routesUnavailable = false;

  bool get _isMainnet => ref.read(appConfigProvider).isMainnet;
  _SwapChain get _sellChain =>
      _chains[_sellChainKey] ?? _fallbackSwapChains[_ethereumSwapChainKey]!;
  _SwapChain get _buyChain =>
      _chains[_buyChainKey] ?? _fallbackSwapChains[_ethereumSwapChainKey]!;
  bool get _isCrossChain => !_sameSwapChain(_sellChain, _buyChain);
  bool get _originExecutionSupported =>
      _sellChain.providerExecutable ||
      (_sellChain.rpcType.toUpperCase() == 'EVM' &&
          _sellChain.zeroXChainId != null) ||
      (_sellChain.crossChainId != null &&
          _executableCrossChainIds.contains(_sellChain.crossChainId)) ||
      _isTronChain(_sellChain) ||
      _isSolanaChain(_sellChain);
  String get _destinationAddress =>
      _validSwapAddress(_buyChain, _buyAsset.walletAddress)
      ? _buyAsset.walletAddress
      : _sellAsset.walletAddress;
  bool get _chainPairAvailable {
    if (!_isCrossChain) {
      return _sellChain.crossChainId != null;
    }
    final originChainId = _sellChain.crossChainId;
    final destinationChainId = _buyChain.crossChainId;
    if (originChainId == null || destinationChainId == null) return false;
    return _crossChainPairs == null ||
        _crossChainPairs!.contains('$originChainId:$destinationChainId');
  }

  bool get _unsupportedCrossChainPair =>
      _priceError == _unsupportedChainPairError;
  bool get _unsupportedSingleChainSwap =>
      _priceError == _unsupportedSingleChainSwapError;
  bool get _isSolanaSingleChain => !_isCrossChain && _isSolanaChain(_sellChain);
  bool get _isTronSingleChain => !_isCrossChain && _isTronChain(_sellChain);
  String get _unsupportedPairError => _isCrossChain
      ? _unsupportedChainPairError
      : _unsupportedSingleChainSwapError;

  (String, String, String, int, String, int, String, String, String?)
  get _priceInputs => (
    _sellChainKey,
    _buyChainKey,
    _sellAsset.tokenAddress.toLowerCase(),
    _sellAsset.decimals,
    _buyAsset.tokenAddress.toLowerCase(),
    _buyAsset.decimals,
    _sellAsset.walletAddress.toLowerCase(),
    _destinationAddress.toLowerCase(),
    swapAmountToBaseUnits(_sellAmountController.text, _sellAsset.decimals),
  );

  bool get _hasPositiveAmount {
    if (!_hasPositiveDecimalAmount(_sellAmountController.text.trim())) {
      return false;
    }
    if (_sellAsset.decimals < 0) return true;
    final rawAmount = swapAmountToBaseUnits(
      _sellAmountController.text,
      _sellAsset.decimals,
    );
    return rawAmount != null && BigInt.parse(rawAmount) > BigInt.zero;
  }

  bool get _hasEnoughBalance {
    final rawAmount = swapAmountToBaseUnits(
      _sellAmountController.text,
      _sellAsset.decimals,
    );
    final rawBalance = swapAmountToBaseUnits(
      _editableBalance(_sellAsset.balance, _sellAsset.decimals),
      _sellAsset.decimals,
    );
    if (rawAmount == null || rawBalance == null) return false;
    return BigInt.parse(rawAmount) <= BigInt.parse(rawBalance);
  }

  String? get _sellAmountUsd {
    final amount = double.tryParse(_sellAmountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) return null;
    final price = walletUsdPrice(
      quotes: ref.watch(marketQuotesProvider),
      symbol: _sellAsset.symbol,
      fallback: 0,
    );
    if (!price.isFinite || price <= 0) return null;
    return formatSwapUsdValue(amount * price);
  }

  @override
  void initState() {
    super.initState();
    _setFallbackAssets();
    ref.listenManual<int>(walletBalanceVersionProvider, (_, _) {
      unawaited(_loadBalances());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initializeAssets());
    });
  }

  void _setFallbackAssets() {
    _sellAssets = _placeholderAssets(_sellChain);
    _buyAssets = _placeholderAssets(_buyChain);
    _sellAsset = _sellAssets.first;
    _buyAsset = _buyAssets[1];
  }

  Future<void> _loadAssets() async {
    await Future.wait([
      _loadBalances(),
      if (!_hasLoadedCatalog(_sellChain)) _loadCatalog(_sellChainKey),
      if (_buyChainKey != _sellChainKey && !_hasLoadedCatalog(_buyChain))
        _loadCatalog(_buyChainKey),
    ]);
  }

  bool _hasLoadedCatalog(_SwapChain chain) =>
      _catalogs.containsKey(chain.catalogChainId) &&
      !_catalogUnavailable &&
      !_catalogUnsupported;

  Future<void> _refreshAssets() async {
    if (_refreshingAssets) return;
    setState(() => _refreshingAssets = true);
    try {
      await _loadAssets();
    } finally {
      if (mounted) setState(() => _refreshingAssets = false);
    }
  }

  Future<void> _initializeAssets() async {
    await Future.wait([
      _loadSwapNetworksAndRoutes(),
      _loadBalances(),
      _loadCatalog(_sellChainKey),
      if (_buyChainKey != _sellChainKey) _loadCatalog(_buyChainKey),
    ]);
  }

  Future<void> _loadSwapNetworksAndRoutes() async {
    if (!_isMainnet) return;
    try {
      final repository = await ref.read(
        networkCatalogRepositoryProvider.future,
      );
      var catalog = await repository.loadCached();
      if (catalog.isEmpty) catalog = await repository.load();
      final chains = _swapChainsFromNetworkCatalog(catalog);
      if (!mounted || chains.isEmpty) return;
      final previousPriceInputs = _priceInputs;
      final previousSellChainKey = _sellChainKey;
      final previousBuyChainKey = _buyChainKey;
      setState(() {
        _chains = {for (final chain in chains) chain.key: chain};
        _routesUnavailable = false;
        _rebuildAssets();
      });

      try {
        final sources = await ref
            .read(zeroXSwapClientProvider)
            .crossChainSources();
        if (!mounted) return;
        _crossChainPairs = {
          for (final pair in sources.pairs)
            '${pair.originChainId}:${pair.destinationChainId}',
        };
        final providerChains = {
          for (final chain in sources.chains)
            if (chain.walletChainCode.isNotEmpty &&
                chain.walletChainCode.toUpperCase() != 'EVM')
              _providerChainKey(chain.walletChainCode): chain,
          for (final chain in sources.chains)
            if (chain.walletChainCode.isEmpty)
              _providerChainKey(chain.name): chain,
        };
        final providerChainsById = {
          for (final chain in sources.chains) chain.chainId: chain,
        };
        _chains = {
          for (final entry in _chains.entries)
            entry.key: _chainWithProviderCapability(
              entry.value,
              providerChainsById[entry.value.crossChainId] ??
                  providerChains[_providerChainKey(entry.value.rpcType)] ??
                  providerChains[_providerChainKey(
                    entry.value.catalogChainId,
                  )] ??
                  providerChains[_providerChainKey(entry.value.name)] ??
                  providerChains[_providerChainKey(entry.value.nativeSymbol)],
            ),
        };
        _executableCrossChainIds = {
          for (final chain in sources.chains)
            if (chain.executable) chain.chainId,
        };
        setState(() => _routesUnavailable = false);
      } catch (error, stack) {
        AppLogger.error(
          'Swap cross-chain capabilities load failed',
          error: error,
          stackTrace: stack,
        );
        if (mounted) {
          setState(() {
            _crossChainPairs = null;
            _routesUnavailable = true;
          });
        }
      }
      if (!_chains.containsKey(_sellChainKey) ||
          _chains[_sellChainKey]?.catalogChainId.trim().isEmpty == true) {
        _sellChainKey = _firstSwapChainKey(chains);
      }
      if (!_chains.containsKey(_buyChainKey) ||
          _chains[_buyChainKey]?.catalogChainId.trim().isEmpty == true) {
        _buyChainKey = _sellChainKey;
      }
      if (mounted) {
        setState(() {
          _rebuildAssets();
        });
      }
      if (_sellChainKey != previousSellChainKey) {
        unawaited(_loadCatalog(_sellChainKey));
      }
      if (_buyChainKey != previousBuyChainKey &&
          _buyChainKey != _sellChainKey) {
        unawaited(_loadCatalog(_buyChainKey));
      }
      if (_priceInputs != previousPriceInputs) _schedulePrice();
    } catch (error, stack) {
      AppLogger.error(
        'Swap network catalog load failed',
        error: error,
        stackTrace: stack,
      );
      if (mounted) setState(() => _routesUnavailable = true);
    }
  }

  Future<void> _loadCatalog(String chainKey) {
    if (!_isMainnet) {
      return Future.value();
    }
    final chain = _chains[chainKey] ?? _fallbackSwapChains[chainKey];
    final catalogChainId = chain?.catalogChainId.trim() ?? '';
    if (catalogChainId.isEmpty) {
      if (mounted) {
        setState(() {
          _catalogUnsupported = false;
          _catalogUnavailable = true;
          _rebuildAssets();
        });
      }
      return Future.value();
    }
    final requestedChainId = catalogChainId;
    final pending = _catalogLoads[requestedChainId];
    if (pending != null) return pending;
    late final Future<void> request;
    request = _requestCatalog(
      requestedChainId,
      isCurrent: () => identical(_catalogLoads[requestedChainId], request),
    );
    _catalogLoads[requestedChainId] = request;
    return request;
  }

  Future<void> _requestCatalog(
    String requestedChainId, {
    required bool Function() isCurrent,
  }) async {
    var localCatalog = const <SwapCatalogToken>[];
    Object? localError;
    try {
      localCatalog = await ref
          .read(zeroXSwapClientProvider)
          .catalogTokens(chainId: requestedChainId);
      if (!mounted) return;
      _applyCatalog(requestedChainId, localCatalog);
    } catch (error, stack) {
      localError = error;
      AppLogger.error(
        'Swap local token catalog load failed',
        error: error,
        stackTrace: stack,
        context: {'chainId': requestedChainId},
      );
    }

    var providerLoaded = false;
    try {
      final chain = _chains.values.cast<_SwapChain?>().firstWhere(
        (item) =>
            item != null &&
            _catalogChainEquivalent(item.catalogChainId, requestedChainId),
        orElse: () => null,
      );
      final crossChainId = chain?.crossChainId;
      if (crossChainId != null) {
        final providerCatalog = await ref
            .read(zeroXSwapClientProvider)
            .crossChainTokens(chainId: crossChainId);
        providerLoaded = true;
        if (mounted && providerCatalog.isNotEmpty) {
          _applyCatalog(
            requestedChainId,
            _mergeSwapCatalogs(localCatalog, providerCatalog),
          );
        }
      }
    } catch (error, stack) {
      AppLogger.error(
        'OKX cross-chain token catalog load failed',
        error: error,
        stackTrace: stack,
        context: {'chainId': requestedChainId},
      );
    } finally {
      if (localError != null && !providerLoaded) {
        if (mounted && _isSelectedCatalogChainId(requestedChainId)) {
          setState(() {
            _catalogUnsupported = false;
            _catalogUnavailable = true;
          });
        }
      }
      if (isCurrent()) {
        _catalogLoads.remove(requestedChainId);
      }
      if (mounted && _isSelectedCatalogChainId(requestedChainId)) {}
    }
  }

  void _applyCatalog(String requestedChainId, List<SwapCatalogToken> catalog) {
    _catalogs[requestedChainId] = catalog;
    final previousPriceInputs = _priceInputs;
    setState(() {
      _catalogUnsupported = false;
      _catalogUnavailable = catalog.isEmpty;
      _rebuildAssets();
    });
    if (_priceInputs != previousPriceInputs) _schedulePrice();
  }

  bool _isSelectedCatalogChainId(String chainId) =>
      _catalogChainEquivalent(chainId, _sellChain.catalogChainId) ||
      _catalogChainEquivalent(chainId, _buyChain.catalogChainId);

  Future<void> _loadBalances() async {
    final requestId = ++_balanceRequestId;
    try {
      final database = await ref.read(walletDatabaseProvider.future);
      final wallet = await walletSession.wallet;
      final network = _isMainnet
          ? WalletNetwork.mainnet
          : WalletNetwork.testnet;
      final cached = wallet == null
          ? null
          : await CacheRepository(database.database)
                .get('wallet_balance_summary:${wallet.id}:${network.name}');
      final records =
          cached is Map<Object?, Object?> && cached['balances'] is List
          ? (cached['balances'] as List)
                .whereType<Map<Object?, Object?>>()
                .map(
                  (item) => WalletAssetBalanceRecord.fromJson(
                    Map<String, Object?>.from(item),
                  ),
                )
                .toList(growable: false)
          : const <WalletAssetBalanceRecord>[];
      if (!mounted || requestId != _balanceRequestId) {
        return;
      }
      final previousPriceInputs = _priceInputs;
      setState(() {
        _balanceRecords = records;
        _rebuildAssets();
      });
      if (_priceInputs != previousPriceInputs) _schedulePrice();
    } catch (error, stack) {
      AppLogger.error(
        'Swap cached balance load failed',
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _rebuildAssets() {
    _sellAssets = _buildAssets(
      _sellChain,
      _balanceRecords,
      _catalogs[_sellChain.catalogChainId] ?? const [],
    );
    _buyAssets = _buildAssets(
      _buyChain,
      _balanceRecords,
      _catalogs[_buyChain.catalogChainId] ?? const [],
    );
    _sellAsset =
        _matchingAsset(_sellChain, _sellAsset, _sellAssets) ??
        _sellAssets.first;
    _buyAsset =
        _matchingAsset(_buyChain, _buyAsset, _buyAssets) ?? _buyAssets.first;
  }

  List<_SwapAsset> _buildAssets(
    _SwapChain chain,
    List<WalletAssetBalanceRecord> records,
    List<SwapCatalogToken> catalog,
  ) {
    final matching = records
        .where((record) => _recordMatchesChain(record, chain))
        .toList(growable: false);
    final walletAddress = matching
        .map((record) => record.address.trim())
        .firstWhere((address) => address.isNotEmpty, orElse: () => '');
    if (_isMainnet && catalog.isEmpty) {
      return _placeholderAssets(chain, walletAddress: walletAddress);
    }
    final merged = <String, _SwapAsset>{};
    final catalogKeysBySymbol = <String, List<String>>{};
    for (final token in catalog) {
      final rawTokenAddress = token.address.trim();
      final isWrappedSol =
          _isSolanaChain(chain) && rawTokenAddress == _solanaNativeMintAddress;
      final symbol = isWrappedSol ? 'WSOL' : token.symbol.trim().toUpperCase();
      final isNative =
          symbol == chain.nativeSymbol &&
          (token.nativeAsset ||
              rawTokenAddress.isEmpty ||
              _nativeAddressForChain(chain, rawTokenAddress));
      if (rawTokenAddress.isEmpty && !isNative) continue;
      final tokenAddress = isNative ? zeroXNativeTokenAddress : rawTokenAddress;
      if (chain.isEvm && !_validEvmAddress(tokenAddress)) {
        continue;
      }
      final key = tokenAddress.toLowerCase();
      catalogKeysBySymbol.putIfAbsent(symbol, () => <String>[]).add(key);
      merged[key] = _SwapAsset(
        symbol: symbol,
        name: isWrappedSol
            ? 'Wrapped SOL'
            : token.name.trim().isEmpty
            ? token.symbol
            : token.name.trim(),
        tokenAddress: tokenAddress,
        walletAddress: walletAddress,
        balance: '0',
        decimals: token.decimals >= 0 && token.decimals <= 36
            ? token.decimals
            : isNative
            ? chain.nativeDecimals
            : -1,
        icon: token.icon?.isNotEmpty == true
            ? token.icon
            : symbol == chain.nativeSymbol
            ? chain.icon
            : null,
      );
    }
    for (final record in matching) {
      final contract = record.contractAddress?.trim() ?? '';
      final isNative = record.assetType.trim().toUpperCase() == 'NATIVE';
      if (!isNative && contract.isEmpty) continue;
      final tokenAddress = isNative ? zeroXNativeTokenAddress : contract;
      if (tokenAddress.isEmpty || record.symbol.trim().isEmpty) continue;
      final isWrappedSol =
          _isSolanaChain(chain) && contract == _solanaNativeMintAddress;
      final symbol = isWrappedSol ? 'WSOL' : record.symbol.trim().toUpperCase();
      final catalogKeys = catalogKeysBySymbol[symbol] ?? const <String>[];
      final mergeKey = !_isSolanaChain(chain) && catalogKeys.length == 1
          ? catalogKeys.single
          : tokenAddress.toLowerCase();
      final existing = merged[mergeKey];
      merged[mergeKey] = _SwapAsset(
        symbol: symbol,
        name: isWrappedSol
            ? 'Wrapped SOL'
            : record.name?.trim().isNotEmpty == true
            ? record.name!.trim()
            : existing?.name ?? symbol,
        tokenAddress: existing?.tokenAddress ?? tokenAddress,
        walletAddress: record.address.trim().isEmpty
            ? walletAddress
            : record.address.trim(),
        balance: record.balance,
        decimals:
            existing?.decimals ??
            record.decimals ??
            (isNative ? chain.nativeDecimals : -1),
        icon: existing?.icon?.isNotEmpty == true
            ? existing!.icon
            : isNative
            ? chain.icon ?? record.icon
            : record.icon,
      );
    }
    if (!merged.values.any((asset) => _nativeAssetPriority(chain, asset) > 0)) {
      final native = _placeholderAssets(
        chain,
        walletAddress: walletAddress,
      ).first;
      merged[native.tokenAddress.toLowerCase()] = native;
    }
    if (merged.length < 2) {
      for (final placeholder in _placeholderAssets(
        chain,
        walletAddress: walletAddress,
      )) {
        merged.putIfAbsent(
          placeholder.tokenAddress.toLowerCase(),
          () => placeholder,
        );
        if (merged.length >= 2) break;
      }
    }
    final assets = merged.values.toList(growable: true);
    assets.sort((left, right) {
      final leftPriority = _nativeAssetPriority(chain, left);
      final rightPriority = _nativeAssetPriority(chain, right);
      return rightPriority.compareTo(leftPriority);
    });
    return assets;
  }

  void _changeChain({required bool selling, required String chainKey}) {
    if ((selling ? _sellChainKey : _buyChainKey) == chainKey) return;
    _priceDebounce?.cancel();
    _priceRequestId++;
    setState(() {
      if (selling) {
        _sellChainKey = chainKey;
      } else {
        _buyChainKey = chainKey;
      }
      _balanceRequestId++;
      _buyAmount = null;
      _quoteDetails = null;
      _priceError = null;
      _loadingPrice = false;
      _pairUnavailable = !_chainPairAvailable;
      if (!_chainPairAvailable) {
        _priceError = _unsupportedPairError;
      }
      _catalogUnavailable = false;
      _catalogUnsupported = false;
      _rebuildAssets();
      if (selling) {
        _sellAsset = _sellAssets.first;
      } else {
        _buyAsset = _buyAssets.first;
      }
    });
    unawaited(_loadCatalog(chainKey));
    if (_hasPositiveAmount) _schedulePrice();
  }

  void _swapDirection() {
    if (!_hasPositiveBalance(_buyAsset)) return;
    setState(() {
      final previousSellChainKey = _sellChainKey;
      final previousSell = _sellAsset;
      final previousSellAssets = _sellAssets;
      _sellChainKey = _buyChainKey;
      _buyChainKey = previousSellChainKey;
      _sellAsset = _buyAsset;
      _buyAsset = previousSell;
      _sellAssets = _buyAssets;
      _buyAssets = previousSellAssets;
      _buyAmount = null;
      _quoteDetails = null;
      _priceError = null;
      _pairUnavailable = false;
      if (!_chainPairAvailable) {
        _pairUnavailable = true;
        _priceError = _unsupportedPairError;
      }
      _sellAmountController.clear();
    });
  }

  void _schedulePrice() {
    _maximumError = false;
    _maximumSellAmount = null;
    _priceDebounce?.cancel();
    final requestId = ++_priceRequestId;
    setState(() {
      _buyAmount = null;
      _quoteDetails = null;
      _priceError = null;
      _loadingPrice = false;
      _pairUnavailable = false;
    });
    if (!_isMainnet) return;
    final enteredAmount = _sellAmountController.text.trim();
    if (!_hasPositiveDecimalAmount(enteredAmount)) return;
    final sellQuoteToken = _quoteTokenForChain(
      _sellChain,
      _sellAsset.tokenAddress,
    );
    final buyQuoteToken = _quoteTokenForChain(
      _buyChain,
      _buyAsset.tokenAddress,
    );
    final sameQuoteToken = _isSolanaSingleChain
        ? sellQuoteToken == buyQuoteToken
        : sellQuoteToken.toLowerCase() == buyQuoteToken.toLowerCase();
    if (sameQuoteToken && !_isCrossChain) {
      setState(
        () => _priceError = walletText(
          context,
          zh: '请选择不同的兑换币种。',
          en: 'Choose a different token to swap.',
          zhTw: '請選擇不同的兌換幣種。',
        ),
      );
      return;
    }
    if (!_chainPairAvailable) {
      setState(() {
        _pairUnavailable = true;
        _priceError = _unsupportedPairError;
      });
      return;
    }
    if (_sellAsset.decimals < 0 || _buyAsset.decimals < 0) {
      _priceDebounce = Timer(
        const Duration(milliseconds: 450),
        () => _resolveSelectedDecimals(requestId),
      );
      return;
    }
    final rawAmount = swapAmountToBaseUnits(enteredAmount, _sellAsset.decimals);
    if (rawAmount == null || BigInt.parse(rawAmount) == BigInt.zero) return;
    if (_isSolanaSingleChain) {
      if (!_validSwapAddress(_sellChain, _sellAsset.walletAddress)) return;
      if (!_validSwapAddress(_buyChain, _destinationAddress)) return;
    } else if (_isCrossChain) {
      if (!_validSwapAddress(_sellChain, _sellAsset.walletAddress)) return;
      if (!_validSwapAddress(_buyChain, _destinationAddress)) return;
    }
    _priceDebounce = Timer(
      const Duration(milliseconds: 450),
      () => _requestPrice(requestId, rawAmount),
    );
  }

  Future<void> _resolveSelectedDecimals(int requestId) async {
    if (!mounted || requestId != _priceRequestId) return;
    setState(() => _loadingPrice = true);
    try {
      final sellDecimals = _sellAsset.decimals >= 0
          ? _sellAsset.decimals
          : await _resolveAssetDecimals(_sellChain, _sellAsset);
      final buyDecimals = _buyAsset.decimals >= 0
          ? _buyAsset.decimals
          : await _resolveAssetDecimals(_buyChain, _buyAsset);
      if (!mounted || requestId != _priceRequestId) return;
      setState(() {
        _sellAsset = _assetWithDecimals(_sellAsset, sellDecimals);
        _buyAsset = _assetWithDecimals(_buyAsset, buyDecimals);
        _sellAssets = _assetsWithDecimals(_sellAssets, _sellAsset);
        _buyAssets = _assetsWithDecimals(_buyAssets, _buyAsset);
        _loadingPrice = false;
      });
      _schedulePrice();
    } catch (error) {
      if (!mounted || requestId != _priceRequestId) return;
      setState(() {
        _loadingPrice = false;
        _priceError = walletText(
          context,
          zh: '无法从公链 RPC 获取代币精度，请检查网络配置后重试。',
          en: 'Unable to read token decimals from chain RPC. Check the network configuration and retry.',
          zhTw: '無法從公鏈 RPC 取得代幣精度，請檢查網路設定後重試。',
        );
      });
      AppLogger.error('Swap token decimals resolution failed', error: error);
    }
  }

  Future<int> _resolveAssetDecimals(_SwapChain chain, _SwapAsset asset) {
    if (_isNativeSwapAsset(chain, asset)) {
      if (chain.nativeDecimals >= 0 && chain.nativeDecimals <= 36) {
        return Future.value(chain.nativeDecimals);
      }
      return Future.error(
        const FormatException(
          'Native coin decimals are missing in network catalog.',
        ),
      );
    }
    return _decimalsResolver.resolve(
      chainType: chain.rpcType,
      rpcUrl: chain.rpcUrl,
      tokenAddress: asset.tokenAddress,
      ownerAddress: _validTronAddress(asset.walletAddress)
          ? asset.walletAddress
          : _destinationAddress,
    );
  }

  List<_SwapAsset> _assetsWithDecimals(
    List<_SwapAsset> assets,
    _SwapAsset updated,
  ) => assets
      .map(
        (asset) =>
            asset.tokenAddress.toLowerCase() ==
                updated.tokenAddress.toLowerCase()
            ? updated
            : asset,
      )
      .toList(growable: false);

  String _quoteTokenForChain(_SwapChain chain, String tokenAddress) =>
      !_isCrossChain && _isSolanaChain(chain)
      ? _solanaQuoteTokenAddress(tokenAddress)
      : _providerQuoteTokenForChain(chain, tokenAddress);

  Future<void> _requestPrice(
    int requestId,
    String rawAmount, {
    Map<String, Object?>? maximumPrice,
  }) async {
    if (!mounted || requestId != _priceRequestId) return;
    setState(() => _loadingPrice = true);
    try {
      final originChainId = _sellChain.crossChainId;
      final destinationChainId = _buyChain.crossChainId;
      final originZeroXChainId = _sellChain.zeroXChainId;
      final solanaSingleChain = _isSolanaSingleChain;
      final tronSingleChain = _isTronSingleChain;
      if (originChainId == null || destinationChainId == null) {
        throw ZeroXSwapException(_unsupportedPairError);
      }
      final client = ref.read(zeroXSwapClientProvider);
      final price =
          maximumPrice ??
          (solanaSingleChain
              ? await client.solanaPrice(
                  sellToken: _solanaQuoteTokenAddress(_sellAsset.tokenAddress),
                  buyToken: _solanaQuoteTokenAddress(_buyAsset.tokenAddress),
                  sellAmount: rawAmount,
                  taker: _sellAsset.walletAddress,
                )
              : tronSingleChain
              ? await client.price(
                  chainId: 195,
                  sellToken: _quoteTokenForChain(
                    _sellChain,
                    _sellAsset.tokenAddress,
                  ),
                  buyToken: _quoteTokenForChain(
                    _buyChain,
                    _buyAsset.tokenAddress,
                  ),
                  sellAmount: rawAmount,
                  taker: _sellAsset.walletAddress,
                )
              : _isCrossChain
              ? await client.crossChainPrice(
                  originChainId: originChainId,
                  destinationChainId: destinationChainId,
                  sellToken: _quoteTokenForChain(
                    _sellChain,
                    _sellAsset.tokenAddress,
                  ),
                  buyToken: _quoteTokenForChain(
                    _buyChain,
                    _buyAsset.tokenAddress,
                  ),
                  sellAmount: rawAmount,
                  originAddress: _sellAsset.walletAddress,
                  destinationAddress: _destinationAddress,
                )
              : await client.price(
                  chainId: originZeroXChainId ?? int.parse(originChainId),
                  sellToken: _quoteTokenForChain(
                    _sellChain,
                    _sellAsset.tokenAddress,
                  ),
                  buyToken: _quoteTokenForChain(
                    _buyChain,
                    _buyAsset.tokenAddress,
                  ),
                  sellAmount: rawAmount,
                  taker: _sellAsset.walletAddress,
                ));
      if (!mounted || requestId != _priceRequestId) return;
      if (price['liquidityAvailable'] == false) {
        _pairUnavailable = true;
        final unavailableReason = price['unavailableReason']?.toString();
        if (unavailableReason == 'invalidInput' ||
            unavailableReason == 'unsupportedTokenOrPair') {
          throw ZeroXSwapException(
            walletText(
              context,
              zh: '报价服务当前暂不支持该目标代币或交易对。',
              en: 'The quote provider does not currently support this token or pair.',
              zhTw: '報價服務目前暫不支援該目標代幣或交易對。',
            ),
          );
        }
        throw ZeroXSwapException(
          walletText(
            context,
            zh: '当前交易对暂时没有可用报价。',
            en: 'No liquidity is available for this pair.',
            zhTw: '目前交易對暫時沒有可用報價。',
          ),
        );
      }
      if (_isCrossChain &&
          (price['quotes'] is! List || (price['quotes'] as List).isEmpty)) {
        _pairUnavailable = true;
        throw ZeroXSwapException(
          walletText(
            context,
            zh: '当前交易对暂时没有可用跨链路线。',
            en: 'No cross-chain route is available for this pair.',
            zhTw: '目前交易對暫時沒有可用跨鏈路線。',
          ),
        );
      }
      final quote = _isCrossChain ? _bestCrossChainQuote(price) : price;
      final buyAmount = quote['buyAmount']?.toString();
      if (buyAmount == null || BigInt.tryParse(buyAmount) == null) {
        throw const ZeroXSwapException(
          'The quote provider did not return a buy amount.',
        );
      }
      final sanityError = _quoteValueSanityError(
        context,
        quotes: ref.read(marketQuotesProvider),
        sellAmount: rawAmount,
        sellDecimals: _sellAsset.decimals,
        sellSymbol: _sellAsset.symbol,
        buyAmount: buyAmount,
        buyDecimals: _buyAsset.decimals,
        buySymbol: _buyAsset.symbol,
        crossChain: _isCrossChain,
      );
      if (sanityError != null) {
        throw ZeroXSwapException(sanityError);
      }
      setState(() {
        _buyAmount = swapAmountFromBaseUnits(buyAmount, _buyAsset.decimals);
        _quoteDetails = _quoteDetailsFromPrice(
          quote,
          sellAmount: rawAmount,
          buyAmount: buyAmount,
          sellDecimals: _sellAsset.decimals,
          buyDecimals: _buyAsset.decimals,
          sellSymbol: _sellAsset.symbol,
          nativeSymbol: _sellChain.nativeSymbol,
          crossChain: _isCrossChain,
        );
        _loadingPrice = false;
        _pairUnavailable = false;
      });
    } catch (error) {
      if (!mounted || requestId != _priceRequestId) return;
      setState(() {
        _loadingPrice = false;
        _priceError = error is ZeroXSwapException
            ? error.message
            : error.toString();
      });
    }
  }

  Future<void> _selectAsset({required bool selling}) async {
    if (!_assetPickerOpen.add(selling)) return;
    try {
      final chainKey = selling ? _sellChainKey : _buyChainKey;
      final chain = selling ? _sellChain : _buyChain;
      final needsCatalog =
          _isMainnet && !_catalogs.containsKey(chain.catalogChainId);
      final catalogFuture = needsCatalog ? _loadCatalog(chainKey) : null;
      if (needsCatalog) {
        await catalogFuture;
        if (!mounted || chainKey != (selling ? _sellChainKey : _buyChainKey)) {
          return;
        }
      }
      var searchQuery = '';
      final assets = selling ? _sellAssets : _buyAssets;
      final selectableAssets = selling
          ? assets.where(_hasPositiveBalance).toList(growable: false)
          : assets;
      final selected = await showModalBottomSheet<_SwapAsset>(
        context: context,
        isScrollControlled: true,
        showDragHandle: false,
        backgroundColor: Colors.transparent,
        builder: (context) => SwapThemeScope(
          sheet: true,
          child: StatefulBuilder(
            builder: (context, updateSearch) {
              final filteredAssets = selectableAssets
                  .where(
                    (asset) => asset.symbol.toLowerCase().contains(searchQuery),
                  )
                  .toList(growable: false);
              return Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SizedBox(
                      height: constraints.maxHeight * 0.7,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                walletText(
                                  context,
                                  zh: '选择代币',
                                  en: 'Select token',
                                  zhTw: '選擇代幣',
                                ),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: recoveryColor(context, 0xFFF5F5F5),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                            child: TextField(
                              key: const Key('swap-token-search'),
                              onChanged: (value) => updateSearch(
                                () => searchQuery = value.trim().toLowerCase(),
                              ),
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search),
                                hintText: walletText(
                                  context,
                                  zh: '搜索代币符号',
                                  en: 'Search token symbol',
                                  zhTw: '搜尋代幣符號',
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: filteredAssets.isEmpty
                                ? Center(
                                    child: Text(
                                      walletText(
                                        context,
                                        zh: searchQuery.isEmpty && selling
                                            ? '暂无可用于兑换的代币，请先转入资产'
                                            : '未找到匹配的代币',
                                        en: searchQuery.isEmpty && selling
                                            ? 'No tokens with a balance available to swap'
                                            : 'No matching tokens found',
                                        zhTw: searchQuery.isEmpty && selling
                                            ? '暫無可用於兌換的代幣，請先轉入資產'
                                            : '找不到符合的代幣',
                                      ),
                                      key: const Key('swap-token-no-results'),
                                      style: TextStyle(
                                        color: recoveryColor(
                                          context,
                                          0xFFA4A4A4,
                                        ),
                                      ),
                                    ),
                                  )
                                : ListView.builder(
                                    itemCount: filteredAssets.length,
                                    itemBuilder: (context, index) {
                                      final asset = filteredAssets[index];
                                      return ListTile(
                                        leading: WalletTokenIcon(
                                          primaryUrl: asset.icon,
                                          primarySymbol: asset.symbol,
                                          size: 38,
                                        ),
                                        title: Text(
                                          asset.symbol,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle: Text(
                                          asset.name,
                                          style: recoveryLight(context)
                                              ? const TextStyle(
                                                  color: Color(0xFF525252),
                                                )
                                              : null,
                                        ),
                                        trailing: Text(
                                          _displayBalance(asset.balance),
                                        ),
                                        onTap: asset.tokenAddress.isEmpty
                                            ? null
                                            : () =>
                                                  Navigator.of(context)
                                                      .pop(asset),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      if (selected == null || !mounted) return;
      _priceRequestId++;
      _priceDebounce?.cancel();
      setState(() {
        if (selling) {
          _sellAsset = selected;
        } else {
          _buyAsset = selected;
        }
        _buyAmount = null;
        _quoteDetails = null;
        _priceError = null;
        _pairUnavailable = false;
      });
      if (_hasPositiveAmount) {
        _schedulePrice();
      }
    } finally {
      _assetPickerOpen.remove(selling);
    }
  }

  Future<void> _useMaximum() async {
    if (!_originExecutionSupported) return;
    final sellToken = _quoteTokenForChain(_sellChain, _sellAsset.tokenAddress);
    final buyToken = _quoteTokenForChain(_buyChain, _buyAsset.tokenAddress);
    final sameToken = _isSolanaSingleChain
        ? sellToken == buyToken
        : sellToken.toLowerCase() == buyToken.toLowerCase();
    if (!_isCrossChain && sameToken) {
      _priceDebounce?.cancel();
      _priceRequestId++;
      setState(() {
        _maximumSellAmount = null;
        _buyAmount = null;
        _quoteDetails = null;
        _loadingPrice = false;
        _priceError = walletText(
          context,
          zh: '请选择不同的兑换币种。',
          en: 'Choose a different token to swap.',
          zhTw: '請選擇不同的兌換幣種。',
        );
      });
      return;
    }
    _maximumSellAmount = null;
    _maximumError = false;
    final balance = _editableBalance(_sellAsset.balance, _sellAsset.decimals);
    if (balance == '0') return;
    if (_isNativeSwapAsset(_sellChain, _sellAsset)) {
      _priceDebounce?.cancel();
      final generation = ++_priceRequestId;
      final maximumProvider =
          _quoteDetails?.providerName.toLowerCase() ?? 'auto';
      final limit = swapAmountToBaseUnits(balance, _sellAsset.decimals);
      if (limit == null) return;
      setState(() {
        _loadingPrice = true;
        _priceError = null;
        _buyAmount = null;
        _quoteDetails = null;
      });
      try {
        final sizing = await ref
            .read(zeroXSwapClientProvider)
            .maximumNativeSwap(
              originChainId: _sellChain.crossChainId!,
              destinationChainId: _buyChain.crossChainId!,
              sellToken: _quoteTokenForChain(
                _sellChain,
                _sellAsset.tokenAddress,
              ),
              buyToken: _quoteTokenForChain(_buyChain, _buyAsset.tokenAddress),
              sellAmount: limit,
              originAddress: _sellAsset.walletAddress,
              destinationAddress: _destinationAddress,
              provider: maximumProvider,
            );
        if (!mounted || generation != _priceRequestId) return;
        final amount = BigInt.tryParse(sizing['sellAmount']?.toString() ?? '');
        if (amount == null ||
            amount <= BigInt.zero ||
            amount >= BigInt.parse(limit)) {
          throw const ZeroXSwapException('Invalid spendable MAX amount.');
        }
        _sellAmountController.text = swapAmountFromBaseUnits(
          amount.toString(),
          _sellAsset.decimals,
        );
        _sellAmountController.selection = TextSelection.collapsed(
          offset: _sellAmountController.text.length,
        );
        final price = sizing['price'];
        if (price is! Map) {
          throw const ZeroXSwapException(
            'MAX response omitted its final quote.',
          );
        }
        final maximumPrice = price.map(
          (key, value) => MapEntry(key.toString(), value as Object?),
        );
        // Reuse the exact provider quote sized by the server. A fresh auto
        // preview must not silently select another provider after sizing MAX.
        await _requestPrice(
          generation,
          amount.toString(),
          maximumPrice: maximumPrice,
        );
        if (mounted && generation == _priceRequestId) {
          _maximumSellAmount = amount.toString();
          _maximumBalanceLimit = limit;
        }
      } catch (error, stack) {
        if (!mounted || generation != _priceRequestId) return;
        AppLogger.error(
          'Swap MAX sizing failed',
          error: error,
          stackTrace: stack,
        );
        setState(() {
          _loadingPrice = false;
          _maximumError = true;
          _priceError = walletText(
            context,
            zh: '无法计算扣除网络费后的最大兑换额，请检查余额后重试。',
            en: 'Unable to calculate MAX after network fees. Check your balance and retry.',
            zhTw: '無法計算扣除網路費後的最大兌換額，請檢查餘額後重試。',
          );
        });
      }
      return;
    }
    _sellAmountController.text = balance;
    _sellAmountController.selection = TextSelection.collapsed(
      offset: balance.length,
    );
    _schedulePrice();
  }

  Future<void> _selectChain({required bool selling}) async {
    var searchQuery = '';
    final selected = await showModalBottomSheet<_SwapChain>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (context) => SwapThemeScope(
        sheet: true,
        child: StatefulBuilder(
          builder: (context, updateSearch) {
            final chainOptions =
                _chains.values
                    .where(
                      (option) =>
                          option.name.toLowerCase().contains(searchQuery) ||
                          option.nativeSymbol.toLowerCase().contains(
                            searchQuery,
                          ),
                    )
                    .toList()
                  ..sort(_compareSwapChains);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) => SizedBox(
                    height: constraints.maxHeight * 0.7,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              walletText(
                                context,
                                zh: '选择网络',
                                en: 'Select network',
                                zhTw: '選擇網路',
                              ),
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: recoveryColor(context, 0xFFF5F5F5),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                          child: TextField(
                            key: const Key('swap-network-search'),
                            onChanged: (value) => updateSearch(
                              () => searchQuery = value.trim().toLowerCase(),
                            ),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: walletText(
                                context,
                                zh: '搜索网络名称或代币符号',
                                en: 'Search network or token symbol',
                                zhTw: '搜尋網路名稱或代幣符號',
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: chainOptions.isEmpty
                              ? Center(
                                  child: Text(
                                    walletText(
                                      context,
                                      zh: '未找到匹配的网络',
                                      en: 'No matching networks found',
                                      zhTw: '找不到符合的網路',
                                    ),
                                    key: const Key('swap-network-no-results'),
                                    style: TextStyle(
                                      color: recoveryColor(context, 0xFFA4A4A4),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: chainOptions.length,
                                  itemBuilder: (context, index) {
                                    final option = chainOptions[index];
                                    return ListTile(
                                      key: Key(
                                        'swap-network-option-${option.key}',
                                      ),
                                      leading: WalletTokenIcon(
                                        primaryUrl: option.icon,
                                        primarySymbol: option.nativeSymbol,
                                        size: 38,
                                      ),
                                      title: Text(
                                        option.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Text(
                                        option.nativeSymbol,
                                        style: recoveryLight(context)
                                            ? const TextStyle(
                                                color: Color(0xFF525252),
                                              )
                                            : null,
                                      ),
                                      onTap: () =>
                                          Navigator.of(context).pop(option),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    if (selected == null || !mounted) return;
    _changeChain(selling: selling, chainKey: selected.key);
  }

  @override
  void dispose() {
    _priceDebounce?.cancel();
    _sellAmountController.dispose();
    _decimalsResolver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SwapThemeScope(child: Builder(builder: (context) => _buildPage(context)));

  Widget _buildPage(BuildContext context) => ColoredBox(
    color: recoveryColor(context, 0xFF0B0B0B),
    child: SafeArea(
      bottom: false,
      child: Container(
        color: recoveryColor(context, 0xFF0B0B0B),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: _buildHeader(context)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              sliver: SliverList.list(
                children: [
                  if (!_isMainnet) _buildTestnetNotice(context),
                  if (_isMainnet && _catalogUnsupported)
                    _buildCatalogUnsupportedNotice(context),
                  if (_isMainnet && _catalogUnavailable && !_catalogUnsupported)
                    _buildCatalogUnavailableNotice(context),
                  if (_isMainnet && _routesUnavailable)
                    _buildRoutesUnavailableNotice(context),
                  _SwapAssetCard(
                    key: const Key('swap-sell-card'),
                    label: walletText(context, zh: '从', en: 'From', zhTw: '從'),
                    chain: _sellChain,
                    chainSelectorKey: const Key('swap-sell-chain-selector'),
                    assetSelectorKey: const Key('swap-sell-asset-selector'),
                    onChainTap: () => _selectChain(selling: true),
                    asset: _sellAsset,
                    amountController: _sellAmountController,
                    onAmountChanged: (_) => _schedulePrice(),
                    onAssetTap: () => _selectAsset(selling: true),
                    onMaximumTap: _useMaximum,
                    inputUsdValue: _sellAmountUsd,
                  ),
                  _SwapDirectionButton(
                    enabled: _hasPositiveBalance(_buyAsset),
                    onPressed: _swapDirection,
                  ),
                  _SwapAssetCard(
                    key: const Key('swap-buy-card'),
                    label: walletText(context, zh: '到', en: 'To', zhTw: '到'),
                    chain: _buyChain,
                    chainSelectorKey: const Key('swap-buy-chain-selector'),
                    assetSelectorKey: const Key('swap-buy-asset-selector'),
                    onChainTap: () => _selectChain(selling: false),
                    asset: _buyAsset,
                    quotedAmount: _buyAmount == null
                        ? null
                        : '≈ ${formatSwapQuoteAmount(_buyAmount!)}',
                    onAssetTap: () => _selectAsset(selling: false),
                  ),
                  if (_loadingPrice || _priceError != null)
                    _buildQuoteStatus(context),
                  AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: _quoteDetails != null
                        ? _buildQuoteDetails(context, _quoteDetails!)
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 28),
                  _buildSwapAction(context),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildSwapAction(BuildContext context) {
    final enabled =
        ((_isCrossChain || _quoteDetails != null) &&
            _priceError == null &&
            _buyAmount != null &&
            _isMainnet &&
            _hasPositiveAmount &&
            _hasEnoughBalance &&
            _originExecutionSupported) ||
        (_priceError != null &&
            !_pairUnavailable &&
            _isMainnet &&
            _hasPositiveAmount &&
            _hasEnoughBalance);
    return WalletBottomAction(
      key: const Key('swap-submit-button'),
      label: _swapActionLabel(),
      loading: _loadingPrice,
      monochrome: true,
      light: recoveryLight(context),
      onPressed: enabled
          ? ((_priceError != null && !_pairUnavailable)
                ? (_maximumError ? _useMaximum : _schedulePrice)
                : _openSwapConfirm)
          : null,
    );
  }

  void _resetSubmittedSwap() {
    if (!mounted) return;
    _priceDebounce?.cancel();
    // Invalidate in-flight quotes so they cannot restore the submitted amounts.
    _priceRequestId++;
    setState(() {
      _sellAmountController.clear();
      _buyAmount = null;
      _quoteDetails = null;
      _priceError = null;
      _loadingPrice = false;
      _pairUnavailable = false;
    });
  }

  void _openSwapConfirm() {
    if (_loadingPrice || _priceError != null) return;
    final rawAmount = swapAmountToBaseUnits(
      _sellAmountController.text,
      _sellAsset.decimals,
    );
    final originCrossChainId = _sellChain.crossChainId;
    final destinationChainId = _buyChain.crossChainId;
    final providerChainId =
        _sellChain.zeroXChainId ??
        (_isTronChain(_sellChain)
            ? 195
            : _isSolanaChain(_sellChain)
            ? 501
            : int.tryParse(originCrossChainId ?? ''));
    if (rawAmount == null ||
        _buyAmount == null ||
        originCrossChainId == null ||
        destinationChainId == null ||
        providerChainId == null) {
      return;
    }
    if (!_originExecutionSupported) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SwapThemeScope(
          preserveDarkTheme: true,
          child: CrossChainSwapConfirmScreen(
            originChainId: _sellChain.zeroXChainId,
            providerChainId: providerChainId,
            provider: _quoteDetails?.providerName.toLowerCase() ?? '0x',
            originCrossChainId: originCrossChainId,
            destinationChainId: destinationChainId,
            originChainName: _sellChain.name,
            destinationChainName: _buyChain.name,
            originNativeSymbol: _sellChain.nativeSymbol,
            sellToken: _quoteTokenForChain(_sellChain, _sellAsset.tokenAddress),
            buyToken: _quoteTokenForChain(_buyChain, _buyAsset.tokenAddress),
            sellIsNative: _isNativeSwapAsset(_sellChain, _sellAsset),
            buyIsNative: _isNativeSwapAsset(_buyChain, _buyAsset),
            sellSymbol: _sellAsset.symbol,
            buySymbol: _buyAsset.symbol,
            sellIconUrl: _sellAsset.icon,
            buyIconUrl: _buyAsset.icon,
            sellDecimals: _sellAsset.decimals,
            buyDecimals: _buyAsset.decimals,
            sellAmount: rawAmount,
            nativeMaximumBalanceLimit:
                _isNativeSwapAsset(_sellChain, _sellAsset) &&
                    _maximumSellAmount == rawAmount
                ? _maximumBalanceLimit
                : null,
            sellAmountDisplay: _sellAmountController.text.trim(),
            previewBuyAmountDisplay: _buyAmount!,
            originAddress: _sellAsset.walletAddress,
            destinationAddress: _destinationAddress,
            sourceBalance: double.tryParse(_sellAsset.balance) ?? 0,
            onSwapSubmitted: _resetSubmittedSwap,
          ),
        ),
      ),
    );
  }

  String _swapActionLabel() {
    if (!_isMainnet) {
      return walletText(
        context,
        zh: '测试网暂不支持兑换',
        en: 'Swap unavailable on testnet',
        zhTw: '測試網暫不支援兌換',
      );
    }
    if (!_hasPositiveAmount) {
      return walletText(
        context,
        zh: '输入兑换金额',
        en: 'Enter an amount',
        zhTw: '輸入兌換金額',
      );
    }
    if (!_hasEnoughBalance) {
      return walletText(
        context,
        zh: '余额不足',
        en: 'Insufficient balance',
        zhTw: '餘額不足',
      );
    }
    if (_loadingPrice) {
      return walletText(
        context,
        zh: '正在获取报价',
        en: 'Fetching price',
        zhTw: '正在取得報價',
      );
    }
    if (_priceError != null) {
      return walletText(
        context,
        zh: _unsupportedSingleChainSwap
            ? '当前网络暂不支持单链兑换'
            : _unsupportedCrossChainPair
            ? '当前网络方向暂不支持跨链兑换'
            : _pairUnavailable
            ? '当前币对不可兑换'
            : '重新获取报价',
        en: _unsupportedSingleChainSwap
            ? 'Single-chain swap is not available on this network'
            : _unsupportedCrossChainPair
            ? 'Cross-chain swap is not available for this network pair'
            : _pairUnavailable
            ? 'Pair unavailable'
            : 'Retry price',
        zhTw: _unsupportedSingleChainSwap
            ? '目前網路暫不支援單鏈兌換'
            : _unsupportedCrossChainPair
            ? '目前網路方向暫不支援跨鏈兌換'
            : _pairUnavailable
            ? '目前幣對不可兌換'
            : '重新取得報價',
      );
    }
    if (_buyAmount == null) {
      return walletText(
        context,
        zh: '等待报价',
        en: 'Waiting for price',
        zhTw: '等待報價',
      );
    }
    if (!_originExecutionSupported) {
      return walletText(
        context,
        zh: _isCrossChain
            ? '当前版本暂不支持从 ${_sellChain.name} 发起跨链兑换'
            : '当前版本暂不支持 ${_sellChain.name} 本链兑换交易',
        en: _isCrossChain
            ? 'Cross-chain execution from ${_sellChain.name} is not supported yet'
            : '${_sellChain.name} swap execution is not supported yet',
        zhTw: _isCrossChain
            ? '目前版本暫不支援從 ${_sellChain.name} 發起跨鏈兌換'
            : '目前版本暫不支援 ${_sellChain.name} 本鏈兌換交易',
      );
    }
    return _isCrossChain
        ? walletText(
            context,
            zh: '继续跨链兑换',
            en: 'Continue cross-chain swap',
            zhTw: '繼續跨鏈兌換',
          )
        : walletText(context, zh: '继续兑换', en: 'Continue swap', zhTw: '繼續兌換');
  }

  Widget _buildHeader(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 20, 16, 4),
    child: Row(
      children: [
        if (widget.onBack != null)
          IconButton(
            key: const Key('swap-back-button'),
            tooltip: walletText(context, zh: '返回', en: 'Back', zhTw: '返回'),
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back),
            color: recoveryColor(context, 0xFFF5F5F5),
          ),
        Expanded(
          child: Text(
            walletText(context, zh: '兑换', en: 'Swap', zhTw: '兌換'),
            style: TextStyle(
              color: recoveryColor(context, 0xFFF5F5F5),
              fontSize: 24,
              height: 1.25,
              fontWeight: FontWeight.w600,
              letterSpacing: -.5,
            ),
          ),
        ),
        IconButton(
          key: const Key('swap-refresh-button'),
          tooltip: walletText(
            context,
            zh: '刷新资产',
            en: 'Refresh assets',
            zhTw: '重新整理資產',
          ),
          onPressed: _refreshingAssets ? null : _refreshAssets,
          style: IconButton.styleFrom(
            backgroundColor: recoveryLight(context)
                ? const Color(0xFFF0F0F0)
                : const Color(0xFF1A1A1A),
            foregroundColor: recoveryColor(context, 0xFFF5F5F5),
            disabledForegroundColor: recoveryColor(context, 0xFFA4A4A4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: recoveryColor(context, 0xFF292929)),
            ),
          ),
          icon: _refreshingAssets
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh, size: 21),
        ),
      ],
    ),
  );

  Widget _buildTestnetNotice(BuildContext context) => Container(
    key: const Key('swap-testnet-notice'),
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          color: recoveryColor(context, 0xFFA4A4A4),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            walletText(
              context,
              zh: '当前为测试网。0x 不支持 Sepolia 测试网报价，切换到主网后可使用 Ethereum 和 BNB Chain 兑换。',
              en: 'Testnet is active. 0x does not support Sepolia quotes. Switch to mainnet to swap on Ethereum or BNB Chain.',
              zhTw: '目前為測試網。0x 不支援 Sepolia 測試網報價，切換到主網後可使用 Ethereum 和 BNB Chain 兌換。',
            ),
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildCatalogUnavailableNotice(BuildContext context) => Container(
    key: const Key('swap-catalog-unavailable'),
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.error_outline_rounded,
          color: recoveryColor(context, 0xFFA4A4A4),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            walletText(
              context,
              zh:
                  (_catalogs[_sellChain.catalogChainId]?.isNotEmpty == true ||
                      _catalogs[_buyChain.catalogChainId]?.isNotEmpty == true)
                  ? '币种目录刷新失败，仍显示上次成功加载的币种，请点击右上角重试。'
                  : '币种目录加载失败或当前网络没有已启用币种，请检查服务端并点击右上角刷新。',
              en:
                  (_catalogs[_sellChain.catalogChainId]?.isNotEmpty == true ||
                      _catalogs[_buyChain.catalogChainId]?.isNotEmpty == true)
                  ? 'Token catalog refresh failed. Previously loaded tokens are still shown. Tap refresh to retry.'
                  : 'The token catalog failed to load or has no enabled assets. Check the server and refresh.',
              zhTw:
                  (_catalogs[_sellChain.catalogChainId]?.isNotEmpty == true ||
                      _catalogs[_buyChain.catalogChainId]?.isNotEmpty == true)
                  ? '幣種目錄重新整理失敗，仍顯示上次成功載入的幣種，請點擊右上角重試。'
                  : '幣種目錄載入失敗或目前網路沒有已啟用幣種，請檢查服務端並重新整理。',
            ),
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildCatalogUnsupportedNotice(BuildContext context) => Container(
    key: const Key('swap-catalog-unsupported'),
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.info_outline_rounded,
          color: recoveryColor(context, 0xFFA4A4A4),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            walletText(
              context,
              zh: '当前选择的网络暂不支持 0x 兑换，请选择其他网络。',
              en: '0x swap is not supported on the selected network. Choose another network.',
              zhTw: '目前選擇的網路暫不支援 0x 兌換，請選擇其他網路。',
            ),
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildRoutesUnavailableNotice(BuildContext context) => Container(
    key: const Key('swap-routes-unavailable'),
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      children: [
        Icon(Icons.route_outlined, color: recoveryColor(context, 0xFFA4A4A4)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            walletText(
              context,
              zh: '跨链路线列表暂时加载失败。网络仍可选择，实际报价时会再次验证路线。',
              en: 'Cross-chain routes could not be loaded. Route availability will be checked again when quoting.',
              zhTw: '跨鏈路線清單暫時載入失敗，實際報價時會再次驗證路線。',
            ),
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildQuoteStatus(BuildContext context) => Container(
    key: const Key('swap-quote-status'),
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      children: [
        if (_loadingPrice)
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(
            _priceError == null
                ? Icons.check_circle_outline_rounded
                : Icons.error_outline_rounded,
            color: _priceError == null
                ? recoveryColor(context, 0xFFA4A4A4)
                : recoveryColor(context, 0xFFF5F5F5),
            size: 20,
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _loadingPrice
                ? walletText(
                    context,
                    zh: '正在获取报价…',
                    en: 'Fetching price…',
                    zhTw: '正在取得報價…',
                  )
                : _unsupportedSingleChainSwap
                ? walletText(
                    context,
                    zh: '当前暂未接入 ${_sellChain.name} 单链兑换报价。',
                    en: 'Single-chain swap pricing on ${_sellChain.name} is not integrated yet.',
                    zhTw: '目前暫未接入 ${_sellChain.name} 單鏈兌換報價。',
                  )
                : _unsupportedCrossChainPair
                ? walletText(
                    context,
                    zh: '暂未找到从 ${_sellChain.name} 到 ${_buyChain.name} 的跨链路线。',
                    en: 'No cross-chain route is currently available from ${_sellChain.name} to ${_buyChain.name}.',
                    zhTw: '暫未找到從 ${_sellChain.name} 到 ${_buyChain.name} 的跨鏈路線。',
                  )
                : _priceError != null
                ? _priceError!
                : _pairUnavailable
                ? walletText(
                    context,
                    zh: '报价服务当前没有为该币对提供可用流动性。',
                    en: 'No liquidity is currently available for this pair.',
                    zhTw: '報價服務目前沒有為該幣對提供可用流動性。',
                  )
                : walletText(
                    context,
                    zh: '0x 聚合报价，仅供预览；签名前将重新获取正式报价。',
                    en: '0x indicative price. A firm quote will be fetched before signing.',
                    zhTw: '0x 聚合報價，僅供預覽；簽名前將重新取得正式報價。',
                  ),
            style: TextStyle(
              color: _priceError == null
                  ? recoveryColor(context, 0xFFA4A4A4)
                  : recoveryColor(context, 0xFFF5F5F5),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildQuoteDetails(
    BuildContext context,
    _SwapQuoteDetails details,
  ) => Container(
    key: const Key('swap-quote-details'),
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.hub_outlined,
              size: 18,
              color: recoveryColor(context, 0xFFA4A4A4),
            ),
            const SizedBox(width: 7),
            Text(
              walletText(
                context,
                zh: '${details.providerName} 聚合报价',
                en: '${details.providerName} aggregated quote',
                zhTw: '${details.providerName} 聚合報價',
              ),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: recoveryColor(context, 0xFFF5F5F5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _QuoteDetailRow(
          label: walletText(context, zh: '参考汇率', en: 'Rate', zhTw: '參考匯率'),
          value: '1 ${_sellAsset.symbol} ≈ ${details.rate} ${_buyAsset.symbol}',
        ),
        if (details.sources.isNotEmpty) ...[
          const SizedBox(height: 8),
          _QuoteDetailRow(
            label: walletText(
              context,
              zh: '流动性来源',
              en: 'Liquidity',
              zhTw: '流動性來源',
            ),
            value: details.sources.join(' · '),
          ),
        ],
        if (details.providerFee != null) ...[
          const SizedBox(height: 8),
          _QuoteDetailRow(
            label: walletText(
              context,
              zh: '0x 费用',
              en: '0x fee',
              zhTw: '0x 費用',
            ),
            value: details.providerFee!,
          ),
        ],
        if (details.networkFee != null) ...[
          const SizedBox(height: 8),
          _QuoteDetailRow(
            label: walletText(
              context,
              zh: '源链网络费',
              en: 'Origin network fee',
              zhTw: '來源鏈網路費',
            ),
            value: details.networkFee!,
          ),
        ],
        if (details.estimatedTimeSeconds != null) ...[
          const SizedBox(height: 8),
          _QuoteDetailRow(
            label: walletText(
              context,
              zh: '预计到账',
              en: 'Estimated arrival',
              zhTw: '預計到帳',
            ),
            value: '${details.estimatedTimeSeconds} s',
          ),
        ],
        if (details.buyTaxBps != null || details.sellTaxBps != null) ...[
          const SizedBox(height: 8),
          _QuoteDetailRow(
            label: walletText(
              context,
              zh: '代币税费',
              en: 'Token taxes',
              zhTw: '代幣稅費',
            ),
            value: _tokenTaxText(details),
            valueColor: recoveryColor(context, 0xFFF5F5F5),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          walletText(
            context,
            zh: '仅供预览；签名前会重新获取正式报价，网络费以签名页为准。',
            en: 'Preview only. A firm quote and network fee are refreshed before signing.',
            zhTw: '僅供預覽；簽名前會重新取得正式報價，網路費以簽名頁為準。',
          ),
          style: TextStyle(
            color: recoveryColor(context, 0xFFA4A4A4),
            fontSize: 12,
          ),
        ),
      ],
    ),
  );

  String _tokenTaxText(_SwapQuoteDetails details) {
    String percent(int bps) => '${(bps / 100).toStringAsFixed(2)}%';
    final taxes = <String>[];
    if (details.sellTaxBps != null) {
      taxes.add(
        '${walletText(context, zh: '卖出', en: 'Sell', zhTw: '賣出')} ${percent(details.sellTaxBps!)}',
      );
    }
    if (details.buyTaxBps != null) {
      taxes.add(
        '${walletText(context, zh: '买入', en: 'Buy', zhTw: '買入')} ${percent(details.buyTaxBps!)}',
      );
    }
    return taxes.join(' · ');
  }
}

class _QuoteDetailRow extends StatelessWidget {
  const _QuoteDetailRow({
    required this.label,
    required this.value,
    this.valueColor = const Color(0xFFF5F5F5),
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: recoveryColor(context, 0xFFA4A4A4),
          fontSize: 13,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: TextStyle(
            color: recoveryLight(context) ? Colors.black : valueColor,
            fontSize: 13,
          ),
        ),
      ),
    ],
  );
}

class _SwapDirectionButton extends StatelessWidget {
  const _SwapDirectionButton({required this.enabled, required this.onPressed});
  final bool enabled;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Center(
    child: Transform.translate(
      offset: const Offset(0, -1),
      child: Material(
        color: recoveryColor(context, 0xFF181818),
        shape: CircleBorder(
          side: BorderSide(color: recoveryColor(context, 0xFF0B0B0B), width: 5),
        ),
        child: IconButton(
          key: const Key('swap-direction-button'),
          tooltip: walletText(
            context,
            zh: '切换兑换方向',
            en: 'Switch swap direction',
            zhTw: '切換兌換方向',
          ),
          onPressed: enabled ? onPressed : null,
          icon: const Icon(Icons.swap_vert_rounded),
          color: enabled
              ? recoveryColor(context, 0xFFF5F5F5)
              : recoveryColor(context, 0xFF626262),
        ),
      ),
    ),
  );
}

class _SwapAssetCard extends StatelessWidget {
  const _SwapAssetCard({
    required this.label,
    required this.chain,
    required this.chainSelectorKey,
    required this.assetSelectorKey,
    required this.onChainTap,
    required this.asset,
    required this.onAssetTap,
    this.amountController,
    this.quotedAmount,
    this.onAmountChanged,
    this.onMaximumTap,
    this.inputUsdValue,
    super.key,
  });

  final String label;
  final _SwapChain chain;
  final Key chainSelectorKey;
  final Key assetSelectorKey;
  final VoidCallback onChainTap;
  final _SwapAsset asset;
  final VoidCallback onAssetTap;
  final TextEditingController? amountController;
  final String? quotedAmount;
  final ValueChanged<String>? onAmountChanged;
  final VoidCallback? onMaximumTap;
  final String? inputUsdValue;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 7),
            Tooltip(
              message: walletText(
                context,
                zh: '选择网络',
                en: 'Select network',
                zhTw: '選擇網路',
              ),
              child: InkWell(
                key: chainSelectorKey,
                onTap: onChainTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      WalletTokenIcon(
                        primaryUrl: chain.icon,
                        primarySymbol: chain.nativeSymbol,
                        size: 17,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        chain.name,
                        style: TextStyle(
                          color: recoveryColor(context, 0xFFA4A4A4),
                          fontSize: 13,
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: recoveryColor(context, 0xFFA4A4A4),
                        size: 17,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            Icon(
              Icons.account_balance_wallet_outlined,
              color: recoveryColor(context, 0xFF626262),
              size: 16,
            ),
            const SizedBox(width: 5),
            Text(
              _displayBalance(asset.balance),
              style: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontSize: 13,
              ),
            ),
            if (onMaximumTap != null) ...[
              const SizedBox(width: 8),
              InkWell(
                onTap: onMaximumTap,
                child: Text(
                  walletText(context, zh: '最大', en: 'Max', zhTw: '最大'),
                  style: TextStyle(
                    color: recoveryColor(context, 0xFFF5F5F5),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            InkWell(
              key: assetSelectorKey,
              onTap: onAssetTap,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    WalletTokenIcon(
                      primaryUrl: asset.icon,
                      primarySymbol: asset.symbol,
                      size: 36,
                    ),
                    const SizedBox(width: 9),
                    Text(
                      asset.symbol,
                      style: TextStyle(
                        color: recoveryColor(context, 0xFFF5F5F5),
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: recoveryColor(context, 0xFF626262),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: amountController == null
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        quotedAmount ?? '0.0',
                        key: const Key('swap-buy-amount'),
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: quotedAmount == null
                              ? recoveryLight(context)
                                    ? const Color(0xFF525252)
                                    : const Color(0xFFCBD5E1)
                              : recoveryColor(context, 0xFFF5F5F5),
                          fontSize: swapAmountFontSize(quotedAmount ?? '0.0'),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : ValueListenableBuilder<TextEditingValue>(
                      valueListenable: amountController!,
                      builder: (context, value, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          TextField(
                            key: const Key('swap-sell-amount'),
                            controller: amountController,
                            onChanged: onAmountChanged,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d{0,32}(?:\.\d{0,18})?'),
                              ),
                            ],
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: recoveryColor(context, 0xFFF5F5F5),
                              fontSize: swapAmountFontSize(value.text),
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: InputDecoration(
                              hintText: '0.0',
                              hintStyle: TextStyle(
                                color: recoveryColor(context, 0xFF626262),
                              ),
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                          ),
                          if (inputUsdValue != null)
                            Text(
                              inputUsdValue!,
                              key: const Key('swap-sell-usd-value'),
                              style: TextStyle(
                                color: recoveryColor(context, 0xFFA4A4A4),
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SwapAsset {
  const _SwapAsset({
    required this.symbol,
    required this.name,
    required this.tokenAddress,
    required this.walletAddress,
    required this.balance,
    required this.decimals,
    this.icon,
  });

  final String symbol;
  final String name;
  final String tokenAddress;
  final String walletAddress;
  final String balance;
  final int decimals;
  final String? icon;
}

class _SwapQuoteDetails {
  const _SwapQuoteDetails({
    required this.providerName,
    required this.rate,
    required this.sources,
    this.providerFee,
    this.networkFee,
    this.estimatedTimeSeconds,
    this.sellTaxBps,
    this.buyTaxBps,
  });

  final String providerName;
  final String rate;
  final List<String> sources;
  final String? providerFee;
  final String? networkFee;
  final int? estimatedTimeSeconds;
  final int? sellTaxBps;
  final int? buyTaxBps;
}

_SwapQuoteDetails _quoteDetailsFromPrice(
  Map<String, Object?> price, {
  required String sellAmount,
  required String buyAmount,
  required int sellDecimals,
  required int buyDecimals,
  required String sellSymbol,
  required String nativeSymbol,
  required bool crossChain,
}) {
  final route = price['route'];
  final sources = <String>[];
  if (route is Map) {
    final fills = route['fills'];
    if (fills is List) {
      for (final fill in fills) {
        if (fill is! Map) continue;
        final source = fill['source']?.toString().trim() ?? '';
        if (source.isNotEmpty && !sources.contains(source)) {
          sources.add(source);
        }
      }
    }
  }
  final steps = price['steps'];
  if (steps is List) {
    for (final step in steps) {
      if (step is! Map) continue;
      final source =
          (step['provider'] ?? step['type'])?.toString().trim() ?? '';
      if (source.isNotEmpty && !sources.contains(source)) sources.add(source);
    }
  }
  final routePlan = price['route_plan'];
  if (routePlan is List) {
    for (final step in routePlan) {
      if (step is! Map) continue;
      final source = step['dex_label']?.toString().trim() ?? '';
      if (source.isNotEmpty && !sources.contains(source)) sources.add(source);
    }
  }
  final providerSources = price['sources'];
  if (providerSources is List) {
    for (final sourceValue in providerSources) {
      final source = sourceValue.toString().trim();
      if (source.isNotEmpty && !sources.contains(source)) sources.add(source);
    }
  }
  final providerName = switch (price['provider']
      ?.toString()
      .trim()
      .toLowerCase()) {
    'okx' => 'OKX',
    _ => '0x',
  };
  final metadata = price['tokenMetadata'];
  final sellMetadata = metadata is Map && metadata['sellToken'] is Map
      ? metadata['sellToken'] as Map
      : null;
  final buyMetadata = metadata is Map && metadata['buyToken'] is Map
      ? metadata['buyToken'] as Map
      : null;
  String? providerFee;
  final fees = price['fees'];
  if (fees is Map && fees['zeroExFee'] is Map) {
    final amount = (fees['zeroExFee'] as Map)['amount']?.toString();
    if (amount != null && BigInt.tryParse(amount) != null) {
      providerFee =
          '${formatSwapQuoteAmount(swapAmountFromBaseUnits(amount, sellDecimals))} $sellSymbol';
    }
  }
  String? networkFee;
  final gasCosts = price['gasCosts'];
  if (gasCosts is Map) {
    final amount = gasCosts['totalNetworkFee']?.toString();
    if (amount != null && BigInt.tryParse(amount) != null) {
      networkFee =
          '${formatSwapQuoteAmount(swapAmountFromBaseUnits(amount, 18))} $nativeSymbol';
    }
  }
  return _SwapQuoteDetails(
    providerName: providerName,
    rate: swapQuoteRate(
      sellAmount: sellAmount,
      sellDecimals: sellDecimals,
      buyAmount: buyAmount,
      buyDecimals: buyDecimals,
    ),
    sources: sources,
    providerFee: providerFee,
    networkFee: networkFee,
    estimatedTimeSeconds: crossChain
        ? int.tryParse(price['estimatedTimeSeconds']?.toString() ?? '')
        : null,
    sellTaxBps: _positiveBps(sellMetadata?['sellTaxBps']),
    buyTaxBps: _positiveBps(buyMetadata?['buyTaxBps']),
  );
}

Map<String, Object?> _bestCrossChainQuote(Map<String, Object?> response) {
  final quotes = response['quotes'];
  if (quotes is! List || quotes.isEmpty || quotes.first is! Map) {
    throw const ZeroXSwapException('No cross-chain route is available.');
  }
  return Map<String, Object?>.from(quotes.first as Map);
}

int? _positiveBps(Object? value) {
  final parsed = int.tryParse(value?.toString() ?? '');
  return parsed != null && parsed > 0 ? parsed : null;
}

String? _quoteValueSanityError(
  BuildContext context, {
  required Map<String, Object?> quotes,
  required String sellAmount,
  required int sellDecimals,
  required String sellSymbol,
  required String buyAmount,
  required int buyDecimals,
  required String buySymbol,
  required bool crossChain,
}) {
  final sellPrice = walletUsdPrice(
    quotes: quotes,
    symbol: sellSymbol,
    fallback: 0,
  );
  final buyPrice = walletUsdPrice(
    quotes: quotes,
    symbol: buySymbol,
    fallback: 0,
  );
  if (sellPrice <= 0 || buyPrice <= 0) return null;
  final sellUnits = double.tryParse(
    swapAmountFromBaseUnits(sellAmount, sellDecimals),
  );
  final buyUnits = double.tryParse(
    swapAmountFromBaseUnits(buyAmount, buyDecimals),
  );
  if (sellUnits == null ||
      buyUnits == null ||
      !sellUnits.isFinite ||
      !buyUnits.isFinite ||
      sellUnits <= 0 ||
      buyUnits <= 0) {
    return null;
  }
  final sellUsd = sellUnits * sellPrice;
  final buyUsd = buyUnits * buyPrice;
  if (!sellUsd.isFinite || !buyUsd.isFinite || sellUsd <= 0 || buyUsd <= 0) {
    return null;
  }
  final ratio = buyUsd / sellUsd;
  final minimumRatio = crossChain
      ? _minimumCrossChainQuoteUsdRatio
      : _minimumSameChainQuoteUsdRatio;
  if (ratio < minimumRatio) {
    return walletText(
      context,
      zh: '净到账价值明显低于市场价，可能是小额跨链费用过高或报价异常，请提高金额或稍后重试。',
      en: 'The net output is far below market value. The route may have high small-amount cross-chain fees or an abnormal quote.',
      zhTw: '淨到帳價值明顯低於市場價，可能是小額跨鏈費用過高或報價異常，請提高金額或稍後重試。',
    );
  }
  if (ratio > _maximumQuoteUsdRatio) {
    return walletText(
      context,
      zh: '到账价值明显高于市场价，报价异常，请稍后重试。',
      en: 'The output is far above market value. The quote looks abnormal. Try again later.',
      zhTw: '到帳價值明顯高於市場價，報價異常，請稍後重試。',
    );
  }
  return null;
}

class _SwapChain {
  const _SwapChain({
    required this.key,
    required this.catalogChainId,
    required this.isEvm,
    required this.name,
    required this.nativeSymbol,
    required this.crossChainId,
    required this.rpcType,
    required this.rpcUrl,
    required this.nativeDecimals,
    this.zeroXChainId,
    this.providerExecutable = false,
    this.icon,
  });

  final String key;
  final String catalogChainId;
  final bool isEvm;
  final String name;
  final String nativeSymbol;
  final String? crossChainId;
  final String rpcType;
  final String rpcUrl;
  final int nativeDecimals;
  final int? zeroXChainId;
  final bool providerExecutable;
  final String? icon;
}

_SwapChain _chainWithProviderCapability(
  _SwapChain chain,
  ZeroXCrossChainNetwork? provider,
) => _SwapChain(
  key: chain.key,
  catalogChainId: chain.catalogChainId,
  isEvm: chain.isEvm,
  name: chain.name,
  nativeSymbol: chain.nativeSymbol,
  crossChainId: provider?.chainId ?? chain.crossChainId,
  zeroXChainId: chain.zeroXChainId,
  providerExecutable: provider?.executable ?? chain.providerExecutable,
  rpcType: chain.rpcType,
  rpcUrl: chain.rpcUrl,
  nativeDecimals: chain.nativeDecimals,
  icon: chain.icon,
);

String _providerChainKey(String value) => value
    .trim()
    .toUpperCase()
    .replaceAll(RegExp(r'[^A-Z0-9]'), '')
    .replaceAll('CHAIN', '')
    .replaceAll('NETWORK', '');

const _ethereumSwapChainKey = 'eip155:1';
const _bnbSwapChainKey = 'eip155:56';
const _unsupportedChainPairError = 'UNSUPPORTED_CHAIN_PAIR';
const _unsupportedSingleChainSwapError = 'UNSUPPORTED_SINGLE_CHAIN_SWAP';
const _solanaCrossChainNativeAddress =
    'So11111111111111111111111111111111111111111';
const _solanaNativeMintAddress = 'So11111111111111111111111111111111111111112';

// Keep the commonly used networks ahead of other supported chains. Networks
// without a swap chain ID follow all networks that can request a quote.
const _swapNetworkOrder = <String>[
  'eip155:1', // Ethereum
  'eip155:56', // BNB Chain
  'native:solana',
  'native:tron',
  'native:sui',
  'native:ton',
  'native:aptos',
  'eip155:42161', // Arbitrum
  'eip155:10', // Optimism
  'eip155:8453', // Base
  'eip155:43114', // Avalanche
  'eip155:137', // Polygon
  'eip155:324', // zkSync Era
  'eip155:59144', // Linea
  'eip155:534352', // Scroll
  'eip155:5000', // Mantle
  'eip155:81457', // Blast
  'eip155:1101', // Polygon zkEVM
  'eip155:1088', // Metis
  'eip155:169', // Manta Pacific
];

int _compareSwapChains(_SwapChain left, _SwapChain right) {
  final leftPriority = _swapNetworkOrder.indexOf(left.key.toLowerCase());
  final rightPriority = _swapNetworkOrder.indexOf(right.key.toLowerCase());
  if (leftPriority != rightPriority) {
    if (leftPriority < 0) return 1;
    if (rightPriority < 0) return -1;
    return leftPriority.compareTo(rightPriority);
  }
  if (leftPriority < 0) {
    final leftSupported = left.crossChainId != null;
    final rightSupported = right.crossChainId != null;
    if (leftSupported != rightSupported) return leftSupported ? -1 : 1;
  }
  return left.name.toLowerCase().compareTo(right.name.toLowerCase());
}

const _fallbackSwapChains = <String, _SwapChain>{
  _ethereumSwapChainKey: _SwapChain(
    key: _ethereumSwapChainKey,
    catalogChainId: 'ethereum',
    isEvm: true,
    name: 'Ethereum',
    nativeSymbol: 'ETH',
    crossChainId: '1',
    zeroXChainId: 1,
    providerExecutable: true,
    rpcType: 'EVM',
    rpcUrl: '',
    nativeDecimals: -1,
  ),
  _bnbSwapChainKey: _SwapChain(
    key: _bnbSwapChainKey,
    catalogChainId: 'BSC',
    isEvm: true,
    name: 'BNB Chain',
    nativeSymbol: 'BNB',
    crossChainId: '56',
    zeroXChainId: 56,
    providerExecutable: true,
    rpcType: 'EVM',
    rpcUrl: '',
    nativeDecimals: -1,
  ),
};

List<_SwapChain> _swapChainsFromNetworkCatalog(
  List<Map<String, dynamic>> catalog,
) {
  final chains = <String, _SwapChain>{};
  for (final item in catalog) {
    final code = item['code']?.toString().trim() ?? '';
    final rawChainId = item['chainId']?.toString().trim() ?? '';
    final isEvmNetwork =
        code.toUpperCase() == 'EVM' ||
        item['isEvm'] == true ||
        item['isEvm']?.toString().toLowerCase() == 'true';
    final visible =
        item['visible'] == null ||
        item['visible'] == true ||
        item['visible']?.toString().toLowerCase() == 'true';
    if (!visible) continue;
    final catalogChainId = _catalogChainIdForNetwork(
      code: code,
      rawChainId: rawChainId,
      isEvmNetwork: isEvmNetwork,
    );
    if (catalogChainId.isEmpty) continue;
    final zeroXChainId = _zeroXChainIdForNetwork(
      code: code,
      rawChainId: rawChainId,
      isEvmNetwork: isEvmNetwork,
    );
    final key = zeroXChainId == 1
        ? _ethereumSwapChainKey
        : zeroXChainId == 56
        ? _bnbSwapChainKey
        : isEvmNetwork && zeroXChainId != null
        ? 'eip155:$zeroXChainId'
        : 'native:${catalogChainId.toLowerCase()}';
    final name = item['name']?.toString().trim() ?? '';
    final nativeSymbol =
        item['coinSymbol']?.toString().trim().toUpperCase() ?? '';
    if (name.isEmpty || nativeSymbol.isEmpty) continue;
    final icon = item['icon']?.toString().trim() ?? '';
    chains.putIfAbsent(
      key,
      () => _SwapChain(
        key: key,
        catalogChainId: catalogChainId,
        isEvm: isEvmNetwork,
        name: name,
        nativeSymbol: nativeSymbol,
        crossChainId: _zeroXCrossChainIdForNetwork(
          code: code,
          rawChainId: rawChainId,
          isEvmNetwork: isEvmNetwork,
          zeroXChainId: zeroXChainId,
        ),
        zeroXChainId: zeroXChainId,
        rpcType: code.toUpperCase(),
        rpcUrl: item['rpcUrl']?.toString().trim() ?? '',
        nativeDecimals:
            int.tryParse(
              (item['coinDecimal'] ?? item['decimals'])?.toString() ?? '',
            ) ??
            -1,
        icon: icon.isEmpty ? null : icon,
      ),
    );
  }
  return chains.values.toList(growable: false);
}

String _firstSwapChainKey(List<_SwapChain> chains) {
  for (final chain in chains) {
    if (_fallbackSwapChains.containsKey(chain.key)) return chain.key;
  }
  return chains.first.key;
}

List<_SwapAsset> _placeholderAssets(
  _SwapChain chain, {
  String walletAddress = '',
}) {
  final resolvedChain = chain;
  return [
    _SwapAsset(
      symbol: resolvedChain.nativeSymbol,
      name: resolvedChain.name,
      tokenAddress: zeroXNativeTokenAddress,
      walletAddress: walletAddress,
      balance: '0',
      decimals: resolvedChain.nativeDecimals,
      icon: resolvedChain.icon,
    ),
    const _SwapAsset(
      symbol: '--',
      name: 'Select token',
      tokenAddress: '',
      walletAddress: '',
      balance: '0',
      decimals: -1,
    ),
  ];
}

List<SwapCatalogToken> _mergeSwapCatalogs(
  List<SwapCatalogToken> local,
  List<SwapCatalogToken> provider,
) {
  final merged = <String, SwapCatalogToken>{};
  for (final token in [...local, ...provider]) {
    final address = token.nativeAsset
        ? zeroXNativeTokenAddress.toLowerCase()
        : token.address.trim().toLowerCase();
    if (address.isEmpty) continue;
    merged.putIfAbsent(address, () => token);
  }
  return merged.values.toList(growable: false);
}

_SwapAsset? _matchingAsset(
  _SwapChain chain,
  _SwapAsset target,
  List<_SwapAsset> assets,
) {
  if (_nativeAssetPriority(chain, target) > 0) {
    for (final asset in assets) {
      if (_nativeAssetPriority(chain, asset) > 0) return asset;
    }
    return null;
  }
  for (final asset in assets) {
    if (asset.tokenAddress.toLowerCase() == target.tokenAddress.toLowerCase()) {
      return asset;
    }
  }
  final targetSymbol = target.symbol.trim().toUpperCase();
  final symbolMatches = assets
      .where((asset) => asset.symbol.trim().toUpperCase() == targetSymbol)
      .toList(growable: false);
  if (symbolMatches.length == 1) return symbolMatches.single;
  return null;
}

bool _sameSwapChain(_SwapChain left, _SwapChain right) {
  if (left.key == right.key) return true;
  final leftZeroXChainId = left.zeroXChainId;
  final rightZeroXChainId = right.zeroXChainId;
  if (leftZeroXChainId != null && rightZeroXChainId != null) {
    return leftZeroXChainId == rightZeroXChainId;
  }
  return _catalogChainEquivalent(left.catalogChainId, right.catalogChainId);
}

bool _isNativeSwapAsset(_SwapChain chain, _SwapAsset asset) {
  if (asset.tokenAddress.toLowerCase() ==
      zeroXNativeTokenAddress.toLowerCase()) {
    return true;
  }
  return (chain.rpcType.toUpperCase() == 'TRON' &&
          asset.tokenAddress == _tronNativeTokenAddress) ||
      (_isSolanaChain(chain) &&
          asset.tokenAddress == _solanaCrossChainNativeAddress);
}

bool _nativeAddressForChain(_SwapChain chain, String address) =>
    address.toLowerCase() == zeroXNativeTokenAddress.toLowerCase() ||
    (_isTronChain(chain) && address == _tronNativeTokenAddress) ||
    (_isSolanaChain(chain) && address == _solanaCrossChainNativeAddress) ||
    (_catalogChainEquivalent(chain.catalogChainId, 'SUI') &&
        address.toLowerCase() == '0x2::sui::sui');

int _nativeAssetPriority(_SwapChain chain, _SwapAsset asset) {
  if (asset.symbol.toUpperCase() != chain.nativeSymbol.toUpperCase()) return 0;
  if (_isNativeSwapAsset(chain, asset) ||
      (_isSolanaChain(chain) &&
          asset.tokenAddress == _solanaCrossChainNativeAddress) ||
      (_catalogChainEquivalent(chain.catalogChainId, 'SUI') &&
          asset.tokenAddress.toLowerCase() == '0x2::sui::sui')) {
    return 2;
  }
  return _isSolanaChain(chain) ? 0 : 1;
}

bool _isSolanaChain(_SwapChain chain) =>
    _catalogChainEquivalent(chain.catalogChainId, 'SOLANA');

bool _isTronChain(_SwapChain chain) =>
    _catalogChainEquivalent(chain.catalogChainId, 'TRON');

String _solanaQuoteTokenAddress(String tokenAddress) =>
    tokenAddress.toLowerCase() == zeroXNativeTokenAddress.toLowerCase()
    ? _solanaCrossChainNativeAddress
    : tokenAddress;

String _tronQuoteTokenAddress(String tokenAddress) =>
    tokenAddress.toLowerCase() == zeroXNativeTokenAddress.toLowerCase()
    ? _tronNativeTokenAddress
    : tokenAddress;

String _providerQuoteTokenForChain(_SwapChain chain, String tokenAddress) =>
    _isSolanaChain(chain)
    ? (tokenAddress.toLowerCase() == zeroXNativeTokenAddress.toLowerCase()
          ? _solanaCrossChainNativeAddress
          : tokenAddress)
    : _isTronChain(chain)
    ? _tronQuoteTokenAddress(tokenAddress)
    : tokenAddress;

bool _validSwapAddress(_SwapChain chain, String address) {
  if (_isSolanaChain(chain)) return _validSolanaAddress(address);
  if (_isTronChain(chain)) return _validTronAddress(address);
  final code = chain.rpcType.toUpperCase();
  if (code == 'SUI' || code == 'APTOS' || code == 'APT') {
    return RegExp(r'^0x[0-9a-fA-F]{1,64}$').hasMatch(address.trim());
  }
  if (code == 'NEAR') {
    return RegExp(r'^(?:[a-z0-9_-]+\.)*[a-z0-9_-]+$')
            .hasMatch(address.trim()) ||
        RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(address.trim());
  }
  if (code == 'TON') {
    return RegExp(r'^(?:-?\d+:[0-9a-fA-F]{64}|[A-Za-z0-9_-]{48})$')
        .hasMatch(address.trim());
  }
  return _validEvmAddress(address);
}

bool _recordMatchesChain(WalletAssetBalanceRecord record, _SwapChain chain) {
  final chainId = _recordChainId(record);
  if (chain.zeroXChainId != null && chainId == chain.zeroXChainId) return true;
  return _catalogChainEquivalent(record.chainCode, chain.catalogChainId) ||
      _catalogChainEquivalent(record.chainId ?? '', chain.catalogChainId);
}

int? _recordChainId(WalletAssetBalanceRecord record) {
  final explicit = int.tryParse(record.chainId?.trim() ?? '');
  if (explicit != null && explicit > 0) return explicit;
  final chain = record.chainCode.trim().toUpperCase();
  if (chain == '1' ||
      chain == 'ETH' ||
      chain == 'ETHEREUM' ||
      chain == 'EVM:1') {
    return 1;
  }
  if (chain == '56' || chain == 'BSC' || chain == 'BNB' || chain == 'EVM:56') {
    return 56;
  }
  return null;
}

String _catalogChainIdForNetwork({
  required String code,
  required String rawChainId,
  required bool isEvmNetwork,
}) {
  if (isEvmNetwork && int.tryParse(rawChainId) != null) {
    return switch (int.parse(rawChainId)) {
      1 => 'ethereum',
      56 => 'BSC',
      _ => rawChainId,
    };
  }
  final mapped = _nativeCatalogChainId(code);
  if (mapped != null) return mapped;
  if (code.trim().isNotEmpty) return code.trim();
  return rawChainId.trim();
}

int? _zeroXChainIdForNetwork({
  required String code,
  required String rawChainId,
  required bool isEvmNetwork,
}) {
  final native = switch (code.trim().toUpperCase()) {
    'ETH' || 'ETHEREUM' => 1,
    'BNB' || 'BSC' || 'BNB CHAIN' || 'BINANCE SMART CHAIN' => 56,
    _ => null,
  };
  if (native != null) return native;
  if (!isEvmNetwork) return null;
  final chainId = int.tryParse(rawChainId);
  return chainId != null && chainId > 0 ? chainId : null;
}

String? _zeroXCrossChainIdForNetwork({
  required String code,
  required String rawChainId,
  required bool isEvmNetwork,
  required int? zeroXChainId,
}) {
  if (zeroXChainId != null) return zeroXChainId.toString();
  final normalized = code.trim().toUpperCase();
  if (normalized == 'TRON' || normalized == 'TRX') return '999999999993';
  if (normalized == 'SOLANA' || normalized == 'SOL') return '999999999991';
  // OKX token catalogs use their chain indexes for non-EVM networks.
  if (normalized == 'SUI') return '784';
  if (normalized == 'TON') return '607';
  if (normalized == 'NEAR') return '397';
  if (isEvmNetwork && rawChainId.trim().isNotEmpty) return rawChainId.trim();
  return null;
}

String? _nativeCatalogChainId(String code) {
  switch (code.trim().toUpperCase()) {
    case 'ETH':
    case 'ETHEREUM':
      return 'ethereum';
    case 'BNB':
    case 'BSC':
    case 'BNB CHAIN':
    case 'BINANCE SMART CHAIN':
      return 'BSC';
    case 'BTC':
    case 'BITCOIN':
      return 'bitcoin';
    case 'SOL':
    case 'SOLANA':
      return 'SOLANA';
    case 'FB':
    case 'FRACTALBITCOIN':
    case 'FRACTAL_BITCOIN':
      return 'fractalBitcoin';
    case 'XLM':
    case 'STELLAR':
      return 'STELLAR';
  }
  return null;
}

bool _catalogChainEquivalent(String left, String right) =>
    _canonicalCatalogChainId(left) == _canonicalCatalogChainId(right);

String _canonicalCatalogChainId(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  final mapped = _nativeCatalogChainId(trimmed);
  return (mapped ?? trimmed).toLowerCase();
}

bool _validEvmAddress(String value) =>
    RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(value.trim());

bool _validSolanaAddress(String value) =>
    RegExp(r'^[1-9A-HJ-NP-Za-km-z]{32,44}$').hasMatch(value.trim());

bool _validTronAddress(String value) =>
    RegExp(r'^T[1-9A-HJ-NP-Za-km-z]{33}$').hasMatch(value.trim());

String _displayBalance(String value, {int trimTo = 8}) {
  final normalized = _normalizedDecimal(value);
  if (normalized == null) return '0';
  final parts = normalized.split('.');
  if (parts.length == 1 || trimTo <= 0) return parts.first;
  final fraction = parts[1]
      .substring(0, parts[1].length.clamp(0, trimTo))
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? parts.first : '${parts.first}.$fraction';
}

bool _hasPositiveBalance(_SwapAsset asset) {
  final normalized = _normalizedDecimal(asset.balance);
  return normalized != null && RegExp(r'[1-9]').hasMatch(normalized);
}

String _editableBalance(String value, int decimals) {
  final normalized = _normalizedDecimal(value);
  if (normalized == null) return '0';
  final parts = normalized.split('.');
  if (parts.length == 1 || decimals <= 0) return parts.first;
  final fraction = parts[1]
      .substring(0, parts[1].length.clamp(0, decimals))
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? parts.first : '${parts.first}.$fraction';
}

String? _normalizedDecimal(String value) {
  final trimmed = value.trim();
  if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(trimmed)) return null;
  final parts = trimmed.split('.');
  final whole = parts.first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (parts.length == 1) return whole;
  final fraction = parts[1].replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? whole : '$whole.$fraction';
}
