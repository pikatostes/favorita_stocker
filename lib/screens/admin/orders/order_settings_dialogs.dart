import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../models.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';

/// Abre la gestión de proveedores.
Future<void> showSuppliersDialog(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => _ManageDialog<Supplier>(
        title: 'Proveedores',
        emptyMessage: 'Todavía no hay proveedores.',
        addLabel: 'Nuevo proveedor',
        table: 'supplier',
        load: Db.i.suppliers,
        nameOf: (supplier) => supplier.name,
        detailOf: (supplier) =>
            supplier.contact.isEmpty ? 'Sin contacto' : supplier.contact,
        onEdit: (context, supplier, _) =>
            showSupplierForm(context, supplier: supplier),
        onDelete: (supplier) => Db.i.deleteSupplier(supplier.id!),
      ),
    );

/// Abre la gestión de unidades de medida y sus equivalencias.
Future<void> showMeasuresDialog(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => _ManageDialog<MeasureUnit>(
        title: 'Unidades de medida',
        emptyMessage: 'Todavía no hay unidades de medida.',
        addLabel: 'Nueva unidad',
        table: 'measure_unit',
        load: Db.i.measureUnits,
        nameOf: (measure) => measure.name,
        detailOf: (measure) => '= ${unitsLabel(measure.factor)}',
        onEdit: (context, measure, all) async {
          final result = await showDialog<MeasureUnit>(
            context: context,
            builder: (_) => MeasureFormDialog(measure: measure, measures: all),
          );
          if (result != null) await Db.i.saveMeasureUnit(result);
        },
        onDelete: (measure) => Db.i.deleteMeasureUnit(measure.id!),
      ),
    );

/// Abre la gestión de tipos de caja: unidades y cuántas caben en un viaje.
Future<void> showBoxTypesDialog(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => _ManageDialog<CrateType>(
        title: 'Tipos de caja',
        emptyMessage: 'Todavía no hay tipos de caja.',
        addLabel: 'Nueva caja',
        table: 'box_type',
        deleteMessage: 'Solo se puede eliminar si ningún producto la usa, ni '
            'siquiera uno ya eliminado.',
        // La de botellas es fija: se cuenta de una en una y no se monta.
        load: () async => [
          for (final box in await Db.i.boxTypes())
            if (!box.isBottle) box,
        ],
        nameOf: (box) => box.name,
        detailOf: (box) =>
            '${unitsLabel(box.units)} · ${box.trip} por viaje · tamaño '
            '${formatMeasure(box.size)}',
        onEdit: (context, box, _) async {
          final result = await showDialog<CrateType>(
            context: context,
            builder: (_) => BoxTypeFormDialog(box: box),
          );
          if (result != null) await Db.i.saveBoxType(result);
        },
        onDelete: (box) => Db.i.deleteBoxType(box.id!),
      ),
    );

/// «1 unidad», «24 unidades».
String unitsLabel(int units) => '$units ${units == 1 ? 'unidad' : 'unidades'}';

/// Alta o edición de un proveedor. Lo guarda y devuelve su id, o `null` si se
/// cancela.
Future<int?> showSupplierForm(BuildContext context,
    {Supplier? supplier}) async {
  final result = await showDialog<Supplier>(
    context: context,
    builder: (_) => _SupplierFormDialog(supplier: supplier),
  );
  return result == null ? null : Db.i.saveSupplier(result);
}

/// Listado sencillo con alta, edición y borrado.
class _ManageDialog<T> extends StatefulWidget {
  final String title;
  final String emptyMessage;
  final String addLabel;
  final String table;
  final Future<List<T>> Function() load;
  final String Function(T item) nameOf;
  final String Function(T item) detailOf;

  /// Abre el formulario ([item] nulo para un alta) y guarda el resultado.
  final Future<void> Function(BuildContext context, T? item, List<T> all)
      onEdit;
  final Future<void> Function(T item) onDelete;
  final String deleteMessage;

