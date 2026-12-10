import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../tasks.dart';
import '../../../widgets/app_ui.dart';

/// Resumen de las tareas del día para los bar_maintainers.
///
/// Muestra las tareas rutinarias que tocan hoy y las que tienen fecha límite
/// hoy. Se carga aparte del resto del panel para que un fallo del listado no
/// rompa el Inicio, igual que [IncidentsCard].
class MaintainerTasksCard extends StatefulWidget {
  /// Abre la pestaña Tareas. Si falta, la tarjeta se muestra sin el acceso.
  final VoidCallback? onOpenTasks;

  /// Fecha de referencia; por defecto, hoy. Se inyecta en las pruebas.
  final DateTime? now;

  /// Carga alternativa para las pruebas.
  final Future<List<BarTask>> Function()? loadTasks;

  const MaintainerTasksCard({
    super.key,
    this.onOpenTasks,
    this.now,
    this.loadTasks,
  });

  @override
  State<MaintainerTasksCard> createState() => _MaintainerTasksCardState();
}

class _MaintainerTasksCardState extends State<MaintainerTasksCard> {
  static const _maxVisible = 5;

  late Future<List<BarTask>> _future = _load();
  late final VoidCallback _stopWatching;

  Future<List<BarTask>> _load() => widget.loadTasks?.call() ?? Db.i.tasks();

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
      const {'tasks', 'task_assignment', 'profiles', 'job_position'},
      _reload,
    );
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  DateTime get _today => DateUtils.dateOnly(widget.now ?? DateTime.now());

  List<BarTask> _tasksForToday(List<BarTask> all) {
    final today = _today;
    final tasks = [
      for (final task in all)
        if (task.isScheduledFor(today)) task,
    ];
    tasks.sort((a, b) {
      final status = _statusRank(a.statusOn(today))
          .compareTo(_statusRank(b.statusOn(today)));
      if (status != 0) return status;
      final priority = b.priority.index.compareTo(a.priority.index);
      if (priority != 0) return priority;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return tasks;
  }

  static int _statusRank(TaskStatus status) => switch (status) {
        TaskStatus.inProgress => 0,
        TaskStatus.pending => 1,
        TaskStatus.done => 2,
      };

  static AppTone _statusTone(TaskStatus status) => switch (status) {
        TaskStatus.pending => AppTone.warning,
        TaskStatus.inProgress => AppTone.info,
        TaskStatus.done => AppTone.success,
      };

  Widget _taskRow(BarTask task, DateTime today) {
    final theme = Theme.of(context);
    final routine = task.isRoutineOn(today);
    final effective = task.statusOn(today);
    final assignees = task.assignees
        .map((assignee) => assignee.name.trim())
        .where((name) => name.isNotEmpty)
        .join(', ');
    final detail = [
      routine ? 'Rutinaria' : 'Para hoy',
      assignees.isEmpty ? task.role.label : assignees,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            routine ? Icons.repeat : Icons.event_outlined,
            size: 18,
            color: task.priority == TaskPriority.high
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    decoration:
                        effective.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          StatusPill(
            label: effective.label,
            tone: _statusTone(effective),
            dense: true,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<BarTask>>(
        future: _future,
        builder: (context, snapshot) {
          // Información secundaria: si falla o aún no ha cargado, no se pinta
          // una tarjeta rota en el panel.
          if (!snapshot.hasData) return const SizedBox.shrink();

          final today = _today;
          final tasks = _tasksForToday(snapshot.data!);
          final visible = tasks.take(_maxVisible).toList(growable: false);
          final routineCount =
              tasks.where((task) => task.isRoutineOn(today)).length;
          final dueCount = tasks
              .where((task) => !task.isRoutineOn(today) && task.isDueOn(today))
              .length;
          final summary = [
            if (routineCount > 0)
              '$routineCount rutinaria${routineCount == 1 ? '' : 's'}',
            if (dueCount > 0) '$dueCount con fecha de hoy',
          ].join(' · ');

          return AppSectionCard(
            margin: const EdgeInsets.only(bottom: AppSpacing.lg),
            icon: Icons.checklist_outlined,
            title: 'Tareas de hoy',
            trailing: widget.onOpenTasks == null
                ? null
                : TextButton.icon(
                    onPressed: widget.onOpenTasks,
                    icon: const Icon(Icons.arrow_forward, size: 17),
                    label: const Text('Ver tareas'),
                  ),
            children: [
              if (tasks.isEmpty)
                const MutedText(
                  'No hay tareas rutinarias ni con fecha de hoy.',
                )
              else ...[
                if (summary.isNotEmpty) ...[
                  MutedText(summary),
                  const SizedBox(height: AppSpacing.sm),
                ],
                for (final task in visible) _taskRow(task, today),
                if (tasks.length > visible.length) ...[
                  const SizedBox(height: AppSpacing.sm),
                  MutedText(
                    '${tasks.length - visible.length} tarea'
                    '${tasks.length - visible.length == 1 ? '' : 's'} más. '
                    'Abre Tareas para verlas todas.',
                  ),
                ],
              ],
            ],
          );
        },
      );
}
