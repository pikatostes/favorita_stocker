import 'dart:convert';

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
import 'admin/orders/order_settings_dialogs.dart';

/// Guarda la configuración y devuelve el error, o `null`. Se sustituye en los
/// tests.
typedef VenueSetupSaver = Future<String?> Function(VenueSetup setup);

/// Configuración del establecimiento activo (solo administradores): nombre,
/// logotipo, horario, plantas, normas de los turnos, stock y puestos.
class VenueSetupScreen extends StatefulWidget {
  final VenueSetupSaver? save;

  /// Dentro de la pestaña de Admin: sin barra propia y sin cerrarse al guardar.
  final bool embedded;

  const VenueSetupScreen({super.key, this.save, this.embedded = false});

  @override
  State<VenueSetupScreen> createState() => _VenueSetupScreenState();
}

/// Planta en edición. Las nuevas no tienen clave, así que se distinguen por
/// [id] y no por `Floor`.
typedef _Draft = ({int id, Floor floor});

class _VenueSetupScreenState extends State<VenueSetupScreen> {
  late VenueSetup _initial;
  late Set<int> _weekdays;
  late int _open;
  late int _change;
  late int _close;
  late int _dayStart;
  late List<_Draft> _floors;
  late VenueRules _rules;
  int _nextId = 0;
  final _name = TextEditingController();
  final Map<JobPosition, TextEditingController> _positions = {
    for (final position in JobPosition.values)
      position: TextEditingController(),
  };
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    venueSetup.addListener(_onSetupChanged);
  }

  @override
  void dispose() {
    venueSetup.removeListener(_onSetupChanged);
    _name.dispose();
    for (final controller in _positions.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Rellena el formulario con lo que hay guardado.
  void _load() {
    final setup = _initial = venueSetup.value;
    _weekdays = {...setup.openWeekdays};
    _open = setup.openMin;
    _change = setup.changeMin;
    _close = setup.closeMin;
    _dayStart = setup.dayStartMin;
    _floors = [
      for (final floor in setup.openFloors) (id: _nextId++, floor: floor),
    ];
    _rules = setup.rules;
    _name.text = setup.name ?? '';
    for (final MapEntry(key: position, value: controller)
        in _positions.entries) {
      controller.text = setup.rules.positionNames[position.db] ?? '';
    }
  }

  /// Otro administrador ha guardado cambios: se muestran, salvo que haya algo
  /// a medio editar aquí.
  void _onSetupChanged() {
    if (!mounted || _busy) return;
    setState(() {
      if (!_dirty) _load();
    });
  }

  bool get _dirty =>
      jsonEncode(_draft.toJson()) != jsonEncode(_initial.toJson());

  String? get _nameError =>
      _name.text.trim().isEmpty ? 'El nombre es obligatorio.' : null;

  VenueSetup get _draft => VenueSetup(
        name: _name.text.trim(),
        logoPath: _initial.logoPath,
        openWeekdays: _weekdays,
        openMin: _open,
        changeMin: _change,
        closeMin: _close,
        dayStartMin: _dayStart,
        floors: [for (final item in _floors) item.floor],
        rules: _rules.copyWith(
          positionNames: {
            for (final MapEntry(key: position, value: controller)
                in _positions.entries)
              if (controller.text.trim().isNotEmpty)
                position.db: controller.text.trim(),
          },
        ),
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
    setState(() {
      _busy = false;
      // Las plantas nuevas ya tienen clave.
      if (error == null) _load();
    });
    showAppSnack(
      context,
      error ?? 'Configuración guardada.',
      tone: error == null ? AppTone.success : AppTone.danger,
    );
    if (error == null && !widget.embedded) Navigator.pop(context);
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

  /// Fila con un valor que sube y baja de [step] en [step].
  Widget _amountTile(
    String key,
    String title, {
    String? subtitle,
    required int value,
    required String Function(int value) format,
    required int min,
    required int max,
    int step = 1,
    required ValueChanged<int> apply,
  }) {
    Widget button(IconData icon, String tooltip, int next) => IconButton(
          key: ValueKey('$key-$tooltip'),
          tooltip: '$tooltip: $title',
          icon: Icon(icon),
          onPressed: _busy || next < min || next > max
              ? null
              : () => setState(() => apply(next)),
        );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.remove, 'Menos', value - step),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48),
            child: Text(
              format(value),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          button(Icons.add, 'Más', value + step),
        ],
      ),
    );
  }

  Widget _switchTile(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> apply,
  ) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(subtitle),
        value: value,
        onChanged: _busy ? null : (on) => setState(() => apply(on)),
      );

  Widget _shiftsCard() => AppSectionCard(
        icon: Icons.free_breakfast_outlined,
        title: 'Turnos y descansos',
        children: [
          _switchTile(
            'Turnos completos',
            'Si falta gente, el horario puede poner a una persona de apertura '
                'a cierre.',
            _rules.allowFullShifts,
            (on) => _rules = _rules.copyWith(allowFullShifts: on),
          ),
          _switchTile(
            'Descanso en todos los turnos',
            'Si no, solo descansa quien entra antes del cambio de turno.',
            _rules.breakAllShifts,
            (on) => _rules = _rules.copyWith(breakAllShifts: on),
          ),
          const Divider(),
          _amountTile(
            'break-short-after',
            'Turno largo: más de',
            value: _rules.breakShortAfter,
            format: formatHours,
            min: 0,
            max: _rules.breakLongAfter - 30,
            step: 30,
            apply: (v) => _rules = _rules.copyWith(breakShortAfter: v),
          ),
          _amountTile(
            'break-short',
            'Su descanso',
            value: _rules.breakShort,
            format: formatHours,
            min: 0,
            max: 180,
            step: 5,
            apply: (v) => _rules = _rules.copyWith(breakShort: v),
          ),
          const Divider(),
          _amountTile(
            'break-long-after',
            'Turno muy largo: más de',
            value: _rules.breakLongAfter,
            format: formatHours,
            min: _rules.breakShortAfter + 30,
            max: 24 * 60,
            step: 30,
            apply: (v) => _rules = _rules.copyWith(breakLongAfter: v),
          ),
          _amountTile(
            'break-long',
            'Su descanso',
            value: _rules.breakLong,
            format: formatHours,
            min: 0,
            max: 180,
            step: 5,
            apply: (v) => _rules = _rules.copyWith(breakLong: v),
          ),
          const MutedText('El descanso se resta de las horas trabajadas. Los '
              'turnos ya creados conservan el suyo.'),
        ],
      );

  Widget _stockCard() => AppSectionCard(
        icon: Icons.inventory_2_outlined,
        title: 'Stock y previsión',
        children: [
          _amountTile(
            'forecast-margin',
            'Margen de la previsión',
            subtitle: 'Se añade a lo que se espera gastar.',
            value: _rules.forecastMargin,
            format: (v) => '$v %',
            min: 0,
            max: 100,
            step: 5,
            apply: (v) => _rules = _rules.copyWith(forecastMargin: v),
          ),
          _amountTile(
            'low-stock',
            'Aviso de stock bajo',
            subtitle: _rules.lowStockBoxes == 0
                ? 'Solo se avisa cuando un producto se agota.'
                : 'Avisa cuando queda menos de esta cantidad de cajas (o de '
                    'botellas, en alcohol) en el stock general.',
            value: _rules.lowStockBoxes,
            format: (v) => '$v',
            min: 0,
            max: 50,
            apply: (v) => _rules = _rules.copyWith(lowStockBoxes: v),
          ),
          const Divider(),
          _linkTile(
            'Tipos de caja',
            'Unidades por caja y cuántas caben en un viaje.',
            () => showBoxTypesDialog(context),
          ),
          _linkTile(
            'Unidades de medida',
            'Las que se usan en los pedidos.',
            () => showMeasuresDialog(context),
          ),
          const MutedText('Las cajas y las unidades se guardan al momento.'),
        ],
      );

  Widget _linkTile(String title, String subtitle, VoidCallback onTap) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: _busy ? null : onTap,
      );

  Widget _positionsCard() => AppSectionCard(
        icon: Icons.badge_outlined,
        title: 'Nombres de los puestos',
        children: [
          const MutedText('Cómo se llama cada puesto en tu local. Vacío se usa '
              'el nombre general.'),
          for (final MapEntry(key: position, value: controller)
              in _positions.entries) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: ValueKey('position-${position.db}'),
              controller: controller,
              enabled: !_busy,
              maxLength: 30,
              decoration: InputDecoration(
                labelText: position.defaultLabel,
                counterText: '',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ],
      );

  Widget _identityCard() => AppSectionCard(
        icon: Icons.storefront_outlined,
        title: 'Nombre y logotipo',
        children: [
          TextField(
            key: const ValueKey('venue-name'),
            controller: _name,
            enabled: !_busy,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: 'Nombre del local',
              errorText: _nameError,
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.lg),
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
          const MutedText('Sin logotipo se muestra el nombre del local. El '
              'logotipo se cambia al momento.'),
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
    final canSave = !_busy && _dirty && error == null && _nameError == null;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: const Text('Configurar local')),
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
                  _identityCard(),
                  const SizedBox(height: AppSpacing.lg),
                  _hoursCard(error),
                  const SizedBox(height: AppSpacing.lg),
                  _floorsCard(),
                  const SizedBox(height: AppSpacing.lg),
                  _shiftsCard(),
                  const SizedBox(height: AppSpacing.lg),
                  _stockCard(),
                  const SizedBox(height: AppSpacing.lg),
                  _positionsCard(),
                ],
              ),
            ),
          ],
        ),
      ),
      // Siempre a la vista: la página es larga.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: canSave ? _save : null,
                  child: const Text('Guardar cambios'),
                ),
              ),
            ),
          ),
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
