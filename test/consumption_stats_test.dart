import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/data/consumption_stats.dart';

void main() {
  final now = DateTime(2026, 12, 29, 1, 30); // martes

  test('los periodos predefinidos eligen inicio y agrupación', () {
    ConsumptionRange range(ConsumptionPreset p) =>
        ConsumptionRange.preset(p, now);

    expect(range(ConsumptionPreset.month).days, 30);
    expect(range(ConsumptionPreset.month).bucket, ConsumptionBucket.night);
    expect(range(ConsumptionPreset.quarter).start.weekday, DateTime.monday);
    expect(range(ConsumptionPreset.quarter).bucket, ConsumptionBucket.week);
    expect(range(ConsumptionPreset.half).bucket, ConsumptionBucket.week);
    expect(range(ConsumptionPreset.year).start, DateTime(2026, 1));
    expect(range(ConsumptionPreset.year).bucket, ConsumptionBucket.month);
  });

  test('por noche solo incluye las noches registradas del periodo', () {
    final stats = ConsumptionStats.build({
      '2026-12-19': {1: 30, 2: 5},
      '2026-12-18': {1: 10},
      '2026-11-01': {1: 99}, // antes
      '2027-01-01': {1: 99}, // después
    }, ConsumptionRange(DateTime(2026, 12, 1), DateTime(2026, 12, 29)));

    expect(stats.buckets, [DateTime(2026, 12, 18), DateTime(2026, 12, 19)]);
    expect(stats.valuesOf(1), [10, 30]);
    expect(stats.valuesOf(2), [0, 5]);
    expect(stats.valuesOf(3), [0, 0]);
    expect(stats.summaryOf(1), (total: 40, perNight: 20.0, bestNight: 30));
    expect(stats.summaryOf(2).perNight, 2.5);
  });

  test('por semana suma desde el lunes y deja a cero las vacías', () {
    final stats = ConsumptionStats.build({
      '2026-10-09': {1: 10},
      '2026-10-11': {1: 5}, // domingo, misma semana
      '2026-10-23': {1: 7},
    }, ConsumptionRange(DateTime(2026, 10, 5), DateTime(2026, 12, 6)));

    // Cruza el cambio de hora de octubre sin perder ni duplicar semanas.
    expect(stats.buckets, hasLength(9));
    expect(stats.buckets.every((d) => d.weekday == 1 && d.hour == 0), isTrue);
    expect(stats.valuesOf(1).take(4), [15, 0, 7, 0]);
    expect(stats.summaryOf(1).bestNight, 10);
  });

  test('omite la semana en curso mientras no tenga listas', () {
    final range = ConsumptionRange.preset(ConsumptionPreset.quarter, now);
    final empty = ConsumptionStats.build({
      '2026-12-26': {1: 10},
    }, range);
    expect(empty.buckets.last, DateTime(2026, 12, 21));
    expect(empty.valuesOf(1).last, 10);

    final started = ConsumptionStats.build({
      '2026-12-26': {1: 10},
      '2026-12-28': {1: 3},
    }, range);
    expect(started.buckets.last, DateTime(2026, 12, 28));
    expect(started.valuesOf(1).last, 3);
  });

  test('por mes agrupa entre años', () {
    final stats = ConsumptionStats.build({
      '2025-12-31': {1: 4},
      '2026-01-02': {1: 6},
    }, ConsumptionRange(DateTime(2025, 12), DateTime(2026, 11, 30)));

    expect(stats.buckets, hasLength(12));
    expect(stats.valuesOf(1).take(3), [4, 6, 0]);
  });

  test('top ordena por consumo y descarta los que no tienen', () {
    final stats = ConsumptionStats.build({
      '2026-12-18': {1: 10, 2: 40, 3: 0, 4: 99},
    }, ConsumptionRange(DateTime(2026, 12, 1), DateTime(2026, 12, 29)));

    expect(stats.top([1, 2, 3], 3), [2, 1]);
    expect(stats.top([1, 2, 3], 1), [2]);
  });

  test('sin datos no falla', () {
    final stats = ConsumptionStats.build(
      const {},
      ConsumptionRange(DateTime(2026, 12, 1), DateTime(2026, 12, 29)),
    );
    expect(stats.buckets, isEmpty);
    expect(stats.summaryOf(1), (total: 0, perNight: 0.0, bestNight: 0));
  });
}
