import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/data/schedule_data.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/turnos/schedule/schedule_view.dart';
import 'package:stock_bar/shifts.dart';

ScheduleData _data() => ScheduleData(
      shifts: const [],
      users: const [
        AppUser(
          id: 1,
          name: 'Ana',
          floor: Floor.plantaBaja,
          jobPosition: JobPosition.camarero,
          opener: true,
        ),
      ],
      special: const <String, SpecialDay>{},
    );

Widget _view({
  required bool isAdmin,
  required VoidCallback onGenerateDay,
  DateTime? selected,
}) =>
    MaterialApp(
      home: Scaffold(
        body: ScheduleView(
          data: _data(),
          isAdmin: isAdmin,
          month: DateTime(2026, 10),
          selected: selected ?? DateTime(2026, 10, 9),
          onSelectDay: (_) {},
          onMonthChanged: (_) {},
          onGoToday: () {},
          onGenerate: () {},
          onGenerateDay: onGenerateDay,
          onPublish: () {},
          onEditShift: (_) {},
          onDeleteShift: (_) {},
          onCreateShifts: (_) async {},
        ),
      ),
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  testWidgets('el administrador ve y usa «Generar día»', (tester) async {
    var generated = 0;
    await tester.pumpWidget(
      _view(isAdmin: true, onGenerateDay: () => generated++),
    );

    final button = find.byKey(const ValueKey('generate-day'));
    expect(button, findsOneWidget);

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();

    expect(generated, 1);
  });

  testWidgets('el empleado no ve las acciones de generación', (tester) async {
    await tester.pumpWidget(
      _view(isAdmin: false, onGenerateDay: () {}),
    );

    expect(find.byKey(const ValueKey('generate-day')), findsNothing);
    expect(find.text('Generar mes'), findsNothing);
  });

  testWidgets('no ofrece generar en un día cerrado', (tester) async {
    await tester.pumpWidget(
      _view(
        isAdmin: true,
        onGenerateDay: () {},
        selected: DateTime(2026, 10, 7), // miércoles
      ),
    );

    expect(find.byKey(const ValueKey('generate-day')), findsNothing);
  });
}
