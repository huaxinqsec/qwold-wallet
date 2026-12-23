import 'dart:async';

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/features/onboarding/application/recovery_finalization.dart';
import 'package:qwold/features/onboarding/application/wallet_setup_card_operation.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/features/onboarding/presentation/create_wallet_screen.dart';
import 'package:qwold/features/onboarding/presentation/recover_wallet_screen.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class WalletSetupScreen extends ConsumerStatefulWidget {
  const WalletSetupScreen({required this.kind, super.key});

  final WalletSetupKind kind;

  @override
  ConsumerState<WalletSetupScreen> createState() => _WalletSetupScreenState();
}

class _WalletSetupScreenState extends WalletBoundState<WalletSetupScreen> {
  @override
  bool get locksWalletSession => true;

  late final WalletSetupController _flow;
  bool _confirmingCreationPin = false;
  bool _scanSucceeded = false;

  @override
  void initState() {
    super.initState();
    _flow = WalletSetupController(widget.kind);
    unawaited(
      ref.read(blockchainSdkTransportProvider).initialize().catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        debugPrint('Blockchain SDK prewarm failed: $error');
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _flow.state;
    if (widget.kind == WalletSetupKind.creation) {
      return CreateWalletScreen(
        state: state,
        onBack: _goBack,
        onConfirmPin: _confirmCreationPin,
        onScan: _scanCard,
        scanSucceeded: () => _scanSucceeded,
        onCancelScan: _cancelScan,
        onComplete: _complete,
      );
    }
    final recovery = RecoverWalletScreen(
      state: state,
      replacesLostCard: widget.kind == WalletSetupKind.lostCardRecovery,
      onBack: _goBack,
      onConfirmPin: _confirmRecoveryPin,
      onScan: _scanCard,
      scanSucceeded: () => _scanSucceeded,
      onCancelScan: _cancelScan,
      onComplete: _complete,
      onSkipThirdCard: _skipThirdCard,
    );
    return widget.kind == WalletSetupKind.lostCardRecovery
        ? RecoveryThemeScope(child: recovery)
        : recovery;
  }

  Future<void> _skipThirdCard() async {
    final operation = ref.read(walletSetupCardOperationProvider);
    if (operation is WalletRecoveryCardOperation) {
      await (operation as WalletRecoveryCardOperation).skipThirdCard();
    }
    if (!mounted) return;
    setState(_flow.skipThirdCard);
    _startRecoveryFinalization(operation);
  }

  void _startRecoveryFinalization(WalletSetupCardOperation operation) {
    if (operation is WalletRecoveryFinalizationOperation) {
      ref
          .read(recoveryFinalizationProvider.notifier)
          .start(
            (operation as WalletRecoveryFinalizationOperation)
                .prepareRecoveryFinalization(),
          );
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.welcome);
    }
  }

  Future<void> _confirmCreationPin(String pin) async {
    if (_confirmingCreationPin) throw StateError('Password setup is active.');
    _confirmingCreationPin = true;
    try {
      final operation = ref.read(walletSetupCardOperationProvider);
      if (operation is WalletCreationCardOperation) {
        await (operation as WalletCreationCardOperation).configurePin(pin);
      }
      if (!mounted) return;
      setState(() => _flow.confirmPin(pin, pin));
    } finally {
      _confirmingCreationPin = false;
    }
  }

  Future<void> _confirmRecoveryPin(String pin) async {
    final operation = ref.read(walletSetupCardOperationProvider);
    if (operation is WalletRecoveryCardOperation) {
      await (operation as WalletRecoveryCardOperation).configureRecoveryPin(
        pin,
      );
    }
    if (!mounted) return;
    setState(() => _flow.confirmRecoveryPin(pin));
  }

  void _complete() {
    final registrationService = ref.exists(walletRegistrationServiceProvider)
        ? ref.read(walletRegistrationServiceProvider)
        : null;
    if (widget.kind == WalletSetupKind.lostCardRecovery && context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.wallet);
    }
    if (registrationService != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(registrationService.retryPending());
      });
    }
  }

  Future<void> _scanCard(void Function() onCardDetected) async {
    _scanSucceeded = false;
    final operation = ref.read(walletSetupCardOperationProvider);
    if (operation is WalletCardDetectionListener) {
      (operation as WalletCardDetectionListener).onCardDetected =
          onCardDetected;
    }
    setState(_flow.beginCardOperation);
    try {
      final cardId = await operation.process(widget.kind, _flow.state.step);
      if (!mounted) return;
      final creationOperation = operation is WalletCreationCardOperation
          ? operation as WalletCreationCardOperation
          : null;
      setState(() {
        final cardIndex = operation is WalletCardIndexListener
            ? (operation as WalletCardIndexListener).lastCardIndex
            : null;
        _flow.cardSucceeded(cardId, cardIndex: cardIndex);
        if (creationOperation != null) {
          final resume = creationOperation.takeResumeAfterCardOne();
          if (resume != null) {
            _flow.restore(step: resume.step, cardIds: resume.cardIds);
          }
        }
      });
      _scanSucceeded = _flow.state.issue == null;
      if (_scanSucceeded && _flow.state.isComplete) {
        if (widget.kind == WalletSetupKind.creation) {
          if (operation is WalletCreationFinalizationOperation) {
            ref
                .read(creationFinalizationProvider.notifier)
                .start(
                  (operation as WalletCreationFinalizationOperation)
                      .prepareCreationFinalization(),
                );
          }
        } else {
          _startRecoveryFinalization(operation);
        }
      }
    } on WalletSetupException catch (error) {
      debugPrint('Wallet setup failed: ${error.issue}; cause=${error.cause}');
      if (!mounted) return;
      setState(() {
        if (error.issue == WalletSetupIssue.cancelled) {
          _flow.cardCancelled();
        } else {
          _flow.cardFailed(error.issue);
        }
      });
    } on Object catch (error, stackTrace) {
      AppLogger.error(
        'Wallet setup card operation failed',
        error: error,
        stackTrace: stackTrace,
        context: {'kind': widget.kind.name, 'step': _flow.state.step.name},
      );
      if (!mounted) return;
      setState(() => _flow.cardFailed(WalletSetupIssue.operationFailed));
    } finally {
      if (operation is WalletCardDetectionListener) {
        (operation as WalletCardDetectionListener).onCardDetected = null;
      }
    }
  }

  Future<void> _cancelScan() async {
    final operation = ref.read(walletSetupCardOperationProvider);
    if (operation is CancellableWalletCardOperation) {
      await (operation as CancellableWalletCardOperation).cancel();
    }
  }
}
