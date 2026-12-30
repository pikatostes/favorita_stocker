import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../app_design.dart';
import '../auth_controller.dart';
import '../db.dart';
import '../shifts.dart';
import '../venue_setup.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_ui.dart';
import '../widgets/quantity_stepper.dart';
import '../widgets/shift_ui.dart';

/// Guarda la configuración y devuelve el error, o `null`. Se sustituye en los
/// tests.
typedef VenueSetupSaver = Future<String?> Function(VenueSetup setup);

/// Configuración del establecimiento activo (solo administradores): logotipo,
/// días y horas de apertura y plantas.
class VenueSetupScreen extends StatefulWidget {
  final VenueSetupSaver? save;

  const VenueSetupScreen({super.key, this.save});

  @override
  State<VenueSetupScreen> createState() => _VenueSetupScreenState();
}

/// Planta en edición. Las nuevas no tienen clave, así que se distinguen por
/// [id] y no por `Floor`.
typedef _Draft = ({int id, Floor floor});

class _VenueSetupScreenState extends State<VenueSetupScreen> {
  final VenueSetup _initial = venueSetup.value;
  late final Set<int> _weekdays = {..._initial.openWeekdays};
  late int _open = _initial.openMin;
  late int _change = _initial.changeMin;
  late int _close = _initial.closeMin;
  late int _dayStart = _initial.dayStartMin;
  int _nextId = 0;
  late final List<_Draft> _floors = [
    for (final floor in _initial.openFloors) (id: _nextId++, floor: floor),
  ];
  bool _busy = false;

  VenueSetup get _draft => VenueSetup(
        name: _initial.name,
        logoPath: _initial.logoPath,
        openWeekdays: _weekdays,
        openMin: _open,
        changeMin: _change,
        closeMin: _close,
        dayStartMin: _dayStart,
        floors: [for (final item in _floors) item.floor],
      );

