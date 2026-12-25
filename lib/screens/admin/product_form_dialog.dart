import 'package:flutter/material.dart';

import '../../app_design.dart';
import '../../db.dart';
import '../../models.dart';

/// Datos que devuelve el formulario de alta/edición de un producto.
typedef ProductFormData = ({Product product, String? groupImage});

/// Valores que existen en la BD para los desplegables del formulario.
class _ProductOptions {
  final List<String> categories;
  final Map<String, List<String>> _groups; // categoría -> grupos
  final Map<String, List<String>>
      _subcategories; // 'categoría\u0000grupo' -> subs
  final List<CrateType> boxes;
  final Map<String, CrateType> boxByName;

  const _ProductOptions({
    required this.categories,
    required Map<String, List<String>> groups,
    required Map<String, List<String>> subcategories,
    required this.boxes,
    required this.boxByName,
  })  : _groups = groups,
        _subcategories = subcategories;

  List<String> groupsFor(String category) => _groups[category] ?? const [];
  List<String> subcategoriesFor(String category, String group) =>
      _subcategories['$category\u0000$group'] ?? const [];
  CrateType? boxFor(String type) => boxByName[type];
}

/// Reúne de la BD los valores disponibles para los desplegables. Incluye
/// siempre los valores del producto que se está editando, para no perderlos.
Future<_ProductOptions> _loadOptions(Product? current) async {
  // Las cuatro consultas son independientes: se lanzan a la vez.
  final categoriesF = Db.i.categories();
  final groupsF = Db.i.productGroups();
  final subcategoriesF = Db.i.subcategories();
  final boxesF = Db.i.boxTypes();

  final categories = {...await categoriesF};
  final groups = <String, Set<String>>{};
  for (final g in await groupsF) {
    groups.putIfAbsent(g.category.trim(), () => <String>{}).add(g.name.trim());
  }
  final subcategories = <String, Set<String>>{};
  for (final s in await subcategoriesF) {
    subcategories
        .putIfAbsent(
            '${s.category.trim()}\u0000${s.group.trim()}', () => <String>{})
        .add(s.name.trim());
  }
  final boxes = <String, CrateType>{
    for (final b in await boxesF) b.name: b,
  };

  if (current != null) {
    final category = current.category.trim();
    categories.add(category);
    final group = current.groupName?.trim() ?? '';
    if (group.isNotEmpty) {
      groups.putIfAbsent(category, () => <String>{}).add(group);
    }
    final subcategory = current.subcategory?.trim() ?? '';
    if (group.isNotEmpty && subcategory.isNotEmpty) {
      subcategories
          .putIfAbsent('$category\u0000$group', () => <String>{})
          .add(subcategory);
    }
    boxes.putIfAbsent(current.box.name, () => current.box);
  }

  return _ProductOptions(
    categories: (categories.where((c) => c.isNotEmpty).toList()..sort()),
    groups: {
      for (final e in groups.entries)
        e.key: (e.value.where((g) => g.isNotEmpty).toList()..sort()),
    },
    subcategories: {
      for (final e in subcategories.entries)
        e.key: (e.value.where((s) => s.isNotEmpty).toList()..sort()),
    },
    boxes: boxes.values.toList()..sort((a, b) => a.name.compareTo(b.name)),
    boxByName: boxes,
  );
}

/// Abre el formulario de alta ([product] == null) o edición de un producto.
///
/// Carga las opciones de los desplegables y la imagen del grupo antes de
/// mostrar el diálogo. Devuelve `null` si se cancela.
Future<ProductFormData?> showProductEditor(
  BuildContext context, {
  Product? product,
  String? defaultCategory,
}) async {
  final hasGroup = product?.groupName?.trim().isNotEmpty ?? false;
  final groupImageF = hasGroup
      ? Db.i.productGroupImage(
          category: product!.category,
          name: product.groupName!,
        )
      : Future<String?>.value(null);
  final optionsF = _loadOptions(product);
  final existingGroupImage = await groupImageF;
  final options = await optionsF;
  if (!context.mounted) return null;

  // El formulario gestiona sus propios controllers: se crean y se destruyen
  // dentro del diálogo, no aquí, para no destruirlos mientras sus TextField
  // siguen montados (provocaba la aserción '_dependents.isEmpty').
  return showDialog<ProductFormData>(
    context: context,
    builder: (_) => _ProductDialog(
      product: product,
      options: options,
      defaultCategory: defaultCategory,
      existingGroupImage: existingGroupImage,
    ),
  );
}

