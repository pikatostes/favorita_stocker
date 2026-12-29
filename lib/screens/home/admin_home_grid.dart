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
/// El tamaño de cada tarjeta sigue su prioridad: consumo (análisis, donde más
/// tiempo se pasa), noche, previsión, planificación e incidencias.
///
/// - Estrecho: una columna, con la noche primero para verla sin desplazarse.
/// - Medio: consumo a todo el ancho, noche junto a previsión e incidencias, y
///   planificación como franja horizontal.
/// - Grande: consumo como zona principal con la planificación debajo, y un
///   lateral operativo con la noche, la previsión y las incidencias.
class AdminHomeGrid extends StatefulWidget {
  final HomeData data;
  final bool working;
  final VoidCallback onGenerate;
  final VoidCallback onPublish;

  /// Carga alternativa del consumo para las pruebas.
  final Future<ConsumptionData> Function(DateTime since)? loadConsumption;

  const AdminHomeGrid({
    super.key,
    required this.data,
    required this.working,
    required this.onGenerate,
    required this.onPublish,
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
          if (width >= AppBreakpoints.dashboardLarge) return _large();
          if (width >= AppBreakpoints.dashboardMedium) return _medium();
          return _small();
        },
      );

  Widget get _consumption => ConsumptionCard(
        key: _consumptionKey,
        refreshToken: widget.data,
        load: widget.loadConsumption,
      );

  Widget get _tonight => AdminTonightCard(key: _tonightKey, data: widget.data);

  Widget get _incidents => IncidentsCard(key: _incidentsKey);

  Widget _forecast(int maxItems) =>
      AdminForecastCard(data: widget.data, maxItems: maxItems);

  Widget _planning({bool horizontal = false}) => AdminPlanningCard(
        data: widget.data,
        working: widget.working,
        onGenerate: widget.onGenerate,
        onPublish: widget.onPublish,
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

  Widget _small() => _column([
        _tonight,
        _consumption,
        _forecast(5),
        _planning(),
        _incidents,
      ]);

  Widget _medium() => _column([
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

  Widget _large() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: _column([
              _consumption,
              _planning(horizontal: true),
            ]),
          ),
          _gap,
          Expanded(
              flex: 3, child: _column([_tonight, _forecast(6), _incidents])),
        ],
      );
}
