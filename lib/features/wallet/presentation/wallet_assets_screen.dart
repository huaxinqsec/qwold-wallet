import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/models/wallet_chain_codes.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/repositories/wallet_generated_address_repository.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/core/network/wallet_balance_client.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/earn/presentation/earn_position_screen.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:qwold/features/wallet/application/wallet_balance_refresh_controller.dart';
import 'package:qwold/features/wallet/data/asset_selection_repository.dart';
import 'package:qwold/features/wallet/data/native_management_catalog.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/domain/market_quote.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:qwold/features/wallet/domain/post_transfer_refresh.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/token_management_screen.dart';
import 'package:qwold/features/wallet/presentation/transaction_history_screen.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/constants/wallet_refresh.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class WalletAssetsScreen extends StatelessWidget {
  const WalletAssetsScreen({
    this.skipInitialRefresh = false,
    this.forceNetworkRefresh = false,
    super.key,
  });
  final bool skipInitialRefresh;
  final bool forceNetworkRefresh;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: _WalletAssetsScreenContent(
      skipInitialRefresh: skipInitialRefresh,
      forceNetworkRefresh: forceNetworkRefresh,
    ),
  );
}

class _WalletAssetsScreenContent extends ConsumerStatefulWidget {
  const _WalletAssetsScreenContent({
    this.skipInitialRefresh = false,
    this.forceNetworkRefresh = false,
  });

  final bool skipInitialRefresh;
  final bool forceNetworkRefresh;
  @override
  ConsumerState<_WalletAssetsScreenContent> createState() =>
      _WalletAssetsScreenState();
}

bool isWalletBalanceConnectivityError(Object error) =>
    error is SocketException || error is TimeoutException;