  Future<void> _pickTime(int current, ValueChanged<int> apply) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null || !mounted) return;
    setState(() => apply(picked.hour * 60 + picked.minute));
  }

  Future<void> _editFloor([int? index]) async {
    final result = await showDialog<Floor>(
      context: context,
      builder: (_) => _FloorDialog(
        floor: index == null ? null : _floors[index].floor,
        takenNames: {
          for (var i = 0; i < _floors.length; i++)
            if (i != index) _floors[i].floor.label.toLowerCase(),
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      // Solo una planta puede llevar stock propio.
      if (result.ownStock) {
        for (var i = 0; i < _floors.length; i++) {
          _floors[i] = (
            id: _floors[i].id,
            floor: _floors[i].floor.copyWith(ownStock: false),
          );
        }
      }
      if (index == null) {
        _floors.add((id: _nextId++, floor: result));
      } else {
        _floors[index] = (id: _floors[index].id, floor: result);
      }
    });
  }

  /// Consecuencias que conviene confirmar antes de guardar.
  List<String> get _warnings {
    final kept = [for (final item in _floors) item.floor];
    final previousStock =
        _initial.openFloors.where((floor) => floor.ownStock).firstOrNull;
    return [
      for (final floor in _initial.openFloors)
        if (!kept.contains(floor))
          '«${floor.label}» deja de usarse. Su historial se conserva y su '
              'equipo pasa a «${kept.first.label}».',
      if (previousStock != null &&
          !kept.any((floor) => floor == previousStock && floor.ownStock))
        'El stock propio de «${previousStock.label}» se suma al general.',
    ];
  }

  Future<void> _save() async {
    final warnings = _warnings;
    if (warnings.isNotEmpty) {
      final ok = await showConfirmDialog(
        context,
        title: 'Guardar configuración',
        message: warnings.join('\n\n'),
        confirmLabel: 'Guardar',
      );
      if (!ok || !mounted) return;
    }
    final draft = _draft;
    setState(() => _busy = true);
    final error = await (widget.save?.call(draft) ??
        AuthController.i.updateEstablishment(
          () => Db.i.saveVenueSetup(draft),
        ));
    if (!mounted) return;
    setState(() => _busy = false);
    showAppSnack(
      context,
      error ?? 'Configuración guardada.',
      tone: error == null ? AppTone.success : AppTone.danger,
    );
    if (error == null) Navigator.pop(context);
  }

  Future<void> _changeLogo({required bool remove}) async {
    final user = AuthController.i.user;
    final id = user?.establishmentId;
    if (id == null || _busy) return;
    Uint8List? png;
    if (!remove) {
      try {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        );
        if (picked == null) return;
        png = _prepareLogo(await picked.readAsBytes());
      } catch (_) {
        png = null;
      }
      if (!mounted) return;
      if (png == null) {
        showAppSnack(
          context,
          'No se pudo leer la imagen. Prueba con un PNG o un JPG.',
          tone: AppTone.danger,
        );
        return;
      }
    }
    setState(() => _busy = true);
    final error = await AuthController.i.updateEstablishment(
      () => Db.i.updateLogo(id, png: png, previous: venueSetup.value.logoPath),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    showAppSnack(
      context,
      error ?? (remove ? 'Logotipo quitado.' : 'Logotipo actualizado.'),
      tone: error == null ? AppTone.success : AppTone.danger,
    );
  }

  /// PNG para conservar la transparencia, como mucho de 600×240.
  static Uint8List? _prepareLogo(Uint8List raw) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);
    final scale = [600 / oriented.width, 240 / oriented.height, 1.0]
        .reduce((a, b) => a < b ? a : b);
    return img.encodePng(
      scale == 1
          ? oriented
          : img.copyResize(
              oriented,
              width: (oriented.width * scale).ceil(),
              interpolation: img.Interpolation.average,
            ),
    );
  }

  Widget _timeTile(
    String key,
    String title,
    String subtitle,
    int value,
    ValueChanged<int> apply,
  ) =>
      ListTile(
        key: ValueKey(key),
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Text(
          formatMinutes(value),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        onTap: _busy ? null : () => _pickTime(value, apply),
      );

  Widget _logoCard() => AppSectionCard(
        icon: Icons.image_outlined,
        title: 'Logotipo',
        children: [
          const AppLogo(height: 56),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _changeLogo(remove: false),
                icon: const Icon(Icons.upload_outlined),
                label: const Text('Subir imagen'),
              ),
              if (venueSetup.value.logoPath != null)
                TextButton(
                  onPressed: _busy ? null : () => _changeLogo(remove: true),
                  child: const Text('Quitar'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          const MutedText('Sin logotipo se muestra el nombre del local. '
              'El cambio se aplica al momento.'),
        ],
      );

  Widget _hoursCard(String? error) => AppSectionCard(
        icon: Icons.schedule,
        title: 'Horario de apertura',
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                FilterChip(
                  key: ValueKey('open-day-$day'),
                  label: Text(weekdayShort(day)),
                  selected: _weekdays.contains(day),
                  onSelected: _busy
                      ? null
                      : (selected) => setState(
                            () => selected
                                ? _weekdays.add(day)
                                : _weekdays.remove(day),
                          ),
                ),
            ],
          ),
          _timeTile('time-open', 'Apertura', 'Empieza el primer turno.', _open,
              (value) => _open = value),
          _timeTile('time-change', 'Cambio de turno',
              'Empieza el segundo turno.', _change, (value) => _change = value),
          _timeTile(
              'time-close',
              'Cierre',
              _close <= _open ? 'Ya es del día siguiente.' : 'El mismo día.',
              _close,
              (value) => _close = value),
          _timeTile(
              'time-day-start',
              'Cambio de jornada',
              'Antes de esta hora, las listas y los turnos son del día '
                  'anterior.',
              _dayStart,
              (value) => _dayStart = value),
          if (error != null)
            AlertBanner(message: error, tone: AppTone.danger, dense: true),
        ],
      );

  Widget _floorsCard() => AppSectionCard(
        icon: Icons.layers_outlined,
        title: 'Plantas y zonas',
        children: [
          const MutedText('La primera es la principal: mantenimiento trabaja '
              'siempre en ella. Arrastra para cambiar el orden.'),
          const SizedBox(height: AppSpacing.sm),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => setState(
              () => _floors.insert(to, _floors.removeAt(from)),
            ),
            children: [
              for (var i = 0; i < _floors.length; i++)
                _floorTile(i, _floors[i]),
            ],
          ),
          TextButton.icon(
            onPressed: _busy || _floors.length >= 20 ? null : _editFloor,
            icon: const Icon(Icons.add),
            label: const Text('Añadir planta'),
          ),
        ],
      );

  Widget _floorTile(int index, _Draft item) {
    final floor = item.floor;
    final late = floor.lateWeekdays.toList()..sort();
    final details = [
      if (index == 0) 'Principal',
      if (floor.ownStock) 'Stock propio',
      if (late.isNotEmpty)
        'Entra más tarde: ${late.map(weekdayShort).join(', ')}',
    ];
    return Material(
      key: ValueKey('floor-${item.id}'),
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(floorIcon(floor)),
        title: Text(floor.label),
        subtitle: details.isEmpty ? null : Text(details.join(' · ')),
        onTap: _busy ? null : () => _editFloor(index),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Quitar ${floor.label}',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy || _floors.length == 1
                  ? null
                  : () => setState(() => _floors.removeAt(index)),
            ),
            ReorderableDragStartListener(
              index: index,
              enabled: !_busy,
              child: const Padding(
                padding: EdgeInsets.all(AppSpacing.sm),
                child: Icon(Icons.drag_handle),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _draft.hoursError;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurar local')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            AppContentFrame(
              maxWidth: 640,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  _logoCard(),
                  const SizedBox(height: AppSpacing.lg),
                  _hoursCard(error),
                  const SizedBox(height: AppSpacing.lg),
                  _floorsCard(),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(
                    onPressed: _busy || error != null ? null : _save,
                    child: const Text('Guardar horario y plantas'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Alta y edición de una planta. Devuelve la planta o `null`.
class _FloorDialog extends StatefulWidget {
  final Floor? floor;

  /// Nombres de las demás plantas, en minúsculas.
  final Set<String> takenNames;

  const _FloorDialog({required this.floor, required this.takenNames});

  @override
  State<_FloorDialog> createState() => _FloorDialogState();
}

class _FloorDialogState extends State<_FloorDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.floor?.label);
  late final _short = TextEditingController(text: widget.floor?.short);
  late String _icon = widget.floor?.icon ?? 'storefront';
  late bool _ownStock = widget.floor?.ownStock ?? false;
  late final Set<int> _late = {...?widget.floor?.lateWeekdays};
  late FloorMinimums _minimums =
      widget.floor?.minimums ?? const FloorMinimums();

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final name = _name.text.trim();
    final short = _short.text.trim();
    Navigator.pop(
      context,
      Floor(
        widget.floor?.db ?? '',
        name,
        short.isEmpty ? String.fromCharCodes(name.runes.take(8)).trim() : short,
        icon: _icon,
        ownStock: _ownStock,
        lateWeekdays: _late,
        minimums: _minimums,
      ),
    );
  }

  Widget _stepper(String label, int value, ValueChanged<int> apply) =>
      QuantityStepper(
        label: label,
        value: value,
        onDecrement: value > 0 ? () => setState(() => apply(value - 1)) : null,
        onIncrement: value < 20 ? () => setState(() => apply(value + 1)) : null,
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.floor == null ? 'Nueva planta' : 'Editar planta'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    key: const ValueKey('floor-name'),
                    controller: _name,
                    maxLength: 30,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    validator: (value) {
                      final name = (value ?? '').trim();
                      if (name.isEmpty) return 'El nombre es obligatorio.';
                      return widget.takenNames.contains(name.toLowerCase())
                          ? 'Ya hay una planta con ese nombre.'
                          : null;
                    },
                  ),
                  TextFormField(
                    controller: _short,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: 'Abreviatura (opcional)',
                      helperText: 'Para los botones pequeños del móvil.',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final MapEntry(key: name, value: icon)
                          in floorIcons.entries)
                        IconButton.outlined(
                          isSelected: name == _icon,
                          tooltip: 'Icono $name',
                          icon: Icon(icon),
                          onPressed: () => setState(() => _icon = name),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Stock propio'),
                    subtitle: const Text(
                      'Sus listas y pedidos usan un inventario aparte. Solo '
                      'puede tenerlo una planta.',
                    ),
                    value: _ownStock,
                    onChanged: (value) => setState(() => _ownStock = value),
                  ),
                  const Text('Personas mínimas'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.lg,
                    runSpacing: AppSpacing.sm,
                    children: [
                      _stepper(
                        'Al abrir',
                        _minimums.open,
                        (value) => _minimums = _minimums.copyWith(open: value),
                      ),
                      _stepper(
                        'Segundo turno',
                        _minimums.peak,
                        (value) => _minimums = _minimums.copyWith(peak: value),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Text('Días que empieza en el segundo turno'),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      for (var day = DateTime.monday;
                          day <= DateTime.sunday;
                          day++)
                        FilterChip(
                          label: Text(weekdayShort(day)),
                          selected: _late.contains(day),
                          onSelected: (selected) => setState(
                            () => selected ? _late.add(day) : _late.remove(day),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Aceptar')),
        ],
      );
}
