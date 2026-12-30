import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../app_design.dart';
import '../../db.dart';
import '../../formats.dart';
import '../../models.dart';
import '../../prediction.dart';
import '../../schedule.dart';
import '../../shifts.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/month_calendar.dart';
import '../plan.dart';

class _CalData {
  /// fecha -> planta -> (producto -> botellines)
  final Map<String, Map<Floor, Map<int, int>>> nights;
  final Map<String, SpecialDay> special;
  final Map<int, Product> products;
  _CalData(this.nights, this.special, this.products);
}

/// Calendario mensual: días trabajados (con lista guardada) resaltados.
/// Al tocar un día se ven sus detalles.
class CalendarioScreen extends StatefulWidget {
  /// Cuando se muestra dentro de [AdminScreen] no crea su propio Scaffold ni
  /// AppBar; el botón «Hoy» pasa a la cabecera del contenido.
  final bool embedded;

  /// Día que se muestra al abrir; por defecto, hoy.
  final DateTime? initialDay;

  const CalendarioScreen({super.key, this.embedded = false, this.initialDay});

  @override
  State<CalendarioScreen> createState() => _CalendarioScreenState();
}

class _CalendarioScreenState extends State<CalendarioScreen> {
  late DateTime _selected = Schedule.day(widget.initialDay ?? DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  Floor _floor = Floor.main;
  late Future<_CalData> _future = _load();
  late final VoidCallback _stopWatching;

  Future<_CalData> _load() async {
    // Las tres consultas son independientes: se lanzan a la vez.
    final nightsF = Db.i.nightsByFloor();
    final specialF = Db.i.specialDays();
    // Incluye los productos borrados para poder mostrar su histórico.
    final productsF = Db.i.products(includeDeleted: true);
    return _CalData(
      await nightsF,
      await specialF,
      {for (final p in await productsF) p.id!: p},
    );
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  @override
  void initState() {
    super.initState();
    _stopWatching = Db.i.watchTables(
      {'special_day', ...Db.nightTables, ...Db.productTables},
      _reload,
    );
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _selected = Schedule.day(now);
    });
  }

