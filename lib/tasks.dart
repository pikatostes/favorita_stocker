import 'formats.dart';
import 'schedule.dart';
import 'shifts.dart';

/// Letras de los días de la semana en el orden del local: L M X J V S D.
const List<String> taskWeekdayLetters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

/// Prioridad de una tarea. Los valores de [db] coinciden con el `check` de
/// `public.tasks.priority`.
enum TaskPriority {
  low('baja', 'Baja'),
  normal('normal', 'Normal'),
  high('alta', 'Alta');

  const TaskPriority(this.db, this.label);

  final String db;
  final String label;

  static TaskPriority fromDb(String? value) => values.firstWhere(
        (priority) => priority.db == value,
        orElse: () => TaskPriority.normal,
      );
}

/// Estado de seguimiento de una tarea.
enum TaskStatus {
  pending('pendiente', 'Pendiente'),
  inProgress('en_proceso', 'En proceso'),
  done('completada', 'Completada');

  const TaskStatus(this.db, this.label);

  final String db;
  final String label;

  bool get isDone => this == TaskStatus.done;

  static TaskStatus fromDb(String? value) => values.firstWhere(
        (status) => status.db == value,
        orElse: () => TaskStatus.pending,
      );
}

/// Persona asignada a una tarea. Llega ya resuelta desde
/// `task_assignment_view` para pintar avatares y nombres sin consultas extra.
class TaskAssignee {
  final int userId;
  final String name;
  final String? avatarPath;
  final JobPosition? jobPosition;

  const TaskAssignee({
    required this.userId,
    required this.name,
    this.avatarPath,
    this.jobPosition,
  });

  factory TaskAssignee.fromRow(Map<String, Object?> row) {
    final name = (row['user_name'] as String?) ?? '';
    final surname = (row['user_surname'] as String?) ?? '';
    final avatar = (row['avatar_path'] as String?)?.trim();
    return TaskAssignee(
      userId: (row['user_id'] as int?) ?? 0,
      name: [name.trim(), surname.trim()]
          .where((part) => part.isNotEmpty)
          .join(' '),
      avatarPath: avatar == null || avatar.isEmpty ? null : avatar,
      jobPosition: JobPosition.fromDb(row['job_position'] as String?),
    );
  }
}

/// Tarea del local.
///
/// Se asigna a un rol ([role]) y a una o varias personas de ese rol
/// ([assignees]). Las tareas rutinarias ([isRoutine]) se repiten los días de
/// [routineDays] (1 = lunes … 7 = domingo).
class BarTask {
  final int? id;
  final String title;
  final String details;
  final bool isRoutine;
  final Set<int> routineDays;
  final JobPosition role;
  final TaskPriority priority;
  final TaskStatus status;
  final String? dueDate;
  final int? createdBy;
  final String createdByName;
  final List<TaskAssignee> assignees;
  final DateTime createdAt;
  final DateTime? completedAt;

  const BarTask({
    this.id,
    required this.title,
    this.details = '',
    this.isRoutine = false,
    this.routineDays = const {},
    required this.role,
    this.priority = TaskPriority.normal,
    this.status = TaskStatus.pending,
    this.dueDate,
    this.createdBy,
    this.createdByName = '',
    this.assignees = const [],
    required this.createdAt,
    this.completedAt,
  });

  factory BarTask.fromRow(
    Map<String, Object?> row, {
    List<TaskAssignee> assignees = const [],
  }) {
    final created = DateTime.tryParse((row['created_at'] as String?) ?? '');
    final completed = DateTime.tryParse((row['completed_at'] as String?) ?? '');
    final creator = (row['creator_name'] as String?) ?? '';
    final creatorSurname = (row['creator_surname'] as String?) ?? '';
    final due = (row['due_date'] as String?)?.trim();
    final role = JobPosition.fromDb(row['role_key'] as String?);

    return BarTask(
      id: row['id'] as int?,
      title: (row['title'] as String?) ?? '',
      details: (row['details'] as String?) ?? '',
      isRoutine: row['is_routine'] == true || row['is_routine'] == 1,
      routineDays: parseRoutineDays(row['routine_days']),
      role: role ?? JobPosition.camarero,
      priority: TaskPriority.fromDb(row['priority'] as String?),
      status: TaskStatus.fromDb(row['status'] as String?),
      dueDate: due == null || due.isEmpty ? null : due,
      createdBy: row['created_by'] as int?,
      createdByName: [creator.trim(), creatorSurname.trim()]
          .where((part) => part.isNotEmpty)
          .join(' '),
      assignees: List.unmodifiable(assignees),
      createdAt: created?.toLocal() ?? DateTime.now(),
      completedAt: completed?.toLocal(),
    );
  }

