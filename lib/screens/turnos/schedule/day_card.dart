import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../formats.dart';
import '../../../shifts.dart';
import '../../../widgets/shift_ui.dart';
import 'add_shift_dialog.dart';
import 'day_actions.dart';
import 'shift_timeline.dart';

/// Tarjeta con los turnos de un día, separados por planta.
///
/// Cada planta tiene su pestaña; dentro se muestra la línea temporal del
/// equipo. El administrador añade turnos desde la cabecera o, en una franja
/// concreta, con el «+» de su barra. Una franja no se guarda por separado: existe mientras
/// tenga al menos un turno, así que al borrar a su última persona desaparece.
class DayCard extends StatelessWidget {
  final String date;
  final List<Shift> shifts;
  final List<AppUser> users;
  final Map<int, String?> avatars;
  final bool isAdmin;

  /// Persona con la sesión activa; su turno se resalta en la línea temporal.
  final int? currentUserId;

  final VoidCallback? onGenerateDay;
  final VoidCallback? onPublishDay;
  final ValueChanged<Shift> onEdit;
  final ValueChanged<Shift> onDelete;
  final Future<void> Function(List<Shift> shifts) onAddShifts;

  const DayCard({
    super.key,
    required this.date,
    required this.shifts,
    required this.users,
    required this.avatars,
    required this.isAdmin,
    this.currentUserId,
    this.onGenerateDay,
    this.onPublishDay,
    required this.onEdit,
    required this.onDelete,
    required this.onAddShifts,
  });

  /// Abre el formulario de alta y, al guardar, muestra la planta elegida.
  Future<void> _addShift(
    BuildContext context,
    TabController tabs,
    List<Floor> floors, {
    int? startMin,
    int? endMin,
  }) async {
    final created = await showDialog<List<Shift>>(
      context: context,
      builder: (_) => AddShiftDialog(
        date: date,
        users: users,
        dayShifts: shifts,
        // En una planta retirada no se añaden turnos.
        initialFloor: floors[tabs.index].active ? floors[tabs.index] : null,
        initialStart: startMin,
        initialEnd: endMin,
      ),
    );
    if (created == null || created.isEmpty) return;
    if (context.mounted) tabs.animateTo(floors.indexOf(created.first.floor));
    await onAddShifts(created);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wideStyle = context.isWideLayout;
    final total =
        shifts.fold<int>(0, (sum, shift) => sum + shift.workedMinutes);
    final summaryText = '${shifts.length} pers. · ${formatHours(total)}';
    final drafts =
        shifts.where((shift) => shift.status == ShiftStatus.draft).length;
    final dayStart = DayShiftStart.fromShifts(shifts);
    final byFloor = <Floor, List<Shift>>{};
    for (final shift in shifts) {
      byFloor.putIfAbsent(shift.floor, () => []).add(shift);
    }
    final floors = Floor.including(byFloor.keys);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: DefaultTabController(
        length: floors.length,
        // Se abre en la primera planta que tenga turnos.
        initialIndex: math.max(0, floors.indexWhere(byFloor.containsKey)),
        child: Builder(
          builder: (context) {
            final tabs = DefaultTabController.of(context);
            return Padding(
              padding: EdgeInsets.all(wideStyle ? 20 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          formatLongDateIso(date),
                          style: wideStyle
                              ? theme.textTheme.titleLarge
                              : theme.textTheme.titleMedium,
                        ),
                      ),
                      if (wideStyle)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            summaryText,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else
                        Text(
                          summaryText,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                  if (dayStart != null) ...[
                    SizedBox(height: wideStyle ? 12 : 8),
                    DayStartLine(start: dayStart),
                  ],
                  if (isAdmin) ...[
                    const SizedBox(height: AppSpacing.md),
                    DayActions(
                      onAdd: () => _addShift(context, tabs, floors),
                      onPublish: onPublishDay,
                      onGenerate: onGenerateDay,
                      drafts: drafts,
                      hasShifts: true,
                    ),
                  ],
                  Divider(height: wideStyle ? 24 : 16),
                  TabBar(
                    controller: tabs,
                    tabs: [
                      for (final floor in floors) Tab(text: floor.label),
                    ],
                  ),
                  AnimatedBuilder(
                    animation: tabs,
                    builder: (context, _) {
                      final floor = floors[tabs.index];
                      final floorShifts = byFloor[floor] ?? const <Shift>[];

                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (floorShifts.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 16),
                                child: Center(
                                  child: Text(
                                    'Sin turnos en ${floor.label}.',
                                  ),
                                ),
                              )
                            else ...[
                              ShiftTimeline(
                                shifts: floorShifts,
                                dayStartMin: dayStart?.startMin,
                                avatars: avatars,
                                currentUserId: currentUserId,
                                onEdit: onEdit,
                                onDelete: onDelete,
                                onAddToSlot: isAdmin
                                    ? (start, end) => _addShift(
                                          context,
                                          tabs,
                                          floors,
                                          startMin: start,
                                          endMin: end,
                                        )
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isAdmin
                                    ? 'Toca a una persona para editar o '
                                        'borrar su turno · «+» añade gente a '
                                        'esa franja'
                                    : 'Toca tu turno publicado para confirmarlo',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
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
