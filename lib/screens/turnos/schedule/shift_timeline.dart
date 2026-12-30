import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../schedule.dart';
import '../../../shifts.dart';
import '../../../widgets/user_avatar.dart';

/// Línea temporal de los turnos de una planta.
///
/// Cada fila agrupa a las personas que comparten el mismo horario. La barra
/// empieza en la hora de entrada y termina en la de salida (ambas rotuladas) y
/// los avatares van dentro. No se dibuja el eje con todas las horas ni hay
/// desplazamiento horizontal: si los avatares no caben en la barra, se reparten
/// en varias líneas y la fila crece en vertical.
class ShiftTimeline extends StatelessWidget {
  final List<Shift> shifts;
  final Map<int, String?> avatars;

  /// Persona con la sesión activa: su avatar y la franja que ocupa se resaltan.
  final int? currentUserId;

  /// Entrada más temprana del día, en minutos desde medianoche.
  ///
  /// Si se indica, el eje empieza ahí aunque esa persona esté en otra planta.
  /// Así todas las plantas comparten la misma escala y el día arranca con el
  /// turno real más temprano, ya venga del generador o de una edición manual.
  final int? dayStartMin;

  final ValueChanged<Shift> onEdit;
  final ValueChanged<Shift> onDelete;

  /// Añade gente a la franja tocada. Si es `null`, las barras no muestran «+».
  final void Function(int startMin, int endMin)? onAddToSlot;

  const ShiftTimeline({
    super.key,
    required this.shifts,
    this.dayStartMin,
    this.avatars = const {},
    this.currentUserId,
    required this.onEdit,
    required this.onDelete,
    this.onAddToSlot,
  });

  static const double _avatarSize = 30;
  static const double _avatarGap = 4;
  static const double _barMinHeight = 36;
  static const double _barPadding = 4;
  static const double _labelHeight = 16;
  static const double _labelGap = 2;
  static const double _rowGap = 10;

  /// Inicio del eje: la entrada más temprana del día o, si no se conoce, la
  /// primera entrada de esta planta. Las horas de madrugada se ordenan después
  /// de las de la tarde/noche mediante [serviceAxisMinute].
  int _axisStart() {
    if (dayStartMin != null) return serviceAxisMinute(dayStartMin!);
    int? earliest;
    for (final shift in shifts) {
      final axis = serviceAxisMinute(shift.startMin);
      if (earliest == null || axis < earliest) earliest = axis;
    }
    return earliest ?? Schedule.openMin;
  }

