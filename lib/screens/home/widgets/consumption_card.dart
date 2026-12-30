import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app_design.dart';
import '../../../data/consumption_stats.dart';
import '../../../db.dart';
import '../../../models.dart';
import '../../../schedule.dart';
import '../../../widgets/app_ui.dart';
import 'consumption_chart.dart';
import 'consumption_product_dialog.dart';

/// Catálogo e histórico que necesita la tarjeta.
typedef ConsumptionData = ({
  List<Product> products,
  Map<String, Map<int, int>> history,
});

/// Métricas de consumo por producto (solo administrador).
///
/// Se carga aparte del resto del panel para que un fallo del histórico no
/// rompa el Inicio. Vuelve a leer cuando cambia [refreshToken], es decir, cada
/// vez que el panel recibe datos nuevos; la caché de `Db` evita repetir la
/// consulta si el consumo no ha cambiado.
class ConsumptionCard extends StatefulWidget {
  final Object? refreshToken;

  /// Fecha de referencia; por defecto, hoy. Se inyecta en las pruebas.
  final DateTime? now;

  /// Carga alternativa para las pruebas.
  final Future<ConsumptionData> Function(DateTime since)? load;

  /// Lleva a la pestaña Lista cuando el periodo no tiene datos.
  final VoidCallback? onOpenList;

  const ConsumptionCard({
    super.key,
    this.refreshToken,
    this.now,
    this.load,
    this.onOpenList,
  });

  @override
  State<ConsumptionCard> createState() => _ConsumptionCardState();
}

class _ConsumptionCardState extends State<ConsumptionCard> {
  static const _defaultProducts = 3;
  static const _compactLabel = EdgeInsets.symmetric(horizontal: 2);

  /// Anchos de la tarjeta a partir de los que las métricas van en rejilla y en
  /// un panel lateral.
  static const _gridMetricsWidth = 540.0;
  static const _sideMetricsWidth = 820.0;

  ConsumptionPreset? _preset = ConsumptionPreset.quarter;
  late ConsumptionRange _range =
      ConsumptionRange.preset(ConsumptionPreset.quarter, _now);

  List<Product> _products = const [];
  ConsumptionStats? _stats;
  Object? _error;
  bool _loading = true;
  bool _asTable = false;
  int _request = 0;

