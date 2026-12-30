import 'package:flutter/material.dart';

import '../app_design.dart';
import '../theme.dart';
import 'cartoon_border.dart';
import 'retro_art.dart';

/// Contorno y sombra finos para tarjetas largas o apiladas, donde los de `Card`
/// pesan demasiado. `null` en legacy: vale el del tema.
ShapeBorder? softCardShape(BuildContext context) {
  final theme = Theme.of(context);
  return theme.legacyUi
      ? null
      : CartoonBorder(
          side: BorderSide(
            color: theme.colorScheme.outlineVariant,
            width: AppCartoon.borderThin,
          ),
          radius: AppRadii.lg,
          shadow: AppCartoon.shadowThin,
        );
}

/// Botón con contorno pero sin sombra, para acciones secundarias dentro de una
/// tarjeta. `null` en legacy: vale el del tema.
ButtonStyle? softButtonStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.legacyUi
      ? null
      : OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ).copyWith(
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        );
}

/// Difumina los bordes de un contenido con scroll horizontal mientras quede
/// algo fuera de la vista por ese lado.
class EdgeFade extends StatefulWidget {
  final Widget child;

  const EdgeFade({super.key, required this.child});

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  bool _before = false;
  bool _after = false;

  bool _update(ScrollMetrics metrics) {
    final before = metrics.extentBefore > 1;
    final after = metrics.extentAfter > 1;
    if (before != _before || after != _after) {
      setState(() {
        _before = before;
        _after = after;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) => _update(notification.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) => _update(notification.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: [
                _before ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                _after ? Colors.transparent : Colors.black,
              ],
              stops: const [0, 0.12, 0.88, 1],
            ).createShader(bounds),
            child: widget.child,
          ),
        ),
      );
}

/// Fondo y contorno de una tarjeta resaltada (al llegar desde un aviso).
({Color color, ShapeBorder shape}) highlightedCardStyle(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final side = BorderSide(color: scheme.primary, width: AppCartoon.border);
  return theme.legacyUi
      ? (
          color: Color.alphaBlend(
            scheme.primary.withValues(alpha: 0.10),
            scheme.surfaceContainerLow,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: side,
          ),
        )
      : (
          color: scheme.surfaceContainerHigh,
          shape: CartoonBorder(
            side: side,
            radius: AppRadii.lg,
            shadow: AppCartoon.shadow,
          ),
        );
}