  /// Fin del eje: al menos la hora de cierre, ampliado si algún turno termina
  /// más tarde.
  int _axisEnd(int axisStart) {
    var latest = serviceAxisMinute(Schedule.closeMin);
    for (final shift in shifts) {
      final axis = serviceAxisMinute(shift.endMin);
      if (axis > latest) latest = axis;
    }
    return math.max(axisStart + 60, latest);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <(int, int), List<Shift>>{};
    for (final shift in shifts) {
      groups.putIfAbsent((shift.startMin, shift.endMin), () => []).add(shift);
    }
    final rows = groups.entries.toList()
      ..sort((a, b) {
        final byStart =
            serviceAxisMinute(a.key.$1) - serviceAxisMinute(b.key.$1);
        return byStart != 0 ? byStart : a.key.$2 - b.key.$2;
      });

    final axisStart = _axisStart();
    final axisEnd = _axisEnd(axisStart);
    final totalMinutes = axisEnd - axisStart;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        double xOf(int minutes) {
          final m = math.min(
            axisEnd,
            math.max(axisStart, serviceAxisMinute(minutes)),
          );
          return (m - axisStart) / totalMinutes * width;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in rows)
              _timelineRow(
                context,
                row.key,
                row.value,
                width: width,
                xOf: xOf,
              ),
          ],
        );
      },
    );
  }

  Widget _timelineRow(
    BuildContext context,
    (int, int) range,
    List<Shift> rowShifts, {
    required double width,
    required double Function(int) xOf,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final legacy = theme.legacyUi;
    final start = range.$1;
    final end = range.$2;
    final sorted = [...rowShifts]..sort(
        (a, b) => a.userName.toLowerCase().compareTo(
              b.userName.toLowerCase(),
            ),
      );
    final containsCurrentUser = currentUserId != null &&
        rowShifts.any((shift) => shift.userId == currentUserId);

    // La barra necesita un mínimo para que quepa al menos un avatar.
    const minBarWidth = _avatarSize + _barPadding * 2;
    var barLeft = xOf(start);
    var barRight = xOf(end);
    if (barRight - barLeft < minBarWidth) {
      barRight = barLeft + minBarWidth;
      if (barRight > width) {
        barRight = width;
        barLeft = math.max(0, width - minBarWidth);
      }
    }
    final barWidth = barRight - barLeft;

    // Si los avatares no caben a lo ancho, se reparten en varias líneas y la
    // fila crece en vertical (nunca se desplaza horizontalmente).
    final innerWidth = barWidth - _barPadding * 2;
    final perLine = math.max(
      1,
      ((innerWidth + _avatarGap) / (_avatarSize + _avatarGap)).floor(),
    );
    final items = sorted.length + (onAddToSlot == null ? 0 : 1);
    final lines = (items / perLine).ceil();
    final avatarsHeight = lines * _avatarSize + (lines - 1) * _avatarGap;
    final barHeight = math.max(
      _barMinHeight,
      avatarsHeight + _barPadding * 2,
    );
    final rowHeight = _labelHeight + _labelGap + barHeight + _rowGap;

    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final separateLabels = barWidth >= 96;

    return SizedBox(
      height: rowHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (separateLabels) ...[
            Positioned(
              left: barLeft,
              top: 0,
              child: Text(formatMinutes(start), style: labelStyle),
            ),
            Positioned(
              right: width - barRight,
              top: 0,
              child: Text(formatMinutes(end), style: labelStyle),
            ),
          ] else
            Positioned(
              left: barLeft,
              width: barWidth,
              top: 0,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${formatMinutes(start)}–${formatMinutes(end)}',
                  style: labelStyle,
                ),
              ),
            ),
          Positioned(
            left: barLeft,
            top: _labelHeight + _labelGap,
            width: barWidth,
            height: barHeight,
            child: Container(
              key: containsCurrentUser
                  ? const ValueKey('current-user-slot')
                  : null,
              padding: const EdgeInsets.all(_barPadding),
              decoration: BoxDecoration(
                color: containsCurrentUser
                    ? cs.tertiaryContainer.withValues(alpha: legacy ? 0.75 : 1)
                    : legacy
                        ? cs.primaryContainer.withValues(alpha: 0.55)
                        : cs.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: containsCurrentUser
                      ? cs.tertiary
                      : legacy
                          ? cs.primary.withValues(alpha: 0.25)
                          : cs.secondary,
                  width: containsCurrentUser ? 2 : 1,
                ),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: _avatarGap,
                  runSpacing: _avatarGap,
                  children: [
                    for (final shift in sorted)
                      _TimelineAvatar(
                        shift: shift,
                        avatarPath: avatars[shift.userId],
                        isCurrentUser: shift.userId == currentUserId,
                        onTap: () => onEdit(shift),
                        onLongPress: () => onDelete(shift),
                      ),
                    if (onAddToSlot != null)
                      _AddToSlotButton(
                        label: 'Añadir a ${formatMinutes(start)}–'
                            '${formatMinutes(end)}',
                        onTap: () => onAddToSlot!(start, end),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón «+» al final de una franja, con el tamaño de un avatar.
class _AddToSlotButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _AddToSlotButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: ShiftTimeline._avatarSize,
            height: ShiftTimeline._avatarSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.surface,
              border: Border.all(color: cs.primary),
            ),
            child: Icon(Icons.add, size: 18, color: cs.primary),
          ),
        ),
      ),
    );
  }
}

/// Avatar con la inicial y un punto de color según el estado del turno.
/// Tocar edita; mantener pulsado borra (con confirmación).
class _TimelineAvatar extends StatelessWidget {
  final Shift shift;
  final String? avatarPath;

  /// El turno pertenece a la persona con la sesión activa.
  final bool isCurrentUser;

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _TimelineAvatar({
    required this.shift,
    this.avatarPath,
    this.isCurrentUser = false,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = shift.userName.trim();
    final statusColor = switch (shift.status) {
      ShiftStatus.draft => cs.outline,
      ShiftStatus.published => cs.primary,
      ShiftStatus.confirmed => cs.tertiary,
    };

    return Semantics(
      button: true,
      label: '${name.isEmpty ? 'Sin nombre' : name}, '
          '${shift.timeLabel}, ${shift.status.label}'
          '${isCurrentUser ? ', tu turno' : ''}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: ShiftTimeline._avatarSize,
          height: ShiftTimeline._avatarSize,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              UserAvatar(
                path: avatarPath,
                name: name,
                radius: ShiftTimeline._avatarSize / 2,
                backgroundColor:
                    isCurrentUser ? cs.tertiaryContainer : cs.primaryContainer,
                foregroundColor: isCurrentUser
                    ? cs.onTertiaryContainer
                    : cs.onPrimaryContainer,
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isCurrentUser)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: cs.tertiary, width: 2.5),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor,
                    border: Border.all(color: cs.surface, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
