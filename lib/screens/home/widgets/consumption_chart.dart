import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../app_design.dart';
import '../../../data/consumption_stats.dart';
import '../../../formats.dart';
import '../../../theme.dart';
import '../../../widgets/app_ui.dart';

/// Máximo de productos comparables: con más líneas la gráfica no se lee.
const int kMaxConsumptionSeries = 5;

// Colores de la guía. Mostaza, turquesa y melocotón contrastan poco sobre
// blanco: por eso las líneas llevan contorno de tinta y cada posición, además,
// su propia forma. Los oscuros solo los usan las paletas anteriores.
const _lightColors = [
  AppColors.dinerRed,
  AppColors.dinerTurquoise,
  AppColors.mustardYellow,
  AppColors.midnightBlue,
  AppColors.peachSoda,
];
// Modo legacy: validados para daltonismo en este orden; no reordenar.
const _legacyLightColors = [
  Color(0xFF257DE0),
  Color(0xFFF47230),
  Color(0xFF00B894),
  Color(0xFFF2A600),
  Color(0xFFEE7FAC),
];
const _darkColors = [
  Color(0xFF338CED),
  Color(0xFFE76624),
  Color(0xFF00A888),
  Color(0xFFD28E05),
  Color(0xFFE24D8B),
];

Color consumptionColor(BuildContext context, int slot) =>
    Theme.of(context).brightness == Brightness.dark
        ? _darkColors[slot]
        : context.legacyUi
            ? _legacyLightColors[slot]
            : _lightColors[slot];

/// Serie de un producto. [slot] fija su color y su forma.
class ConsumptionSeries {
  final int slot;
  final String name;
  final List<int> values;

  const ConsumptionSeries({
    required this.slot,
    required this.name,
    required this.values,
  });
}

/// Etiqueta de un punto: noche, semana o mes.
String consumptionBucketLabel(DateTime date, ConsumptionBucket bucket) =>
    switch (bucket) {
      ConsumptionBucket.night => formatShortDate(date),
      ConsumptionBucket.week => 'Semana del ${formatDayMonth(date)}',
      ConsumptionBucket.month => formatMonthLabel(date),
    };

/// Marca de la leyenda, con el mismo color y forma que los puntos.
class ConsumptionMarker extends StatelessWidget {
  final int slot;

  const ConsumptionMarker({super.key, required this.slot});

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: const Size(22, 12),
        painter: _MarkerPainter(
          slot,
          consumptionColor(context, slot),
          outlined: !context.legacyUi,
        ),
      );
}

class _MarkerPainter extends CustomPainter {
  final int slot;
  final Color color;

  /// Con contorno de tinta; en modo legacy no lo lleva.
  final bool outlined;

  const _MarkerPainter(this.slot, this.color, {required this.outlined});

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    for (final (stroke, width) in _strokes(color, outlined: outlined)) {
      canvas.drawLine(
        Offset(0, middle),
        Offset(size.width, middle),
        Paint()
          ..color = stroke
          ..strokeWidth = width,
      );
    }
    _drawMarker(
      canvas,
      slot,
      Offset(size.width / 2, middle),
      color,
      outlined: outlined,
    );
  }

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.slot != slot || old.color != color || old.outlined != outlined;
}

/// Tinta de los contornos de líneas y marcas.
const _ink = AppColors.vintageBlack;

/// Trazos de una línea, de abajo arriba.
List<(Color, double)> _strokes(Color color, {required bool outlined}) =>
    outlined ? [(_ink, 4.5), (color, 2.5)] : [(color, 2)];

void _drawMarker(
  Canvas canvas,
  int slot,
  Offset center,
  Color color, {
  required bool outlined,
}) {
  if (outlined) {
    _drawShape(
      canvas,
      slot,
      center,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.5,
    );
  }
  _drawShape(canvas, slot, center, Paint()..color = color);
}

