import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/card_tap_icon.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/success_celebration.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'creation_hardware_visual.dart';
import 'recovery_password_sheet.dart';

const _background = Color(0xFF0B0B0B);
const _primary = Color(0xFFF5F5F5);
const _secondary = Color(0xFFA4A4A4);

class _CreationBackdrop extends StatelessWidget {
  const _CreationBackdrop();

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: CustomPaint(painter: _BackdropPainter()));
}

class _BackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.1, -0.72),
        radius: .95,
        colors: const [Color(0x182F3B44), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);
    final grid = Paint()
      ..color = const Color(0x0DFFFFFF)
      ..strokeWidth = .5;
    const gap = 32.0;
    for (var x = 0.0; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = 0.0; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class CreateWalletScreen extends StatefulWidget {
  const CreateWalletScreen({
    required this.state,
    required this.onBack,
    required this.onConfirmPin,
    required this.onScan,
    required this.onCancelScan,
    required this.onComplete,
    this.scanSucceeded,
    super.key,
  });

  final WalletSetupState state;
  final VoidCallback onBack;
  final Future<void> Function(String) onConfirmPin;
  final Future<void> Function(VoidCallback onCardDetected) onScan;
  final Future<void> Function() onCancelScan;
  final VoidCallback onComplete;
  final bool Function()? scanSucceeded;

  @override
  State<CreateWalletScreen> createState() => _CreateWalletScreenState();
}

class _CreateWalletScreenState extends State<CreateWalletScreen> {
  final _scroll = ScrollController();
  bool _passwordOpen = false;
  bool _scanOpen = false;
  bool _exitOpen = false;
  bool _actionFailed = false;

  WalletSetupState get state => widget.state;
  bool get _password => state.step == WalletSetupStep.enterPin;
  bool get _busy => _passwordOpen || _scanOpen || state.busy || _exitOpen;
  int get _phase => _password
      ? 0
      : state.isComplete
      ? 3
      : state.currentCardNumber;
  int get _completed => state.isComplete ? 3 : (_phase - 1).clamp(0, 3);

  @override
  void initState() {
    super.initState();
    if (_password) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPassword();
      });
    }
  }

  @override
  void didUpdateWidget(CreateWalletScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.step != state.step && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _showPassword() async {
    if (_busy || !_password) return;
    setState(() => _passwordOpen = true);
    try {
      final saved = await showCreationPasswordSheet(
        context: context,
        onConfirm: widget.onConfirmPin,
      );
      if (!mounted) return;
      setState(() => _passwordOpen = false);
      // The shared sheet waits for its closing transition before starting NFC.
      if (saved && state.step == WalletSetupStep.cardOne) await _scan();
    } finally {
      if (mounted) setState(() => _passwordOpen = false);
    }
  }

  Future<void> _scan() async {
    if (_busy || _password || state.isComplete) return;
    setState(() {
      _scanOpen = true;
      _actionFailed = false;
    });
    final strings = AppLocalizations.of(context);
    final title = _title(strings);
    try {
      await showNfcScanBottomSheet(
        context: context,
        title: strings.nfcScanSheetTitle,
        hint: strings.createPageScanHint(
          state.currentCardNumber,
          title,
          _description(strings),
        ),
        cancelLabel: strings.nfcScanSheetCancel,
        operation: widget.onScan,
        onCancel: widget.onCancelScan,
        operationSucceeded: widget.scanSucceeded,
        showIosProcessingOverlay: true,
      );
    } on Object {
      if (mounted) setState(() => _actionFailed = true);
    } finally {
      if (mounted) setState(() => _scanOpen = false);
    }
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_completed == 0 || state.isComplete) {
      widget.onBack();
      return;
    }
    setState(() => _exitOpen = true);
    final strings = AppLocalizations.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF181818),
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          color: _primary,
          fontSize: 22,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: const TextStyle(
          color: _secondary,
          fontSize: 14,
          height: 1.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(strings.creationExitTitle),
        content: Text(strings.creationExitDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: _secondary),
            child: Text(strings.creationLeave),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            style: _buttonStyle(),
            child: Text(strings.creationStay),
          ),
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _exitOpen = false);
    if (leave == true) widget.onBack();
  }

  String _title(AppLocalizations s) => switch (state.step) {
    WalletSetupStep.enterPin => s.createPagePinTitle,
    WalletSetupStep.cardOne => s.createPageStep1Title,
    WalletSetupStep.cardTwo => s.createPageStep2Title,
    WalletSetupStep.cardThree => s.createPageStep3Title,
    _ => s.createPageDoneTitle,
  };

  String _description(AppLocalizations s) => switch (state.step) {
    WalletSetupStep.enterPin => s.createPagePinDescription,
    WalletSetupStep.cardOne => s.createPageStep1Description,
    WalletSetupStep.cardTwo => s.createPageStep2Description,
    WalletSetupStep.cardThree => s.createPageStep3Description,
    _ => s.creationDoneDescription,
  };

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final issue = state.issue;
    final action = state.isComplete
        ? s.creationFinishAction
        : _password
        ? s.createPagePinTitle
        : issue != null || _actionFailed
        ? s.recoveryRetry
        : s.creationScanAction(state.currentCardNumber);
    return SuccessCelebration(
      celebrate: state.isComplete,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: _background,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            backgroundColor: _background,
            body: SafeArea(
              child: Stack(
                children: [
                  const Positioned.fill(child: _CreationBackdrop()),
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              key: const Key('walletBackButton'),
                              tooltip: MaterialLocalizations.of(context)
                                  .backButtonTooltip,
                              onPressed: _busy ? null : _back,
                              icon: const Icon(
                                Icons.arrow_back,
                                size: 22,
                                color: _secondary,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                s.createPageTitle,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: _primary,
                                  fontSize: 17,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _progress(s),
                                  const SizedBox(height: 40),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 280),
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: SlideTransition(
                                            position: Tween<Offset>(
                                              begin: const Offset(0, .08),
                                              end: Offset.zero,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        ),
                                    child: Semantics(
                                      key: ValueKey(state.step),
                                      header: true,
                                      liveRegion: true,
                                      child: Text(
                                        _title(s),
                                        key: const Key('creationStepTitle'),
                                        style: const TextStyle(
                                          color: _primary,
                                          fontSize: 27,
                                          height: 1.2,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -.7,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    child: Text(
                                      _description(s),
                                      key: ValueKey(
                                        '${state.step}-description',
                                      ),
                                      style: const TextStyle(
                                        color: _secondary,
                                        fontSize: 13,
                                        height: 1.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 28),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: const Color(0xFF272727),
                                      ),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0x121F1F1F),
                                          Color(0x050B0B0B),
                                        ],
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x22000000),
                                          blurRadius: 28,
                                          offset: Offset(0, 14),
                                        ),
                                      ],
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        8,
                                        14,
                                        8,
                                        8,
                                      ),
                                      child: CreationHardwareVisual(
                                        completed: _completed,
                                        active: _password || state.isComplete
                                            ? null
                                            : state.currentCardNumber,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (var i = 1; i <= 3; i++)
                                        Expanded(child: _cardLabel(s, i)),
                                    ],
                                  ),
                                  const SizedBox(height: 32),
                                  if (_password ||
                                      _completed > 0 && !state.isComplete)
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          _password
                                              ? Icons.layers_outlined
                                              : Icons.swap_horiz,
                                          size: 18,
                                          color: _secondary,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            _password
                                                ? s.creationPrepareCards
                                                : s.creationNextCard,
                                            style: const TextStyle(
                                              color: _secondary,
                                              fontSize: 12,
                                              height: 1.6,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (issue != null || _actionFailed)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 24),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Container(
                                          key: const Key('creationIssue'),
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF181818),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Text(
                                            issue != null
                                                ? _issueText(s, issue)
                                                : s.recoveryActionFailed,
                                            style: const TextStyle(
                                              color: _primary,
                                              fontSize: 13,
                                              height: 1.6,
                                            ),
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
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                        child: Center(
                          heightFactor: 1,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: SizedBox(
                              width: double.infinity,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: LinearGradient(
                                    colors: _busy
                                        ? const [
                                            Color(0xFF171717),
                                            Color(0xFF111111),
                                          ]
                                        : const [
                                            Color(0xFF363636),
                                            Color(0xFF1A1A1A),
                                          ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFF4A4A4A),
                                  ),
                                  boxShadow: _busy
                                      ? null
                                      : const [
                                          BoxShadow(
                                            color: Color(0x33000000),
                                            blurRadius: 18,
                                            offset: Offset(0, 8),
                                          ),
                                        ],
                                ),
                                child: FilledButton.icon(
                                  key: Key(
                                    state.isComplete
                                        ? 'creationDoneButton'
                                        : _password
                                        ? 'openCreationPasswordButton'
                                        : 'scanCardButton',
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : state.isComplete
                                      ? widget.onComplete
                                      : _password
                                      ? _showPassword
                                      : _scan,
                                  style: _buttonStyle().copyWith(
                                    backgroundColor:
                                        const WidgetStatePropertyAll(
                                          Colors.transparent,
                                        ),
                                    side: const WidgetStatePropertyAll(
                                      BorderSide(color: Colors.transparent),
                                    ),
                                  ),
                                  icon: state.isComplete || _password
                                      ? Icon(
                                          state.isComplete
                                              ? Icons.arrow_forward
                                              : Icons.lock_outline,
                                          size: 20,
                                        )
                                      : const CardTapIcon(),
                                  label: Text(
                                    action,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      height: 1.3,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _progress(AppLocalizations s) {
    final labels = [
      s.creationPhasePassword,
      for (var i = 1; i <= 3; i++) s.creationPhaseCard(i),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                s.creationEyebrow,
                style: const TextStyle(
                  color: _secondary,
                  fontSize: 10,
                  letterSpacing: 1.6,
                  height: 1.5,
                ),
              ),
            ),
            Text(
              '${(_phase + 1).toString().padLeft(2, '0')} / 04',
              key: const Key('creationProgress'),
              style: const TextStyle(
                color: _primary,
                fontSize: 13,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == 3 ? 0 : 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: i < _phase || state.isComplete
                              ? _primary
                              : i == _phase
                              ? const Color(0xFF626262)
                              : const Color(0xFF292929),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        labels[i],
                        style: TextStyle(
                          color: i == _phase ? _primary : _secondary,
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _cardLabel(AppLocalizations s, int i) {
    final done = i <= _completed;
    final active =
        !_password && !state.isComplete && i == state.currentCardNumber;
    return Semantics(
      key: Key('createCardVisual-$i-${done ? 'completed' : 'available'}'),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (done) ...[
                const Icon(Icons.check, color: _primary, size: 14),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  s.creationPhaseCard(i),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: active || done ? _primary : _secondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            done
                ? s.creationCardReady
                : active
                ? s.creationCardCurrent
                : s.creationCardWaiting,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _secondary,
              fontSize: 10,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

ButtonStyle _buttonStyle() => FilledButton.styleFrom(
  backgroundColor: const Color(0xFF1A1A1A),
  foregroundColor: _primary,
  disabledBackgroundColor: const Color(0xFF111111),
  disabledForegroundColor: const Color(0xFF626262),
  minimumSize: const Size(0, 52),
  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: const BorderSide(color: Color(0xFF292929)),
  ),
);

String _issueText(AppLocalizations strings, WalletSetupIssue issue) =>
    switch (issue) {
      WalletSetupIssue.nfcUnavailable => strings.nfcUnavailable,
      WalletSetupIssue.nfcDisabled => strings.nfcDisabled,
      WalletSetupIssue.cancelled => strings.nfcCancelled,
      WalletSetupIssue.timeout => strings.nfcTimeout,
      WalletSetupIssue.nfcCommunicationInterrupted =>
        strings.nfcCommunicationInterrupted,
      WalletSetupIssue.duplicateCard ||
      WalletSetupIssue.cardNotPending => strings.duplicateCard,
      WalletSetupIssue.wrongWallet => strings.wrongWalletCard,
      WalletSetupIssue.unsupportedVersion => strings.unsupportedCardVersion,
      WalletSetupIssue.abnormalCard => strings.abnormalCard,
      WalletSetupIssue.blankRecoveryCard ||
      WalletSetupIssue.blankReplacementRequired => strings.cardWritingPending,
      WalletSetupIssue.pinIncorrect => strings.pinIncorrect,
      WalletSetupIssue.pinBlocked => strings.pinBlocked,
      WalletSetupIssue.operationFailed => strings.cardWritingPending,
    };
