import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/admin/calendario.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/theme.dart';

Product _product(int id, String name, String category) => Product.fromRow({
      'id': id,
      'name': name,
      'category': category,
      'group_name': name,
      'units_per_box': 24,
    });

Future<void> _pump(
  WidgetTester tester, {
  Map<String, SpecialDay> special = const {},
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppPalettes.diner.light,
      home: Scaffold(
        body: CalendarioScreen(
          embedded: true,
          initialDay: DateTime(2025, 12, 30),
          load: () async => CalendarData(
            {
              '2025-12-30': {
                Floor.plantaBaja: {1: 20, 2: 4},
              },
            },
            special,
            {
              1: _product(1, 'Cola', 'Refrescos y zumos'),
              2: _product(2, 'Tercio', 'Cervezas'),
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  testWidgets('la leyenda solo explica las excepciones del mes',
      (tester) async {
    await _pump(tester);
    expect(find.text('Con lista'), findsOneWidget);
    expect(find.text('Excepción'), findsNothing);
  });

  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets('resume el día y su excepción a $width px', (tester) async {
      await _pump(tester, width: width, special: {
        '2025-12-30': SpecialDay('2025-12-30', open: true, note: 'navidades'),
        '2025-12-24': SpecialDay('2025-12-24', open: false),
      });
      expect(find.text('Excepción'), findsOneWidget);
      expect(find.text('Cierre extra'), findsOneWidget);
      expect(find.text('Noche trabajada'), findsOneWidget);
      expect(find.text('botellines gastados'), findsOneWidget);
      expect(find.text('Apertura excepcional'), findsOneWidget);
      expect(find.text('Navidades'), findsOneWidget);
    });
  }

  testWidgets('quitar la excepción pide confirmación', (tester) async {
    await _pump(tester, special: {
      '2025-12-30': SpecialDay('2025-12-30', open: true),
    });
    expect(find.text('Quitar excepción'), findsNothing);
    await tester.tap(find.byTooltip('Opciones de la excepción'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar excepción'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('volverá al horario habitual'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Apertura excepcional'), findsOneWidget);
  });
}
