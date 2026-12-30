import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app_design.dart';
import '../../../data/home_data.dart';
import '../../../formats.dart';
import '../../../widgets/app_ui.dart';

/// Qué reponer para la próxima noche, según la previsión de consumo.
class AdminForecastCard extends StatefulWidget {
  final HomeData data;

  /// Productos visibles antes de desplegar el resto.
  final int maxItems;

  const AdminForecastCard({super.key, required this.data, this.maxItems = 5});

  @override
  State<AdminForecastCard> createState() => _AdminForecastCardState();
}

class _AdminForecastCardState extends State<AdminForecastCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = NumberFormat.decimalPattern('es');
    final data = widget.data;
    final result = data.forecast;
    final all = result?.items ?? const [];
    final hidden = all.length - widget.maxItems;
    final items = _expanded ? all : all.take(widget.maxItems).toList();
    final more = hidden == 1 ? 'y 1 producto más' : 'y $hidden productos más';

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
                    '${number.format(item.units)} uds',
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  SizedBox(
                    width: 64 * MediaQuery.textScalerOf(context).scale(12) / 12,
                    child: Text(
                      formatCount(item.boxes, 'caja', 'cajas'),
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
            if (theme.legacyUi)
              MutedText(more)
            else ...[
              const Divider(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                    foregroundColor: theme.colorScheme.onSurface,
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 6,
                    ),
                    textStyle: theme.textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  iconAlignment: IconAlignment.end,
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(_expanded ? 'Ver menos' : more),
                ),
              ),
            ],
          ],
        ],
      ],
    );
  }
}
