import 'package:flutter/material.dart';

import '../../models.dart';
import '../../prediction.dart';
import '../../theme.dart';
import '../../widgets/cartoon_border.dart';

/// Titular de la portada. Lilita One no tiene más pesos que el normal.
TextStyle landingDisplay(double size, Color color) => TextStyle(
      fontFamily: AppFonts.display,
      fontSize: size,
      height: 1.08,
      color: color,
    );

/// Franja de color a sangre con el contenido centrado.
class LandingBand extends StatelessWidget {
  final Color color;
  final Widget child;

  const LandingBand({super.key, required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return ColoredBox(
      color: color,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: width < 600 ? 20 : 40,
              vertical: width < 900 ? 64 : 104,
            ),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      ),
    );
  }
}

/// Momento de la noche: hora, titular, explicación y una muestra de la app.
class LandingMoment extends StatelessWidget {
  final String hour;
  final String title;
  final String body;
  final Color ink;
  final Color accent;
  final Widget sample;

  /// La muestra ocupa todo el ancho, debajo del texto.
  final bool stacked;

  const LandingMoment({
    super.key,
    required this.hour,
    required this.title,
    required this.body,
    required this.ink,
    required this.accent,
    required this.sample,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final hourText = Text(
            hour,
            style: landingDisplay(wide ? 112 : 68, accent),
          );
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: landingDisplay(wide ? 34 : 27, ink)),
              ),
              const SizedBox(height: 16),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Text(
                  body,
                  style: TextStyle(fontSize: 18, height: 1.55, color: ink),
                ),
              ),
            ],
          );
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                hourText,
                const SizedBox(height: 16),
                copy,
                const SizedBox(height: 40),
                sample,
              ],
            );
          }
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 4, child: hourText),
                    const SizedBox(width: 64),
                    Expanded(flex: 6, child: copy),
                  ],
                ),
                const SizedBox(height: 64),
                sample,
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [hourText, const SizedBox(height: 20), copy],
                ),
              ),
              const SizedBox(width: 64),
              Expanded(flex: 6, child: sample),
            ],
          );
        },
      );
}

/// Muestra del horario de una noche, de 16:00 a 04:00, por plantas.
class ShiftSample extends StatelessWidget {
  const ShiftSample({super.key});

  // Horas desde las 16:00.
  static const _floors = [
    (
      name: 'Planta baja',
      color: AppColors.dinerRed,
      ink: Colors.white,
      shifts: [(name: 'Lucía', start: 0, end: 12)],
    ),
    (
      name: 'Karaoke',
      color: AppColors.midnightBlue,
      ink: Colors.white,
      shifts: [
        (name: 'Marcos', start: 0, end: 5),
        (name: 'Irene', start: 5, end: 12),
      ],
    ),
    (
      name: 'Terraza',
      color: AppColors.dinerTurquoise,
      ink: AppColors.vintageBlack,
      shifts: [
        (name: 'Pablo', start: 5, end: 12),
        (name: 'Nerea', start: 5, end: 12),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final hour = constraints.maxWidth / 12;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final label in const [
                    '16:00',
                    '20:00',
                    '00:00',
                    '04:00'
                  ])
                    Flexible(
                      child: Text(label, maxLines: 1, style: _axis),
                    ),
                ],
              ),
              const Divider(height: 20, color: AppColors.peachSoda),
              for (final floor in _floors) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: Text(
                    floor.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.vintageBlack,
                    ),
                  ),
                ),
                for (final shift in floor.shifts)
                  Container(
                    height: 44,
                    margin: EdgeInsets.only(
                      left: hour * shift.start,
                      right: hour * (12 - shift.end),
                      bottom: 6,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: floor.color,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.vintageBlack,
                        width: 2,
                      ),
                    ),
                    child: Text(
                      shift.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: floor.ink,
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      );

  static const _axis = TextStyle(fontSize: 14, color: AppColors.vintageBlack);
}

/// Muestra de tareas (se pueden marcar) e incidencias en plena noche.
class BoardSample extends StatefulWidget {
  const BoardSample({super.key});

  @override
  State<BoardSample> createState() => _BoardSampleState();
}

class _BoardSampleState extends State<BoardSample> {
  final Map<String, bool> _tasks = {
    'Reponer hielo en la terraza': true,
    'Limpiar grifos de cerveza': false,
    'Revisar los micros del karaoke': false,
  };