/// Formulario de alta/edición. Es dueño de sus [TextEditingController], que
/// se destruyen en [dispose] (cuando el diálogo ya se ha desmontado).
///
/// Categoría, grupo, subcategoría y tipo de caja se eligen entre los valores
/// existentes en la BD. Los botones «+» de grupo y subcategoría permiten crear
/// valores nuevos sin salir del formulario. Los números describen la caja
/// seleccionada, que es compartida por todos los productos de ese tipo.
class _ProductDialog extends StatefulWidget {
  final Product? product;
  final _ProductOptions options;
  final String? defaultCategory;
  final String? existingGroupImage;

  const _ProductDialog({
    required this.product,
    required this.options,
    required this.defaultCategory,
    required this.existingGroupImage,
  });

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  late final TextEditingController name;
  late final TextEditingController image;
  late final TextEditingController groupImage;
  late final TextEditingController units;
  late final TextEditingController size;
  late final TextEditingController height;
  late final TextEditingController width;
  late final TextEditingController format;
  late final TextEditingController trip;
  late final List<TextEditingController> _controllers;

  late String _category;
  String? _group;
  String? _subcategory;
  late String _boxType;
  bool _isBottle = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    name = TextEditingController(text: p?.name ?? '');
    image = TextEditingController(text: p?.image ?? '');
    groupImage = TextEditingController(text: widget.existingGroupImage ?? '');
    units = TextEditingController();
    size = TextEditingController();
    height = TextEditingController();
    width = TextEditingController();
    format = TextEditingController();
    trip = TextEditingController();
    _controllers = [
      name,
      image,
      groupImage,
      units,
      size,
      height,
      width,
      format,
      trip,
    ];

    // Categoría: el producto, la pestaña visible, o la primera disponible.
    final cat = p?.category.trim();
    final fallback = widget.defaultCategory?.trim();
    final cats = widget.options.categories;
    if (cat != null && cats.contains(cat)) {
      _category = cat;
    } else if (fallback != null && cats.contains(fallback)) {
      _category = fallback;
    } else {
      _category = cats.isNotEmpty ? cats.first : '';
    }

    final group = p?.groupName?.trim();
    _group = (group != null &&
            group.isNotEmpty &&
            widget.options.groupsFor(_category).contains(group))
        ? group
        : null;

    final subcategory = p?.subcategory?.trim();
    _subcategory = (_group != null &&
            subcategory != null &&
            subcategory.isNotEmpty &&
            widget.options
                .subcategoriesFor(_category, _group!)
                .contains(subcategory))
        ? subcategory
        : null;

    final boxName = p?.box.name.trim() ?? '';
    final boxes = widget.options.boxes;
    _boxType =
        (boxName.isNotEmpty && widget.options.boxByName.containsKey(boxName))
            ? boxName
            : (boxes.isNotEmpty ? boxes.first.name : '');
    // «Alcohol» siempre se cuenta con la caja de botellas.
    final bottle = _bottleBox;
    if (_isAlcohol && bottle != null) _boxType = bottle.name;
    _fillBox(widget.options.boxFor(_boxType) ?? p?.box);
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  String _n(double v) => formatMeasure(v);
  double? _d(String s) => double.tryParse(s.replaceAll(',', '.'));

  /// Copia en los campos numéricos los atributos del tipo de caja dado.
  void _fillBox(CrateType? b) {
    _isBottle = b?.isBottle ?? false;
    units.text = '${b?.units ?? 24}';
    size.text = _n(b?.size ?? 1);
    height.text = _n(b?.height ?? 1);
    width.text = _n(b?.width ?? 1);
    format.text = '${b?.format ?? 1}';
    trip.text = '${b?.trip ?? 5}';
  }

  /// Tipo de caja de las botellas («Botella»), si existe en el catálogo.
  CrateType? get _bottleBox {
    for (final box in widget.options.boxes) {
      if (box.isBottle) return box;
    }
    return widget.options.boxByName['Botella'];
  }

