import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../data/home_data.dart';
import '../../../formats.dart';
import '../../../widgets/app_ui.dart';

/// Qué reponer para la próxima noche, según la previsión de consumo.
class AdminForecastCard extends StatelessWidget {
  final HomeData data;
  final int maxItems;

  const AdminForecastCard({super.key, required this.data, this.maxItems = 5});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = data.forecast;
    final all = result?.items ?? const [];
    final items = all.take(maxItems).toList();
    final hidden = all.length - items.length;

    return AppSectionCard(
      icon: Icons.insights,
      title: 'Previsión · ${formatShortDate(data.nextOpen)}',
      children: [
        if (items.isEmpty)
          MutedText(
            result == null || result.recentNights == 0
                ? 'Sin histórico suficiente para calcular la previsión.'
                : 'Sin productos con consumo registrado para esa noche.',
          )
        else ...[
          MutedText(
            result!.recentNights == 1
                ? 'Según 1 noche comparable'
                : 'Según ${result.recentNights} noches comparables',
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${item.units} uds',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  SizedBox(
                    width: 58,
                    child: Text(
                      '${item.boxes} cajas',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (hidden > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            MutedText(
              hidden == 1 ? 'y 1 producto más' : 'y $hidden productos más',
            ),
          ],
        ],
      ],
    );
  }
}
