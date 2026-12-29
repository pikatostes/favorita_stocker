import 'package:flutter/material.dart';

import '../../app_design.dart';
import '../../data/home_data.dart';
import '../../notifications.dart';
import '../../shifts.dart';
import '../../widgets/app_ui.dart';
import 'widgets/admin_planning_card.dart';
import 'widgets/admin_tonight_card.dart';
import 'widgets/consumption_card.dart';
import 'widgets/employee_tonight_card.dart';
import 'widgets/home_header.dart';
import 'widgets/incidents_card.dart';
import 'widgets/maintainer_tasks_card.dart';
import 'widgets/maintenance_list_card.dart';
import 'widgets/my_day_card.dart';

/// Composición visual del panel de Inicio.
///
/// Decide qué tarjetas se muestran y cómo se distribuyen según el rol y el
/// ancho disponible. No carga datos ni ejecuta acciones: las recibe del
/// `HomeDashboard`, lo que permite probar y reutilizar cada tarjeta por
/// separado.
class HomeContent extends StatelessWidget {
  final HomeData data;
  final AppUser? user;
  final bool working;
  final VoidCallback onGenerate;
  final VoidCallback onPublish;
  final ValueChanged<NightListSummary> onOpenPlan;
  final VoidCallback? onOpenTasks;
  final ValueChanged<AppNotice>? onOpenNotice;

  const HomeContent({
    super.key,
    required this.data,
    required this.user,
    required this.working,
    required this.onGenerate,
    required this.onPublish,
    required this.onOpenPlan,
    this.onOpenTasks,
    this.onOpenNotice,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= AppBreakpoints.twoColumnContent;
        // En escritorio amplio las incidencias se integran en las columnas del
        // panel en lugar de quedar como una tarjeta suelta debajo.
        final integrateIncidents = wide && context.isWideLayout;
        final padding = _pagePadding(constraints.maxWidth);
        final maxWidth = context.operationalMaxWidth;

        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            AppContentFrame(
              maxWidth: maxWidth,
              padding: padding.copyWith(bottom: AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HomeHeader(
                    data: data,
                    user: user,
                    onOpenNotice: onOpenNotice,
                  ),
                  if (user?.isBarMaintainer == true)
                    MaintainerTasksCard(onOpenTasks: onOpenTasks),
                  if (user?.isMaintenance == true) ...[
                    MaintenanceListCard(data: data, onOpen: onOpenPlan),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  _roleCards(
                    wide: wide,
                    integrateIncidents: integrateIncidents,
                  ),
                ],
              ),
            ),
            // En pantallas pequeñas las incidencias van aparte para que su
            // estado solo se monte al entrar en pantalla.
            if (!integrateIncidents)
              AppContentFrame(
                maxWidth: maxWidth,
                padding: padding.copyWith(top: 0),
                child: const IncidentsCard(),
              ),
          ],
        );
      },
    );
  }

  /// Tarjetas principales del rol: admin ve planificación; el resto, su día.
  Widget _roleCards({
    required bool wide,
    required bool integrateIncidents,
  }) {
    const incidents = IncidentsCard();
    if (user?.role == UserRole.admin) {
      final tonight = AdminTonightCard(data: data);
      final planning = AdminPlanningCard(
        data: data,
        working: working,
        onGenerate: onGenerate,
        onPublish: onPublish,
      );
      final consumption = ConsumptionCard(refreshToken: data);
      if (!wide) {
        return _StackedCards(children: [tonight, planning, consumption]);
      }
      return _StackedCards(
        children: [
          _HomeColumns(
            left: integrateIncidents
                ? _StackedCards(children: [tonight, incidents])
                : tonight,
            right: planning,
          ),
          consumption,
        ],
      );
    }

    final myDay = MyDayCard(data: data, user: user);
    final tonight = EmployeeTonightCard(data: data);
    if (!wide) return _StackedCards(children: [myDay, tonight]);
    return _HomeColumns(
      left: myDay,
      right: integrateIncidents
          ? _StackedCards(children: [tonight, incidents])
          : tonight,
      leftFlex: 2,
      rightFlex: 3,
    );
  }

  EdgeInsets _pagePadding(double width) {
    final horizontal =
        width >= AppBreakpoints.tabletMin ? AppSpacing.xl : AppSpacing.lg;
    return EdgeInsets.fromLTRB(
      horizontal,
      AppSpacing.lg,
      horizontal,
      AppSpacing.xl,
    );
  }
}

/// Dos columnas equilibradas para escritorio, con separación consistente.
class _HomeColumns extends StatelessWidget {
  final Widget left;
  final Widget right;
  final int leftFlex;
  final int rightFlex;

  const _HomeColumns({
    required this.left,
    required this.right,
    this.leftFlex = 3,
    this.rightFlex = 2,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: leftFlex, child: left),
          const SizedBox(width: AppSpacing.lg),
          Expanded(flex: rightFlex, child: right),
        ],
      );
}

/// Tarjetas apiladas con la separación vertical habitual del panel.
class _StackedCards extends StatelessWidget {
  final List<Widget> children;

  const _StackedCards({required this.children});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0) const SizedBox(height: AppSpacing.lg),
            children[index],
          ],
        ],
      );
}