  Future<void> _editSpecial(DateTime date, SpecialDay? current) async {
    var open = current?.open ?? !Schedule.openWeekdays.contains(date.weekday);
    final note = TextEditingController(text: current?.note ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(
              capitalize(DateFormat('EEEE d MMMM yyyy', 'es').format(date))),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(
              title: Text(open ? 'Abierto' : 'Cerrado'),
              value: open,
              onChanged: (v) => setD(() => open = v),
            ),
            TextField(
                controller: note,
                decoration: const InputDecoration(
                    labelText: 'Motivo (Navidad, puente…)')),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await Db.i.setSpecialDay(
            SpecialDay(Schedule.fmt(date), open: open, note: note.text.trim()));
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No se pudo guardar la excepción: '
              '${describeDbError(error)}'),
        ));
      }
    }
  }

  Future<void> _deleteSpecial(String date) async {
    try {
      await Db.i.deleteSpecialDay(date);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('No se pudo quitar la excepción: '
            '${describeDbError(error)}'),
      ));
    }
  }

  // ---------- Cuadrícula del mes ----------

  CalendarDayStyle _dayStyle(_CalData d, DateTime day) {
    final cs = Theme.of(context).colorScheme;
    final key = Schedule.fmt(day);
    final sp = d.special[key];
    if (d.nights.containsKey(key)) {
      return CalendarDayStyle(fill: cs.primary, textColor: cs.onPrimary);
    }
    if (sp != null && !sp.open) {
      return CalendarDayStyle(
        fill: context.closedDayColors.fill,
        textColor: context.closedDayColors.text,
      );
    }
    if (Schedule.isOpen(day, d.special)) {
      return CalendarDayStyle(
        border: Border.all(color: cs.primary, width: 1.5),
      );
    }
    return const CalendarDayStyle();
  }

  Widget? _dayFooter(_CalData d, DateTime day) {
    if (!d.special.containsKey(Schedule.fmt(day))) return null;
    return Icon(
      Icons.circle,
      size: context.isWideLayout ? 7 : 6,
      color: Theme.of(context).colorScheme.tertiary,
    );
  }

  Widget _legend() {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final wideStyle = context.isWideLayout;
    Widget item(Widget mark, String text) => Padding(
          padding: EdgeInsets.only(right: wideStyle ? 16 : 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            mark,
            const SizedBox(width: 4),
            Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: wideStyle ? FontWeight.w500 : null,
              ),
            ),
          ]),
        );
    Widget dot(Color? fill, {Color? border}) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border:
                border == null ? null : Border.all(color: border, width: 1.5)));
    return Wrap(runSpacing: wideStyle ? 6 : 4, children: [
      item(dot(cs.primary), 'Con lista'),
      item(dot(null, border: cs.primary), 'Abre'),
      item(dot(context.closedDayColors.fill), 'Cerrado (excepción)'),
      item(Icon(Icons.circle, size: 8, color: cs.tertiary), 'Excepción'),
    ]);
  }

  // ---------- Detalle del día ----------

  /// Selector para consultar la lista de cada planta en el día elegido.
  Widget _floorSelector(Iterable<Floor> withLists) => SizedBox(
        width: 200,
        child: DropdownButtonFormField<Floor>(
          initialValue: _floor,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Planta de la lista',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: [
            for (final floor in Floor.including([_floor, ...withLists]))
              DropdownMenuItem(value: floor, child: Text(floor.label)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _floor = value);
          },
        ),
      );

  Widget _details(_CalData d) {
    final theme = Theme.of(context);
    final wideStyle = context.isWideLayout;
    final key = Schedule.fmt(_selected);
    final byFloor = d.nights[key];
    final qty = byFloor?[_floor];
    final hasAnyList = byFloor != null && byFloor.isNotEmpty;
    final sp = d.special[key];
    final open = Schedule.isOpen(_selected, d.special);

    final byCat = <String, List<MapEntry<Product, int>>>{};
    var total = 0;
    if (qty != null) {
      final entries = <MapEntry<Product, int>>[];
      for (final e in qty.entries) {
        final p = d.products[e.key];
        if (p != null && e.value > 0) entries.add(MapEntry(p, e.value));
      }
      entries.sort((a, b) {
        final c = a.key.category.compareTo(b.key.category);
        return c != 0 ? c : a.key.name.compareTo(b.key.name);
      });
      for (final e in entries) {
        total += e.value;
        byCat.putIfAbsent(e.key.category, () => []).add(e);
      }
    }

    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: EdgeInsets.all(wideStyle ? 20 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              capitalize(
                  DateFormat('EEEE d MMMM yyyy', 'es').format(_selected)),
              style: wideStyle
                  ? theme.textTheme.titleLarge
                  : theme.textTheme.titleMedium),
          SizedBox(height: wideStyle ? 12 : 8),
          _floorSelector(byFloor?.keys ?? const []),
          SizedBox(height: wideStyle ? 12 : 8),
          Wrap(spacing: 8, children: [
            Chip(
                avatar: Icon(
                    hasAnyList
                        ? Icons.check_circle
                        : (open ? Icons.lock_open : Icons.lock_outline),
                    size: 18),
                label: Text(hasAnyList
                    ? 'Noche trabajada'
                    : (open ? 'Abre' : 'Cerrado'))),
            if (sp != null)
              Chip(
                  label: Text(sp.note.isEmpty
                      ? (sp.open ? 'Apertura extra' : 'Cierre extra')
                      : sp.note)),
          ]),
          const SizedBox(height: 8),
          if (!hasAnyList)
            Text(
                open
                    ? 'Sin lista guardada para este día.'
                    : 'El bar no abre este día.',
                style: theme.textTheme.bodyMedium)
          else if (qty == null)
            Text('Sin lista guardada para ${_floor.label.toLowerCase()}.',
                style: theme.textTheme.bodyMedium)
          else if (byCat.isEmpty)
            const Text('Noche trabajada sin consumo registrado.')
          else ...[
            if (wideStyle)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: Row(children: [
                  Icon(
                    Icons.local_bar_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      '$total botellines gastados',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ]),
              )
            else
              Text('$total botellines gastados',
                  style: theme.textTheme.titleSmall),
            for (final e in byCat.entries) ...[
              Padding(
                padding: EdgeInsets.only(
                  top: wideStyle ? 16 : 12,
                  bottom: wideStyle ? 6 : 4,
                ),
                child: Text(e.key,
                    style: theme.textTheme.labelLarge
                        ?.copyWith(color: theme.colorScheme.primary)),
              ),
              for (final it in e.value)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: wideStyle ? 4 : 2),
                  child: Row(children: [
                    Expanded(child: Text(it.key.name)),
                    Text('${it.value}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ]),
                ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Ver montaje de cajas'),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => PlanScreen(
                          qty: qty,
                          title: 'Montar cajas',
                          date: key,
                          floor: _floor))),
            ),
          ],
          Divider(height: wideStyle ? 32 : 24),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_calendar),
              label: Text(sp == null ? 'Marcar excepción' : 'Editar excepción'),
              onPressed: () => _editSpecial(_selected, sp),
            ),
            if (sp != null)
              TextButton(
                  onPressed: () => _deleteSpecial(key),
                  child: const Text('Quitar excepción')),
          ]),
        ]),
      ),
    );
  }

  /// La previsión solo aporta valor en días abiertos que aún no tienen lista
  /// guardada y que no han pasado: en un día pasado ya manda el consumo real.
  bool _showForecast(_CalData d) {
    final key = Schedule.fmt(_selected);
    final today = Schedule.day(DateTime.now());
    return (d.nights[key]?[_floor] == null) &&
        !_selected.isBefore(today) &&
        Schedule.isOpen(_selected, d.special);
  }

  Widget _body(BuildContext context) => FutureBuilder<_CalData>(
        future: _future,
        builder: (_, s) {
          if (s.hasError) {
            return AppErrorState(
              title: 'No se pudo cargar el calendario.',
              error: s.error!,
              onRetry: _reload,
            );
          }
          if (!s.hasData) {
            return const AppLoadingState(label: 'Cargando calendario…');
          }
          final d = s.data!;
          final calendar = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MonthCalendar(
                month: _month,
                selected: _selected,
                onSelect: (day) => setState(() => _selected = day),
                onMonthChanged: (month) => setState(() => _month = month),
                styleFor: (day) => _dayStyle(d, day),
                footerFor: (day) => _dayFooter(d, day),
                cellHeight: context.isWideLayout ? 62 : 44,
                dayDiameter: context.isWideLayout ? 42 : 38,
                headerTrailing: widget.embedded
                    ? IconButton(
                        tooltip: 'Hoy',
                        icon: const Icon(Icons.today),
                        onPressed: _goToday,
                      )
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              _legend(),
            ],
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _details(d),
              if (_showForecast(d))
                _ForecastCard(
                  day: _selected,
                  floor: _floor,
                  revision: Db.i.version.value,
                ),
            ],
          );

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.operationalMaxWidth,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Dos columnas solo en tablet y escritorio: el calendario a la
                  // izquierda y el detalle del día elegido a la derecha.
                  // En móvil se mantiene una única columna apilada.
                  final wide = constraints.maxWidth >= AppBreakpoints.tabletMin;
                  final wideLayout = context.isWideLayout;

                  if (!wide) {
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.xl,
                      ),
                      children: [
                        calendar,
                        details,
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    );
                  }

                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      wideLayout ? AppSpacing.xl : AppSpacing.lg,
                      wideLayout ? AppSpacing.lg : AppSpacing.md,
                      wideLayout ? AppSpacing.xl : AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: wideLayout ? 1 : 3,
                          child: SingleChildScrollView(
                            child: wideLayout
                                ? CalendarPanel(child: calendar)
                                : calendar,
                          ),
                        ),
                        SizedBox(
                          width: wideLayout ? AppSpacing.xl : AppSpacing.lg,
                        ),
                        if (wideLayout)
                          SizedBox(
                            width: 520,
                            child: SingleChildScrollView(child: details),
                          )
                        else
                          Expanded(
                            flex: 2,
                            child: SingleChildScrollView(child: details),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final body = _body(context);
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const AppLogo(),
        actions: [
          TextButton(onPressed: _goToday, child: const Text('Hoy')),
        ],
      ),
      body: body,
    );
  }
}