  /// Producto -> posición de color. Es `null` hasta la primera carga, que
  /// propone los más consumidos. La posición no cambia al quitar otros.
  Map<int, int>? _slots;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ConsumptionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.refreshToken, widget.refreshToken)) {
      final preset = _preset;
      if (preset != null) _range = ConsumptionRange.preset(preset, _now);
      _load();
    }
  }

  static Future<ConsumptionData> _loadFromDb(DateTime since) async {
    try {
      final (products, history) = await (
        Db.i.products(),
        Db.i.nights(since: Schedule.fmt(since)),
      ).wait;
      return (products: products, history: history);
    } on ParallelWaitError<Object?, (AsyncError?, AsyncError?)> catch (error) {
      // Se relanza la causa real para no mostrar el envoltorio en la tarjeta.
      throw error.errors.$1?.error ?? error.errors.$2?.error ?? error;
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    final range = _range;
    _loading = true;
    try {
      final data = await (widget.load ?? _loadFromDb)(range.start);
      // Solo cuenta la última petición: otra más lenta podría llegar después.
      if (!mounted || request != _request) return;
      final stats = ConsumptionStats.build(data.history, range);
      final ids = {
        for (final product in data.products)
          if (product.id != null) product.id!,
      };
      setState(() {
        _products = data.products;
        _stats = stats;
        _error = null;
        _loading = false;
        if (_slots == null && stats.nights > 0) {
          _setSelection(stats.top(ids, _defaultProducts));
        } else {
          _slots?.removeWhere((id, _) => !ids.contains(id));
        }
      });
    } catch (error) {
      debugPrint('No se pudo cargar el consumo de Inicio: $error');
      if (!mounted || request != _request) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _changeRange(ConsumptionRange range, ConsumptionPreset? preset) {
    setState(() {
      _range = range;
      _preset = preset;
      _loading = true;
    });
    _load();
  }

  /// Conserva el color de los que siguen y da a los nuevos los huecos libres.
  void _setSelection(List<int> ids) {
    final slots = {
      for (final entry in (_slots ?? const <int, int>{}).entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
    for (final id in ids) {
      if (slots.containsKey(id)) continue;
      var slot = 0;
      while (slots.containsValue(slot)) {
        slot++;
      }
      slots[id] = slot;
    }
    _slots = slots;
  }

  Future<void> _pickProducts() async {
    final ids = await showConsumptionProductDialog(
      context,
      products: _products,
      selected: [...?_slots?.keys],
    );
    if (ids == null || !mounted) return;
    setState(() => _setSelection(ids));
  }

  Future<void> _pickRange() async {
    final today = Schedule.day(_now);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: Schedule.retentionLimit(today),
      lastDate: today,
      initialDateRange: DateTimeRange(start: _range.start, end: _range.end),
    );
    if (picked == null || !mounted) return;
    _changeRange(ConsumptionRange(picked.start, picked.end), null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) =>
            _card(roomy: constraints.maxWidth >= _gridMetricsWidth),
      );

  /// Con espacio ([roomy]) el selector de productos va en la cabecera y no
  /// ocupa una fila propia.
  Widget _card({required bool roomy}) {
    final stats = _stats;
    return AppSectionCard(
      icon: Icons.show_chart,
      title: 'Consumo por producto',
      trailing: stats == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (roomy) ...[
                  _productsButton(),
                  const SizedBox(width: AppSpacing.sm),
                ],
                IconButton(
                  tooltip: _asTable ? 'Ver gráfica' : 'Ver tabla',
                  onPressed: () => setState(() => _asTable = !_asTable),
                  icon: Icon(
                    _asTable ? Icons.show_chart : Icons.table_rows_outlined,
                  ),
                ),
              ],
            ),
      children: [
        _filters(withProducts: !roomy),
        const SizedBox(height: AppSpacing.md),
        if (_error != null)
          AlertBanner(
            tone: AppTone.danger,
            message: 'No se pudo cargar el consumo. '
                '${describeDbError(_error!)}',
            action: TextButton(
              onPressed: () {
                setState(() {
                  _error = null;
                  _loading = true;
                });
                _load();
              },
              child: const Text('Reintentar'),
            ),
          )
        else if (stats == null)
          const SizedBox(
            height: 220,
            child: Center(child: CircularProgressIndicator()),
          )
        else
          Opacity(opacity: _loading ? 0.5 : 1, child: _content(stats)),
      ],
    );
  }

  Widget _productsButton() => OutlinedButton.icon(
        onPressed: _products.isEmpty ? null : _pickProducts,
        icon: const Icon(Icons.tune, size: 18),
        label: const Text('Elegir productos'),
      );

  /// En el carril ([compact]) los filtros van más juntos para que asome el
  /// siguiente.
  List<Widget> _rangeChips({bool compact = false}) => [
        for (final preset in ConsumptionPreset.values)
          ChoiceChip(
            showCheckmark: !compact,
            labelPadding: compact ? _compactLabel : null,
            label: Text(preset.label),
            selected: _preset == preset,
            onSelected: (_) =>
                _changeRange(ConsumptionRange.preset(preset, _now), preset),
          ),
        ChoiceChip(
          showCheckmark: !compact,
          labelPadding: compact ? _compactLabel : null,
          label: const Text('Personalizado'),
          selected: _preset == null,
          onSelected: (_) => _pickRange(),
        ),
      ];

  Widget _filters({required bool withProducts}) {
    if (withProducts && !context.legacyUi) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ChipRail(children: _rangeChips(compact: true)),
          const SizedBox(height: AppSpacing.xs),
          _productsButton(),
        ],
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ..._rangeChips(),
        if (withProducts) _productsButton(),
      ],
    );
  }

  Widget _content(ConsumptionStats stats) {
    final range = stats.range;
    final date = DateFormat('d MMM yyyy', 'es');
    final byId = {for (final product in _products) product.id: product};
    final selected = [
      for (final entry in (_slots ?? const <int, int>{}).entries)
        (id: entry.key, slot: entry.value, name: byId[entry.key]?.name ?? ''),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MutedText(
          'Unidades ${range.bucket.label} · ${date.format(range.start)} – '
          '${date.format(range.end)} · ${stats.nights} '
          '${stats.nights == 1 ? 'noche registrada' : 'noches registradas'}',
        ),
        const SizedBox(height: AppSpacing.md),
        if (stats.nights == 0)
          _Message(
            'No hay listas guardadas en este periodo.',
            action: widget.onOpenList == null || context.legacyUi
                ? null
                : OutlinedButton.icon(
                    onPressed: widget.onOpenList,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Ir a Lista'),
                  ),
          )
        else if (selected.isEmpty)
          const _Message('Elige uno o varios productos para ver su consumo.')
        else
          LayoutBuilder(
            builder: (context, constraints) =>
                _results(stats, selected, constraints.maxWidth),
          ),
      ],
    );
  }

  /// Gráfica y métricas según el ancho de la tarjeta: apiladas en estrecho,
  /// métricas en rejilla debajo en medio y en un panel lateral en ancho.
  Widget _results(
    ConsumptionStats stats,
    List<({int id, int slot, String name})> selected,
    double width,
  ) {
    final compact = width < _gridMetricsWidth;
    final side = width >= _sideMetricsWidth;
    final legacy = context.legacyUi;
    final height = legacy
        ? (compact ? 220.0 : (side ? 380.0 : 300.0))
        : (compact ? 200.0 : 260.0);
    final series = [
      for (final item in selected)
        ConsumptionSeries(
          slot: item.slot,
          name: item.name,
          values: stats.valuesOf(item.id),
        ),
    ];
    final plot = _asTable
        ? _ValuesTable(stats: stats, series: series, maxHeight: height)
        : ConsumptionChart(
            buckets: stats.buckets,
            bucket: stats.range.bucket,
            series: series,
            height: height,
          );
    final metrics = [
      for (final item in selected)
        _ProductMetrics(
          slot: item.slot,
          name: item.name,
          summary: stats.summaryOf(item.id),
          stacked: !compact,
          onRemove:
              legacy ? () => setState(() => _slots!.remove(item.id)) : null,
        ),
    ];
    final metricsColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < metrics.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          metrics[i],
        ],
      ],
    );

    if (side) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: plot),
          const SizedBox(width: AppSpacing.xl),
          SizedBox(width: 250, child: metricsColumn),
        ],
      );
    }
    const columns = 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        plot,
        const SizedBox(height: AppSpacing.md),
        if (compact)
          metricsColumn
        else
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              for (final metric in metrics)
                SizedBox(
                  width: ((width - AppSpacing.md * (columns - 1)) / columns)
                      .floorToDouble(),
                  child: metric,
                ),
            ],
          ),
      ],
    );
  }
}

