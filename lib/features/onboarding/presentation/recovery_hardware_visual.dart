import 'dart:math' as math;

import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';

enum RecoveryVisualMode { scan, password, update, complete }

/// A schematic of the current action, rather than a simulated progress meter.
class RecoveryHardwareVisual extends StatefulWidget {
  const RecoveryHardwareVisual({
    required this.mode,
    required this.busy,
    super.key,
  });

  final RecoveryVisualMode mode;
  final bool busy;

  @override
  State<RecoveryHardwareVisual> createState() => _RecoveryHardwareVisualState();
}

class _RecoveryHardwareVisualState extends State<RecoveryHardwareVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool? _reducedMotion;

  void _animate() {
    _controller.stop();
    if (_reducedMotion == true) {
      _controller.value = 1;
    } else if (widget.busy) {
      _controller.repeat();
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion != reduced) {
      _reducedMotion = reduced;
      _animate();
    }
  }

  @override
  void didUpdateWidget(RecoveryHardwareVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode || oldWidget.busy != widget.busy) {
      _animate();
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
        height: widget.mode == RecoveryVisualMode.password ? 108 : 196,
        child: CustomPaint(
          painter: _RecoveryHardwarePainter(
            _controller,
            widget.mode,
            recoveryLight(context),
          ),
        ),
      ),
    ),
  );
}

class _RecoveryHardwarePainter extends CustomPainter {
  _RecoveryHardwarePainter(this.animation, this.mode, this.light)
    : super(repaint: animation);
  final bool light;
  Color _color(int value) => recoveryColorValue(light, value);
  final Animation<double> animation;
  final RecoveryVisualMode mode;

  Color get _silver => _color(0xFFA4A4A4);
  Color get _white => _color(0xFFF5F5F5);

  Paint _stroke(Color color, [double width = 1]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final short = mode == RecoveryVisualMode.password;
    final height = short ? 108.0 : 196.0;
    final scale = math.min(size.width / 340, size.height / height);
    canvas.save();
    canvas.translate((size.width - 340 * scale) / 2, 0);
    canvas.scale(scale);
    final t = animation.value;
    final enter = Curves.easeOutCubic.transform((t * 3).clamp(0, 1));
    final center = Offset(170, height / 2);
    final bounds = Rect.fromLTWH(0, 0, 340, height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(16)),
      Paint()
        ..shader = RadialGradient(
          radius: .8,
          colors: [
            light ? const Color(0xFFF0F0F0) : _color(0xFF1A1A1A),
            _color(0xFF0B0B0B),
          ],
        ).createShader(bounds),
    );
    for (var x = 10.0; x < 340; x += 16) {
      for (var y = 10.0; y < height; y += 16) {
        canvas.drawCircle(
          Offset(x, y),
          .55,
          Paint()..color = _color(0xFF292929),
        );
      }
    }
    final bracket = Path()
      ..moveTo(16, 1)
      ..lineTo(1, 1)
      ..lineTo(1, 16)
      ..moveTo(324, 1)
      ..lineTo(339, 1)
      ..lineTo(339, 16)
      ..moveTo(1, height - 16)
      ..lineTo(1, height - 1)
      ..lineTo(16, height - 1)
      ..moveTo(324, height - 1)
      ..lineTo(339, height - 1)
      ..lineTo(339, height - 16);
    canvas.drawPath(bracket, _stroke(_color(0xFF3A3A3A)));

