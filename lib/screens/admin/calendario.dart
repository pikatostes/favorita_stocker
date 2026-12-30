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

/// Datos del calendario de administración.
class CalendarData {
  /// fecha -> planta -> (producto -> botellines)
  final Map<String, Map<Floor, Map<int, int>>> nights;
  final Map<String, SpecialDay> special;
  final Map<int, Product> products;
  CalendarData(this.nights, this.special, this.products);
}

/// Calendario mensual: días trabajados (con lista guardada) resaltados.
/// Al tocar un día se ven sus detalles.
class CalendarioScreen extends StatefulWidget {
  /// Cuando se muestra dentro de [AdminScreen] no crea su propio Scaffold ni
  /// AppBar; el botón «Hoy» pasa a la cabecera del contenido.
  final bool embedded;

  /// Día que se muestra al abrir; por defecto, hoy.
  final DateTime? initialDay;

  /// Carga alternativa para las pruebas.
  final Future<CalendarData> Function()? load;

  const CalendarioScreen({
    super.key,
    this.embedded = false,
    this.initialDay,
    this.load,
  });

  @override
  State<CalendarioScreen> createState() => _CalendarioScreenState();
}

class _CalendarioScreenState extends State<CalendarioScreen> {
  late DateTime _selected = Schedule.day(widget.initialDay ?? DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  Floor _floor = Floor.main;
  late Future<CalendarData> _future = _load();
  late final VoidCallback _stopWatching;

  Future<CalendarData> _load() async {
    final load = widget.load;
    if (load != null) return load();
    // Las tres consultas son independientes: se lanzan a la vez.
    final nightsF = Db.i.nightsByFloor();
    final specialF = Db.i.specialDays();
    // Incluye los productos borrados para poder mostrar su histórico.
    final productsF = Db.i.products(includeDeleted: true);
    return CalendarData(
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
    final ok = await showConfirmDialog(
      context,
      title: 'Quitar excepción',
      message: 'El ${formatLongDateIso(date).toLowerCase()} volverá al horario '
          'habitual del local. Las listas y los turnos no se borran.',
      confirmLabel: 'Quitar',
    );
    if (!ok || !mounted) return;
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

  /// Aro de los días que se abre. No usa el color de «Con lista» para que, de
  /// un vistazo, destaquen las noches trabajadas.
  Color get _openRing => context.legacyUi
      ? Theme.of(context).colorScheme.primary
      : Theme.of(context).colorScheme.secondary;

  CalendarDayStyle _dayStyle(CalendarData d, DateTime day) {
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
        border: Border.all(color: _openRing, width: 2),
      );
    }
    return const CalendarDayStyle();
  }

  Widget _exceptionDot({double size = 10}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: cs.tertiary,
        // Separa el punto del círculo del día.
        border: Border.all(color: cs.surface, width: 1.5),
      ),
    );
  }

  Widget? _dayBadge(CalendarData d, DateTime day) =>
      d.special.containsKey(Schedule.fmt(day)) ? _exceptionDot() : null;

  /// Solo explica las marcas de excepción si el mes tiene alguna.
  Widget _legend(CalendarData d) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final month = Schedule.fmt(_month).substring(0, 7);
    final exceptions = [
      for (final day in d.special.values)
        if (day.date.startsWith(month)) day,
    ];
    Widget item(Widget mark, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            mark,
            const SizedBox(width: 5),
            Text(text, style: theme.textTheme.bodySmall),
          ],
        );
    Widget dot(Color? fill, {Color? border}) => Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: fill,
            border: border == null ? null : Border.all(color: border, width: 2),
          ),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        item(dot(cs.primary), 'Con lista'),
        item(dot(null, border: _openRing), 'Abre'),
        if (exceptions.isNotEmpty) item(_exceptionDot(size: 12), 'Excepción'),
        if (exceptions.any((day) => !day.open))
          item(dot(context.closedDayColors.fill), 'Cierre extra'),
      ],
    );
  }

  // ---------- Detalle del día ----------

  /// Selector para consultar la lista de cada planta en el día elegido.
  Widget _floorSelector(Iterable<Floor> withLists) => SizedBox(
        width: 240,
        child: DropdownButtonFormField<Floor>(
          initialValue: _floor,
          isDense: true,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Planta de la lista',
            isDense: true,
          ),
          items: [
            for (final floor in Floor.including([_floor, ...withLists]))
              DropdownMenuItem(
                value: floor,
                child: Text(floor.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _floor = value);
          },
        ),
      );

  Widget _details(CalendarData d) {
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
      margin: const EdgeInsets.only(top: AppSpacing.md),
      shape: softCardShape(context),
      child: Padding(
        padding: EdgeInsets.all(wideStyle ? 20 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              capitalize(
                  DateFormat('EEEE d MMMM yyyy', 'es').format(_selected)),
              style: wideStyle
                  ? theme.textTheme.titleLarge
                  : theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          StatusPill(
            label: hasAnyList
                ? 'Noche trabajada'
                : (open ? 'Día de apertura' : 'Cerrado'),
            icon: hasAnyList
                ? Icons.check_circle_outline
                : (open ? Icons.lock_open : Icons.lock_outline),
            tone: hasAnyList
                ? AppTone.success
                : (open ? AppTone.info : AppTone.neutral),
          ),
          const SizedBox(height: AppSpacing.lg),
          _floorSelector(byFloor?.keys ?? const []),
          const SizedBox(height: AppSpacing.md),
          if (!hasAnyList)
            Text(
                open
                    ? 'Sin lista guardada para este día.'
                    : 'El local no abre este día.',
                style: theme.textTheme.bodyMedium)
          else if (qty == null)
            Text('Sin lista guardada para ${_floor.label}.',
                style: theme.textTheme.bodyMedium)
          else if (byCat.isEmpty)
            const Text('Noche trabajada sin consumo registrado.')
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$total', style: theme.textTheme.headlineMedium),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    total == 1 ? 'botellín gastado' : 'botellines gastados',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            for (final e in byCat.entries) ...[
              Padding(
                padding: const EdgeInsets.only(
                  top: AppSpacing.md,
                  bottom: AppSpacing.xs,
                ),
                child: Row(children: [
                  Expanded(
                    child: Text(e.key, style: theme.textTheme.titleSmall),
                  ),
                  // Con una sola categoría repetiría el total.
                  if (byCat.length > 1)
                    Text(
                      '${e.value.fold<int>(0, (sum, it) => sum + it.value)}',
                      style: theme.textTheme.titleSmall,
                    ),
                ]),
              ),
              for (final it in e.value)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: wideStyle ? 4 : 2),
                  child: Row(children: [
                    Expanded(child: Text(it.key.name)),
                    Text('${it.value}'),
                  ]),
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              style: softButtonStyle(context),
              icon: const Icon(Icons.inventory_2_outlined, size: 18),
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
          _exceptionRow(key, sp),
        ]),
      ),
    );
  }

  /// Excepción del calendario ese día, con sus acciones en un menú para que
  /// quitarla no quede junto a editarla.
  Widget _exceptionRow(String key, SpecialDay? special) {
    if (special == null) {
      return TextButton.icon(
        icon: const Icon(Icons.edit_calendar_outlined, size: 18),
        label: const Text('Marcar excepción'),
        onPressed: () => _editSpecial(_selected, null),
      );
    }
    final theme = Theme.of(context);
    final note = special.note.trim();
    final error = theme.colorScheme.error;
    return Row(
      children: [
        _exceptionDot(size: 14),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                special.open ? 'Apertura excepcional' : 'Cierre excepcional',
                style: theme.textTheme.titleSmall,
              ),
              if (note.isNotEmpty)
                Text(capitalize(note), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Opciones de la excepción',
          icon: const Icon(Icons.more_vert),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: () => _editSpecial(_selected, special),
              child: const Text('Editar excepción'),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: () => _deleteSpecial(key),
              child: Text('Quitar excepción', style: TextStyle(color: error)),
            ),
          ],
        ),
      ],
    );
  }

  /// La previsión solo aporta valor en días abiertos que aún no tienen lista
  /// guardada y que no han pasado: en un día pasado ya manda el consumo real.
  bool _showForecast(CalendarData d) {
    final key = Schedule.fmt(_selected);
    final today = Schedule.day(DateTime.now());
    return (d.nights[key]?[_floor] == null) &&
        !_selected.isBefore(today) &&
        Schedule.isOpen(_selected, d.special);
  }

  Widget _body(BuildContext context) => FutureBuilder<CalendarData>(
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
                badgeFor: (day) => _dayBadge(d, day),
                cellHeight: context.isWideLayout ? 62 : 44,
                dayDiameter: context.isWideLayout ? 42 : 38,
                headerTrailing: widget.embedded
                    ? TextButton(
                        onPressed: _goToday,
                        child: const Text('Hoy'),
                      )
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              _legend(d),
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
      margin: const EdgeInsets.only(top: AppSpacing.md),
      shape: softCardShape(context),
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
                        style: softButtonStyle(context),
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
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