/// Tarjeta de sección con un icono y un título, seguida de su contenido.
class AppSectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;
  final bool dense;

  /// Panel principal de la pantalla: título de rótulo e icono destacado. Debe
  /// haber como mucho uno por pantalla.
  final bool prominent;

  const AppSectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.margin = EdgeInsets.zero,
    this.trailing,
    this.padding,
    this.dense = false,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gap = dense ? AppSpacing.sm : AppSpacing.md;
    final legacy = theme.legacyUi;
    // El modo legacy no distingue un panel principal.
    final prominent = this.prominent && !legacy;
    final iconBox = legacy ? (dense ? 26.0 : 30.0) : (dense ? 28.0 : 34.0);
    return Card(
      margin: margin,
      child: Padding(
        padding: padding ??
            EdgeInsets.fromLTRB(
              dense ? AppSpacing.md : AppSpacing.lg,
              dense ? AppSpacing.md : AppSpacing.lg,
              dense ? AppSpacing.md : AppSpacing.lg,
              dense ? AppSpacing.md : AppSpacing.lg,
            ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: iconBox,
                  height: iconBox,
                  decoration: BoxDecoration(
                    color: prominent || legacy
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHigh,
                    shape: legacy ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius:
                        legacy ? BorderRadius.circular(AppRadii.sm) : null,
                  ),
                  child: Icon(
                    icon,
                    size: dense ? (legacy ? 16 : 15) : 18,
                    color: prominent || legacy
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: prominent
                          ? theme.textTheme.titleLarge
                              ?.copyWith(color: theme.colorScheme.onSurface)
                          : (dense
                                  ? theme.textTheme.titleSmall
                                  : theme.textTheme.titleMedium)
                              ?.copyWith(
                              fontWeight:
                                  legacy ? FontWeight.w700 : FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  trailing!,
                ],
              ],
            ),
            SizedBox(height: gap),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Texto secundario y atenuado.
class MutedText extends StatelessWidget {
  final String text;
  final TextAlign textAlign;
  final int? maxLines;

  const MutedText(
    this.text, {
    super.key,
    this.textAlign = TextAlign.start,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Línea de aviso con el icono y el color de advertencia del sistema.
class WarningLine extends StatelessWidget {
  final String text;

  const WarningLine(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      AlertBanner(message: text, tone: AppTone.warning, dense: true);
}

/// Píldora de estado reutilizable (abierto, cerrado, borrador, etc.).
class StatusPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final AppTone tone;
  final bool dense;

  const StatusPill({
    super.key,
    required this.label,
    this.icon,
    this.tone = AppTone.neutral,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = appToneColors(context, tone);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? AppSpacing.sm : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 13 : 15, color: colors.foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (dense
                      ? theme.textTheme.labelSmall
                      : theme.textTheme.labelMedium)
                  ?.copyWith(
                color: colors.foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Aviso o alerta con fondo tonal y acción opcional.
class AlertBanner extends StatelessWidget {
  final String message;
  final String? title;
  final IconData? icon;
  final AppTone tone;
  final bool dense;
  final Widget? action;

  const AlertBanner({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.tone = AppTone.info,
    this.dense = false,
    this.action,
  });

  @override
  Widget build(BuildContext context) => action == null || context.legacyUi
      ? _banner(context, stacked: false)
      : LayoutBuilder(
          builder: (context, constraints) => _banner(
            context,
            stacked: context.stacksAction(constraints.maxWidth),
          ),
        );

  Widget _banner(BuildContext context, {required bool stacked}) {
    final theme = Theme.of(context);
    final colors = appToneColors(context, tone);
    final fallbackIcon = switch (tone) {
      AppTone.success => Icons.check_circle_outline,
      AppTone.warning => Icons.warning_amber_rounded,
      AppTone.danger => Icons.error_outline,
      AppTone.info => Icons.info_outline,
      AppTone.neutral => Icons.circle_outlined,
    };
    final legacy = theme.legacyUi;
    return Container(
      padding: EdgeInsets.all(dense ? 10 : AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: legacy ? Border.all(color: colors.border) : null,
      ),
      child: Row(
        crossAxisAlignment: action == null || legacy || stacked
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Icon(
            icon ?? fallbackIcon,
            size: dense ? 16 : 19,
            color: colors.foreground,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      title!,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Text(
                  message,
                  style: (dense
                          ? theme.textTheme.bodySmall
                          : theme.textTheme.bodyMedium)
                      ?.copyWith(color: colors.foreground),
                ),
                if (action != null && stacked) _action(theme, colors),
              ],
            ),
          ),
          if (action != null && !stacked) ...[
            const SizedBox(width: AppSpacing.sm),
            _action(theme, colors),
          ],
        ],
      ),
    );
  }

  Widget _action(ThemeData theme, AppToneColors colors) => theme.legacyUi
      ? action!
      // El rojo de los enlaces no se lee sobre mostaza ni melocotón.
      : TextButtonTheme(
          data: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: colors.foreground,
            ).merge(theme.textButtonTheme.style),
          ),
          child: action!,
        );
}

/// Dato destacado con etiqueta e icono. Se usa en dashboards y resúmenes.
class AppStatTile extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final AppTone tone;
  final String? hint;
  final bool dense;

  const AppStatTile({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.tone = AppTone.neutral,
    this.hint,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = appToneColors(context, tone);
    final legacy = theme.legacyUi;
    final text = theme.textTheme;
    return Container(
      padding: EdgeInsets.all(dense ? 10 : AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: legacy ? Border.all(color: colors.border) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                // En tres columnas de móvil el icono cortaría la etiqueta.
                if (legacy || constraints.maxWidth >= 96) ...[
                  Icon(icon, size: dense ? 14 : 16, color: colors.foreground),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (dense
                            ? theme.textTheme.labelSmall
                            : theme.textTheme.labelMedium)
                        ?.copyWith(color: colors.foreground),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: dense ? 4 : 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: legacy
                ? (dense ? text.titleMedium : text.headlineSmall)?.copyWith(
                    color: colors.foreground,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  )
                : (dense ? text.headlineSmall : text.headlineMedium)?.copyWith(
                    color: colors.foreground,
                    fontFamily: AppFonts.display,
                    fontWeight: FontWeight.w400,
                    height: 1.05,
                  ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              maxLines: 2,
              style: theme.textTheme.bodySmall?.copyWith(
                color: legacy
                    ? colors.foreground.withValues(alpha: 0.82)
                    : colors.foreground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Fila de estadísticas con columnas del mismo ancho. Se conserva para usos
/// sencillos; [AppStatTile] ofrece más jerarquía visual.
class AppStat {
  final String value;
  final String label;
  final Color color;

  const AppStat({
    required this.value,
    required this.label,
    required this.color,
  });
}

class AppStatsRow extends StatelessWidget {
  final List<AppStat> stats;

  const AppStatsRow({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        for (final stat in stats)
          Expanded(
            child: Column(
              children: [
                Text(
                  stat.value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: stat.color,
                    fontWeight: theme.legacyUi ? FontWeight.w800 : null,
                  ),
                ),
                Text(
                  stat.label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Cabecera de pantalla que se adapta al ancho: título, subtítulo y acciones.
///
/// En móvil las acciones pasan a una fila aparte para evitar que el título se
/// comprima o que aparezcan botones sin contexto.
class AppPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? eyebrow;
  final Widget? leading;
  final List<Widget> actions;
  final EdgeInsetsGeometry padding;
  final bool compact;

  /// Mantiene las acciones en la misma fila que el título aunque el ancho sea
  /// reducido. Se usa con controles compactos que deben quedar dentro de la
  /// cabecera, como los de la lista de montaje.
  final bool inlineActions;

  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.leading,
    this.actions = const [],
    this.padding = EdgeInsets.zero,
    this.compact = false,
    this.inlineActions = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final legacy = theme.legacyUi;
    final titleBlock = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: AppSpacing.md),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (eyebrow != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    legacy ? eyebrow!.toUpperCase() : eyebrow!,
                    maxLines: legacy ? null : 1,
                    overflow: legacy ? null : TextOverflow.ellipsis,
                    style: legacy
                        ? theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          )
                        : theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                  ),
                ),
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: (compact
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(
                    color: legacy
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.primary,
                    fontWeight: legacy ? FontWeight.w800 : null,
                  ),
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack = !inlineActions &&
              actions.isNotEmpty &&
              (constraints.maxWidth < 720 || actions.length > 3);
          if (actions.isEmpty) return titleBlock;
          final actionWrap = Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleBlock,
                const SizedBox(height: AppSpacing.md),
                actionWrap,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: titleBlock),
              const SizedBox(width: AppSpacing.lg),
              actionWrap,
            ],
          );
        },
      ),
    );
  }
}

/// Contenedor que limita el ancho de lectura en tablet/escritorio y centra el
/// contenido para que las tarjetas no se estiren de forma innecesaria.
class AppContentFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  const AppContentFrame({
    super.key,
    required this.child,
    this.maxWidth = AppBreakpoints.contentMaxWidth,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Estado de carga con etiqueta opcional.
class AppLoadingState extends StatelessWidget {
  final String? label;

  const AppLoadingState({super.key, this.label});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              if (label != null) ...[
                const SizedBox(height: AppSpacing.md),
                MutedText(label!, textAlign: TextAlign.center),
              ],
            ],
          ),
        ),
      );
}

/// Icono de los estados vacío y de error en modo legacy.
class _LegacyStateIcon extends StatelessWidget {
  final IconData icon;
  final Color background;
  final Color foreground;

  const _LegacyStateIcon({
    required this.icon,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(icon, size: 26, color: foreground),
      );
}

/// Estado vacío compartido.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (theme.legacyUi)
                _LegacyStateIcon(
                  icon: icon,
                  background: theme.colorScheme.surfaceContainerHigh,
                  foreground: theme.colorScheme.onSurfaceVariant,
                )
              else
                Starburst(
                  size: 72,
                  color: theme.colorScheme.primaryContainer,
                  ink: theme.colorScheme.shadow,
                  child: Icon(
                    icon,
                    size: 28,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (message != null) ...[
                const SizedBox(height: AppSpacing.xs),
                MutedText(message!, textAlign: TextAlign.center),
              ],
              if (action != null) ...[
                const SizedBox(height: AppSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Estado de error centrado, con un botón para volver a intentarlo.
class AppErrorState extends StatelessWidget {
  final String title;
  final Object error;
  final VoidCallback onRetry;
  final String retryLabel;

  const AppErrorState({
    super.key,
    this.title = 'No se pudo cargar el contenido.',
    required this.error,
    required this.onRetry,
    this.retryLabel = 'Reintentar',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (theme.legacyUi)
                _LegacyStateIcon(
                  icon: Icons.error_outline,
                  background: theme.colorScheme.errorContainer,
                  foreground: theme.colorScheme.onErrorContainer,
                )
              else
                const RetroMascot(height: 96, mood: MascotMood.worried),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '$error',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(retryLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Muestra un [SnackBar] con [text] y el tono semántico indicado.
void showAppSnack(
  BuildContext context,
  String text, {
  AppTone tone = AppTone.neutral,
}) {
  final colors = appToneColors(context, tone);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              switch (tone) {
                AppTone.success => Icons.check_circle_outline,
                AppTone.warning => Icons.warning_amber_rounded,
                AppTone.danger => Icons.error_outline,
                AppTone.info => Icons.info_outline,
                AppTone.neutral => Icons.notifications_none,
              },
              size: 20,
              color: colors.foreground,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.foreground,
                    ),
              ),
            ),
          ],
        ),
        backgroundColor: colors.background,
        action: SnackBarAction(
          label: 'Cerrar',
          textColor: colors.foreground,
          onPressed: () {},
        ),
      ),
    );
}

/// Diálogo de confirmación simple. Devuelve `true` si se confirma.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Continuar',
  String cancelLabel = 'Cancelar',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}
