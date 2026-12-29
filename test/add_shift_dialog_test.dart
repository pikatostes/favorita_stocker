import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/screens/turnos/schedule/add_shift_dialog.dart';
import 'package:stock_bar/screens/turnos/schedule/shift_form_fields.dart';
import 'package:stock_bar/shifts.dart';

const _users = [
  AppUser(id: 1, name: 'Ana', jobPosition: JobPosition.camarero),
  AppUser(
    id: 2,
    name: 'Luis',
    floor: Floor.karaoke,
    jobPosition: JobPosition.camarero,
  ),
  AppUser(id: 3, name: 'Marta', jobPosition: JobPosition.manteni),
  AppUser(id: 4, name: 'Pau'),
];

Shift _shift({
  int userId = 1,
  Floor floor = Floor.plantaBaja,
  int startMin = 17 * 60,
  int endMin = 20 * 60,
  ShiftStatus status = ShiftStatus.draft,
}) =>
    Shift(
      id: userId,
      date: '2026-10-09',
      userId: userId,
      userName: 'Ana',
      position: JobPosition.camarero,
      positionName: 'Camarero',
      floor: floor,
      startMin: startMin,
      endMin: endMin,
      breakMin: 0,
      status: status,
    );

Future<List<List<Shift>?>> _open(
  WidgetTester tester, {
  List<Shift> dayShifts = const [],
  int? start,
  int? end,
}) async {
  // Ancho de móvil: también comprueba que el formulario no desborda.
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <List<Shift>?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async => results.add(
            await showDialog<List<Shift>>(
              context: context,
              builder: (_) => AddShiftDialog(
                date: '2026-10-09',
                users: _users,
                dayShifts: dayShifts,
                initialStart: start,
                initialEnd: end,
              ),
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String name) =>
    tester
        .widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, name),
        )
        .onChanged !=
    null;

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final save = find.byKey(const ValueKey('save-new-shifts'));

  testWidgets('crea un borrador por persona en la planta y tramo elegidos', (
    tester,
  ) async {
    final results = await _open(tester);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await _tap(tester, find.byKey(const ValueKey('floor-karaoke')));
    await _tap(tester, find.textContaining('Cierre'));
    await _tap(tester, find.text('Ana'));
    await _tap(tester, find.text('Luis'));
    expect(find.text('Añadir 2 turnos'), findsOneWidget);
    await _tap(tester, save);

    final created = results.single!;
    expect(created.map((s) => s.userId), [1, 2]);
    for (final shift in created) {
      expect(shift.floor, Floor.karaoke);
      expect(shift.timeLabel, '21:00–04:00');
      expect(shift.status, ShiftStatus.draft);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sumar gente a una franja publicada la crea publicada', (
    tester,
  ) async {
    final results = await _open(
      tester,
      dayShifts: [_shift(status: ShiftStatus.published)],
      start: 17 * 60,
      end: 20 * 60,
    );
    expect(_enabled(tester, 'Ana'), isFalse);

    await _tap(tester, find.text('Luis'));
    await _tap(tester, save);

    expect(results.single!.single.status, ShiftStatus.published);
    expect(results.single!.single.timeLabel, '17:00–20:00');
  });

  testWidgets('cambiar el horario quita a quien pasa a solaparse', (
    tester,
  ) async {
    await _open(
      tester,
      dayShifts: [_shift()],
      start: 21 * 60,
      end: 4 * 60,
    );
    await _tap(tester, find.text('Ana'));
    expect(find.text('Añadir 1 turno'), findsOneWidget);

    await _tap(tester, find.textContaining('Apertura'));

    expect(_enabled(tester, 'Ana'), isFalse);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
  });

  testWidgets('manteni solo se ofrece en planta baja y sin puesto nunca', (
    tester,
  ) async {
    await _open(tester);
    expect(_enabled(tester, 'Marta'), isTrue);
    expect(_enabled(tester, 'Pau'), isFalse);

    await _tap(tester, find.byKey(const ValueKey('floor-terraza')));
    expect(_enabled(tester, 'Marta'), isFalse);
  });

  test('las franjas existentes sustituyen al tramo habitual igual', () {
    final presets = shiftTimePresets(
      config: const ShiftPlanConfig(),
      floorShifts: [
        _shift(startMin: 21 * 60, endMin: 4 * 60),
        _shift(userId: 2, startMin: 21 * 60, endMin: 4 * 60),
      ],
    );
    expect(
      presets.map((p) => p.label),
      ['2 pers.', 'Apertura', 'Completo'],
    );
  });
}
