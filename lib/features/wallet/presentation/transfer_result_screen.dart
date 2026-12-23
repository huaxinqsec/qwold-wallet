import 'dart:async';
import 'dart:math' as math;

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

class TransferResultScreen extends StatelessWidget {
  const TransferResultScreen({
    required this.success,
    required this.message,
    super.key,
  });
  final bool success;
  final String message;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: _TransferResultScreenContent(success: success, message: message),
  );
}

class _TransferResultScreenContent extends StatefulWidget {
  const _TransferResultScreenContent({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;

  @override
  State<_TransferResultScreenContent> createState() =>
      _TransferResultScreenState();
}

class _TransferResultScreenState extends State<_TransferResultScreenContent>
    with SingleTickerProviderStateMixin {
  static const _loadingDuration = Duration(milliseconds: 520);
  static const _successDuration = Duration(milliseconds: 1850);

  late final AnimationController _markController;
  Timer? _markTimer;
  Timer? _completionTimer;
  Timer? _countdownTimer;
  bool _showSuccessMark = false;
  int _remainingSeconds = 3;

  @override
  void initState() {
    super.initState();
    _markController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    if (widget.success) _startSuccessSequence();
  }

  void _startSuccessSequence() {
    _markTimer = Timer(_loadingDuration, () {
      if (!mounted) return;
      setState(() => _showSuccessMark = true);
      _markController.forward();
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _remainingSeconds = _remainingSeconds > 1 ? _remainingSeconds - 1 : 1;
      });
    });
    _completionTimer = Timer(_loadingDuration + _successDuration, _openWallet);
  }

  void _openWallet() {
    if (mounted) {
      final router = GoRouter.of(context);
      // Swap and transfer screens are pushed above GoRouter's wallet page.
      // Going to the same location does not remove these pageless routes.
      Navigator.of(context).popUntil((route) => route.isFirst);
      router.go(
        AppRoutes.wallet,
        extra: widget.success ? DateTime.now().microsecondsSinceEpoch : null,
      );
    }
  }

  @override
  void dispose() {
    _markTimer?.cancel();
    _completionTimer?.cancel();
    _countdownTimer?.cancel();
    _markController.dispose();
    super.dispose();
  }

