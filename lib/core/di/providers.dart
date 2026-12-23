import 'dart:async';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/data/repositories/recovery_repository.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/address_risk_client.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/network/zero_x_settler_registry_client.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/core/nfc/platform/method_channel_wallet_nfc.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/notifications/wallet_push_registration.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/core/wallet/wallet_session.dart';
import 'package:qwold/features/onboarding/application/wallet_setup_card_operation.dart';
import 'package:qwold/features/onboarding/domain/launch_destination.dart';
import 'package:qwold/features/wallet/application/wallet_balance_refresh_controller.dart';
import 'package:qwold/features/wallet/data/network_catalog_repository.dart';
import 'package:qwold/features/wallet/domain/post_transfer_refresh.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:qwold/core/wallet/wallet_session.dart';

class MarketQuotesController extends Notifier<Map<String, Object?>> {
  @override
  Map<String, Object?> build() => const {};

  void apply(Map<String, Object?> quotes, bool replace) {
    state = {if (!replace) ...state, ...quotes};
  }
}

final marketQuotesProvider =
    NotifierProvider<MarketQuotesController, Map<String, Object?>>(
      MarketQuotesController.new,
    );

class WalletBalanceVersionController extends Notifier<int> {
  @override
  int build() => 0;

  void notifyChanged() => state++;

  void notifyWalletChanged(String walletId, String network) {
    final active = ref.read(activeWalletProvider).value;
    if (active?.id == walletId &&
        ref.read(walletNetworkProvider).name == network &&
        !ref.read(walletSessionProvider).changing) {
      state++;
    }
  }
}

final walletBalanceVersionProvider =
    NotifierProvider<WalletBalanceVersionController, int>(
      WalletBalanceVersionController.new,
    );

final appConfigProvider = Provider<AppConfig>((ref) {
  final base = AppConfig.fromEnvironment();
  final network = ref.watch(walletNetworkProvider);
  return AppConfig(
    environment: base.environment,
    apiBaseUri: base.apiBaseUri,
    network: network.name,
  );
});

class WalletNetworkController extends Notifier<WalletNetwork> {
  // Published apps start on mainnet, regardless of a previous testnet preference.
  @override
  WalletNetwork build() => WalletNetwork.mainnet;

  Future<void> select(WalletNetwork network) async {
    if (state == network) return;
    ref.read(walletSessionProvider.notifier).ensureCanChange();
    await ref.read(networkSelectionRepositoryProvider).select(network);
    state = network;
  }
}

final walletNetworkProvider =
    NotifierProvider<WalletNetworkController, WalletNetwork>(
      WalletNetworkController.new,
    );

final secureStorageProvider = Provider<SecureStorage>((ref) {
  return MethodChannelSecureStorage();
});

final appPreferencesProvider = Provider<AppPreferences>((ref) {
  return AppPreferences();
});

enum AppThemeChoice { dark, light }

class AppThemeController extends Notifier<AppThemeChoice> {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;

  Future<void> load(AppPreferences preferences) async {
    final value = await preferences.getString(AppPreferenceKeys.appTheme);
    if (value == null) return;
    state = value == 'light' ? AppThemeChoice.light : AppThemeChoice.dark;
  }

  Future<void> select(AppThemeChoice choice, AppPreferences preferences) async {
    state = choice;
    await preferences.setString(
      AppPreferenceKeys.appTheme,
      choice == AppThemeChoice.light ? 'light' : 'dark',
    );
  }
}

final appThemeProvider = NotifierProvider<AppThemeController, AppThemeChoice>(
  AppThemeController.new,
);

final walletDatabaseProvider = FutureProvider<WalletDatabase>((ref) async {
  final database = await WalletDatabase.open();
  final repository = WalletRepository(database.database);
  for (final wallet in await repository.list(includeDeleting: true)) {
    if (!wallet.isDeleting) continue;
    await ref
        .read(secureStorageProvider)
        .delete('wallet-secrets-v1:${wallet.id}');
    await ref
        .read(secureStorageProvider)
        .delete('receive-baseline-v1:${wallet.id}');
    await ref
        .read(secureStorageProvider)
        .delete('receive-entries-v2:${wallet.id}');
    await RecoveryRepository(
      database.database,
      ref.read(secureStorageProvider),
    ).deleteWalletSecrets(wallet.id);
    await repository.removeLocalData(wallet.id);
  }
  debugPrint('WalletDatabase opened');
  return database;
});

