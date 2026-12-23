import 'dart:async';

import 'package:qwold/core/nfc/platform/method_channel_wallet_nfc.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nfc_scan_visual.dart';

Future<bool> showNfcScanBottomSheet({
  required BuildContext context,
  required String title,
  required String hint,
  required String cancelLabel,
  required Future<void> Function(void Function() onCardDetected) operation,
  Future<void> Function()? onCancel,
  bool Function()? operationSucceeded,
  bool showIosProcessingOverlay = false,
}) async {
  if (!await _canStartNfcScan(context) || !context.mounted) return false;

  if (defaultTargetPlatform == TargetPlatform.iOS) {
    const channel = MethodChannel('com.huaxin.wallet.qwold/nfc');
    try {
      await operation(() {
        if (showIosProcessingOverlay) {
          unawaited(channel.invokeMethod<void>('showProcessingOverlay'));
        }
      });
    } finally {
      if (showIosProcessingOverlay) {
        await channel.invokeMethod<void>('hideProcessingOverlay');
      }
    }
    return true;
  }

  Object? operationError;
  StackTrace? operationStackTrace;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8A000000),
    isDismissible: false,
    enableDrag: false,
    builder: (context) => recoveryModalTheme(
      context,
      _NfcScanBottomSheet(
        title: title,
        hint: hint,
        cancelLabel: cancelLabel,
        operation: operation,
        onCancel: onCancel,
        operationSucceeded: operationSucceeded,
        onOperationError: (error, stackTrace) {
          operationError = error;
          operationStackTrace = stackTrace;
        },
      ),
    ),
  );
  if (operationError != null) {
    Error.throwWithStackTrace(operationError!, operationStackTrace!);
  }
  return true;
}

Future<bool> _canStartNfcScan(BuildContext context) async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  final platform = MethodChannelWalletNfc();
  final available = await platform.isAvailable();
  final enabled = !available || await platform.isEnabled();
  if (!available || enabled) return true;
  if (!context.mounted) return false;

  WalletTopTip.showError(context, AppLocalizations.of(context).nfcDisabled);
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  if (context.mounted && ModalRoute.of(context)?.isCurrent != false) {
    await platform.openNfcSettings();
  }
  return false;
}

class _NfcScanBottomSheet extends StatefulWidget {
  const _NfcScanBottomSheet({
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.operation,
    required this.onOperationError,
    this.onCancel,
    this.operationSucceeded,
  });

  final String title;
  final String hint;
  final String cancelLabel;
  final Future<void> Function(void Function() onCardDetected) operation;
  final void Function(Object error, StackTrace stackTrace) onOperationError;
  final Future<void> Function()? onCancel;
  final bool Function()? operationSucceeded;

  @override
  State<_NfcScanBottomSheet> createState() => _NfcScanBottomSheetState();
}

class _NfcScanBottomSheetState extends State<_NfcScanBottomSheet> {
  bool _cardDetected = false;
  bool _successful = false;
  bool _cancelled = false;
  bool _dismissed = false;
  final _operationDone = Completer<void>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _run() async {
    try {
      await widget.operation(_handleCardDetected);
      if (mounted &&
          _cardDetected &&
          !_cancelled &&
          (widget.operationSucceeded?.call() ?? true)) {
        setState(() => _successful = true);
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    } catch (error, stackTrace) {
      widget.onOperationError(error, stackTrace);
    } finally {
      if (!_operationDone.isCompleted) _operationDone.complete();
      _dismissSheet();
    }
  }

  void _dismissSheet() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    Navigator.of(context).pop();
  }

