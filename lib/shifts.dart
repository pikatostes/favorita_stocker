import 'models.dart';
import 'schedule.dart';

/// Plantas del local. Cada usuario tiene una planta habitual y los turnos se
/// agrupan por la planta en la que se trabaja.
enum Floor {
  plantaBaja('planta_baja', 'Planta baja', 'P.B.'),
  karaoke('karaoke', 'Karaoke', 'Kar.'),
  terraza('terraza', 'Terraza', 'Terr.');

  const Floor(this.db, this.label, this.short);
  final String db;
  final String label;

  /// Etiqueta corta para los controles compactos de la lista.
  final String short;

  static Floor fromDb(String? value) => values.firstWhere(
        (f) => f.db == value,
        orElse: () => Floor.plantaBaja,
      );
}

/// Puesto habitual de un empleado. El catálogo es fijo: camarero, manteni y
/// bar_maintainer. Los usuarios con puesto `manteni` trabajan siempre en planta
/// baja, independientemente de la planta que tengan configurada.
///
/// `bar_maintainer` es el rol encargado de las tareas del bar: puede crear y
/// gestionar tareas además del administrador.
enum JobPosition {
  camarero('camarero', 'Camarero'),
  manteni('manteni', 'Manteni'),
  barMaintainer('bar_maintainer', 'Bar maintainer');

  const JobPosition(this.db, this.label);
  final String db;
  final String label;

  static JobPosition? fromDb(String? value) {
    if (value == null) return null;
    for (final position in values) {
      if (position.db == value) return position;
    }
    return null;
  }
}

/// Estado de un turno. El generador crea borradores; publicar los hace
/// visibles y el empleado puede confirmarlos.
enum ShiftStatus {
  draft('borrador', 'Borrador'),
  published('publicado', 'Publicado'),
  confirmed('confirmado', 'Confirmado');

  const ShiftStatus(this.db, this.label);
  final String db;
  final String label;

  static ShiftStatus fromDb(String? value) => values.firstWhere(
        (s) => s.db == value,
        orElse: () => ShiftStatus.draft,
      );
}

/// Rol de acceso a la aplicación. No confundir con [JobPosition], que es el
/// puesto habitual de trabajo.
///
/// `bar_maintainer` no tiene permisos de administración general, pero puede
/// crear y gestionar las tareas del local.
enum UserRole {
  admin('admin', 'Administrador'),
  employee('employee', 'Empleado'),
  barMaintainer('bar_maintainer', 'Bar maintainer');

  final String db;
  final String label;

  const UserRole(this.db, this.label);

  static UserRole fromDb(String? value) => values.firstWhere(
        (role) => role.db == value,
        orElse: () => UserRole.employee,
      );
}

/// Usuario del local. [floor] es la planta habitual y [jobPosition] el puesto
/// habitual (puede no tenerlo todavía, por ejemplo al registrarse). [role] es
/// el permiso de acceso (`admin` o `employee`). Solo se le asignan turnos si
/// está activo.
class AppUser {
  final int? id;
  final String name;
  final String surname;
  final String email;
  final Floor floor;
  final JobPosition? jobPosition;
  final UserRole role;
  final bool active;

  /// Ruta de la foto de perfil dentro del bucket `avatars` de Supabase
  /// Storage. `null` si el usuario no ha subido ninguna.
  final String? avatarPath;

  /// Capacidad de abrir el bar o su planta.
  final bool opener;

  /// Si debe cambiar la contraseña temporal antes de entrar.
  final bool mustChangePassword;

  /// Días de la semana en que puede trabajar habitualmente (1 = lunes,
  /// 7 = domingo). El conjunto vacío significa "cualquier día". Solo se usa
  /// para generar el horario automático.
  final Set<int> workingDays;

  /// Establecimiento al que corresponden el rol, el puesto y la planta. `null`
  /// si la cuenta todavía no pertenece a ninguno o ha perdido el acceso.
  final int? establishmentId;
  final String? establishmentName;

  const AppUser({
    this.id,
    required this.name,
    this.surname = '',
    this.email = '',
    this.floor = Floor.plantaBaja,
    this.jobPosition,
    this.role = UserRole.employee,
    this.active = true,
    this.avatarPath,
    this.opener = false,
    this.mustChangePassword = false,
    this.workingDays = const {},
    this.establishmentId,
    this.establishmentName,
  });

