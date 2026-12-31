import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../formats.dart';
import '../../../shifts.dart';
import '../../../widgets/app_ui.dart';
import 'plan_config_dialog.dart';
import 'shift_form_fields.dart';
import 'shift_overlap.dart';

/// Diálogo de edición de un turno: horas, planta, puesto, estado y nota.
class ShiftDialog extends StatefulWidget {
  final Shift shift;

  /// Turnos del mismo día, para ofrecer sus franjas y avisar de solapes.
  final List<Shift> dayShifts;

  /// Se llama tras cerrar el diálogo con «Borrar». Quien lo abre pide la
  /// confirmación. Si es `null`, el botón no se muestra.
  final VoidCallback? onDelete;

  const ShiftDialog({
    super.key,
    required this.shift,
    this.dayShifts = const [],
    this.onDelete,
  });

  @override
  State<ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends State<ShiftDialog> {
  late int _start = widget.shift.startMin;
  late int _end = widget.shift.endMin;
  late ShiftStatus _status = widget.shift.status;
  late Floor _floor = widget.shift.position == JobPosition.manteni
      ? Floor.main
      : widget.shift.floor;
  late JobPosition _position = widget.shift.position;
  late final TextEditingController _note =
      TextEditingController(text: widget.shift.note);

  /// El puesto de mantenimiento trabaja siempre en la planta principal.
  bool get _isMaintenance => _position == JobPosition.manteni;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.pop(
      context,
      Shift(
        id: widget.shift.id,
        date: widget.shift.date,
        userId: widget.shift.userId,
        userName: widget.shift.userName,
        position: _position,
        positionName: _position.label,
        floor: _isMaintenance ? Floor.main : _floor,
        startMin: _start,
        endMin: _end,
        breakMin: breakMinutesFor(startMin: _start, endMin: _end),
        status: _status,
        note: _note.text.trim(),
      ),
    );
  }

  void _delete() {
    Navigator.pop(context);
    widget.onDelete!();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final others = [
      for (final shift in widget.dayShifts)
        if (shift.id != widget.shift.id) shift,
    ];
    final overlap = _start == _end
        ? null
        : firstOverlappingShift(
            others,
            startMin: _start,
            endMin: _end,
            userId: widget.shift.userId,
          );

    return AlertDialog(
      title: Text(widget.shift.userName),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Editar turno · ${formatLongDateIso(widget.shift.date)}',
                style: muted,
              ),
              const ShiftFormLabel('Horario'),
              ShiftTimeSelector(
                startMin: _start,
                endMin: _end,
                presets: shiftTimePresets(
                  config: shiftPlanConfigNotifier.value,
                  floorShifts: others.where((shift) => shift.floor == _floor),
                ),
                onChanged: (start, end) => setState(() {
                  _start = start;
                  _end = end;
                }),
              ),
              if (overlap != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AlertBanner(
                  message: 'Se solapa con su turno ${overlap.timeLabel} · '
                      '${overlap.floor.label}.',
                  tone: AppTone.warning,
                  dense: true,
                ),
              ],
              const ShiftFormLabel('Planta'),
              FloorSelector(
                value: _floor,
                onChanged: _isMaintenance
                    ? null
                    : (floor) => setState(() => _floor = floor),
              ),
              if (_isMaintenance)
                Text(
                  '${JobPosition.manteni.label} trabaja siempre en ${Floor.main.label}.',
                  style: muted,
                ),
              const ShiftFormLabel('Estado'),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final status in ShiftStatus.values)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(status.label),
                      selected: status == _status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                switch (_status) {
                  ShiftStatus.draft => 'Solo lo ve el administrador.',
                  ShiftStatus.published =>
                    'La persona lo ve y puede confirmarlo.',
                  ShiftStatus.confirmed => 'La asistencia está confirmada.',
                },
                style: muted,
              ),
              const SizedBox(height: AppSpacing.lg),
              DropdownButtonFormField<JobPosition>(
                initialValue: _position,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Puesto'),
                items: [
                  for (final position in JobPosition.values)
                    DropdownMenuItem<JobPosition>(
                      value: position,
                      child: Text(position.label),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _position = value;
                    if (_isMaintenance) _floor = Floor.main;
                  });
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'Nota (opcional)'),
              ),
              if (widget.onDelete != null) ...[
                const SizedBox(height: AppSpacing.md),
                TextButton.icon(
                  key: const ValueKey('delete-shift'),
                  onPressed: _delete,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Borrar turno'),
                ),
              ],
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
          onPressed: _start == _end ? null : _save,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