  static const _incidents = [
    ('La nevera pequeña no enfría', 'Planta baja', 'En proceso'),
    ('Mesa coja junto a la puerta', 'Terraza', 'Abierta'),
  ];

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.milkWhite,
        shape: const CartoonBorder(
          side: BorderSide(color: AppColors.vintageBlack, width: 3),
          shadow: 6,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _BoardTitle('Tareas'),
              for (final task in _tasks.entries)
                CheckboxListTile(
                  value: task.value,
                  onChanged: (v) =>
                      setState(() => _tasks[task.key] = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: Text(
                    task.key,
                    style: TextStyle(
                      fontSize: 17,
                      color: AppColors.vintageBlack,
                      decoration:
                          task.value ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              const Divider(height: 32, color: AppColors.peachSoda),
              const _BoardTitle('Incidencias'),
              for (final (title, floor, status) in _incidents)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 17,
                                color: AppColors.vintageBlack,
                              ),
                            ),
                            Text(
                              floor,
                              style: const TextStyle(
                                fontSize: 15,
                                color: AppColors.midnightBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        status,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.dinerRed,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

class _BoardTitle extends StatelessWidget {
  final String text;

  const _BoardTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(text, style: landingDisplay(20, AppColors.dinerRed)),
      );
}

/// Ocho viernes de consumo y la previsión que calcula el [Predictor] real.
class ForecastSample extends StatelessWidget {
  const ForecastSample({super.key});

  static const _nights = [52, 61, 48, 66, 58, 72, 69, 78];

  static final int _forecast = () {
    final beer = Product(id: 1, name: 'Cerveza');
    final target = DateTime(2026, 6, 26); // viernes
    final result = Predictor.calculate(
      target: target,
      products: [beer],
      history: {
        for (final (i, units) in _nights.indexed)
          DateTime(2026, 6, 26 - 7 * (_nights.length - i)): {1: units},
      },
    );
    return result.items.single.units;
  }();

  @override
  Widget build(BuildContext context) {
    final values = [..._nights, _forecast];
    final top = values.reduce((a, b) => a > b ? a : b);
    return Semantics(
      label: 'Ejemplo: cervezas de los últimos ocho viernes, '
          '${_nights.join(', ')}. Previsión: $_forecast.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, value) in values.indexed) ...[
                if (i > 0) SizedBox(width: i == _nights.length ? 20 : 6),
                Expanded(
                  flex: i == _nights.length ? 2 : 1,
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$value',
                          style: i == _nights.length
                              ? landingDisplay(32, AppColors.mustardYellow)
                              : const TextStyle(
                                  fontSize: 15,
                                  color: AppColors.vanillaCream,
                                ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 240 * value / top,
                        decoration: BoxDecoration(
                          color: i == _nights.length
                              ? AppColors.mustardYellow
                              : AppColors.dinerTurquoise,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Cervezas, últimos ocho viernes',
                  style: TextStyle(fontSize: 15, color: AppColors.vanillaCream),
                ),
              ),
              SizedBox(width: 16),
              Text(
                'Este viernes',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.mustardYellow,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lista a dos columnas: a quién va dirigido y qué obtiene.
class AudienceList extends StatelessWidget {
  const AudienceList({super.key});

  static const _rows = [
    (
      'Bares y pubs',
      'El encargado prepara el mes, el equipo consulta su turno en el móvil y '
          'la barra apunta lo gastado antes de cerrar.',
    ),
    (
      'Locales con varias zonas',
      'Cada planta lleva su propia lista y su equipo. La terraza tiene además '
          'un stock separado del general.',
    ),
    (
      'Distribuidores de bebida',
      'El consumo queda guardado por producto y por noche: una base clara para '
          'hablar de pedidos con el bar.',
    ),
    (
      'Mantenimiento y servicios',
      'Cada avería llega con su planta, su categoría y su estado, sin '
          'perseguir a nadie por teléfono.',
    ),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (who, what) in _rows) ...[
                const Divider(height: 1, color: AppColors.peachSoda),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 26),
                  child: Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: wide ? constraints.maxWidth * 0.42 : null,
                        child: Text(
                          who,
                          style: landingDisplay(22, AppColors.vintageBlack),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        flex: wide ? 1 : 0,
                        child: Text(
                          what,
                          style: const TextStyle(
                            fontSize: 18,
                            height: 1.5,
                            color: AppColors.vintageBlack,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      );
}