  factory AppUser.fromRow(Map<String, Object?> m) {
    final avatarPath = (m['avatar_path'] as String?)?.trim();
    return AppUser(
      id: m['id'] as int,
      name: m['name'] as String,
      surname: (m['surname'] as String?) ?? '',
      email: (m['email'] as String?) ?? '',
      active: m['active'] == true || m['active'] == 1,
      avatarPath: avatarPath == null || avatarPath.isEmpty ? null : avatarPath,
      opener: m['opener'] == true || m['opener'] == 1,
      mustChangePassword:
          m['must_change_password'] == true || m['must_change_password'] == 1,
      workingDays: parseWorkingDays(m['working_days']),
      role: UserRole.fromDb(m['role'] as String?),
      floor: Floor.fromDb(m['floor'] as String?),
      jobPosition: JobPosition.fromDb(m['job_position'] as String?),
      establishmentId: m['establishment_id'] as int?,
      establishmentName: m['establishment_name'] as String?,
    );
  }

  /// Nombre completo para mostrar en listas y turnos.
  String get fullName =>
      [name.trim(), surname.trim()].where((p) => p.isNotEmpty).join(' ');

  /// Inicial para el avatar de la lista.
  String get initial =>
      fullName.isEmpty ? '?' : fullName.substring(0, 1).toUpperCase();

  /// Mapa `id -> ruta de avatar` para pintar turnos sin volver a consultar
  /// los perfiles.
  static Map<int, String?> avatarPaths(Iterable<AppUser> users) => {
        for (final user in users)
          if (user.id != null) user.id!: user.avatarPath,
      };

  /// Planta en la que se le asignan los turnos. El puesto de mantenimiento
  /// siempre trabaja en planta baja.
  Floor get effectiveFloor =>
      jobPosition == JobPosition.manteni ? Floor.plantaBaja : floor;

  /// Puesto de mantenimiento. Manteni siempre se asigna a planta baja.
  bool get isMaintenance => jobPosition == JobPosition.manteni;

  /// Bar maintainer es el encargado de crear y gestionar las tareas del local.
  /// Vale tanto si se le ha dado el puesto como si tiene el rol de acceso.
  bool get isBarMaintainer =>
      jobPosition == JobPosition.barMaintainer ||
      role == UserRole.barMaintainer;

  /// Puede entrar en el horario de turnos.
  ///
  /// El bar maintainer trabaja fuera del bar entre semana, así que nunca se le
  /// asignan turnos aunque tenga un puesto en el catálogo.
  bool get canWorkShifts =>
      jobPosition != null && jobPosition != JobPosition.barMaintainer;

  /// Puede gestionar tareas: el administrador o un bar maintainer.
  bool get canManageTasks => role == UserRole.admin || isBarMaintainer;

  /// Días de la semana (1 = lunes .. 7 = domingo) guardados como "5,6".
  /// Un valor vacío o nulo significa "cualquier día".
  static Set<int> parseWorkingDays(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return const {};
    final days = <int>{};
    for (final part in raw.split(',')) {
      final n = int.tryParse(part.trim());
      if (n != null && n >= DateTime.monday && n <= DateTime.sunday) {
        days.add(n);
      }
    }
    return days;
  }

  /// Serializa los días a texto ("5,6"); vacío si no hay restricción.
  static String formatWorkingDays(Set<int> days) {
    final sorted = days
        .where((d) => d >= DateTime.monday && d <= DateTime.sunday)
        .toList()
      ..sort();
    return sorted.join(',');
  }

  /// Etiqueta legible: "Vie, Sáb" o "Cualquier día" si no hay restricción.
  String get workingDaysLabel => workingDays.isEmpty
      ? 'Cualquier día'
      : (workingDays.toList()..sort()).map(weekdayShort).join(', ');

  String? get validationError {
    if (name.trim().isEmpty) return 'El nombre del usuario es obligatorio.';
    if (email.trim().isNotEmpty && !email.contains('@')) {
      return 'El email no es válido.';
    }
    return null;
  }

