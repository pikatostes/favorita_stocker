import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../shifts.dart';
import '../../../widgets/shift_ui.dart';
import 'shift_overlap.dart';

/// Horario que se puede elegir con un toque en los formularios de turno.
class ShiftTimePreset {
  final String label;
  final int startMin;
  final int endMin;

  const ShiftTimePreset(this.label, this.startMin, this.endMin);

  String get timeLabel => '${formatMinutes(startMin)}–${formatMinutes(endMin)}';

  bool matches(int start, int end) => startMin == start && endMin == end;
}

/// Horarios rápidos para una planta: primero las franjas que ya existen en
/// [floorShifts] y después los tramos habituales de [config] que falten.
List<ShiftTimePreset> shiftTimePresets({
  required ShiftPlanConfig config,
  Iterable<Shift> floorShifts = const [],
}) {
  final people = <(int, int), int>{};
  for (final shift in floorShifts) {
    people.update(
      (shift.startMin, shift.endMin),
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }
  final existing = people.entries.toList()
    ..sort((a, b) {
      final byStart = nightAxisMinute(a.key.$1) - nightAxisMinute(b.key.$1);
      return byStart != 0
          ? byStart
          : nightAxisMinute(a.key.$2) - nightAxisMinute(b.key.$2);
    });
  final usual = [
    ShiftTimePreset('Apertura', config.openingStart, config.openingEnd),
    ShiftTimePreset('Cierre', config.openingEnd, config.closingEnd),
    ShiftTimePreset('Completo', config.openingStart, config.closingEnd),
  ];
  return [
    for (final entry in existing)
      ShiftTimePreset('${entry.value} pers.', entry.key.$1, entry.key.$2),
    for (final preset in usual)
      if (!people.containsKey((preset.startMin, preset.endMin))) preset,
  ];
}

/// Título de un bloque de los formularios de turno.
class ShiftFormLabel extends StatelessWidget {
  final String text;

  const ShiftFormLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.lg,
          bottom: AppSpacing.sm,
        ),
        child: Text(text, style: Theme.of(context).textTheme.labelLarge),
      );
}

/// Selector de planta con todas las opciones a la vista.
///
/// Si [onChanged] es `null`, la planta queda bloqueada.
class FloorSelector extends StatelessWidget {
  final Floor value;
  final ValueChanged<Floor>? onChanged;

  const FloorSelector({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          for (final floor in Floor.including([value]))
            ChoiceChip(
              key: ValueKey('floor-${floor.db}'),
              avatar: Icon(floorIcon(floor), size: 17),
              showCheckmark: false,
              label: Text(floor.label),
              selected: floor == value,
              onSelected: onChanged == null ? null : (_) => onChanged!(floor),
            ),
        ],
      );
}

/// Selector de horario: tramos rápidos y horas exactas de entrada y salida.
class ShiftTimeSelector extends StatelessWidget {
  final int startMin;
  final int endMin;
  final List<ShiftTimePreset> presets;
  final void Function(int startMin, int endMin) onChanged;

  const ShiftTimeSelector({
    super.key,
    required this.startMin,
    required this.endMin,
    required this.presets,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context, {required bool start}) async {
    final current = start ? startMin : endMin;
    final picked = await showTimePicker(
      context: context,
      helpText: start ? 'Hora de entrada' : 'Hora de salida',
      initialTime: TimeOfDay(
        hour: (current ~/ 60) % 24,
        minute: current % 60,
      ),
    );
    if (!context.mounted || picked == null) return;
    final value = picked.hour * 60 + picked.minute;
    onChanged(start ? value : startMin, start ? endMin : value);
  }

  Widget _timeButton(BuildContext context, {required bool start}) => Expanded(
        child: OutlinedButton.icon(
          key: ValueKey(start ? 'shift-start' : 'shift-end'),
          onPressed: () => _pick(context, start: start),
          icon: Icon(start ? Icons.login : Icons.logout, size: 18),
          label: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                start ? 'Entrada' : 'Salida',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              Text(formatMinutes(start ? startMin : endMin)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invalid = startMin == endMin;
    final duration = shiftDurationMinutes(startMin, endMin);
    final breakMin = breakMinutesFor(startMin: startMin, endMin: endMin);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final preset in presets)
              ChoiceChip(
                showCheckmark: false,
                label: Text('${preset.timeLabel} · ${preset.label}'),
                selected: preset.matches(startMin, endMin),
                onSelected: (_) => onChanged(preset.startMin, preset.endMin),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            _timeButton(context, start: true),
            const SizedBox(width: AppSpacing.sm),
            _timeButton(context, start: false),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          invalid
              ? 'La entrada y la salida no pueden ser iguales.'
              : 'Duración: ${formatHours(duration)} · '
                  'Descanso: ${breakMin == 0 ? 'ninguno' : '$breakMin min'} · '
                  'Trabajado: ${formatHours(duration - breakMin)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: invalid
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
