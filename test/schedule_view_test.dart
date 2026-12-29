import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/data/schedule_data.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/turnos/schedule/add_shift_dialog.dart';
import 'package:stock_bar/screens/turnos/schedule/schedule_view.dart';
import 'package:stock_bar/screens/turnos/schedule/shift_timeline.dart';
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
  String date = '2026-10-09',
  ShiftStatus status = ShiftStatus.draft,
}) =>
    Shift(
      date: date,
      userId: userId,
      userName: userName,
      position: JobPosition.camarero,
      positionName: 'Camarero',
      floor: Floor.plantaBaja,
      startMin: startMin,
      endMin: endMin,
      breakMin: 0,
      status: status,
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

  testWidgets('un día vacío permite añadir turnos a mano', (tester) async {
    await tester.pumpWidget(_view(isAdmin: true, onGenerateDay: () {}));

    final button = find.byKey(const ValueKey('add-shift'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byType(AddShiftDialog), findsOneWidget);
  });

  testWidgets('el «+» de una franja abre el alta con su horario', (
    tester,
  ) async {
    await tester.pumpWidget(
      _view(isAdmin: true, onGenerateDay: () {}, shifts: [_shift()]),
    );

    final button = find.byTooltip('Añadir a 17:00–21:00');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final dialog = tester.widget<AddShiftDialog>(find.byType(AddShiftDialog));
    expect(dialog.initialStart, 17 * 60);
    expect(dialog.initialEnd, 21 * 60);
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
    expect(find.byKey(const ValueKey('add-shift')), findsNothing);
    expect(find.textContaining('Generar mes'), findsNothing);
    expect(find.textContaining('Publicar mes'), findsNothing);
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

  testWidgets('distingue los días en borrador de los publicados', (
    tester,
  ) async {
    await tester.pumpWidget(
      _view(
        isAdmin: true,
        onGenerateDay: () {},
        shifts: [
          _shift(date: '2026-10-09'),
          _shift(
            date: '2026-10-16',
            userId: 2,
            userName: 'Luis',
            status: ShiftStatus.published,
          ),
        ],
      ),
    );

    final cs = Theme.of(tester.element(find.byType(ScheduleView))).colorScheme;
    expect(_dayFill(tester, '9'), cs.secondaryContainer);
    expect(_dayFill(tester, '16'), cs.primary);
  });

  testWidgets('resalta la franja del usuario con la sesión activa', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShiftTimeline(
            shifts: [
              _shift(userId: 7, userName: 'Ana'),
              _shift(userId: 8, userName: 'Luis'),
            ],
            currentUserId: 7,
            onEdit: (_) {},
            onDelete: (_) {},
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('current-user-slot')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Ana.*tu turno')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp(r'Luis.*tu turno')),
      findsNothing,
    );

    semantics.dispose();
  });
}

Color? _dayFill(WidgetTester tester, String label) {
  final container = find
      .ancestor(of: find.text(label), matching: find.byType(Container))
      .first;
  final decoration =
      tester.widget<Container>(container).decoration as BoxDecoration?;
  return decoration?.color;
}
