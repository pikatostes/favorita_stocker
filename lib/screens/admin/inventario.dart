import 'package:flutter/material.dart';

import '../../formats.dart';
import '../../app_design.dart';
import '../../db.dart';
import '../../models.dart';
import '../../product_entries.dart';
import '../../shifts.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/product_catalog.dart';
import '../../widgets/quantity_stepper.dart';
import '../../widgets/shift_ui.dart';
import 'product_form_dialog.dart';

/// Listado de todo el catálogo con el stock disponible.
///
/// La base de datos guarda unidades sueltas; la tarjeta de cada producto las
/// convierte en cajas completas más las unidades que sobran. El administrador
/// edita el producto, ajusta el stock o lo elimina desde el menú de kebab de
/// cada fila (tanto en productos sueltos como en las variantes de un grupo).
///
/// Si una planta lleva stock propio ([Floor.ownStock]), un selector alterna
/// entre el general y el suyo: su lista descuenta de él automáticamente.
class InventarioScreen extends StatefulWidget {
  /// Cuando se muestra dentro de [AdminScreen] no crea AppBar propia.
  final bool embedded;

  /// `true` para consultar el stock sin ajustarlo (mantenimiento).
  final bool readOnly;

  const InventarioScreen({
    super.key,
    this.embedded = false,
    this.readOnly = false,
  });

  @override
  State<InventarioScreen> createState() => _InventarioScreenState();
}

class _InventarioScreenState extends State<InventarioScreen> {
  bool _ownStock = false;

  /// Planta cuyo stock propio se está viendo; `null` = stock general.
  Floor? get _stockFloor => _ownStock ? Floor.withOwnStock : null;
  bool get _terrace => _stockFloor != null;
  String? _cat; // categoría visible, para el alta de productos

  /// Alta (p == null) o edición de un producto.
  Future<void> _edit([Product? p]) async {
    final form = await showProductEditor(
      context,
      product: p,
      defaultCategory: _cat,
    );
    if (!mounted || form == null) return;

    try {
      if (p == null) {
        await Db.i.addProduct(form.product, groupImage: form.groupImage);
      } else {
        await Db.i.updateProduct(form.product, groupImage: form.groupImage);
      }
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'No se pudo guardar el producto: ${describeDbError(error)}',
      );
    }
  }

  Future<void> _delete(Product p) async {
    final ok = await showConfirmDialog(
      context,
      title: '¿Eliminar ${p.name}?',
      message:
          'Dejará de aparecer en las listas, pero se conserva su histórico.',
      confirmLabel: 'Eliminar',
    );
    if (!mounted) return;
    if (!ok) return;
    try {
      await Db.i.deleteProduct(p.id!);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'No se pudo eliminar el producto: ${describeDbError(error)}',
      );
    }
  }

  Future<void> _adjustStock(Product p) async {
    final stock = _terrace ? p.unitInTerraceStock : p.unitInStock;
    final delta = await showDialog<int>(
      context: context,
      builder: (_) => _StockDialog(product: p, stock: stock, floor: _stockFloor),
    );
    if (!mounted || delta == null || delta == 0 || p.id == null) return;
    try {
      await Db.i.adjustStock(p.id!, delta, terrace: _terrace);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: widget.embedded ? null : AppBar(title: const AppLogo()),
        floatingActionButton: widget.readOnly
            ? null
            : FloatingActionButton(
                tooltip: 'Nuevo producto',
                onPressed: () => _edit(),
                child: const Icon(Icons.add),
              ),
        body: ProductCatalog(
          emptyMessage: widget.readOnly
              ? 'No hay productos.'
              : 'Añade tu primer producto con +',
          headerBuilder: _header,
          onCategoryChanged: (category) => _cat = category,
          productSubtitle: (product) => product.isBottle
              ? 'Botella · se cuenta por unidades'
              : '${product.crateName} · ${product.unitsPerBox} uds/caja',
          trailingBuilder: (_, product, inOverlay) => _ProductActions(
            product: product,
            terrace: _terrace,
            readOnly: widget.readOnly,
            inOverlay: inOverlay,
            onEdit: () => _edit(product),
            onStock: () => _adjustStock(product),
            onDelete: () => _delete(product),
          ),
          groupTrailingBuilder: (context, entry) =>
              _groupStockSummary(context, entry, terrace: _terrace),
        ),
      );

  Widget _header(BuildContext context, List<Product> products) {
    final theme = Theme.of(context);
    final ownStockFloor = Floor.withOwnStock;
    final selector = SegmentedButton<bool>(
      segments: [
        const ButtonSegment(
          value: false,
          icon: Icon(Icons.storefront_outlined),
          label: Text('General'),
        ),
        if (ownStockFloor != null)
          ButtonSegment(
            value: true,
            icon: Icon(floorIcon(ownStockFloor)),
            label: Text(ownStockFloor.label),
          ),
      ],
      selected: {_terrace},
      showSelectedIcon: false,
      onSelectionChanged: (selection) =>
          setState(() => _ownStock = selection.first),
    );
    final summary = Text(
      '${formatCount(products.length, 'producto', 'productos')} · '
      '${_terrace ? 'stock de ${_stockFloor!.label}' : 'stock general'}'
      '${widget.readOnly ? '' : ' · usa ⋮ para editar, ajustar stock o eliminar'}',
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );

    if (!context.isWideLayout) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ownStockFloor != null) ...[
              Align(alignment: Alignment.centerLeft, child: selector),
              const SizedBox(height: AppSpacing.sm),
            ],
            summary,
          ],
        ),
      );
    }

    // En escritorio amplio el selector y el resumen comparten una sola fila.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          if (ownStockFloor != null) ...[
            selector,
            const SizedBox(width: AppSpacing.lg),
          ],
          Expanded(child: summary),
        ],
      ),
    );
  }
}