  const _ManageDialog({
    required this.title,
    required this.emptyMessage,
    required this.addLabel,
    required this.table,
    required this.load,
    required this.nameOf,
    required this.detailOf,
    required this.onEdit,
    required this.onDelete,
    this.deleteMessage = 'Los pedidos ya hechos no cambian.',
  });

  @override
  State<_ManageDialog<T>> createState() => _ManageDialogState<T>();
}

class _ManageDialogState<T> extends State<_ManageDialog<T>> {
  late Future<List<T>> _future = widget.load();
  late final VoidCallback _stopWatching;

  /// Se muestra dentro del diálogo: un aviso inferior quedaría tapado.
  String? _error;

  @override
  void initState() {
    super.initState();
    _stopWatching = Db.i.watchTables({widget.table}, _reload);
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = widget.load();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = describeDbError(error));
    }
  }

  Future<void> _delete(T item) async {
    final ok = await showConfirmDialog(
      context,
      title: '¿Eliminar ${widget.nameOf(item)}?',
      message: widget.deleteMessage,
      confirmLabel: 'Eliminar',
    );
    if (ok && mounted) await _run(() => widget.onDelete(item));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
        future: _future,
        builder: (context, snapshot) {
          final items = snapshot.data;
          return AlertDialog(
            title: Text(widget.title),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      AlertBanner(
                        message: _error!,
                        tone: AppTone.danger,
                        dense: true,
                      ),
                    if (snapshot.hasError)
                      AppErrorState(
                        error: describeDbError(snapshot.error!),
                        onRetry: _reload,
                      )
                    else if (items == null)
                      const AppLoadingState()
                    else if (items.isEmpty)
                      MutedText(widget.emptyMessage)
                    else
                      for (final item in items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(widget.nameOf(item)),
                          subtitle: Text(widget.detailOf(item)),
                          onTap: () => _run(
                            () => widget.onEdit(context, item, items),
                          ),
                          trailing: IconButton(
                            tooltip: 'Eliminar ${widget.nameOf(item)}',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _delete(item),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cerrar'),
              ),
              FilledButton.icon(
                onPressed: items == null
                    ? null
                    : () => _run(() => widget.onEdit(context, null, items)),
                icon: const Icon(Icons.add, size: 18),
                label: Text(widget.addLabel),
              ),
            ],
          );
        },
      );
}

/// Alta o edición de un tipo de caja.
class BoxTypeFormDialog extends StatefulWidget {
  final CrateType? box;

  const BoxTypeFormDialog({super.key, this.box});

  @override
  State<BoxTypeFormDialog> createState() => _BoxTypeFormDialogState();
}

class _BoxTypeFormDialogState extends State<BoxTypeFormDialog> {
  late final CrateType _box = widget.box ?? const CrateType('', 24, 1, 1, 1, 5);
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: _box.name);
  late final _units = TextEditingController(text: '${_box.units}');
  late final _trip = TextEditingController(text: '${_box.trip}');
  late final _size = TextEditingController(text: formatMeasure(_box.size));

  @override
  void dispose() {
    _name.dispose();
    _units.dispose();
    _trip.dispose();
    _size.dispose();
    super.dispose();
  }

  static double? _decimal(String? value) =>
      double.tryParse((value ?? '').trim().replaceAll(',', '.'));

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      _box.copyWith(
        name: _name.text.trim(),
        units: int.parse(_units.text),
        trip: int.parse(_trip.text),
        size: _decimal(_size.text),
      ),
    );
  }

  Widget _integer(
    String key,
    TextEditingController controller,
    String label,
    String helper,
  ) =>
      TextFormField(
        key: ValueKey(key),
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
        ),
        validator: (value) => (int.tryParse(value ?? '') ?? 0) < 1
            ? 'Debe ser al menos 1.'
            : null,
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          widget.box == null ? 'Nuevo tipo de caja' : 'Editar tipo de caja',
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    key: const ValueKey('box-name'),
                    controller: _name,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Nombre',
                      counterText: '',
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'El nombre es obligatorio.'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _integer('box-units', _units, 'Unidades por caja',
                      'Cuántas botellas caben.'),
                  const SizedBox(height: AppSpacing.md),
                  _integer('box-trip', _trip, 'Cajas por viaje',
                      'Cuántas de este tipo caben en el carro.'),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const ValueKey('box-size'),
                    controller: _size,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Tamaño',
                      helperText: 'Para mezclar: una botella cabe en cajas de '
                          'su tamaño o mayores.',
                      helperMaxLines: 3,
                    ),
                    validator: (value) {
                      final size = _decimal(value);
                      return size == null || !size.isFinite || size <= 0
                          ? 'Debe ser mayor que 0.'
                          : null;
                    },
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
          FilledButton(onPressed: _save, child: const Text('Guardar')),
        ],
      );
}