void _drawShape(Canvas canvas, int slot, Offset center, Paint paint) {
  const r = 4.5;
  Path polygon(List<Offset> points) =>
      Path()..addPolygon([for (final p in points) center + p * r], true);
  switch (slot) {
    case 0:
      canvas.drawCircle(center, r, paint);
    case 1:
      canvas.drawRect(Rect.fromCircle(center: center, radius: r - 0.5), paint);
    case 2:
      canvas.drawPath(
        polygon(const [Offset(0, -1.2), Offset(1.15, 0.9), Offset(-1.15, 0.9)]),
        paint,
      );
    case 3:
      canvas.drawPath(
        polygon(const [
          Offset(0, -1.3),
          Offset(1.3, 0),
          Offset(0, 1.3),
          Offset(-1.3, 0),
        ]),
        paint,
      );
    default:
      canvas.drawPath(
        polygon(
            const [Offset(0, 1.2), Offset(1.15, -0.9), Offset(-1.15, -0.9)]),
        paint,
      );
  }
}

/// Valor que debe abarcar el eje para que un pico aislado no aplaste el resto.
///
/// En cada producto se descartan los valores que superan 2,5 veces su tercer
/// cuartil. El recorte solo se aplica si de verdad libera espacio; si no,
/// devuelve el máximo real.
int consumptionAxisMax(Iterable<List<int>> series) {
  var max = 0;
  var typical = 0;
  for (final values in series) {
    final sorted = values.where((value) => value > 0).toList()..sort();
    if (sorted.isEmpty) continue;
    max = math.max(max, sorted.last);
    final limit = sorted.length < 5
        ? sorted.last
        : sorted[(sorted.length * 0.75).floor()] * 2.5;
    typical = math.max(
      typical,
      sorted.lastWhere((value) => value <= limit),
    );
  }
  return max > typical * 1.6 ? typical : max;
}

/// Valores que quedan por encima del eje, de mayor a menor.
List<({int index, String name, int value})> consumptionPeaks(
  Iterable<ConsumptionSeries> series,
  int axisTop,
) =>
    [
      for (final item in series)
        for (final (index, value) in item.values.indexed)
          if (value > axisTop) (index: index, name: item.name, value: value),
    ]..sort((a, b) => b.value.compareTo(a.value));

/// Gráfica de líneas del consumo. Al pasar el ratón, tocar o arrastrar muestra
/// los valores de todos los productos en ese punto.
class ConsumptionChart extends StatefulWidget {
  final List<DateTime> buckets;
  final ConsumptionBucket bucket;
  final List<ConsumptionSeries> series;
  final double height;

  const ConsumptionChart({
    super.key,
    required this.buckets,
    required this.bucket,
    required this.series,
    this.height = 220,
  });

  @override
  State<ConsumptionChart> createState() => _ConsumptionChartState();
}

class _ConsumptionChartState extends State<ConsumptionChart> {
  static const _tooltipWidth = 190.0;

  int? _active;

  @override
  void didUpdateWidget(ConsumptionChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Otro periodo tiene otros puntos: el índice marcado deja de valer.
    if (oldWidget.bucket != widget.bucket ||
        oldWidget.buckets.length != widget.buckets.length) {
      _active = null;
    }
  }

