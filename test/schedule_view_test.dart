import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/data/schedule_data.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/turnos/schedule/schedule_view.dart';
import 'package:stock_bar/shifts.dart';

ScheduleData _data({List<Shift> shifts = const []}) => ScheduleData(
      shifts: shifts,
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

Shift _shift({
  int userId = 1,
  String userName = 'Ana',
  int startMin = 17 * 60,
  int endMin = 21 * 60,
}) =>
    Shift(
      date: '2026-10-09',
      userId: userId,
      userName: userName,
      position: JobPosition.camarero,
      positionName: 'Camarero',
      floor: Floor.plantaBaja,
      startMin: startMin,
      endMin: endMin,
      breakMin: 0,
    );

Widget _view({
  required bool isAdmin,
  required VoidCallback onGenerateDay,
  VoidCallback? onPublishDay,
  DateTime? selected,
  List<Shift> shifts = const [],
}) =>
    MaterialApp(
      home: Scaffold(
        body: ScheduleView(
          data: _data(shifts: shifts),
          isAdmin: isAdmin,
          month: DateTime(2026, 10),
          selected: selected ?? DateTime(2026, 10, 9),
          onSelectDay: (_) {},
          onMonthChanged: (_) {},
          onGoToday: () {},
          onGenerate: () {},
          onGenerateDay: onGenerateDay,
          onPublish: () {},
          onPublishDay: onPublishDay ?? () {},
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

  testWidgets('el administrador publica solo el día seleccionado', (
    tester,
  ) async {
    var published = 0;
    await tester.pumpWidget(
      _view(
        isAdmin: true,
        onGenerateDay: () {},
        onPublishDay: () => published++,
        shifts: [_shift()],
      ),
    );

    final button = find.byKey(const ValueKey('publish-day'));
    expect(button, findsOneWidget);
    expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();

    expect(published, 1);
  });

  testWidgets('no se puede publicar un día sin borradores', (tester) async {
    await tester.pumpWidget(
      _view(
        isAdmin: true,
        onGenerateDay: () {},
        shifts: [_shift().copyWith(status: ShiftStatus.published)],
      ),
    );

    final button = find.byKey(const ValueKey('publish-day'));
    expect(button, findsOneWidget);
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
  });

  testWidgets('el empleado no ve las acciones de generación', (tester) async {
    await tester.pumpWidget(
      _view(isAdmin: false, onGenerateDay: () {}),
    );

    expect(find.byKey(const ValueKey('generate-day')), findsNothing);
    expect(find.byKey(const ValueKey('publish-day')), findsNothing);
    expect(find.text('Generar mes'), findsNothing);
    expect(find.text('Publicar mes'), findsNothing);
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

  testWidgets('muestra la entrada más temprana y quién entra', (tester) async {
    await tester.pumpWidget(
      _view(
        isAdmin: true,
        onGenerateDay: () {},
        shifts: [
          _shift(userId: 1, userName: 'Ana', startMin: 18 * 60),
          _shift(
            userId: 2,
            userName: 'Luis',
            startMin: 21 * 60,
            endMin: 4 * 60,
          ),
        ],
      ),
    );

    expect(find.byKey(const ValueKey('day-start-line')), findsOneWidget);
    expect(
      find.text('Entrada más temprana 18:00 · Ana'),
      findsOneWidget,
    );
  });
}
