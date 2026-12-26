import 'package:flutter/material.dart';

import '../app_design.dart';
import '../auth_controller.dart';
import '../data/night_list.dart';
import '../db.dart';
import '../formats.dart';
import '../notifications/notice_navigation.dart';
import '../schedule.dart';
import '../shifts.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_ui.dart';
import 'plan.dart';
import 'registro.dart';

/// Pantalla previa a la lista: todas las listas guardadas del día de servicio.
///
/// Se agrupan por planta y cada una se puede abrir para verla o editarla. El
/// botón flotante crea una lista nueva para la planta del turno activo del
/// trabajador (o su planta habitual si ahora no está en ningún turno).
class ListasScreen extends StatefulWidget {
  /// Aviso de lista confirmada o jornada finalizada que debe abrir una lista
  /// concreta al entrar.
  final NoticeTarget? notice;

  const ListasScreen({super.key, this.notice});

  @override
  State<ListasScreen> createState() => _ListasScreenState();
}

class _ListasScreenState extends State<ListasScreen> {
  late Future<_DayLists> _future = _load();
  late final VoidCallback _stopWatching;
  int _lastNoticeSeq = 0;

  Future<_DayLists> _load() async {
    final date = Schedule.fmt(Schedule.serviceDay(DateTime.now()));
    final lists = await Db.i.nightListsForDate(date);
    return _DayLists(date: date, lists: lists);
  }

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
      {...Db.nightTables, 'shift'},
      _reload,
    );
    _applyNotice(widget.notice);
  }

  @override
  void didUpdateWidget(covariant ListasScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notice?.seq != oldWidget.notice?.seq) {
      _applyNotice(widget.notice);
    }
  }

  /// Abre la lista del aviso aunque no pertenezca al día de servicio actual:
  /// se carga por id para que funcione también con listas antiguas.
  void _applyNotice(NoticeTarget? notice) {
    if (notice == null ||
        notice.area != NoticeArea.list ||
        notice.seq == _lastNoticeSeq) {
      return;
    }
    _lastNoticeSeq = notice.seq;
    final nightId = notice.nightId;
    if (nightId == null) return;

    // Siempre tras el frame: en `didUpdateWidget` la pantalla aún se está
    // construyendo y abrir una ruta en mitad del build no es seguro.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openNoticeList(nightId),
    );
  }

  Future<void> _openNoticeList(int nightId) async {
    if (!mounted) return;
    try {
      final list = await Db.i.nightList(nightId);
      if (!mounted) return;
      if (list == null) {
        showAppSnack(
          context,
          'La lista del aviso ya no está disponible.',
          tone: AppTone.warning,
        );
        _reload();
        return;
      }
      await _openList(list);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'No se pudo abrir la lista: ${describeDbError(error)}',
        tone: AppTone.danger,
      );
    }
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  /// Planta por defecto para una lista nueva: la del turno que cubre ahora
  /// mismo o, si no hay ninguno, la planta habitual del perfil.
  Future<Floor> _defaultFloor(String date) async {
    final user = AuthController.i.user;
    if (user == null) return Floor.plantaBaja;
    final fallback = user.effectiveFloor;
    if (user.id == null) return fallback;
    try {
      final shifts = await Db.i.shiftsForDate(date, userId: user.id);
      return defaultFloorForList(
        user: user,
        shifts: shifts,
        now: DateTime.now(),
      );
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _newList() async {
    final day = Schedule.serviceDay(DateTime.now());
    final floor = await _defaultFloor(Schedule.fmt(day));
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RegistroScreen(date: day, initialFloor: floor),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openList(NightList list) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RegistroScreen(list: list)),
    );
    if (mounted) _reload();
  }

  Future<void> _openPlan(NightList list) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlanScreen(
            qty: const {},
            title: 'Montar cajas · ${list.title}',
            date: list.date,
            floor: list.floor,
            nightId: list.id,
          ),
        ),
      );

  Future<void> _finalize(NightList list) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Finalizar ${list.title}',
      message: 'La lista seguirá en el histórico y el stock, pero quedará '
          'marcada como cerrada. Podrás reabrirla si la editas y guardas.',
      confirmLabel: 'Finalizar',
    );
    if (ok != true || !mounted) return;
    try {
      await Db.i.finalizeNightList(list.id);
      if (!mounted) return;
      showAppSnack(context, '${list.title} finalizada.', tone: AppTone.success);
      _reload();
    } catch (error) {
      if (!mounted) return;
      showAppSnack(
        context,
        'No se pudo finalizar ${list.title}: ${describeDbError(error)}',
        tone: AppTone.danger,
      );
    }
  }

  Widget _header(_DayLists day) => AppPageHeader(
        eyebrow: 'Operación nocturna',
        title: 'Listas del día',
        subtitle: formatLongDateIso(day.date),
        leading: const AppLogo(height: 24),
        compact: true,
      );

  Widget _listTile(NightList list) {
    final theme = Theme.of(context);
    final time =
        list.createdAt == null ? 'sin hora' : formatTime(list.createdAt!);
    final details = <String>[
      '${list.products} ${list.products == 1 ? 'producto' : 'productos'}',
      '${list.units} botellines',
      if (list.finalized) 'finalizada',
    ];
    final mountLabel = list.mountComplete
        ? 'Montaje completo'
        : 'Montaje ${list.mountedCount}/${list.mountTotal}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      isThreeLine: list.mountTotal > 0,
      leading: CircleAvatar(
        backgroundColor: list.finalized
            ? theme.colorScheme.surfaceContainerHigh
            : theme.colorScheme.primaryContainer,
        foregroundColor: list.finalized
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.onPrimaryContainer,
        child: Text(
          '${list.listNo}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      title: Text(
        '${list.title} · $time',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            details.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (list.mountTotal > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: list.mountProgress,
                      minHeight: 6,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      color: list.mountComplete
                          ? theme.colorScheme.tertiary
                          : theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  mountLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: list.mountComplete
                        ? theme.colorScheme.tertiary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Acciones de ${list.title}',
        onSelected: (value) {
          if (value == 'plan') {
            _openPlan(list);
          } else if (value == 'finalize') {
            _finalize(list);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: 'plan',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.inventory_2_outlined),
              title: Text('Ver montaje de cajas'),
            ),
          ),
          if (!list.finalized)
            const PopupMenuItem(
              value: 'finalize',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.task_alt),
                title: Text('Finalizar lista'),
              ),
            ),
        ],
      ),
      onTap: () => _openList(list),
    );
  }

  Widget _floorSection(Floor floor, List<NightList> lists) {
    final units = lists.fold<int>(0, (total, list) => total + list.units);
    return AppSectionCard(
      icon: switch (floor) {
        Floor.plantaBaja => Icons.storefront_outlined,
        Floor.karaoke => Icons.mic_external_on_outlined,
        Floor.terraza => Icons.deck_outlined,
      },
      title: floor.label,
      trailing: StatusPill(
        label: '${lists.length} ${lists.length == 1 ? 'lista' : 'listas'} · '
            '$units uds',
        tone: AppTone.info,
        dense: true,
      ),
      children: [
        for (var i = 0; i < lists.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          _listTile(lists[i]),
        ],
      ],
    );
  }

  Widget _body(_DayLists day) {
    final grouped = <Floor, List<NightList>>{};
    for (final list in day.lists) {
      grouped.putIfAbsent(list.floor, () => []).add(list);
    }
    final sections = [
      for (final floor in Floor.values)
        if (grouped[floor] != null) _floorSection(floor, grouped[floor]!),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        96,
      ),
      children: [
        _header(day),
        const SizedBox(height: AppSpacing.md),
        if (day.lists.isEmpty)
          const AppEmptyState(
            icon: Icons.playlist_add,
            title: 'Todavía no hay listas hoy',
            message: 'Pulsa «Nueva lista» para preparar la primera de la '
                'noche. Después podrás añadir más para reposiciones puntuales.',
          )
        else if (context.isWideLayout && sections.length > 1)
          _wideSections(sections)
        else
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            sections[i],
          ],
      ],
    );
  }

  /// Reparte las plantas en dos columnas independientes en escritorio amplio.
  Widget _wideSections(List<Widget> sections) {
    final columns = [
      [
        for (var i = 0; i < sections.length; i++)
          if (i.isEven) sections[i]
      ],
      [
        for (var i = 0; i < sections.length; i++)
          if (i.isOdd) sections[i]
      ],
    ];
    Widget column(List<Widget> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.md),
              items[i],
            ],
          ],
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column(columns[0])),
        const SizedBox(width: AppSpacing.lg),
        Expanded(child: column(columns[1])),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newList,
        icon: const Icon(Icons.add),
        label: const Text('Nueva lista'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: context.operationalMaxWidth,
          ),
          child: FutureBuilder<_DayLists>(
            future: _future,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                return AppErrorState(
                  title: 'No se pudieron cargar las listas del día.',
                  error: snapshot.error!,
                  onRetry: _reload,
                );
              }
              if (!snapshot.hasData) {
                return const AppLoadingState(label: 'Cargando listas…');
              }
              return _body(snapshot.data!);
            },
          ),
        ),
      ),
    );
  }
}

class _DayLists {
  final String date;
  final List<NightList> lists;

  const _DayLists({required this.date, required this.lists});
}