  /// La categoría «Alcohol» obliga a usar la caja de botellas.
  bool get _isAlcohol => _category.trim().toLowerCase() == 'alcohol';

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _save() {
    final unitsPerBox = int.tryParse(units.text);
    final productSize = _d(size.text);
    final productHeight = _d(height.text);
    final productWidth = _d(width.text);
    final productFormat = int.tryParse(format.text);
    final tripCapacity = int.tryParse(trip.text);
    if (unitsPerBox == null ||
        productSize == null ||
        productHeight == null ||
        productWidth == null ||
        productFormat == null ||
        tripCapacity == null) {
      _showError('Revisa los valores numéricos.');
      return;
    }

    final box = CrateType(
      _boxType.trim().isEmpty ? 'Caja' : _boxType.trim(),
      unitsPerBox,
      productSize,
      productHeight,
      productFormat,
      tripCapacity,
      width: productWidth,
      isBottle: _isBottle,
    );
    final product = Product(
      id: widget.product?.id,
      name: name.text.trim(),
      category: _category.trim().isEmpty ? 'Otros' : _category.trim(),
      groupName: _group,
      subcategory: _subcategory,
      image: image.text.trim().isEmpty ? null : image.text.trim(),
      box: box,
      unitInStock: widget.product?.unitInStock ?? 0,
      unitInTerraceStock: widget.product?.unitInTerraceStock ?? 0,
    );

    final validationError = product.validationError;
    if (validationError != null) {
      _showError(validationError);
      return;
    }

    final groupName = product.groupName?.trim();
    final groupImagePath =
        groupName == null || groupName.isEmpty || groupImage.text.trim().isEmpty
            ? null
            : groupImage.text.trim();

    Navigator.pop(context, (product: product, groupImage: groupImagePath));
  }

