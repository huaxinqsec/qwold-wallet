import 'dart:async';

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/nfc/platform/method_channel_wallet_nfc.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/onboarding/domain/launch_destination.dart';
import 'package:qwold/features/security/presentation/app_lock_gate.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class QwoldApp extends ConsumerStatefulWidget {
  const QwoldApp({super.key});

  @override
  ConsumerState<QwoldApp> createState() => _QwoldAppState();
}

class _QwoldAppState extends ConsumerState<QwoldApp>
    with WidgetsBindingObserver {
  bool _prewarmingCardPinUi = false;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_retryPendingRegistrationsOnLaunch());
    // Match AppApplication.sharedApiUtil: keep the SDK bridge warm before a
    // transfer page needs to build its first fee estimate.
    unawaited(_warmBlockchainSdk());
    unawaited(_preloadNetworkCatalog());
    unawaited(
      ref
          .read(localeControllerProvider.notifier)
          .load(ref.read(appPreferencesProvider)),
    );
    unawaited(
      ref
          .read(appThemeProvider.notifier)
          .load(ref.read(appPreferencesProvider)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_prewarmCardPinUi());
    });
  }

  Future<void> _preloadNetworkCatalog() async {
    try {
      await (await ref.read(networkCatalogRepositoryProvider.future)).load();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ref.exists(walletRegistrationServiceProvider)) {
      unawaited(ref.read(walletRegistrationServiceProvider).retryPending());
      ref.read(walletPushRegistrationProvider).start();
    }
  }

  Future<void> _retryPendingRegistrationsOnLaunch() async {
    try {
      final destination = await ref.read(launchDestinationProvider.future);
      if (!mounted || destination != LaunchDestination.wallet) return;
      await ref.read(walletRegistrationServiceProvider).retryPending();
      ref.read(walletPushRegistrationProvider).start();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Pending wallet registration retry failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _prewarmCardPinUi() async {
    if (!mounted) return;
    setState(() => _prewarmingCardPinUi = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) setState(() => _prewarmingCardPinUi = false);
  }

  Future<void> _warmBlockchainSdk() async {
    try {
      await ref.read(blockchainSdkTransportProvider).initialize();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Blockchain SDK startup warmup failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    ref.listen(localeControllerProvider, (_, locale) {
      final platform = ref.read(walletNfcPlatformProvider);
      if (platform case final MethodChannelWalletNfc methodChannelPlatform) {
        methodChannelPlatform.setLocale(locale);
      }
    });
    ref.listen(recoveryFinalizationProvider, (_, status) {
      if (status == RecoveryFinalizationStatus.failed) {
        final messenger = _messengerKey.currentState;
        final messageContext = _messengerKey.currentContext;
        if (messenger == null || messageContext == null) return;
        final strings = AppLocalizations.of(messageContext);
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.recoveryBackgroundFailed),
            duration: const Duration(days: 1),
            backgroundColor: const Color(0xFF292929),
            action: SnackBarAction(
              label: strings.recoveryBackgroundRetry,
              textColor: const Color(0xFFF5F5F5),
              onPressed: () =>
                  ref.read(recoveryFinalizationProvider.notifier).retry(),
            ),
          ),
        );
      } else if (status == RecoveryFinalizationStatus.running) {
        _messengerKey.currentState?.hideCurrentSnackBar();
      } else if (status == RecoveryFinalizationStatus.completed &&
          ref.exists(walletRegistrationServiceProvider)) {
        unawaited(ref.read(walletRegistrationServiceProvider).retryPending());
        ref.read(walletPushRegistrationProvider).start();
      }
    });
    ref.listen(creationFinalizationProvider, (_, status) {
      if (status == RecoveryFinalizationStatus.failed) {
        final messenger = _messengerKey.currentState;
        final messageContext = _messengerKey.currentContext;
        if (messenger == null || messageContext == null) return;
        final strings = AppLocalizations.of(messageContext);
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.creationBackgroundFailed),
            duration: const Duration(days: 1),
            backgroundColor: const Color(0xFF292929),
            action: SnackBarAction(
              label: strings.recoveryBackgroundRetry,
              textColor: const Color(0xFFF5F5F5),
              onPressed: () =>
                  ref.read(creationFinalizationProvider.notifier).retry(),
            ),
          ),
        );
      } else if (status == RecoveryFinalizationStatus.running) {
        _messengerKey.currentState?.hideCurrentSnackBar();
      } else if (status == RecoveryFinalizationStatus.completed &&
          ref.exists(walletRegistrationServiceProvider)) {
        unawaited(ref.read(walletRegistrationServiceProvider).retryPending());
        ref.read(walletPushRegistrationProvider).start();
      }
    });
    final router = ref.watch(appRouterProvider);
    final locale = ref.watch(localeControllerProvider);
    final themeChoice = ref.watch(appThemeProvider);
    final nfcPlatform = ref.read(walletNfcPlatformProvider);
    if (nfcPlatform case final MethodChannelWalletNfc methodChannelPlatform) {
      methodChannelPlatform.setLocale(locale);
    }

    return MaterialApp.router(
      title: 'Qwold',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      scaffoldMessengerKey: _messengerKey,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeChoice == AppThemeChoice.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      builder: (context, child) => ListenableBuilder(
        listenable: router.routeInformationProvider,
        builder: (context, _) {
          final path = router.routeInformationProvider.value.uri.path;
          final walletFlow =
              path == AppRoutes.wallet ||
              path == AppRoutes.wallets ||
              path == AppRoutes.receive ||
              path == AppRoutes.send ||
              path == AppRoutes.transferForm;
          return Theme(
            data: walletFlow && themeChoice == AppThemeChoice.light
                ? AppTheme.light
                : AppTheme.dark,
            child: AppLockGate(
              protected: walletFlow,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ?child,
                  if (_prewarmingCardPinUi)
                    const Offstage(
                      key: Key('cardPinUiPrewarm'),
                      child: ExcludeSemantics(
                        child: Material(
                          type: MaterialType.transparency,
                          child: WalletCardPinSheet(
                            newPin: true,
                            requestInitialFocus: false,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
