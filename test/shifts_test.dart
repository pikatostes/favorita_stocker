import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/shifts.dart';

AppUser _user(
  int id,
  String name,
  Floor floor, {
  JobPosition jobPosition = JobPosition.camarero,
  bool active = true,
  bool opener = false,
  Set<int> workingDays = const {},
  UserRole role = UserRole.employee,
}) =>
    AppUser(
      id: id,
      name: name,
      floor: floor,
      jobPosition: jobPosition,
      role: role,
      active: active,
      opener: opener,
      workingDays: workingDays,
    );

List<Shift> _day(List<Shift> shifts, String date) =>
    shifts.where((s) => s.date == date).toList();

Shift _shift({
  int userId = 1,
  String userName = 'Ana',
  int startMin = 17 * 60,
  int endMin = 20 * 60,
  Floor floor = Floor.plantaBaja,
  ShiftStatus status = ShiftStatus.draft,
}) =>
    Shift(
      date: '2026-10-09',
      userId: userId,
      userName: userName,
      position: JobPosition.camarero,
      positionName: 'Camarero',
      floor: floor,
      startMin: startMin,
      endMin: endMin,
      breakMin: 0,
      status: status,
    );

Set<String> _datesOn(List<Shift> shifts, int weekday) => shifts
    .map((s) => s.date)
    .where((d) => DateTime.parse(d).weekday == weekday)
    .toSet();

/// Presentes a las 16:00: apertura y turno completo.
int _atOpening(List<Shift> day) =>
    day.where((s) => s.startMin == ShiftGenerator.openingStart).length;

/// Presentes a las 21:00: segundo turno y turno completo.
int _atPeak(List<Shift> day) =>
    day.where((s) => s.endMin == ShiftGenerator.closingEnd).length;

