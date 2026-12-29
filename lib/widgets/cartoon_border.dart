import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Contorno grueso con sombra dura desplazada, como una pegatina impresa.
///
/// La sombra se dibuja **dentro** del rectángulo del widget (abajo y a la
/// derecha): así no la recortan las listas ni invade a los vecinos. Con
/// [pressed] a 1 el cuerpo se hunde hasta ocupar el sitio de la sombra.
class CartoonBorder extends OutlinedBorder {
  final double radius;
  final double shadow;
  final double pressed;

  const CartoonBorder({
    super.side,
    this.radius = 18,
    this.shadow = 4,
    this.pressed = 0,
  });

  RRect _body(Rect rect) {
    final moved = shadow * pressed;
    final free = shadow - moved;
    return _rounded(
      Rect.fromLTRB(
        rect.left + moved,
        rect.top + moved,
        rect.right - free,
        rect.bottom - free,
      ),
    );
  }

  RRect _shadow(Rect rect) => _rounded(
        Rect.fromLTRB(
          rect.left + shadow,
          rect.top + shadow,
          rect.right,
          rect.bottom,
        ),
      );

  RRect _rounded(Rect rect) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius)).scaleRadii();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.fromLTRB(
        side.width,
        side.width,
        side.width + shadow,
        side.width + shadow,
      );

  /// Cuerpo y sombra juntos: los dos contornos giran en el mismo sentido, así
  /// que el relleno `nonZero` equivale a su unión.
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()
    ..addRRect(_body(rect))
    ..addRRect(pressed >= 1 ? _body(rect) : _shadow(rect));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_body(rect).deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    final body = _body(rect);
    if (shadow > 0 && pressed < 1) {
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRRect(_shadow(rect)),
          Path()..addRRect(body),
        ),
        Paint()..color = side.color,
      );
    }
    if (side.width > 0) {
      canvas.drawDRRect(
        body,
        body.deflate(side.width),
        Paint()..color = side.color,
      );
    }
  }

  @override
  CartoonBorder copyWith({
    BorderSide? side,
    double? radius,
    double? shadow,
    double? pressed,
  }) =>
      CartoonBorder(
        side: side ?? this.side,
        radius: radius ?? this.radius,
        shadow: shadow ?? this.shadow,
        pressed: pressed ?? this.pressed,
      );

  @override
  CartoonBorder scale(double t) => CartoonBorder(
        side: side.scale(t),
        radius: radius * t,
        shadow: shadow * t,
        pressed: pressed,
      );

  static CartoonBorder _lerp(CartoonBorder a, CartoonBorder b, double t) =>
      CartoonBorder(
        side: BorderSide.lerp(a.side, b.side, t),
        radius: lerpDouble(a.radius, b.radius, t)!,
        shadow: lerpDouble(a.shadow, b.shadow, t)!,
        pressed: lerpDouble(a.pressed, b.pressed, t)!,
      );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is CartoonBorder ? _lerp(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is CartoonBorder ? _lerp(this, b, t) : super.lerpTo(b, t);

  @override
  bool operator ==(Object other) =>
      other is CartoonBorder &&
      other.side == side &&
      other.radius == radius &&
      other.shadow == shadow &&
      other.pressed == pressed;

  @override
  int get hashCode => Object.hash(side, radius, shadow, pressed);
}
