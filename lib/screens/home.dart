import 'package:flutter/material.dart';

import '../app_routes.dart';
import '../auth_controller.dart';
import '../notifications.dart';
import '../notifications/notice_navigation.dart';
import '../notifications/web_notifications.dart';
import '../schedule.dart';
import '../shifts.dart';
import '../widgets/app_navigation.dart';
import '../widgets/app_ui.dart';
import 'admin/admin.dart';
import 'admin/inventario.dart';
import 'cuenta.dart';
import 'home/home_dashboard.dart';
import 'home/home_tabs.dart';
import 'incidents.dart';
import 'listas.dart';
import 'tasks.dart';
import 'turnos.dart';

// La configuración de pestañas se mantiene exportada para que el resto de la
// app (y las pruebas) sigan importando solo esta pantalla.
export 'home/home_tabs.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeTab _tab = HomeTab.start;

  /// Pestañas que ya se han abierto alguna vez. El resto no se construye, así
  /// que no lanza sus consultas hasta que el usuario las necesita.
  final Set<HomeTab> _built = {HomeTab.start};

  /// Último destino pedido al tocar un aviso o al abrir un enlace de Web Push.
  NoticeTarget? _notice;
  int _noticeSeq = 0;

  /// Veces que se ha pedido abrir Turnos en la pestaña Usuarios.
  int _usersSeq = 0;
  bool _launchHandled = false;

  @override
  void initState() {
    super.initState();
    AuthController.i.addListener(_onAuthChanged);
    // Un Web Push trae el destino en la URL (`?aviso=...`). Se atiende cuando
    // la primera pantalla ya está montada y la sesión restaurada.
    WidgetsBinding.instance.addPostFrameCallback((_) => _openLaunchTarget());
  }

  @override
  void dispose() {
    AuthController.i.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    final role = AuthController.i.user?.role ?? UserRole.employee;
    final tabs = visibleHomeTabs(role);
    setState(() {
      // Si el usuario deja de ser admin mientras está en una pestaña
      // restringida, vuelve a la pestaña de Inicio.
      if (!tabs.contains(_tab)) _tab = HomeTab.start;
    });
  }

  void _goTo(HomeTab tab) {
    final role = AuthController.i.user?.role ?? UserRole.employee;
    if (!visibleHomeTabs(role).contains(tab)) return;
    setState(() {
      _tab = tab;
      _built.add(tab);
    });
  }

  void _openNotice(AppNotice notice) {
    final target = NoticeTarget.fromNotice(notice, seq: ++_noticeSeq);
    if (target == null) return;
    _openTarget(target);
  }

  /// Abre el destino de un Web Push al arrancar o al enfocar la pestaña.
  void _openLaunchTarget() {
    if (_launchHandled || !mounted) return;
    _launchHandled = true;
    final raw = takeLaunchUrl();
    if (raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.queryParameters.containsKey('aviso')) return;
    final target = NoticeTarget.fromUri(uri, seq: ++_noticeSeq);
    clearBrowserNoticeQuery();
    if (target != null) _openTarget(target);
  }

  void _openTarget(NoticeTarget target) {
    switch (target.area) {
      case NoticeArea.shifts:
        _goToNotice(HomeTab.shifts, target);
      case NoticeArea.list:
        _goToNotice(HomeTab.list, target);
      case NoticeArea.tasks:
        _goToNotice(HomeTab.tasks, target);
      case NoticeArea.inventory:
        if (AuthController.i.user?.role == UserRole.admin) {
          _goToNotice(HomeTab.admin, target);
        } else {
          // Mantenimiento recibe los avisos de stock pero no tiene pestaña
          // Admin: se abre el inventario en modo consulta.
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const InventarioScreen(readOnly: true),
            ),
          );
        }
      case NoticeArea.incidents:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => IncidentsScreen(
              focusIncidentId: target.incidentId,
            ),
          ),
        );
    }
    // Los casos no caen al siguiente en Dart; no hace falta break.
  }

  void _goToNotice(HomeTab tab, NoticeTarget target) {
    final role = AuthController.i.user?.role ?? UserRole.employee;
    if (!visibleHomeTabs(role).contains(tab)) return;
    setState(() {
      _notice = target;
      _tab = tab;
      _built.add(tab);
    });
  }

  /// El aviso solo se pasa a la pestaña que sabe interpretarlo.
  NoticeTarget? _noticeFor(NoticeArea area) =>
      _notice?.area == area ? _notice : null;

  Future<void> _logout() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Cerrar sesión',
      message: '¿Quieres salir de tu cuenta?',
      confirmLabel: 'Cerrar sesión',
    );
    if (ok) await AuthController.i.logout();
  }

  Widget _pageFor(HomeTab tab) => switch (tab) {
        HomeTab.start => HomeDashboard(
            onOpenTasks: () => _goTo(HomeTab.tasks),
            onOpenNotice: _openNotice,
            onOpenShifts: (day) => _openTarget(NoticeTarget(
              seq: ++_noticeSeq,
              area: NoticeArea.shifts,
              date: Schedule.fmt(day),
            )),
            onOpenUsers: () {
              _usersSeq++;
              _goTo(HomeTab.shifts);
            },
            onOpenList: () => _goTo(HomeTab.list),
          ),
        HomeTab.list => ListasScreen(
            notice: _noticeFor(NoticeArea.list),
          ),
        HomeTab.shifts => TurnosScreen(
            notice: _noticeFor(NoticeArea.shifts),
            usersSeq: _usersSeq,
          ),
        HomeTab.tasks => TasksScreen(
            notice: _noticeFor(NoticeArea.tasks),
          ),
        HomeTab.admin => AdminScreen(
            notice: _noticeFor(NoticeArea.inventory),
          ),
        HomeTab.account => const CuentaScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final role = AuthController.i.user?.role ?? UserRole.employee;
    final tabs = visibleHomeTabs(role);
    final selected = tabs.contains(_tab) ? tabs.indexOf(_tab) : 0;
    final pages = IndexedStack(
      index: selected,
      children: [
        for (final tab in tabs)
          if (_built.contains(tab))
            KeyedSubtree(key: ValueKey(tab), child: _pageFor(tab))
          else
            const SizedBox.shrink(),
      ],
    );

    return AppNavigationShell(
      selectedIndex: selected,
      onSelected: (index) => _goTo(tabs[index]),
      destinations: [
        for (final tab in tabs)
          AppDestination(
            id: tab.name,
            label: tab.label,
            icon: tab.icon,
            selectedIcon: tab.selectedIcon,
            group: tab.group,
          ),
      ],
      user: AuthController.i.user,
      onAccount: () => _goTo(HomeTab.account),
      onLogout: _logout,
      child: pages,
    );
  }
}
