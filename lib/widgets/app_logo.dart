import 'package:flutter/material.dart';

import '../app_design.dart';
import '../db.dart';
import '../theme.dart';
import '../venue_setup.dart';

/// Logotipo del establecimiento activo o, si no tiene, su nombre (el de la app
/// antes de entrar en uno). Va sobre una placa blanca, como un cartel
/// esmaltado, para que se lea con cualquier paleta. Se usa como título en la
/// barra superior de cada pestaña.
class AppLogo extends StatelessWidget {
  /// Alto total de la placa dentro de la barra superior.
  final double height;

  final AlignmentGeometry alignment;

  /// Nombre a mostrar en vez del guardado, para la vista previa.
  final String? name;

  const AppLogo({
    super.key,
    this.height = 36,
    this.alignment = Alignment.centerLeft,
    this.name,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VenueSetup>(
        valueListenable: venueSetup,
        builder: (context, setup, _) => _build(context, setup),
      );

  Widget _build(BuildContext context, VenueSetup setup) {
    final legacy = context.legacyUi;
    final label = this.name ?? setup.name ?? appName;
    final path = setup.logoPath;
    final name = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: height * 0.5,
        height: 1.2,
        fontWeight: FontWeight.w800,
        // En legacy hereda el color de la barra: no hay placa.
        color: legacy ? null : AppColors.vintageBlack,
      ),
    );
    final Widget logo;
    if (path == null) {
      logo = name;
    } else {
      // Se dibuja a 24–56 px: no hace falta decodificar la imagen entera.
      final pixels = (height * MediaQuery.devicePixelRatioOf(context)).round();
      final ImageProvider<Object> image;
      if (path.startsWith('asset:')) {
        image = AssetImage(path.substring('asset:'.length));
      } else {
        image = NetworkImage(Db.i.logoPublicUrl(path));
      }
      logo = Image(
        image: ResizeImage(image, height: pixels),
        height: legacy ? height : null,
        fit: BoxFit.contain,
        semanticLabel: label,
        // Sin conexión o si el archivo ya no existe.
        errorBuilder: (_, __, ___) => name,
      );
    }
    return Align(
      alignment: alignment,
      child: legacy
          ? logo
          : Container(
              height: height,
              padding: EdgeInsets.symmetric(horizontal: path == null ? 10 : 4),
              decoration: BoxDecoration(
                color: AppColors.milkWhite,
                borderRadius: BorderRadius.circular(AppRadii.sm),
                border: Border.all(
                  color: Theme.of(context).colorScheme.shadow,
                  width: AppCartoon.borderThin,
                ),
              ),
              // `Align` con factor 1: centra el texto sin ensanchar la placa.
              child: Align(widthFactor: 1, child: logo),
            ),
    );
  }
}