final walletRepositoryProvider = FutureProvider<WalletRepository>((ref) async {
  final holder = await ref.watch(walletDatabaseProvider.future);
  return WalletRepository(holder.database);
});

final currentAccountRepositoryProvider =
    FutureProvider<CurrentAccountRepository>((ref) async {
      return CurrentAccountRepository(
        await ref.watch(walletRepositoryProvider.future),
      );
    });

final networkSelectionRepositoryProvider = Provider<NetworkSelectionRepository>(
  (ref) {
    return NetworkSelectionRepository(ref.watch(appPreferencesProvider));
  },
);

final tokenRepositoryProvider = FutureProvider<TokenRepository>((ref) async {
  final holder = await ref.watch(walletDatabaseProvider.future);
  return TokenRepository(holder.database);
});

final addressRepositoryProvider = FutureProvider<AddressRepository>((
  ref,
) async {
  final holder = await ref.watch(walletDatabaseProvider.future);
  return AddressRepository(holder.database);
});

final cacheRepositoryProvider = FutureProvider<CacheRepository>((ref) async {
  final holder = await ref.watch(walletDatabaseProvider.future);
  return CacheRepository(holder.database);
});

final networkCatalogRepositoryProvider =
    FutureProvider<NetworkCatalogRepository>((ref) async {
      return NetworkCatalogRepository(
        await ref.watch(cacheRepositoryProvider.future),
        ref.watch(appConfigProvider),
      );
    });

final recoveryRepositoryProvider = FutureProvider<RecoveryRepository>((
  ref,
) async {
  final holder = await ref.watch(walletDatabaseProvider.future);
  return RecoveryRepository(holder.database, ref.watch(secureStorageProvider));
});

final walletNfcPlatformProvider = Provider<WalletNfcPlatform>((ref) {
  return MethodChannelWalletNfc();
});

final blockchainSdkTransportProvider = Provider<BlockchainSdkTransport>((ref) {
  final transport = WebViewBlockchainSdkTransport(
    serverBaseUri: ref.watch(
      appConfigProvider.select((config) => config.apiBaseUri),
    ),
  );
  ref.onDispose(() => unawaited(transport.dispose()));
  return transport;
});

final blockchainSdkApiProvider = Provider<BlockchainSdkApi>((ref) {
  return BlockchainSdkApi(ref.watch(blockchainSdkTransportProvider));
});

final walletServerBuildClientProvider = Provider<WalletServerBuildClient>((
  ref,
) {
  return WalletServerBuildClient(
    baseUri: ref.watch(appConfigProvider).apiBaseUri,
  );
});

final addressRiskClientProvider = Provider<AddressRiskClient>((ref) {
  return AddressRiskClient(baseUri: ref.watch(appConfigProvider).apiBaseUri);
});

final zeroXSwapClientProvider = Provider<ZeroXSwapClient>((ref) {
  return ZeroXSwapClient(baseUri: ref.watch(appConfigProvider).apiBaseUri);
});

final zeroXSettlerRegistryClientProvider = Provider<ZeroXSettlerRegistryClient>(
  (ref) => const ZeroXSettlerRegistryClient(),
);

final walletRegistrationServiceProvider = Provider<WalletRegistrationService>((
  ref,
) {
  return WalletRegistrationService(
    ref.watch(cacheRepositoryProvider.future),
    HttpWalletAddressSyncClient(ref.watch(appConfigProvider)),
  );
});

