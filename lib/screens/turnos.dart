import 'package:flutter/material.dart';

import '../../widgets/app_logo.dart';
import '../../widgets/lazy_tab.dart';
import '../../auth_controller.dart';
import '../../notifications/notice_navigation.dart';
import '../../shifts.dart';
import 'turnos/positions/positions_tab.dart';
import 'turnos/schedule/schedule_tab.dart';
import 'turnos/turnos_tabs.dart';
import 'turnos/users/users_tab.dart';

// Configuración y resumen de usuario exportados para que el resto de la app
// (y las pruebas) sigan importando solo esta pantalla.
export 'turnos/turnos_tabs.dart';
export 'turnos/users/user_summary.dart';

/// Pestaña "Turnos": horario mensual, usuarios y puestos.
class TurnosScreen extends StatefulWidget {
  /// Aviso de turno que debe abrir el horario en una fecha concreta.
  final NoticeTarget? notice;

  /// Al aumentar, muestra la pestaña Usuarios.
  final int usersSeq;

  const TurnosScreen({super.key, this.notice, this.usersSeq = 0});

  @override
  State<TurnosScreen> createState() => _TurnosScreenState();
}

class _TurnosScreenState extends State<TurnosScreen>
    with TickerProviderStateMixin {
  late bool _isAdmin;
  late TabController _tabs;
  int _lastNoticeSeq = 0;

  bool get _hasAdminRole => AuthController.i.user?.role == UserRole.admin;

  @override
  void initState() {
    super.initState();
    _isAdmin = _hasAdminRole;
    _tabs = TabController(
      length: _isAdmin ? 3 : 2,
      vsync: this,
      initialIndex:
          widget.usersSeq > 0 ? TurnoTab.users.index : TurnoTab.schedule.index,
    );
    AuthController.i.addListener(_onAuthChanged);
    _applyNotice(widget.notice);
  }

  @override
  void didUpdateWidget(covariant TurnosScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notice?.seq != oldWidget.notice?.seq) {
      _applyNotice(widget.notice);
    }
    if (widget.usersSeq != oldWidget.usersSeq) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tabs.animateTo(TurnoTab.users.index);
      });
    }
  }

  /// Al tocar un aviso de turno se muestra siempre la pestaña Horario, aunque
  /// el usuario estuviera en Usuarios o Puestos.
  void _applyNotice(NoticeTarget? notice) {
    if (notice == null ||
        notice.area != NoticeArea.shifts ||
        notice.seq == _lastNoticeSeq) {
      return;
    }
    _lastNoticeSeq = notice.seq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _tabs.index == TurnoTab.schedule.index) return;
      _tabs.animateTo(TurnoTab.schedule.index);
    });
  }

  @override
  void dispose() {
    AuthController.i.removeListener(_onAuthChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    final isAdmin = _hasAdminRole;
    if (isAdmin == _isAdmin) return;

    final old = _tabs;
    final length = isAdmin ? 3 : 2;
    final nextIndex = old.index >= length ? 0 : old.index;
    setState(() {
      _isAdmin = isAdmin;
      _tabs = TabController(
        length: length,
        vsync: this,
        initialIndex: nextIndex,
      );
    });
    old.dispose();
  }

  Widget _pageFor(TurnoTab tab) => switch (tab) {
        TurnoTab.schedule => ScheduleTab(
            isAdmin: _isAdmin,
            notice: widget.notice,
          ),
        TurnoTab.users => UsersTab(isAdmin: _isAdmin),
        TurnoTab.positions => const PositionsTab(),
      };

  @override
  Widget build(BuildContext context) {
    final tabs = visibleTurnoTabs(
      AuthController.i.user?.role ?? UserRole.employee,
    );
    return Scaffold(
      appBar: AppBar(
        title: const AppLogo(),
        bottom: TabBar(
          controller: _tabs,
          tabs: [for (final tab in tabs) Tab(text: tab.label)],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final tab in tabs)
            LazyTab(
              index: tabs.indexOf(tab),
              controller: _tabs,
              builder: (_) => _pageFor(tab),
            ),
        ],
      ),
    );
  }
}