  AppUser copyWith({
    int? id,
    String? name,
    String? surname,
    String? email,
    Floor? floor,
    JobPosition? jobPosition,
    bool clearJobPosition = false,
    UserRole? role,
    bool? active,
    String? avatarPath,
    bool clearAvatar = false,
    bool? opener,
    bool? mustChangePassword,
    Set<int>? workingDays,
  }) =>
      AppUser(
        id: id ?? this.id,
        name: name ?? this.name,
        surname: surname ?? this.surname,
        email: email ?? this.email,
        floor: floor ?? this.floor,
        jobPosition:
            clearJobPosition ? null : (jobPosition ?? this.jobPosition),
        role: role ?? this.role,
        active: active ?? this.active,
        avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
        opener: opener ?? this.opener,
        mustChangePassword: mustChangePassword ?? this.mustChangePassword,
        workingDays: workingDays ?? this.workingDays,
      );
}

/// Turno de una noche. [date] es el día de servicio (`yyyy-MM-dd`): un turno
/// que termina a las 04:00 sigue perteneciendo a la noche anterior.
class Shift {
  final int? id;
  final String date;
  final int userId;
  final String userName;
  final JobPosition position;
  final String positionName;
  final Floor floor;
  final int startMin; // minutos desde medianoche
  final int endMin; // si es menor que startMin, termina al día siguiente
  final int breakMin;
  final ShiftStatus status;
  final String note;

  const Shift({
    this.id,
    required this.date,
    required this.userId,
    required this.userName,
    required this.position,
    required this.positionName,
    required this.floor,
    required this.startMin,
    required this.endMin,
    required this.breakMin,
    this.status = ShiftStatus.draft,
    this.note = '',
  });

  factory Shift.fromRow(Map<String, Object?> m) {
    final position =
        JobPosition.fromDb(m['position'] as String?) ?? JobPosition.camarero;
    return Shift(
      id: m['id'] as int,
      date: m['date'] as String,
      userId: m['user_id'] as int,
      userName: m['user_name'] as String,
      position: position,
      positionName: (m['position_name'] as String?) ?? position.label,
      floor: Floor.fromDb(m['floor'] as String?),
      startMin: m['start_min'] as int,
      endMin: m['end_min'] as int,
      breakMin: m['break_min'] as int,
      status: ShiftStatus.fromDb(m['status'] as String?),
      note: (m['note'] as String?) ?? '',
    );
  }

  int get durationMinutes => shiftDurationMinutes(startMin, endMin);
  int get workedMinutes => durationMinutes - breakMin;
  bool get crossesMidnight => endMin < startMin;
  String get timeLabel => '${formatMinutes(startMin)}–${formatMinutes(endMin)}';
  String get hoursLabel => formatHours(workedMinutes);

  Shift copyWith({
    int? id,
    JobPosition? position,
    String? positionName,
    Floor? floor,
    int? startMin,
    int? endMin,
    int? breakMin,
    ShiftStatus? status,
    String? note,
  }) =>
      Shift(
        id: id ?? this.id,
        date: date,
        userId: userId,
        userName: userName,
        position: position ?? this.position,
        positionName: positionName ?? this.positionName,
        floor: floor ?? this.floor,
        startMin: startMin ?? this.startMin,
        endMin: endMin ?? this.endMin,
        breakMin: breakMin ?? this.breakMin,
        status: status ?? this.status,
        note: note ?? this.note,
      );
}

/// Turno de [shifts] que cubre el instante [now].
///
/// Solo se tienen en cuenta los turnos publicados o confirmados (los borradores
/// no son visibles para el trabajador). Si hay varios —no debería, pero puede
/// pasar con turnos manuales solapados— se queda con el que entró más tarde.
Shift? activeShiftAt(
  Iterable<Shift> shifts,
  DateTime now, {
  int? userId,
}) {
  final minute = now.hour * 60 + now.minute;
  Shift? active;
  for (final shift in shifts) {
    if (userId != null && shift.userId != userId) continue;
    if (shift.status == ShiftStatus.draft) continue;
    if (shift.startMin == shift.endMin) continue;
    final covers = shift.endMin > shift.startMin
        ? minute >= shift.startMin && minute < shift.endMin
        : minute >= shift.startMin || minute < shift.endMin;
    if (!covers) continue;
    if (active == null ||
        serviceAxisMinute(shift.startMin) >
            serviceAxisMinute(active.startMin)) {
      active = shift;
    }
  }
  return active;
}