// Both HTTP bootstrap and WS updates use this queue and reject older records.
final walletBalanceApplyProvider =
    Provider<
      Future<void> Function(String, String, List<WalletAssetBalanceRecord>)
    >((ref) {
      return (walletId, network, balances) {
        if (network != 'mainnet' && network != 'testnet') {
          return Future<void>.value();
        }
        return ref.read(walletBalanceWriteQueueProvider).enqueue(() async {
          final db = await ref.read(walletDatabaseProvider.future);
          if (!await walletCanWrite(db.database, walletId)) return;
          final repository = AddressRepository(db.database);
          final selectedNetwork = network.toLowerCase() == 'mainnet'
              ? WalletNetwork.mainnet
              : WalletNetwork.testnet;
          final cache = CacheRepository(db.database);
          final cacheKey =
              'wallet_balance_summary:$walletId:${selectedNetwork.name}';
          final cached = await cache.get(cacheKey);
          final existing = cached is Map<Object?, Object?>
              ? (cached['balances'] is List
                    ? (cached['balances'] as List)
                          .whereType<Map<Object?, Object?>>()
                          .map(
                            (item) => WalletAssetBalanceRecord.fromJson(
                              Map<String, Object?>.from(item),
                            ),
                          )
                          .toList(growable: false)
                    : const <WalletAssetBalanceRecord>[])
              : const <WalletAssetBalanceRecord>[];
          final addresses = await repository.listForWallet(
            walletId,
            network: selectedNetwork,
          );
          final fresh = balances
              .where(
                (record) =>
                    record.network == network &&
                    addresses.any(
                      (a) =>
                          a.address == record.address ||
                          (a.address.startsWith('0x') &&
                              a.address.toLowerCase() ==
                                  record.address.toLowerCase()),
                    ) &&
                    !existing.any(
                      (old) =>
                          old.chainCode == record.chainCode &&
                          old.address == record.address &&
                          old.contractAddress == record.contractAddress &&
                          old.symbol == record.symbol &&
                          (old.lastSuccessTime ?? 0) >
                              (record.lastSuccessTime ?? 0),
                    ),
              )
              .toList();
          for (final record in fresh) {
            await repository.upsertServerAsset(
              walletId,
              selectedNetwork,
              record,
            );
            await repository.applyRealtimeBalance(
              walletId,
              selectedNetwork,
              record,
            );
          }
          final merged = mergePostTransferAssetBalances(
            existing: existing,
            refreshed: fresh,
          );
          await cache.put(cacheKey, {
            'balances': merged.map(_cacheBalanceRecord).toList(growable: false),
            if (cached is Map<Object?, Object?> && cached['totalUsd'] != null)
              'totalUsd': cached['totalUsd'],
          });
          if (ref.mounted) {
            ref
                .read(walletBalanceVersionProvider.notifier)
                .notifyWalletChanged(walletId, network);
          }
        });
      };
    });

class WalletBalanceWriteQueue {
  Future<void> _pending = Future<void>.value();
  Future<void> enqueue(Future<void> Function() work) {
    final next = _pending.then((_) => work());
    _pending = next.catchError((Object error, StackTrace stack) {
      AppLogger.error(
        'Wallet balance synchronization failed',
        error: error,
        stackTrace: stack,
      );
    });
    return _pending;
  }
}

final walletBalanceWriteQueueProvider = Provider(
  (ref) => WalletBalanceWriteQueue(),
);
final walletBalanceCompletionProvider =
    Provider<Future<void> Function(String, String, Map<String, Object?>)>((
      ref,
    ) {
      return (walletId, network, job) {
        final generation = ref.read(walletSessionProvider).generation;
        return ref.read(walletBalanceWriteQueueProvider).enqueue(() async {
          if (!ref.mounted ||
              ref.read(walletSessionProvider).generation != generation) {
            return;
          }
          ref
              .read(walletBalanceRefreshJobsProvider.notifier)
              .apply(walletId, network, job);
          AppLogger.info(
            'Wallet balance refresh completed',
            context: {
              'walletId': walletId,
              'network': network,
              'jobId': job['jobId'],
              'status': job['status'],
              if (job['error'] != null) 'error': job['error'],
            },
          );
        });
      };
    });

