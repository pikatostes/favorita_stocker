import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../data/schedule_data.dart';
import '../../../formats.dart';
import '../../../schedule.dart';
import '../../../shifts.dart';
import '../../../widgets/month_calendar.dart';
import 'add_shift_dialog.dart';
import 'day_actions.dart';
import 'day_card.dart';

/// Composición visual de la pestaña Horario.
///
/// Recibe los datos ya cargados y todos los callbacks: no consulta la base de
/// datos ni guarda estado. El calendario ocupa la columna izquierda en tablet
/// y escritorio; en móvil todo se apila en una sola columna.
class ScheduleView extends StatelessWidget {
  final ScheduleData data;
  final bool isAdmin;

  /// Persona con la sesión activa. Su turno se resalta en la línea temporal.
  final int? currentUserId;

  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onGoToday;
  final VoidCallback onGenerate;
  final VoidCallback onGenerateDay;
  final VoidCallback onPublish;
  final VoidCallback onPublishDay;
  final ValueChanged<Shift> onEditShift;
  final ValueChanged<Shift> onDeleteShift;
  final Future<void> Function(List<Shift> shifts) onCreateShifts;

  const ScheduleView({
    super.key,
    required this.data,
    required this.isAdmin,
    this.currentUserId,
    required this.month,
    required this.selected,
    required this.onSelectDay,
    required this.onMonthChanged,
    required this.onGoToday,
    required this.onGenerate,
    required this.onGenerateDay,
    required this.onPublish,
    required this.onPublishDay,
    required this.onEditShift,
    required this.onDeleteShift,
    required this.onCreateShifts,
  });

  CalendarDayStyle _dayStyle(BuildContext context, DateTime day) {
    final cs = Theme.of(context).colorScheme;
    final key = Schedule.fmt(day);
    final special = data.special[key];
    final shifts = data.shiftsFor(key);
    if (shifts.isNotEmpty) {
      // Un día con borradores pendientes usa el color secundario; cuando todo
      // está publicado, el principal.
      final hasDraft = shifts.any((s) => s.status == ShiftStatus.draft);
      if (hasDraft) {
        return CalendarDayStyle(
          fill: cs.secondaryContainer,
          textColor: cs.onSecondaryContainer,
          border: Border.all(color: cs.secondary, width: 1.2),
        );
      }
      return CalendarDayStyle(fill: cs.primary, textColor: cs.onPrimary);
    }
    if (special != null && !special.open) {
      return CalendarDayStyle(
        fill: context.closedDayColors.fill,
        textColor: context.closedDayColors.text,
      );
    }
    if (Schedule.isOpen(day, data.special)) {
      return CalendarDayStyle(
        border: Border.all(color: cs.primary, width: 1.5),
      );
    }
    return const CalendarDayStyle();
  }

  Widget? _dayFooter(BuildContext context, DateTime day) {
    final cs = Theme.of(context).colorScheme;
    final wideStyle = context.isWideLayout;
    final key = Schedule.fmt(day);
    final shifts = data.shiftsFor(key);
    if (shifts.isNotEmpty) {
      final hasDraft = shifts.any((s) => s.status == ShiftStatus.draft);
      return Container(
        padding: EdgeInsets.symmetric(horizontal: wideStyle ? 5 : 4),
        decoration: BoxDecoration(
          color: hasDraft ? cs.secondaryContainer : cs.primaryContainer,
          borderRadius: BorderRadius.circular(wideStyle ? 7 : 6),
        ),
        child: Text(
          '${shifts.length}',
          style: TextStyle(
            fontSize: wideStyle ? 10 : 8,
            height: 1.2,
            color: hasDraft ? cs.onSecondaryContainer : cs.onPrimaryContainer,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }
    if (data.special.containsKey(key)) {
      return Icon(Icons.circle, size: wideStyle ? 7 : 6, color: cs.tertiary);
    }
    return null;
  }

  Widget _legend(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wideStyle = context.isWideLayout;
    Widget dot({Color? color, Color? border}) => Container(
          width: wideStyle ? 14 : 12,
          height: wideStyle ? 14 : 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border:
                border == null ? null : Border.all(color: border, width: 1.5),
          ),
        );
    Widget item(Widget mark, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: 4),
            Text(
              text,
              style: TextStyle(
                fontSize: wideStyle ? 12 : 11,
                fontWeight: wideStyle ? FontWeight.w500 : null,
              ),
            ),
          ],
        );

    return Wrap(
      spacing: wideStyle ? 16 : 12,
      runSpacing: wideStyle ? 8 : 6,
      children: [
        item(
          dot(color: cs.secondaryContainer, border: cs.secondary),
          'Borrador',
        ),
        item(dot(color: cs.primary), 'Publicado'),
        item(dot(border: cs.primary), 'Abre sin turnos'),
        item(dot(color: context.closedDayColors.fill), 'Cerrado (excepción)'),
        item(
          Icon(Icons.circle, size: wideStyle ? 7 : 6, color: cs.tertiary),
          'Excepción',
        ),
      ],
    );
  }

