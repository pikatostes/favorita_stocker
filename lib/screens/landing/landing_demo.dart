import 'package:flutter/material.dart';

import '../../models.dart';
import '../../planner.dart';
import '../../theme.dart';
import 'crate_art.dart';
import 'landing_sections.dart';

const Color _colaRed = Color(0xFFC4502F);

final List<({Product product, Color color})> _drinks = [
  (
    product: Product(
      id: 1,
      name: 'Cerveza',
      box: const CrateType('Cerveza', 24, 1, 1, 2, 5),
    ),
    color: AppColors.ambarDorado,
  ),
  (
    product: Product(
      id: 2,
      name: 'Refresco de cola',
      box: const CrateType('Cola', 24, 1, 0.5, 1, 6),
    ),
    color: _colaRed,
  ),
  (
    product: Product(
      id: 3,
      name: 'Agua',
      box: const CrateType('Agua', 20, 2, 1, 3, 5),
    ),
    color: AppColors.azulClaro,
  ),
];

/// Demo de montaje: usa el mismo [Planner] que la aplicación.
class CrateDemo extends StatefulWidget {
  const CrateDemo({super.key});

  @override
  State<CrateDemo> createState() => _CrateDemoState();
}

class _CrateDemoState extends State<CrateDemo> {
  static const double _max = 96;

  final Map<int, int> _qty = {1: 74, 2: 45, 3: 20};

  @override
  Widget build(BuildContext context) {
    final plan = Planner.build(
      [for (final d in _drinks) d.product],
      _qty,
      preferFull: true,
    );
    final controls = _buildControls(context);
    final result = _buildResult(context, plan);
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 760
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [controls, const SizedBox(height: 32), result],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: controls),
                const SizedBox(width: 64),
                Expanded(flex: 6, child: result),
              ],
            ),
    );
  }

  Widget _buildControls(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Mueve lo que se ha gastado esta noche',
          style: text.titleMedium?.copyWith(color: AppColors.cremaClara),
        ),
        const SizedBox(height: 20),
        for (final drink in _drinks) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  drink.product.name,
                  style: text.bodyLarge?.copyWith(color: AppColors.tintaClara),
                ),
              ),
              Text(
                '${_qty[drink.product.id]}',
                style: landingDisplay(24, drink.color),
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 6,
              activeTrackColor: drink.color,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              thumbColor: drink.color,
              overlayColor: drink.color.withValues(alpha: 0.18),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            ),
            child: Slider(
              max: _max,
              divisions: _max.toInt(),
              value: _qty[drink.product.id]!.toDouble(),
              semanticFormatterCallback: (v) =>
                  '${drink.product.name}: ${v.round()} botellines',
              onChanged: (v) =>
                  setState(() => _qty[drink.product.id!] = v.round()),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildResult(BuildContext context, Plan plan) {
    final text = Theme.of(context).textTheme;
    final crates = plan.crates.length;
    final trips = plan.trips.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            crates == 0
                ? 'Nada que subir'
                : '$crates ${crates == 1 ? 'caja' : 'cajas'}, '
                    '$trips ${trips == 1 ? 'viaje' : 'viajes'}',
            style: landingDisplay(34, AppColors.cremaClara),
          ),
        ),
        for (final (i, trip) in plan.trips.indexed) ...[
          const SizedBox(height: 20),
          Text(
            'Viaje ${i + 1}: carro al ${trip.percent} %',
            style: text.bodyMedium?.copyWith(color: AppColors.grisCalido),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final crate in trip.crates)
                CrateArt(
                  width: 118,
                  capacity: crate.capacity,
                  color: AppColors.maderaTostada,
                  caps: [
                    for (final line in crate.lines)
                      for (var n = 0; n < line.qty; n++)
                        _drinks
                            .firstWhere((d) => d.product.id == line.product.id)
                            .color,
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}