    if (short || mode == RecoveryVisualMode.complete) {
      _secureCore(
        canvas,
        center,
        complete: mode == RecoveryVisualMode.complete,
        progress: enter,
      );
    } else {
      _phoneAndCard(canvas, enter, t);
    }
    canvas.restore();
  }

  void _phoneAndCard(Canvas canvas, double enter, double t) {
    final tracks = Path()
      ..moveTo(18, 75)
      ..lineTo(60, 75)
      ..lineTo(82, 97)
      ..lineTo(106, 97)
      ..moveTo(18, 119)
      ..lineTo(50, 119)
      ..lineTo(67, 136)
      ..lineTo(106, 136)
      ..moveTo(246, 61)
      ..lineTo(269, 61)
      ..lineTo(285, 45)
      ..lineTo(321, 45)
      ..moveTo(246, 140)
      ..lineTo(284, 140)
      ..lineTo(298, 154)
      ..lineTo(321, 154);
    canvas.drawPath(tracks, _stroke(_color(0xFF292929)));
    for (final point in [
      const Offset(18, 75),
      const Offset(18, 119),
      const Offset(321, 45),
      const Offset(321, 154),
    ]) {
      canvas.drawCircle(point, 2, _stroke(_color(0xFF626262)));
    }

    canvas.save();
    canvas.translate(0, (1 - enter) * 6);
    final phone = RRect.fromRectAndRadius(
      const Rect.fromLTWH(105, 19, 85, 157),
      const Radius.circular(16),
    );
    canvas.drawRRect(phone, Paint()..color = _color(0xFF111111));
    canvas.drawRRect(phone, _stroke(_color(0xFF626262), 1.2));
    canvas.drawRRect(phone.deflate(5), _stroke(_color(0xFF292929)));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(131, 26, 32, 5),
        const Radius.circular(3),
      ),
      Paint()..color = _color(0xFF3A3A3A),
    );
    canvas.drawLine(
      const Offset(132, 165),
      const Offset(163, 165),
      _stroke(_color(0xFF626262), 2),
    );
    canvas.drawCircle(const Offset(147, 74), 18, _stroke(_color(0xFF3A3A3A)));
    for (var i = 0; i < 3; i++) {
      final r = 5.0 + i * 4;
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(147, 74), radius: r),
        -.9,
        1.8,
        false,
        _stroke(_silver, 1.2),
      );
    }
    canvas.drawCircle(const Offset(144, 74), 1.5, Paint()..color = _white);
    // A guide from the NFC antenna to the card's contactless element.
    final signal = Path()
      ..moveTo(163, 74)
      ..lineTo(181, 74)
      ..lineTo(199, 92)
      ..lineTo(219, 92);
    canvas.drawPath(signal, _stroke(_color(0xFF626262)));
    if (t > .05 && t < .95) {
      final metric = signal.computeMetrics().first;
      final distance = metric.length * ((t - .05) / .9);
      canvas.drawPath(
        metric.extractPath(math.max(0, distance - 16), distance),
        _stroke(_white, 1.5),
      );
    }
    canvas.restore();

    canvas.save();
    canvas.translate(219 + (1 - enter) * 8, 110);
    canvas.rotate(-.13);
    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-42, -49, 84, 102),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      card,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_color(0xFF3A3A3A), _color(0xFF181818), _color(0xFF111111)],
        ).createShader(card.outerRect),
    );
    canvas.drawRRect(card, _stroke(_silver));
    canvas.drawRRect(card.deflate(4), _stroke(_color(0xFF3A3A3A)));
    final chip = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-28, -31, 21, 17),
      const Radius.circular(3),
    );
    canvas.drawRRect(chip, _stroke(_silver));
    canvas.drawLine(
      const Offset(-21, -31),
      const Offset(-21, -14),
      _stroke(_color(0xFF626262)),
    );
    canvas.drawLine(
      const Offset(-28, -23),
      const Offset(-7, -23),
      _stroke(_color(0xFF626262)),
    );
    for (var i = 0; i < 3; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(6, -23), radius: 5.0 + i * 4),
        -.9,
        1.8,
        false,
        _stroke(_silver, .8),
      );
    }
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        Offset(-27, 15.0 + i * 6),
        Offset(i == 2 ? -4 : 21, 15.0 + i * 6),
        _stroke(_color(0xFF626262)),
      );
    }
    if (mode == RecoveryVisualMode.update) {
      canvas.drawCircle(
        const Offset(22, 35),
        9,
        Paint()..color = _color(0xFF292929),
      );
      final arrow = Path()
        ..moveTo(22, 40)
        ..lineTo(22, 30)
        ..moveTo(18, 34)
        ..lineTo(22, 30)
        ..lineTo(26, 34);
      canvas.drawPath(arrow, _stroke(_white, 1.2));
    }
    if (t > 0 && t < 1) {
      canvas.save();
      canvas.clipRRect(card);
      final y = -49 + 102 * t;
      final beam = Rect.fromLTWH(-42, y - 22, 84, 22);
      canvas.drawRect(
        beam,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0x18A4A4A4), Color(0x55F5F5F5)],
          ).createShader(beam),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _secureCore(
    Canvas canvas,
    Offset center, {
    required bool complete,
    required double progress,
  }) {
    final y = center.dy;
    final routes = Path()
      ..moveTo(20, y)
      ..lineTo(77, y)
      ..lineTo(92, y - 15)
      ..lineTo(127, y - 15)
      ..moveTo(213, y + 15)
      ..lineTo(248, y + 15)
      ..lineTo(263, y)
      ..lineTo(320, y);
    canvas.drawPath(routes, _stroke(_color(0xFF3A3A3A)));
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(
        Offset(38.0 + i * 9, y + 20),
        1.5,
        Paint()..color = _color(0xFF626262),
      );
    }
    canvas.save();
    canvas.translate(center.dx, center.dy + (1 - progress) * 6);
    final frame = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-42, -42, 84, 84),
      const Radius.circular(16),
    );
    canvas.drawRRect(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_color(0xFF3A3A3A), _color(0xFF181818), _color(0xFF111111)],
        ).createShader(frame.outerRect),
    );
    canvas.drawRRect(frame, _stroke(_color(0xFF626262)));
    canvas.drawRRect(frame.deflate(5), _stroke(_color(0xFF3A3A3A)));
    final shield = Path()
      ..moveTo(0, -24)
      ..lineTo(20, -16)
      ..lineTo(18, 5)
      ..quadraticBezierTo(16, 19, 0, 28)
      ..quadraticBezierTo(-16, 19, -18, 5)
      ..lineTo(-20, -16)
      ..close();
    canvas.drawPath(shield, _stroke(_silver, 1.5));
    if (complete) {
      final check = Path()
        ..moveTo(-10, 0)
        ..lineTo(-3, 7)
        ..lineTo(11, -8);
      final metric = check.computeMetrics().first;
      canvas.drawPath(
        metric.extractPath(0, metric.length * progress),
        _stroke(_white, 2),
      );
    } else {
      canvas.drawArc(
        const Rect.fromLTWH(-7, -13, 14, 17),
        math.pi,
        math.pi,
        false,
        _stroke(_white, 1.5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-10, -5, 20, 17),
          const Radius.circular(3),
        ),
        _stroke(_white, 1.5),
      );
      canvas.drawCircle(const Offset(0, 2), 1.5, Paint()..color = _white);
    }
    canvas.restore();
    canvas.drawCircle(Offset(20, y), 2.5, _stroke(_silver));
    canvas.drawCircle(Offset(320, y), 2.5, _stroke(_silver));
  }

  @override
  bool shouldRepaint(covariant _RecoveryHardwarePainter oldDelegate) =>
      oldDelegate.light != light ||
      oldDelegate.animation != animation ||
      oldDelegate.mode != mode;
}
