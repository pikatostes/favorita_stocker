import 'package:flutter/material.dart';

import '../app_design.dart';
import '../theme.dart';

/// Logotipo de La Favorita sobre una placa blanca, como un cartel esmaltado
/// (el archivo es azul y se perdería sobre rojo o azul noche). Se usa como título en la barra superior de cada
/// pestaña (Inicio, Lista, Previsión, Turnos, Admin y Cuenta).
class AppLogo extends StatelessWidget {
  /// Alto total de la placa dentro de la barra superior.
  final double height;

  const AppLogo({super.key, this.height = 36});

  @override
  Widget build(BuildContext context) {
    final logo = Image.asset(
      'lib/img/la-favorita-logo.png',
      // En legacy no hay placa: el alto es el de la propia imagen.
      height: context.legacyUi ? height : null,
      // El logo se dibuja a 24–36 px: no hace falta decodificar el PNG a
      // 447×199 puntos.
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round(),
      fit: BoxFit.contain,
      semanticLabel: 'La Favorita',
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: context.legacyUi
          ? logo
          : Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: AppColors.milkWhite,
                borderRadius: BorderRadius.circular(AppRadii.sm),
                border: Border.all(
                  color: AppColors.vintageBlack,
                  width: AppCartoon.borderThin,
                ),
              ),
              child: logo,
            ),
    );
  }
}
