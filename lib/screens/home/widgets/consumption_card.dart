import 'dart:async';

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

  const ConsumptionCard({super.key, this.refreshToken, this.now, this.load});

  @override
  State<ConsumptionCard> createState() => _ConsumptionCardState();
}

class _ConsumptionCardState extends State<ConsumptionCard> {
  static const _defaultProducts = 3;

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
  Widget build(BuildContext context) {
    final stats = _stats;
    return AppSectionCard(
      icon: Icons.show_chart,
      title: 'Consumo por producto',
      trailing: stats == null
          ? null
          : IconButton(
              tooltip: _asTable ? 'Ver gráfica' : 'Ver tabla',
              onPressed: () => setState(() => _asTable = !_asTable),
              icon: Icon(
                _asTable ? Icons.show_chart : Icons.table_rows_outlined,
              ),
            ),
      children: [
        _filters(),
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

  Widget _filters() => Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final preset in ConsumptionPreset.values)
            ChoiceChip(
              label: Text(preset.label),
              selected: _preset == preset,
              onSelected: (_) =>
                  _changeRange(ConsumptionRange.preset(preset, _now), preset),
            ),
          ChoiceChip(
            label: const Text('Personalizado'),
            selected: _preset == null,
            onSelected: (_) => _pickRange(),
          ),
          OutlinedButton.icon(
            onPressed: _products.isEmpty ? null : _pickProducts,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('Elegir productos'),
          ),
        ],
      );

  Widget _content(ConsumptionStats stats) {
    final range = stats.range;
    final date = DateFormat('d MMM yyyy', 'es');
    final byId = {for (final product in _products) product.id: product};
    final selected = [
      for (final entry in (_slots ?? const <int, int>{}).entries)
        (id: entry.key, slot: entry.value, name: byId[entry.key]?.name ?? ''),
    ];
    final series = [
      for (final item in selected)
        ConsumptionSeries(
          slot: item.slot,
          name: item.name,
          values: stats.valuesOf(item.id),
        ),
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
          const _Message('No hay listas guardadas en este periodo.')
        else if (selected.isEmpty)
          const _Message('Elige uno o varios productos para ver su consumo.')
        else if (_asTable)
          _ValuesTable(stats: stats, series: series)
        else
          ConsumptionChart(
            buckets: stats.buckets,
            bucket: range.bucket,
            series: series,
          ),
        for (final item in selected) ...[
          const SizedBox(height: AppSpacing.sm),
          _SummaryRow(
            slot: item.slot,
            name: item.name,
            summary: stats.summaryOf(item.id),
            onRemove: () => setState(() => _slots!.remove(item.id)),
          ),
        ],
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        child: Center(child: MutedText(text, textAlign: TextAlign.center)),
      );
}

/// Leyenda y métricas de un producto.
class _SummaryRow extends StatelessWidget {
  final int slot;
  final String name;
  final ConsumptionSummary summary;
  final VoidCallback onRemove;

  const _SummaryRow({
    required this.slot,
    required this.name,
    required this.summary,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = NumberFormat.decimalPattern('es');
    final average = NumberFormat('#,##0.#', 'es').format(summary.perNight);
    return Row(
      children: [
        ConsumptionMarker(slot: slot),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              MutedText(
                'Media $average/noche · '
                'Máximo ${number.format(summary.bestNight)} en una noche',
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          '${number.format(summary.total)} uds',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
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

  const _ValuesTable({required this.stats, required this.series});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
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