class _WalletAssetsScreenState
    extends WalletBoundState<_WalletAssetsScreenContent> {
  bool _visible = true;
  bool _initialRefreshStarted = false;
  Future<void>? _pullRefreshInFlight;
  double? _totalUsd;
  List<WalletAssetBalanceRecord> _serverBalances = const [];
  List<Map<String, dynamic>> _networkCatalog = const [];
  late final WalletNetwork _network = ref.read(appConfigProvider).isMainnet
      ? WalletNetwork.mainnet
      : WalletNetwork.testnet;
  late Future<List<_AssetData>> _assets = _loadAssets();
  String? _walletId;
  Future<List<_AssetData>>? _lastSortedAssetsFuture;
  String? _lastSortBalances;
  Map<String, int> _assetOrder = {};
  Future<List<_AssetData>>? _assetLoadInFlight;

  Future<void> _configureRealtime() async {
    final wallet = await walletSession.wallet;
    if (wallet == null || !walletSession.isActive) return;
    ref
        .read(realtimeWebSocketClientProvider)
        .setWalletContext(
          RealtimeWalletContext(
            walletId: wallet.id,
            network: _network.name,
            timestamp: '',
            token: '',
          ),
        );
  }

  Future<void> _refreshAssets() async {
    try {
      await _synchronizeWalletAddresses();
      if (!walletSession.isActive) return;
      await _submitBalanceRefresh();
    } catch (error, stack) {
      if (!walletSession.isActive) return;
      AppLogger.error(
        'Wallet balance refresh failed',
        error: error,
        stackTrace: stack,
      );
      if (mounted &&
          walletSession.isActive &&
          isWalletBalanceConnectivityError(error)) {
        WalletTopTip.showError(
          context,
          walletText(
            context,
            zh: '网络连接失败',
            en: 'Network connection failed',
            zhTw: '網路連線失敗',
          ),
        );
      }
    }
    if (!walletSession.isActive) return;
    final refreshedAssets = _loadAssets();
    setState(() {
      _assets = refreshedAssets;
    });
    await Future.wait<void>([
      refreshedAssets,
      Future<void>.delayed(walletPullRefreshDuration),
    ]);
  }

  Future<void> _onPullToRefresh() {
    if (walletSession.isActive && _pullRefreshInFlight == null) {
      if (_walletId != null) ref.invalidate(earnPositionsProvider(_walletId!));
      // Keep the background task deduplicated independently of the gesture.
      // WalletSessionLease guards responses when this page's wallet changes.
      _pullRefreshInFlight =
          Future.wait<void>([
                _refreshAssets(),
                ref.read(pendingSwapsProvider.notifier).poll(retry: true),
              ])
              .then((_) {})
              .catchError((Object error, StackTrace stack) {
                AppLogger.error(
                  'Wallet background pull refresh failed',
                  error: error,
                  stackTrace: stack,
                );
              })
              .whenComplete(() {
                _pullRefreshInFlight = null;
              });
      unawaited(_pullRefreshInFlight);
    }
    return Future<void>.delayed(walletPullRefreshDuration);
  }

  Future<void> _refreshOnInitialWalletScreenEntry({
    bool skipCache = false,
  }) async {
    if (_initialRefreshStarted) return;
    _initialRefreshStarted = true;
    await _synchronizeWalletAddresses();
    if (!walletSession.isActive) return;
    final hasCache = await _loadCachedBalances();
    if (!walletSession.isActive) return;
    if (!hasCache) unawaited(_loadInitialServerBalances());
    if (!walletSession.isActive) return;
    await _refreshAssets();
  }

  Future<void> _synchronizeWalletAddresses() async {
    final database = await ref.read(walletDatabaseProvider.future);
    if (!walletSession.isActive) return;
    final wallet = await walletSession.wallet;
    if (wallet == null) return;
    final cache = CacheRepository(database.database);
    final addressPayload = await cache.get('addressJson:${wallet.id}');
    if (addressPayload == null || !walletSession.isActive) return;
    await WalletGeneratedAddressRepository(database.database)
        .ensureNetwork(wallet.id, _network, addressPayload);
    if (!walletSession.isActive) return;
    final registration = ref.read(walletRegistrationServiceProvider);
    await registration.enqueue(
      walletId: wallet.id,
      publicKey: wallet.publicKeyHex,
      network: _network,
      addressPayload: addressPayload,
    );
    await registration.retryPending();
  }

  Future<bool> _loadCachedBalances() async {
    try {
      final database = await ref.read(walletDatabaseProvider.future);
      final wallet = await walletSession.wallet;
      if (wallet == null || !walletSession.isActive) return false;
      final cached = await CacheRepository(database.database)
          .get(_balanceCacheKey(wallet.id));
      if (cached is! Map<Object?, Object?> || !walletSession.isActive) {
        return false;
      }
      final rawBalances = cached['balances'];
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
      final validBalances = _selectedNetworkBalances(balances);
      final cachedTotalUsd = double.tryParse(
        cached['totalUsd']?.toString() ?? '',
      );
      final totalUsd =
          validBalances.length == balances.length &&
              (validBalances.isNotEmpty || cachedTotalUsd == 0)
          ? cachedTotalUsd
          : null;
      if (!walletSession.isActive) return false;
      setState(() {
        _serverBalances = validBalances;
        _assets = _loadAssets();
        if (totalUsd != null) _totalUsd = totalUsd;
      });
      return validBalances.isNotEmpty;
    } catch (error, stack) {
      AppLogger.error(
        'Cached wallet balance load failed',
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  String _balanceCacheKey(String walletId) =>
      'wallet_balance_summary:$walletId:${_network.name}';

  List<WalletAssetBalanceRecord> _selectedNetworkBalances(
    Iterable<WalletAssetBalanceRecord> records,
  ) => records
      .where((record) => record.network.trim().toLowerCase() == _network.name)
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    ref.listenManual(recoveryFinalizationProvider, (_, status) {
      if (status == RecoveryFinalizationStatus.completed) {
        unawaited(_refreshAfterWalletSetup());
      }
    });
    ref.listenManual(creationFinalizationProvider, (_, status) {
      if (status == RecoveryFinalizationStatus.completed) {
        unawaited(_refreshAfterWalletSetup());
      }
    });
    ref.listenManual<int>(walletBalanceVersionProvider, (previous, next) {
      unawaited(_refreshAssetsFromRealtimeCache());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (walletSession.isActive) {
        unawaited(ref.read(pendingSwapsProvider.notifier).restore());
        _configureRealtime();
        ref.read(realtimeWebSocketClientProvider).connect();
        if (widget.skipInitialRefresh) {
          _loadCachedBalances();
        } else {
          _refreshOnInitialWalletScreenEntry(
            skipCache: widget.forceNetworkRefresh,
          );
        }
      }
    });
  }

  Future<void> _refreshAfterWalletSetup() async {
    try {
      // The wallet screen may have opened before the background writes finished.
      _serverBalances = const [];
      _totalUsd = null;
      await _configureRealtime();
      if (!walletSession.isActive) return;
      await _refreshAssetsFromRealtimeCache();
      if (!walletSession.isActive) return;
      await _refreshAssets();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Wallet refresh after background setup failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _refreshAssetsFromRealtimeCache() async {
    await _loadCachedBalances();
    if (!walletSession.isActive) return;
    final refreshedAssets = await _loadAssets();
    if (!walletSession.isActive) return;
    setState(() {
      _assets = Future.value(refreshedAssets);
    });
  }

  Future<void> _loadInitialServerBalances() async {
    try {
      final wallet = await walletSession.wallet;
      if (wallet == null || !walletSession.isActive) return;
      final records = await WalletBalanceClient(
        ref.read(appConfigProvider).apiBaseUri,
      ).summary(walletId: wallet.id, network: _network, chainCode: '');
      if (!walletSession.isActive) return;
      await ref.read(walletBalanceApplyProvider)(
        wallet.id,
        _network.name,
        records,
      );
      if (!walletSession.isActive) return;
      await _refreshAssetsFromRealtimeCache();
    } catch (error, stack) {
      if (!walletSession.isActive) return;
      AppLogger.error(
        'Initial wallet balance snapshot failed',
        error: error,
        stackTrace: stack,
      );
    }
  }

  Future<void> _submitBalanceRefresh() async {
    if (!walletSession.isActive) return;
    final wallet = await walletSession.wallet;
    if (wallet == null || !walletSession.isActive) return;
    await _configureRealtime();
    if (!walletSession.isActive) return;
    await ref.read(realtimeWebSocketClientProvider).waitForWalletSubscription();
    if (!walletSession.isActive) return;
    final apiBaseUri = ref.read(appConfigProvider).apiBaseUri;
    final apiPath = apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '');
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    final refreshParams = <String, String>{
      'walletId': wallet.id,
      'network': _network.name,
    };
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(
        apiBaseUri.replace(
          path: '$apiPath/nova-wallet-assets/balances/summary/refresh',
        ),
      );
      if (!walletSession.isActive) return;
      request.headers.set(
        'token',
        _signRequest({...refreshParams, 'timestamp': timestamp}),
      );
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        <String, String>{...refreshParams, 'timestamp': timestamp}.entries
            .map(
              (entry) =>
                  '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (!walletSession.isActive) return;
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Wallet balance refresh failed (${response.statusCode})',
        );
      }
      final decoded = jsonDecode(body);
      final refreshCode = decoded is Map<Object?, Object?>
          ? int.tryParse(decoded['code']?.toString() ?? '')
          : null;
      if (refreshCode != HttpStatus.ok) {
        final message = decoded is Map<Object?, Object?>
            ? decoded['msg']?.toString()
            : null;
        throw HttpException(
          'Wallet balance refresh failed ($refreshCode)${message == null ? '' : ': $message'}',
        );
      }
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! Map) {
        throw const FormatException('Invalid wallet refresh job');
      }
      ref
          .read(walletBalanceRefreshJobsProvider.notifier)
          .apply(wallet.id, _network.name, Map<String, Object?>.from(data));
      AppLogger.info(
        'Wallet balance refresh submitted',
        context: {'jobId': data['jobId'], 'status': data['status']},
      );
    } finally {
      client.close(force: true);
    }
  }

  List<_AssetData> _assetsWithServerBalances(Iterable<_AssetData> assets) {
    return assets
        .map((asset) {
          final record = walletServerAssetRecord(
            records: _serverBalances,
            chainCode: asset.chainCode,
            address: asset.senderAddress,
            symbol: asset.symbol,
            isToken: asset.isToken,
            contractAddress: asset.contractAddress,
          );
          final balance = double.tryParse(record?.balance ?? '');
          return asset.copyWith(
            balance: balance,
            senderAddress: record?.address,
          );
        })
        .toList(growable: false);
  }

  String _signRequest(Map<String, String> values) {
    const authKey = r'9$kP7sR2vBn5@zXqLgT8mDf3&cJwYhN0aU6';
    final keys = values.keys.toList()..sort();
    final input = keys.map((key) => values[key]!).join() + authKey;
    return sha1
        .convert(utf8.encode(base64Encode(utf8.encode(input))))
        .toString();
  }

  Future<List<_AssetData>> _loadAssets() => _assetLoadInFlight ??= _readAssets()
      .whenComplete(() => _assetLoadInFlight = null);

  Future<List<_AssetData>> _readAssets() async {
    try {
      if (!walletSession.isActive) return const [];
      await ref.read(pendingSwapsProvider.notifier).restore();
      if (!walletSession.isActive) return const [];
      final database = await ref.read(walletDatabaseProvider.future);
      final wallet = await walletSession.wallet;
      if (!walletSession.isActive) return const [];
      if (_walletId != wallet?.id && walletSession.isActive) {
        setState(() => _walletId = wallet?.id);
      }
      final defaults = _defaultAssets(_network);
      final networkCatalog = await (await ref.read(
        networkCatalogRepositoryProvider.future,
      )).load();
      _networkCatalog = networkCatalog;
      final networkIcons = {
        for (final item in networkCatalog)
          if (item['coinSymbol'] != null && item['icon'] is String)
            item['coinSymbol'].toString().toUpperCase(): item['icon']
                .toString(),
      };
      final cacheRepository = CacheRepository(database.database);
      final cachedCatalog = await cacheRepository.get(
        'asset_catalog:${_network.name}',
      );
      final cachedTokenCatalog = await cacheRepository.get(
        'coin_management_catalog:${_network.name}',
      );
      final catalogIcons = <String, String>{
        for (final item in (cachedCatalog is List ? cachedCatalog : const []))
          if (item is Map && item['symbol'] is String && item['icon'] is String)
            (item['symbol'] as String).trim().toUpperCase():
                item['icon'] as String,
        for (final item
            in (cachedTokenCatalog is List ? cachedTokenCatalog : const []))
          if (item is Map &&
              item['symbol'] is String &&
              item['icon'] is String &&
              (item['icon'] as String).trim().isNotEmpty)
            (item['symbol'] as String).trim().toUpperCase():
                item['icon'] as String,
      };
      final resolvedIcons = <String, String>{...catalogIcons, ...networkIcons};
      final catalogDefaults = defaults
          .map(
            (item) => item.copyWith(
              icon: _iconFor(item.symbol).isNotEmpty
                  ? _iconFor(item.symbol)
                  : resolvedIcons[item.symbol.toUpperCase()] ?? item.icon,
            ),
          )
          .toList(growable: false);
      if (wallet == null) return _sortAssets(catalogDefaults);
      final tokenRepository = TokenRepository(database.database);
      await tokenRepository.ensureDefaults(_network);
      final storedAddresses = await AddressRepository(database.database)
          .listForWallet(wallet.id, network: _network);
      final rawManagementCatalog = cachedTokenCatalog is List
          ? cachedTokenCatalog.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      final balanceContractCatalog = _serverBalances
          .where(
            (record) =>
                record.contractAddress?.trim().isNotEmpty == true &&
                record.symbol.trim().isNotEmpty,
          )
          .map(
            (record) => <String, dynamic>{
              'chainId': record.chainCode,
              'address': record.contractAddress,
              'symbol': record.symbol,
              'name': record.name,
              'icon': record.icon,
            },
          );
      final addresses = reconcileContractTokenMetadata(storedAddresses, [
        ...rawManagementCatalog,
        ...balanceContractCatalog,
      ]);
      final tokens = mergeAddressBackedTokens(
        await tokenRepository.list(_network),
        addresses,
        rawManagementCatalog,
        _network,
      );
      final managementCatalog = mergeNativeManagementCatalog(
        rawManagementCatalog,
        _network,
      );
      final result = <_AssetData>[];
      for (final token in tokens) {
        final records = addresses
            .where(
              (item) =>
                  canonicalWalletChainCode(item.tokenCode) ==
                  canonicalWalletChainCode(token.code),
            )
            .toList();
        if (records.isEmpty) continue;
        final native = records.where(
          (item) => item.addressType != AddressType.contract,
        );
        if (native.isNotEmpty) {
          result.add(
            _AssetData.fromToken(
              token,
              native,
              _serverBalances,
              _iconForWithCatalog(resolvedIcons, token.code, token.name),
            ),
          );
        }
        final contracts = records.where(
          (item) => item.addressType == AddressType.contract,
        );
        final grouped = <String, List<AddressRecord>>{};
        for (final address in contracts) {
          final key = address.contractAddress.isNotEmpty
              ? address.contractAddress.toLowerCase()
              : address.symbol.isEmpty
              ? address.tokenCode
              : address.symbol;
          grouped.putIfAbsent(key, () => []).add(address);
        }
        for (final group in grouped.values) {
          final first = group.first;
          final contractAddress = first.contractAddress.isNotEmpty
              ? first.contractAddress
              : _serverBalances
                    .where(
                      (record) =>
                          record.address.toLowerCase() ==
                              first.address.toLowerCase() &&
                          record.symbol.toLowerCase() ==
                              (first.symbol.isEmpty ? token.code : first.symbol)
                                  .toLowerCase(),
                    )
                    .map((record) => record.contractAddress)
                    .firstWhere(
                      (value) => value != null && value.isNotEmpty,
                      orElse: () => null,
                    );
          final serverRecord = _serverAssetRecord(
            _serverBalances,
            token.code,
            first.symbol,
            first.address,
            contractAddress: contractAddress,
          );
          if (_isEvmAssetChain(token.code) && serverRecord == null) continue;
          final authoritativeBalance =
              double.tryParse(serverRecord?.balance ?? '') ?? 0;
          result.add(
            _AssetData(
              symbol: first.symbol.isEmpty ? token.code : first.symbol,
              chainCode: serverRecord?.chainCode ?? token.code,
              network: _network.name,
              name: first.name.isEmpty ? token.name : first.name,
              balance: authoritativeBalance,
              usd: first.usd,
              balanceUsd: authoritativeBalance * first.usd,
              usd24hChange: first.usd24hChange,
              isToken: true,
              senderAddress: first.address,
              networkName: token.name,
              networkSymbol: _nativeAssetSymbol(token.code),
              networkIcon: _iconForWithCatalog(
                resolvedIcons,
                token.code,
                token.name,
              ),
              decimals: first.precision,
              contractAddress: contractAddress,
              chainId: serverRecord?.chainId,
              rpcUrl: serverRecord?.rpcUrl,
              // Reconciled contract metadata is the artwork source. A balance
              // response may legitimately omit artwork (e.g. Nile contracts).
              icon: first.logoUrl,
            ),
          );
        }
      }
      final positiveNativeBalances = _serverBalances
          .where(
            (record) =>
                record.assetType.trim().toUpperCase() == 'NATIVE' &&
                (double.tryParse(record.balance) ?? 0) > 0,
          )
          .toList(growable: false);
      final evmNativeAddresses = positiveNativeBalances
          .where(
            (record) =>
                record.chainCode.trim().toUpperCase().startsWith('EVM:'),
          )
          .map((record) => record.address.trim().toLowerCase())
          .toSet();
      if (evmNativeAddresses.isNotEmpty) {
        result.removeWhere(
          (asset) =>
              !asset.isToken &&
              (asset.chainCode.trim().toUpperCase() == 'EVM' ||
                  asset.chainCode.trim().toUpperCase() == 'ETH') &&
              evmNativeAddresses.contains(
                asset.senderAddress.trim().toLowerCase(),
              ),
        );
      }
      final existingNativeKeys = result
          .where((asset) => !asset.isToken)
          .map(
            (asset) => walletNativeAssetIdentity(asset.chainCode, asset.symbol),
          )
          .toSet();
      for (final record in positiveNativeBalances) {
        final chainCode = record.chainCode.trim();
        final address = record.address.trim();
        final symbol = record.symbol.trim();
        if (chainCode.isEmpty || address.isEmpty || symbol.isEmpty) continue;
        final key = walletNativeAssetIdentity(chainCode, symbol);
        if (existingNativeKeys.contains(key)) continue;
        final coin = nativeManagementCoinForChain(managementCatalog, chainCode);
        final token = tokens
            .where(
              (item) => item.code.trim().toUpperCase() == symbol.toUpperCase(),
            )
            .firstOrNull;
        final name =
            (coin?['chainName'] ?? coin?['name'] ?? record.name ?? chainCode)
                .toString();
        final balance = double.tryParse(record.balance) ?? 0;
        result.add(
          _AssetData(
            symbol: symbol,
            chainCode: chainCode,
            network: _network.name,
            name: name,
            balance: balance,
            usd: token?.usd ?? 0,
            balanceUsd: balance * (token?.usd ?? 0),
            usd24hChange: token?.usd24hChange ?? 0,
            icon: _iconForWithCatalog(resolvedIcons, symbol, name),
            senderAddress: address,
            networkName: name,
            networkSymbol: symbol,
            decimals: record.decimals ?? 18,
            chainId: _evmChainIdForNativeAsset(
              chainCode: chainCode,
              network: _network.name,
            ),
            rpcUrl: record.rpcUrl,
          ),
        );
        existingNativeKeys.add(key);
      }
      final trackedStablecoins =
          result
              .map((item) => item.symbol.trim().toUpperCase())
              .where(_localDefaultStablecoins.contains)
              .toSet()
            ..addAll(
              addresses
                  .map((item) => item.symbol.trim().toUpperCase())
                  .where(_localDefaultStablecoins.contains),
            )
            ..addAll(
              _serverBalances
                  .map((item) => item.symbol.trim().toUpperCase())
                  .where(_localDefaultStablecoins.contains),
            );
      final merged = _sortAssets([
        for (final item in catalogDefaults)
          if ((_localDefaultStablecoins.contains(
                item.symbol.trim().toUpperCase(),
              )
              ? !trackedStablecoins.contains(item.symbol.trim().toUpperCase())
              : !result.any(
                  (loadedItem) =>
                      !loadedItem.isToken &&
                      loadedItem.symbol.trim().toUpperCase() ==
                          item.symbol.trim().toUpperCase(),
                )))
            item,
        ...result,
      ]);
      final selected = await AssetSelectionRepository(
        CacheRepository(database.database),
      ).get(wallet.id, _network.name);
      if (selected == null) {
        final initialSelection = <String>{
          for (final item in catalogDefaults)
            if (walletDefaultAssetSymbols.contains(item.symbol))
              assetSelectionId(item.chainCode, item.symbol),
          for (final item in merged)
            if (item.balance > 0) assetSelectionId(item.chainCode, item.symbol),
        };
        await AssetSelectionRepository(CacheRepository(database.database))
            .save(wallet.id, _network.name, initialSelection);
        return merged
            .where(
              (item) =>
                  item.balance > 0 || _isSelectedAsset(item, initialSelection),
            )
            .toList(growable: false);
      }
      return merged
          .where((item) => item.balance > 0 || _isSelectedAsset(item, selected))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  bool _isSelectedAsset(_AssetData asset, Set<String> selected) =>
      selected.contains(assetSelectionId(asset.chainCode, asset.symbol)) ||
      (asset.isToken &&
          _localDefaultStablecoins.contains(
            asset.symbol.trim().toUpperCase(),
          ) &&
          selected.contains(
            assetSelectionId('DEFAULT_STABLECOIN', asset.symbol),
          ));

  String? _evmChainIdForNativeAsset({
    required String chainCode,
    required String network,
  }) {
    final value = chainCode.trim();
    if (value.toUpperCase().startsWith('EVM:')) {
      final chainId = value.substring(4).trim();
      return RegExp(r'^\d+$').hasMatch(chainId) ? chainId : null;
    }
    final normalized = value.toUpperCase();
    if (normalized == 'ETHEREUM' || normalized == 'ETH') {
      return network.toLowerCase() == 'testnet' ? '11155111' : '1';
    }
    return null;
  }

  static String _iconFor(String code) {
    final normalized = code.toLowerCase();
    if (normalized == 'bell') {
      return 'https://raw.githubusercontent.com/bellscoin-team/bellscoin.com/main/src/assets/bell-coin.png';
    }
    if (normalized.contains('usdg')) return 'usdg_icon.png';
    if (normalized.contains('jst')) {
      return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TCFLL5dx5ZJdKnWuesXxi1VPwjLVmWZZy9/logo.png';
    }
    if (normalized.contains('btt')) {
      return 'https://cdn.jsdelivr.net/gh/trustwallet/assets@master/blockchains/tron/assets/TAFjULxiVgT4qWk6UZwjqwZXTSaGaqnVp4/logo.png';
    }
    if (normalized.contains('btc')) return 'btc_icon.png';
    if (normalized.contains('eth')) return 'eth_icon.png';
    if (normalized.contains('tron') || normalized.contains('trx')) {
      return 'trx_icon.png';
    }
    if (normalized.contains('fb')) return 'fb_icon.png';
    if (normalized.contains('bnb') || normalized == 'bsc') {
      return 'bnb_icon.png';
    }
    if (normalized.contains('sol')) return 'sol_icon.png';
    if (normalized.contains('sui')) return 'sui_icon.png';
    if (normalized.contains('xrp') || normalized.contains('ripple')) {
      return 'xrp_network_icon.png';
    }
    if (normalized.contains('stellar') || normalized.contains('xlm')) {
      return 'stellar_network_icon.png';
    }
    if (normalized.contains('pol') || normalized.contains('polygon')) {
      return 'pol_6000_new.png';
    }
    if (normalized.contains('usdt')) return 'usdt_icon.png';
    if (normalized.contains('usdc')) return 'usdc_icon.png';
    return '';
  }

  static List<_AssetData> _sortAssets(List<_AssetData> assets) {
    final sorted = assets.toList();
    sorted.sort((left, right) {
      final holdingOrder = _holdingPriority(left)
          .compareTo(_holdingPriority(right));
      if (holdingOrder != 0) return holdingOrder;
      final rightValue = _assetValueUsd(right);
      final leftValue = _assetValueUsd(left);
      final usdOrder = rightValue.compareTo(leftValue);
      if (usdOrder != 0) return usdOrder;
      final balanceOrder = right.balance.compareTo(left.balance);
      if (balanceOrder != 0) return balanceOrder;
      final symbolOrder = _assetSortRank(left.symbol)
          .compareTo(_assetSortRank(right.symbol));
      if (symbolOrder != 0) return symbolOrder;
      final nameOrder = left.symbol.toUpperCase().compareTo(
        right.symbol.toUpperCase(),
      );
      if (nameOrder != 0) return nameOrder;
      final tokenOrder = (left.isToken ? 1 : 0).compareTo(
        right.isToken ? 1 : 0,
      );
      if (tokenOrder != 0) return tokenOrder;
      return _assetIdentity(left).compareTo(_assetIdentity(right));
    });
    return sorted;
  }

  static double _assetValueUsd(_AssetData asset) {
    final value = asset.balance * asset.usd;
    return value.isFinite ? value : 0;
  }

  static const _localDefaultStablecoins = {'USDG', 'USDT', 'USDC'};
  static int _holdingPriority(_AssetData asset) {
    if (asset.balance <= 0) return 2;
    return asset.usd.isFinite && asset.usd > 0 ? 0 : 1;
  }

  static int _assetSortRank(String symbol) {
    final rank = walletDefaultAssetSymbols.indexOf(symbol.trim().toUpperCase());
    return rank < 0 ? walletDefaultAssetSymbols.length : rank;
  }

  static String _assetIdentity(_AssetData asset) => jsonEncode([
    asset.network,
    asset.chainCode,
    asset.symbol,
    asset.isToken,
    asset.contractAddress,
    asset.senderAddress,
  ]);

  List<_AssetData> _orderLiveAssets(List<_AssetData> assets) {
    final balances =
        assets
            .map((asset) => jsonEncode([_assetIdentity(asset), asset.balance]))
            .toList()
          ..sort();
    final signature = jsonEncode(balances);
    // Quotes update displayed values, but only a reload or balance/membership
    // change establishes a new order. Equal values always have a fixed tie-break.
    if (_lastSortedAssetsFuture != _assets || _lastSortBalances != signature) {
      final sorted = _sortAssets(assets);
      _assetOrder = {
        for (final (index, asset) in sorted.indexed)
          _assetIdentity(asset): index,
      };
      _lastSortedAssetsFuture = _assets;
      _lastSortBalances = signature;
      return sorted;
    }
    return assets.toList()..sort(
      (left, right) => _assetOrder[_assetIdentity(left)]!.compareTo(
        _assetOrder[_assetIdentity(right)]!,
      ),
    );
  }

  static String? _catalogIconFor(
    Map<String, String> catalogIcons,
    String code,
    String name,
  ) {
    final candidates = <String>{
      code,
      name,
      if (code.toLowerCase().contains('apt')) 'APT',
      if (code.toLowerCase().contains('cardano') ||
          name.toLowerCase().contains('cardano'))
        'ADA',
    };
    for (final candidate in candidates) {
      final icon = catalogIcons[candidate.trim().toUpperCase()];
      if (icon != null && icon.trim().isNotEmpty) return icon;
    }
    return null;
  }

  static String _iconForWithCatalog(
    Map<String, String> catalogIcons,
    String code,
    String name,
  ) {
    if (code.trim().toUpperCase() == 'BELL') {
      return _catalogIconFor(catalogIcons, code, name) ?? _iconFor(code);
    }
    final localIcon = _iconFor(code);
    if (localIcon.isNotEmpty) return localIcon;
    return _catalogIconFor(catalogIcons, code, name) ?? _iconFor(code);
  }

  static List<_AssetData> _defaultAssets(WalletNetwork network) {
    final defaults = <(String, String)>[
      ('BNB', 'bnb_icon.png'),
      ('SOL', 'sol_icon.png'),
      ('TRX', 'trx_icon.png'),
      ('ETH', 'eth_icon.png'),
      ('SUI', 'sui_icon.png'),
      (
        'TON',
        'https://assets.coingecko.com/coins/images/17980/large/toncoin.png',
      ),
      (
        'ADA',
        'https://assets.coingecko.com/coins/images/975/large/cardano.png',
      ),
      ('STX', ''),
      ('XRP', 'xrp_network_icon.png'),
    ];
    if (network == WalletNetwork.testnet) {
      defaults.add(('BTC', 'btc_icon.png'));
    } else {
      defaults.addAll([
        (
          'APT',
          'https://assets.coingecko.com/coins/images/26455/large/aptos.png',
        ),
        ('BTC', 'btc_icon.png'),
        (
          'DOGE',
          'https://assets.coingecko.com/coins/images/5/large/dogecoin.png',
        ),
        (
          'LTC',
          'https://assets.coingecko.com/coins/images/2/large/litecoin.png',
        ),
        (
          'NEAR',
          'https://assets.coingecko.com/coins/images/10365/large/near.jpg',
        ),
        (
          'POL',
          'https://assets.coingecko.com/coins/images/32440/large/polygon.png',
        ),
      ]);
    }
    return [
      ...defaults.map(
        (item) => _AssetData(
          symbol: item.$1,
          chainCode: switch (item.$1) {
            'TRX' => 'TRON',
            'SOL' => 'SOLANA',
            'ADA' => 'CARDANO',
            'APT' => 'APTOS',
            'STX' => 'STACKS',
            'BNB' => 'BSC',
            'ETH' =>
              network == WalletNetwork.testnet ? 'EVM:11155111' : 'EVM:1',
            _ => item.$1,
          },
          network: network.name,
          chainId: item.$1 == 'ETH'
              ? (network == WalletNetwork.testnet ? '11155111' : '1')
              : null,
          name: item.$1,
          balance: 0,
          usd: 0,
          balanceUsd: 0,
          usd24hChange: 0,
          icon: item.$2,
        ),
      ),
      for (final symbol in _localDefaultStablecoins)
        _AssetData(
          symbol: symbol,
          chainCode: 'DEFAULT_STABLECOIN',
          name: symbol,
          balance: 0,
          usd: 0,
          balanceUsd: 0,
          usd24hChange: 0,
          icon: _iconFor(symbol),
        ),
    ];
  }

  Future<void> _manageTokens() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const TokenManagementScreen()),
    );
    if (changed == true && walletSession.isActive) {
      setState(() => _assets = _loadAssets());
    }
  }

  @override
  Widget build(BuildContext context) {
    final positions = ref.watch(earnPositionsProvider(_walletId ?? ''));
    final holdings = positions.hasValue ? positions.value : null;
    final quotes = ref.watch(marketQuotesProvider);
    final swaps = ref
        .watch(pendingSwapsProvider)
        .where(
          (swap) => swap.walletId == _walletId && swap.network == _network.name,
        );
    return ColoredBox(
      color: assetColor(context, 0xFF0B0B0B),
      child: SafeArea(
        child: FutureBuilder<List<_AssetData>>(
          future: _assets,
          builder: (context, snapshot) {
            final assets = _assetsWithServerBalances(snapshot.data ?? const [])
                .where(
                  (asset) =>
                      !(holdings?.containsReceipt(
                            earnBalanceChainId(asset.chainCode, _network) ?? -1,
                            asset.contractAddress,
                          ) ??
                          false),
                )
                .toList();
            // Verified positions replace indexer rows for the same receipt contract.
            // This also shows deposits made before the receipt entered the catalog.
            assets.addAll(
              holdings?.positions.map(
                    (position) => _AssetData(
                      symbol: position.receiptSymbol,
                      chainCode: 'EVM:${position.asset.networkId}',
                      chainId: '${position.asset.networkId}',
                      name: 'Aave ${position.asset.symbol}',
                      networkName: 'Aave · ${position.networkName}',
                      networkIcon: switch (position.asset.networkId) {
                        1 => _iconFor('ETH'),
                        56 => _iconFor('BNB'),
                        137 => _iconFor('POL'),
                        final chainId => nativeManagementNetworkIcon(
                          _networkCatalog,
                          {'chainId': chainId},
                          'EVM:$chainId',
                        ),
                      },
                      balance: double.parse(position.balance),
                      usd: 0,
                      balanceUsd: 0,
                      usd24hChange: 0,
                      icon:
                          earnTokenIconAsset(
                            position.asset.networkId,
                            position.asset.address,
                          ) ??
                          position.asset.imageUrl,
                      isToken: true,
                      senderAddress: position.owner,
                      contractAddress: position.receiptAddress,
                      decimals: position.decimals,
                      earnPosition: position,
                    ),
                  ) ??
                  const <_AssetData>[],
            );
            final liveAssets = _orderLiveAssets(
              assets
                  .map((asset) {
                    final quote = _quoteForAsset(quotes, asset);
                    final usd =
                        _quoteNumber(quote?['usd']) ??
                        (asset.isToken ? 0 : asset.usd);
                    return asset.copyWith(
                      usd: usd,
                      usd24hChange:
                          _quoteNumber(quote?['usd_24h_change']) ??
                          (asset.isToken ? 0 : asset.usd24hChange),
                      balanceUsd: asset.balance * usd,
                    );
                  })
                  .toList(growable: false),
            );
            final computedTotal = walletDisplayedTotalUsd(
              assets: liveAssets.map(
                (asset) => (balance: asset.balance, usd: asset.usd),
              ),
            );
            final totalUsd = computedTotal;
            final loading =
                snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData;
            return Column(
              children: [
                const _Header(),
                _BalanceCard(
                  visible: _visible,
                  totalUsd: loading && _totalUsd == null ? null : totalUsd,
                  onToggle: () => setState(() => _visible = !_visible),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: _ActionButton(
                          label: walletText(
                            context,
                            zh: '发送',
                            en: 'Send',
                            zhTw: '發送',
                          ),
                          icon: Icons.north_east_rounded,
                          iconBackground: true,
                          labelFontSize: 14,
                          primary: true,
                          onTap: () => context.push(AppRoutes.send),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ActionButton(
                          label: walletText(
                            context,
                            zh: '接收',
                            en: 'Receive',
                            zhTw: '接收',
                          ),
                          icon: Icons.south_rounded,
                          iconBackground: true,
                          labelFontSize: 14,
                          onTap: () => context.push(AppRoutes.receive),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        walletText(
                          context,
                          zh: '我的资产',
                          en: 'Assets',
                          zhTw: '我的資產',
                        ),
                        style: TextStyle(
                          color: assetColor(context, 0xFFF5F5F5),
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _manageTokens,
                        style: TextButton.styleFrom(
                          foregroundColor: assetColor(context, 0xFFA4A4A4),
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: Text(
                          walletText(
                            context,
                            zh: '管理',
                            en: 'Manage',
                            zhTw: '管理',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _onPullToRefresh,
                    color: assetColor(context, 0xFFF5F5F5),
                    backgroundColor: assetColor(context, 0xFF181818),
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        for (final swap in swaps)
                          SliverToBoxAdapter(
                            child: _SwapSyncCard(
                              swap: swap,
                              onRefresh: () => ref
                                  .read(pendingSwapsProvider.notifier)
                                  .poll(retry: true),
                              onDetails: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const TransactionHistoryScreen(),
                                ),
                              ),
                            ),
                          ),
                        if (loading)
                          const SliverToBoxAdapter(child: _AssetLoading())
                        else if (liveAssets.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.account_balance_wallet_outlined,
                                    color: assetColor(context, 0xFFA4A4A4),
                                    size: 32,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    walletText(
                                      context,
                                      zh: '暂无资产',
                                      en: 'No assets yet',
                                      zhTw: '暫無資產',
                                    ),
                                    style: TextStyle(
                                      color: assetColor(context, 0xFFF5F5F5),
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    walletText(
                                      context,
                                      zh: '添加币种，或接收你的第一笔资产',
                                      en: 'Add a token or receive your first assets',
                                      zhTw: '新增幣種，或接收你的第一筆資產',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: assetColor(context, 0xFFA4A4A4),
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  _ActionButton(
                                    label: walletText(
                                      context,
                                      zh: '添加币种',
                                      en: 'Add tokens',
                                      zhTw: '新增幣種',
                                    ),
                                    icon: Icons.add_rounded,
                                    onTap: _manageTokens,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          SliverList.builder(
                            itemCount: liveAssets.length,
                            itemBuilder: (context, index) => _AssetRow(
                              data: liveAssets[index],
                              visible: _visible,
                              updating: false,
                              onTap: liveAssets[index].earnPosition != null
                                  ? () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => EarnPositionScreen(
                                          walletId: _walletId!,
                                          initial:
                                              liveAssets[index].earnPosition!,
                                        ),
                                      ),
                                    )
                                  : liveAssets[index].canTransfer
                                  ? () => context.push(
                                      AppRoutes.transferForm,
                                      extra: liveAssets[index]
                                          .toTransferAsset(),
                                    )
                                  : null,
                            ),
                          ),
                        const SliverToBoxAdapter(child: SizedBox(height: 72)),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Map<String, Object?>? _quoteForAsset(
  Map<String, Object?> quotes,
  _AssetData asset,
) => walletAssetMarketQuote(
  quotes,
  chainCode: asset.chainCode,
  contractAddress: asset.earnPosition?.asset.address ?? asset.contractAddress,
  symbol: asset.earnPosition?.asset.symbol ?? asset.symbol,
  isToken: asset.isToken,
  nativeSymbol: asset.chainCode.trim().toUpperCase().startsWith('EVM:')
      ? 'ETH'
      : _nativeSymbolForChain(asset.chainCode),
);

double? _quoteNumber(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

String _nativeSymbolForChain(String chainCode) {
  return walletNativeSymbolForChain(chainCode);
}

class _SwapSyncCard extends StatelessWidget {
  const _SwapSyncCard({
    required this.swap,
    required this.onRefresh,
    required this.onDetails,
  });
  final PendingSwap swap;
  final VoidCallback onRefresh, onDetails;

  @override
  Widget build(BuildContext context) {
    final slow = DateTime.now().millisecondsSinceEpoch - swap.createdAt > 30000;
    return Container(
      key: const Key('swap-balance-sync-card'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: assetColor(context, 0xFF181818),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: assetColor(context, 0xFF292929)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.sync_rounded,
                size: 20,
                color: assetColor(context, 0xFFF5F5F5),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${swap.sellSymbol} → ${swap.buySymbol}',
                  style: TextStyle(
                    color: assetColor(context, 0xFFF5F5F5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            walletText(
              context,
              zh: swap.receiveBalanceChanged
                  ? '余额已更新，兑换结果确认中'
                  : swap.syncing
                  ? '兑换资产余额同步中'
                  : '兑换已提交，等待链上确认',
              en: swap.receiveBalanceChanged
                  ? 'Balance updated, verifying swap'
                  : swap.syncing
                  ? 'Syncing swap balances'
                  : 'Swap submitted, awaiting confirmation',
              zhTw: swap.receiveBalanceChanged
                  ? '餘額已更新，兌換結果確認中'
                  : swap.syncing
                  ? '兌換資產餘額同步中'
                  : '兌換已提交，等待鏈上確認',
            ),
            style: TextStyle(
              color: assetColor(context, 0xFFF5F5F5),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            walletText(
              context,
              zh: slow
                  ? '余额同步较慢，已确认的余额会实时更新。请查看交易进度或刷新。'
                  : '已确认的余额会实时更新，正在同步买入资产。',
              en: slow
                  ? 'Sync is taking longer. Confirmed balances update live. Check the transaction or refresh.'
                  : 'Confirmed balances update live. Syncing the received asset.',
              zhTw: slow
                  ? '餘額同步較慢，已確認的餘額會即時更新。請查看交易進度或重新整理。'
                  : '已確認的餘額會即時更新，正在同步買入資產。',
            ),
            style: TextStyle(
              color: assetColor(context, 0xFFA4A4A4),
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              WalletTokenIcon(
                primaryUrl: swap.buyIcon.startsWith('http')
                    ? swap.buyIcon
                    : null,
                primaryAsset: swap.buyIcon.startsWith('http')
                    ? null
                    : swap.buyIcon,
                primarySymbol: swap.buySymbol,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  swap.buySymbol,
                  style: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
                ),
              ),
              Text(
                walletText(
                  context,
                  zh: '待到账',
                  en: 'Pending receipt',
                  zhTw: '待到帳',
                ),
                style: TextStyle(
                  color: assetColor(context, 0xFFA4A4A4),
                  fontSize: 12,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            children: [
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: assetColor(context, 0xFFF5F5F5),
                ),
                onPressed: onDetails,
                child: Text(
                  walletText(
                    context,
                    zh: '查看交易',
                    en: 'View transactions',
                    zhTw: '查看交易',
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: assetColor(context, 0xFFF5F5F5),
                ),
                onPressed: onRefresh,
                child: Text(
                  walletText(
                    context,
                    zh: '刷新余额',
                    en: 'Refresh balances',
                    zhTw: '重新整理餘額',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Row(
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: Image.asset(
            'assets/native_wallet/hqwallet_logo.png',
            fit: BoxFit.contain,
            color: assetLight(context)
                ? Theme.of(context).colorScheme.primary
                : assetColor(context, 0xFFF5F5F5),
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: InkWell(
            key: const Key('walletSelector'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => openWalletManagement(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      ref.watch(activeWalletProvider).value == null
                          ? 'Qwold'
                          : walletDisplayName(
                              context,
                              ref.watch(activeWalletProvider).value!,
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: assetColor(context, 0xFFF5F5F5),
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.keyboard_arrow_down,
                    color: assetColor(context, 0xFFA4A4A4),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _BalanceCard extends StatefulWidget {
  const _BalanceCard({
    required this.visible,
    required this.totalUsd,
    required this.onToggle,
  });
  final bool visible;
  final double? totalUsd;
  final VoidCallback onToggle;

  @override
  State<_BalanceCard> createState() => _BalanceCardState();
}

class _BalanceCardState extends State<_BalanceCard>
    with SingleTickerProviderStateMixin {
  static final _totalUsdFormat = NumberFormat('#,##0.00', 'en_US');

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Container(
      constraints: const BoxConstraints(minHeight: 124),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: assetColor(context, 0xFF151515),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: assetColor(context, 0xFF303030)),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => CustomPaint(
                painter: _BalanceTechPainter(
                  MediaQuery.disableAnimationsOf(context)
                      ? 0
                      : _controller.value,
                  light: assetLight(context),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      walletText(
                        context,
                        zh: '总资产',
                        en: 'Total balance',
                        zhTw: '總資產',
                      ),
                      style: TextStyle(
                        color: assetColor(context, 0xFFA4A4A4),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: widget.onToggle,
                      tooltip: widget.visible
                          ? walletText(
                              context,
                              zh: '隐藏余额',
                              en: 'Hide balances',
                              zhTw: '隱藏餘額',
                            )
                          : walletText(
                              context,
                              zh: '显示余额',
                              en: 'Show balances',
                              zhTw: '顯示餘額',
                            ),
                      icon: Icon(
                        widget.visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 17,
                      ),
                      style: IconButton.styleFrom(
                        foregroundColor: assetColor(context, 0xFFA4A4A4),
                        minimumSize: const Size(32, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'USD',
                      style: TextStyle(
                        color: assetColor(context, 0xFFA4A4A4),
                        fontSize: 12,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.visible
                            ? (widget.totalUsd == null
                                  ? '—'
                                  : '\$ ${_totalUsdFormat.format(widget.totalUsd!)}')
                            : '••••••',
                        style: TextStyle(
                          color: assetColor(context, 0xFFF5F5F5),
                          fontSize: 36,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1.2,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.layers_outlined,
                      size: 14,
                      color: assetColor(context, 0xFFA4A4A4),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        walletText(
                          context,
                          zh: '多链资产组合',
                          en: 'Multi-chain portfolio',
                          zhTw: '多鏈資產組合',
                        ),
                        style: TextStyle(
                          color: assetColor(context, 0xFFA4A4A4),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _BalanceTechPainter extends CustomPainter {
  const _BalanceTechPainter(this.progress, {required this.light});
  final bool light;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    // A restrained monochrome “market instrument” treatment: the glow and
    // motion establish depth while the low contrast keeps the amount legible.
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.78, -0.42),
        radius: 1.05,
        colors: [
          const Color(0xFFBDBDBD).withValues(alpha: light ? .3 : .12),
          const Color(0xFF696969).withValues(alpha: .035),
          const Color(0xFF151515).withValues(alpha: 0),
        ],
        stops: const [0, .42, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    final grid = Paint()
      ..color = const Color(0xFF9A9A9A).withValues(alpha: .09)
      ..strokeWidth = .7;
    for (var i = -5; i < 13; i++) {
      final x = (i * 42.0 + progress * 42.0) % (size.width + 84) - 42;
      canvas.drawLine(Offset(x, 0), Offset(x - 52, size.height), grid);
    }
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    // A single moving scan beam keeps the card alive without competing with
    // the balance or introducing saturated colours.
    final scanX = ((progress * 1.35) % 1.0) * (size.width + 36) - 18;
    final scan = Paint()
      ..shader = LinearGradient(
        colors: [
          (light ? const Color(0xFF000000) : const Color(0xFFE8E8E8))
              .withValues(alpha: 0),
          (light ? const Color(0xFF000000) : const Color(0xFFE8E8E8))
              .withValues(alpha: .18),
          (light ? const Color(0xFF000000) : const Color(0xFFE8E8E8))
              .withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(scanX - 26, 0, 52, size.height));
    canvas.drawRect(Rect.fromLTWH(scanX - 26, 0, 52, size.height), scan);
  }

  @override
  bool shouldRepaint(covariant _BalanceTechPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.light != light;
}

class _ActionButton extends StatefulWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    this.iconBackground = false,
    this.labelFontSize = 16,
    this.primary = false,
    this.onTap,
  });
  final String label;
  final IconData icon;
  final bool iconBackground;
  final double labelFontSize;
  final bool primary;
  final VoidCallback? onTap;

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _pressed ? .98 : 1,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    curve: Curves.easeOut,
    child: SizedBox(
      height: 48,
      child: Material(
        color: widget.primary
            ? (assetLight(context)
                  ? Theme.of(context).colorScheme.primary
                  : assetColor(context, 0xFF222222))
            : assetColor(context, 0xFF111111),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: widget.primary && assetLight(context)
                ? Theme.of(context).colorScheme.primary
                : assetColor(context, 0xFF292929),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
          splashColor: assetColor(context, 0x0FFFFFFF),
          highlightColor: widget.primary && assetLight(context)
              ? Colors.white.withValues(alpha: .12)
              : assetColor(context, 0xFF181818),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.iconBackground
                        ? (widget.primary && assetLight(context)
                              ? Colors.white.withValues(alpha: .16)
                              : assetColor(context, 0xFF3A3A3A))
                        : null,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(
                    width: widget.iconBackground ? 28 : null,
                    height: widget.iconBackground ? 28 : null,
                    child: Icon(
                      widget.icon,
                      size: 20,
                      color: widget.primary
                          ? (assetLight(context)
                                ? Colors.white
                                : assetColor(context, 0xFFF5F5F5))
                          : assetColor(context, 0xFFA4A4A4),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      softWrap: false,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: widget.primary
                            ? (assetLight(context)
                                  ? Colors.white
                                  : assetColor(context, 0xFFF5F5F5))
                            : assetColor(context, 0xFFA4A4A4),
                        fontSize: widget.labelFontSize,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AssetLoading extends StatelessWidget {
  const _AssetLoading();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: List.generate(
        4,
        (index) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: assetColor(context, 0xFF181818),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 80,
                height: 16,
                decoration: BoxDecoration(
                  color: assetColor(context, 0xFF181818),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const Spacer(),
              Container(
                width: 64,
                height: 16,
                decoration: BoxDecoration(
                  color: assetColor(context, 0xFF181818),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// Only format the asset-list subtitle; never write these labels back to assets.
String _assetRowNetworkLabel(_AssetData data) {
  final originalLabel = data.networkName.isNotEmpty
      ? data.networkName
      : data.name;
  if (data.earnPosition != null) return originalLabel;

  return switch (canonicalWalletChainCode(data.chainCode)) {
    'BTC' => 'Bitcoin',
    'EVM:1' || 'EVM:11155111' => 'Ethereum',
    'BSC' || 'EVM:56' || 'EVM:97' => 'BNB Chain',
    'TRON' => 'Tron',
    'SOLANA' => 'Solana',
    'CARDANO' => 'Cardano',
    'APTOS' => 'Aptos',
    'DOGE' => 'Dogecoin',
    'LTC' => 'Litecoin',
    'STELLAR' => 'Stellar',
    'XRP' => 'XRP Ledger',
    'SUI' => 'Sui',
    'TON' || 'TONCOIN' => 'TON',
    'COSMOS' => 'Cosmos',
    'BCH' || 'BITCOIN CASH' => 'Bitcoin Cash',
    'BSV' || 'BITCOIN SV' => 'Bitcoin SV',
    'BELL' => 'Bellscoin',
    'FB' || 'FRACTALBITCOIN' => 'Fractal Bitcoin',
    'STACKS' => 'Stacks',
    'NEAR' => 'NEAR',
    'FLOW' || 'FLOW EVM TESTNET' || 'EVM:747' || 'EVM:545' => 'Flow',
    'AVAX' || 'EVM:43114' || 'EVM:43113' => 'Avalanche',
    'EVM:137' || 'EVM:80002' => 'Polygon',
    'EVM:42161' || 'EVM:421614' => 'Arbitrum',
    'EVM:10' || 'EVM:11155420' => 'Optimism',
    'EVM:8453' || 'EVM:84532' => 'Base',
    'EVM:59144' => 'Linea',
    'EVM:534352' => 'Scroll',
    'EVM:324' => 'zkSync Era',
    'MNT' || 'EVM:5000' => 'Mantle',
    'EVM:81457' => 'Blast',
    'EVM:204' => 'opBNB',
    'EVM:1101' => 'Polygon zkEVM',
    'EVM:1088' => 'Metis Andromeda',
    'EVM:34443' => 'Mode',
    'EVM:7777777' => 'Zora',
    'EVM:169' => 'Manta Pacific',
    _ => originalLabel,
  };
}

class _AssetRow extends StatelessWidget {
  const _AssetRow({
    required this.data,
    required this.visible,
    this.onTap,
    this.updating = false,
  });
  final bool updating;
  final _AssetData data;
  final bool visible;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iconSource = data.icon;
    final networkIcon = data.networkIcon;
    final networkLabel = _assetRowNetworkLabel(data);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: assetColor(context, 0xFF111111),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: assetColor(context, 0xFF222222)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                WalletTokenIcon(
                  primaryAsset: walletTokenLocalAsset(iconSource),
                  primaryUrl: iconSource.startsWith('http') ? iconSource : null,
                  primarySymbol: data.displaySymbol,
                  secondaryAsset:
                      data.isToken &&
                          networkIcon.isNotEmpty &&
                          !networkIcon.startsWith('http')
                      ? (networkIcon.startsWith('assets/')
                            ? networkIcon
                            : 'assets/native_wallet/$networkIcon')
                      : null,
                  secondaryUrl: data.isToken && networkIcon.startsWith('http')
                      ? networkIcon
                      : null,
                  secondarySymbol: data.isToken ? data.networkSymbol : null,
                  size: 34,
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.displaySymbol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: assetColor(context, 0xFFF5F5F5),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        updating
                            ? walletText(
                                context,
                                zh: '余额更新中',
                                en: 'Updating balance',
                                zhTw: '餘額更新中',
                              )
                            : networkLabel == 'EVM:1'
                            ? 'Ethereum'
                            : networkLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: assetColor(context, 0xFFA4A4A4),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          data.isUnpriced
                              ? '—'
                              : '\$ ${_marketPrice(data.usd)}',
                          maxLines: 1,
                          style: TextStyle(
                            color: assetColor(context, 0xFFE6E6E6),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        data.isUnpriced
                            ? '—'
                            : _showChange(data.symbol, data.usd24hChange)
                            ? _marketChange(data.usd24hChange)
                            : '0.00%',
                        maxLines: 1,
                        style: TextStyle(
                          color: data.usd24hChange > 0
                              ? assetColor(context, 0xFFBDBDBD)
                              : data.usd24hChange < 0
                              ? assetColor(context, 0xFF777777)
                              : assetColor(context, 0xFF626262),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        visible ? _formatBalance(data.balance) : '••••••',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: assetColor(context, 0xFFF5F5F5),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        visible
                            ? (data.isUnpriced
                                  ? '—'
                                  : '\$${data.balanceUsd.toStringAsFixed(2)}')
                            : '••••••',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: assetColor(context, 0xFFA4A4A4),
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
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

String _marketPrice(double value) {
  if (!value.isFinite) return '0';
  return value
      .toStringAsFixed(8)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String _marketChange(double value) {
  final normalized = value.abs() < 0.01 ? 0 : value;
  return '${normalized > 0 ? '+' : ''}${normalized.toStringAsFixed(2)}%';
}

bool _showChange(String symbol, double value) =>
    !(symbol.toUpperCase() == 'USDT' && value.abs() < 0.01);

String _formatBalance(double value) {
  if (value == 0) return '0';
  return value
      .toStringAsFixed(8)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class _AssetData {
  const _AssetData({
    required this.symbol,
    this.chainCode = '',
    this.network = 'mainnet',
    required this.name,
    required this.balance,
    required this.usd,
    required this.balanceUsd,
    required this.usd24hChange,
    required this.icon,
    this.isToken = false,
    this.senderAddress = '',
    this.networkName = '',
    this.networkSymbol = '',
    this.networkIcon = '',
    this.decimals = 8,
    this.contractAddress,
    this.chainId,
    this.rpcUrl,
    this.earnPosition,
  });
  factory _AssetData.fromToken(
    TokenRecord token,
    Iterable<AddressRecord> records,
    Iterable<WalletAssetBalanceRecord> serverBalances,
    String icon,
  ) {
    final list = records.toList();
    final first = list.isEmpty ? null : list.first;
    final serverRecord = first == null
        ? null
        : _serverAssetRecord(
            serverBalances,
            token.code,
            first.symbol,
            first.address,
          );
    return _AssetData(
      symbol: _nativeAssetSymbol(token.code),
      chainCode: token.code,
      network: token.network.name,
      name: token.name,
      balance: list.fold<double>(0, (sum, item) => sum + item.balance),
      usd: token.usd,
      usd24hChange: token.usd24hChange,
      balanceUsd:
          list.fold<double>(0, (sum, item) => sum + item.balance) * token.usd,
      icon: icon,
      senderAddress: first?.address ?? '',
      networkName: first?.name.isNotEmpty == true ? first!.name : token.name,
      networkSymbol: _nativeAssetSymbol(token.code),
      decimals: first?.precision ?? 8,
      chainId: serverRecord?.chainId,
      rpcUrl: serverRecord?.rpcUrl,
    );
  }
  final String symbol, name, icon;
  final String chainCode, network;
  final double balance, usd, balanceUsd, usd24hChange;
  final bool isToken;
  final String senderAddress, networkName, networkSymbol;
  final String networkIcon;
  final int decimals;
  final String? contractAddress;
  final String? chainId;
  final String? rpcUrl;
  final EarnPosition? earnPosition;

  String get displaySymbol => walletAssetDisplaySymbol(
    chainCode: chainCode,
    symbol: symbol,
    isToken: isToken,
  );

  bool get isUnpriced => isToken && usd <= 0;
  bool get canTransfer => balance > 0 && senderAddress.trim().isNotEmpty;

  TransferFormAsset toTransferAsset() => TransferFormAsset(
    symbol: symbol,
    chainCode: chainCode.isEmpty ? symbol : chainCode,
    network: network,
    networkName: networkName.isEmpty ? name : networkName,
    networkSymbol: networkSymbol.isEmpty ? symbol : networkSymbol,
    senderAddress: senderAddress,
    balance: balance,
    decimals: decimals,
    primaryAsset: walletTokenLocalAsset(icon),
    primaryUrl: icon.startsWith('http') ? icon : null,
    isToken: isToken,
    contractAddress: contractAddress,
    chainId: chainId,
    rpcUrl: rpcUrl,
    secondaryAsset: networkIcon.isNotEmpty && !networkIcon.startsWith('http')
        ? (networkIcon.startsWith('assets/')
              ? networkIcon
              : 'assets/native_wallet/$networkIcon')
        : null,
    secondaryUrl: networkIcon.startsWith('http') ? networkIcon : null,
    usd: usd,
  );

  _AssetData copyWith({
    double? balance,
    double? usd,
    double? usd24hChange,
    double? balanceUsd,
    String? senderAddress,
    String? icon,
  }) => _AssetData(
    symbol: symbol,
    chainCode: chainCode,
    network: network,
    name: name,
    balance: balance ?? this.balance,
    icon: icon ?? this.icon,
    isToken: isToken,
    senderAddress: senderAddress ?? this.senderAddress,
    networkName: networkName,
    networkSymbol: networkSymbol,
    networkIcon: networkIcon,
    decimals: decimals,
    contractAddress: contractAddress,
    chainId: chainId,
    rpcUrl: rpcUrl,
    earnPosition: earnPosition,
    usd: usd ?? this.usd,
    usd24hChange: usd24hChange ?? this.usd24hChange,
    balanceUsd: balanceUsd ?? this.balanceUsd,
  );
}

WalletAssetBalanceRecord? _serverAssetRecord(
  Iterable<WalletAssetBalanceRecord> records,
  String chainCode,
  String symbol,
  String address, {
  String? contractAddress,
}) {
  final expectedSymbol = symbol.trim().toUpperCase();
  final expectedAddress = address.trim().toLowerCase();
  final expectedContract = contractAddress?.trim().toLowerCase() ?? '';
  for (final record in records) {
    final sameChain = walletChainCodesEquivalent(record.chainCode, chainCode);
    final recordContract = record.contractAddress?.trim().toLowerCase() ?? '';
    final sameAsset = expectedContract.isNotEmpty
        ? recordContract == expectedContract
        : record.symbol.trim().toUpperCase() == expectedSymbol;
    if (sameChain &&
        sameAsset &&
        record.address.trim().toLowerCase() == expectedAddress) {
      return record;
    }
  }
  return null;
}

String _nativeAssetSymbol(String code) {
  return walletNativeSymbolForChain(code);
}

bool _isEvmAssetChain(String code) {
  final normalized = canonicalWalletChainCode(code).toUpperCase();
  return normalized.startsWith('EVM:') ||
      const {'BSC', 'BSC_TESTNET'}.contains(normalized);
}
