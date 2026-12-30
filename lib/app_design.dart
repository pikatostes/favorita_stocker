import 'package:flutter/material.dart';

import 'theme.dart';

/// Puntos de corte y medidas compartidas de La Favorita Stocker.
///
/// Toda decisión responsive debe salir de aquí (o de los componentes que usan
/// estas constantes) para que la app se comporte igual en todas las pantallas.
abstract final class AppBreakpoints {
  /// Móvil: menos de 600 px.
  static const double mobileMax = 600;

  /// Tablet: de 600 px (incluido) a 1024 px (excluido).
  static const double tabletMin = 600;
  static const double tabletMax = 1024;

  /// Escritorio: 1024 px o más.
  static const double desktopMin = 1024;

  /// Escritorio amplio: 1440 px o más de ancho de ventana. A partir de aquí
  /// las vistas operativas usan paneles laterales, rejillas de varias columnas
  /// y un ancho de contenido mayor.
  static const double wideMin = 1440;

  /// A partir de este ancho de contenido el dashboard usa dos columnas.
  static const double twoColumnContent = 900;

  /// Anchos útiles (sin menú ni márgenes) a partir de los que la cuadrícula
  /// de Inicio del administrador pasa a formato medio y grande.
  static const double dashboardMedium = 600;
  static const double dashboardLarge = 1040;

  /// Ancho máximo del contenido para no estirar tarjetas en monitores grandes.
  static const double contentMaxWidth = 1240;

  /// Ancho máximo del contenido operativo en pantallas amplias. Las vistas de
  /// lectura y los formularios mantienen límites más estrechos.
  static const double wideContentMaxWidth = 1640;

  /// A partir de este ancho de contenido el dashboard usa tres columnas.
  static const double threeColumnContent = 1280;

  /// Ancho recomendado para pantallas de lectura/formularios.
  static const double formMaxWidth = 720;

  /// Ancho de la barra inferior en móvil (sin contar el área segura).
  static const double bottomBarHeight = 70;

  /// Aire bajo las etiquetas de la barra inferior.
  static const double bottomBarInset = 8;

  /// Ancho del menú lateral compacto (tablet).
  static const double railWidth = 88;

  /// Ancho del sidebar extendido y contraído en escritorio.
  static const double sidebarWidth = 256;
  static const double sidebarCollapsedWidth = 80;

  static bool isMobile(double width) => width < mobileMax;

  static bool isTablet(double width) =>
      width >= tabletMin && width < desktopMin;

  static bool isDesktop(double width) => width >= desktopMin;

  static bool isWide(double width) => width >= wideMin;

  /// Ancho máximo de una vista operativa según el ancho de ventana.
  static double operationalWidth(double windowWidth) =>
      isWide(windowWidth) ? wideContentMaxWidth : contentMaxWidth;

  /// Máximo de columnas razonable para una rejilla de tarjetas.
  static int gridColumns(
    double width, {
    int min = 2,
    int max = 5,
    double minTileWidth = 160,
  }) {
    final columns = (width / minTileWidth).floor();
    return columns.clamp(min, max);
  }
}

/// Escala de espaciado basada en múltiplos de 4 px.
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Radios compartidos para superficies, controles y píldoras.
abstract final class AppRadii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double xl = 24;
  static const double pill = 999;
}

/// Trazo «cartoon»: contornos gruesos y sombra dura, como pegatinas impresas.
abstract final class AppCartoon {
  /// Tarjetas, diálogos y carteles. La guía propone 3 px; en un panel con
  /// muchas tarjetas pesa demasiado y se queda en 1,5.
  static const double border = 1.5;

  /// Controles, insignias y elementos repetidos en listas densas.
  static const double borderThin = 1.5;

  /// Desplazamiento de la sombra. Corto: en tarjetas apiladas, una sombra
  /// mayor se lee como una franja negra entre una y otra.
  static const double shadow = 2.5;
  static const double shadowThin = 1.5;
}

/// Medidas mínimas de interacción táctil.
abstract final class AppSizes {
  static const double touchTarget = 48;
  static const double controlHeight = 40;
  static const double inputHeight = 48;
  static const double avatar = 40;
  static const double productThumb = 48;
}

