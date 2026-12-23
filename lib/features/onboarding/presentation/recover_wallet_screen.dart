import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/card_tap_icon.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/success_celebration.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'recovery_hardware_visual.dart';
import 'recovery_password_sheet.dart';

class RecoverWalletScreen extends StatefulWidget {
  const RecoverWalletScreen({
    required this.state,
    required this.replacesLostCard,
    required this.onBack,
    required this.onConfirmPin,
    required this.onScan,
    required this.onCancelScan,
    required this.onComplete,
    this.scanSucceeded,
    this.onSkipThirdCard = _noopSkip,
    super.key,
  });

  final WalletSetupState state;
  final bool replacesLostCard;
  final VoidCallback onBack;
  final Future<void> Function(String) onConfirmPin;
  final Future<void> Function(void Function() onCardDetected) onScan;
  final Future<void> Function() onCancelScan;
  final VoidCallback onComplete;
  final bool Function()? scanSucceeded;
  final Future<void> Function() onSkipThirdCard;

  static Future<void> _noopSkip() async {}

  @override
  State<RecoverWalletScreen> createState() => _RecoverWalletScreenState();
}

class _RecoverWalletScreenState extends State<RecoverWalletScreen> {
  final _scroll = ScrollController();
  WalletSetupIssue? _shownWrongCardIssue;
  bool _passwordSheetOpen = false;
  bool _actionRunning = false;
  bool _actionFailed = false;

  WalletSetupState get state => widget.state;
  bool get _isPassword =>
      state.step == WalletSetupStep.setRecoveryPin ||
      state.step == WalletSetupStep.enterPin;
  bool get _canSkip =>
      !widget.replacesLostCard &&
      (state.step == WalletSetupStep.rotateCardTwo ||
          state.step == WalletSetupStep.rotateCardThree);
  bool get _busy => state.busy || _actionRunning;

  @override
  void initState() {
    super.initState();
    _schedulePasswordSheet();
    _showWrongCardTipIfNeeded();
  }

  @override
  void didUpdateWidget(RecoverWalletScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.step != state.step) {
      _actionFailed = false;
      _schedulePasswordSheet();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    if (oldWidget.state.issue != state.issue ||
        oldWidget.state.step != state.step) {
      _showWrongCardTipIfNeeded();
    }
  }