  List<int> get assignedUserIds => [
        for (final assignee in assignees) assignee.userId,
      ];

  bool isAssignedTo(int? userId) =>
      userId != null && assignedUserIds.contains(userId);

  String get routineDaysLabel {
    if (!isRoutine || routineDays.isEmpty) return 'Sin rutina';
    final sorted = routineDays.toList()..sort();
    return sorted.map(weekdayShort).join(', ');
  }

  /// Fecha límite para usar dentro de una frase: «jue 10 dic».
  String? get dueDateLabel =>
      dueDate == null ? null : formatShortDateIso(dueDate!).toLowerCase();

  /// La rutina está programada para el día indicado (1 = lunes … 7 = domingo).
  bool isRoutineOn(DateTime day) =>
      isRoutine && routineDays.contains(day.weekday);

  /// Día local en que se completó la tarea, si se conoce.
  DateTime? get completedDay {
    final done = completedAt;
    return done == null ? null : DateTime(done.year, done.month, done.day);
  }

  /// Estado efectivo de la tarea en [day].
  ///
  /// Las rutinarias se repiten cada día de la semana, así que la marca de
  /// «completada» solo vale para el día en que se hizo: si se completó otro
  /// día, para [day] vuelve a estar pendiente.
  TaskStatus statusOn(DateTime day) {
    if (!isRoutine || !status.isDone) return status;
    final done = completedDay;
    if (done == null) return status;
    final target = DateTime(day.year, day.month, day.day);
    return done == target ? status : TaskStatus.pending;
  }

  /// La tarea está completada para [day].
  bool isDoneOn(DateTime day) => statusOn(day).isDone;

  /// La fecha límite cae en el día indicado.
  bool isDueOn(DateTime day) => dueDate == Schedule.fmt(day);

  /// Aparece en el resumen del día: por rutina o por fecha límite.
  bool isScheduledFor(DateTime day) => isRoutineOn(day) || isDueOn(day);

  bool isOverdue(DateTime now) {
    if (status.isDone || dueDate == null) return false;
    final due = DateTime.tryParse(dueDate!);
    if (due == null) return false;
    final today = DateTime(now.year, now.month, now.day);
    return due.isBefore(today);
  }

  String? get validationError {
    if (title.trim().isEmpty) return 'El título es obligatorio.';
    if (isRoutine && routineDays.isEmpty) {
      return 'Elige al menos un día para la rutina.';
    }
    if (assignees.isEmpty) {
      return 'Asigna la tarea al menos a una persona.';
    }
    return null;
  }

  BarTask copyWith({
    int? id,
    String? title,
    String? details,
    bool? isRoutine,
    Set<int>? routineDays,
    JobPosition? role,
    TaskPriority? priority,
    TaskStatus? status,
    String? dueDate,
    bool clearDueDate = false,
    int? createdBy,
    String? createdByName,
    List<TaskAssignee>? assignees,
    DateTime? createdAt,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) =>
      BarTask(
        id: id ?? this.id,
        title: title ?? this.title,
        details: details ?? this.details,
        isRoutine: isRoutine ?? this.isRoutine,
        routineDays: routineDays ?? this.routineDays,
        role: role ?? this.role,
        priority: priority ?? this.priority,
        status: status ?? this.status,
        dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
        createdBy: createdBy ?? this.createdBy,
        createdByName: createdByName ?? this.createdByName,
        assignees: assignees ?? this.assignees,
        createdAt: createdAt ?? this.createdAt,
        completedAt:
            clearCompletedAt ? null : (completedAt ?? this.completedAt),
      );
}

/// Días de rutina guardados como "1,3,5". Un valor vacío o nulo no restringe
/// ningún día (solo tiene sentido cuando la tarea no es rutinaria).
Set<int> parseRoutineDays(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return const {};
  final days = <int>{};
  for (final part in raw.split(',')) {
    final day = int.tryParse(part.trim());
    if (day != null && day >= DateTime.monday && day <= DateTime.sunday) {
      days.add(day);
    }
  }
  return days;
}

/// Serializa los días de rutina a "1,3,5" (vacío si no hay ninguno).
String formatRoutineDays(Set<int> days) {
  final sorted = days
      .where((day) => day >= DateTime.monday && day <= DateTime.sunday)
      .toList()
    ..sort();
  return sorted.join(',');
}