  Widget _dayDetails(BuildContext context) {
    final key = Schedule.fmt(selected);
    final shifts = data.shiftsFor(key);
    final open = Schedule.isOpen(selected, data.special);
    final canGenerate = isAdmin && open;

    if (shifts.isNotEmpty) {
      return DayCard(
        date: key,
        shifts: shifts,
        users: data.assignableUsers,
        avatars: AppUser.avatarPaths(data.users),
        isAdmin: isAdmin,
        currentUserId: currentUserId,
        onGenerateDay: canGenerate ? onGenerateDay : null,
        onPublishDay: isAdmin ? onPublishDay : null,
        onEdit: onEditShift,
        onDelete: onDeleteShift,
        onAddShifts: onCreateShifts,
      );
    }

    final special = data.special[key];
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              formatLongDateIso(key),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              open ? 'Sin turnos para este día.' : 'El bar no abre este día.',
            ),
            if (special != null && special.note.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                special.note.trim(),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (canGenerate) ...[
              const SizedBox(height: AppSpacing.md),
              DayActions(
                onAdd: () => _addFirstShift(context),
                onGenerate: onGenerateDay,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Acciones sobre el mes completo. Se destaca el siguiente paso: generar si
  /// el mes está vacío o publicar si quedan borradores.
  Widget _monthActions() {
    final drafts =
        data.shifts.where((s) => s.status == ShiftStatus.draft).length;
    const generateIcon = Icon(Icons.auto_awesome, size: 18);
    const generateLabel = Text('Generar mes');
    const publishIcon = Icon(Icons.publish, size: 18);
    final publishLabel =
        Text(drafts == 0 ? 'Publicar mes' : 'Publicar mes ($drafts)');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          if (data.shifts.isEmpty)
            FilledButton.icon(
              onPressed: onGenerate,
              icon: generateIcon,
              label: generateLabel,
            )
          else
            OutlinedButton.icon(
              onPressed: onGenerate,
              icon: generateIcon,
              label: generateLabel,
            ),
          if (drafts > 0)
            FilledButton.icon(
              onPressed: onPublish,
              icon: publishIcon,
              label: publishLabel,
            )
          else
            OutlinedButton.icon(
              onPressed: null,
              icon: publishIcon,
              label: publishLabel,
            ),
        ],
      ),
    );
  }

  Future<void> _addFirstShift(BuildContext context) async {
    final created = await showDialog<List<Shift>>(
      context: context,
      builder: (_) => AddShiftDialog(
        date: Schedule.fmt(selected),
        users: data.assignableUsers,
      ),
    );
    if (created == null || created.isEmpty) return;
    await onCreateShifts(created);
  }

  /// Calendario del mes con sus acciones y la leyenda.
  Widget _calendarColumn(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonthCalendar(
            month: month,
            selected: selected,
            onSelect: onSelectDay,
            onMonthChanged: onMonthChanged,
            styleFor: (day) => _dayStyle(context, day),
            footerFor: (day) => _dayFooter(context, day),
            cellHeight: context.isWideLayout ? 62 : 50,
            dayDiameter: context.isWideLayout ? 42 : 38,
            headerTrailing: TextButton(
              onPressed: onGoToday,
              child: const Text('Hoy'),
            ),
            headerActions: isAdmin ? _monthActions() : null,
          ),
          if (!data.hasUsers)
            Card(
              margin: const EdgeInsets.only(top: AppSpacing.md),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  isAdmin
                      ? 'Añade usuarios con puesto en «Usuarios» para poder '
                          'generar el horario.'
                      : 'Todavía no hay usuarios con un puesto asignado.',
                  style: TextStyle(
                    color: context.legacyUi
                        ? null
                        : Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          _legend(context),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final calendar = _calendarColumn(context);
    final details = _dayDetails(context);

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: context.operationalMaxWidth,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Dos columnas en tablet y escritorio: el calendario a la
            // izquierda y los turnos del día elegido a la derecha. En móvil
            // se mantiene una única columna apilada.
            final wide = constraints.maxWidth >= AppBreakpoints.tabletMin;
            final wideLayout = context.isWideLayout;

            if (!wide) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.xxl,
                ),
                children: [
                  calendar,
                  const SizedBox(height: AppSpacing.md),
                  details,
                  const SizedBox(height: AppSpacing.xxl),
                ],
              );
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                wideLayout ? AppSpacing.xl : AppSpacing.lg,
                wideLayout ? AppSpacing.lg : AppSpacing.md,
                wideLayout ? AppSpacing.xl : AppSpacing.lg,
                AppSpacing.xxl,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: wideLayout ? 1 : 3,
                    child: SingleChildScrollView(
                      child: wideLayout
                          ? CalendarPanel(child: calendar)
                          : calendar,
                    ),
                  ),
                  SizedBox(
                    width: wideLayout ? AppSpacing.xl : AppSpacing.lg,
                  ),
                  if (wideLayout)
                    SizedBox(
                      width: 520,
                      child: SingleChildScrollView(child: details),
                    )
                  else
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(child: details),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
