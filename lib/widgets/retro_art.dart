import 'dart:math';

import 'package:flutter/material.dart';

import '../theme.dart';

/// Banda de damero, el separador característico de un diner.
class CheckerStrip extends StatelessWidget {
  final double cell;
  final int rows;
  final Color dark;
  final Color light;

  const CheckerStrip({
    super.key,
    this.cell = 8,
    this.rows = 2,
    this.dark = AppColors.vintageBlack,
    this.light = AppColors.vanillaCream,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: cell * rows,
        child: CustomPaint(painter: _CheckerPainter(cell, dark, light)),
      );
}

class _CheckerPainter extends CustomPainter {
  final double cell;
  final Color dark;
  final Color light;

  const _CheckerPainter(this.cell, this.dark, this.light);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    final path = Path();
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = y % 2; x * cell < size.width; x += 2) {
        path.addRect(Rect.fromLTWH(x * cell, y * cell, cell, cell));
      }
    }
    canvas.drawPath(path, Paint()..color = dark);
  }

  @override
  bool shouldRepaint(_CheckerPainter old) =>
      old.cell != cell || old.dark != dark || old.light != light;
}

/// Rayos de cartel que salen de [center] y pintan el fondo de [child].
class Sunburst extends StatelessWidget {
  final Color color;
  final Color ray;
  final Alignment center;
  final Widget? child;

  const Sunburst({
    super.key,
    required this.color,
    required this.ray,
    this.center = Alignment.center,
    this.child,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _SunburstPainter(color, ray, center),
        child: child,
      );
}

class _SunburstPainter extends CustomPainter {
  final Color color;
  final Color ray;
  final Alignment center;

  const _SunburstPainter(this.color, this.ray, this.center);

  @override
  void paint(Canvas canvas, Size size) {
    const rays = 16;
    final origin = center.alongSize(size);
    final reach = size.width + size.height;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    final path = Path();
    for (var i = 0; i < rays; i++) {
      final from = i * 2 * pi / rays;
      final to = from + pi / rays;
      path
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(origin.dx + cos(from) * reach, origin.dy + sin(from) * reach)
        ..lineTo(origin.dx + cos(to) * reach, origin.dy + sin(to) * reach)
        ..close();
    }
    canvas.drawPath(path, Paint()..color = ray);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SunburstPainter old) =>
      old.color != color || old.ray != ray || old.center != center;
}

/// Explosión publicitaria con contorno grueso y [child] centrado.
class Starburst extends StatelessWidget {
  final double size;
  final Color color;
  final Color ink;
  final Widget child;

  const Starburst({
    super.key,
    required this.size,
    required this.color,
    required this.ink,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _StarburstPainter(color, ink),
        child: SizedBox.square(dimension: size, child: Center(child: child)),
      );
}

class _StarburstPainter extends CustomPainter {
  final Color color;
  final Color ink;

  const _StarburstPainter(this.color, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    const points = 14;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? radius : radius * 0.8;
      final angle = i * pi / points - pi / 2;
      final point = center + Offset(cos(angle), sin(angle)) * r;
      i == 0
          ? path.moveTo(point.dx, point.dy)
          : path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(_StarburstPainter old) =>
      old.color != color || old.ink != ink;
}

/// Expresión de la mascota.
enum MascotMood { happy, worried }

/// Mascota de la casa: un vaso de refresco con gorro de camarero, guantes
/// blancos y zapatones. Saluda una sola vez al aparecer, y se queda quieta si
/// el sistema pide reducir el movimiento.
class RetroMascot extends StatefulWidget {
  final double height;
  final MascotMood mood;

  const RetroMascot({
    super.key,
    this.height = 120,
    this.mood = MascotMood.happy,
  });

  @override
  State<RetroMascot> createState() => _RetroMascotState();
}

class _RetroMascotState extends State<RetroMascot>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _wave.value = 1;
    } else {
      _wave.forward();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(
            widget.height * _MascotPainter.width / _MascotPainter.height,
            widget.height,
          ),
          painter: _MascotPainter(
            _wave,
            widget.mood,
            halo: Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      );
}

class _MascotPainter extends CustomPainter {
  /// Lienzo de referencia: todas las coordenadas del dibujo se dan en él.
  static const double width = 210;
  static const double height = 260;

  static const _ink = AppColors.vintageBlack;

  final Animation<double> wave;
  final MascotMood mood;

  /// Filo crema bajo brazos y piernas, para que se vean sobre fondo oscuro.
  final bool halo;

  _MascotPainter(this.wave, this.mood, {required this.halo})
      : super(repaint: wave);

  void _limb(Canvas canvas, Path path) {
    if (halo) canvas.drawPath(path, _line(14, AppColors.vanillaCream));
    canvas.drawPath(path, _line(9));
  }

  static Paint _fill(Color color) => Paint()..color = color;

  static Paint _line(double width, [Color color = _ink]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = width;

  void _shape(Canvas canvas, Path path, Color color, [double stroke = 5]) {
    canvas.drawPath(path, _fill(color));
    canvas.drawPath(path, _line(stroke));
  }

  void _oval(Canvas canvas, Rect rect, Color color, [double stroke = 5]) =>
      _shape(canvas, Path()..addOval(rect), color, stroke);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / width, size.height / height);