final realtimeWebSocketClientProvider = Provider<RealtimeWebSocketClient>((
  ref,
) {
  final client = RealtimeWebSocketClient(
    config: ref.watch(appConfigProvider),
    walletContextProvider: () => null,
    onMarketQuotes: (quotes, replace) {
      ref.read(marketQuotesProvider.notifier).apply(quotes, replace);
    },
    onWalletBalances: (_, walletId, network, _, balances) {
      unawaited(
        ref.read(walletBalanceApplyProvider)(walletId, network, balances),
      );
    },
    onWalletRefreshCompleted: (walletId, network, job) {
      unawaited(
        ref.read(walletBalanceCompletionProvider)(walletId, network, job),
      );
    },
  );
  ref.onDispose(client.disconnect);
  return client;
});

Map<String, Object?> _cacheBalanceRecord(WalletAssetBalanceRecord record) => {
  'chainCode': record.chainCode,
  'network': record.network,
  'address': record.address,
  'assetType': record.assetType,
  'symbol': record.symbol,
  'balance': record.balance,
  'status': record.status,
  if (record.name != null) 'name': record.name,
  if (record.contractAddress != null) 'contractAddress': record.contractAddress,
  if (record.chainId != null) 'chainId': record.chainId,
  if (record.rpcUrl != null) 'rpcUrl': record.rpcUrl,
  if (record.isUtxo != null) 'isUtxo': record.isUtxo,
  if (record.tokenType != null) 'tokenType': record.tokenType,
  if (record.decimals != null) 'decimals': record.decimals,
  if (record.rawBalance != null) 'rawBalance': record.rawBalance,
  if (record.icon != null) 'icon': record.icon,
  if (record.lastSuccessTime != null) 'lastSuccessTime': record.lastSuccessTime,
};

final walletSetupCardOperationProvider = Provider<WalletSetupCardOperation>((
  ref,
) {
  return CompleteWalletSetupCardOperation(
    ref.watch(walletNfcPlatformProvider),
    ref.watch(secureStorageProvider),
    ref.watch(walletRepositoryProvider.future),
    ref.watch(cacheRepositoryProvider.future),
    ref.watch(blockchainSdkApiProvider),
    ref.watch(walletRegistrationServiceProvider),
    currentNetwork: () => ref.read(walletNetworkProvider),
    onWalletActivated: () =>
        ref.read(walletSessionProvider.notifier).activated(),
  );
});

final launchDestinationProvider = FutureProvider<LaunchDestination>((
  ref,
) async {
  final preferences = ref.read(appPreferencesProvider);
  final termsAccepted =
      await preferences.getBool(AppPreferenceKeys.termsAccepted) ?? false;
  if (!termsAccepted) return LaunchDestination.terms;

  final privacyAccepted =
      await preferences.getBool(AppPreferenceKeys.privacyAccepted) ?? false;
  if (!privacyAccepted) return LaunchDestination.privacy;

  // Only open the wallet database after the lightweight onboarding checks pass.
  final wallets = await ref.watch(walletRepositoryProvider.future);
  return LaunchDestinationResolver(
    readTermsAccepted: () async => true,
    readPrivacyAccepted: () async => true,
    hasCurrentWallet: () async => await wallets.getCurrent() != null,
  ).resolve();
});

class LocaleController extends Notifier<Locale?> {
  @override
  Locale? build() => null;

  void select(Locale? locale) {
    state = locale;
  }

  Future<void> load(AppPreferences preferences) async {
    final source = await preferences.getString(
      AppPreferenceKeys.languageSource,
    );
    if (source != AppPreferenceKeys.languageSourceUser) return;
    final value = await preferences.getString(
      AppPreferenceKeys.selectedLanguage,
    );
    if (value == null || value.isEmpty) return;
    final locale = localeForLanguage(value);
    if (locale != null) select(locale);
  }

  static Locale? localeForLanguage(String value) => switch (value) {
    'en' => const Locale('en'),
    'zh-TW' => const Locale('zh', 'TW'),
    'zh' || 'zh-CN' => const Locale('zh'),
    _ => null,
  };
}

final localeControllerProvider = NotifierProvider<LocaleController, Locale?>(
  LocaleController.new,
);

final walletPushRegistrationProvider = Provider<WalletPushRegistration>((ref) {
  final service = WalletPushRegistration(
    ref.watch(walletRepositoryProvider.future),
    HttpWalletAddressSyncClient(ref.read(appConfigProvider)),
  );
  ref.onDispose(service.dispose);
  return service;
});
