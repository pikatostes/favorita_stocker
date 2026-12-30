import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../export/order_export.dart';
import '../../../models.dart';
import '../../../orders.dart';
import '../../../schedule.dart';
import '../../../shifts.dart' show Floor;
import '../../../widgets/app_ui.dart';
import '../../../widgets/shift_ui.dart';
import 'order_export_button.dart';
import 'order_settings_dialogs.dart';

/// Consumo con el que se puede rellenar un pedido.
enum ConsumptionSource {
  lastNight('Última noche'),
  week('Últimos 7 días'),
  month('Últimos 30 días');

  const ConsumptionSource(this.label);

  final String label;
}

/// Unidades consumidas por producto según [source], en [floor] o, si es `null`,
/// en todas las plantas.
Future<Map<int, int>> loadConsumption(
  ConsumptionSource source,
  Floor? floor,
) async {
  final today = Schedule.serviceDay(DateTime.now());
  final days = switch (source) {
    // La última noche se busca hacia atrás: el bar no abre a diario.
    ConsumptionSource.lastNight => 89,
    ConsumptionSource.week => 6,
    ConsumptionSource.month => 29,
  };
  final since = DateTime(today.year, today.month, today.day - days);
  final nights = await Db.i.nights(since: Schedule.fmt(since), floor: floor);
  return consumptionTotals(nights,
      onlyLast: source == ConsumptionSource.lastNight);
}

/// Suma el consumo de [nights] (fecha ISO -> producto -> unidades), o solo el
/// de la noche más reciente con [onlyLast].
Map<int, int> consumptionTotals(
  Map<String, Map<int, int>> nights, {
  bool onlyLast = false,
}) {
  if (nights.isEmpty) return const {};
  if (onlyLast) {
    return nights[nights.keys.reduce((a, b) => a.compareTo(b) > 0 ? a : b)]!;
  }
  final totals = <int, int>{};
  for (final night in nights.values) {
    night.forEach(
      (id, units) => totals.update(
        id,
        (total) => total + units,
        ifAbsent: () => units,
      ),
    );
  }
  return totals;
}

/// Alta o edición de un pedido por confirmar.
///
/// Muestra todo el catálogo: en cada producto se elige primero la unidad de
/// medida y luego la cantidad. Se puede guardar o exportar sin guardar. Al
/// guardar se cierra devolviendo el id del pedido.
class OrderEditorScreen extends StatefulWidget {
  /// Pedido que se edita; `null` para uno nuevo.
  final PurchaseOrder? order;

  final List<Product> products;
  final List<Supplier> suppliers;
  final List<MeasureUnit> measures;

  /// Última unidad usada con cada producto (producto -> unidad).
  final Map<int, int> lastMeasures;

  /// Acceso a datos sustituible en pruebas.
  final Future<int> Function(PurchaseOrder order)? onSave;
  final Future<Map<int, int>> Function(ConsumptionSource source, Floor? floor)?
      onLoadConsumption;

  const OrderEditorScreen({
    super.key,
    this.order,
    required this.products,
    required this.suppliers,
    required this.measures,
    this.lastMeasures = const {},
    this.onSave,
    this.onLoadConsumption,
  });

  @override
  State<OrderEditorScreen> createState() => _OrderEditorScreenState();
}

class _OrderEditorScreenState extends State<OrderEditorScreen> {
  late final _notes = TextEditingController(text: widget.order?.notes);
  final _search = TextEditingController();
  late List<Supplier> _suppliers = widget.suppliers;
  late int? _supplierId = _suppliers.any(
    (supplier) => supplier.id == widget.order?.supplierId,
  )
      ? widget.order?.supplierId
      : null;

  final Map<int, int> _quantities = {};
  final Map<int, MeasureUnit> _measures = {};

  /// Unidades consumidas que originaron la cantidad propuesta. Permite
  /// recalcularla al cambiar de unidad mientras no se edite a mano.
  final Map<int, int> _consumed = {};

  late Floor? _floor = widget.order?.floor;