/// Stock total de un grupo cuando todas sus variantes comparten tipo de caja.
///
/// Si el grupo mezcla cajas distintas, no se puede expresar como un único
/// número de cajas: en ese caso se muestran las unidades totales.
Widget _groupStockSummary(
  BuildContext context,
  ProductEntry entry, {
  bool terrace = false,
}) {
  final total = entry.products.fold<int>(
    0,
    (sum, product) =>
        sum + (terrace ? product.unitInTerraceStock : product.unitInStock),
  );
  final crates = entry.products
      .map((product) => '${product.crateName}\u0000${product.unitsPerBox}')
      .toSet();
  if (entry.products.every((product) => product.isBottle)) {
    return _StockSummary(boxes: total, loose: 0, bottles: true);
  }
  if (crates.length == 1) {
    final perBox = entry.products.first.unitsPerBox;
    return _StockSummary(
      boxes: perBox > 0 ? total ~/ perBox : 0,
      loose: perBox > 0 ? total % perBox : total,
    );
  }
  return Text(
    '$total uds',
    style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
  );
}

/// Cajas completas y unidades sobrantes (o botellas sueltas de alcohol).
class _StockSummary extends StatelessWidget {
  final int boxes;
  final int loose;

  /// `true` para mostrar «N botellas» en lugar de cajas + sueltas.
  final bool bottles;

