import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../data/home_data.dart';
import '../../../formats.dart';
import '../../../widgets/app_ui.dart';

/// Estado del mes, con las acciones de generar y publicar.
class AdminPlanningCard extends StatelessWidget {
  final HomeData data;
  final bool working;
  final VoidCallback onGenerate;
  final VoidCallback onPublish;

  /// Contadores y acciones a la izquierda y avisos a la derecha, para franjas
  /// anchas.
  final bool horizontal;

  const AdminPlanningCard({
    super.key,
    required this.data,
    required this.working,
    required this.onGenerate,
    required this.onPublish,
    this.horizontal = false,
  });

  @override
  Widget build(BuildContext context) {
    final counts = data.shiftCounts;
    final warnings = data.planningWarnings;

    final stats = Row(
      children: [
        Expanded(
          child: AppStatTile(
            value: '${counts.drafts}',
            label: 'Borradores',
            icon: Icons.edit_note,
            tone: counts.drafts == 0 ? AppTone.neutral : AppTone.warning,
            dense: true,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: AppStatTile(
            value: '${counts.published}',
            label: 'Publicados',
            icon: Icons.publish,
            tone: AppTone.info,
            dense: true,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: AppStatTile(
            value: '${counts.confirmed}',
            label: 'Confirmados',
            icon: Icons.verified_outlined,
            tone: AppTone.success,
            dense: true,
          ),
        ),
      ],
    );
    final alert = warnings.isEmpty
        ? null
        : AlertBanner(
            title: 'Revisar planificación',
            message: warnings.join('\n'),
            tone: AppTone.warning,
            dense: true,
          );
    final actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        FilledButton.icon(
          onPressed: working || !data.hasEligibleUsers ? null : onGenerate,
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Generar mes'),
        ),
        OutlinedButton.icon(
          onPressed: working || counts.drafts == 0 ? null : onPublish,
          icon: const Icon(Icons.publish, size: 18),
          label: const Text('Publicar mes'),
        ),
      ],
    );

    return AppSectionCard(
      icon: Icons.event_note,
      title: 'Planificación · ${formatMonthLabel(data.month)}',
      children: horizontal
          ? [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        stats,
                        if (alert != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          actions,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  // Sin avisos, las acciones ocupan su sitio.
                  Expanded(flex: 4, child: alert ?? actions),
                ],
              ),
            ]
          : [
              stats,
              if (alert != null) ...[
                const SizedBox(height: AppSpacing.md),
                alert,
              ],
              const SizedBox(height: AppSpacing.md),
              actions,
            ],
    );
  }
}