  void _showWrongCardTipIfNeeded() {
    final issue = state.issue;
    if (!_isWrongCardIssue(issue)) {
      _shownWrongCardIssue = null;
      return;
    }
    if (_shownWrongCardIssue == issue) return;
    _shownWrongCardIssue = issue;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && state.issue == issue) {
        WalletTopTip.showError(
          context,
          AppLocalizations.of(context).recoveryWrongCardTip,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final updating = _stepNumber(state.step) >= 4 && !state.isComplete;
    final next = _nextStepLabel(strings, state.step);
    final issue = state.issue;
    return SuccessCelebration(
      celebrate: state.isComplete,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (recoveryLight(context)
                    ? SystemUiOverlayStyle.dark
                    : SystemUiOverlayStyle.light)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: recoveryColor(context, 0xFF0B0B0B),
                  systemNavigationBarIconBrightness: recoveryLight(context)
                      ? Brightness.dark
                      : Brightness.light,
                ),
        child: PopScope(
          canPop: Navigator.of(context).canPop() && !_busy,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !_busy) widget.onBack();
          },
          child: WalletPageScaffold(
            backgroundColor: recoveryColor(context, 0xFF0B0B0B),
            topBar: ConstrainedBox(
              key: const Key('recoveryTopBar'),
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('walletBackButton'),
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onPressed: _busy ? null : widget.onBack,
                      icon: Icon(
                        Icons.arrow_back,
                        size: 22,
                        color: recoveryColor(context, 0xFFA4A4A4),
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        widget.replacesLostCard
                            ? strings.settingsRecoverLostCard
                            : strings.recoveryPageTitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: recoveryColor(context, 0xFFF5F5F5),
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
            ),
            body: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _RecoveryProgress(state: state),
                            const SizedBox(height: 32),
                            Semantics(
                              liveRegion: true,
                              header: true,
                              child: Text(
                                state.isComplete
                                    ? strings.recoveryCompleteTitle
                                    : _title(
                                        strings,
                                        state.step,
                                        widget.replacesLostCard,
                                      ),
                                key: const Key('recoveryStepTitle'),
                                style: TextStyle(
                                  color: recoveryColor(context, 0xFFF5F5F5),
                                  fontSize: 24,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _description(
                                strings,
                                state.step,
                                widget.replacesLostCard,
                              ),
                              style: TextStyle(
                                color: recoveryColor(context, 0xFFA4A4A4),
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 24),
                            RecoveryHardwareVisual(
                              key: ValueKey(
                                'recoveryVisual-${state.step.name}',
                              ),
                              mode: state.isComplete
                                  ? RecoveryVisualMode.complete
                                  : _isPassword
                                  ? RecoveryVisualMode.password
                                  : updating
                                  ? RecoveryVisualMode.update
                                  : RecoveryVisualMode.scan,
                              busy: state.busy,
                            ),
                            const SizedBox(height: 16),
                            Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (state.isComplete || _isPassword)
                                    Icon(
                                      state.isComplete
                                          ? Icons.check_circle_outline
                                          : Icons.lock_outline,
                                      color: recoveryColor(context, 0xFFA4A4A4),
                                      size: 16,
                                    )
                                  else
                                    CardTapIcon(
                                      color: recoveryColor(context, 0xFFA4A4A4),
                                      size: 16,
                                    ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      state.isComplete
                                          ? strings.recoveryPageDoneShort
                                          : _isPassword
                                          ? strings.recoveryPhasePassword
                                          : state.busy
                                          ? strings.recoveryKeepCardStill
                                          : strings.recoveryReadyToScan,
                                      style: TextStyle(
                                        color: recoveryColor(
                                          context,
                                          0xFFA4A4A4,
                                        ),
                                        fontSize: 12,
                                        letterSpacing: .3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 32),
                            if (!_isPassword &&
                                !state.isComplete &&
                                (updating ||
                                    (widget.replacesLostCard &&
                                        state.step ==
                                            WalletSetupStep
                                                .authorizeCardOne))) ...[
                              Divider(
                                height: 1,
                                color: recoveryColor(context, 0xFF292929),
                              ),
                              const SizedBox(height: 20),
                              _SecurityNote(
                                text: updating
                                    ? strings.recoveryPageSecondTouchNote
                                    : strings.recoveryPageReplaceOverview,
                              ),
                            ],
                            if (issue != null || _actionFailed) ...[
                              const SizedBox(height: 24),
                              Semantics(
                                liveRegion: true,
                                child: Container(
                                  key: const Key('recoveryIssue'),
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: recoveryColor(context, 0xFF181818),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: recoveryColor(context, 0xFF3A3A3A),
                                    ),
                                  ),
                                  child: _SecurityNote(
                                    icon: Icons.info_outline,
                                    text: issue == null
                                        ? strings.recoveryActionFailed
                                        : _issueText(strings, state, issue),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: recoveryColor(context, 0xFF0B0B0B),
                    border: Border(
                      top: BorderSide(
                        color: recoveryColor(context, 0xFF222222),
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _RecoveryActionButton(
                            key: Key(
                              _isPassword
                                  ? 'openRecoveryPasswordButton'
                                  : 'scanCardButton',
                            ),
                            label: _isPassword
                                ? strings.recoveryPhasePassword
                                : state.isComplete
                                ? (widget.replacesLostCard
                                      ? strings.recoveryPageClose
                                      : strings.recoveryPageSuccess)
                                : issue != null
                                ? strings.recoveryRetry
                                : strings.recoveryPageScanStep(
                                    _stepNumber(state.step),
                                  ),
                            icon: _isPassword
                                ? const Icon(Icons.lock_outline, size: 20)
                                : state.isComplete
                                ? const Icon(Icons.arrow_forward, size: 20)
                                : const CardTapIcon(),
                            busy: _busy,
                            onPressed: !_busy
                                ? (_isPassword
                                      ? _openPasswordSheet
                                      : _handleAction)
                                : null,
                          ),
                          if (_canSkip)
                            TextButton(
                              key: const Key('recoverySkipThirdCard'),
                              onPressed: _busy ? null : _confirmSkipThirdCard,
                              style: TextButton.styleFrom(
                                foregroundColor: recoveryColor(
                                  context,
                                  0xFFA4A4A4,
                                ),
                                minimumSize: const Size(44, 44),
                              ),
                              child: Text(
                                strings.recoveryPageSkipThirdCard,
                                textAlign: TextAlign.center,
                              ),
                            )
                          else if (next != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              strings.recoveryNextStep(next),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: recoveryColor(context, 0xFFA4A4A4),
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmSkipThirdCard() async {
    if (_busy) return;
    final strings = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: recoveryColor(context, 0xFF181818),
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: recoveryColor(context, 0xFFF5F5F5),
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(
          color: recoveryColor(context, 0xFFA4A4A4),
          fontSize: 14,
          height: 1.6,
        ),
        title: Text(strings.recoveryPageSkipThirdCardTitle),
        content: Text(strings.recoveryPageSkipThirdCardWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              foregroundColor: recoveryColor(context, 0xFFA4A4A4),
            ),
            child: Text(strings.nfcScanSheetCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: recoveryLight(context)
                  ? const Color(0xFF000000)
                  : recoveryColor(context, 0xFFF5F5F5),
            ),
            child: Text(strings.recoveryPageSkipThirdCardConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _actionRunning = true;
      _actionFailed = false;
    });
    try {
      await widget.onSkipThirdCard();
    } on Object {
      if (mounted) setState(() => _actionFailed = true);
    } finally {
      if (mounted) setState(() => _actionRunning = false);
    }
  }

  Future<void> _handleAction() async {
    if (_busy) return;
    if (state.isComplete) {
      widget.onComplete();
      return;
    }
    if (_isPassword) {
      await _openPasswordSheet();
      return;
    }
    setState(() {
      _actionRunning = true;
      _actionFailed = false;
    });
    try {
      final strings = AppLocalizations.of(context);
      await showNfcScanBottomSheet(
        context: context,
        title: strings.nfcScanSheetTitle,
        hint: strings.recoveryPageScanHint(
          _stepNumber(state.step),
          _title(strings, state.step, widget.replacesLostCard),
          _description(strings, state.step, widget.replacesLostCard),
        ),
        cancelLabel: strings.nfcScanSheetCancel,
        operation: widget.onScan,
        operationSucceeded: widget.scanSucceeded,
        onCancel: widget.onCancelScan,
        // Keep iOS card I/O visually consistent with wallet creation: once
        // Core NFC detects the card, show the native processing overlay while
        // the remaining APDU/recovery work completes.
        showIosProcessingOverlay: true,
      );
    } on Object {
      if (mounted) setState(() => _actionFailed = true);
    } finally {
      if (mounted) {
        setState(() => _actionRunning = false);
        _schedulePasswordSheet();
      }
    }
  }

  void _schedulePasswordSheet() {
    if (!_isPassword) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isPassword && !_busy && !_passwordSheetOpen) {
        _openPasswordSheet();
      }
    });
  }

  Future<void> _openPasswordSheet() async {
    if (_passwordSheetOpen || _busy || !_isPassword) return;
    _passwordSheetOpen = true;
    try {
      final saved = await showRecoveryPasswordSheet(
        context: context,
        onConfirm: widget.onConfirmPin,
      );
      if (saved && mounted && state.step == WalletSetupStep.authorizeCardTwo) {
        await _handleAction();
      }
    } finally {
      _passwordSheetOpen = false;
    }
  }
}

class _RecoveryProgress extends StatelessWidget {
  const _RecoveryProgress({required this.state});
  final WalletSetupState state;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final current = _stepNumber(state.step);
    final completed = _completedStepCount(state.step);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final labels = [
      strings.recoveryPhaseRead,
      strings.recoveryPhasePassword,
      strings.recoveryPhaseRestore,
      strings.recoveryPhaseUpdate,
      strings.recoveryPhaseFinish,
    ];
    return Semantics(
      label: state.isComplete
          ? strings.recoveryPageDoneShort
          : strings.recoveryPageStepCounter(current),
      child: Column(
        key: const Key('recoveryProgress'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.recoveryProtocol,
                  style: TextStyle(
                    color: recoveryColor(context, 0xFFA4A4A4),
                    fontSize: 10,
                    letterSpacing: 1.8,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                state.isComplete
                    ? '05 / 05'
                    : '${current.toString().padLeft(2, '0')} / 05',
                style: TextStyle(
                  color: recoveryColor(context, 0xFFF5F5F5),
                  fontSize: 13,

                  letterSpacing: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 1; i <= 5; i++) ...[
                if (i > 1) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    key: Key('recoveryProgressStep-$i'),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= completed
                          ? recoveryColor(context, 0xFFF5F5F5)
                          : i == current
                          ? recoveryColor(context, 0xFF626262)
                          : recoveryColor(context, 0xFF222222),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 1; i <= 5; i++) ...[
                if (i > 1) const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (i <= completed)
                        Icon(
                          Icons.check,
                          size: 13,
                          color: recoveryColor(context, 0xFFA4A4A4),
                        )
                      else
                        Text(
                          i.toString().padLeft(2, '0'),
                          style: TextStyle(
                            color: i == current
                                ? recoveryColor(context, 0xFFF5F5F5)
                                : recoveryColor(context, 0xFF626262),
                            fontSize: 10,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        labels[i - 1],
                        style: TextStyle(
                          color: i == current && !state.isComplete
                              ? recoveryColor(context, 0xFFF5F5F5)
                              : recoveryColor(context, 0xFFA4A4A4),
                          fontSize: 10,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SecurityNote extends StatelessWidget {
  const _SecurityNote({required this.text, this.icon = Icons.shield_outlined});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 17, color: recoveryColor(context, 0xFFA4A4A4)),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            color: recoveryColor(context, 0xFFA4A4A4),
            fontSize: 12,
            height: 1.6,
          ),
        ),
      ),
    ],
  );
}

class _RecoveryActionButton extends StatelessWidget {
  const _RecoveryActionButton({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
    super.key,
  });
  final String label;
  final Widget icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: recoveryColor(context, 0xFF1A1A1A),
        foregroundColor: recoveryLight(context)
            ? Colors.white
            : recoveryColor(context, 0xFFF5F5F5),
        disabledBackgroundColor: recoveryColor(context, 0xFF111111),
        disabledForegroundColor: recoveryColor(context, 0xFF626262),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: recoveryColor(context, 0xFF292929)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                color: recoveryLight(context)
                    ? Colors.white
                    : recoveryColor(context, 0xFFA4A4A4),
                strokeWidth: 1.5,
              ),
            )
          else
            icon,
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

bool _isWrongCardIssue(WalletSetupIssue? issue) =>
    issue == WalletSetupIssue.duplicateCard ||
    issue == WalletSetupIssue.cardNotPending ||
    issue == WalletSetupIssue.wrongWallet ||
    issue == WalletSetupIssue.blankRecoveryCard ||
    issue == WalletSetupIssue.blankReplacementRequired;

String? _nextStepLabel(AppLocalizations strings, WalletSetupStep step) =>
    switch (step) {
      WalletSetupStep.authorizeCardOne => strings.recoveryPhasePassword,
      WalletSetupStep.setRecoveryPin ||
      WalletSetupStep.enterPin => strings.recoveryPageScanCardTitle(2),
      WalletSetupStep.authorizeCardTwo ||
      WalletSetupStep.rotateCardOne => strings.recoveryPhaseUpdate,
      _ => null,
    };
int _stepNumber(WalletSetupStep step) => switch (step) {
  WalletSetupStep.enterPin => 1,
  WalletSetupStep.setRecoveryPin => 2,
  WalletSetupStep.authorizeCardOne => 1,
  WalletSetupStep.authorizeCardTwo => 3,
  WalletSetupStep.readCardOne => 2,
  WalletSetupStep.readCardTwo => 3,
  WalletSetupStep.cardOne => 3,
  WalletSetupStep.cardTwo => 4,
  WalletSetupStep.rotateCardOne => 4,
  WalletSetupStep.rotateCardTwo => 5,
  WalletSetupStep.rotateCardThree => 5,
  WalletSetupStep.complete => 5,
  _ => 1,
};

int _completedStepCount(WalletSetupStep step) => switch (step) {
  WalletSetupStep.enterPin => 0,
  WalletSetupStep.setRecoveryPin => 1,
  WalletSetupStep.authorizeCardOne => 0,
  WalletSetupStep.authorizeCardTwo => 2,
  WalletSetupStep.readCardOne => 1,
  WalletSetupStep.readCardTwo => 2,
  WalletSetupStep.cardOne => 1,
  WalletSetupStep.cardTwo => 2,
  WalletSetupStep.rotateCardOne => 3,
  WalletSetupStep.rotateCardTwo => 4,
  WalletSetupStep.rotateCardThree => 4,
  WalletSetupStep.complete => 5,
  _ => 0,
};

String _title(
  AppLocalizations strings,
  WalletSetupStep step,
  bool replacesLostCard,
) => switch (step) {
  WalletSetupStep.enterPin => strings.recoveryPagePinTitle,
  WalletSetupStep.setRecoveryPin => strings.recoveryPagePinTitle,
  WalletSetupStep.authorizeCardOne => strings.recoveryPageScanCardTitle(1),
  WalletSetupStep.authorizeCardTwo => strings.recoveryPageScanCardTitle(2),
  WalletSetupStep.readCardOne => strings.recoveryPageScanCardTitle(1),
  WalletSetupStep.readCardTwo => strings.recoveryPageScanCardTitle(2),
  WalletSetupStep.cardOne => strings.recoveryPageScanCardTitle(1),
  WalletSetupStep.cardTwo => strings.recoveryPageScanCardTitle(2),
  WalletSetupStep.rotateCardOne => strings.recoveryPageUpdateRemainingTitle,
  WalletSetupStep.rotateCardTwo =>
    replacesLostCard
        ? strings.recoveryPageImportReplacementTitle
        : strings.recoveryPageUpdateThirdTitle,
  WalletSetupStep.rotateCardThree =>
    replacesLostCard
        ? strings.recoveryPageImportReplacementTitle
        : strings.recoveryPageUpdateThirdTitle,
  WalletSetupStep.complete => strings.recoveryPageDone,
  _ => strings.recoveryPagePinTitle,
};

String _description(
  AppLocalizations strings,
  WalletSetupStep step,
  bool replacesLostCard,
) => switch (step) {
  WalletSetupStep.enterPin => strings.recoveryPagePinDescription,
  WalletSetupStep.setRecoveryPin => strings.recoveryPagePinDescription,
  WalletSetupStep.authorizeCardOne => strings.recoveryFirstCardDescription,
  WalletSetupStep.authorizeCardTwo => strings.recoverySecondCardDescription,
  WalletSetupStep.readCardOne => strings.recoveryPageReadCardDescription(1),
  WalletSetupStep.readCardTwo => strings.recoveryPageReadCardDescription(2),
  WalletSetupStep.cardOne => strings.recoveryPageReadCardDescription(1),
  WalletSetupStep.cardTwo => strings.recoveryPageReadCardDescription(2),
  WalletSetupStep.rotateCardOne =>
    strings.recoveryPageUpdateRemainingDescription,
  WalletSetupStep.rotateCardTwo =>
    replacesLostCard
        ? strings.recoveryPageImportReplacementDescription
        : strings.recoveryPageUpdateThirdDescription,
  WalletSetupStep.rotateCardThree =>
    replacesLostCard
        ? strings.recoveryPageImportReplacementDescription
        : strings.recoveryPageUpdateThirdDescription,
  WalletSetupStep.complete => strings.recoveryPageDone,
  _ => strings.recoveryPagePinDescription,
};

String _issueText(
  AppLocalizations strings,
  WalletSetupState state,
  WalletSetupIssue issue,
) => switch (issue) {
  WalletSetupIssue.nfcUnavailable => strings.nfcUnavailable,
  WalletSetupIssue.nfcDisabled => strings.nfcDisabled,
  WalletSetupIssue.cancelled => strings.nfcCancelled,
  WalletSetupIssue.timeout => strings.nfcTimeout,
  WalletSetupIssue.nfcCommunicationInterrupted =>
    strings.nfcCommunicationInterrupted,
  WalletSetupIssue.duplicateCard =>
    state.step == WalletSetupStep.authorizeCardTwo
        ? strings.recoveryWrongCardStepThree
        : strings.duplicateCard,
  WalletSetupIssue.cardNotPending => switch (state.step) {
    WalletSetupStep.rotateCardOne => strings.recoveryWrongCardStepFour,
    WalletSetupStep.rotateCardTwo ||
    WalletSetupStep.rotateCardThree => strings.recoveryWrongCardFinalStep,
    _ => strings.cardNotPending,
  },
  WalletSetupIssue.wrongWallet => strings.wrongWalletCard,
  WalletSetupIssue.unsupportedVersion => strings.unsupportedCardVersion,
  WalletSetupIssue.abnormalCard => strings.abnormalCard,
  WalletSetupIssue.blankRecoveryCard => strings.recoveryPageBlankRecoveryCard,
  WalletSetupIssue.blankReplacementRequired =>
    strings.recoveryPageBlankReplacementRequired,
  WalletSetupIssue.pinIncorrect => strings.pinIncorrect,
  WalletSetupIssue.pinBlocked => strings.pinBlocked,
  WalletSetupIssue.operationFailed => strings.cardWritingPending,
};