/// Fila de filtros que se desplaza en horizontal, también con el ratón. El
/// borde se desvanece mientras queden filtros por ver.
class _ChipRail extends StatefulWidget {
  final List<Widget> children;

  const _ChipRail({required this.children});

  @override
  State<_ChipRail> createState() => _ChipRailState();
}

class _ChipRailState extends State<_ChipRail> {
  static const _fade = 36.0;

  bool _more = false;

  bool _update(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 1;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: [Colors.black, _more ? Colors.transparent : Colors.black],
          stops: [
            bounds.width <= _fade ? 0 : 1 - _fade / bounds.width,
            1,
          ],
        ).createShader(bounds),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: PointerDeviceKind.values.toSet(),
            scrollbars: false,
          ),
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notice) => _update(notice.metrics),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (notice) => _update(notice.metrics),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < widget.children.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      widget.children[i],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _Message extends StatelessWidget {
  final String text;

  final Widget? action;

  const _Message(this.text, {this.action});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MutedText(text, textAlign: TextAlign.center),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.md),
                action!,
              ],
            ],
          ),
        ),
      );
}

/// Leyenda y métricas de un producto. En [stacked] el total va bajo el nombre,
/// para que quepa en columnas estrechas.
class _ProductMetrics extends StatelessWidget {
  final int slot;
  final String name;
  final ConsumptionSummary summary;
  final bool stacked;

  /// Botón para quitar el producto; solo en modo legacy.
  final VoidCallback? onRemove;

  const _ProductMetrics({
    required this.slot,
    required this.name,
    required this.summary,
    required this.stacked,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = NumberFormat.decimalPattern('es');
    final average = NumberFormat('#,##0.#', 'es').format(summary.perNight);
    final best = number.format(summary.bestNight);
    final title = Text(
      name,
      maxLines: stacked ? 1 : null,
      overflow: stacked ? TextOverflow.ellipsis : null,
      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    final total = Text(
      '${number.format(summary.total)} uds',
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
    );

    return Row(
      crossAxisAlignment:
          stacked ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(top: stacked ? 5 : 0),
          child: ConsumptionMarker(slot: slot),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              if (stacked) total,
              if (stacked || theme.legacyUi)
                MutedText(
                  stacked
                      ? 'Media $average/noche\nMáximo $best'
                      : 'Media $average/noche · Máximo $best en una noche',
                )
              else
                // Cada dato salta de línea entero, sin palabras sueltas.
                Wrap(
                  spacing: AppSpacing.md,
                  children: [
                    MutedText('Media $average/noche'),
                    MutedText('Máximo $best/noche'),
                  ],
                ),
            ],
          ),
        ),
        if (!stacked) ...[const SizedBox(width: AppSpacing.sm), total],
        if (onRemove != null)
          IconButton(
            tooltip: 'Quitar $name',
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18),
          ),
      ],
    );
  }
}

/// Los mismos valores de la gráfica, en tabla y del más reciente al más
/// antiguo.
class _ValuesTable extends StatelessWidget {
  final ConsumptionStats stats;
  final List<ConsumptionSeries> series;
  final double maxHeight;

  const _ValuesTable({
    required this.stats,
    required this.series,
    required this.maxHeight,
  });

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                const DataColumn(label: Text('Fecha')),
                for (final item in series)
                  DataColumn(label: Text(item.name), numeric: true),
              ],
              rows: [
                for (var i = stats.buckets.length - 1; i >= 0; i--)
                  DataRow(
                    cells: [
                      DataCell(Text(consumptionBucketLabel(
                        stats.buckets[i],
                        stats.range.bucket,
                      ))),
                      for (final item in series)
                        DataCell(Text('${item.values[i]}')),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
}
