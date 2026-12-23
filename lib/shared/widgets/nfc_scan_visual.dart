import 'dart:math' as math;

import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';

/// A landscape card slides horizontally behind the phone, pauses at its NFC
/// antenna, then withdraws. The card stays in place during card I/O.
class NfcScanVisual extends StatefulWidget {
  const NfcScanVisual({required this.processing, super.key});

  final bool processing;

  @override
  State<NfcScanVisual> createState() => _NfcScanVisualState();
}

class _NfcScanVisualState extends State<NfcScanVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _NfcScanPainter(
            _controller,
            widget.processing,
            recoveryLight(context),
          ),
        ),
      ),
    ),
  );
}

class _NfcScanPainter extends CustomPainter {
  _NfcScanPainter(this.animation, this.processing, this.light)
    : super(repaint: animation);

  final bool light;
  Color _color(int value) => recoveryColorValue(light, value);
  final Animation<double> animation;
  final bool processing;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 350, size.height / 208);
    canvas.save();
    canvas.translate(
      (size.width - 350 * scale) / 2,
      (size.height - 208 * scale) / 2,
    );
    canvas.scale(scale);
    final phase = animation.value;
    final breathe = (1 - math.cos(phase * math.pi * 2)) / 2;
    final fine = Paint()
      ..color = _color(0xFF292929)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Open calibration marks give the illustration a machined, unboxed frame.
    for (final corner in [
      const Offset(12, 12),
      const Offset(338, 12),
      const Offset(12, 196),
      const Offset(338, 196),
    ]) {
      final x = corner.dx < 175 ? 1.0 : -1.0;
      final y = corner.dy < 104 ? 1.0 : -1.0;
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + 12 * x, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + 12 * y),
        fine,
      );
    }
    final routes = [
      Path()
        ..moveTo(24, 82)
        ..lineTo(58, 82)
        ..lineTo(78, 102)
        ..lineTo(110, 102),
      Path()
        ..moveTo(320, 146)
        ..lineTo(296, 146)
        ..lineTo(275, 126)
        ..lineTo(250, 126),
    ];
    for (var i = 0; i < routes.length; i++) {
      canvas.drawPath(routes[i], fine);
      final metric = routes[i].computeMetrics().first;
      final distance = ((phase + i * .5) % 1) * metric.length;
      canvas.drawPath(
        metric.extractPath(math.max(0, distance - 12), distance),
        Paint()
          ..color = _color(0xFF626262)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // Pause away from the phone, approach horizontally, hold at the antenna,
    // then withdraw. Drawing the opaque phone last makes the card pass behind
    // it rather than across its screen.
    final travel = processing
        ? 1.0
        : phase < .1
        ? 0.0
        : phase < .45
        ? Curves.easeInOutCubic.transform((phase - .1) / .35)
        : phase < .7
        ? 1.0
        : phase < .95
        ? 1 - Curves.easeInOutCubic.transform((phase - .7) / .25)
        : 0.0;
    canvas.save();
    canvas.translate(206 - 94 * travel, 52);
    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 120, 76),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      card,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_color(0xFF292929), _color(0xFF111111)],
        ).createShader(card.outerRect),
    );
    canvas.drawRRect(card, fine..color = _color(0xFFA4A4A4));
    canvas.drawRRect(card.deflate(4), fine..color = _color(0xFF3A3A3A));
    canvas.save();
    canvas.clipRRect(card.deflate(5));
    final scanY = phase * 116 - 20;
    final scan = Rect.fromLTWH(0, scanY - 18, 120, 20);
    canvas.drawRect(
      scan,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00F5F5F5), Color(0x20F5F5F5)],
        ).createShader(scan),
    );
    canvas.restore();
    final chip = RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 18, 24, 20),
      const Radius.circular(4),
    );
    canvas.drawRRect(chip, fine..color = _color(0xFFA4A4A4));
    canvas.drawLine(const Offset(28, 18), const Offset(28, 38), fine);
    canvas.drawLine(const Offset(16, 28), const Offset(40, 28), fine);
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(54, 28), radius: 5 + i * 4),
        -.8,
        1.6,
        false,
        fine..color = _color(0xFF626262),
      );
    }
    canvas.drawLine(
      const Offset(16, 53),
      const Offset(100, 53),
      fine..color = _color(0xFF626262),
    );
    canvas.drawLine(const Offset(16, 61), const Offset(76, 61), fine);
    canvas.restore();
    final phone = RRect.fromRectAndRadius(
      const Rect.fromLTWH(100, 14, 96, 180),
      const Radius.circular(20),
    );
    canvas.drawRRect(phone, Paint()..color = _color(0xFF111111));
    canvas.drawRRect(phone, fine..color = _color(0xFF626262));
    canvas.drawRRect(phone.deflate(5), fine..color = _color(0xFF292929));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(132, 23, 32, 4),
        const Radius.circular(2),
      ),
      Paint()..color = _color(0xFF3A3A3A),
    );
    canvas.drawLine(
      const Offset(132, 184),
      const Offset(164, 184),
      fine..color = _color(0xFF626262),
    );

    const antenna = Offset(148, 90);
    canvas.drawCircle(antenna, 27, fine..color = _color(0xFF292929));
    canvas.drawCircle(antenna, 2.5, Paint()..color = _color(0xFFF5F5F5));
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: antenna, radius: 9 + i * 6),
        -.8,
        1.6,
        false,
        Paint()
          ..color = Color.lerp(
            _color(0xFF626262),
            _color(0xFFF5F5F5),
            breathe * (1 - i * .2),
          )!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_NfcScanPainter oldDelegate) =>
      oldDelegate.light != light ||
      oldDelegate.animation != animation ||
      oldDelegate.processing != processing;
}