  void _handleCardDetected() {
    if (!mounted || _cancelled || _successful) return;
    setState(() => _cardDetected = true);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maximumHeight = media.size.height - media.padding.top - 12;
    final completedTitle = walletText(
      context,
      zh: '操作完成',
      en: 'Completed',
      zhTw: '操作完成',
    );
    final processingTitle = walletText(
      context,
      zh: '请保持贴卡',
      en: 'Keep card in place',
      zhTw: '請保持貼卡',
    );
    final title = _successful
        ? completedTitle
        : _cardDetected
        ? processingTitle
        : widget.title;
    final titleStyle = TextStyle(
      color: recoveryColor(context, 0xFFF5F5F5),
      fontSize: 24,
      height: 1.25,
      fontWeight: FontWeight.w600,
      letterSpacing: -.4,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Reserve the tallest state label so large text never makes the panel
        // jump when a card is detected. Let the diagram yield the space first.
        var titleHeight = 0.0;
        for (final label in [widget.title, processingTitle, completedTitle]) {
          final painter = TextPainter(
            text: TextSpan(
              text: label,
              style: DefaultTextStyle.of(context).style.merge(titleStyle),
            ),
            textDirection: Directionality.of(context),
            textScaler: media.textScaler,
          )..layout(maxWidth: constraints.maxWidth - 48);
          if (painter.height > titleHeight) titleHeight = painter.height;
          painter.dispose();
        }
        final panelHeight = maximumHeight < constraints.maxHeight
            ? maximumHeight
            : constraints.maxHeight;
        final availableVisualHeight =
            panelHeight -
            titleHeight -
            170 -
            media.textScaler.scale(11) -
            media.padding.bottom;
        final preferredVisualHeight = (media.size.height * .28).clamp(
          144.0,
          208.0,
        );
        final visualHeight = availableVisualHeight.clamp(
          80.0,
          preferredVisualHeight,
        );
        return Container(
          key: const Key('nfcScanSheet'),
          constraints: BoxConstraints(maxHeight: panelHeight),
          decoration: BoxDecoration(
            color: recoveryColor(context, 0xFF181818),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: recoveryColor(context, 0xFF292929)),
            ),
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                12,
                24,
                24 + media.padding.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: recoveryColor(context, 0xFF3A3A3A),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'NFC',
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFA4A4A4),
                      fontSize: 11,
                      height: 1,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: SizedBox(
                      height: titleHeight,
                      child: Center(
                        child: Text(
                          title,
                          key: const Key('nfcScanSheetTitle'),
                          textAlign: TextAlign.center,
                          style: titleStyle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    key: const Key('nfcScanStatusArea'),
                    height: visualHeight,
                    width: double.infinity,
                    child: Center(
                      child: _successful
                          ? _NfcSuccessAnimation(
                              color: recoveryColor(context, 0xFFF5F5F5),
                            )
                          : _cardDetected
                          ? RepaintBoundary(
                              child: SizedBox(
                                key: const Key('nfcScanLoadingIndicator'),
                                width: 56,
                                height: 56,
                                child: CircularProgressIndicator(
                                  value: media.disableAnimations ? .25 : null,
                                  color: recoveryColor(context, 0xFFF5F5F5),
                                  backgroundColor: recoveryColor(
                                    context,
                                    0xFF292929,
                                  ),
                                  strokeWidth: 2.5,
                                  semanticsLabel: processingTitle,
                                ),
                              ),
                            )
                          : Semantics(
                              label: widget.hint,
                              child: const NfcScanVisual(
                                key: Key('nfcCardTapAnimation'),
                                processing: false,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Reserve the control space so detecting a card does not resize
                  // the sheet. Cancellation is unavailable once card I/O starts.
                  SizedBox(
                    height: 48,
                    width: double.infinity,
                    child: !_cardDetected
                        ? _NfcScanCancelButton(
                            key: const Key('cancelNfcScanButton'),
                            label: widget.cancelLabel,
                            onPressed: () async {
                              if (_cancelled) return;
                              _cancelled = true;
                              await widget.onCancel?.call();
                              await _operationDone.future;
                            },
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NfcSuccessAnimation extends StatelessWidget {
  const _NfcSuccessAnimation({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: const Key('nfcScanSuccessIndicator'),
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 450),
    curve: Curves.easeOutCubic,
    builder: (context, progress, child) => SizedBox(
      width: 64,
      height: 64,
      child: CustomPaint(painter: _NfcSuccessPainter(progress, color)),
    ),
  );
}

class _NfcSuccessPainter extends CustomPainter {
  const _NfcSuccessPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      size.width / 2 - 2,
      Paint()
        ..color = color.withValues(alpha: progress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final check = Path()
      ..moveTo(size.width * .27, size.height * .51)
      ..lineTo(size.width * .44, size.height * .68)
      ..lineTo(size.width * .75, size.height * .34);
    final metric = check.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_NfcSuccessPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _NfcScanCancelButton extends StatefulWidget {
  const _NfcScanCancelButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final Future<void> Function() onPressed;

  @override
  State<_NfcScanCancelButton> createState() => _NfcScanCancelButtonState();
}

class _NfcScanCancelButtonState extends State<_NfcScanCancelButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _pressed
            ? recoveryColor(context, 0xFF111111)
            : recoveryColor(context, 0xFF1A1A1A),
        border: Border.all(color: recoveryColor(context, 0xFF292929)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onPressed,
          onHighlightChanged: (pressed) {
            if (mounted) setState(() => _pressed = pressed);
          },
          borderRadius: BorderRadius.circular(10),
          child: Center(
            child: Text(
              widget.label,
              style: TextStyle(
                color: recoveryLight(context) && _pressed
                    ? Colors.black
                    : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
