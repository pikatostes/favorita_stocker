import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../data/home_data.dart';
import '../../../formats.dart';
import '../../../shifts.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/shift_ui.dart';
import 'team_summary.dart';

/// Turnos de la noche de foco, con los avisos de plantas sin opener.
class AdminTonightCard extends StatelessWidget {
  final HomeData data;

  /// Abre el horario en la noche de foco.
  final VoidCallback? onOpenShifts;

  /// Abre el listado de usuarios, donde se decide quién puede abrir.
  final VoidCallback? onOpenUsers;

  const AdminTonightCard({
    super.key,
    required this.data,
    this.onOpenShifts,
    this.onOpenUsers,
  });

  @override
  Widget build(BuildContext context) {
    final legacy = context.legacyUi;
    // En modo legacy se cuentan los borradores de todo el mes.
    final drafts = legacy
        ? data.shiftCounts.drafts
        : data.focusShifts
            .where((shift) => shift.status == ShiftStatus.draft)
            .length;
    final areas = data.focusShifts.map((shift) => shift.floor).toSet().length;
    final dayStart = DayShiftStart.fromShifts(data.focusShifts);
    final title =
        '${data.focusIsTonight ? 'Esta noche' : 'Próxima noche'} · ${formatShortDate(data.focusDay)}';

    return AppSectionCard(
      prominent: true,
      icon: Icons.nightlife,
      title: title,
      trailing: drafts == 0 && !legacy
          ? null
          : StatusPill(
              label: drafts == 0
                  ? 'Sin borradores'
                  : formatCount(drafts, 'borrador', 'borradores'),
              tone: drafts == 0 ? AppTone.neutral : AppTone.warning,
              dense: true,
            ),
      children: [
        TeamSummary(
          people: data.focusShifts.length,
          areas: areas,
        ),
        // Con una sola área, la hora ya está junto a cada persona.
        if (dayStart != null && (legacy || areas > 1)) ...[
          SizedBox(height: legacy ? AppSpacing.md : AppSpacing.sm),
          DayStartLine(start: dayStart, dense: true, byFloor: !legacy),
        ],
        const SizedBox(height: AppSpacing.md),
        FloorShiftTabs(
          shifts: data.focusShifts,
          avatars: AppUser.avatarPaths(data.users),
          noOpener: data.floorsWithoutOpener,
          noOpenerAction: onOpenUsers == null || legacy
              ? null
              : TextButton(
                  onPressed: onOpenUsers,
                  child: const Text('Asignar'),
                ),
          emptyLabel: legacy
              ? 'Sin turnos generados en esta planta.'
              : 'Sin turnos en esta planta',
          emptyAction: onOpenShifts == null || legacy
              ? null
              : OutlinedButton.icon(
                  onPressed: onOpenShifts,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Asignar turnos'),
                ),
        ),
      ],
    );
  }
}
