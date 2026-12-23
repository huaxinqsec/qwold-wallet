import 'dart:math' as math;

import 'package:flutter/material.dart';

class SuccessCelebration extends StatefulWidget {
  const SuccessCelebration({
    required this.celebrate,
    required this.child,
    super.key,
  });

  final bool celebrate;
  final Widget child;

  @override
  State<SuccessCelebration> createState() => _SuccessCelebrationState();
}

class _SuccessCelebrationState extends State<SuccessCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (widget.celebrate) _startAfterLayout();
  }

  @override
  void didUpdateWidget(SuccessCelebration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.celebrate && !oldWidget.celebrate) _startAfterLayout();
  }

  void _startAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
      _controller.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  key: const Key('successCelebration'),
                  painter: _CelebrationPainter(_controller.value),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CelebrationPainter extends CustomPainter {
  const _CelebrationPainter(this.progress);

  final double progress;

  static const _colors = [
    Color(0xFF1769E8),
    Color(0xFF7C3AED),
    Color(0xFFFFC329),
    Color(0xFFFF5C7A),
    Color(0xFF21C69B),
    Color(0xFFFF8A34),
    Color(0xFF39C5FF),
    Color(0xFFFF4FD8),
    Color(0xFF9AD94B),
    Color(0xFFFFE45E),
    Color(0xFF6C63FF),
    Color(0xFFFF6B4A),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final paint = Paint()..style = PaintingStyle.fill;
    _paintBurst(canvas, size, paint, start: 0, seed: 0, particleCount: 300);
    _paintBurst(
      canvas,
      size,
      paint,
      start: .18,
      seed: 401,
      particleCount: 252,
      horizontalOffset: .07,
    );
  }

  void _paintBurst(
    Canvas canvas,
    Size size,
    Paint paint, {
    required double start,
    required int seed,
    required int particleCount,
    double horizontalOffset = 0,
  }) {
    final burstProgress = ((progress - start) / (1 - start)).clamp(0.0, 1.0);
    if (burstProgress <= 0 || burstProgress >= 1) return;
    final burstCenter = Offset(
      size.width * (.5 + horizontalOffset),
      size.height * .28,
    );

    if (burstProgress < .18) {
      final burst = Curves.easeOutCubic.transform(burstProgress / .18);
      final burstAlpha = 1 - burst;
      for (var index = 0; index < 18; index++) {
        final particleIndex = seed + 800 + index;
        final angle = index * 2.399963229728653;
        final distance = size.shortestSide * (.012 + burst * .12);
        final rotation =
            burstProgress * math.pi * (2 + _noise(particleIndex, 73) * 5) +
            _noise(particleIndex, 79) * math.pi * 2;
        final squareSize =
            size.shortestSide *
            (.008 + _noise(particleIndex, 83) * .009) *
            (1 - burst * .35);
        final particlePaint = Paint()
          ..color = _colors[index % _colors.length].withValues(
            alpha: burstAlpha,
          );
        canvas.save();
        canvas.translate(
          burstCenter.dx + math.cos(angle) * distance,
          burstCenter.dy + math.sin(angle) * distance,
        );
        canvas.rotate(rotation);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: squareSize,
            height: squareSize,
          ),
          particlePaint,
        );
        canvas.restore();
      }
    }

    for (var index = 0; index < 14; index++) {
      final time = ((burstProgress - (index % 4) * .008) / .82).clamp(0.0, 1.0);
      if (time == 0) continue;

      final particleIndex = seed + index * 5 + 2;
      final position = _particlePosition(
        size,
        particleIndex,
        time,
        horizontalOffset: horizontalOffset,
      );
      final fade = _particleFade(time);
      final ribbonPaint = Paint()
        ..color = _colors[(index + 1) % _colors.length].withValues(
          alpha: fade * .9,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8 + index % 2
        ..strokeCap = StrokeCap.round;
      final ribbon = Path()..moveTo(position.dx, position.dy);
      for (var point = 1; point <= 7; point++) {
        final tailTime = (time - point * .018).clamp(0.0, 1.0);
        final tail = _particlePosition(size, particleIndex, tailTime);
        final wave = math.sin(point * 1.7 + index) * (3 + index % 3) * time;
        ribbon.lineTo(tail.dx, tail.dy + wave);
      }

      canvas.drawPath(ribbon, ribbonPaint);
    }

    for (var index = 0; index < particleCount; index++) {
      final particleIndex = seed + index;
      final delay = _noise(particleIndex, 11) * .035;
      final time = ((burstProgress - delay) / .92).clamp(0.0, 1.0);
      if (time == 0) continue;

      final position = _particlePosition(
        size,
        particleIndex,
        time,
        horizontalOffset: horizontalOffset,
      );
      final fade = _particleFade(time);
      final spin = 1.2 + _noise(particleIndex, 23) * 5.4;
      final rotation =
          time * math.pi * spin + _noise(particleIndex, 29) * math.pi * 2;
      final squareSize = 3.0 + _noise(particleIndex, 31) * 10;

      paint.color = _colors[particleIndex % _colors.length].withValues(
        alpha: fade,
      );
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(rotation);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: squareSize,
          height: squareSize,
        ),
        paint,
      );
      canvas.restore();
    }

    for (var index = 0; index < 64; index++) {
      final particleIndex = seed + particleCount + index;
      final delay = _noise(particleIndex, 37) * .04;
      final time = ((burstProgress - delay) / .78).clamp(0.0, 1.0);
      if (time == 0) continue;

      final position = _particlePosition(
        size,
        particleIndex,
        time,
        speedScale: .22 + _noise(particleIndex, 41) * .24,
        horizontalOffset: horizontalOffset,
      );
      final fade = _particleFade(time);
      final spin = 1.4 + _noise(particleIndex, 89) * 6;
      final rotation =
          time * math.pi * spin + _noise(particleIndex, 97) * math.pi * 2;
      final squareSize = 3.0 + _noise(particleIndex, 43) * 7;
      paint.color = _colors[particleIndex % _colors.length].withValues(
        alpha: fade,
      );
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate(rotation);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: squareSize,
          height: squareSize,
        ),
        paint,
      );
      canvas.restore();
    }
  }

  Offset _particlePosition(
    Size size,
    int index,
    double time, {
    double speedScale = 1,
    double horizontalOffset = 0,
  }) {
    const goldenAngle = 2.399963229728653;
    final angleJitter = (_noise(index, 47) - .5) * .72;
    final angle = index * goldenAngle + angleJitter;
    final speed = .38 + math.pow(_noise(index, 53), .72) * 1.05;
    final origin = Offset(
      size.width * (.492 + _noise(index, 59) * .016 + horizontalOffset),
      size.height * (.274 + _noise(index, 61) * .012),
    );
    final horizontalVelocity =
        math.cos(angle) * size.width * speed * speedScale;
    final verticalVelocity =
        math.sin(angle) *
        size.height *
        speed *
        (.58 + _noise(index, 67) * .3) *
        speedScale;
    final gravity =
        size.height * (.48 + _noise(index, 71) * .58) * math.sqrt(speedScale);
    return Offset(
      origin.dx + horizontalVelocity * time,
      origin.dy + verticalVelocity * time + .5 * gravity * time * time,
    );
  }

  double _noise(int index, int salt) {
    final value = math.sin(index * 12.9898 + salt * 78.233) * 43758.5453;
    return value - value.floorToDouble();
  }

  double _particleFade(double time) {
    if (time < .08) return Curves.easeOut.transform(time / .08);
    if (time < .7) return 1;
    return (1 - (time - .7) / .3).clamp(0.0, 1.0);
  }

  @override
  bool shouldRepaint(_CelebrationPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
