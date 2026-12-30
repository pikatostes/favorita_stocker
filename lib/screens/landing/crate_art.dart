import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme.dart';

/// Caja de botellines vista desde arriba, con una chapa por botellín.
///
/// Es el dibujo que identifica la portada: aparece en la cabecera y en la demo
/// de montaje, donde cada chapa es un botellín real del plan.
class CrateArt extends StatelessWidget {
  final int capacity;

  /// Color de cada botellín, en orden. Los huecos que falten quedan vacíos.
  final List<Color> caps;
  final Color color;
  final double width;

  const CrateArt({
    super.key,
    required this.capacity,
    required this.caps,
    required this.color,
    required this.width,
  });

  static const int _rows = 4;

  int get _columns => (capacity / _rows).ceil();

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(width, width * (_rows + 0.7) / (_columns + 0.7)),
        painter: _CratePainter(
          columns: _columns,
          rows: _rows,
          caps: caps,
          color: color,
        ),
      );
}

class _CratePainter extends CustomPainter {
  final int columns;
  final int rows;
  final List<Color> caps;
  final Color color;

  const _CratePainter({
    required this.columns,
    required this.rows,
    required this.caps,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / (columns + 0.7);
    final margin = cell * 0.35;

    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.3)),
      Paint()..color = color,
    );

    for (var i = 0; i < columns * rows; i++) {
      final center = Offset(
        margin + cell * (i % columns + 0.5),
        margin + cell * (i ~/ columns + 0.5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: cell * 0.9,
            height: cell * 0.9,
          ),
          Radius.circular(cell * 0.12),
        ),
        Paint()..color = AppColors.midnightBlue,
      );
      if (i < caps.length) _paintCap(canvas, center, cell * 0.4, caps[i]);
    }
  }

  /// Chapa con los 21 dientes de una chapa corona.
  void _paintCap(Canvas canvas, Offset center, double radius, Color cap) {
    const teeth = 21;
    final path = Path();
    for (var i = 0; i < teeth * 2; i++) {
      final r = i.isEven ? radius : radius * 0.88;
      final angle = i * pi / teeth;
      final point = center + Offset(cos(angle), sin(angle)) * r;
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = cap);
    canvas.drawCircle(
      center,
      radius * 0.64,
      Paint()
        ..color = AppColors.vintageBlack
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.1,
    );
  }

  @override
  bool shouldRepaint(_CratePainter old) =>
      old.columns != columns || old.color != color || old.caps != caps;
}