  void _select(double dx, _ChartLayout layout) {
    final index = layout.indexAt(dx);
    if (index != _active) setState(() => _active = index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = (theme.textTheme.bodySmall ?? const TextStyle())
        .copyWith(color: scheme.onSurfaceVariant, fontSize: 11);
    final textScaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxValue =
            widget.series.expand((series) => series.values).fold(0, math.max);
        final layout = _ChartLayout(
          size: Size(constraints.maxWidth, widget.height),
          count: widget.buckets.length,
          maxValue: maxValue,
          // En modo legacy el eje abarca siempre el máximo real.
          axisMax: theme.legacyUi
              ? maxValue
              : consumptionAxisMax(
                  widget.series.map((series) => series.values),
                ),
          labelScale: textScaler.scale(11) / 11,
        );
        final active = _active;

        final chart = Semantics(
          label: 'Gráfica de consumo ${widget.bucket.label} de '
              '${widget.series.map((series) => series.name).join(', ')}. '
              'Los valores están disponibles en la vista de tabla.',
          child: MouseRegion(
            onHover: (event) => _select(event.localPosition.dx, layout),
            onExit: (_) => setState(() => _active = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _select(details.localPosition.dx, layout),
              onHorizontalDragUpdate: (details) =>
                  _select(details.localPosition.dx, layout),
              child: SizedBox(
                height: widget.height,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ChartPainter(
                          layout: layout,
                          buckets: widget.buckets,
                          bucket: widget.bucket,
                          series: widget.series,
                          colors: [
                            for (final series in widget.series)
                              consumptionColor(context, series.slot),
                          ],
                          outlined: !theme.legacyUi,
                          active: active,
                          grid: scheme.outlineVariant,
                          crosshair: scheme.outline,
                          labelStyle: labelStyle,
                          textScaler: textScaler,
                        ),
                      ),
                    ),
                    if (active != null)
                      Positioned(
                        top: 0,
                        left: _tooltipLeft(layout, active),
                        width: _tooltipWidth,
                        child: IgnorePointer(child: _tooltip(active)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (!layout.clipped) return chart;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            chart,
            const SizedBox(height: AppSpacing.xs),
            _peakNote(layout.top),
          ],
        );
      },
    );
  }

  /// Dice qué pico se sale de la escala, cuándo y de qué producto. No supone
  /// la causa: puede ser una noche fuerte o un error al apuntar la lista.
  Widget _peakNote(int top) {
    final number = NumberFormat.decimalPattern('es');
    final peaks = consumptionPeaks(widget.series, top);
    final peak = peaks.first;
    final date = widget.buckets[peak.index];
    final when = switch (widget.bucket) {
      ConsumptionBucket.night => 'el ${formatDayMonth(date)}',
      ConsumptionBucket.week => 'en la semana del ${formatDayMonth(date)}',
      ConsumptionBucket.month => 'en ${formatMonthLabel(date).toLowerCase()}',
    };
    final others = peaks.length - 1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.trending_up,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: MutedText(
            'Pico inusual $when: ${number.format(peak.value)} uds de '
            '${peak.name}'
            '${others == 0 ? '' : ' (y $others más)'}. Se recorta en la '
            'gráfica; revisa la lista si no te cuadra.',
          ),
        ),
      ],
    );
  }

  /// El recuadro se coloca al lado contrario del borde más cercano.
  double _tooltipLeft(_ChartLayout layout, int index) {
    final x = layout.x(index);
    final left = x < layout.size.width / 2 ? x + 12 : x - _tooltipWidth - 12;
    return left.clamp(0, math.max(0.0, layout.size.width - _tooltipWidth));
  }

  Widget _tooltip(int index) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              consumptionBucketLabel(widget.buckets[index], widget.bucket),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            for (final series in widget.series)
              Row(
                children: [
                  ConsumptionMarker(slot: series.slot),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '${series.values[index]}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      series.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Geometría de la gráfica, compartida por el dibujo y el puntero.
class _ChartLayout {
  final Size size;
  final int count;
  final int step;
  final int top;
  final Rect plot;

  /// Hay valores por encima del eje, que se dibujan recortados arriba.
  final bool clipped;

  const _ChartLayout._(
    this.size,
    this.count,
    this.step,
    this.top,
    this.plot,
    this.clipped,
  );

  factory _ChartLayout({
    required Size size,
    required int count,
    required int maxValue,
    required int axisMax,
    required double labelScale,
  }) {
    final step = _niceStep(axisMax);
    final top = math.max(1, (axisMax / step).ceil()) * step;
    final clipped = maxValue > top;
    final left =
        (NumberFormat.decimalPattern('es').format(top).length * 7 + 10) *
            labelScale;
    return _ChartLayout._(
      size,
      count,
      step,
      top,
      Rect.fromLTRB(
        left,
        // Hueco para el valor de los picos recortados.
        clipped ? 24 * labelScale : 10,
        size.width - 10,
        size.height - 24 * labelScale,
      ),
      clipped,
    );
  }

  /// Paso «redondo» (1, 2, 5 × 10ⁿ) que deja como mucho unas cuatro líneas.
  static int _niceStep(int maxValue) {
    var base = 1;
    while (true) {
      for (final factor in const [1, 2, 5]) {
        if (factor * base * 4 >= maxValue) return factor * base;
      }
      base *= 10;
    }
  }

  double x(int index) => count <= 1
      ? plot.center.dx
      : plot.left + plot.width * index / (count - 1);

  double y(int value) => plot.bottom - plot.height * math.min(value, top) / top;

  int indexAt(double dx) => count <= 1
      ? 0
      : ((dx - plot.left) / plot.width * (count - 1))
          .round()
          .clamp(0, count - 1);
}

class _ChartPainter extends CustomPainter {
  final _ChartLayout layout;
  final List<DateTime> buckets;
  final ConsumptionBucket bucket;
  final List<ConsumptionSeries> series;
  final List<Color> colors;
  final bool outlined;
  final int? active;
  final Color grid;
  final Color crosshair;
  final TextStyle labelStyle;
  final TextScaler textScaler;

  const _ChartPainter({
    required this.layout,
    required this.buckets,
    required this.bucket,
    required this.series,
    required this.colors,
    required this.outlined,
    required this.active,
    required this.grid,
    required this.crosshair,
    required this.labelStyle,
    required this.textScaler,
  });

  TextPainter _text(String value) => TextPainter(
        text: TextSpan(text: value, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final plot = layout.plot;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final number = NumberFormat.decimalPattern('es');
    for (var value = 0; value <= layout.top; value += layout.step) {
      final y = layout.y(value);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final label = _text(number.format(value));
      label.paint(
        canvas,
        Offset(plot.left - label.width - 8, y - label.height / 2),
      );
    }
    _paintDates(canvas);

    if (active != null) {
      final x = layout.x(active!);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = crosshair
          ..strokeWidth = 1,
      );
    }

    // Con muchos puntos las formas se solaparían; solo se marca el activo y el
    // último, que basta para identificar la línea.
    final roomy = layout.count <= 1 || plot.width / (layout.count - 1) >= 16;
    for (var s = 0; s < series.length; s++) {
      final values = series[s].values;
      final points = [
        for (var i = 0; i < values.length; i++)
          Offset(layout.x(i), layout.y(values[i])),
      ];
      if (points.isEmpty) continue;
      final line = Path()..addPolygon(points, false);
      for (final (stroke, width) in _strokes(colors[s], outlined: outlined)) {
        canvas.drawPath(
          line,
          Paint()
            ..color = stroke
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..strokeJoin = StrokeJoin.round,
        );
      }
      for (var i = 0; i < points.length; i++) {
        if (roomy || i == active || i == points.length - 1) {
          _drawMarker(
            canvas,
            series[s].slot,
            points[i],
            colors[s],
            outlined: outlined,
          );
        }
      }
    }
    if (layout.clipped) _paintPeaks(canvas, number);
  }

  /// Valor real de los picos recortados, sobre su punto y sin pisarse.
  void _paintPeaks(Canvas canvas, NumberFormat number) {
    var nextFree = double.negativeInfinity;
    for (var i = 0; i < layout.count; i++) {
      final value = series.map((s) => s.values[i]).fold(0, math.max);
      if (value <= layout.top) continue;
      final label = _text(number.format(value));
      final left = (layout.x(i) - label.width / 2)
          .clamp(0.0, math.max(0.0, layout.size.width - label.width))
          .toDouble();
      if (left < nextFree) continue;
      label.paint(canvas, Offset(left, layout.plot.top - label.height - 7));
      nextFree = left + label.width + 4;
    }
  }

  /// Fechas del eje, a intervalos regulares y sin pisarse.
  void _paintDates(Canvas canvas) {
    final format = bucket == ConsumptionBucket.month
        ? DateFormat('MMM yy', 'es')
        : DateFormat('d MMM', 'es');
    final labels = [for (final date in buckets) _text(format.format(date))];
    final widest = labels.fold(0.0, (w, label) => math.max(w, label.width));
    final stride = buckets.length <= 1
        ? 1
        : math.max(
            1,
            ((widest + 8) * (buckets.length - 1) / layout.plot.width).ceil(),
          );
    var nextFree = double.negativeInfinity;
    for (var i = 0; i < buckets.length; i += stride) {
      final label = labels[i];
      final left = (layout.x(i) - label.width / 2)
          .clamp(0.0, math.max(0.0, layout.size.width - label.width))
          .toDouble();
      if (left < nextFree) continue;
      label.paint(canvas, Offset(left, layout.plot.bottom + 6));
      nextFree = left + label.width + 4;
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
