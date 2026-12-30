import 'package:flutter/material.dart';

import '../app_design.dart';
import '../auth_controller.dart';
import '../db.dart';
import '../formats.dart';
import '../notifications/notice_navigation.dart';
import '../schedule.dart';
import '../shifts.dart';
import '../tasks.dart';
import '../widgets/app_ui.dart';
import '../widgets/cartoon_border.dart';
import '../widgets/user_avatar.dart';

/// Pantalla de tareas del local.
///
/// El administrador y bar_maintainer ven todas las tareas y pueden crearlas,
/// editarlas o borrarlas. El resto del equipo ve las que tiene asignadas y
/// puede cambiar su estado.
class TasksScreen extends StatefulWidget {
  /// Aviso de tarea que debe resaltar y mostrar su tarjeta al entrar.
  final NoticeTarget? notice;

  /// Carga y cuenta alternativas para las pruebas.
  final Future<TasksData> Function()? load;
  final AppUser? user;

  const TasksScreen({super.key, this.notice, this.load, this.user});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

typedef TasksData = ({List<BarTask> tasks, List<AppUser> users});

class _TasksScreenState extends State<TasksScreen> {
  TaskStatus? _status;
  JobPosition? _role;
  late Future<TasksData> _future = _load();
  late final VoidCallback _stopWatching;
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _taskKeys = {};
  int? _highlightTaskId;
  int _lastNoticeSeq = 0;
  int _scrolledSeq = 0;

  AppUser? get _currentUser => widget.user ?? AuthController.i.user;
  bool get _canManage => _currentUser?.canManageTasks == true;
  DateTime get _today => DateUtils.dateOnly(DateTime.now());

  Future<TasksData> _load() async {
    final load = widget.load;
    if (load != null) return load();
    final tasksFuture = Db.i.tasks();
    final usersFuture = Db.i.users();
    final tasks = await tasksFuture;
    final users = await usersFuture;
    return (tasks: tasks, users: users);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _refresh() async {
    Db.i.invalidateCache(const {'tasks', 'task_assignment'});
    final future = _load();
    setState(() {
      _future = future;
    });
    await future;
  }

  @override
  void initState() {
    super.initState();
    _stopWatching = Db.i.watchTables(
      const {'tasks', 'task_assignment', 'profiles', 'job_position'},
      _reload,
    );
    _applyNotice(widget.notice, initial: true);
  }

  @override
  void didUpdateWidget(covariant TasksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notice?.seq != oldWidget.notice?.seq) {
      _applyNotice(widget.notice);
    }
  }

  /// Limpia los filtros para que la tarea del aviso no quede oculta y la
  /// resalta; el desplazamiento se hace cuando la lista ya está construida.
  void _applyNotice(NoticeTarget? notice, {bool initial = false}) {
    if (notice == null ||
        notice.area != NoticeArea.tasks ||
        notice.seq == _lastNoticeSeq) {
      return;
    }
    _lastNoticeSeq = notice.seq;
    if (initial) {
      _status = null;
      _role = null;
      _highlightTaskId = notice.taskId;
      return;
    }
    setState(() {
      _status = null;
      _role = null;
      _highlightTaskId = notice.taskId;
    });
  }

