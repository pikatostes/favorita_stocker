import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/home/widgets/consumption_card.dart';
import 'package:stock_bar/screens/home/widgets/consumption_chart.dart';
import 'package:stock_bar/theme.dart';

final _products = [
  for (final (index, name) in const [
    'Cruzcampo',
    'Coca-Cola',
    'Nestea',
    'Aquarius',
    'Ginger Ale',
    'Agua',
  ].indexed)
    Product(id: index + 1, name: name, groupName: name, category: 'Bebidas'),
];

final _history = {
  '2026-12-11': {1: 1200, 2: 300, 3: 24, 4: 6},
  '2026-12-18': {1: 960, 2: 410, 3: 40},
  '2026-12-19': {1: 1100, 2: 380, 3: 12},
};

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(1200, 1000),
  Future<ConsumptionData> Function(DateTime since)? load,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppPalettes.favorita.light,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConsumptionCard(
          now: DateTime(2026, 12, 29),
          load: load ?? (_) async => (products: _products, history: _history),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

List<String> _names(WidgetTester tester) => [
      for (final series in tester
          .widget<ConsumptionChart>(find.byType(ConsumptionChart))
          .series)
        series.name,
    ];

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  for (final size in const [Size(375, 1000), Size(1200, 1000)]) {
    testWidgets('propone los más consumidos a ${size.width.toInt()} px', (
      tester,
    ) async {
      await _pump(tester, size: size);
      expect(_names(tester), ['Cruzcampo', 'Coca-Cola', 'Nestea']);
      expect(find.text('3.260 uds'), findsOneWidget);

      await tester.tapAt(tester.getCenter(find.byType(ConsumptionChart)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Semana del'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('añade productos hasta el máximo y conserva los colores', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Elegir productos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('consumo-producto-1')));
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Coca-Cola', 'Nestea']);

    await tester.tap(find.text('Elegir productos'));
    await tester.pumpAndSettle();
    for (final id in [4, 5, 6]) {
      final tile = find.byKey(ValueKey('consumo-producto-$id'));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
    final blocked = find.byKey(const ValueKey('consumo-producto-1'));
    // La lista es perezosa: hay que volver arriba para que exista la fila.
    await tester.scrollUntilVisible(
      blocked,
      -100,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(tester.widget<CheckboxListTile>(blocked).onChanged, isNull);
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();

    final series =
        tester.widget<ConsumptionChart>(find.byType(ConsumptionChart)).series;
    expect({
      for (final s in series) s.name: s.slot
    }, {
      'Coca-Cola': 1,
      'Nestea': 2,
      'Aquarius': 0,
      'Ginger Ale': 3,
      'Agua': 4,
    });
  });

  testWidgets('cambia de periodo y muestra la tabla', (tester) async {
    final requested = <DateTime>[];
    await _pump(tester, load: (since) async {
      requested.add(since);
      return (products: _products, history: _history);
    });
    await tester.tap(find.text('1 año'));
    await tester.pumpAndSettle();
    expect(requested.last, DateTime(2026, 1));

    await tester.tap(find.byTooltip('Ver tabla'));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('Diciembre 2026'), findsOneWidget);
  });

  testWidgets('si falla la carga permite reintentar', (tester) async {
    var fail = true;
    await _pump(tester, load: (_) async {
      if (fail) throw StateError('Sin conexión.');
      return (products: _products, history: _history);
    });
    expect(find.textContaining('Sin conexión.'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(ConsumptionChart), findsOneWidget);
  });

  test('un pico aislado no fija la escala de la gráfica', () {
    final normal = [for (var i = 0; i < 11; i++) 80 + i * 4];
    expect(consumptionAxisMax([normal]), 120);
    expect(
        consumptionAxisMax([
          [...normal, 4000]
        ]),
        120);
    // Un producto que se vende mucho más no es un pico.
    expect(
      consumptionAxisMax([
        normal,
        [for (final v in normal) v * 10],
      ]),
      1200,
    );
    expect(consumptionAxisMax([const <int>[]]), 0);
  });

  testWidgets('avisa cuando recorta un pico', (tester) async {
    await _pump(tester,
        load: (_) async => (
              products: _products,
              history: {
                for (var day = 1; day <= 28; day += 3)
                  '2026-12-${'$day'.padLeft(2, '0')}': {1: 90},
                for (var day = 1; day <= 28; day += 7)
                  '2026-11-${'$day'.padLeft(2, '0')}': {
                    1: day == 8 ? 9000 : 90
                  },
                for (var day = 1; day <= 28; day += 7)
                  '2026-10-${'$day'.padLeft(2, '0')}': {1: 90},
              },
            ));
    expect(
      find.textContaining(
        'Pico inusual en la semana del 2 nov: 9.000 uds de '
        '${_products.first.name}',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