  /// Pide un nombre nuevo (grupo o subcategoría) y lo deja seleccionado. El
  /// valor se crea en la BD al guardar el producto, porque `save_product` hace
  /// upsert del grupo y de la subcategoría.
  Future<void> _addName({
    required String title,
    required String label,
    required ValueChanged<String> onSaved,
  }) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: title, label: label),
    );
    final value = name?.trim();
    if (value == null || value.isEmpty || !mounted) return;
    onSaved(value);
  }

  Widget _sectionTitle(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.md),
          ),
          child: Icon(icon, size: 18, color: scheme.onPrimaryContainer),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.3,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoBanner(BuildContext context, String message) {
    final colors = appToneColors(context, AppTone.info);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: colors.foreground),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.foreground,
                    height: 1.35,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _addButton({
    required String tooltip,
    required VoidCallback? onPressed,
  }) =>
      SizedBox(
        width: 48,
        height: 48,
        child: IconButton.filledTonal(
          tooltip: tooltip,
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.add, size: 20),
        ),
      );

  /// Dos campos lado a lado en anchos amplios; apilados en móvil.
  Widget _pair(Widget first, Widget second) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                first,
                const SizedBox(height: AppSpacing.md),
                second,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: first),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: second),
            ],
          );
        },
      );

  /// Rejilla de campos numéricos: tres columnas en escritorio y dos en móvil.
  Widget _fieldGrid(List<Widget> fields) => LayoutBuilder(
        builder: (context, constraints) {
          const gap = AppSpacing.md;
          final columns = constraints.maxWidth >= 460 ? 3 : 2;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final field in fields) SizedBox(width: width, child: field),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    // Se incluye el valor elegido aunque todavía no exista en la BD: al pulsar
    // «+» se puede crear un grupo o una subcategoría nueva y se guarda al
    // aceptar.
    final groups = <String>[...widget.options.groupsFor(_category)];
    if (_group != null && !groups.contains(_group)) groups.add(_group!);
    final subcategories = _group == null
        ? <String>[]
        : <String>[...widget.options.subcategoriesFor(_category, _group!)];
    if (_subcategory != null && !subcategories.contains(_subcategory)) {
      subcategories.add(_subcategory!);
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final editing = widget.product != null;
    final mobile = media.size.width < AppBreakpoints.mobileMax;
    final maxHeight =
        (media.size.height - media.viewInsets.bottom - AppSpacing.xl * 2)
            .clamp(160.0, 900.0)
            .toDouble();

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: mobile ? AppSpacing.md : AppSpacing.xl,
        vertical: AppSpacing.xl,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 600, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                    ),
                    child: Icon(
                      editing ? Icons.edit_outlined : Icons.add_box_outlined,
                      size: 22,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          editing ? 'Editar producto' : 'Nuevo producto',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          editing
                              ? widget.product!.name
                              : 'Añade un producto al catálogo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle(
                      context,
                      icon: Icons.sell_outlined,
                      title: 'Datos del producto',
                      subtitle:
                          'Identificación, clasificación e imágenes del catálogo.',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextField(
                      controller: name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Nombre'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _pair(
                      DropdownButtonFormField<String>(
                        initialValue: _category.isEmpty ? null : _category,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Categoría',
                        ),
                        items: [
                          for (final c in widget.options.categories)
                            DropdownMenuItem<String>(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          final bottle = _bottleBox;
                          setState(() {
                            _category = v;
                            _group = null;
                            _subcategory = null;
                            if (_isAlcohol) {
                              // Categoría Alcohol: caja de botellas fija.
                              if (bottle != null) {
                                _boxType = bottle.name;
                                _fillBox(bottle);
                              }
                            } else if (_isBottle) {
                              // Al salir de Alcohol no se queda con la caja de
                              // botella.
                              final other = widget.options.boxes.where(
                                (box) => !box.isBottle,
                              );
                              if (other.isNotEmpty) {
                                _boxType = other.first.name;
                                _fillBox(other.first);
                              }
                            }
                          });
                        },
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _group,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Grupo de variantes',
                              ),
                              items: [
                                for (final g in groups)
                                  DropdownMenuItem<String>(
                                    value: g,
                                    child: Text(
                                      g,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: groups.isEmpty
                                  ? null
                                  : (v) => setState(() {
                                        _group = v;
                                        _subcategory = null;
                                      }),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          _addButton(
                            tooltip: 'Añadir un grupo',
                            onPressed: () => _addName(
                              title: 'Nuevo grupo de variantes',
                              label: 'Nombre del grupo',
                              onSaved: (name) => setState(() {
                                _group = name;
                                _subcategory = null;
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _subcategory,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Subcategoría (opcional)',
                            ),
                            items: [
                              for (final s in subcategories)
                                DropdownMenuItem<String>(
                                  value: s,
                                  child: Text(
                                    s,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _group == null || subcategories.isEmpty
                                ? null
                                : (v) => setState(() => _subcategory = v),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        _addButton(
                          tooltip: 'Añadir una subcategoría',
                          onPressed: _group == null
                              ? null
                              : () => _addName(
                                    title: 'Nueva subcategoría',
                                    label: 'Nombre de la subcategoría',
                                    onSaved: (name) =>
                                        setState(() => _subcategory = name),
                                  ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _pair(
                      TextField(
                        controller: image,
                        decoration: const InputDecoration(
                          labelText: 'Imagen del producto',
                          hintText: 'Ruta o URI (opcional)',
                        ),
                      ),
                      TextField(
                        controller: groupImage,
                        decoration: const InputDecoration(
                          labelText: 'Imagen del grupo',
                          hintText: 'Ruta o URI (opcional)',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Divider(height: 1, color: scheme.outlineVariant),
                    const SizedBox(height: AppSpacing.xl),
                    _sectionTitle(
                      context,
                      icon: Icons.inventory_2_outlined,
                      title: 'Caja y medidas',
                      subtitle: _isBottle
                          ? 'Se cuenta por botellas; no entra en el montaje ni en la previsión.'
                          : 'Los datos de la caja se comparten entre todos los productos de ese tipo.',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    DropdownButtonFormField<String>(
                      initialValue: _boxType.isEmpty ? null : _boxType,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Tipo de caja',
                        helperText: _isAlcohol
                            ? 'Fijo para la categoría Alcohol'
                            : 'Cerveza, Cola, Botella…',
                      ),
                      items: [
                        for (final b in widget.options.boxes)
                          DropdownMenuItem<String>(
                            value: b.name,
                            child:
                                Text(b.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _isAlcohol
                          ? null
                          : (v) {
                              if (v == null) return;
                              setState(() {
                                _boxType = v;
                                _fillBox(widget.options.boxFor(v));
                              });
                            },
                    ),
                    if (_isBottle) ...[
                      const SizedBox(height: AppSpacing.md),
                      _infoBanner(
                        context,
                        'Categoría «Alcohol»: el grupo es el tipo (Ron, Whisky…) '
                        'y la subcategoría, la marca (Barceló, Brugal…).',
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    _fieldGrid([
                      TextField(
                        controller: units,
                        enabled: !_isBottle,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Unidades por caja',
                        ),
                      ),
                      TextField(
                        controller: size,
                        enabled: !_isBottle,
                        keyboardType: _decimal,
                        decoration: const InputDecoration(labelText: 'Tamaño'),
                      ),
                      TextField(
                        controller: height,
                        enabled: !_isBottle,
                        keyboardType: _decimal,
                        decoration: const InputDecoration(labelText: 'Altura'),
                      ),
                      TextField(
                        controller: width,
                        enabled: !_isBottle,
                        keyboardType: _decimal,
                        decoration: const InputDecoration(labelText: 'Ancho'),
                      ),
                      TextField(
                        controller: format,
                        enabled: !_isBottle,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Formato',
                        ),
                      ),
                      TextField(
                        controller: trip,
                        enabled: !_isBottle,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Cajas por viaje',
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                border: Border(
                  top: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Guardar'),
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

/// Diálogo de una línea para crear un grupo o una subcategoría nueva sin salir
/// del formulario de producto.
class _NameDialog extends StatefulWidget {
  final String title;
  final String label;

  const _NameDialog({required this.title, required this.label});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: widget.label),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Añadir')),
        ],
      );
}
