import '../schedule.dart';

/// Agrupación temporal de los puntos de la gráfica de consumo.
enum ConsumptionBucket {
  night('por noche'),
  week('por semana'),
  month('por mes');

  final String label;
  const ConsumptionBucket(this.label);
}

/// Periodos predefinidos del panel de consumo.
enum ConsumptionPreset {
  month('30 días'),
  quarter('3 meses'),
  half('6 meses'),
  year('1 año');

  final String label;
  const ConsumptionPreset(this.label);
}

/// Intervalo de fechas (ambas incluidas) que se está consultando.
class ConsumptionRange {
  final DateTime start;
  final DateTime end;

  ConsumptionRange(DateTime start, DateTime end)
      : start = Schedule.day(start),
        end = Schedule.day(end);

  /// Los periodos largos empiezan en lunes o en día 1 para que el primer punto
  /// no salga más bajo solo por tener la semana o el mes a medias.
  factory ConsumptionRange.preset(ConsumptionPreset preset, DateTime now) {
    final today = Schedule.day(now);
    DateTime monday(DateTime d) =>
        DateTime(d.year, d.month, d.day - (d.weekday - 1));
    final start = switch (preset) {
      ConsumptionPreset.month =>
        DateTime(today.year, today.month, today.day - 29),
      ConsumptionPreset.quarter =>
        monday(DateTime(today.year, today.month, today.day - 90)),
      ConsumptionPreset.half =>
        monday(DateTime(today.year, today.month, today.day - 181)),
      ConsumptionPreset.year => DateTime(today.year, today.month - 11),
    };
    return ConsumptionRange(start, today);
  }

  /// Días naturales del intervalo. Se cuentan en UTC para que los cambios de
  /// hora no resten un día.
  int get days =>
      DateTime.utc(end.year, end.month, end.day)
          .difference(DateTime.utc(start.year, start.month, start.day))
          .inDays +
      1;

  /// Detalle adecuado a la duración: más puntos no se leerían en un móvil.
  ConsumptionBucket get bucket {
    if (days <= 45) return ConsumptionBucket.night;
    if (days <= 200) return ConsumptionBucket.week;
    return ConsumptionBucket.month;
  }
}

/// Resumen del consumo de un producto en el periodo.
typedef ConsumptionSummary = ({int total, double perNight, int bestNight});

/// Consumo de todos los productos en un periodo, agrupado para la gráfica.
///
/// Es lógica pura: no accede a la BD ni depende de widgets.
class ConsumptionStats {
  final ConsumptionRange range;

  /// Primer día de cada punto, en orden cronológico.
  final List<DateTime> buckets;

  /// Noches con lista guardada dentro del periodo.
  final int nights;

  final Map<int, List<int>> _values;
  final Map<int, int> _best;

  const ConsumptionStats._(
    this.range,
    this.buckets,
    this.nights,
    this._values,
    this._best,
  );

  /// [history] es fecha ISO -> (producto -> unidades), como `Db.nights`.
  ///
  /// Por noche solo hay puntos en las noches registradas, porque el bar no
  /// abre a diario. Las semanas y los meses sin listas sí aparecen, a cero.
  factory ConsumptionStats.build(
    Map<String, Map<int, int>> history,
    ConsumptionRange range,
  ) {
    // Las fechas ISO se ordenan y se comparan bien como texto.
    final from = Schedule.fmt(range.start);
    final to = Schedule.fmt(range.end);
    final dates = history.keys
        .where((d) => d.compareTo(from) >= 0 && d.compareTo(to) <= 0)
        .toList()
      ..sort();

    final buckets = range.bucket == ConsumptionBucket.night
        ? [for (final date in dates) DateTime.parse(date)]
        : _calendarBuckets(range, dates.isEmpty ? null : dates.last);

    final values = <int, List<int>>{};
    final best = <int, int>{};
    var index = 0;
    for (final date in dates) {
      final day = DateTime.parse(date);
      while (index + 1 < buckets.length && !buckets[index + 1].isAfter(day)) {
        index++;
      }
      history[date]!.forEach((productId, quantity) {
        final series = values.putIfAbsent(
          productId,
          () => List<int>.filled(buckets.length, 0),
        );
        series[index] += quantity;
        if (quantity > (best[productId] ?? 0)) best[productId] = quantity;
      });
    }
    return ConsumptionStats._(range, buckets, dates.length, values, best);
  }

  /// Semanas o meses del intervalo. El último se omite si está a medias y aún
  /// no tiene listas: pintaría una caída a cero que no ha ocurrido.
  static List<DateTime> _calendarBuckets(
    ConsumptionRange range,
    String? lastNight,
  ) {
    final start = range.start;
    final weekly = range.bucket == ConsumptionBucket.week;
    var next = weekly
        ? DateTime(start.year, start.month, start.day - (start.weekday - 1))
        : DateTime(start.year, start.month);
    final out = <DateTime>[];
    while (!next.isAfter(range.end)) {
      out.add(next);
      next = weekly
          ? DateTime(next.year, next.month, next.day + 7)
          : DateTime(next.year, next.month + 1);
    }
    // Aquí [next] es el día siguiente al final del último tramo.
    final unfinished =
        range.end.isBefore(DateTime(next.year, next.month, next.day - 1));
    if (unfinished &&
        lastNight != null &&
        lastNight.compareTo(Schedule.fmt(out.last)) < 0) {
      out.removeLast();
    }
    return out;
  }

  /// Unidades del producto en cada punto; ceros si no se consumió.
  List<int> valuesOf(int productId) =>
      _values[productId] ?? List<int>.filled(buckets.length, 0);

  ConsumptionSummary summaryOf(int productId) {
    final total = valuesOf(productId).fold(0, (sum, value) => sum + value);
    return (
      total: total,
      perNight: nights == 0 ? 0 : total / nights,
      bestNight: _best[productId] ?? 0,
    );
  }

  /// Productos de [candidates] con más consumo, de mayor a menor.
  List<int> top(Iterable<int> candidates, int count) {
    final totals = {
      for (final id in candidates)
        if (_values.containsKey(id)) id: summaryOf(id).total,
    }..removeWhere((_, total) => total == 0);
    final ids = totals.keys.toList()
      ..sort((a, b) {
        final byTotal = totals[b]!.compareTo(totals[a]!);
        return byTotal != 0 ? byTotal : a.compareTo(b);
      });
    return ids.take(count).toList();
  }
}
