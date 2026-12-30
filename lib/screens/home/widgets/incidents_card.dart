import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../formats.dart';
import '../../../incidents.dart';
import '../../../widgets/app_ui.dart';
import '../../incidents.dart';

/// Resumen de incidencias para Inicio.
///
/// Se carga aparte del resto del panel para que un fallo del listado no rompa
/// el Inicio. Cualquier usuario puede abrir el listado completo y declarar una
/// incidencia desde el botón de acción de esa pantalla.
class IncidentsCard extends StatefulWidget {
  /// Carga alternativa para las pruebas.
  final Future<List<Incident>> Function()? load;

  /// Separación propia: desaparece con la tarjeta mientras no hay datos.
  final EdgeInsets margin;

  const IncidentsCard({super.key, this.load, this.margin = EdgeInsets.zero});

  @override
  State<IncidentsCard> createState() => _IncidentsCardState();
}

class _IncidentsCardState extends State<IncidentsCard> {
  late Future<List<Incident>> _future = _load();
  late final VoidCallback _stopWatching;

  Future<List<Incident>> _load() => (widget.load ?? Db.i.incidents)();

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  @override
  void initState() {
    super.initState();
    _stopWatching = Db.i.watchTables(const {'incident'}, _reload);
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  Future<void> _openList({bool startNew = false}) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => IncidentsScreen(startNew: startNew),
        ),
      );

  /// Contenido en modo legacy: resumen arriba y botón destacado abajo.
  List<Widget> _legacyBody(
    ThemeData theme,
    String summary,
    List<Incident> active,
  ) =>
      [
        MutedText(summary),
        const SizedBox(height: AppSpacing.sm),
        if (active.isEmpty)
          Text(
            'Todo en orden. No hay incidencias activas.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (final incident in active) _row(theme, incident),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () => _openList(startNew: true),
            icon: const Icon(Icons.add_alert_outlined, size: 18),
            label: const Text('Reportar incidencia'),
          ),
        ),
      ];

  Widget _row(ThemeData theme, Incident incident) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(
              incident.category.icon,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    incident.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${incident.floor.label} · '
                    '${incident.category.label}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            StatusPill(
              label: incident.status.label,
              tone: incident.status == IncidentStatus.open
                  ? AppTone.warning
                  : AppTone.info,
              dense: true,
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<List<Incident>>(
      future: _future,
      builder: (context, snapshot) {
        // Es información secundaria: si aún no ha cargado o falla, no se
        // muestra nada para no dejar un hueco roto en el panel.
        if (!snapshot.hasData) return const SizedBox.shrink();

        final incidents = snapshot.data!;
        final open = incidents
            .where((incident) => incident.status == IncidentStatus.open)
            .toList(growable: false);
        final inProgress = incidents
            .where((incident) => incident.status == IncidentStatus.inProgress)
            .toList(growable: false);
        final active = [...open, ...inProgress].take(3).toList(growable: false);
        final legacy = theme.legacyUi;
        final summary = (legacy ? incidents : active).isEmpty
            ? (legacy
                ? 'Sin incidencias registradas'
                : 'Todo en orden, sin incidencias activas')
            : '${formatCount(open.length, 'abierta', 'abiertas')} · '
                '${inProgress.length} en proceso';

        return AppSectionCard(
          margin: widget.margin,
          icon: Icons.report_problem_outlined,
          title: 'Incidencias',
          trailing: TextButton.icon(
            onPressed: () => _openList(),
            icon: const Icon(Icons.arrow_forward, size: 17),
            label: const Text('Ver todas'),
          ),
          children: legacy
              ? _legacyBody(theme, summary, active)
              : [
                  for (final incident in active) _row(theme, incident),
                  if (active.isNotEmpty) const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    children: [
                      MutedText(summary),
                      OutlinedButton.icon(
                        onPressed: () => _openList(startNew: true),
                        icon: const Icon(Icons.add_alert_outlined, size: 18),
                        label: const Text('Reportar'),
                      ),
                    ],
                  ),
                ],
        );
      },
    );
  }
}
