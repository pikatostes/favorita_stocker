import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../data/home_data.dart';
import '../../../formats.dart';
import '../../../legacy/home_header.dart';
import '../../../notifications.dart';
import '../../../schedule.dart';
import '../../../shifts.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/cartoon_border.dart';
import '../../../widgets/notification_bell.dart';
import '../../../widgets/retro_art.dart';
import '../../../widgets/user_avatar.dart';

/// Cabecera del Inicio con el saludo, el estado del bar y la próxima excepción
/// del calendario. Sin logotipo: el menú ya lo muestra.
class HomeHeader extends StatelessWidget {
  final HomeData data;
  final AppUser? user;
  final ValueChanged<AppNotice>? onOpenNotice;

  /// Abre el calendario en el día de la próxima excepción.
  final ValueChanged<DateTime>? onOpenCalendar;

  const HomeHeader({
    super.key,
    required this.data,
    required this.user,
    this.onOpenNotice,
    this.onOpenCalendar,
  });

  @override
  Widget build(BuildContext context) {
    if (context.legacyUi) {
      return LegacyHomeHeader(
        data: data,
        user: user,
        onOpenNotice: onOpenNotice,
      );
    }
    final theme = Theme.of(context);
    final isAdmin = user?.role == UserRole.admin;
    final rawName =
        user?.name.trim().isNotEmpty == true ? user!.name.trim() : 'equipo';
    final name = rawName.split(RegExp(r'\s+')).first;
    final status = _statusFor(data);
    final scheme = theme.colorScheme;
    final light = scheme.brightness == Brightness.light;
    final panel = light ? scheme.secondary : scheme.secondaryContainer;
    final ink = light ? scheme.onSecondary : scheme.onSecondaryContainer;

    final greeting = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Hola, $name',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: ink,
          ),
        ),
        Text(
          formatLongDate(data.now),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );

    final avatar = Tooltip(
      message: user?.fullName ?? 'Cuenta',
      child: UserAvatar(
        user: user,
        radius: 20,
        backgroundColor: theme.colorScheme.surfaceContainerHigh,
        foregroundColor: theme.colorScheme.onSurface,
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: panel,
            clipBehavior: Clip.antiAlias,
            shape: CartoonBorder(
              side: BorderSide(
                color: scheme.shadow,
                width: AppCartoon.border,
              ),
              radius: AppRadii.lg,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 700;
                      final pill = StatusPill(
                        label: status.label,
                        icon: status.icon,
                        tone: status.tone,
                      );
                      final detail = Text(
                        status.detail,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const RetroMascot(height: 52),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(child: greeting),
                                NotificationBell(onOpenNotice: onOpenNotice),
                                avatar,
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [pill, detail],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          const RetroMascot(height: 56),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: greeting),
                          const SizedBox(width: AppSpacing.lg),
                          pill,
                          const SizedBox(width: AppSpacing.sm),
                          detail,
                          const SizedBox(width: AppSpacing.lg),
                          NotificationBell(onOpenNotice: onOpenNotice),
                          const SizedBox(width: AppSpacing.xs),
                          avatar,
                        ],
                      );
                    },
                  ),
                ),
                const CheckerStrip(cell: 5),
                const SizedBox(height: AppCartoon.shadow),
              ],
            ),
          ),
          if (isAdmin) _NextSpecialLine(data: data, onOpen: onOpenCalendar),
        ],
      ),
    );
  }
}

class _HomeStatus {
  final String label;
  final String detail;
  final IconData icon;
  final AppTone tone;

  const _HomeStatus({
    required this.label,
    required this.detail,
    required this.icon,
    required this.tone,
  });
}

_HomeStatus _statusFor(HomeData data) {
  if (data.openNow) {
    return _HomeStatus(
      label: 'Abierto ahora',
      detail: 'Servicio ${formatShortDate(data.serviceDay)}',
      icon: Icons.nightlife,
      // Neutro: el tono de éxito es turquesa, como la propia cabecera.
      tone: AppTone.neutral,
    );
  }
  if (data.opensLaterToday) {
    return _HomeStatus(
      label: 'Abre esta noche',
      detail: formatShortDate(data.nextOpen),
      icon: Icons.schedule,
      tone: AppTone.warning,
    );
  }
  return _HomeStatus(
    label: 'Cerrado',
    detail: 'Próxima apertura ${formatShortDate(data.nextOpen)}',
    icon: Icons.nightlight_round,
    tone: AppTone.neutral,
  );
}

/// Próxima excepción del calendario. Es un botón que abre ese día.
class _NextSpecialLine extends StatelessWidget {
  final HomeData data;
  final ValueChanged<DateTime>? onOpen;

  const _NextSpecialLine({required this.data, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final next = _nextSpecial(data);
    if (next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed:
              onOpen == null ? null : () => onOpen!(DateTime.parse(next.date)),
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text(
            '${next.label} · Ver calendario',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

({String date, String label})? _nextSpecial(HomeData data) {
  final todayKey = Schedule.fmt(Schedule.day(data.now));
  final upcoming = data.special.entries
      .where((entry) => entry.key.compareTo(todayKey) >= 0)
      .toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  if (upcoming.isEmpty) return null;
  final entry = upcoming.first;
  final note = entry.value.note.trim();
  final action = entry.value.open ? 'Apertura' : 'Cierre';
  return (
    date: entry.key,
    label: '$action especial el ${formatShortDateIso(entry.key)}'
        '${note.isEmpty ? '' : ' ($note)'}',
  );
}