/// Colores semánticos que Material no incluye de serie (éxito, aviso, info).
///
/// Se registran como [ThemeExtension] para conservar el contraste en los dos
/// modos y no repartir colores sueltos por las pantallas.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color info;
  final Color infoContainer;
  final Color onInfoContainer;

  const AppSemanticColors({
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
  });

  /// Los de la guía: bloques planos de la paleta, sin verdes ni ocres propios.
  static const diner = AppSemanticColors(
    success: AppColors.midnightBlue,
    successContainer: AppColors.dinerTurquoise,
    onSuccessContainer: AppColors.vintageBlack,
    warning: AppColors.vintageBlack,
    warningContainer: AppColors.mustardYellow,
    onWarningContainer: AppColors.vintageBlack,
    info: AppColors.midnightBlue,
    infoContainer: AppColors.peachSoda,
    onInfoContainer: AppColors.vintageBlack,
  );

  static const light = AppSemanticColors(
    success: Color(0xFF2F6B45),
    successContainer: Color(0xFFDCEFE3),
    onSuccessContainer: Color(0xFF1B4028),
    warning: Color(0xFF8A5A00),
    warningContainer: Color(0xFFFBE7C0),
    onWarningContainer: Color(0xFF4A2E00),
    info: Color(0xFF263C56),
    infoContainer: Color(0xFFD5EEEB),
    onInfoContainer: Color(0xFF263C56),
  );

  /// Tonos claros del modo legacy: el azul informativo original.
  static const legacyLight = AppSemanticColors(
    success: Color(0xFF2F6B45),
    successContainer: Color(0xFFDCEFE3),
    onSuccessContainer: Color(0xFF1B4028),
    warning: Color(0xFF8A5A00),
    warningContainer: Color(0xFFFBE7C0),
    onWarningContainer: Color(0xFF4A2E00),
    info: Color(0xFF0A5C8C),
    infoContainer: Color(0xFFD7EAF5),
    onInfoContainer: Color(0xFF063B5B),
  );

  static const dark = AppSemanticColors(
    success: Color(0xFF8ED6A8),
    successContainer: Color(0xFF203A2A),
    onSuccessContainer: Color(0xFFC9F2D8),
    warning: Color(0xFFF2BE5C),
    warningContainer: Color(0xFF3A2A10),
    onWarningContainer: Color(0xFFFFE1A6),
    info: Color(0xFF7CC7F0),
    infoContainer: Color(0xFF113244),
    onInfoContainer: Color(0xFFC7E9FA),
  );

  static AppSemanticColors of(BuildContext context) =>
      Theme.of(context).extension<AppSemanticColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? info,
    Color? infoContainer,
    Color? onInfoContainer,
  }) =>
      AppSemanticColors(
        success: success ?? this.success,
        successContainer: successContainer ?? this.successContainer,
        onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
        warning: warning ?? this.warning,
        warningContainer: warningContainer ?? this.warningContainer,
        onWarningContainer: onWarningContainer ?? this.onWarningContainer,
        info: info ?? this.info,
        infoContainer: infoContainer ?? this.infoContainer,
        onInfoContainer: onInfoContainer ?? this.onInfoContainer,
      );

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      successContainer:
          Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer:
          Color.lerp(onSuccessContainer, other.onSuccessContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
    );
  }
}

/// Tono visual de un indicador o alerta.
enum AppTone { neutral, info, success, warning, danger }

/// Colores resueltos de un [AppTone] para el tema actual.
@immutable
class AppToneColors {
  final Color foreground;
  final Color background;
  final Color border;

  const AppToneColors({
    required this.foreground,
    required this.background,
    required this.border,
  });
}

