import '../models.dart';
import '../shifts.dart';

/// Datos de la pestaña Horario: turnos del mes, usuarios con puesto y
/// excepciones del calendario.
class ScheduleData {
  final List<Shift> shifts;
  final List<AppUser> users;
  final Map<String, SpecialDay> special;

  /// Turnos agrupados por fecha (`yyyy-MM-dd`), calculado una sola vez al
  /// cargar. Cambiar de día o de vista no vuelve a recorrer la lista.
  final Map<String, List<Shift>> byDate;

  ScheduleData({
    required this.shifts,
    required this.users,
    required this.special,
  }) : byDate = _groupByDate(shifts);

  bool get hasUsers => users.any((user) => user.canWorkShifts);

  /// Usuarios activos con puesto: los únicos que pueden entrar en un turno.
  /// El bar maintainer queda fuera porque trabaja fuera del bar entre semana.
  /// Se mantiene el nombre `usersWithRole` por compatibilidad con la UI.
  List<AppUser> get usersWithRole =>
      users.where((user) => user.canWorkShifts).toList(growable: false);

  /// Alias con el nombre nuevo del concepto.
  List<AppUser> get usersWithPosition => usersWithRole;

  /// Personas que se listan al crear una franja o añadir a alguien.
  ///
  /// Incluye a quien no tiene puesto (el diálogo lo muestra deshabilitado),
  /// pero nunca al bar maintainer.
  List<AppUser> get assignableUsers => users
      .where((user) => user.jobPosition != JobPosition.barMaintainer)
      .toList(growable: false);

  List<Shift> shiftsFor(String date) => byDate[date] ?? const [];

  static Map<String, List<Shift>> _groupByDate(List<Shift> shifts) {
    final result = <String, List<Shift>>{};
    for (final shift in shifts) {
      result.putIfAbsent(shift.date, () => []).add(shift);
    }
    return Map.unmodifiable({
      for (final entry in result.entries)
        entry.key: List<Shift>.unmodifiable(entry.value),
    });
  }
}
