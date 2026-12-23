import 'package:flutter/material.dart';

/// Hardware card and outward radio waves, drawn on a 24-unit grid.
/// Inherits the button's icon color, including its disabled state.
class CardTapIcon extends StatelessWidget {
  const CardTapIcon({this.size = 20, this.color, super.key});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _CardTapPainter(
          color ?? IconTheme.of(context).color ?? const Color(0xFFF5F5F5),
        ),
      ),
    ),
  );
}

class _CardTapPainter extends CustomPainter {
  const _CardTapPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1.5, 6, 13.5, 12),
        const Radius.circular(2.5),
      ),
      pen,
    );
    // A single inset contact mark keeps the card legible at button size.
    canvas.drawLine(const Offset(5, 10), const Offset(5, 14), pen);
    canvas.drawPath(
      Path()
        ..moveTo(18, 9)
        ..quadraticBezierTo(20, 12, 18, 15),
      pen,
    );
    canvas.drawPath(
      Path()
        ..moveTo(21, 6)
        ..quadraticBezierTo(25, 12, 21, 18),
      pen,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CardTapPainter oldDelegate) =>
      color != oldDelegate.color;
}