    // Pajita, por detrás del vaso.
    final straw = Path()
      ..moveTo(143, 70)
      ..lineTo(153, 22)
      ..lineTo(180, 14);
    canvas.drawPath(straw, _line(17));
    canvas.drawPath(straw, _line(8, AppColors.mustardYellow));

    // Piernas y zapatos.
    _limb(
      canvas,
      Path()
        ..moveTo(82, 205)
        ..lineTo(76, 236)
        ..moveTo(118, 205)
        ..lineTo(126, 236),
    );
    _oval(
        canvas, const Rect.fromLTWH(38, 229, 50, 26), AppColors.mustardYellow);
    _oval(
        canvas, const Rect.fromLTWH(114, 229, 50, 26), AppColors.mustardYellow);

    _paintArms(canvas);

    // Vaso: cara blanca y base turquesa.
    final cup = Path()
      ..moveTo(46, 78)
      ..lineTo(154, 78)
      ..lineTo(142, 200)
      ..quadraticBezierTo(141, 210, 131, 210)
      ..lineTo(69, 210)
      ..quadraticBezierTo(59, 210, 58, 200)
      ..close();
    canvas.drawPath(cup, _fill(AppColors.milkWhite));
    canvas.save();
    canvas.clipPath(cup);
    canvas.drawRect(
      const Rect.fromLTRB(0, 176, width, height),
      _fill(AppColors.dinerTurquoise),
    );
    canvas.drawLine(const Offset(0, 176), const Offset(width, 176), _line(4));
    canvas.restore();
    canvas.drawPath(cup, _line(6));

    // Gorro y tapa.
    final hat = Path()
      ..moveTo(60, 66)
      ..lineTo(70, 28)
      ..quadraticBezierTo(98, 40, 126, 28)
      ..lineTo(134, 66)
      ..close();
    _shape(canvas, hat, AppColors.milkWhite);
    canvas.save();
    canvas.clipPath(hat);
    canvas.drawRect(
      const Rect.fromLTRB(0, 50, width, 66),
      _fill(AppColors.dinerRed),
    );
    canvas.restore();
    canvas.drawPath(hat, _line(5));
    _shape(
      canvas,
      Path()
        ..addRRect(RRect.fromRectAndRadius(
          const Rect.fromLTWH(38, 64, 124, 20),
          const Radius.circular(10),
        )),
      AppColors.mustardYellow,
    );

    _paintFace(canvas);
    canvas.restore();
  }

  void _paintArms(Canvas canvas) {
    _limb(
      canvas,
      Path()
        ..moveTo(54, 142)
        ..quadraticBezierTo(16, 146, 28, 176),
    );
    _oval(
        canvas, const Rect.fromLTWH(16, 168, 28, 28), AppColors.milkWhite, 4.5);

    const shoulder = Offset(148, 138);
    final t = wave.value;
    canvas.save();
    canvas.translate(shoulder.dx, shoulder.dy);
    canvas.rotate(sin(t * pi * 5) * 0.28 * (1 - t));
    canvas.translate(-shoulder.dx, -shoulder.dy);
    _limb(
      canvas,
      Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..quadraticBezierTo(182, 138, 182, 108),
    );
    for (final (x, y, angle) in const [
      (171.0, 84.0, -0.35),
      (183.0, 80.0, 0.0),
      (195.0, 85.0, 0.35),
    ]) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      _oval(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: 11, height: 22),
        AppColors.milkWhite,
        4,
      );
      canvas.restore();
    }
    _oval(
        canvas, const Rect.fromLTWH(168, 85, 30, 28), AppColors.milkWhite, 4.5);
    canvas.restore();
  }

  void _paintFace(Canvas canvas) {
    final worried = mood == MascotMood.worried;
    for (final x in const [82.0, 118.0]) {
      final eye =
          Rect.fromCenter(center: Offset(x, 116), width: 25, height: 36);
      _oval(canvas, eye, AppColors.milkWhite, 4);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + 2, 121), width: 12, height: 19),
        _fill(_ink),
      );
      canvas.drawCircle(Offset(x + 4, 115), 3, _fill(AppColors.milkWhite));
    }
    canvas.drawCircle(const Offset(65, 145), 7, _fill(AppColors.peachSoda));
    canvas.drawCircle(const Offset(135, 145), 7, _fill(AppColors.peachSoda));

    if (worried) {
      canvas.drawLine(const Offset(68, 96), const Offset(84, 90), _line(5));
      canvas.drawLine(const Offset(116, 90), const Offset(132, 96), _line(5));
      canvas.drawPath(
        Path()
          ..moveTo(84, 160)
          ..quadraticBezierTo(100, 142, 116, 160),
        _line(5),
      );
      return;
    }
    final mouth = Path()
      ..moveTo(78, 143)
      ..quadraticBezierTo(100, 151, 122, 143)
      ..quadraticBezierTo(118, 168, 100, 168)
      ..quadraticBezierTo(82, 168, 78, 143)
      ..close();
    canvas.drawPath(mouth, _fill(_ink));
    canvas.save();
    canvas.clipPath(mouth);
    canvas.drawOval(
      const Rect.fromLTWH(86, 156, 28, 18),
      _fill(AppColors.dinerRed),
    );
    canvas.restore();
    canvas.drawPath(mouth, _line(4.5));
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.mood != mood || old.wave != wave || old.halo != halo;
}