class _SupplierFormDialog extends StatefulWidget {
  final Supplier? supplier;

  const _SupplierFormDialog({this.supplier});

  @override
  State<_SupplierFormDialog> createState() => _SupplierFormDialogState();
}

class _SupplierFormDialogState extends State<_SupplierFormDialog> {
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _phone = TextEditingController(text: widget.supplier?.phone);
  late final _email = TextEditingController(text: widget.supplier?.email);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _save() {
    final supplier = Supplier(
      id: widget.supplier?.id,
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
    );
    final error = supplier.validationError;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, supplier);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(
          widget.supplier == null ? 'Nuevo proveedor' : 'Editar proveedor',
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: 'Nombre',
                    errorText: _error,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration:
                      const InputDecoration(labelText: 'Teléfono (opcional)'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration:
                      const InputDecoration(labelText: 'Email (opcional)'),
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
          FilledButton(onPressed: _save, child: const Text('Guardar')),
        ],
      );
}

/// Alta o edición de una unidad de medida.
///
/// La equivalencia se puede escribir en función de otra unidad («1 Palé = 40 ×
/// Caja de 24»); se guarda ya convertida a unidades de inventario.
class MeasureFormDialog extends StatefulWidget {
  final MeasureUnit? measure;
  final List<MeasureUnit> measures;

  const MeasureFormDialog({super.key, this.measure, this.measures = const []});

  @override
  State<MeasureFormDialog> createState() => _MeasureFormDialogState();
}

class _MeasureFormDialogState extends State<MeasureFormDialog> {
  late final _name = TextEditingController(text: widget.measure?.name);
  late final _amount =
      TextEditingController(text: '${widget.measure?.factor ?? 1}');

  /// Factor de la unidad de referencia; 1 = unidades de inventario.
  int _reference = 1;
  String? _error;

  int get _factor => (int.tryParse(_amount.text) ?? 0) * _reference;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final measure = MeasureUnit(
      id: widget.measure?.id,
      name: _name.text,
      factor: _factor,
    );
    final error = measure.validationError;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, measure);
  }

  @override
  Widget build(BuildContext context) {
    // Un factor por opción: varias unidades pueden valer lo mismo.
    final references = <int, String>{1: 'unidades'};
    for (final measure in widget.measures) {
      if (measure.id != widget.measure?.id) {
        references.putIfAbsent(measure.factor, () => measure.name);
      }
    }
    return AlertDialog(
      title: Text(
        widget.measure == null ? 'Nueva unidad' : 'Editar unidad',
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Nombre',
                  hintText: 'Caja de 24',
                  counterText: '',
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              const MutedText('Contiene'),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: TextField(
                      key: const ValueKey('measure-amount'),
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(5),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: Text('×'),
                  ),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _reference,
                      isExpanded: true,
                      items: [
                        for (final entry in references.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _reference = value ?? 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              MutedText('Equivale a ${unitsLabel(_factor)} de inventario.'),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                AlertBanner(
                  message: _error!,
                  tone: AppTone.danger,
                  dense: true,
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
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}
