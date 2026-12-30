import 'package:flutter/material.dart';

import '../app_design.dart';
import '../auth_controller.dart';
import '../data/night_list.dart';
import '../db.dart';
import '../formats.dart';
import '../models.dart';
import '../product_entries.dart';
import '../schedule.dart';
import '../shifts.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_ui.dart';
import '../widgets/category_tabs.dart';
import '../widgets/quantity_stepper.dart';
import 'confirmar_lista.dart';
import 'plan.dart';

/// Introducir o editar una lista de consumo de una noche.
class RegistroScreen extends StatefulWidget {
  /// Lista existente que se va a editar. Si es `null`, la pantalla crea una
  /// lista nueva y empieza vacía.
  final NightList? list;

  /// Fecha y planta iniciales para una lista nueva. En una existente mandan los
  /// datos de [list].
  final DateTime? date;
  final Floor? initialFloor;

  const RegistroScreen({
    super.key,
    this.list,
    this.date,
    this.initialFloor,
  });

  @override
  State<RegistroScreen> createState() => _RegistroScreenState();
}

class _RegistroScreenState extends State<RegistroScreen> {
  // A las 3:00 sigue siendo la noche de "ayer" (cambio de jornada).
  late DateTime _date;

  /// Cada lista pertenece a una planta. Al editar una guardada no se cambia.
  late Floor _floor;

  /// Lista que se está editando, o `null` mientras sea nueva.
  NightList? _list;

  bool get _locked => _list != null;

  /// Cajas completas y botellines sueltos por producto. La cantidad se guarda
  /// siempre en botellines (cajas × unidades por caja + sueltos).
  final Map<int, int> _boxes = {};
  final Map<int, int> _loose = {};

  /// Consumo ya guardado de la noche y planta actuales. El stock de la BD ya lo
  /// tiene descontado, así que se suma para calcular el máximo editable: al
  /// guardar, la RPC devuelve ese consumo antes de descontar la lista nueva.
  final Map<int, int> _savedQuantities = {};
  bool _gridView = false;

  /// La lista cargada ya se finalizó: se muestra cerrada y sin cambios
  /// pendientes, pero se puede reabrir editándola y guardándola.
  bool _finalized = false;

  /// El aviso de lista finalizada se ha cerrado a mano.
  bool _finalizeNoticeDismissed = false;