  /// Desplaza la lista hasta la tarea resaltada una sola vez por aviso.
  void _scheduleScrollToHighlight() {
    final id = _highlightTaskId;
    if (id == null || _scrolledSeq == _lastNoticeSeq) return;
    _scrolledSeq = _lastNoticeSeq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _taskKeys[id]?.currentContext;
      if (context == null) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    });
  }

  @override
  void dispose() {
    _stopWatching();
    _scrollController.dispose();
    super.dispose();
  }

  List<BarTask> _visibleTasks(List<BarTask> tasks, {bool anyStatus = false}) {
    var visible = tasks;
    if (!_canManage) {
      final current = _currentUser;
      visible = [
        for (final task in visible)
          if (task.isAssignedTo(current?.id)) task,
      ];
    }
    if (_status != null && !anyStatus) {
      visible = [
        for (final task in visible)
          if (task.statusOn(_today) == _status) task,
      ];
    }
    if (_role != null) {
      visible = [
        for (final task in visible)
          if (task.role == _role) task,
      ];
    }
    return visible;
  }

  Future<void> _openForm(List<AppUser> users, [BarTask? task]) async {
    final result = await showDialog<BarTask>(
      context: context,
      builder: (_) => _TaskDialog(task: task, users: users),
    );
    if (result == null || !mounted) return;
    try {
      await Db.i.saveTask(result);
      if (!mounted) return;
      showAppSnack(
        context,
        task == null ? 'Tarea creada.' : 'Tarea actualizada.',
        tone: AppTone.success,
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  Future<void> _delete(BarTask task) async {
    final id = task.id;
    if (id == null) return;
    final ok = await showConfirmDialog(
      context,
      title: 'Borrar tarea',
      message: '¿Quieres borrar «${task.title}»?',
      confirmLabel: 'Borrar',
    );
    if (!ok || !mounted) return;
    try {
      await Db.i.deleteTask(id);
      if (!mounted) return;
      showAppSnack(context, 'Tarea borrada.', tone: AppTone.success);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  Future<void> _changeStatus(BarTask task, TaskStatus status) async {
    final id = task.id;
    if (id == null || task.statusOn(_today) == status) return;
    try {
      await Db.i.setTaskStatus(id, status);
      if (!mounted) return;
      showAppSnack(context, 'Estado actualizado.', tone: AppTone.success);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  /// Filtros rápidos por estado, con su contador, y por rol.
  ///
  /// Los contadores respetan el rol elegido pero no el estado: así se ve
  /// cuántas hay en los demás antes de cambiar. En la barra lateral los chips
  /// ocupan varias líneas; en móvil van en un carril horizontal.
  Widget _filters(List<BarTask> tasks, {bool sidebar = false}) {
    final inRole = _visibleTasks(tasks, anyStatus: true);
    final scheme = Theme.of(context).colorScheme;

    Widget statusChip(TaskStatus? status, String label) {
      final selected = _status == status;
      final count = status == null
          ? inRole.length
          : inRole.where((task) => task.statusOn(_today) == status).length;
      return ChoiceChip(
        key: ValueKey('task-status-${status?.db ?? 'todas'}'),
        showCheckmark: false,
        avatar: status == null
            ? null
            : Icon(
                _TaskCard._statusIcon(status),
                size: 16,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
        label: Text('$label $count'),
        selected: selected,
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
        ),
        // Tocar el estado elegido quita el filtro.
        onSelected: (_) => setState(() => _status = selected ? null : status),
      );
    }

    final statuses = [
      statusChip(null, 'Todas'),
      statusChip(TaskStatus.pending, 'Pendientes'),
      statusChip(TaskStatus.inProgress, 'En proceso'),
      statusChip(TaskStatus.done, 'Completadas'),
    ];
    final role = _roleFilter(scheme);

    if (sidebar) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: statuses,
              ),
              const SizedBox(height: AppSpacing.sm),
              role,
            ],
          ),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          role,
          for (final chip in statuses) ...[
            const SizedBox(width: AppSpacing.sm),
            chip,
          ],
        ],
      ),
    );
  }

  Widget _roleFilter(ColorScheme scheme) => MenuAnchor(
        menuChildren: [
          for (final role in [null, ...JobPosition.values])
            MenuItemButton(
              leadingIcon: Icon(
                Icons.check,
                size: 18,
                color: role == _role ? null : Colors.transparent,
              ),
              onPressed: () => setState(() => _role = role),
              child: Text(role?.label ?? 'Todos los roles'),
            ),
        ],
        builder: (_, menu, __) => ChoiceChip(
          key: const ValueKey('task-role'),
          showCheckmark: false,
          tooltip: 'Filtrar por rol destinatario',
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_role?.label ?? 'Rol'),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
          selected: _role != null,
          side: BorderSide(
            color: _role != null ? scheme.primary : scheme.outlineVariant,
          ),
          onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
        ),
      );

  Widget _pageHeader(List<AppUser> users) => AppPageHeader(
        eyebrow: 'Operación',
        title: 'Tareas',
        inlineActions: true,
        subtitle: _canManage
            ? 'Organiza las tareas del bar y asígnalas al equipo.'
            : 'Tus tareas asignadas y su estado.',
        actions: [
          if (_canManage)
            FilledButton.icon(
              onPressed: () => _openForm(users),
              icon: const Icon(Icons.add_task, size: 18),
              label: const Text('Nueva tarea'),
            ),
        ],
      );

  Widget _emptyTasks() => AppEmptyState(
        icon: Icons.task_alt,
        title: 'Sin tareas',
        message: _canManage
            ? 'No hay tareas que coincidan con los filtros. '
                'Pulsa «Nueva tarea» para crear una.'
            : 'No tienes tareas asignadas con estos filtros.',
      );

  Widget _taskCard(BarTask task, List<AppUser> users) => KeyedSubtree(
        key: task.id == null
            ? null
            : _taskKeys.putIfAbsent(
                task.id!,
                () => GlobalKey(),
              ),
        child: _TaskCard(
          task: task,
          today: _today,
          canManage: _canManage,
          highlighted: task.id == _highlightTaskId,
          canChangeStatus: _canManage || task.isAssignedTo(_currentUser?.id),
          onEdit: () => _openForm(users, task),
          onDelete: () => _delete(task),
          onStatus: (status) => _changeStatus(task, status),
        ),
      );

  /// Reparte las tarjetas en columnas independientes para evitar huecos entre
  /// filas cuando las tarjetas tienen alturas distintas.
  Widget _wideCardColumns(List<Widget> cards, {int columns = 2}) {
    final buckets = List.generate(columns, (_) => <Widget>[]);
    for (var i = 0; i < cards.length; i++) {
      buckets[i % columns].add(cards[i]);
    }
    Widget column(List<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.md),
              children[i],
            ],
          ],
        );
    if (columns <= 1) return column(buckets.first);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < buckets.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.md),
          Expanded(child: column(buckets[i])),
        ],
      ],
    );
  }

  Widget _content(TasksData data) {
    final visible = _visibleTasks(data.tasks);
    _scheduleScrollToHighlight();
    if (!context.isWideLayout) return _narrowContent(data, visible);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppBreakpoints.wideContentMaxWidth,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.md,
              AppSpacing.xl,
              AppSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _pageHeader(data.users),
                const SizedBox(height: AppSpacing.lg),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 280,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _filters(data.tasks, sidebar: true),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(
                        child: ListView(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.xxxl,
                          ),
                          children: [
                            if (visible.isEmpty)
                              _emptyTasks()
                            else
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final columns = AppBreakpoints.gridColumns(
                                    constraints.maxWidth,
                                    min: 1,
                                    max: 2,
                                    minTileWidth: 400,
                                  );
                                  final cards = [
                                    for (final task in visible)
                                      _taskCard(task, data.users),
                                  ];
                                  return _wideCardColumns(
                                    cards,
                                    columns: columns,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _narrowContent(TasksData data, List<BarTask> visible) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxxl,
        ),
        children: [
          AppContentFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _pageHeader(data.users),
                const SizedBox(height: AppSpacing.sm),
                _filters(data.tasks),
                const SizedBox(height: AppSpacing.sm),
                if (visible.isEmpty)
                  _emptyTasks()
                else
                  for (final task in visible) ...[
                    _taskCard(task, data.users),
                    const SizedBox(height: AppSpacing.md),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<TasksData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppErrorState(
              title: 'No se pudieron cargar las tareas.',
              error: snapshot.error!,
              onRetry: _reload,
            );
          }
          if (!snapshot.hasData) {
            return const AppLoadingState(label: 'Cargando tareas…');
          }
          return _content(snapshot.data!);
        },
      );
}

class _TaskCard extends StatelessWidget {
  final BarTask task;
  final DateTime today;
  final bool canManage;
  final bool canChangeStatus;
  final bool highlighted;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<TaskStatus> onStatus;

  const _TaskCard({
    required this.task,
    required this.today,
    required this.canManage,
    required this.canChangeStatus,
    required this.onEdit,
    required this.onDelete,
    required this.onStatus,
    this.highlighted = false,
  });

  static IconData _priorityIcon(TaskPriority priority) => switch (priority) {
        TaskPriority.low => Icons.arrow_downward,
        TaskPriority.normal => Icons.remove,
        TaskPriority.high => Icons.priority_high,
      };

  static AppTone _priorityTone(TaskPriority priority) => switch (priority) {
        TaskPriority.low => AppTone.neutral,
        TaskPriority.normal => AppTone.info,
        TaskPriority.high => AppTone.danger,
      };

  static IconData _statusIcon(TaskStatus status) => switch (status) {
        TaskStatus.pending => Icons.schedule_outlined,
        TaskStatus.inProgress => Icons.build_outlined,
        TaskStatus.done => Icons.check_circle_outline,
      };

  static AppTone _statusTone(TaskStatus status) => switch (status) {
        TaskStatus.pending => AppTone.warning,
        TaskStatus.inProgress => AppTone.info,
        TaskStatus.done => AppTone.success,
      };

  static PopupMenuItem<VoidCallback> _option(
    IconData icon,
    String label,
    VoidCallback action, {
    Color? color,
  }) =>
      PopupMenuItem(
        value: action,
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              child: Text(
                label,
                style: color == null ? null : TextStyle(color: color),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final overdue = task.isOverdue(DateTime.now());
    final effective = task.statusOn(today);
    final highlight = highlighted ? highlightedCardStyle(context) : null;

    return Card(
      color: highlight?.color,
      // Contorno y sombra finos: en una lista larga, los de `Card` pesan mucho
      // y parecen un corte al desplazarse.
      shape: highlight?.shape ??
          (theme.legacyUi
              ? null
              : CartoonBorder(
                  side: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                    width: AppCartoon.borderThin,
                  ),
                  radius: AppRadii.lg,
                  shadow: AppCartoon.shadowThin,
                )),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: effective.isDone
                        ? theme.colorScheme.surfaceContainerHigh
                        : theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: Icon(
                    _statusIcon(effective),
                    size: 20,
                    color: effective.isDone
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          decoration: effective.isDone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${task.role.label} · '
                        '${task.isRoutine ? task.routineDaysLabel : 'Tarea puntual'}',
                        style: muted,
                      ),
                      if (task.dueDateLabel != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          overdue
                              ? 'Vencía el ${task.dueDateLabel}'
                              : 'Para el ${task.dueDateLabel}',
                          style: muted?.copyWith(
                            color: overdue
                                ? theme.colorScheme.error
                                : theme.colorScheme.onSurfaceVariant,
                            fontWeight:
                                overdue ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                StatusPill(
                  label: effective.label,
                  icon: _statusIcon(effective),
                  tone: _statusTone(effective),
                  dense: true,
                ),
              ],
            ),
            if (task.details.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(task.details.trim(), style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  label: task.priority.label,
                  icon: _priorityIcon(task.priority),
                  // Ya completada, la prioridad es solo un dato.
                  tone: effective.isDone
                      ? AppTone.neutral
                      : _priorityTone(task.priority),
                  dense: true,
                ),
                if (task.isRoutine)
                  const StatusPill(
                    label: 'Rutinaria',
                    icon: Icons.repeat,
                    tone: AppTone.neutral,
                    dense: true,
                  ),
                for (final assignee in task.assignees)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: UserAvatar(
                      path: assignee.avatarPath,
                      name: assignee.name,
                      radius: 11,
                    ),
                    label: Text(assignee.name),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    task.createdByName.trim().isEmpty
                        ? 'Tarea del equipo'
                        : 'Creada por ${task.createdByName}',
                    style: muted,
                  ),
                ),
                if (canChangeStatus || canManage)
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Opciones de la tarea',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      if (canChangeStatus)
                        for (final status in TaskStatus.values)
                          if (status != effective)
                            _option(
                              _statusIcon(status),
                              switch (status) {
                                TaskStatus.pending => 'Marcar como pendiente',
                                TaskStatus.inProgress => 'Marcar en proceso',
                                TaskStatus.done => 'Marcar como completada',
                              },
                              () => onStatus(status),
                            ),
                      if (canManage) ...[
                        if (canChangeStatus) const PopupMenuDivider(),
                        _option(Icons.edit_outlined, 'Editar tarea', onEdit),
                        const PopupMenuDivider(),
                        _option(
                          Icons.delete_outline,
                          'Borrar tarea',
                          onDelete,
                          color: theme.colorScheme.error,
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Formulario de alta y edición de una tarea.
///
/// Devuelve la tarea rellena al confirmar; la pantalla llama a
/// [Db.saveTask] para mostrar el resultado en un SnackBar.
class _TaskDialog extends StatefulWidget {
  final BarTask? task;
  final List<AppUser> users;

  const _TaskDialog({required this.task, required this.users});

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title =
      TextEditingController(text: widget.task?.title ?? '');
  late final TextEditingController _details =
      TextEditingController(text: widget.task?.details ?? '');
  late bool _isRoutine = widget.task?.isRoutine ?? false;
  late final Set<int> _routineDays = {...?widget.task?.routineDays};
  late JobPosition _role = widget.task?.role ?? JobPosition.camarero;
  late TaskPriority _priority = widget.task?.priority ?? TaskPriority.normal;
  late TaskStatus _status =
      widget.task?.statusOn(DateTime.now()) ?? TaskStatus.pending;
  late String? _dueDate = widget.task?.dueDate;
  late final Set<int> _selectedUserIds = {
    ...?widget.task?.assignedUserIds,
  };
  String? _error;

  bool get _editing => widget.task != null;

  List<AppUser> get _usersForRole {
    final list = [
      for (final user in widget.users)
        if (user.active && user.jobPosition == _role) user,
    ];
    list.sort((a, b) => a.fullName.toLowerCase().compareTo(
          b.fullName.toLowerCase(),
        ));
    return list;
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final current = _dueDate == null ? now : DateTime.parse(_dueDate!);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) {
      setState(() => _dueDate = Schedule.fmt(picked));
    }
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final assignees = <TaskAssignee>[];
    for (final user in _usersForRole) {
      if (user.id == null || !_selectedUserIds.contains(user.id)) continue;
      assignees.add(
        TaskAssignee(
          userId: user.id!,
          name: user.fullName,
          avatarPath: user.avatarPath,
          jobPosition: user.jobPosition,
        ),
      );
    }

    final task = BarTask(
      id: widget.task?.id,
      title: _title.text.trim(),
      details: _details.text.trim(),
      isRoutine: _isRoutine,
      routineDays: _isRoutine ? _routineDays : const {},
      role: _role,
      priority: _priority,
      status: _status,
      dueDate: _isRoutine ? null : _dueDate,
      createdBy: widget.task?.createdBy,
      createdByName:
          widget.task?.createdByName ?? AuthController.i.user?.fullName ?? '',
      assignees: assignees,
      createdAt: widget.task?.createdAt ?? DateTime.now(),
      completedAt: widget.task?.completedAt,
    );

    final error = task.validationError;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, task);
  }

  @override
  Widget build(BuildContext context) {
    final users = _usersForRole;
    return AlertDialog(
      title: Text(_editing ? 'Editar tarea' : 'Nueva tarea'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Título',
                  hintText: 'Qué hay que hacer',
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Escribe un título para la tarea.'
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _details,
                textCapitalization: TextCapitalization.sentences,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Detalles',
                  hintText: 'Materiales, ubicación o cualquier indicación útil',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<JobPosition>(
                initialValue: _role,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Rol destinatario',
                  helperText: 'Solo se pueden asignar personas de ese rol.',
                ),
                items: [
                  for (final role in JobPosition.values)
                    DropdownMenuItem<JobPosition>(
                      value: role,
                      child: Text(role.label),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _role = value;
                    final allowed = {
                      for (final user in _usersForRole)
                        if (user.id != null) user.id!,
                    };
                    _selectedUserIds.removeWhere(
                      (id) => !allowed.contains(id),
                    );
                  });
                },
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<TaskPriority>(
                initialValue: _priority,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Prioridad'),
                items: [
                  for (final priority in TaskPriority.values)
                    DropdownMenuItem<TaskPriority>(
                      value: priority,
                      child: Text(priority.label),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _priority = value);
                },
              ),
              if (_editing) ...[
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<TaskStatus>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Estado'),
                  items: [
                    for (final status in TaskStatus.values)
                      DropdownMenuItem<TaskStatus>(
                        value: status,
                        child: Text(status.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _status = value);
                  },
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tarea rutinaria'),
                subtitle: const Text(
                  'Se repite los días de la semana que elijas.',
                ),
                value: _isRoutine,
                onChanged: (value) => setState(() => _isRoutine = value),
              ),
              if (_isRoutine) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Días de la rutina',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var day = DateTime.monday;
                        day <= DateTime.sunday;
                        day++)
                      FilterChip(
                        label: Text(taskWeekdayLetters[day - 1]),
                        tooltip: weekdayShort(day),
                        selected: _routineDays.contains(day),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            _routineDays.add(day);
                          } else {
                            _routineDays.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: AppSpacing.sm),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text(
                    _dueDate == null
                        ? 'Sin fecha límite'
                        : 'Para el ${formatShortDateIso(_dueDate!)}',
                  ),
                  subtitle: const Text('Fecha límite opcional.'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_dueDate != null)
                        IconButton(
                          tooltip: 'Quitar fecha',
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _dueDate = null),
                        ),
                      IconButton(
                        tooltip: 'Elegir fecha',
                        icon: const Icon(Icons.calendar_today_outlined),
                        onPressed: _pickDueDate,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Personas asignadas',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              if (users.isEmpty)
                MutedText(
                  'No hay usuarios activos con el rol ${_role.label}.',
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final user in users)
                      FilterChip(
                        avatar: UserAvatar(
                          user: user,
                          radius: 11,
                        ),
                        label: Text(user.fullName),
                        selected: user.id != null &&
                            _selectedUserIds.contains(user.id),
                        onSelected: user.id == null
                            ? null
                            : (selected) => setState(() {
                                  if (selected) {
                                    _selectedUserIds.add(user.id!);
                                  } else {
                                    _selectedUserIds.remove(user.id);
                                  }
                                }),
                      ),
                  ],
                ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.md),
                WarningLine(_error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(_editing ? 'Guardar' : 'Crear tarea'),
        ),
      ],
    );
  }
}