  const _StockSummary({
    required this.boxes,
    required this.loose,
    this.bottles = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          bottles
              ? '$boxes ${boxes == 1 ? 'botella' : 'botellas'}'
              : '$boxes ${boxes == 1 ? 'caja' : 'cajas'}',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (!bottles)
          Text(
            '+ $loose uds',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// Acciones de un producto del catálogo: editar, ajustar stock y eliminar.
enum _ProductAction { edit, stock, delete }

/// Resumen de stock y menú de kebab de un producto.
///
/// El resumen muestra las cajas completas y las unidades sobrantes (o las
/// botellas sueltas de alcohol). El menú agrupa las tres acciones del
/// administrador; en modo de solo lectura (mantenimiento) solo se muestra el
/// resumen. También se usa en la tarjeta de variantes, por lo que al elegir una
/// acción se cierra antes la tarjeta superpuesta.
class _ProductActions extends StatelessWidget {
  final Product product;

  /// `true` para mostrar el stock propio de una planta.
  final bool terrace;

  /// `true` para ocultar las acciones de administración.
  final bool readOnly;

  /// `true` cuando la fila vive dentro de la tarjeta de variantes.
  final bool inOverlay;

  final VoidCallback onEdit;
  final VoidCallback onStock;
  final VoidCallback onDelete;

  const _ProductActions({
    required this.product,
    required this.terrace,
    required this.readOnly,
    required this.inOverlay,
    required this.onEdit,
    required this.onStock,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unitsPerBox = product.isBottle
        ? 1
        : (product.unitsPerBox < 1 ? 1 : product.unitsPerBox);
    final stock = terrace ? product.unitInTerraceStock : product.unitInStock;
    final summary = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xxs,
      ),
      child: _StockSummary(
        boxes: stock ~/ unitsPerBox,
        loose: stock % unitsPerBox,
        bottles: product.isBottle,
      ),
    );

    if (readOnly) return summary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        summary,
        PopupMenuButton<_ProductAction>(
          tooltip: 'Opciones de ${product.name}',
          icon: const Icon(Icons.more_vert),
          onSelected: (action) {
            if (inOverlay) Navigator.of(context).pop();
            switch (action) {
              case _ProductAction.edit:
                onEdit();
              case _ProductAction.stock:
                onStock();
              case _ProductAction.delete:
                onDelete();
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(
              value: _ProductAction.edit,
              child: Row(
                children: [
                  Icon(Icons.edit_outlined, size: 20),
                  SizedBox(width: 12),
                  Text('Editar producto'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: _ProductAction.stock,
              child: Row(
                children: [
                  Icon(Icons.inventory_2_outlined, size: 20),
                  SizedBox(width: 12),
                  Text('Editar stock'),
                ],
              ),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _ProductAction.delete,
              child: Row(
                children: [
                  Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Eliminar producto',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Diálogo para ajustar el stock por cajas y unidades sueltas.
///
/// Devuelve la diferencia de unidades respecto al stock actual; el control que
/// lo abre llama a [Db.adjustStock] con ese delta.
class _StockDialog extends StatefulWidget {
  final Product product;
  final int stock;

  /// Planta cuyo stock propio se ajusta; `null` = stock general.
  final Floor? floor;

  const _StockDialog({
    required this.product,
    required this.stock,
    this.floor,
  });

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  late int _boxes;
  late int _loose;

  int get _unitsPerBox => widget.product.isBottle
      ? 1
      : (widget.product.unitsPerBox < 1 ? 1 : widget.product.unitsPerBox);
  int get _total => _boxes * _unitsPerBox + _loose;
  int get _delta => _total - widget.stock;

  @override
  void initState() {
    super.initState();
    if (widget.product.isBottle) {
      _boxes = 0;
      _loose = widget.stock;
    } else {
      _boxes = widget.stock ~/ _unitsPerBox;
      _loose = widget.stock % _unitsPerBox;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suffix = widget.floor == null ? '' : ' de ${widget.floor!.label}';
    final bottle = widget.product.isBottle;
    String units(int value) =>
        bottle ? '$value ${value == 1 ? 'botella' : 'botellas'}' : '$value uds';
    return AlertDialog(
      title: Text('Editar stock$suffix'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.product.name, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Stock actual$suffix: ${units(widget.stock)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (bottle)
              QuantityStepper(
                label: 'Botellas',
                value: _loose,
                onDecrement: _loose > 0 ? () => setState(() => _loose--) : null,
                onIncrement: () => setState(() => _loose++),
              )
            else
              Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.md,
                children: [
                  QuantityStepper(
                    label: 'Cajas',
                    hint: '$_unitsPerBox uds',
                    value: _boxes,
                    onDecrement:
                        _boxes > 0 ? () => setState(() => _boxes--) : null,
                    onIncrement: () => setState(() => _boxes++),
                  ),
                  QuantityStepper(
                    label: 'Sueltas',
                    value: _loose,
                    onDecrement:
                        _loose > 0 ? () => setState(() => _loose--) : null,
                    onIncrement: () => setState(() => _loose++),
                  ),
                ],
              ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Nuevo total: ${units(_total)}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              _delta == 0
                  ? 'Sin cambios'
                  : _delta > 0
                      ? 'Se añaden ${units(_delta)}'
                      : 'Se quitan ${units(-_delta)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _delta == 0 ? null : () => Navigator.pop(context, _delta),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