AppToneColors appToneColors(BuildContext context, AppTone tone) {
  final scheme = Theme.of(context).colorScheme;
  final semantic = AppSemanticColors.of(context);
  if (context.legacyUi) return _legacyToneColors(scheme, semantic, tone);

  switch (tone) {
    case AppTone.neutral:
      final background = scheme.surfaceContainerHigh;
      return AppToneColors(
        foreground: scheme.onSurfaceVariant,
        background: background,
        border: scheme.outlineVariant,
      );
    case AppTone.info:
      return AppToneColors(
        foreground: semantic.onInfoContainer,
        background: semantic.infoContainer,
        border: scheme.outline,
      );
    case AppTone.success:
      return AppToneColors(
        foreground: semantic.onSuccessContainer,
        background: semantic.successContainer,
        border: scheme.outline,
      );
    case AppTone.warning:
      return AppToneColors(
        foreground: semantic.onWarningContainer,
        background: semantic.warningContainer,
        border: scheme.outline,
      );
    case AppTone.danger:
      return AppToneColors(
        foreground: scheme.onErrorContainer,
        background: scheme.errorContainer,
        border: scheme.outline,
      );
  }
}

/// Modo legacy: texto en el color del tono y borde suave del mismo color.
AppToneColors _legacyToneColors(
  ColorScheme scheme,
  AppSemanticColors semantic,
  AppTone tone,
) {
  final (foreground, background) = switch (tone) {
    AppTone.neutral => (scheme.onSurfaceVariant, scheme.surfaceContainerHigh),
    AppTone.info => (semantic.info, semantic.infoContainer),
    AppTone.success => (semantic.success, semantic.successContainer),
    AppTone.warning => (semantic.warning, semantic.warningContainer),
    AppTone.danger => (scheme.error, scheme.errorContainer),
  };
  return AppToneColors(
    foreground: foreground,
    background: background,
    border: tone == AppTone.neutral
        ? scheme.outlineVariant
        : Color.alphaBlend(foreground.withValues(alpha: 0.35), background),
  );
}

/// Marca en el tema si la interfaz activa es la antigua (modo legacy).
///
/// Va en el tema, y no en una variable global, para que los widgets se
/// reconstruyan solos al cambiar de modo.
class AppUiMode extends ThemeExtension<AppUiMode> {
  final bool legacy;

  const AppUiMode({required this.legacy});

  @override
  AppUiMode copyWith({bool? legacy}) =>
      AppUiMode(legacy: legacy ?? this.legacy);

  @override
  AppUiMode lerp(ThemeExtension<AppUiMode>? other, double t) =>
      other is AppUiMode && t >= 0.5 ? other : this;
}

extension AppUiModeTheme on ThemeData {
  bool get legacyUi => extension<AppUiMode>()?.legacy ?? false;
}

/// Atajos de lectura del layout compartidos por las pantallas.
extension AppLayoutContext on BuildContext {
  Size get appSize => MediaQuery.sizeOf(this);
  double get appWidth => MediaQuery.sizeOf(this).width;
  bool get isMobileLayout => AppBreakpoints.isMobile(appWidth);
  bool get isTabletLayout => AppBreakpoints.isTablet(appWidth);
  bool get isDesktopLayout => AppBreakpoints.isDesktop(appWidth);
  bool get isWideLayout => AppBreakpoints.isWide(appWidth);

  /// Ancho máximo para vistas operativas: se amplía en escritorio amplio.
  double get operationalMaxWidth => AppBreakpoints.operationalWidth(appWidth);

  AppSemanticColors get semanticColors => AppSemanticColors.of(this);

  /// `true` si se muestra la interfaz anterior al rediseño.
  bool get legacyUi => Theme.of(this).legacyUi;

  /// Un texto y un botón no caben lado a lado en [width] con el tamaño de
  /// letra actual: el botón debe ir debajo.
  bool stacksAction(double width) =>
      width / (MediaQuery.textScalerOf(this).scale(14) / 14) < 270;

  /// Colores de un día cerrado por excepción en los calendarios.
  ({Color fill, Color text}) get closedDayColors {
    final scheme = Theme.of(this).colorScheme;
    return legacyUi
        ? (fill: scheme.errorContainer, text: scheme.onErrorContainer)
        : (fill: scheme.tertiaryContainer, text: scheme.onTertiaryContainer);
  }

  /// Padding exterior coherente según el tamaño de ventana.
  EdgeInsets get pagePadding {
    if (isMobileLayout) {
      return const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.lg,
      );
    }
    if (isTabletLayout) {
      return const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.xl,
      );
    }
    return const EdgeInsets.fromLTRB(
      AppSpacing.xl,
      AppSpacing.lg,
      AppSpacing.xl,
      AppSpacing.xl,
    );
  }
}