void main() {
  group('puesto de mantenimiento', () {
    test('manteni siempre se asigna a planta baja', () {
      const user = AppUser(
        name: 'Ana',
        floor: Floor.terraza,
        jobPosition: JobPosition.manteni,
      );

      expect(user.isMaintenance, isTrue);
      expect(user.effectiveFloor, Floor.plantaBaja);
      expect(const AppUser(name: 'Ana').isMaintenance, isFalse);
      expect(
        const AppUser(name: 'Ana', jobPosition: JobPosition.camarero)
            .isMaintenance,
        isFalse,
      );
    });
  });

  group('planta y puesto habituales', () {
    test('se leen de la fila del perfil', () {
      final user = AppUser.fromRow({
        'id': 1,
        'name': 'Ana',
        'surname': '',
        'email': 'ana@favorita.local',
        'active': 1,
        'opener': 0,
        'must_change_password': 0,
        'working_days': '',
        'role': 'employee',
        'floor': 'karaoke',
        'job_position': 'camarero',
        'avatar_path': null,
      });

      expect(user.floor, Floor.karaoke);
      expect(user.jobPosition, JobPosition.camarero);
      expect(user.effectiveFloor, Floor.karaoke);
    });

    test('sin puesto no entra en el generador', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: const [AppUser(id: 1, name: 'Ana', floor: Floor.plantaBaja)],
        specialDays: const {},
      );

      expect(shifts, isEmpty);
    });

    test('canWorkShifts excluye al bar maintainer', () {
      expect(
        const AppUser(name: 'A', jobPosition: JobPosition.camarero)
            .canWorkShifts,
        isTrue,
      );
      expect(
        const AppUser(name: 'A', jobPosition: JobPosition.manteni)
            .canWorkShifts,
        isTrue,
      );
      expect(
        const AppUser(name: 'A', jobPosition: JobPosition.barMaintainer)
            .canWorkShifts,
        isFalse,
      );
      expect(const AppUser(name: 'A').canWorkShifts, isFalse);
    });

    test('el bar maintainer nunca entra en el horario', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(
            2,
            'Marta',
            Floor.plantaBaja,
            jobPosition: JobPosition.barMaintainer,
          ),
        ],
        specialDays: const {},
      );

      expect(shifts, isNotEmpty);
      expect(shifts.every((shift) => shift.userId == 1), isTrue);
      expect(
        shifts.every((shift) => shift.position != JobPosition.barMaintainer),
        isTrue,
      );
    });
  });

  group('puesto editable', () {
    test('copyWith cambia el puesto y recalcula la planta efectiva', () {
      const user = AppUser(
        id: 1,
        name: 'Ana',
        floor: Floor.terraza,
        jobPosition: JobPosition.camarero,
      );

      // Camarero -> manteni: se conserva la planta guardada, pero el turno
      // se asigna a planta baja.
      final maintenance = user.copyWith(jobPosition: JobPosition.manteni);
      expect(maintenance.jobPosition, JobPosition.manteni);
      expect(maintenance.floor, Floor.terraza);
      expect(maintenance.effectiveFloor, Floor.plantaBaja);

      // Manteni -> camarero: vuelve a mandar la planta guardada.
      final back = maintenance.copyWith(jobPosition: JobPosition.camarero);
      expect(back.jobPosition, JobPosition.camarero);
      expect(back.effectiveFloor, Floor.terraza);

      // También se puede dejar sin puesto.
      final cleared = user.copyWith(clearJobPosition: true);
      expect(cleared.jobPosition, isNull);
      expect(cleared.isMaintenance, isFalse);
    });

    test('solo reconoce los dos valores del catálogo', () {
      expect(JobPosition.fromDb('camarero'), JobPosition.camarero);
      expect(JobPosition.fromDb('manteni'), JobPosition.manteni);
      expect(JobPosition.fromDb('mantenimiento'), isNull);
      expect(JobPosition.fromDb(''), isNull);
      expect(JobPosition.fromDb(null), isNull);
    });

    test('el cambio de puesto se refleja en el horario generado', () {
      final month = DateTime(2026, 10);
      final base = _user(1, 'Ana', Floor.plantaBaja, opener: true);

      final asWaiter = ShiftGenerator.generateMonth(
        month: month,
        users: [base],
        specialDays: const {},
      );
      final asMaintenance = ShiftGenerator.generateMonth(
        month: month,
        users: [base.copyWith(jobPosition: JobPosition.manteni)],
        specialDays: const {},
      );

      expect(
        asWaiter.every((s) => s.position == JobPosition.camarero),
        isTrue,
      );
      expect(
        asMaintenance.every((s) => s.position == JobPosition.manteni),
        isTrue,
      );
      expect(
        asMaintenance.every((s) => s.positionName == 'Manteni'),
        isTrue,
      );
    });
  });

  group('planta editable', () {
    test('copyWith cambia la planta sin tocar el puesto', () {
      const user = AppUser(
        id: 1,
        name: 'Ana',
        floor: Floor.plantaBaja,
        jobPosition: JobPosition.camarero,
      );

      final karaoke = user.copyWith(floor: Floor.karaoke);
      expect(karaoke.floor, Floor.karaoke);
      expect(karaoke.jobPosition, JobPosition.camarero);
      expect(karaoke.effectiveFloor, Floor.karaoke);

      // Con manteni la planta guardada cambia, pero la efectiva sigue en baja.
      final maintenance = user.copyWith(
        jobPosition: JobPosition.manteni,
        floor: Floor.terraza,
      );
      expect(maintenance.floor, Floor.terraza);
      expect(maintenance.effectiveFloor, Floor.plantaBaja);
    });
  });

  group('foto de perfil', () {
    test('lee, normaliza y comparte la ruta del avatar', () {
      final user = AppUser.fromRow({
        'id': 3,
        'name': 'Ana',
        'surname': 'Pérez',
        'email': 'ana@favorita.local',
        'active': 1,
        'opener': 0,
        'must_change_password': 0,
        'working_days': '',
        'role': 'employee',
        'avatar_path': '  abc/123.jpg  ',
      });

      expect(user.avatarPath, 'abc/123.jpg');
      expect(AppUser.avatarPaths([user]), {3: 'abc/123.jpg'});
      expect(user.copyWith(clearAvatar: true).avatarPath, isNull);
    });

    test('trata una ruta vacía o nula como sin foto', () {
      Map<String, Object?> row(Object? avatar) => {
            'id': 4,
            'name': 'Luis',
            'surname': '',
            'email': 'luis@favorita.local',
            'active': 1,
            'opener': 0,
            'must_change_password': 0,
            'working_days': '',
            'role': 'employee',
            'avatar_path': avatar,
          };

      expect(AppUser.fromRow(row('   ')).avatarPath, isNull);
      expect(AppUser.fromRow(row(null)).avatarPath, isNull);
    });
  });

  group('duración y descansos', () {
    test('calcula la duración y el cruce de medianoche', () {
      expect(shiftDurationMinutes(16 * 60, 21 * 60), 300);
      expect(shiftDurationMinutes(21 * 60, 4 * 60), 420);
      expect(shiftDurationMinutes(16 * 60, 4 * 60), 720);
      expect(shiftDurationMinutes(16 * 60, 16 * 60), 0);
    });

    test('aplica los descansos solo si se entra antes de las 21:00', () {
      // Más de 8 h.
      expect(breakMinutesFor(startMin: 16 * 60, endMin: 4 * 60), 40);
      // Más de 6 h y hasta 8 h.
      expect(breakMinutesFor(startMin: 16 * 60, endMin: 0), 25);
      expect(breakMinutesFor(startMin: 16 * 60, endMin: 22 * 60), 0);
      // Entra a las 21:00 o después: sin descanso aunque dure 7 h.
      expect(breakMinutesFor(startMin: 21 * 60, endMin: 4 * 60), 0);
      // Entra antes de las 21:00 y trabaja 8 h: 25 min.
      expect(breakMinutesFor(startMin: 20 * 60, endMin: 4 * 60), 25);
    });

    test('descuenta el descanso de las horas trabajadas', () {
      expect(workedMinutesFor(startMin: 16 * 60, endMin: 4 * 60), 680);
      expect(workedMinutesFor(startMin: 16 * 60, endMin: 21 * 60), 300);
      expect(workedMinutesFor(startMin: 21 * 60, endMin: 4 * 60), 420);
    });
  });

  group('ShiftGenerator', () {
    test('reparte apertura y segundo turno y equilibra las horas', () {
      final employees = [
        _user(1, 'Ana', Floor.plantaBaja, opener: true),
        _user(2, 'Luis', Floor.plantaBaja, opener: true),
      ];

      // Octubre de 2026 tiene 10 noches de viernes/sábado.
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: employees,
        specialDays: const {},
      );

      expect(shifts.length, 20);
      expect(shifts.every((s) => s.status == ShiftStatus.draft), isTrue);
      expect(shifts.every((s) => s.note.isEmpty), isTrue);
      expect(shifts.every((s) => s.floor == Floor.plantaBaja), isTrue);
      expect(shifts.every((s) => s.position == JobPosition.camarero), isTrue);
      expect(shifts.every((s) => s.positionName == 'Camarero'), isTrue);

      for (final date in shifts.map((s) => s.date).toSet()) {
        final ofDay = shifts.where((s) => s.date == date).toList();
        expect(ofDay.length, 2);
        final starts = ofDay.map((s) => s.startMin).toSet();
        expect(starts, {16 * 60, 21 * 60});
        expect(ofDay.every((s) => s.breakMin == 0), isTrue);
      }

      final byEmployee = <int, int>{};
      for (final shift in shifts) {
        byEmployee[shift.userId] =
            (byEmployee[shift.userId] ?? 0) + shift.workedMinutes;
      }
      expect(byEmployee[1], byEmployee[2]);
      expect(byEmployee[1], 60 * 60); // 10 noches × 12 h / 2
    });

    test('con una sola persona en la planta cubre el turno completo', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [_user(1, 'Ana', Floor.karaoke, opener: true)],
        specialDays: const {},
      );

      expect(shifts.length, 10);
      expect(shifts.every((s) => s.startMin == 16 * 60), isTrue);
      expect(shifts.every((s) => s.endMin == 4 * 60), isTrue);
      expect(shifts.every((s) => s.breakMin == 40), isTrue);
      expect(shifts.every((s) => s.workedMinutes == 680), isTrue);
    });

    test('ignora empleados inactivos', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza, active: false),
        ],
        specialDays: const {},
      );

      expect(shifts, isNotEmpty);
      expect(shifts.every((s) => s.userId == 1), isTrue);
    });

    test('respeta los cierres y no genera aperturas extra', () {
      final employees = [
        _user(1, 'Ana', Floor.plantaBaja, opener: true),
        _user(2, 'Luis', Floor.plantaBaja, opener: true),
      ];
      final closed = SpecialDay('2026-10-02', open: false);
      final thursday = SpecialDay('2026-10-01', open: true);
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: employees,
        specialDays: {
          closed.date: closed,
          thursday.date: thursday,
        },
      );

      expect(shifts.any((s) => s.date == '2026-10-02'), isFalse);
      expect(shifts.any((s) => s.date == '2026-10-01'), isFalse);
      expect(shifts.length, 18); // 9 noches × 2 personas
    });

    test('equilibra tres personas en la misma planta', () {
      final employees = [
        _user(1, 'Ana', Floor.plantaBaja, opener: true),
        _user(2, 'Luis', Floor.plantaBaja, opener: true),
        _user(3, 'Marta', Floor.plantaBaja, opener: true),
      ];

      // Abril de 2027 tiene 9 noches: el reparto adaptativo iguala las horas.
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2027, 4),
        users: employees,
        specialDays: const {},
      );

      final byEmployee = <int, int>{};
      for (final shift in shifts) {
        byEmployee[shift.userId] =
            (byEmployee[shift.userId] ?? 0) + shift.workedMinutes;
      }
      expect(byEmployee.values.toSet().length, 1);
      expect(byEmployee[1], 57 * 60); // 9 noches × 19 h / 3
    });

    test('respeta los días que puede trabajar cada empleado', () {
      final employees = [
        // Ana solo trabaja los viernes; Luis, solo los sábados.
        _user(1, 'Ana', Floor.plantaBaja, opener: true, workingDays: {
          DateTime.friday,
        }),
        _user(2, 'Luis', Floor.plantaBaja, opener: true, workingDays: {
          DateTime.saturday,
        }),
      ];
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: employees,
        specialDays: const {},
      );

      for (final shift in shifts) {
        final weekday = DateTime.parse(shift.date).weekday;
        if (shift.userId == 1) expect(weekday, DateTime.friday);
        if (shift.userId == 2) expect(weekday, DateTime.saturday);
      }
      // Al no coincidir nunca, cada uno cubre su noche en solitario.
      expect(shifts.any((s) => s.userId == 1), isTrue);
      expect(shifts.any((s) => s.userId == 2), isTrue);
    });

    test('cada planta usa solo a su personal', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.karaoke, opener: true),
          _user(3, 'Marta', Floor.terraza, opener: true),
        ],
        specialDays: const {},
      );

      for (final shift in shifts) {
        expect(
            shift.floor,
            shift.userId == 1
                ? Floor.plantaBaja
                : shift.userId == 2
                    ? Floor.karaoke
                    : Floor.terraza);
      }
      expect(shifts.where((s) => s.floor == Floor.karaoke).length, 10);
    });

    test('manteni se agrupa en planta baja aunque tenga otra planta', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(
            1,
            'Ana',
            Floor.terraza,
            jobPosition: JobPosition.manteni,
            opener: true,
          ),
        ],
        specialDays: const {},
      );

      expect(shifts, isNotEmpty);
      expect(shifts.every((s) => s.floor == Floor.plantaBaja), isTrue);
      expect(shifts.every((s) => s.position == JobPosition.manteni), isTrue);
      expect(shifts.every((s) => s.positionName == 'Manteni'), isTrue);
    });

    test('solo los empleados con opener abren', () {
      final employees = [
        _user(1, 'Ana', Floor.plantaBaja, opener: true),
        _user(2, 'Luis', Floor.plantaBaja),
        _user(3, 'Marta', Floor.plantaBaja),
      ];
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: employees,
        specialDays: const {},
      );

      // Ana es la única que puede abrir: hace la apertura todas las noches y
      // nadie sin opener empieza a las 16:00.
      final openings = shifts.where((s) => s.startMin == 16 * 60);
      expect(openings, isNotEmpty);
      expect(openings.every((s) => s.userId == 1), isTrue);
      expect(shifts.any((s) => s.userId == 2), isTrue);
      expect(shifts.any((s) => s.userId == 3), isTrue);
    });

    test('sin opener disponible la planta no se programa', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Luis', Floor.plantaBaja),
          _user(2, 'Marta', Floor.plantaBaja),
        ],
        specialDays: const {},
      );

      expect(shifts, isEmpty);
    });

    test('una sola persona sin opener no abre', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [_user(1, 'Ana', Floor.karaoke)],
        specialDays: const {},
      );

      expect(shifts, isEmpty);
    });

    test('los viernes la terraza abre a las 21:00 con dos personas', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza),
        ],
        specialDays: const {},
      );

      final fridays = _datesOn(shifts, DateTime.friday);
      expect(fridays, isNotEmpty);
      for (final date in fridays) {
        final day = _day(shifts, date);
        expect(day.length, 2, reason: date);
        // La terraza no abre a las 16:00: todos entran a las 21:00.
        expect(_atOpening(day), 0, reason: date);
        expect(
          day.every((s) => s.startMin == ShiftGenerator.openingEnd),
          isTrue,
          reason: date,
        );
        expect(_atPeak(day), 2, reason: date);
      }
    });

    test('los viernes la terraza programa a todos los disponibles', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza),
          _user(3, 'Marta', Floor.terraza),
        ],
        specialDays: const {},
      );

      for (final date in _datesOn(shifts, DateTime.friday)) {
        final day = _day(shifts, date);
        expect(day.length, 3, reason: date);
        expect(
          day.every((s) => s.startMin == ShiftGenerator.openingEnd),
          isTrue,
          reason: date,
        );
        expect(_atPeak(day), greaterThanOrEqualTo(2), reason: date);
      }
    });

    test('la terraza tiene dos personas desde las 16:00 los sábados', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza, opener: true),
        ],
        specialDays: const {},
      );

      final saturdays = _datesOn(shifts, DateTime.saturday);
      expect(saturdays, isNotEmpty);
      for (final date in saturdays) {
        final day = _day(shifts, date);
        expect(day.length, 2, reason: date);
        expect(_atOpening(day), greaterThanOrEqualTo(2), reason: date);
        expect(_atPeak(day), greaterThanOrEqualTo(2), reason: date);
      }
    });

    test('la terraza cubre ambos tramos con tres personas', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza, opener: true),
          _user(3, 'Marta', Floor.terraza),
        ],
        specialDays: const {},
      );

      for (final date in _datesOn(shifts, DateTime.saturday)) {
        final day = _day(shifts, date);
        expect(day.length, 3, reason: date);
        expect(_atOpening(day), 2, reason: date);
        expect(_atPeak(day), 2, reason: date);
        // Un turno completo cubre la apertura y el segundo turno.
        expect(
          day
              .where((s) =>
                  s.startMin == ShiftGenerator.openingStart &&
                  s.endMin == ShiftGenerator.closingEnd)
              .length,
          1,
          reason: date,
        );
      }
    });

    test('la regla de dos personas solo aplica a la terraza', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
      );

      for (final date in _datesOn(shifts, DateTime.saturday)) {
        final day = _day(shifts, date);
        expect(_atOpening(day), 1, reason: date);
        expect(_atPeak(day), 1, reason: date);
      }
    });
  });

  group('configuración del horario', () {
    test('solo genera los días elegidos', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [_user(1, 'Ana', Floor.plantaBaja, opener: true)],
        specialDays: const {},
        config: const ShiftPlanConfig(weekdays: {DateTime.thursday}),
      );

      expect(shifts, isNotEmpty);
      expect(
        shifts.every(
          (s) => DateTime.parse(s.date).weekday == DateTime.thursday,
        ),
        isTrue,
      );
      expect(shifts.map((s) => s.date).toSet(), hasLength(5));
    });

    test('respeta las horas configuradas', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
        config: const ShiftPlanConfig(
          weekdays: {DateTime.friday},
          openingStart: 17 * 60,
          openingEnd: 22 * 60,
          closingEnd: 3 * 60,
        ),
      );

      expect(
        shifts.map((s) => (s.startMin, s.endMin)).toSet(),
        {(17 * 60, 22 * 60), (22 * 60, 3 * 60)},
      );
    });

    test('sin turnos completos no aparecen turnos de 12 h', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
          _user(3, 'Marta', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
        config: const ShiftPlanConfig(
          weekdays: {DateTime.saturday},
          allowFullShifts: false,
        ),
      );

      expect(shifts, isNotEmpty);
      expect(
        shifts.any(
          (s) =>
              s.startMin == ShiftGenerator.openingStart &&
              s.endMin == ShiftGenerator.closingEnd,
        ),
        isFalse,
      );
    });

    test('la regla de la terraza los viernes se puede desactivar', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.terraza, opener: true),
          _user(2, 'Luis', Floor.terraza, opener: true),
        ],
        specialDays: const {},
        config: const ShiftPlanConfig(
          weekdays: {DateTime.friday},
          terraceFridayLate: false,
          minimums: {Floor.terraza: FloorMinimums()},
        ),
      );

      final day = _day(shifts, shifts.first.date);
      expect(
        day.map((s) => s.startMin).toSet(),
        {ShiftGenerator.openingStart, ShiftGenerator.openingEnd},
      );
    });

    test('aplica los mínimos configurados por planta', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
          _user(3, 'Marta', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
        config: const ShiftPlanConfig(
          weekdays: {DateTime.saturday},
          minimums: {Floor.plantaBaja: FloorMinimums(open: 2, peak: 2)},
        ),
      );

      final day = _day(shifts, shifts.first.date);
      expect(
        day.where((s) => s.startMin == ShiftGenerator.openingStart).length,
        2,
      );
      expect(
        day.where((s) => s.endMin == ShiftGenerator.closingEnd).length,
        2,
      );
    });

    test('una configuración inválida no genera turnos', () {
      final users = [_user(1, 'Ana', Floor.plantaBaja, opener: true)];

      expect(
        ShiftGenerator.generateMonth(
          month: DateTime(2026, 10),
          users: users,
          specialDays: const {},
          config: const ShiftPlanConfig(weekdays: {}),
        ),
        isEmpty,
      );
      expect(
        ShiftGenerator.generateMonth(
          month: DateTime(2026, 10),
          users: users,
          specialDays: const {},
          config: const ShiftPlanConfig(
            openingStart: 22 * 60,
            openingEnd: 16 * 60,
          ),
        ),
        isEmpty,
      );
    });

    test('los valores por defecto son los históricos', () {
      const config = ShiftPlanConfig();

      expect(config.weekdays, {DateTime.friday, DateTime.saturday});
      expect(config.openingStart, 16 * 60);
      expect(config.openingEnd, 21 * 60);
      expect(config.closingEnd, 4 * 60);
      expect(config.allowFullShifts, isTrue);
      expect(config.terraceFridayLate, isTrue);
      expect(
        config.minimumsFor(Floor.terraza),
        const FloorMinimums(open: 2, peak: 2),
      );
      expect(config.minimumsFor(Floor.plantaBaja), const FloorMinimums());
      expect(config.weekdaysLabel, 'Vie, Sáb');
      expect(config.validationError, isNull);
    });

    test('la configuración se compara por valor', () {
      expect(const ShiftPlanConfig(), const ShiftPlanConfig());
      expect(
        const ShiftPlanConfig(),
        isNot(const ShiftPlanConfig(allowFullShifts: false)),
      );
      expect(
        const ShiftPlanConfig()
            .withMinimum(
              Floor.karaoke,
              const FloorMinimums(open: 2, peak: 1),
            )
            .minimumsFor(Floor.karaoke),
        const FloorMinimums(open: 2, peak: 1),
      );
    });
  });

  group('ShiftGenerator.generateDay', () {
    test('genera solo el día elegido aunque no sea día habitual', () {
      final wednesday = DateTime(2026, 10, 7);
      final shifts = ShiftGenerator.generateDay(
        day: wednesday,
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
      );

      expect(shifts, hasLength(2));
      expect(shifts.every((s) => s.date == '2026-10-07'), isTrue);
      expect(shifts.every((s) => s.status == ShiftStatus.draft), isTrue);
      expect(
        shifts.map((s) => s.startMin).toSet(),
        {ShiftGenerator.openingStart, ShiftGenerator.openingEnd},
      );
    });

    test('respeta los cierres y las aperturas excepcionales', () {
      final closed = DateTime(2026, 10, 7);
      final extraOpening = DateTime(2026, 10, 5); // lunes
      final users = [_user(1, 'Ana', Floor.plantaBaja, opener: true)];

      expect(
        ShiftGenerator.generateDay(
          day: closed,
          users: users,
          specialDays: {
            '2026-10-07': SpecialDay('2026-10-07', open: false),
          },
        ),
        isEmpty,
      );

      final shifts = ShiftGenerator.generateDay(
        day: extraOpening,
        users: users,
        specialDays: {
          '2026-10-05': SpecialDay('2026-10-05', open: true),
        },
      );
      expect(shifts, hasLength(1));
      expect(shifts.single.date, '2026-10-05');
    });

    test('equilibra con las horas ya asignadas en el mes', () {
      final day = DateTime(2026, 10, 7);
      final shifts = ShiftGenerator.generateDay(
        day: day,
        users: [
          _user(1, 'Ana', Floor.plantaBaja, opener: true),
          _user(2, 'Luis', Floor.plantaBaja, opener: true),
        ],
        specialDays: const {},
        existingMonthShifts: const [
          Shift(
            date: '2026-10-01',
            userId: 2,
            userName: 'Luis',
            position: JobPosition.camarero,
            positionName: 'Camarero',
            floor: Floor.plantaBaja,
            startMin: 16 * 60,
            endMin: 21 * 60,
            breakMin: 0,
          ),
        ],
      );

      // Luis ya acumula horas, así que el turno largo (21:00–04:00) va a Ana.
      final ana = shifts.singleWhere((s) => s.userId == 1);
      final luis = shifts.singleWhere((s) => s.userId == 2);
      expect(ana.startMin, ShiftGenerator.openingEnd);
      expect(ana.endMin, ShiftGenerator.closingEnd);
      expect(luis.startMin, ShiftGenerator.openingStart);
      expect(luis.endMin, ShiftGenerator.openingEnd);
    });

    test('no genera sin usuarios con puesto ni sin opener', () {
      final day = DateTime(2026, 10, 7);

      expect(
        ShiftGenerator.generateDay(
          day: day,
          users: const [AppUser(id: 1, name: 'Ana', floor: Floor.karaoke)],
          specialDays: const {},
        ),
        isEmpty,
      );
      expect(
        ShiftGenerator.generateDay(
          day: day,
          users: [_user(1, 'Ana', Floor.karaoke)],
          specialDays: const {},
        ),
        isEmpty,
      );
    });
  });

  group('excepciones del calendario', () {
    final users = [
      _user(
        1,
        'Ana',
        Floor.plantaBaja,
        opener: true,
        workingDays: {DateTime.friday},
      ),
      _user(
        2,
        'Luis',
        Floor.plantaBaja,
        opener: true,
        workingDays: {DateTime.saturday},
      ),
    ];

    test('en un día de excepción toda la plantilla puede trabajar', () {
      final monday = DateTime(2026, 10, 5);

      // Sin excepción, ninguno de los dos trabaja ese lunes.
      expect(
        ShiftGenerator.generateDay(
          day: monday,
          users: users,
          specialDays: const {},
        ),
        isEmpty,
      );

      final shifts = ShiftGenerator.generateDay(
        day: monday,
        users: users,
        specialDays: {
          '2026-10-05': SpecialDay('2026-10-05', open: true),
        },
      );

      expect(shifts, hasLength(2));
      expect(shifts.map((s) => s.userId).toSet(), {1, 2});
    });

    test('la excepción también aplica al generar el mes', () {
      final shifts = ShiftGenerator.generateMonth(
        month: DateTime(2026, 10),
        users: users,
        specialDays: {
          '2026-10-02': SpecialDay('2026-10-02', open: true),
        },
        config: const ShiftPlanConfig(weekdays: {DateTime.friday}),
      );

      // El viernes de excepción trabajan Ana y Luis.
      final exceptionDay = _day(shifts, '2026-10-02');
      expect(exceptionDay.map((s) => s.userId).toSet(), {1, 2});

      // El resto de viernes sigue solo con Ana.
      final otherFriday = _day(shifts, '2026-10-09');
      expect(otherFriday, isNotEmpty);
      expect(otherFriday.every((s) => s.userId == 1), isTrue);
    });
  });

  group('inicio del turno del día', () {
    test('usa la entrada más temprana y nombra a quienes entran a esa hora',
        () {
      final start = DayShiftStart.fromShifts([
        _shift(userId: 2, userName: 'Luis', startMin: 21 * 60),
        _shift(userId: 1, userName: 'Ana', startMin: 17 * 60),
        _shift(userId: 3, userName: 'Marta', startMin: 17 * 60),
      ]);

      expect(start, isNotNull);
      expect(start!.startMin, 17 * 60);
      expect(start.timeLabel, '17:00');
      expect(start.workerNames, ['Ana', 'Marta']);
      expect(start.workersLabel, 'Ana, Marta');
    });

    test('la madrugada se ordena después de la noche', () {
      final start = DayShiftStart.fromShifts([
        _shift(userName: 'Luis', startMin: 2 * 60),
        _shift(userName: 'Ana', startMin: 23 * 60),
      ]);

      expect(start!.startMin, 23 * 60);
      expect(start.workerNames, ['Ana']);
    });

    test('sin turnos no hay inicio del día', () {
      expect(DayShiftStart.fromShifts(const []), isNull);
    });

    test('refleja una entrada modificada a mano', () {
      // El generador propuso las 16:00, pero el administrador la movió.
      final start = DayShiftStart.fromShifts([
        _shift(userName: 'Ana', startMin: 18 * 60 + 30),
        _shift(userName: 'Luis', startMin: 21 * 60),
      ]);

      expect(start!.startMin, 18 * 60 + 30);
      expect(start.timeLabel, '18:30');
      expect(start.workerNames, ['Ana']);
    });

    test('el eje de servicio lleva la madrugada al final', () {
      expect(serviceAxisMinute(15 * 60), 15 * 60);
      expect(serviceAxisMinute(12 * 60), 12 * 60);
      expect(serviceAxisMinute(2 * 60), 26 * 60);
    });
  });

  group('planta por defecto para una lista', () {
    test('usa la planta del turno activo aunque cruce medianoche', () {
      final user = _user(1, 'Ana', Floor.terraza);
      final shifts = [
        _shift(
          userId: 1,
          floor: Floor.karaoke,
          startMin: 17 * 60,
          endMin: 2 * 60,
          status: ShiftStatus.published,
        ),
      ];

      final now = DateTime(2026, 10, 10, 0, 30);
      expect(activeShiftAt(shifts, now, userId: 1)?.floor, Floor.karaoke);
      expect(
        defaultFloorForList(user: user, shifts: shifts, now: now),
        Floor.karaoke,
      );
    });

    test('fuera de turno usa la planta habitual del perfil', () {
      final user = _user(1, 'Ana', Floor.terraza);
      final shifts = [
        _shift(
          userId: 1,
          floor: Floor.karaoke,
          status: ShiftStatus.published,
        ),
      ];

      expect(
        defaultFloorForList(
          user: user,
          shifts: shifts,
          now: DateTime(2026, 10, 9, 12),
        ),
        Floor.terraza,
      );
    });

    test('ignora los turnos en borrador y los de otros usuarios', () {
      final user = _user(1, 'Ana', Floor.terraza);
      final shifts = [
        _shift(userId: 1, floor: Floor.karaoke, status: ShiftStatus.draft),
        _shift(userId: 2, floor: Floor.karaoke, status: ShiftStatus.published),
      ];

      expect(
        activeShiftAt(
          shifts,
          DateTime(2026, 10, 9, 18),
          userId: 1,
        ),
        isNull,
      );
      expect(
        defaultFloorForList(
          user: user,
          shifts: shifts,
          now: DateTime(2026, 10, 9, 18),
        ),
        Floor.terraza,
      );
    });

    test('con turnos solapados se queda con el que entró más tarde', () {
      final shifts = [
        _shift(
          userId: 1,
          floor: Floor.plantaBaja,
          startMin: 17 * 60,
          endMin: 2 * 60,
          status: ShiftStatus.confirmed,
        ),
        _shift(
          userId: 1,
          floor: Floor.karaoke,
          startMin: 0,
          endMin: 4 * 60,
          status: ShiftStatus.confirmed,
        ),
      ];

      expect(
        activeShiftAt(
          shifts,
          DateTime(2026, 10, 10, 1),
          userId: 1,
        )?.floor,
        Floor.karaoke,
      );
    });
  });
}
