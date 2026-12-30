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
    final legacy = context.legacyUi;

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
            tone: legacy ? AppTone.info : AppTone.neutral,
            dense: true,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: AppStatTile(
            value: '${counts.confirmed}',
            label: 'Confirmados',
            icon: Icons.verified_outlined,
            tone: legacy ? AppTone.success : AppTone.neutral,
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
    // Solo se destaca el paso que toca: publicar si hay borradores; generar si
    // quedan noches sin cubrir. En modo legacy se destaca siempre generar.
    final canGenerate = !working && data.hasEligibleUsers;
    const generateIcon = Icon(Icons.auto_awesome, size: 18);
    const generateLabel = Text('Generar mes');
    final generate =
        legacy || (counts.drafts == 0 && data.openDaysWithoutShifts > 0)
            ? FilledButton.icon(
                onPressed: canGenerate ? onGenerate : null,
                icon: generateIcon,
                label: generateLabel,
              )
            : OutlinedButton.icon(
                onPressed: canGenerate ? onGenerate : null,
                icon: generateIcon,
                label: generateLabel,
              );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (legacy) ...[
              generate,
              OutlinedButton.icon(
                onPressed: working || counts.drafts == 0 ? null : onPublish,
                icon: const Icon(Icons.publish, size: 18),
                label: const Text('Publicar mes'),
              ),
            ] else ...[
              if (counts.drafts > 0)
                FilledButton.icon(
                  onPressed: working ? null : onPublish,
                  icon: const Icon(Icons.publish, size: 18),
                  label: Text('Publicar mes (${counts.drafts})'),
                ),
              generate,
            ],
          ],
        ),
        if (counts.drafts == 0 && !legacy) ...[
          const SizedBox(height: AppSpacing.sm),
          const MutedText('No hay borradores pendientes de publicar'),
        ],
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
