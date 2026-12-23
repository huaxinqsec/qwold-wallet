import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Three hardware cards; the light sweep introduces a new stage, not progress.
class CreationHardwareVisual extends StatefulWidget {
  const CreationHardwareVisual({
    required this.completed,
    this.active,
    super.key,
  });

  final int completed;
  final int? active;

  @override
  State<CreationHardwareVisual> createState() => _CreationHardwareVisualState();
}

class _CreationHardwareVisualState extends State<CreationHardwareVisual>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool? _reduced;

  void _animate() {
    if (_reduced == true) {
      _controller.stop();
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _animate();
    }
  }

  @override
  void didUpdateWidget(CreationHardwareVisual oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.completed != widget.completed) {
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
        height: 184,
        width: double.infinity,
        child: CustomPaint(
          painter: _CardsPainter(_controller, widget.completed, widget.active),
        ),
      ),
    ),
  );
}

class _CardsPainter extends CustomPainter {
  _CardsPainter(this.animation, this.completed, this.active)
    : super(repaint: animation);
  final Animation<double> animation;
  final int completed;
  final int? active;

  Paint _line(Color color, [double width = 1]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 340, size.height / 184);
    canvas.save();
    canvas.translate(
      (size.width - 340 * scale) / 2,
      (size.height - 184 * scale) / 2,
    );
    canvas.scale(scale);
    final t = animation.value;
    for (var x = 10.0; x < 340; x += 16) {
      for (var y = 4.0; y < 184; y += 16) {
        canvas.drawCircle(
          Offset(x, y),
          .6,
          Paint()..color = const Color(0xFF222222),
        );
      }
    }
    final route = Path()
      ..moveTo(20, 172)
      ..lineTo(320, 172);
    canvas.drawPath(route, _line(const Color(0xFF292929)));
    for (var i = 1; i <= 3; i++) {
      final x = 12.0 + (i - 1) * 112;
      final isActive = i == active;
      final done = i <= completed;
      final y = isActive ? 8.0 : 16.0;
      final card = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, 92, 140),
        const Radius.circular(12),
      );
      final ink = isActive || done
          ? const Color(0xFFA4A4A4)
          : const Color(0xFF626262);
      canvas.drawLine(
        Offset(x + 46, y + 140),
        Offset(x + 46, 172),
        _line(const Color(0xFF3A3A3A)),
      );
      canvas.drawCircle(Offset(x + 46, 172), 2.5, _line(ink));
      canvas.drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              isActive ? const Color(0xFF3A3A3A) : const Color(0xFF222222),
              const Color(0xFF111111),
            ],
          ).createShader(card.outerRect),
      );
      canvas.drawRRect(card, _line(ink, isActive ? 1.3 : .8));
      canvas.drawRRect(card.deflate(4), _line(const Color(0xFF292929)));
      final chip = RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 15, y + 23, 25, 21),
        const Radius.circular(4),
      );
      canvas.drawRRect(chip, _line(ink));
      canvas.drawLine(
        Offset(x + 23, y + 23),
        Offset(x + 23, y + 44),
        _line(ink, .7),
      );
      canvas.drawLine(
        Offset(x + 15, y + 33),
        Offset(x + 40, y + 33),
        _line(ink, .7),
      );
      for (var n = 0; n < 3; n++) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(x + 57, y + 33), radius: 5.0 + n * 4),
          -.85,
          1.7,
          false,
          _line(ink, .8),
        );
      }
      for (var n = 0; n < 3; n++) {
        canvas.drawLine(
          Offset(x + 15, y + 92 + n * 7),
          Offset(x + (n == 2 ? 43 : 72), y + 92 + n * 7),
          _line(const Color(0xFF3A3A3A)),
        );
      }
      if (done) {
        final check = Path()
          ..moveTo(x + 59, y + 119)
          ..lineTo(x + 64, y + 124)
          ..lineTo(x + 75, y + 112);
        canvas.drawPath(check, _line(const Color(0xFFF5F5F5), 1.6));
      }
      if (isActive && t > 0 && t < 1) {
        canvas.save();
        canvas.clipRRect(card);
        final beam = Rect.fromLTWH(x, y - 28 + 196 * t, 92, 28);
        canvas.drawRect(
          beam,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Color(0x18A4A4A4),
                Color(0x55F5F5F5),
              ],
            ).createShader(beam),
        );
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CardsPainter oldDelegate) =>
      oldDelegate.completed != completed ||
      oldDelegate.active != active ||
      oldDelegate.animation != animation;
}
