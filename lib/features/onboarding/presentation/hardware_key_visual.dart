import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Repeating hardware signal sequence, with a static reduced-motion state.
class HardwareKeyVisual extends StatefulWidget {
  const HardwareKeyVisual({super.key});

  @override
  State<HardwareKeyVisual> createState() => _HardwareKeyVisualState();
}

class _HardwareKeyVisualState extends State<HardwareKeyVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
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
      child: SizedBox(
        height: 176,
        child: CustomPaint(painter: _HardwarePainter(_controller)),
      ),
    ),
  );
}

class _HardwarePainter extends CustomPainter {
  _HardwarePainter(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    // Keep the entire circuit in view on narrow phones and wide displays.
    final scale = math.min(size.width / 350, size.height / 176);
    canvas.save();
    canvas.translate((size.width - 350 * scale) / 2, 0);
    canvas.scale(scale);
    final t = animation.value;
    final reveal = Curves.easeOutCubic.transform((t * 3).clamp(0, 1));
    final active = Curves.easeInOut.transform(((t - .65) / .35).clamp(0, 1));
    const center = Offset(175, 87);

    final glowRect = Rect.fromCircle(center: center, radius: 115);
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.fromRGBO(190, 190, 190, .07 * reveal),
            Colors.transparent,
          ],
        ).createShader(glowRect),
    );

    final fine = Paint()
      ..color = const Color(0xFF222222)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    for (var x = 7.0; x < 350; x += 16) {
      for (var y = 7.0; y < 176; y += 16) {
        canvas.drawCircle(
          Offset(x, y),
          .65,
          Paint()..color = const Color(0xFF292929),
        );
      }
    }

    // Machined concentric frames, with calibration marks at the four axes.
    for (final radius in [64.0, 77.0]) {
      canvas.drawCircle(center, radius, fine);
    }
    for (var i = 0; i < 48; i++) {
      final angle = i * math.pi / 24;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * 72,
        center + direction * (i % 6 == 0 ? 78 : 74),
        Paint()
          ..color = i % 6 == 0
              ? const Color(0xFF626262)
              : const Color(0xFF292929)
          ..strokeWidth = 1,
      );
    }

    final routes = [
      Path()
        ..moveTo(69, 47)
        ..lineTo(99, 47)
        ..lineTo(118, 66)
        ..lineTo(139, 66),
      Path()
        ..moveTo(281, 47)
        ..lineTo(251, 47)
        ..lineTo(232, 66)
        ..lineTo(211, 66),
      Path()
        ..moveTo(281, 133)
        ..lineTo(251, 133)
        ..lineTo(232, 112)
        ..lineTo(211, 112),
    ];
    for (var i = 0; i < routes.length; i++) {
      canvas.drawPath(routes[i], fine..color = const Color(0xFF3A3A3A));
      final metric = routes[i].computeMetrics().first;
      // Three staggered packets travel into the secure element each cycle.
      final phase = ((t - .08 - i * .09) / .52).clamp(0.0, 1.0);
      if (phase > 0 && phase < 1) {
        final distance = metric.length * Curves.easeInOut.transform(phase);
        canvas.drawPath(
          metric.extractPath(math.max(0, distance - 21), distance),
          Paint()
            ..color = const Color(0xFFBDBDBD)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        final point = metric.getTangentForOffset(distance)!.position;
        canvas.drawCircle(point, 2, Paint()..color = const Color(0xFFF5F5F5));
      }
    }

    _card(canvas, const Offset(22, 29), '01', reveal);
    _card(canvas, const Offset(281, 29), '02', reveal);
    _card(canvas, const Offset(281, 115), '03', reveal);

    // Chip contacts and brushed graphite package.
    for (var i = 0; i < 7; i++) {
      final d = -24.0 + i * 8;
      final pin = Paint()
        ..color = Color.lerp(
          const Color(0xFF3A3A3A),
          const Color(0xFFA4A4A4),
          reveal,
        )!
        ..strokeWidth = 3;
      canvas.drawLine(center + Offset(d, -43), center + Offset(d, -35), pin);
      canvas.drawLine(center + Offset(d, 35), center + Offset(d, 43), pin);
      canvas.drawLine(center + Offset(-43, d), center + Offset(-35, d), pin);
      canvas.drawLine(center + Offset(35, d), center + Offset(43, d), pin);
    }
    final chip = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 72, height: 72),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      chip,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A3A3A), Color(0xFF181818), Color(0xFF111111)],
          stops: [0, .45, 1],
        ).createShader(chip.outerRect),
    );
    canvas.drawRRect(
      chip,
      Paint()
        ..color = const Color(0xFF626262)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.drawRRect(chip.deflate(5), fine..color = const Color(0xFF3A3A3A));

    // A moving silver scan catches the chip surface during each cycle.
    if (t > 0 && t < .8) {
      canvas.save();
      canvas.clipRRect(chip);
      final y = 38 + (t / .8) * 98;
      final scan = Rect.fromLTWH(139, y - 22, 72, 23);
      canvas.drawRect(
        scan,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0x286E6E6E), Color(0x66F5F5F5)],
          ).createShader(scan),
      );
      canvas.restore();
    }

    final shield = Path()
      ..moveTo(175, 69)
      ..lineTo(187, 74)
      ..lineTo(186, 88)
      ..quadraticBezierTo(184, 97, 175, 102)
      ..quadraticBezierTo(166, 97, 164, 88)
      ..lineTo(163, 74)
      ..close();
    canvas.drawPath(
      shield,
      Paint()
        ..color = Color.lerp(
          const Color(0xFFA4A4A4),
          const Color(0xFFF5F5F5),
          active,
        )!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    final lock = Paint()
      ..color = Color.lerp(
        const Color(0xFF626262),
        const Color(0xFFF5F5F5),
        active,
      )!
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      const Rect.fromLTWH(171, 78, 8, 10),
      math.pi,
      math.pi,
      false,
      lock,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(169, 83, 12, 10),
        const Radius.circular(2),
      ),
      lock,
    );
    canvas.drawCircle(
      const Offset(175, 88),
      1,
      Paint()..color = const Color(0xFFF5F5F5),
    );

    // Corner brackets anchor the illustration like a hardware inspection bay.
    final corners = Path()
      ..moveTo(12, 1)
      ..lineTo(1, 1)
      ..lineTo(1, 12)
      ..moveTo(338, 1)
      ..lineTo(349, 1)
      ..lineTo(349, 12)
      ..moveTo(1, 164)
      ..lineTo(1, 175)
      ..lineTo(12, 175)
      ..moveTo(338, 175)
      ..lineTo(349, 175)
      ..lineTo(349, 164);
    canvas.drawPath(corners, fine..color = const Color(0xFF626262));
    canvas.restore();
  }

  void _card(Canvas canvas, Offset origin, String number, double reveal) {
    final rect = RRect.fromRectAndRadius(
      origin & const Size(47, 36),
      const Radius.circular(5),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xFF111111));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = Color.lerp(
          const Color(0xFF292929),
          const Color(0xFF626262),
          reveal,
        )!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final contact = RRect.fromRectAndRadius(
      (origin + const Offset(7, 8)) & const Size(10, 8),
      const Radius.circular(2),
    );
    canvas.drawRRect(
      contact,
      Paint()
        ..color = const Color(0xFFA4A4A4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
    canvas.drawLine(
      origin + const Offset(7, 25),
      origin + const Offset(22, 25),
      Paint()..color = const Color(0xFF626262),
    );
    final label = TextPainter(
      text: TextSpan(
        text: number,
        style: const TextStyle(
          fontSize: 8,
          color: Color(0xFFA4A4A4),
          letterSpacing: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, origin + const Offset(29, 19));
    label.dispose();
  }

  @override
  bool shouldRepaint(covariant _HardwarePainter oldDelegate) =>
      oldDelegate.animation != animation;
}
