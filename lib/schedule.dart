import 'package:intl/intl.dart';
import 'models.dart';
import 'venue_setup.dart';

/// Calendario y horario del establecimiento activo ([venueSetup]).
///
/// Los datos no llegan a los isolates de `compute`: hay que pasárselos.
class Schedule {
  /// Días habituales de apertura.
  static Set<int> get openWeekdays => venueSetup.value.openWeekdays;

  // Horas en minutos desde medianoche.
  static int get openMin => venueSetup.value.openMin;

  /// Desde aquí hasta el cierre hay más gente y más personal.
  static int get peakMin => venueSetup.value.changeMin;

  /// Cierre. Si no es posterior a la apertura, ya es del día siguiente.
  static int get closeMin => venueSetup.value.closeMin;

  /// Cambio de jornada.
  static int get dayStartMin => venueSetup.value.dayStartMin;

  static bool get closesNextDay => closeMin <= openMin;

  /// Años de histórico que se conservan.
  static const retentionYears = 2;

  static final _f = DateFormat('yyyy-MM-dd');
  static String fmt(DateTime d) => _f.format(d);
  static DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  static int minuteOf(DateTime d) => d.hour * 60 + d.minute;

  /// ¿Se abre ese día? Las excepciones mandan sobre el calendario habitual.
  static bool isOpen(DateTime d, Map<String, SpecialDay> special) {
    final s = special[fmt(d)];
    return s != null ? s.open : openWeekdays.contains(d.weekday);
  }

  /// ¿Está abierto en este instante?
  static bool isOpenNow(DateTime now, Map<String, SpecialDay> special) {
    const fullDay = 24 * 60;
    final sinceOpen = (minuteOf(now) - openMin + fullDay) % fullDay;
    final length = (closeMin - openMin + fullDay) % fullDay;
    return sinceOpen < length && isOpen(serviceDay(now), special);
  }

  /// Próximo día de apertura a partir de [from] (incluido).
  static DateTime nextOpen(DateTime from, Map<String, SpecialDay> special) {
    var d = day(from);
    for (var i = 0; i < 400; i++) {
      if (isOpen(d, special)) return d;
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return day(from);
  }

  /// Próximo servicio desde este instante: hoy no cuenta si ya se ha cerrado
  /// (un local de día puede cerrar antes de medianoche).
  static DateTime nextService(DateTime now, Map<String, SpecialDay> special) {
    final closedToday = !closesNextDay && minuteOf(now) >= closeMin;
    return nextOpen(
      closedToday ? DateTime(now.year, now.month, now.day + 1) : now,
      special,
    );
  }

  /// Día de servicio al que pertenece un instante. Lo que pasa antes de
  /// [dayStartMin] (p. ej. las 3:00) es de la noche que empezó el día anterior.
  static DateTime serviceDay(DateTime now) => minuteOf(now) < dayStartMin
      ? DateTime(now.year, now.month, now.day - 1)
      : day(now);

  static DateTime retentionLimit([DateTime? now]) {
    final n = now ?? DateTime.now();
    return DateTime(n.year - retentionYears, n.month, n.day);
  }
}
