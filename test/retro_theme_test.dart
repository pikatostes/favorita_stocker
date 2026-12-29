import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/app_design.dart';
import 'package:stock_bar/theme.dart';
import 'package:stock_bar/widgets/cartoon_border.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  test('la paleta diner es la predeterminada', () {
    expect(selectedPalette.value.id, 'diner');
    expect(AppPalettes.byId('desconocida').id, 'diner');
  });

  test('se ve igual con el sistema en modo oscuro', () {
    expect(AppPalettes.diner.dark, same(AppPalettes.diner.light));
  });

  final s = AppPalettes.diner.light.colorScheme;
  final tones = AppPalettes.diner.light.extension<AppSemanticColors>()!;

  test('solo usa los ocho colores de la guía', () {
    final guide = {
      const Color(0xFFC93232),
      const Color(0xFFFFF0D5),
      const Color(0xFF55B9B0),
      const Color(0xFFF1C64B),
      const Color(0xFF263C56),
      const Color(0xFFE7A17D),
      const Color(0xFF30251F),
      const Color(0xFFFFFFFF),
    };
    final used = {
      s.primary, s.onPrimary, s.primaryContainer, s.onPrimaryContainer, //
      s.secondary, s.onSecondary, s.secondaryContainer, s.onSecondaryContainer,
      s.tertiary, s.onTertiary, s.tertiaryContainer, s.onTertiaryContainer,
      s.error, s.onError, s.errorContainer, s.onErrorContainer,
      s.surface, s.onSurface, s.onSurfaceVariant, s.surfaceDim, s.surfaceBright,
      s.surfaceContainerLowest, s.surfaceContainerLow, s.surfaceContainer,
      s.surfaceContainerHigh, s.surfaceContainerHighest,
      s.outline, s.outlineVariant, s.shadow, s.scrim,
      s.inverseSurface, s.onInverseSurface, s.inversePrimary,
      tones.success, tones.successContainer, tones.onSuccessContainer,
      tones.warning, tones.warningContainer, tones.onWarningContainer,
      tones.info, tones.infoContainer, tones.onInfoContainer,
    };
    expect(used.difference(guide), isEmpty);
  });

  test('los textos cumplen contraste AA', () {
    final pairs = {
      'primary': (s.onPrimary, s.primary),
      'primaryContainer': (s.onPrimaryContainer, s.primaryContainer),
      'secondary': (s.onSecondary, s.secondary),
      'secundario sobre turquesa': (s.onSurfaceVariant, s.secondaryContainer),
      'tertiary': (s.onTertiary, s.tertiary),
      'tertiaryContainer': (s.onTertiaryContainer, s.tertiaryContainer),
      'errorContainer': (s.onErrorContainer, s.errorContainer),
      'texto sobre fondo': (s.onSurface, s.surface),
      'secundario sobre fondo': (s.onSurfaceVariant, s.surface),
      'titular sobre fondo': (s.primary, s.surface),
      'titular sobre tarjeta': (s.primary, s.surfaceContainerLow),
      'success': (tones.onSuccessContainer, tones.successContainer),
      'warning': (tones.onWarningContainer, tones.warningContainer),
      'info': (tones.onInfoContainer, tones.infoContainer),
    };
    for (final MapEntry(:key, value: (ink, paper)) in pairs.entries) {
      expect(_contrast(ink, paper), greaterThanOrEqualTo(4.5), reason: key);
    }
  });

  test('CartoonBorder reserva la sombra dentro del widget y se hunde', () {
    const rect = Rect.fromLTWH(0, 0, 100, 50);
    const border = CartoonBorder(
      side: BorderSide(width: 2),
      radius: 10,
      shadow: 4,
    );
    expect(border.getOuterPath(rect).getBounds(), rect);
    expect(
      border.getInnerPath(rect).getBounds(),
      const Rect.fromLTRB(2, 2, 94, 44),
    );
    expect(
      border.copyWith(pressed: 1).getOuterPath(rect).getBounds(),
      const Rect.fromLTRB(4, 4, 100, 50),
    );
    final half = ShapeBorder.lerp(border, border.copyWith(pressed: 1), 0.5);
    expect(half, border.copyWith(pressed: 0.5));
  });
}