  Color _resultColor(Color dark) => recoveryColor(context, dark.toARGB32());

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: recoveryLight(context)
          ? Brightness.dark
          : Brightness.light,
      statusBarBrightness: recoveryLight(context)
          ? Brightness.light
          : Brightness.dark,
    ),
    child: Scaffold(
      backgroundColor: _resultColor(_ResultColors.black),
      body: SafeArea(
        child: widget.success ? _successContent() : _failureContent(),
      ),
    ),
  );

  Widget _successContent() => LayoutBuilder(
    builder: (context, constraints) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight - 52),
        child: Column(
          children: [
            _topLabel(),
            const SizedBox(height: 44),
            _successVisual(),
            const SizedBox(height: 34),
            Text(
              walletText(
                context,
                zh: '已提交至区块链',
                en: 'Submitted to the blockchain',
                zhTw: '已提交至區塊鏈',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _resultColor(_ResultColors.primaryText),
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: -.5,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              walletText(
                context,
                zh: '交易已安全广播，正在等待链上确认',
                en: 'Securely broadcast, awaiting on-chain confirmation',
                zhTw: '交易已安全廣播，正在等待鏈上確認',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _resultColor(_ResultColors.secondaryText),
                fontSize: 15,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 28),
            _statusPanel(context),
            const Spacer(),
            const SizedBox(height: 24),
            Text(
              walletText(
                context,
                zh: '$_remainingSeconds 秒后自动返回首页',
                en: 'Returning to wallet in $_remainingSeconds s',
                zhTw: '$_remainingSeconds 秒後自動返回首頁',
              ),
              style: TextStyle(
                color: _resultColor(_ResultColors.tertiaryText),
                fontSize: 12,
                letterSpacing: .2,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _topLabel() => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: _resultColor(_ResultColors.primaryText),
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 10),
      Text(
        'SECURE TRANSFER',
        style: TextStyle(
          color: _resultColor(_ResultColors.secondaryText),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.5,
        ),
      ),
      const Spacer(),
      Text(
        '01 / 01',
        style: TextStyle(
          color: _resultColor(_ResultColors.tertiaryText),
          fontSize: 11,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );

  Widget _successVisual() => SizedBox(
    width: 168,
    height: 168,
    child: Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: Size.square(168),
          painter: _TransferGridPainter(light: recoveryLight(context)),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: _showSuccessMark ? 118 : 104,
          height: _showSuccessMark ? 118 : 104,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _resultColor(_ResultColors.surface),
            border: Border.all(
              color: _resultColor(_ResultColors.border),
              width: 1,
            ),
          ),
          child: _showSuccessMark
              ? ScaleTransition(
                  scale: CurvedAnimation(
                    parent: _markController,
                    curve: Curves.easeOut,
                  ),
                  child: Icon(
                    key: Key('transfer-result-success-mark'),
                    Icons.check_rounded,
                    color: _resultColor(_ResultColors.primaryText),
                    size: 56,
                  ),
                )
              : SizedBox(
                  key: Key('transfer-result-loading'),
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: _resultColor(_ResultColors.secondaryText),
                  ),
                ),
        ),
      ],
    ),
  );

  Widget _statusPanel(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
    decoration: BoxDecoration(
      color: _resultColor(_ResultColors.surface),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _resultColor(_ResultColors.border)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.north_east_rounded,
          color: _resultColor(_ResultColors.secondaryText),
          size: 20,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                walletText(
                  context,
                  zh: '等待链上确认',
                  en: 'Awaiting confirmation',
                  zhTw: '等待鏈上確認',
                ),
                style: TextStyle(
                  color: _resultColor(_ResultColors.primaryText),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _resultColor(_ResultColors.tertiaryText),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Icon(
          Icons.more_horiz_rounded,
          color: _resultColor(_ResultColors.tertiaryText),
          size: 20,
        ),
      ],
    ),
  );

  Widget _failureContent() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 64,
            color: _resultColor(_ResultColors.primaryText),
          ),
          const SizedBox(height: 24),
          Text(
            walletText(
              context,
              zh: '交易未完成',
              en: 'Transaction incomplete',
              zhTw: '交易未完成',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _resultColor(_ResultColors.primaryText),
              fontSize: 24,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _resultColor(_ResultColors.secondaryText),
              fontSize: 15,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 30),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton(
              onPressed: _openWallet,
              style: OutlinedButton.styleFrom(
                foregroundColor: _resultColor(_ResultColors.primaryText),
                side: BorderSide(color: _resultColor(_ResultColors.border)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                walletText(
                  context,
                  zh: '返回钱包',
                  en: 'Back to wallet',
                  zhTw: '返回錢包',
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

abstract final class _ResultColors {
  static const black = Color(0xFF0B0B0B);
  static const surface = Color(0xFF181818);
  static const border = Color(0xFF292929);
  static const primaryText = Color(0xFFF5F5F5);
  static const secondaryText = Color(0xFFA4A4A4);
  static const tertiaryText = Color(0xFF626262);
}

class _TransferGridPainter extends CustomPainter {
  const _TransferGridPainter({this.light = false});
  final bool light;
  Color _color(Color dark) => recoveryColorValue(light, dark.toARGB32());

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 10;
    final ring = Paint()
      ..color = _color(_ResultColors.border)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, radius, ring);
    canvas.drawCircle(
      center,
      radius * .72,
      ring..color = light ? const Color(0xFFE3E3E3) : const Color(0xFF202020),
    );
    final tick = Paint()
      ..color = _color(_ResultColors.secondaryText)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final angle = i * 3.1415926535 / 6;
      final start = Offset(
        center.dx + (radius - 5) * math.cos(angle),
        center.dy + (radius - 5) * math.sin(angle),
      );
      final end = Offset(
        center.dx + (radius - (i % 3 == 0 ? 12 : 8)) * math.cos(angle),
        center.dy + (radius - (i % 3 == 0 ? 12 : 8)) * math.sin(angle),
      );
      canvas.drawLine(
        start,
        end,
        tick
          ..color = i % 3 == 0
              ? _color(_ResultColors.secondaryText)
              : _color(_ResultColors.border),
      );
    }
  }

  @override
  bool shouldRepaint(_TransferGridPainter oldDelegate) =>
      oldDelegate.light != light;
}