/// Planta por defecto para crear una lista: la del turno activo del usuario o,
/// si ahora mismo no está en ninguno, la planta habitual de su perfil.
Floor defaultFloorForList({
  required AppUser user,
  required Iterable<Shift> shifts,
  required DateTime now,
}) =>
    activeShiftAt(shifts, now, userId: user.id)?.floor ?? user.effectiveFloor;

/// Duración en minutos. Si la salida es anterior a la entrada, cruza medianoche.
int shiftDurationMinutes(int startMin, int endMin) {
  if (startMin == endMin) return 0;
  final raw = endMin - startMin;
  return raw > 0 ? raw : raw + 24 * 60;
}

/// Descanso automático según la regla del local:
/// - solo para quien entra antes de las 21:00;
/// - más de 8 h → 40 min;
/// - más de 6 h → 25 min.
int breakMinutesFor({required int startMin, required int endMin}) {
  if (startMin >= Schedule.peakHour * 60) return 0;
  final duration = shiftDurationMinutes(startMin, endMin);
  if (duration > 8 * 60) return 40;
  if (duration > 6 * 60) return 25;
  return 0;
}

/// Minutos efectivamente trabajados, descontando el descanso.
int workedMinutesFor({required int startMin, required int endMin}) =>
    shiftDurationMinutes(startMin, endMin) -
    breakMinutesFor(startMin: startMin, endMin: endMin);

String formatMinutes(int minutes) {
  final m = minutes % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:'
      '${(m % 60).toString().padLeft(2, '0')}';
}