  /// La lista cargada tiene consumo guardado y se puede finalizar.
  bool _hasSavedNight = false;
  late Future<List<Product>> _future = Db.i.products();
  late final VoidCallback _stopWatching;

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = Db.i.products();
    });
  }

  int _boxSize(Product p) => p.unitsPerBox < 1 ? 1 : p.unitsPerBox;

  /// Total de botellines de un producto (cajas completas + sueltos).
  int _totalFor(Product p) =>
      (_boxes[p.id] ?? 0) * _boxSize(p) + (_loose[p.id] ?? 0);

  /// Unidades que se pueden pedir como máximo en esta planta.
  ///
  /// Se parte del stock de la BD y se devuelve lo que ya consumía esta misma
  /// lista (si se está editando), porque ese consumo ya está descontado.
  int _availableStock(Product product) => product.maxUnitsForFloor(
        terrace: _floor.ownStock,
        alreadySaved: _savedQuantities[product.id] ?? 0,
      );

  /// Producto sin stock y sin cantidad pendiente: se muestra desactivado.
  bool _isDisabled(Product product) =>
      _availableStock(product) <= 0 && _totalFor(product) == 0;

  /// Grupo sin ninguna variante disponible (ni con cantidad pendiente).
  bool _entryDisabled(ProductEntry entry) => entry.products.every(_isDisabled);

  /// Texto de disponibilidad para el formulario.
  String _availabilityLabel(Product product) {
    final available = _availableStock(product);
    return available <= 0 ? 'Sin stock' : 'Máx. $available';
  }

  /// Subtítulo de un producto suelto: caja + disponibilidad.
  String _productHint(Product product) =>
      '${_boxHint(product)} · ${_availabilityLabel(product)}';

  /// Subtítulo de un grupo: variantes y cuántas están sin stock.
  String _entryHint(ProductEntry entry) {
    final unavailable = entry.products.where(_isDisabled).length;
    if (unavailable == entry.products.length) return 'Sin stock';
    final base = _variantsLabel(entry.products);
    return unavailable == 0 ? base : '$base · $unavailable sin stock';
  }

  @override
  void initState() {
    super.initState();
    _list = widget.list;
    final list = _list;
    _date = list == null
        ? (widget.date ?? Schedule.serviceDay(DateTime.now()))
        : (DateTime.tryParse(list.date) ?? Schedule.serviceDay(DateTime.now()));
    _floor = list?.floor ??
        widget.initialFloor ??
        AuthController.i.user?.effectiveFloor ??
        Floor.main;
    _stopWatching = Db.i.watchTables(
      {...Db.productTables, ...Db.nightTables},
      _reload,
    );
    _loadNight();
  }

  /// Carga en el formulario el consumo de la lista que se está editando.
  ///
  /// Una lista nueva empieza vacía: ya no se precarga la última lista de la
  /// noche y planta, porque pueden existir varias y cada una es independiente.
  Future<void> _loadNight() async {
    final list = _list;
    if (list == null) {
      _boxes.clear();
      _loose.clear();
      _savedQuantities.clear();
      _finalized = false;
      _hasSavedNight = false;
      return;
    }
    try {
      final products = await _future;
      final fresh = await Db.i.nightList(list.id);
      final saved = await Db.i.nightConsumptionForList(list.id);
      // Si mientras cargaba se abrió otra lista, no se pisa la nueva.
      if (!mounted || _list?.id != list.id) return;
      final boxes = <int, int>{};
      final loose = <int, int>{};
      for (final p in products) {
        final total = saved[p.id] ?? 0;
        if (total <= 0) continue;
        final size = _boxSize(p);
        // Las botellas (y cualquier producto de 1 ud/caja) se cuentan como
        // unidades sueltas: no tiene sentido hablar de cajas.
        if (size <= 1) {
          boxes[p.id!] = 0;
          loose[p.id!] = total;
        } else {
          boxes[p.id!] = total ~/ size;
          loose[p.id!] = total % size;
        }
      }
      setState(() {
        if (fresh != null) _list = fresh;
        _finalized = fresh?.finalized ?? false;
        _finalizeNoticeDismissed = false;
        _hasSavedNight = saved.isNotEmpty;
        _boxes
          ..clear()
          ..addAll(boxes);
        _loose
          ..clear()
          ..addAll(loose);
        _savedQuantities
          ..clear()
          ..addAll(saved);
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo cargar la lista guardada: '
            '${describeDbError(error)}'),
      ));
    }
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  void _setBoxes(Product product, int value, {StateSetter? refreshOverlay}) {
    setState(() => _boxes[product.id!] = value < 0 ? 0 : value);
    refreshOverlay?.call(() {});
  }

  void _setLoose(Product product, int value, {StateSetter? refreshOverlay}) {
    setState(() => _loose[product.id!] = value < 0 ? 0 : value);
    refreshOverlay?.call(() {});
  }

  /// Controles de cantidad de un producto (cajas completas y sueltos).
  ///
  /// El incremento se bloquea al alcanzar el stock disponible. Si el producto
  /// no tiene stock ni cantidad pendiente, sus controles quedan desactivados.
  Widget _quantityControls(Product product, {StateSetter? refreshOverlay}) {
    if (_isDisabled(product)) {
      final theme = Theme.of(context);
      return Text(
        'Sin stock',
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.error,
          fontWeight: FontWeight.w700,
        ),
      );
    }
    final unit = _boxSize(product);
    final boxes = _boxes[product.id] ?? 0;
    final loose = _loose[product.id] ?? 0;
    final total = _totalFor(product);
    final available = _availableStock(product);
    final canAddBox = unit > 1 && total + unit <= available;
    final canAddLoose = total + 1 <= available;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        if (unit > 1)
          QuantityStepper(
            label: 'Cajas',
            value: boxes,
            onDecrement: boxes > 0
                ? () => _setBoxes(product, boxes - 1,
                    refreshOverlay: refreshOverlay)
                : null,
            onIncrement: canAddBox
                ? () => _setBoxes(product, boxes + 1,
                    refreshOverlay: refreshOverlay)
                : null,
          ),
        QuantityStepper(
          label: product.isBottle
              ? 'Botellas'
              : (unit > 1 ? 'Sueltos' : 'Unidades'),
          value: loose,
          onDecrement: loose > 0
              ? () =>
                  _setLoose(product, loose - 1, refreshOverlay: refreshOverlay)
              : null,
          onIncrement: canAddLoose
              ? () =>
                  _setLoose(product, loose + 1, refreshOverlay: refreshOverlay)
              : null,
        ),
      ],
    );
  }

  /// Imagen a mostrar de un producto/variante: la suya o, si no tiene, la del
  /// grupo al que pertenece (p. ej. todas las Cruzcampo comparten marca).
  String? _productImage(Product product) {
    final own = product.image?.trim();
    if (own != null && own.isNotEmpty) return own;
    final group = product.groupImage?.trim();
    return group != null && group.isNotEmpty ? group : null;
  }

  String _boxHint(Product product) {
    if (product.isBottle) return 'Botella';
    final unit = _boxSize(product);
    if (unit <= 1) return 'Unidad suelta';
    return '${product.crateName} · $unit uds/caja';
  }

  /// Subtítulo de una variante dentro de un grupo.
  ///
  /// En las botellas la marca ya aparece como sección y el tipo como título, así
  /// que solo se muestra la caja. En el resto se añade la subcategoría cuando
  /// aporta algo (p. ej. dos Cruzcampo con distinto tipo). Siempre termina con
  /// la disponibilidad máxima de esa planta.
  String _variantHint(Product product) {
    final base = _boxHint(product);
    final withStock = '$base · ${_availabilityLabel(product)}';
    if (product.isBottle) return withStock;
    final subcategory = product.subcategory?.trim() ?? '';
    if (subcategory.isEmpty || subcategory == product.name) return withStock;
    return '$subcategory · $withStock';
  }

  /// «N botellas · M marcas» para grupos de alcohol, «N variantes» para el
  /// resto.
  static String _variantsLabel(List<Product> products) {
    final count = products.length;
    if (products.isNotEmpty && products.every((p) => p.isBottle)) {
      final base = '$count ${count == 1 ? 'botella' : 'botellas'}';
      final brands = products
          .map((p) => p.subcategory?.trim() ?? '')
          .where((brand) => brand.isNotEmpty)
          .toSet();
      if (brands.isEmpty) return base;
      return '$base · ${brands.length} '
          '${brands.length == 1 ? 'marca' : 'marcas'}';
    }
    return '$count ${count == 1 ? 'variante' : 'variantes'}';
  }

  /// Miniatura unificada de las filas y tarjetas.
  Widget _thumb(String? path, IconData placeholder, {double size = 48}) {
    final cleaned = path?.trim();
    final theme = Theme.of(context);
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.1),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: cleaned == null || cleaned.isEmpty
          ? Icon(
              placeholder,
              size: size * 0.52,
              color: theme.colorScheme.onSurfaceVariant,
            )
          : Image.asset(
              cleaned,
              fit: BoxFit.contain,
              cacheWidth: cacheWidth,
              errorBuilder: (_, __, ___) => Icon(
                Icons.broken_image_outlined,
                size: size * 0.52,
                color: theme.colorScheme.error,
              ),
            ),
    );
  }

  Widget _totalBadge(int total) {
    final theme = Theme.of(context);
    final hasValue = total > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: hasValue
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: hasValue
              ? (theme.legacyUi
                  ? theme.colorScheme.primary.withValues(alpha: 0.28)
                  : theme.colorScheme.outline)
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Text(
        hasValue ? '$total uds' : 'Sin añadir',
        style: theme.textTheme.labelSmall?.copyWith(
          color: hasValue
              ? theme.colorScheme.onPrimaryContainer
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _productTile(
    Product product, {
    String? title,
    String? subtitle,
    StateSetter? refreshOverlay,
  }) {
    final total = _totalFor(product);
    final disabled = _isDisabled(product);
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 620;
          final theme = Theme.of(context);
          final identity = Row(
            children: [
              _thumb(_productImage(product), Icons.local_drink_outlined),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title ?? product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle ?? _productHint(product),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _totalBadge(total),
            ],
          );

          if (compact) {
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  identity,
                  const SizedBox(height: AppSpacing.md),
                  _quantityControls(product, refreshOverlay: refreshOverlay),
                ],
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: AppSpacing.lg),
                _quantityControls(product, refreshOverlay: refreshOverlay),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _chooseVariants(ProductEntry entry) async {
    final variants = entry.products;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshOverlay) {
          final screen = MediaQuery.sizeOf(context);
          final height = screen.width < AppBreakpoints.mobileMax
              ? screen.height * 0.82
              : screen.height * 0.72;
          final sections = buildProductSubgroups(entry);
          Widget variantTile(Product variant, StateSetter refresh) =>
              _productTile(
                variant,
                title: ProductEntry.label(variant),
                subtitle: _variantHint(variant),
                refreshOverlay: refresh,
              );
          return SizedBox(
            height: height,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.sm,
                    AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.groupName!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            Text(
                              variants.every((p) => p.isBottle)
                                  ? _variantsLabel(variants)
                                  : '${_variantsLabel(variants)} · ajusta '
                                      'cajas y sueltos',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    children: [
                      if (sections.isEmpty)
                        for (final variant in variants) ...[
                          variantTile(variant, refreshOverlay),
                          const Divider(height: 1),
                        ]
                      else
                        for (final section in sections) ...[
                          if (section.hasName) _brandHeader(section.name),
                          for (final variant in section.products) ...[
                            variantTile(variant, refreshOverlay),
                            const Divider(height: 1),
                          ],
                        ],
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      child: const Text('Listo'),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Cabecera de una marca dentro de un grupo de alcohol.
  Widget _brandHeader(String brand) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Text(
        brand,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _groupListTile(ProductEntry entry) {
    final count = entry.products.fold<int>(
      0,
      (total, product) => total + _totalFor(product),
    );
    final theme = Theme.of(context);
    final disabled = _entryDisabled(entry);
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled ? null : () => _chooseVariants(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                _thumb(entry.image, Icons.inventory_2_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.groupName!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _entryHint(entry),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: disabled
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (count > 0) _totalBadge(count),
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  disabled ? Icons.block : Icons.chevron_right,
                  size: 22,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Imagen de una tarjeta de cuadrícula, con placeholder si no hay archivo.
  Widget _gridThumb(String? path, IconData placeholder) {
    final theme = Theme.of(context);
    final cleaned = path?.trim();
    return LayoutBuilder(
      builder: (context, constraints) {
        // Decodifica el asset al ancho real de la celda en vez de a su tamaño
        // original (hay PNG de más de 1700 px para una tarjeta de ~150 px).
        final width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 200;
        final cacheWidth =
            (width * MediaQuery.devicePixelRatioOf(context)).round();
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(AppRadii.sm),
          ),
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: cleaned == null || cleaned.isEmpty
              ? Icon(
                  placeholder,
                  size: 38,
                  color: theme.colorScheme.onSurfaceVariant,
                )
              : Image.asset(
                  cleaned,
                  fit: BoxFit.contain,
                  cacheWidth: cacheWidth,
                  errorBuilder: (_, __, ___) => Icon(
                    Icons.broken_image_outlined,
                    size: 38,
                    color: theme.colorScheme.error,
                  ),
                ),
        );
      },
    );
  }

  Widget _groupGridCard(ProductEntry entry) {
    final count = entry.products.fold<int>(
      0,
      (total, product) => total + _totalFor(product),
    );
    final theme = Theme.of(context);
    final disabled = _entryDisabled(entry);
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: disabled ? null : () => _chooseVariants(entry),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _gridThumb(entry.image, Icons.inventory_2_outlined),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  entry.groupName!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _entryHint(entry),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: disabled
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (count > 0) _totalBadge(count),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _productGridCard(Product product) {
    final total = _totalFor(product);
    final theme = Theme.of(context);
    final disabled = _isDisabled(product);
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: disabled ? null : () => _editQuantity(product),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _gridThumb(
                    _productImage(product),
                    Icons.local_drink_outlined,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _productHint(product),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: disabled
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    _totalBadge(total),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editQuantity(Product product) async {
    if (_isDisabled(product)) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshOverlay) => Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _thumb(
                    _productImage(product),
                    Icons.local_drink_outlined,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          _productHint(product),
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              const Divider(),
              const SizedBox(height: AppSpacing.lg),
              _quantityControls(product, refreshOverlay: refreshOverlay),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Listo'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryList(List<Product> products) {
    final entries = buildProductEntries(products);
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      itemCount: entries.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return entry.isGroup
            ? _groupListTile(entry)
            : _productTile(entry.products.single);
      },
    );
  }

  Widget _categoryGrid(List<Product> products) {
    final entries = buildProductEntries(products);
    return LayoutBuilder(
      builder: (context, constraints) {
        // En escritorio amplio la lista comparte fila con el panel de resumen,
        // así que se reserva algo más de ancho por tarjeta.
        final columns = AppBreakpoints.gridColumns(
          constraints.maxWidth,
          min: 2,
          max: 5,
          minTileWidth: context.isWideLayout ? 180 : 150,
        );
        return GridView.builder(
          padding: const EdgeInsets.all(AppSpacing.md),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: AppSpacing.sm,
            mainAxisSpacing: AppSpacing.sm,
            mainAxisExtent: 200,
          ),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return entry.isGroup
                ? _groupGridCard(entry)
                : _productGridCard(entry.products.single);
          },
        );
      },
    );
  }

  Future<void> _pickDate() async {
    if (_locked) return;
    final d = await showDatePicker(
        context: context,
        initialDate: _date,
        firstDate: Schedule.retentionLimit(),
        lastDate: DateTime.now());
    if (d == null || d == _date) return;
    setState(() {
      _date = d;
      // La lista nueva empieza vacía para esa fecha.
      _boxes.clear();
      _loose.clear();
      _savedQuantities.clear();
      _finalized = false;
      _hasSavedNight = false;
    });
  }

  Future<void> _pickFloor(Floor floor) async {
    if (_locked || floor == _floor) return;
    setState(() {
      _floor = floor;
      // La lista nueva empieza vacía para esa planta.
      _boxes.clear();
      _loose.clear();
      _savedQuantities.clear();
      _finalized = false;
      _hasSavedNight = false;
    });
  }

  Future<void> _save() async {
    final products = await _future;
    if (!mounted) return;
    final qty = <int, int>{}; // total de botellines (lo que se guarda)
    final loose = <int, int>{}; // sueltos: se mezclan en el plan
    final boxes = <int, int>{}; // cajas completas: van dedicadas en el plan
    final lines = <LineaPedido>[]; // resumen que se pide confirmar
    for (final p in products) {
      final b = _boxes[p.id] ?? 0;
      final l = _loose[p.id] ?? 0;
      if (b == 0 && l == 0) continue;
      final total = b * _boxSize(p) + l;
      final available = _availableStock(p);
      if (total > available) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'Solo hay $available unidades disponibles de ${p.name}. '
            'Ajusta la cantidad antes de guardar.',
          ),
        ));
        return;
      }
      qty[p.id!] = total;
      if (l > 0) loose[p.id!] = l;
      if (b > 0) boxes[p.id!] = b;
      lines.add(LineaPedido(p, boxes: b, loose: l));
    }
    if (qty.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Añade algún botellín a la lista')));
      return;
    }
    // Pantalla intermedia: se revisa el resumen y se confirma antes de guardar.
    final date = _date;
    final floor = _floor;
    final confirmed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ConfirmarListaScreen(date: date, floor: floor, lines: lines),
      ),
    );
    if (confirmed != true || !mounted) return;
    final int nightId;
    try {
      nightId = await Db.i.saveNight(
        Schedule.fmt(date),
        floor,
        qty,
        nightId: _list?.id,
      );
      final savedList = await Db.i.nightList(nightId);
      if (!mounted) return;
      if (savedList != null) setState(() => _list = savedList);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo guardar la lista: '
            '${describeDbError(error)}'),
      ));
      return;
    }
    if (!mounted) return;
    // Mantenimiento sigue el estado de la lista desde su Inicio; el resto de
    // usuarios recibe aquí la confirmación de que se guardó correctamente.
    if (AuthController.i.user?.isMaintenance != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lista guardada correctamente.')),
      );
    }
    // Refleja exactamente lo guardado (el total repartido en cajas y sueltos).
    await _loadNight();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlanScreen(
          qty: loose,
          fullBoxes: boxes,
          title:
              _list == null ? 'Montar cajas' : 'Montar cajas · ${_list!.title}',
          date: Schedule.fmt(date),
          floor: floor,
          nightId: nightId,
        ),
      ),
    );
  }

  /// Cierra esta lista. El consumo se conserva para stock, plan e histórico.
  Future<void> _finalize() async {
    final list = _list;
    if (list == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Finalizar ${list.title}'),
        content: Text(
          'La lista de ${list.floor.label} seguirá en el histórico y el stock, '
          'pero quedará marcada como cerrada. Podrás reabrirla si la editas y '
          'guardas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Finalizar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await Db.i.finalizeNightList(list.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo finalizar la lista: '
            '${describeDbError(error)}'),
      ));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${list.title} finalizada.')),
    );
    await _loadNight();
  }

  Widget _header() {
    // Controles compactos: fecha, planta y modo de visualización.
    // En móvil cada control es una tarjeta con el icono encima y el dato
    // debajo, para que quepan en una sola fila; en tablet y escritorio se
    // mantienen los controles anchos de siempre.
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMax;

    final controlDecoration = BoxDecoration(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppRadii.md),
      border: Border.all(color: theme.colorScheme.outlineVariant),
    );

    final dateControl = compact
        ? _compactTile(
            tooltip: _locked
                ? 'La fecha de una lista guardada no se cambia'
                : 'Cambiar fecha del servicio',
            onTap: _locked ? null : _pickDate,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 13,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      formatWeekdayShort(_date),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Text(
                  formatDayMonth(_date),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          )
        : Tooltip(
            message: _locked
                ? 'La fecha de una lista guardada no se cambia'
                : 'Cambiar fecha del servicio',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.md),
                onTap: _locked ? null : _pickDate,
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: controlDecoration,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_rounded,
                          size: 17, color: theme.colorScheme.primary),
                      const SizedBox(width: 7),
                      Text(
                        formatShortDate(_date),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        _locked ? Icons.lock_outline : Icons.expand_more,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

    // Desplegable de planta: la lista guardada se consulta por separado para
    // cada una.
    final floorControl = compact
        ? _compactTile(
            tooltip: _locked
                ? 'La planta de una lista guardada no se cambia'
                : 'Cambiar la planta de la lista',
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<Floor>(
                    value: _floor,
                    isDense: true,
                    padding: EdgeInsets.zero,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    icon: Icon(
                      _locked ? Icons.lock_outline : Icons.expand_more,
                      size: 12,
                    ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                    selectedItemBuilder: (context) => [
                      for (final floor in Floor.including([_floor]))
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(floor.short),
                        ),
                    ],
                    items: [
                      for (final floor in Floor.including([_floor]))
                        DropdownMenuItem(
                          value: floor,
                          child: Text(
                            floor.label,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                    ],
                    onChanged: _locked
                        ? null
                        : (value) {
                            if (value != null) _pickFloor(value);
                          },
                  ),
                ),
              ],
            ),
          )
        : Tooltip(
            message: _locked
                ? 'La planta de una lista guardada no se cambia'
                : 'Cambiar la planta de la lista',
            child: Material(
              color: Colors.transparent,
              child: Container(
                height: 40,
                padding: const EdgeInsets.only(left: 10, right: 4),
                decoration: controlDecoration,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.layers_outlined,
                        size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<Floor>(
                        value: _floor,
                        isDense: true,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        icon: Icon(
                          _locked ? Icons.lock_outline : Icons.expand_more,
                          size: 18,
                        ),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                        selectedItemBuilder: (context) => [
                          for (final floor in Floor.including([_floor]))
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('Planta: ${floor.label}'),
                            ),
                        ],
                        items: [
                          for (final floor in Floor.including([_floor]))
                            DropdownMenuItem(
                              value: floor,
                              child: Text(floor.label),
                            ),
                        ],
                        onChanged: _locked
                            ? null
                            : (value) {
                                if (value != null) _pickFloor(value);
                              },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

    final viewControl = compact
        ? _compactTile(
            width: 44,
            tooltip: _gridView ? 'Ver en lista' : 'Ver en cuadrícula',
            onTap: () => setState(() => _gridView = !_gridView),
            child: Center(
              child: Icon(
                _gridView ? Icons.grid_view_rounded : Icons.view_list_rounded,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : Container(
            height: 40,
            padding: const EdgeInsets.all(3),
            decoration: controlDecoration,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _viewModeButton(
                  icon: Icons.view_list_rounded,
                  selected: !_gridView,
                  tooltip: 'Ver en lista',
                  onTap: () => setState(() => _gridView = false),
                ),
                _viewModeButton(
                  icon: Icons.grid_view_rounded,
                  selected: _gridView,
                  tooltip: 'Ver en cuadrícula',
                  onTap: () => setState(() => _gridView = true),
                ),
              ],
            ),
          );

    final list = _list;
    final subtitle = list == null
        ? 'Elige los productos y guarda la lista'
        : '${list.floor.label}'
            '${list.createdAt == null ? '' : ' · ${formatTime(list.createdAt!)}'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeader(
          eyebrow: 'Operación nocturna',
          title: list == null ? 'Nueva lista' : 'Lista ${list.listNo}',
          subtitle: subtitle,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Volver a las listas',
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              if (!compact) ...[
                const SizedBox(width: AppSpacing.xs),
                const AppLogo(height: 24),
              ],
            ],
          ),
          compact: true,
          // En móvil los controles van dentro de la cabecera, a la altura del
          // título, en vez de ocupar una fila completa debajo.
          inlineActions: compact,
          actions: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [dateControl, floorControl, viewControl],
            ),
          ],
        ),
        if (_finalized && !_finalizeNoticeDismissed) ...[
          const SizedBox(height: AppSpacing.sm),
          AlertBanner(
            message: 'Lista finalizada. Su consumo sigue en el histórico y el '
                'stock. Si la editas y guardas, se reabre.',
            icon: Icons.task_alt,
            dense: true,
            action: IconButton(
              tooltip: 'Cerrar aviso',
              onPressed: () => setState(() => _finalizeNoticeDismissed = true),
              icon: const Icon(Icons.close, size: 18),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
          ),
        ],
      ],
    );
  }

  /// Tarjeta compacta de la cabecera en móvil: 44 px de alto y ancho según su
  /// contenido, con el icono y el dato apilados en dos líneas.
  Widget _compactTile({
    required String tooltip,
    required Widget child,
    VoidCallback? onTap,
    double? width,
  }) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppRadii.md);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            width: width,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _viewModeButton({
    required IconData icon,
    required bool selected,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected
            ? theme.colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.sm),
          child: SizedBox(
            width: 34,
            height: 32,
            child: Icon(
              icon,
              size: 18,
              color: selected
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  ({int products, int boxes, int units}) _summary(List<Product> products) {
    var selected = 0;
    var boxes = 0;
    var units = 0;
    for (final product in products) {
      final productBoxes = _boxes[product.id] ?? 0;
      final loose = _loose[product.id] ?? 0;
      if (productBoxes == 0 && loose == 0) continue;
      selected++;
      if (_boxSize(product) > 1) boxes += productBoxes;
      units += productBoxes * _boxSize(product) + loose;
    }
    return (products: selected, boxes: boxes, units: units);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, pageConstraints) {
            final isWide = context.isWideLayout;
            final maxContentWidth = isWide
                ? AppBreakpoints.wideContentMaxWidth
                : AppBreakpoints.contentMaxWidth;
            final contentWidth = pageConstraints.maxWidth > maxContentWidth
                ? maxContentWidth
                : pageConstraints.maxWidth;
            return FutureBuilder<List<Product>>(
              future: _future,
              builder: (_, snapshot) {
                final products = snapshot.data;
                final summary = products == null
                    ? (products: 0, boxes: 0, units: 0)
                    : _summary(products);
                final showWidePanel =
                    isWide && products != null && products.isNotEmpty;
                return Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SizedBox(
                          width: contentWidth,
                          child: Column(
                            children: [
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  pageConstraints.maxWidth >=
                                          AppBreakpoints.tabletMin
                                      ? AppSpacing.xl
                                      : AppSpacing.lg,
                                  pageConstraints.maxWidth >=
                                          AppBreakpoints.tabletMin
                                      ? AppSpacing.md
                                      : AppSpacing.sm,
                                  pageConstraints.maxWidth >=
                                          AppBreakpoints.tabletMin
                                      ? AppSpacing.xl
                                      : AppSpacing.lg,
                                  pageConstraints.maxWidth >=
                                          AppBreakpoints.tabletMin
                                      ? AppSpacing.md
                                      : AppSpacing.sm,
                                ),
                                child: _header(),
                              ),
                              Expanded(
                                child: showWidePanel
                                    ? Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(child: _content(snapshot)),
                                          const SizedBox(
                                            width: AppSpacing.lg,
                                          ),
                                          SizedBox(
                                            width: 320,
                                            child: SingleChildScrollView(
                                              padding: const EdgeInsets.only(
                                                right: AppSpacing.xl,
                                                bottom: AppSpacing.md,
                                              ),
                                              child: _wideSummaryPanel(
                                                summary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : _content(snapshot),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!showWidePanel &&
                        products != null &&
                        products.isNotEmpty)
                      MontajeActionBar(
                        contentWidth: contentWidth,
                        products: summary.products,
                        boxes: summary.boxes,
                        units: summary.units,
                        onSave: _save,
                        canFinalize: _hasSavedNight && !_finalized,
                        onFinalize: _finalize,
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Panel lateral de resumen y acciones para escritorio amplio. Mantiene
  /// siempre visibles el total del pedido y el guardado sin tapar la lista.
  Widget _wideSummaryPanel(({int products, int boxes, int units}) summary) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Resumen de montaje',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Pedido de ${_floor.label.toLowerCase()}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _wideMetric('Productos', summary.products),
            _wideMetric('Cajas', summary.boxes),
            _wideMetric('Unidades', summary.units),
            const SizedBox(height: AppSpacing.lg),
            if (_hasSavedNight && !_finalized) ...[
              OutlinedButton.icon(
                onPressed: _finalize,
                icon: const Icon(Icons.task_alt, size: 18),
                label: const Text('Finalizar lista'),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.inventory_2_outlined, size: 19),
              label: const Text('Guardar y montar cajas'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wideMetric(String label, int value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            '$value',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(AsyncSnapshot<List<Product>> snapshot) {
    if (snapshot.hasError) {
      return AppErrorState(
        title: 'No se pudieron cargar los productos.',
        error: snapshot.error!,
        onRetry: _reload,
      );
    }
    if (!snapshot.hasData) {
      return const AppLoadingState(label: 'Cargando el catálogo…');
    }
    if (snapshot.data!.isEmpty) {
      return const AppEmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'No hay productos en el catálogo',
        message: 'Añade productos desde Admin → Productos para empezar a '
            'preparar la lista de montaje.',
      );
    }
    final products = snapshot.data!;
    return CategoryTabs(
      products: products,
      badge: (category) {
        final count = products
            .where((product) =>
                product.category == category && _totalFor(product) > 0)
            .length;
        return count == 0 ? '' : ' ($count)';
      },
      builder: (_, categoryProducts) => _gridView
          ? _categoryGrid(categoryProducts)
          : _categoryList(categoryProducts),
    );
  }
}

/// Barra fija de montaje: resume el pedido y mantiene la acción principal
/// accesible sin tapar el contenido ni la navegación inferior.
class MontajeActionBar extends StatelessWidget {
  final double contentWidth;
  final int products;
  final int boxes;
  final int units;
  final VoidCallback onSave;

  /// Muestra «Finalizar lista» cuando hay una lista guardada que cerrar.
  final bool canFinalize;
  final VoidCallback? onFinalize;

  const MontajeActionBar({
    super.key,
    required this.contentWidth,
    required this.products,
    required this.boxes,
    required this.units,
    required this.onSave,
    this.canFinalize = false,
    this.onFinalize,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // En móvil la acción principal se reduce a una tarjeta compacta de 44 px
    // a la derecha del resumen, en lugar de un botón a todo el ancho.
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.mobileMax;
    final summary = Wrap(
      spacing: compact ? AppSpacing.sm : AppSpacing.lg,
      runSpacing: AppSpacing.xs,
      children: [
        _SummaryMetric(label: 'Productos', value: '$products'),
        _SummaryMetric(label: 'Cajas', value: '$boxes'),
        _SummaryMetric(label: 'Unidades', value: '$units'),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: compact ? AppSpacing.xs : AppSpacing.md,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: contentWidth),
            child: compact
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: summary),
                      if (canFinalize) ...[
                        const SizedBox(width: AppSpacing.sm),
                        _compactFinalizeButton(context),
                      ],
                      const SizedBox(width: AppSpacing.md),
                      _compactSaveButton(context),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: summary),
                      if (canFinalize) ...[
                        const SizedBox(width: AppSpacing.lg),
                        TextButton.icon(
                          onPressed: onFinalize,
                          icon: const Icon(Icons.task_alt, size: 19),
                          label: const Text('Finalizar lista'),
                        ),
                      ],
                      const SizedBox(width: AppSpacing.lg),
                      FilledButton.icon(
                        onPressed: onSave,
                        icon: const Icon(Icons.inventory_2_outlined, size: 19),
                        label: const Text('Guardar y montar cajas'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Botón compacto de «Finalizar lista»: tarjeta de 40 px con el mismo
  /// borde que los controles de la cabecera, a la izquierda del guardado.
  Widget _compactFinalizeButton(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppRadii.md);
    return Tooltip(
      message: 'Finalizar lista',
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: InkWell(
          onTap: onFinalize,
          borderRadius: radius,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              Icons.task_alt,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  /// Botón compacto de guardado: conserva el color primario del botón
  /// original, con 40 px de alto y 128 px de ancho para que siga leyéndose
  /// como acción principal sin ocupar todo el ancho.
  Widget _compactSaveButton(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppRadii.md);
    return Tooltip(
      message: 'Guardar y montar cajas',
      child: Material(
        color: theme.colorScheme.primary,
        borderRadius: radius,
        child: InkWell(
          onTap: onSave,
          borderRadius: radius,
          child: Container(
            height: 40,
            constraints: const BoxConstraints(minWidth: 128),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 17,
                  color: theme.colorScheme.onPrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Guardar',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label.toLowerCase(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
