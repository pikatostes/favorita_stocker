import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/data/home_data.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/schedule.dart';
import 'package:stock_bar/screens/home/admin_home_grid.dart';
import 'package:stock_bar/screens/home/widgets/admin_forecast_card.dart';
import 'package:stock_bar/screens/home/widgets/admin_planning_card.dart';
import 'package:stock_bar/screens/home/widgets/admin_tonight_card.dart';
import 'package:stock_bar/screens/home/widgets/consumption_card.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/legacy/legacy_theme.dart';

final _products = [
  for (final (index, name) in const [
    'Cruzcampo',
    'Coca-Cola',
    'Nestea',
    'Aquarius',
    'Ginger Ale',
    'Agua Cristal',
    'Royal Bliss',
  ].indexed)
    Product(id: index + 1, name: name, groupName: name),
];

HomeData _data() {
  final date = DateTime(2026, 12, 18);
  final names = ['Ana Ruiz', 'Luis Gil', 'Marta Sanz', 'Pablo Mora'];
  final shifts = [
    for (var i = 0; i < names.length; i++)
      Shift(
        date: '2026-12-18',
        userId: i + 1,
        userName: names[i],
        position: JobPosition.camarero,
        positionName: 'Camarero',
        floor: i < 3 ? Floor.plantaBaja : Floor.karaoke,
        startMin: 16 * 60,
        endMin: 60,
        breakMin: 25,
        status: i == 0 ? ShiftStatus.draft : ShiftStatus.published,
      ),
  ];
  return HomeData(
    now: DateTime(2026, 12, 18, 20),
    serviceDay: date,
    focusDay: date,
    nextOpen: date,
    openNow: true,
    opensLaterToday: false,
    special: const {},
    users: const [],
    monthShifts: shifts,
    focusShifts: shifts,
    myUpcoming: const [],
    mySchedulePending: false,
    forecast: ForecastResult(
      [for (final p in _products) Forecast(p, 960 ~/ p.id!)],
      8,
      0,
    ),
    nightList: null,
  );
}

Future<ConsumptionData> _load(DateTime _) async {
  final today = Schedule.day(DateTime.now());
  return (
    products: _products,
    history: {
      for (var i = 0; i < 12; i++)
        Schedule.fmt(DateTime(today.year, today.month, today.day - i * 7)): {
          1: 900 + (i * 137) % 400,
          2: 400 + (i * 91) % 250,
          3: 80 + (i * 53) % 120,
        },
    },
  );
}

Future<void> _pump(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: LegacyPalettes.favorita.dark,
    home: Scaffold(
      body: SingleChildScrollView(
        child: AdminHomeGrid(
          data: _data(),
          working: false,
          onGenerate: () {},
          onPublish: () {},
          loadConsumption: _load,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Rect rect(WidgetTester tester, Type type) =>
      tester.getRect(find.byType(type));

  for (final width in const [343.0, 599.0]) {
    testWidgets('en estrecho (${width.toInt()}) apila con la noche primero', (
      tester,
    ) async {
      await _pump(tester, width);
      final order = [
        AdminTonightCard,
        ConsumptionCard,
        AdminForecastCard,
        AdminPlanningCard,
      ].map((type) => rect(tester, type)).toList();
      for (var i = 1; i < order.length; i++) {
        expect(order[i].top, greaterThan(order[i - 1].bottom));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in const [600.0, 976.0, 1039.0]) {
    testWidgets('en medio (${width.toInt()}) el consumo ocupa la fila', (
      tester,
    ) async {
      await _pump(tester, width);
      final consumption = rect(tester, ConsumptionCard);
      final tonight = rect(tester, AdminTonightCard);
      final forecast = rect(tester, AdminForecastCard);
      expect(consumption.width, width);
      expect(tonight.top, greaterThan(consumption.bottom));
      expect(forecast.top, tonight.top);
      expect(forecast.left, greaterThan(tonight.right));
      expect(rect(tester, AdminPlanningCard).width, width);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in const [1040.0, 1136.0, 1592.0]) {
    testWidgets('en grande (${width.toInt()}) el consumo es la mayor', (
      tester,
    ) async {
      await _pump(tester, width);
      final consumption = rect(tester, ConsumptionCard);
      final tonight = rect(tester, AdminTonightCard);
      final forecast = rect(tester, AdminForecastCard);
      final planning = rect(tester, AdminPlanningCard);
      expect(tonight.top, consumption.top);
      expect(tonight.left, greaterThan(consumption.right));
      expect(planning.top, greaterThan(consumption.bottom));
      expect(planning.width, consumption.width);
      expect(forecast.top, greaterThan(tonight.bottom));
      expect(forecast.left, tonight.left);
      double area(Rect r) => r.width * r.height;
      for (final other in [tonight, forecast, planning]) {
        expect(area(consumption), greaterThan(area(other)));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('al redimensionar conserva los productos elegidos', (
    tester,
  ) async {
    await _pump(tester, 1136);
    await tester.tap(find.byTooltip('Quitar Cruzcampo'));
    await tester.pumpAndSettle();
    for (final width in const [800.0, 343.0, 1136.0]) {
      await _pump(tester, width);
      expect(find.byTooltip('Quitar Cruzcampo'), findsNothing);
      expect(find.byTooltip('Quitar Coca-Cola'), findsOneWidget);
    }
  });
}
