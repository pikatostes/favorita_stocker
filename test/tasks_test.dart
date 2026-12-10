import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/tasks.dart';

Map<String, Object?> _row({
  bool routine = false,
  String routineDays = '',
  String? dueDate,
  String status = 'pendiente',
  String? completedAt,
}) =>
    {
      'id': 7,
      'title': 'Reponer botellines',
      'details': 'Planta baja',
      'is_routine': routine,
      'routine_days': routineDays,
      'role_key': 'bar_maintainer',
      'role_name': 'Bar maintainer',
      'priority': 'alta',
      'status': status,
      'due_date': dueDate,
      'created_by': 3,
      'creator_name': 'Alejandro',
      'creator_surname': 'Ruiz',
      'created_at': '2026-12-02T10:00:00Z',
      'completed_at': completedAt,
    };

const _assignee = TaskAssignee(
  userId: 5,
  name: 'Lucía',
  jobPosition: JobPosition.barMaintainer,
);

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('bar_maintainer existe como puesto y como rol de acceso', () {
    expect(
      JobPosition.fromDb('bar_maintainer'),
      JobPosition.barMaintainer,
    );
    expect(
      UserRole.fromDb('bar_maintainer'),
      UserRole.barMaintainer,
    );
    expect(
      const AppUser(
        name: 'Ana',
        jobPosition: JobPosition.barMaintainer,
      ).canManageTasks,
      isTrue,
    );
    expect(
      const AppUser(name: 'Ana', role: UserRole.barMaintainer).canManageTasks,
      isTrue,
    );
  });

  test('los días de rutina se leen y se serializan en orden', () {
    expect(parseRoutineDays('5,1,3'), {1, 3, 5});
    expect(parseRoutineDays(''), isEmpty);
    expect(parseRoutineDays(null), isEmpty);
    expect(parseRoutineDays('1,8,x'), {1});
    expect(formatRoutineDays({7, 1, 5}), '1,5,7');
  });

  test('BarTask.fromRow conserva la tarea, el rol y las personas', () {
    final task = BarTask.fromRow(
      _row(
        routine: true,
        routineDays: '1,5',
        dueDate: '2026-12-10',
        status: 'en_proceso',
      ),
      assignees: const [_assignee],
    );

    expect(task.id, 7);
    expect(task.title, 'Reponer botellines');
    expect(task.isRoutine, isTrue);
    expect(task.routineDays, {1, 5});
    expect(task.role, JobPosition.barMaintainer);
    expect(task.priority, TaskPriority.high);
    expect(task.status, TaskStatus.inProgress);
    expect(task.createdByName, 'Alejandro Ruiz');
    expect(task.assignedUserIds, [5]);
    expect(task.isAssignedTo(5), isTrue);
    expect(task.isAssignedTo(9), isFalse);
    expect(task.dueDateLabel, 'Jue 10 dic');
    expect(task.routineDaysLabel, 'Lun, Vie');
  });

  test('una tarea venció si su fecha es anterior a hoy y sigue abierta', () {
    final task = BarTask.fromRow(
      _row(dueDate: '2026-12-01'),
      assignees: const [_assignee],
    );

    expect(task.isOverdue(DateTime(2026, 12, 2)), isTrue);
    expect(task.isOverdue(DateTime(2026, 12, 1)), isFalse);
    expect(
      task.copyWith(status: TaskStatus.done).isOverdue(DateTime(2026, 12, 2)),
      isFalse,
    );
  });

  test('una tarea se programa por rutina o por fecha límite', () {
    final today = DateTime(2026, 12, 2); // miércoles
    BarTask task({
      bool routine = false,
      Set<int> days = const {},
      String? dueDate,
    }) =>
        BarTask(
          title: 'Tarea',
          role: JobPosition.barMaintainer,
          isRoutine: routine,
          routineDays: days,
          dueDate: dueDate,
          createdAt: today,
        );

    final routineToday = task(routine: true, days: {3});
    final routineOtherDay = task(routine: true, days: {1, 5});
    final dueToday = task(dueDate: '2026-12-02');
    final dueTomorrow = task(dueDate: '2026-12-03');

    expect(routineToday.isRoutineOn(today), isTrue);
    expect(routineToday.isScheduledFor(today), isTrue);
    expect(routineOtherDay.isScheduledFor(today), isFalse);
    expect(dueToday.isDueOn(today), isTrue);
    expect(dueToday.isScheduledFor(today), isTrue);
    expect(dueTomorrow.isScheduledFor(today), isFalse);
  });

  test('una rutinaria solo está completada el día en que se marcó', () {
    final monday = DateTime(2026, 12, 7, 10);
    final task = BarTask(
      title: 'Reponer botellines',
      role: JobPosition.barMaintainer,
      isRoutine: true,
      routineDays: {1, 2, 3, 4, 5, 6, 7},
      status: TaskStatus.done,
      completedAt: monday,
      createdAt: DateTime(2026, 12, 1),
    );

    expect(task.statusOn(monday), TaskStatus.done);
    expect(task.isDoneOn(monday), isTrue);
    expect(task.statusOn(DateTime(2026, 12, 8)), TaskStatus.pending);
    expect(task.isDoneOn(DateTime(2026, 12, 8)), isFalse);

    // Las tareas puntuales conservan su estado aunque pase el día.
    final oneOff = task.copyWith(isRoutine: false, routineDays: const {});
    expect(oneOff.statusOn(DateTime(2026, 12, 8)), TaskStatus.done);
  });

  test('una tarea necesita título, personas y día si es rutinaria', () {
    final base = BarTask(
      title: 'Limpiar tiradores',
      role: JobPosition.camarero,
      assignees: const [
        TaskAssignee(userId: 2, name: 'Carmen'),
      ],
      createdAt: DateTime(2026, 12, 2),
    );

    expect(base.validationError, isNull);
    expect(
      base.copyWith(title: ' ').validationError,
      'El título es obligatorio.',
    );
    expect(
      base.copyWith(assignees: const []).validationError,
      'Asigna la tarea al menos a una persona.',
    );
    expect(
      base.copyWith(isRoutine: true, routineDays: const {}).validationError,
      'Elige al menos un día para la rutina.',
    );
    expect(
      base.copyWith(isRoutine: true, routineDays: {2, 4}).validationError,
      isNull,
    );
  });
}