  /// Último consumo cargado, para repetirlo si cambia la planta.
  ConsumptionSource? _source;

  /// Productos cuya cantidad se está escribiendo. Siguen a la vista aunque el
  /// campo se quede vacío un momento.
  final Set<int> _typing = {};

  /// En móvil la nota se oculta hasta pedirla, salvo que ya tenga texto.
  late bool _showNotes = widget.order?.notes.trim().isNotEmpty ?? false;

  bool _onlyAdded = false;
  bool _working = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    for (final product in widget.products) {
      final measure = suggestedMeasure(
        product,
        widget.measures,
        lastUsedId: widget.lastMeasures[product.id],
      );
      if (measure != null) _measures[product.id!] = measure;
    }
    for (final line in widget.order?.lines ?? const <OrderLine>[]) {
      final current = widget.measures
          .where((measure) => measure.id == line.measureId)
          .firstOrNull;
      if (current != null) {
        _measures[line.productId] = current;
        _quantities[line.productId] = line.quantity;
      } else {
        // La unidad ya no existe: se conserva la cantidad equivalente.
        final measure = _measures[line.productId];
        if (measure != null) {
          _quantities[line.productId] = measure.quantityFor(line.units);
        }
      }
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  void _setQuantity(int productId, int quantity) => setState(() {
        _dirty = true;
        _consumed.remove(productId);
        if (quantity <= 0) {
          _quantities.remove(productId);
        } else {
          _quantities[productId] = quantity;
        }
      });

  void _setMeasure(int productId, MeasureUnit measure) => setState(() {
        _dirty = true;
        _measures[productId] = measure;
        final consumed = _consumed[productId];
        if (consumed != null) {
          _quantities[productId] = measure.quantityFor(consumed);
        }
      });

  /// Cambia la planta. Las cantidades propuestas por consumo eran de la planta
  /// anterior: se vuelven a calcular; las escritas a mano se conservan.
  void _setFloor(Floor? floor) {
    if (floor == _floor) return;
    final source = _source;
    setState(() {
      _dirty = true;
      _floor = floor;
      _consumed.keys.forEach(_quantities.remove);
      _consumed.clear();
    });
    if (source != null) _loadConsumption(source, keepManual: true);
  }

  PurchaseOrder _build() => PurchaseOrder(
        id: widget.order?.id,
        supplierId: _supplierId,
        supplierName: _suppliers
                .where((supplier) => supplier.id == _supplierId)
                .firstOrNull
                ?.name ??
            '',
        floor: _floor,
        notes: _notes.text,
        parentId: widget.order?.parentId,
        createdAt: widget.order?.createdAt ?? DateTime.now(),
        lines: [
          for (final product in widget.products)
            if (_quantities[product.id] case final quantity?)
              OrderLine(
                productId: product.id!,
                productName: product.name,
                measureId: _measures[product.id]!.id,
                measureName: _measures[product.id]!.name,
                factor: _measures[product.id]!.factor,
                quantity: quantity,
              ),
        ],
      );

  Future<void> _loadConsumption(
    ConsumptionSource source, {
    bool keepManual = false,
  }) async {
    setState(() {
      _working = true;
      _source = source;
    });
    try {
      final units = await (widget.onLoadConsumption ?? loadConsumption)(
        source,
        _floor,
      );
      if (!mounted) return;
      var count = 0;
      setState(() {
        for (final product in widget.products) {
          final id = product.id!;
          final consumed = units[id] ?? 0;
          final measure = _measures[id];
          if (consumed <= 0 || measure == null) continue;
          if (keepManual && _quantities.containsKey(id)) continue;
          _consumed[id] = consumed;
          _quantities[id] = measure.quantityFor(consumed);
          count++;
        }
        if (count > 0) {
          _dirty = true;
          _onlyAdded = true;
        }
      });
      showAppSnack(
        context,
        count == 0
            ? 'No hay consumo guardado en ese periodo.'
            : 'Añadidos $count productos consumidos. Revisa las cantidades.',
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'No se pudo cargar el consumo: ${describeDbError(error)}',
        tone: AppTone.danger,
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _addSupplier() async {
    try {
      final id = await showSupplierForm(context);
      if (id == null) return;
      final suppliers = await Db.i.suppliers();
      if (!mounted) return;
      setState(() {
        _dirty = true;
        _suppliers = suppliers;
        _supplierId = id;
      });
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  Future<void> _save() async {
    setState(() => _working = true);
    try {
      final id = await (widget.onSave ?? Db.i.savePurchaseOrder)(_build());
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      showAppSnack(
        context,
        'No se pudo guardar el pedido: ${describeDbError(error)}',
        tone: AppTone.danger,
      );
    }
  }

  Future<void> _confirmExit() async {
    final leave = await showConfirmDialog(
      context,
      title: '¿Salir sin guardar?',
      message: 'Se perderán los cambios de este pedido.',
      confirmLabel: 'Salir',
      cancelLabel: 'Seguir editando',
    );
    if (leave && mounted) Navigator.pop(context);
  }

  List<Product> _visibleProducts() {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final product in widget.products)
        if (!_onlyAdded ||
            _quantities.containsKey(product.id) ||
            _typing.contains(product.id))
          if (query.isEmpty ||
              '${product.name} ${product.groupName ?? ''} ${product.category}'
                  .toLowerCase()
                  .contains(query))
            product,
    ];
  }

  VoidCallback? _toggle(MenuController menu) =>
      _working ? null : () => menu.isOpen ? menu.close() : menu.open();

  Widget _supplierField() => DropdownButtonFormField<int?>(
        key: ValueKey('supplier-$_supplierId'),
        initialValue: _supplierId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Proveedor'),
        items: [
          const DropdownMenuItem(child: Text('Sin proveedor')),
          for (final supplier in _suppliers)
            DropdownMenuItem(
              value: supplier.id,
              child: Text(
                supplier.name,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (value) => setState(() {
          _dirty = true;
          _supplierId = value;
        }),
      );

  Widget _notesField() => TextField(
        controller: _notes,
        minLines: 1,
        maxLines: 4,
        maxLength: 1000,
        decoration: const InputDecoration(
          labelText: 'Notas (opcional)',
          counterText: '',
        ),
        onChanged: (_) => _dirty = true,
      );

  /// Selector de planta en móvil: ocupa lo mismo que el proveedor.
  Widget _floorField() => DropdownButtonFormField<Floor?>(
        key: const ValueKey('order-floor'),
        initialValue: _floor,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Para'),
        items: [
          for (final floor in [null, ...Floor.including([_floor])])
            DropdownMenuItem(
              value: floor,
              child: Text(
                orderFloorLabel(floor),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _working ? null : _setFloor,
      );

  /// Opciones secundarias en móvil.
  Widget _overflowMenu(BuildContext context) => PopupMenuButton<VoidCallback>(
        tooltip: 'Más opciones',
        icon: const Icon(Icons.more_vert),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          if (!_showNotes)
            PopupMenuItem(
              value: () => setState(() => _showNotes = true),
              child: const Text('Añadir nota'),
            ),
          PopupMenuItem(
            value: _addSupplier,
            child: const Text('Nuevo proveedor'),
          ),
          for (final format in OrderExportFormat.values)
            PopupMenuItem(
              enabled: _quantities.isNotEmpty,
              value: () => exportOrder(context, _build(), format),
              child: Text('Exportar a ${format.label}'),
            ),
        ],
      );

  Widget _header(
    BuildContext context, {
    required bool mobile,
    required bool empty,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mobile)
            Row(
              children: [
                Expanded(child: _supplierField()),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: _floorField()),
              ],
            )
          else ...[
            Row(
              children: [
                Expanded(child: _supplierField()),
                const SizedBox(width: AppSpacing.sm),
                IconButton(
                  tooltip: 'Nuevo proveedor',
                  onPressed: _addSupplier,
                  icon: const Icon(Icons.add_business_outlined),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const MutedText('Para'),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final floor in [null, ...Floor.including([_floor])])
                  ChoiceChip(
                    key: ValueKey('order-floor-${floor?.db ?? 'todas'}'),
                    avatar: Icon(
                      floor == null
                          ? Icons.home_work_outlined
                          : floorIcon(floor),
                      size: 17,
                    ),
                    showCheckmark: false,
                    label: Text(orderFloorLabel(floor)),
                    selected: floor == _floor,
                    onSelected: _working ? null : (_) => _setFloor(floor),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (!mobile || _showNotes) ...[
            _notesField(),
            const SizedBox(height: AppSpacing.md),
          ],
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              hintText: 'Buscar producto',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(height: mobile ? AppSpacing.xs : AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment:
                mobile ? WrapAlignment.spaceBetween : WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MenuAnchor(
                menuChildren: [
                  for (final source in ConsumptionSource.values)
                    MenuItemButton(
                      onPressed: () => _loadConsumption(source),
                      child: Text(source.label),
                    ),
                ],
                builder: (_, menu, __) => mobile
                    ? TextButton.icon(
                        onPressed: _toggle(menu),
                        icon: const Icon(Icons.history, size: 18),
                        label: const Text('Añadir lo consumido'),
                      )
                    : FilledButton.tonalIcon(
                        onPressed: _toggle(menu),
                        icon: const Icon(Icons.history, size: 18),
                        label: const Text('Añadir lo consumido'),
                      ),
              ),
              if (!mobile || _onlyAdded || _quantities.isNotEmpty)
                FilterChip(
                  label: Text(
                    mobile
                        ? 'Añadidos'
                        : 'Solo añadidos (${_quantities.length})',
                  ),
                  showCheckmark: !mobile,
                  selected: _onlyAdded,
                  onSelected: (value) => setState(() {
                    _onlyAdded = value;
                    _typing.clear();
                  }),
                ),
            ],
          ),
          if (widget.measures.isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            const WarningLine(
              'No hay unidades de medida. Créalas desde Pedidos para poder '
              'indicar cantidades.',
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (empty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: MutedText(
                'No hay productos que mostrar.',
                textAlign: TextAlign.center,
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final products = _visibleProducts();
    final count = _quantities.length;
    final mobile = context.isMobileLayout;
    final saveButton = FilledButton.icon(
      key: const ValueKey('save-order'),
      onPressed: count == 0 || _working ? null : _save,
      icon: const Icon(Icons.save_outlined, size: 18),
      label: Text(count == 0 ? 'Guardar pedido' : 'Guardar pedido ($count)'),
    );
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_working) _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.order == null
                ? 'Nuevo pedido'
                : 'Editar ${widget.order!.title.toLowerCase()}',
          ),
          actions: [if (mobile) _overflowMenu(context)],
        ),
        body: AppContentFrame(
          maxWidth: AppBreakpoints.formMaxWidth,
          child: ListView.builder(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: products.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _header(
                  context,
                  mobile: mobile,
                  empty: products.isEmpty,
                );
              }
              final product = products[index - 1];
              final id = product.id!;
              return _ProductRow(
                key: ValueKey('order-product-$id'),
                product: product,
                ownStockFloor: (_floor?.ownStock ?? false) ? _floor : null,
                measures: widget.measures,
                measure: _measures[id],
                quantity: _quantities[id] ?? 0,
                consumed: _consumed[id],
                compact: mobile,
                editing: _typing.contains(id),
                onTyping: () => _typing.add(id),
                onMeasure: (measure) => _setMeasure(id, measure),
                onQuantity: (quantity) => _setQuantity(id, quantity),
              );
            },
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: mobile
                ? SizedBox(width: double.infinity, child: saveButton)
                : Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    children: [
                      OrderExportButton(order: count == 0 ? null : _build),
                      saveButton,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Producto del catálogo con su unidad de medida y la cantidad que se pide.
///
/// En móvil ([compact]) es una sola línea con «+» hasta que se añade.
class _ProductRow extends StatelessWidget {
  final Product product;

  /// Planta cuyo stock propio se muestra en lugar del general.
  final Floor? ownStockFloor;
  final List<MeasureUnit> measures;
  final MeasureUnit? measure;
  final int quantity;
  final int? consumed;
  final bool compact;

  /// La cantidad se está escribiendo: no se pliega aunque sea 0.
  final bool editing;
  final VoidCallback onTyping;
  final ValueChanged<MeasureUnit> onMeasure;
  final ValueChanged<int> onQuantity;

  const _ProductRow({
    super.key,
    required this.product,
    required this.ownStockFloor,
    required this.measures,
    required this.measure,
    required this.quantity,
    required this.consumed,
    required this.compact,
    required this.editing,
    required this.onTyping,
    required this.onMeasure,
    required this.onQuantity,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final factor = measure?.factor ?? 1;
    final details = [
      '${ownStockFloor == null ? 'Stock' : 'Stock ${ownStockFloor!.label}'}: '
          '${product.stockForFloor(terrace: ownStockFloor != null)} uds',
      if (consumed != null) 'Consumido: $consumed uds',
      if (quantity > 0 && factor > 1) 'Pides ${quantity * factor} uds',
    ];
    final controls = Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<int>(
            initialValue: measure?.id,
            isExpanded: true,
            decoration: InputDecoration(labelText: compact ? null : 'Unidad'),
            items: [
              for (final option in measures)
                DropdownMenuItem(
                  value: option.id,
                  child: Text(
                    option.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => onMeasure(
              measures.firstWhere((option) => option.id == id),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        _QuantityField(
          label: product.name,
          value: quantity,
          onTyping: onTyping,
          onChanged: measure == null ? null : onQuantity,
        ),
      ],
    );
    if (compact) {
      final added = quantity > 0 || editing;
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product.name, style: theme.textTheme.titleSmall),
                        MutedText(details.join(' · ')),
                      ],
                    ),
                  ),
                  if (!added)
                    IconButton(
                      tooltip: 'Añadir ${product.name}',
                      onPressed: measure == null ? null : () => onQuantity(1),
                      icon: Icon(Icons.add, color: theme.colorScheme.primary),
                    ),
                ],
              ),
              if (added) ...[
                const SizedBox(height: AppSpacing.sm),
                controls,
              ],
            ],
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      color: quantity > 0 ? theme.colorScheme.secondaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(product.name, style: theme.textTheme.titleSmall),
            Text(details.join(' · '), style: theme.textTheme.bodySmall),
            const SizedBox(height: AppSpacing.sm),
            controls,
          ],
        ),
      ),
    );
  }
}

/// Cantidad editable a mano o con los botones «−» y «+».
class _QuantityField extends StatefulWidget {
  final String label;
  final int value;

  /// Se llama al escribir, antes de [onChanged].
  final VoidCallback onTyping;
  final ValueChanged<int>? onChanged;

  const _QuantityField({
    required this.label,
    required this.value,
    required this.onTyping,
    required this.onChanged,
  });

  @override
  State<_QuantityField> createState() => _QuantityFieldState();
}

class _QuantityFieldState extends State<_QuantityField> {
  static const int _max = 9999;

  late final _controller = TextEditingController(text: _text);

  String get _text => widget.value == 0 ? '' : '${widget.value}';

  @override
  void didUpdateWidget(covariant _QuantityField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // No se toca mientras se escribe: el valor ya coincide.
    if ((int.tryParse(_controller.text) ?? 0) != widget.value) {
      _controller.text = _text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Quitar ${widget.label}',
          onPressed: onChanged == null || widget.value == 0
              ? null
              : () => onChanged(widget.value - 1),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 64,
          child: TextField(
            controller: _controller,
            enabled: onChanged != null,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              hintText: '0',
              contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            ),
            onChanged: (text) {
              widget.onTyping();
              onChanged?.call(int.tryParse(text) ?? 0);
            },
          ),
        ),
        IconButton(
          tooltip: 'Añadir ${widget.label}',
          onPressed: onChanged == null || widget.value >= _max
              ? null
              : () => onChanged(widget.value + 1),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}