String formatHours(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// Convierte una hora al eje continuo de la noche para ordenar y dibujar.
///
/// Las horas anteriores al mediodía se consideran madrugada del día siguiente:
/// una entrada a las 02:00 queda después de una de las 23:00, pero una entrada
/// a las 15:00 sigue siendo la primera de la tarde. Se usa para el turno del
/// día y para la línea temporal; el solape mantiene su propio eje en
/// `shift_overlap.dart`.
int serviceAxisMinute(int minute) =>
    minute < 12 * 60 ? minute + 24 * 60 : minute;

/// Inicio del turno de un día: la hora de entrada más temprana y las personas
/// que entran a esa hora.
///
/// Se calcula siempre desde los turnos reales, de modo que la regla funciona
/// igual con horarios generados automáticamente o con entradas modificadas a
/// mano por un administrador. Los turnos de madrugada se ordenan después de los
/// de la tarde/noche.
class DayShiftStart {
  final int startMin;
  final List<Shift> shifts;

  const DayShiftStart({required this.startMin, required this.shifts});

  /// Devuelve el inicio del día, o `null` si no hay turnos.
  static DayShiftStart? fromShifts(Iterable<Shift> shifts) {
    Shift? earliest;
    int? earliestAxis;
    final sameStart = <Shift>[];

    for (final shift in shifts) {
      final axis = serviceAxisMinute(shift.startMin);
      if (earliest == null || axis < earliestAxis!) {
        earliest = shift;
        earliestAxis = axis;
        sameStart
          ..clear()
          ..add(shift);
      } else if (axis == earliestAxis) {
        sameStart.add(shift);
      }
    }

    if (earliest == null) return null;
    return DayShiftStart(
      startMin: earliest.startMin,
      shifts: List.unmodifiable(sameStart),
    );
  }

  String get timeLabel => formatMinutes(startMin);

  /// Nombres de quienes entran a la hora más temprana, sin repetir y en orden.
  List<String> get workerNames {
    final names = <String>{};
    for (final shift in shifts) {
      final name = shift.userName.trim();
      if (name.isNotEmpty) names.add(name);
    }
    final sorted = names.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List.unmodifiable(sorted);
  }

  String get workersLabel {
    final names = workerNames;
    return names.isEmpty ? 'Sin nombre' : names.join(', ');
  }
}

/// Nombre corto del día de la semana (1 = lunes .. 7 = domingo).
const List<String> weekdayShortNames = [
  'Lun',
  'Mar',
  'Mié',
  'Jue',
  'Vie',
  'Sáb',
  'Dom',
];

String weekdayShort(int weekday) => weekdayShortNames[weekday - 1];

/// Personas mínimas por tramo en una planta.
///
/// [open] es el mínimo del primer tramo (desde la apertura hasta el cambio de
/// turno) y [peak] el del segundo (hasta el cierre). Un turno completo cuenta
/// para los dos.
class FloorMinimums {
  final int open;
  final int peak;

  const FloorMinimums({this.open = 1, this.peak = 1});

  FloorMinimums copyWith({int? open, int? peak}) =>
      FloorMinimums(open: open ?? this.open, peak: peak ?? this.peak);

  @override
  bool operator ==(Object other) =>
      other is FloorMinimums && other.open == open && other.peak == peak;

  @override
  int get hashCode => Object.hash(open, peak);

  @override
  String toString() => 'FloorMinimums(open: $open, peak: $peak)';
}

/// Cómo se estructura el horario de un mes.
///
/// Los valores por defecto reproducen el comportamiento histórico: viernes y
/// sábado, tramos 16:00–21:00 y 21:00–04:00, turnos completos permitidos,
/// terraza a las 21:00 los viernes y dos personas en la terraza.
class ShiftPlanConfig {
  /// Días de la semana que se generan (1 = lunes .. 7 = domingo).
  final Set<int> weekdays;

  /// Inicio del primer tramo, en minutos desde medianoche.
  final int openingStart;

  /// Cambio de turno: fin del primer tramo e inicio del segundo. Debe ser
  /// posterior a [openingStart] el mismo día.
  final int openingEnd;

  /// Cierre del segundo tramo. Si es menor que [openingEnd], termina al día
  /// siguiente.
  final int closingEnd;

  /// Si se permite el turno completo (apertura + segundo tramo) cuando no hay
  /// personas suficientes para cubrir ambos por separado.
  final bool allowFullShifts;

  /// Si la terraza empieza directamente en el segundo tramo los viernes.
  final bool terraceFridayLate;

  /// Mínimos de personas por planta. Las plantas que falten usan
  /// `FloorMinimums()` (una persona en cada tramo).
  final Map<Floor, FloorMinimums> minimums;

  const ShiftPlanConfig({
    this.weekdays = const {DateTime.friday, DateTime.saturday},
    this.openingStart = Schedule.openHour * 60,
    this.openingEnd = Schedule.peakHour * 60,
    this.closingEnd = Schedule.closeHour * 60,
    this.allowFullShifts = true,
    this.terraceFridayLate = true,
    this.minimums = const {
      Floor.plantaBaja: FloorMinimums(),
      Floor.karaoke: FloorMinimums(),
      Floor.terraza: FloorMinimums(open: 2, peak: 2),
    },
  });

  FloorMinimums minimumsFor(Floor floor) =>
      minimums[floor] ?? const FloorMinimums();

  /// Días configurados en orden, con el nombre corto («Vie, Sáb»).
  String get weekdaysLabel {
    final sorted = weekdays.toList()..sort();
    return sorted.map(weekdayShort).join(', ');
  }

  ShiftPlanConfig copyWith({
    Set<int>? weekdays,
    int? openingStart,
    int? openingEnd,
    int? closingEnd,
    bool? allowFullShifts,
    bool? terraceFridayLate,
    Map<Floor, FloorMinimums>? minimums,
  }) =>
      ShiftPlanConfig(
        weekdays: weekdays ?? this.weekdays,
        openingStart: openingStart ?? this.openingStart,
        openingEnd: openingEnd ?? this.openingEnd,
        closingEnd: closingEnd ?? this.closingEnd,
        allowFullShifts: allowFullShifts ?? this.allowFullShifts,
        terraceFridayLate: terraceFridayLate ?? this.terraceFridayLate,
        minimums: minimums ?? this.minimums,
      );

  /// Devuelve una copia con los mínimos de [floor] cambiados.
  ShiftPlanConfig withMinimum(Floor floor, FloorMinimums value) =>
      copyWith(minimums: {...minimums, floor: value});

  /// Motivo por el que la configuración no permite generar, o `null` si es
  /// válida.
  String? get validationError {
    if (weekdays.isEmpty) return 'Elige al menos un día de la semana.';
    if (openingStart == openingEnd) {
      return 'La apertura y el cambio de turno no pueden coincidir.';
    }
    if (openingStart > openingEnd) {
      return 'La apertura debe empezar antes del cambio de turno.';
    }
    if (closingEnd == openingEnd) {
      return 'El cierre no puede coincidir con el cambio de turno.';
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ShiftPlanConfig &&
      other.openingStart == openingStart &&
      other.openingEnd == openingEnd &&
      other.closingEnd == closingEnd &&
      other.allowFullShifts == allowFullShifts &&
      other.terraceFridayLate == terraceFridayLate &&
      other.weekdays.length == weekdays.length &&
      other.weekdays.containsAll(weekdays) &&
      other.minimums.length == minimums.length &&
      minimums.entries.every((e) => other.minimums[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(weekdays.toList()..sort()),
        openingStart,
        openingEnd,
        closingEnd,
        allowFullShifts,
        terraceFridayLate,
        Object.hashAll([for (final floor in Floor.values) minimumsFor(floor)]),
      );
}

/// Genera el horario de un mes a partir de los empleados activos.
///
/// Por defecto se trabaja viernes y sábado; [ShiftPlanConfig] permite cambiar
/// los días, las horas de los tramos, los mínimos por planta y el resto de
/// reglas. Cada empleado hace un turno por noche: apertura, segundo turno o
/// turno completo cuando hace falta cubrir ambos tramos. Para equilibrar las
/// horas, dentro de cada planta se asignan los turnos más largos a quienes
/// llevan menos horas acumuladas en el mes.
///
/// Cada persona se agrupa por su planta habitual ([AppUser.effectiveFloor]) y
/// el turno conserva su puesto habitual ([AppUser.jobPosition]). Los empleados
/// con puesto `manteni` se agrupan siempre en planta baja.
///
/// Las excepciones de cierre (`SpecialDay.open == false`) se respetan; las
/// aperturas extra no se generan automáticamente. Un usuario solo entra en un
/// día si no tiene restricción de [AppUser.workingDays] o si ese día está
/// entre sus días. La apertura solo la cubre quien tiene [AppUser.opener]; si
/// una planta no tiene ningún opener disponible esa noche, no se programa.
class ShiftGenerator {
  static const int openingStart = Schedule.openHour * 60; // 16:00
  static const int openingEnd = Schedule.peakHour * 60; // 21:00
  static const int closingEnd = Schedule.closeHour * 60; // 04:00

  static List<Shift> generateMonth({
    required DateTime month,
    required List<AppUser> users,
    required Map<String, SpecialDay> specialDays,
    ShiftPlanConfig config = const ShiftPlanConfig(),
  }) {
    if (config.validationError != null) return const [];

    final active = _activeUsers(users);
    if (active.isEmpty) return const [];

    final byFloor = _groupByFloor(active);

    // Horas acumuladas en el mes por empleado, para repartir los turnos largos.
    final worked = <int, int>{for (final e in active) e.id!: 0};
    final out = <Shift>[];

    // Se recorre por componentes (no con Duration(days: 1)) para no perder el
    // último día cuando cambia la hora oficial.
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    for (var day = 1; day <= daysInMonth; day++) {
      final d = DateTime(month.year, month.month, day);
      if (!config.weekdays.contains(d.weekday)) continue;
      final special = specialDays[Schedule.fmt(d)];
      if (special != null && !special.open) continue;
      _generateDayInto(
        date: d,
        byFloor: byFloor,
        config: config,
        worked: worked,
        out: out,
        allStaffCanWork: special != null,
      );
    }

    return _sorted(out);
  }

  /// Genera los turnos de un único día.
  ///
  /// Comparte la planificación de [generateMonth], pero se usa cuando el
  /// administrador elige explícitamente una fecha: se ignoran los días de
  /// [ShiftPlanConfig.weekdays] y solo se respetan las excepciones de cierre.
  /// En un día marcado como excepción toda la plantilla puede trabajar, aunque
  /// sus [AppUser.workingDays] no incluyan ese día de la semana.
  /// [existingMonthShifts] permite equilibrar los turnos largos con las horas
  /// ya asignadas en el mes; los turnos del propio [day] no se cuentan porque
  /// se van a sustituir.
  static List<Shift> generateDay({
    required DateTime day,
    required List<AppUser> users,
    required Map<String, SpecialDay> specialDays,
    ShiftPlanConfig config = const ShiftPlanConfig(),
    Iterable<Shift> existingMonthShifts = const [],
  }) {
    if (config.validationError != null) return const [];

    final active = _activeUsers(users);
    if (active.isEmpty) return const [];

    final key = Schedule.fmt(day);
    final special = specialDays[key];
    if (special != null && !special.open) return const [];

    final byFloor = _groupByFloor(active);
    final worked = <int, int>{for (final e in active) e.id!: 0};
    for (final shift in existingMonthShifts) {
      if (shift.date == key) continue;
      final current = worked[shift.userId];
      if (current != null) {
        worked[shift.userId] = current + shift.workedMinutes;
      }
    }

    final out = <Shift>[];
    _generateDayInto(
      date: day,
      byFloor: byFloor,
      config: config,
      worked: worked,
      out: out,
      allStaffCanWork: special != null,
    );
    return _sorted(out);
  }

  /// Empleados que pueden recibir turnos: activos, con id y que no sean
  /// bar maintainer.
  static List<AppUser> _activeUsers(List<AppUser> users) => [
        for (final e in users)
          if (e.active && e.id != null && e.canWorkShifts) e,
      ];

  /// Agrupa a los empleados por su planta efectiva.
  static Map<Floor, List<AppUser>> _groupByFloor(List<AppUser> users) {
    final byFloor = <Floor, List<AppUser>>{};
    for (final e in users) {
      byFloor.putIfAbsent(e.effectiveFloor, () => []).add(e);
    }
    return byFloor;
  }

  /// Aplica la planificación de un día a [out] y actualiza las horas
  /// acumuladas de cada empleado en [worked].
  ///
  /// En los días marcados como excepción ([allStaffCanWork]) se ignora la
  /// restricción de [AppUser.workingDays]: toda la plantilla puede trabajar.
  static void _generateDayInto({
    required DateTime date,
    required Map<Floor, List<AppUser>> byFloor,
    required ShiftPlanConfig config,
    required Map<int, int> worked,
    required List<Shift> out,
    required bool allStaffCanWork,
  }) {
    for (final floor in Floor.values) {
      final group = byFloor[floor];
      if (group == null || group.isEmpty) continue;

      // Solo quien puede trabajar ese día de la semana. Los empleados sin
      // restricción ([workingDays] vacío) valen cualquier día. Las excepciones
      // del calendario abren la mano: toda la plantilla puede trabajar.
      final available = [
        for (final e in group)
          if (allStaffCanWork ||
              e.workingDays.isEmpty ||
              e.workingDays.contains(date.weekday))
            e,
      ];
      if (available.isEmpty) continue;

      // La apertura solo la puede cubrir quien tiene `opener = true`. Si esa
      // noche no hay ningún opener disponible, la planta no se abre y no se
      // genera nada para ella (el hueco queda visible en el calendario).
      final openers = [
        for (final e in available)
          if (e.opener) e
      ];
      if (openers.isEmpty) continue;

      // La terraza puede empezar directamente en el segundo tramo los
      // viernes: no hay turno en el primero y todo el mundo entra más tarde.
      if (config.terraceFridayLate &&
          floor == Floor.terraza &&
          date.weekday == DateTime.friday) {
        for (final e in available) {
          out.add(_build(date, e, config.openingEnd, config.closingEnd));
          worked[e.id!] = worked[e.id!]! +
              workedMinutesFor(
                startMin: config.openingEnd,
                endMin: config.closingEnd,
              );
        }
        continue;
      }

      // Mínimos de personas por tramo según la planta.
      final mins = config.minimumsFor(floor);
      final counts = _splitCounts(
        n: available.length,
        openers: openers.length,
        openMin: mins.open,
        peakMin: mins.peak,
        allowFull: config.allowFullShifts,
      );

      // Los turnos completos (los más largos) van a los openers con menos
      // horas del mes; la apertura (el más corto), a los que llevan más. Así
      // los turnos largos rotan. Los no-openers van al segundo turno.
      final openersByHours = openers.toList()
        ..sort((a, b) {
          final byHours = worked[a.id]!.compareTo(worked[b.id]!);
          return byHours != 0 ? byHours : a.name.compareTo(b.name);
        });
      final fullIds = openersByHours.take(counts.full).map((e) => e.id).toSet();
      final earlyIds = (openersByHours.skip(counts.full).toList()
            ..sort((a, b) {
              final byHours = worked[b.id]!.compareTo(worked[a.id]!);
              return byHours != 0 ? byHours : a.name.compareTo(b.name);
            }))
          .take(counts.early)
          .map((e) => e.id)
          .toSet();

      for (final e in available) {
        final int start;
        final int end;
        if (fullIds.contains(e.id)) {
          start = config.openingStart;
          end = config.closingEnd;
        } else if (earlyIds.contains(e.id)) {
          start = config.openingStart;
          end = config.openingEnd;
        } else {
          start = config.openingEnd;
          end = config.closingEnd;
        }
        out.add(_build(date, e, start, end));
        worked[e.id!] =
            worked[e.id!]! + workedMinutesFor(startMin: start, endMin: end);
      }
    }
  }

  static List<Shift> _sorted(List<Shift> shifts) {
    shifts.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final byFloor = a.floor.index.compareTo(b.floor.index);
      return byFloor != 0 ? byFloor : a.userName.compareTo(b.userName);
    });
    return shifts;
  }

  /// Reparte [n] personas en apertura, segundo turno y turno completo para
  /// cubrir [openMin] y [peakMin]. El turno completo cuenta para ambos tramos.
  /// Si [allowFull] es `false` no se usan turnos completos. Si no se pueden
  /// cumplir los mínimos (p. ej. faltan openers), devuelve el reparto que
  /// cubre lo máximo posible con las personas disponibles.
  static ({int early, int late, int full}) _splitCounts({
    required int n,
    required int openers,
    required int openMin,
    required int peakMin,
    bool allowFull = true,
  }) {
    if (n <= 1) {
      if (allowFull) return (early: 0, late: 0, full: n);
      // Sin turnos completos, una sola persona no cubre ambos tramos: se le
      // pone en la apertura si puede abrir y, si no, en el segundo turno.
      return openers > 0
          ? (early: n, late: 0, full: 0)
          : (early: 0, late: n, full: 0);
    }

    // Reparto de referencia: mitad en apertura y mitad en el segundo turno.
    final baseEarly = n ~/ 2;
    ({int early, int late, int full})? best;
    int? bestMet;
    int? bestDeficit;
    int? bestDistance;

    final maxFull = allowFull ? n : 0;
    for (var full = 0; full <= maxFull; full++) {
      for (var early = 0; early <= n - full; early++) {
        final late = n - full - early;
        if (early + full > openers) continue; // abrir exige opener
        final open = early + full;
        final peak = late + full;
        final met = (open >= openMin ? 1 : 0) + (peak >= peakMin ? 1 : 0);
        final deficit = (openMin > open ? openMin - open : 0) +
            (peakMin > peak ? peakMin - peak : 0);
        // A igualdad de cobertura, parecerse al reparto de referencia y usar
        // los menos turnos completos posibles.
        final distance = (early - baseEarly).abs() * 2 + full;

        final better = best == null ||
            met > bestMet! ||
            (met == bestMet && deficit < bestDeficit!) ||
            (met == bestMet &&
                deficit == bestDeficit &&
                distance < bestDistance!);
        if (better) {
          best = (early: early, late: late, full: full);
          bestMet = met;
          bestDeficit = deficit;
          bestDistance = distance;
        }
      }
    }
    return best!;
  }

  static Shift _build(DateTime date, AppUser e, int start, int end) => Shift(
        date: Schedule.fmt(date),
        userId: e.id!,
        userName: e.fullName,
        position: e.jobPosition!,
        positionName: e.jobPosition!.label,
        floor: e.effectiveFloor,
        startMin: start,
        endMin: end,
        breakMin: breakMinutesFor(startMin: start, endMin: end),
        status: ShiftStatus.draft,
      );
}
