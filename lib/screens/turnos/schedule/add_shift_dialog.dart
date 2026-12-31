import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../formats.dart';
import '../../../shifts.dart';
import 'plan_config_dialog.dart';
import 'shift_form_fields.dart';
import 'shift_overlap.dart';
import 'user_option_list.dart';

/// Diálogo único para añadir turnos: planta, horario y personas.
///
/// Sirve tanto para abrir una franja nueva como para sumar gente a una que ya
/// existe: las franjas de la planta aparecen como horarios rápidos. Al guardar
/// devuelve un turno por persona seleccionada. Una franja no existe por sí
/// sola: son los turnos que comparten planta y horario.
class AddShiftDialog extends StatefulWidget {
  final String date;
  final List<AppUser> users;

  /// Todos los turnos del día, para ofrecer franjas y detectar solapes.
  final List<Shift> dayShifts;

  /// Planta preseleccionada. Si falta, la principal.
  final Floor? initialFloor;

  /// Horario preseleccionado. Si falta, se usa la apertura habitual.
  final int? initialStart;
  final int? initialEnd;

  const AddShiftDialog({
    super.key,
    required this.date,
    required this.users,
    this.dayShifts = const [],
    this.initialFloor,
    this.initialStart,
    this.initialEnd,
  });

  @override
  State<AddShiftDialog> createState() => _AddShiftDialogState();
}

class _AddShiftDialogState extends State<AddShiftDialog> {
  final ShiftPlanConfig _config = shiftPlanConfigNotifier.value;
  late Floor _floor = widget.initialFloor ?? Floor.main;
  late int _start = widget.initialStart ?? _config.openingStart;
  late int _end = widget.initialEnd ?? _config.openingEnd;
  final Set<int> _selected = {};

  Iterable<Shift> get _floorShifts =>
      widget.dayShifts.where((shift) => shift.floor == _floor);

  /// Al sumar gente a una franja ya publicada, sus turnos nacen publicados.
  bool get _slotPublished => _floorShifts.any(
        (shift) =>
            shift.startMin == _start &&
            shift.endMin == _end &&
            shift.status != ShiftStatus.draft,
      );

  UserOption _optionFor(AppUser user) {
    UserOption blocked(String detail, {bool conflict = true}) => UserOption(
          user: user,
          enabled: false,
          detail: detail,
          conflict: conflict,
        );

    final position = user.jobPosition;
    if (user.id == null || position == null) {
      return blocked('Sin puesto asignado');
    }
    if (user.isMaintenance && _floor != Floor.main) {
      return blocked(
          '${JobPosition.manteni.label} trabaja siempre en ${Floor.main.label}');
    }
    final own = [
      for (final shift in widget.dayShifts)
        if (shift.userId == user.id) shift,
    ];
    final overlap = _start == _end
        ? null
        : firstOverlappingShift(own, startMin: _start, endMin: _end);
    if (overlap != null) {
      final sameSlot = overlap.floor == _floor &&
          overlap.startMin == _start &&
          overlap.endMin == _end;
      return sameSlot
          ? blocked('Ya está en esta franja', conflict: false)
          : blocked(
              'Ya tiene turno ${overlap.timeLabel} · ${overlap.floor.label}',
            );
    }
    final others = own.isEmpty
        ? ''
        : ' · también ${own.map((shift) => shift.timeLabel).join(', ')}';
    return UserOption(
      user: user,
      enabled: true,
      detail: '${position.label} · ${user.effectiveFloor.label}$others',
    );
  }

  /// Personas disponibles primero y, entre ellas, las de la planta elegida.
  List<UserOption> _options() {
    int rank(UserOption option) => !option.enabled
        ? 2
        : option.user.effectiveFloor == _floor
            ? 0
            : 1;
    return [for (final user in widget.users) _optionFor(user)]..sort((a, b) {
        final byRank = rank(a) - rank(b);
        return byRank != 0
            ? byRank
            : a.user.fullName
                .toLowerCase()
                .compareTo(b.user.fullName.toLowerCase());
      });
  }

  /// Aplica un cambio de planta u horario y quita de la selección a quien deje
  /// de estar disponible.
  void _update(VoidCallback change) => setState(() {
        change();
        for (final user in widget.users) {
          if (!_optionFor(user).enabled) _selected.remove(user.id);
        }
      });

  void _save() {
    final status = _slotPublished ? ShiftStatus.published : ShiftStatus.draft;
    Navigator.pop<List<Shift>>(context, [
      for (final user in widget.users)
        if (_selected.contains(user.id))
          Shift(
            date: widget.date,
            userId: user.id!,
            userName: user.fullName,
            position: user.jobPosition!,
            positionName: user.jobPosition!.label,
            floor: _floor,
            startMin: _start,
            endMin: _end,
            breakMin: breakMinutesFor(startMin: _start, endMin: _end),
            status: status,
          ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final count = _selected.length;

    return AlertDialog(
      title: const Text('Añadir turno'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(formatLongDateIso(widget.date), style: muted),
              const ShiftFormLabel('Planta'),
              FloorSelector(
                value: _floor,
                onChanged: (floor) => _update(() => _floor = floor),
              ),
              const ShiftFormLabel('Horario'),
              ShiftTimeSelector(
                startMin: _start,
                endMin: _end,
                presets: shiftTimePresets(
                  config: _config,
                  floorShifts: _floorShifts,
                ),
                onChanged: (start, end) => _update(() {
                  _start = start;
                  _end = end;
                }),
              ),
              const ShiftFormLabel('Personas'),
              UserOptionList(
                options: _options(),
                selected: _selected,
                onChanged: (id) => setState(() {
                  if (!_selected.remove(id)) _selected.add(id);
                }),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                _slotPublished
                    ? 'Esta franja ya está publicada: el equipo verá los '
                        'turnos nuevos al guardar.'
                    : 'Se guardará como borrador. El equipo no lo verá hasta '
                        'que lo publiques.',
                style: muted,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('save-new-shifts'),
          onPressed: count == 0 || _start == _end ? null : _save,
          child: Text(
            switch (count) {
              0 => 'Elige personas',
              1 => 'Añadir 1 turno',
              _ => 'Añadir $count turnos',
            },
          ),
        ),
      ],
    );
  }
}