/// Previsión del día seleccionado, integrada en el detalle del calendario.
///
/// Solo se monta en días abiertos sin lista guardada. Se recalcula al cambiar
/// de día o cuando cambia el histórico ([revision] es [Db.i.version]).
class _ForecastCard extends StatefulWidget {
  final DateTime day;
  final Floor floor;
  final int revision;

  const _ForecastCard({
    required this.day,
    required this.floor,
    required this.revision,
  });

  @override
  State<_ForecastCard> createState() => _ForecastCardState();
}

class _ForecastCardState extends State<_ForecastCard> {
  late Future<ForecastResult> _future = _load();

  Future<ForecastResult> _load() =>
      Predictor.forecast(widget.day, floor: widget.floor);

  @override
  void didUpdateWidget(covariant _ForecastCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Schedule.fmt(widget.day) != Schedule.fmt(oldWidget.day) ||
        widget.floor != oldWidget.floor ||
        widget.revision != oldWidget.revision) {
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wideStyle = context.isWideLayout;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: EdgeInsets.all(wideStyle ? 20 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (wideStyle)
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Icon(
                    Icons.insights,
                    size: 18,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                )
              else
                Icon(
                  Icons.insights,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
              SizedBox(width: wideStyle ? AppSpacing.sm : 6),
              Expanded(
                child: Text(
                  'Previsión para este día · ${widget.floor.label}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: wideStyle ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            FutureBuilder<ForecastResult>(
              future: _future,
              builder: (_, s) {
                if (s.hasError) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No se pudo calcular la previsión: ${s.error}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _future = _load();
                        }),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    ],
                  );
                }
                if (!s.hasData) {
                  return const Row(children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('Calculando previsión…'),
                  ]);
                }
                final r = s.data!;
                if (r.items.isEmpty) {
                  return Text(
                    r.recentNights == 0
                        ? 'Sin histórico suficiente para calcular la previsión.'
                        : 'Sin productos con consumo registrado para una noche '
                            'comparable.',
                    style: theme.textTheme.bodyMedium,
                  );
                }
                final totalBoxes =
                    r.items.fold<int>(0, (total, f) => total + f.boxes);
                final totalUnits =
                    r.items.fold<int>(0, (total, f) => total + f.units);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$totalBoxes cajas · $totalUnits botellines',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${r.recentNights} noches recientes como base. '
                      '${r.seasonalYears == 0 ? "Sin histórico de años anteriores: todavía no se ajusta por temporada." : "Ajustado por temporada con ${r.seasonalYears} año(s) previo(s)."}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    for (final f in r.items)
                      Padding(
                        padding:
                            EdgeInsets.symmetric(vertical: wideStyle ? 4 : 2),
                        child: Row(children: [
                          Expanded(child: Text(f.product.name)),
                          Text(
                            '${f.units} uds',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatCount(f.boxes, 'caja', 'cajas'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ]),
                      ),
                    const SizedBox(height: 8),
                    Builder(builder: (_) {
                      final button = OutlinedButton.icon(
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: const Text('Montar cajas según previsión'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PlanScreen(
                              qty: {
                                for (final f in r.items) f.product.id!: f.units,
                              },
                              title: 'Previsión '
                                  '${DateFormat('d MMM', 'es').format(widget.day)}'
                                  ' · ${widget.floor.label}',
                            ),
                          ),
                        ),
                      );
                      return wideStyle
                          ? SizedBox(width: double.infinity, child: button)
                          : button;
                    }),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
