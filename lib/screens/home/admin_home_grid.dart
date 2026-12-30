import 'package:flutter/material.dart';

import '../../app_design.dart';
import '../../data/home_data.dart';
import 'widgets/admin_forecast_card.dart';
import 'widgets/admin_planning_card.dart';
import 'widgets/admin_tonight_card.dart';
import 'widgets/consumption_card.dart';
import 'widgets/incidents_card.dart';

/// Cuadrícula de Inicio del administrador.
///
/// Lo operativo va antes que el análisis: la noche y las incidencias primero,
/// después la previsión y la planificación, y al final el histórico.
///
/// - Estrecho: una columna en ese orden.
/// - Medio y grande: noche junto a incidencias y previsión, y debajo, a todo el
///   ancho, planificación y consumo. En grande la noche gana anchura.
///
/// En modo legacy manda el consumo, con la noche en un lateral.
class AdminHomeGrid extends StatefulWidget {
  final HomeData data;
  final bool working;
  final VoidCallback onGenerate;
  final VoidCallback onPublish;

  /// Accesos directos desde los estados vacíos y los avisos.
  final VoidCallback? onOpenShifts;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onOpenList;

  /// Carga alternativa del consumo para las pruebas.
  final Future<ConsumptionData> Function(DateTime since)? loadConsumption;

  const AdminHomeGrid({
    super.key,
    required this.data,
    required this.working,
    required this.onGenerate,
    required this.onPublish,
    this.onOpenShifts,
    this.onOpenUsers,
    this.onOpenList,
    this.loadConsumption,
  });

  @override
  State<AdminHomeGrid> createState() => _AdminHomeGridState();
}

class _AdminHomeGridState extends State<AdminHomeGrid> {
  // Al girar la tablet o cambiar el tamaño de la ventana las tarjetas cambian
  // de sitio en el árbol: las claves conservan los productos elegidos, la
  // planta abierta y las incidencias ya cargadas.
  final _consumptionKey = GlobalKey();
  final _tonightKey = GlobalKey();
  final _incidentsKey = GlobalKey();

  static const _gap = SizedBox(width: AppSpacing.lg, height: AppSpacing.lg);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (context.legacyUi) return _legacy(width);
          if (width < AppBreakpoints.dashboardMedium) return _small();
          return _wide(large: width >= AppBreakpoints.dashboardLarge);
        },
      );

  Widget get _consumption => ConsumptionCard(
        key: _consumptionKey,
        refreshToken: widget.data,
        load: widget.loadConsumption,
        onOpenList: widget.onOpenList,
      );

  Widget get _tonight => AdminTonightCard(
        key: _tonightKey,
        data: widget.data,
        onOpenShifts: widget.onOpenShifts,
        onOpenUsers: widget.onOpenUsers,
      );

  Widget get _incidents => IncidentsCard(
        key: _incidentsKey,
        margin: context.legacyUi
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: AppSpacing.lg),
      );

  /// Las incidencias se cargan aparte: sin ellas no debe quedar un hueco.
  Widget _incidentsAndForecast() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_incidents, _forecast(5)],
      );

  Widget _forecast(int maxItems) =>
      AdminForecastCard(data: widget.data, maxItems: maxItems);

  Widget _planning({bool horizontal = false}) => AdminPlanningCard(
        data: widget.data,
        working: widget.working,
        onGenerate: widget.onGenerate,
        onPublish: widget.onPublish,
        onOpenUsers: widget.onOpenUsers,
        horizontal: horizontal,
      );

  Widget _column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) _gap,
            children[i],
          ],
        ],
      );

  /// Disposición anterior al rediseño.
  Widget _legacy(double width) {
    if (width >= AppBreakpoints.dashboardLarge) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: _column([_consumption, _planning(horizontal: true)]),
          ),
          _gap,
          Expanded(
            flex: 3,
            child: _column([_tonight, _forecast(6), _incidents]),
          ),
        ],
      );
    }
    if (width >= AppBreakpoints.dashboardMedium) {
      return _column([
        _consumption,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _tonight),
            _gap,
            Expanded(child: _column([_forecast(5), _incidents])),
          ],
        ),
        _planning(horizontal: true),
      ]);
    }
    return _column([
      _tonight,
      _consumption,
      _forecast(5),
      _planning(),
      _incidents,
    ]);
  }

  Widget _small() => _column([
        _tonight,
        _incidentsAndForecast(),
        _planning(),
        _consumption,
      ]);

  Widget _wide({required bool large}) => _column([
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: large ? 5 : 4, child: _tonight),
            _gap,
            Expanded(flex: 4, child: _incidentsAndForecast()),
          ],
        ),
        _planning(horizontal: true),
        _consumption,
      ]);
}
