import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/schedule.dart';
import 'package:stock_bar/screens/turnos/schedule/plan_config_dialog.dart';
import 'package:stock_bar/screens/venue_setup.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/venue_setup.dart';
import 'package:stock_bar/widgets/app_logo.dart';

const _sala = Floor('sala', 'Sala', 'Sala');
const _patio = Floor('patio', 'Patio', 'Patio', ownStock: true);
const _vieja = Floor('vieja', 'Bodega', 'Bod.', active: false);

/// Cafetería: de lunes a viernes, de 8:00 a 17:00.
VenueSetup _cafe() => VenueSetup(
      name: 'Café Sol',
      openWeekdays: const {1, 2, 3, 4, 5},
      openMin: 8 * 60,
      changeMin: 13 * 60,
      closeMin: 17 * 60,
      dayStartMin: 6 * 60,
      floors: const [_sala, _patio, _vieja],
    );

void main() {
  setUp(() => venueSetup.value = _cafe());
  tearDown(() => venueSetup.value = VenueSetup());

  group('plantas', () {
    test('solo se ofrecen las que están en uso', () {
      expect(Floor.values, [_sala, _patio]);
      expect(Floor.main, _sala);
      expect(Floor.withOwnStock, _patio);
      expect(Floor.including([_vieja, _sala, null]), [_sala, _patio, _vieja]);
    });

    test('una planta retirada o desconocida conserva sus datos', () {
      expect(Floor.fromDb('vieja').label, 'Bodega');
      expect(Floor.fromDb('otra').db, 'otra');
      expect(Floor.fromDb('otra').active, isFalse);
      expect(Floor.fromDb(null), _sala);
    });

    test('mantenimiento trabaja en la principal', () {
      const user = AppUser(
        name: 'Ana',
        floor: _patio,
        jobPosition: JobPosition.manteni,
      );
      expect(user.effectiveFloor, _sala);
    });

    test('la cuenta trae la configuración de su local', () {
      final setup = _cafe();
      final user = AppUser.fromRow({
        'id': 1,
        'name': 'Ana',
        'active': 1,
        'establishment_id': 2,
        'establishment_name': 'Café Sol',
        'floor': 'patio',
        'setup': {
          ...setup.toJson(),
          'logo_path': null,
          'floors': [for (final floor in setup.floors) floor.toJson()],
        },
      });
      expect(user.setup, setup);
      expect(user.floor.label, 'Patio');
    });
  });

  group('horario', () {
    test('un local de día no arrastra la jornada anterior', () {
      final monday = DateTime(2026, 1, 5);
      expect(Schedule.serviceDay(DateTime(2026, 1, 5, 7)), monday);
      expect(
          Schedule.serviceDay(DateTime(2026, 1, 5, 3)), DateTime(2026, 1, 4));
      expect(
          Schedule.isOpenNow(DateTime(2026, 1, 5, 7, 59), const {}), isFalse);
      expect(Schedule.isOpenNow(DateTime(2026, 1, 5, 8), const {}), isTrue);
      expect(Schedule.isOpenNow(DateTime(2026, 1, 5, 17), const {}), isFalse);
      expect(Schedule.nextService(DateTime(2026, 1, 5, 12), const {}), monday);
      expect(
        Schedule.nextService(DateTime(2026, 1, 5, 18), const {}),
        DateTime(2026, 1, 6),
      );
      // Entrar a las 8:00 va antes que entrar a las 13:00.
      expect(serviceAxisMinute(8 * 60), lessThan(serviceAxisMinute(13 * 60)));
    });

    test('un local de noche sigue abierto de madrugada', () {
      venueSetup.value = VenueSetup();
      const special = <String, SpecialDay>{};
      // Sábado a las 3:00: sigue la noche del viernes.
      expect(Schedule.isOpenNow(DateTime(2026, 1, 3, 3), special), isTrue);
      expect(Schedule.isOpenNow(DateTime(2026, 1, 3, 4), special), isFalse);
      expect(Schedule.isOpenNow(DateTime(2026, 1, 3, 15), special), isFalse);
      // Domingo a las 3:00 sí; lunes a las 3:00 no.
      expect(Schedule.isOpenNow(DateTime(2026, 1, 4, 3), special), isTrue);
      expect(Schedule.isOpenNow(DateTime(2026, 1, 5, 3), special), isFalse);
    });

    test('valida el orden de las horas', () {
      expect(_cafe().hoursError, isNull);
      expect(VenueSetup().hoursError, isNull);
      expect(VenueSetup(openWeekdays: const {}).hoursError, isNotNull);
      expect(VenueSetup(changeMin: 15 * 60).hoursError, isNotNull);
      expect(VenueSetup(dayStartMin: 3 * 60).hoursError, isNotNull);
      expect(VenueSetup(dayStartMin: 17 * 60).hoursError, isNotNull);
      // Discoteca: el cambio de turno también cae de madrugada.
      expect(
        VenueSetup(
          openMin: 23 * 60,
          changeMin: 2 * 60,
          closeMin: 6 * 60,
          dayStartMin: 12 * 60,
        ).hoursError,
        isNull,
      );
    });
  });

  test('el generador usa el horario y las plantas del local', () {
    AppUser user(int id, Floor floor) => AppUser(
          id: id,
          name: 'U$id',
          floor: floor,
          opener: true,
          jobPosition: JobPosition.camarero,
        );
    final shifts = ShiftGenerator.generateMonth(
      month: DateTime(2026, 10),
      users: [user(1, _patio), user(2, _sala), user(3, _sala)],
      specialDays: const {},
    );
    expect(shifts.map((s) => DateTime.parse(s.date).weekday).toSet(),
        {1, 2, 3, 4, 5});
    expect(shifts.map((s) => s.startMin).toSet(), {8 * 60, 13 * 60});
    expect(shifts.map((s) => s.endMin).toSet(), {13 * 60, 17 * 60});
    expect(shifts.take(3).map((s) => s.floor), [_sala, _sala, _patio]);
    expect(shiftPlanConfigNotifier.value, ShiftPlanConfig.forVenue());
  });

  testWidgets('sin logotipo se muestra el nombre del local', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
          home: Scaffold(
              body: Row(children: [
        Expanded(child: AppLogo()),
      ]))),
    );
    expect(find.text('Café Sol'), findsOneWidget);
    venueSetup.value = VenueSetup();
    await tester.pump();
    expect(find.text(appName), findsOneWidget);
    // La placa se ajusta al texto.
    expect(tester.getSize(find.byType(Container)).width, lessThan(300));
  });

  group('pantalla de configuración', () {
    Future<List<VenueSetup>> open(WidgetTester tester, {Size? size}) async {
      tester.view.physicalSize = size ?? const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <VenueSetup>[];
      await tester.pumpWidget(
        MaterialApp(
          home: VenueSetupScreen(
            save: (setup) async {
              saved.add(setup);
              return 'error de prueba'; // Se queda en la pantalla.
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return saved;
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Guardar horario y plantas'));
      await tester.pumpAndSettle();
    }

    testWidgets('añade una planta y cambia los días', (tester) async {
      final saved = await open(tester);
      expect(find.text('Bodega'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('open-day-6')));
      await tester.tap(find.text('Añadir planta'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('floor-name')), 'sala');
      await tester.tap(find.text('Aceptar'));
      await tester.pumpAndSettle();
      expect(find.text('Ya hay una planta con ese nombre.'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('floor-name')), 'Azotea');
      await tester.tap(find.text('Aceptar'));
      await tester.pumpAndSettle();
      await save(tester);

      final json = saved.single.toJson();
      expect(json['open_weekdays'], [1, 2, 3, 4, 5, 6]);
      expect(
        (json['floors']! as List).map((f) => (f as Map)['key']),
        ['sala', 'patio', ''],
      );
    });

    testWidgets('avisa antes de quitar una planta con stock', (tester) async {
      final saved = await open(tester);
      await tester.tap(find.byTooltip('Quitar Patio'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(find.textContaining('se suma al general'), findsOneWidget);
      expect(saved, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pumpAndSettle();
      expect(saved.single.openFloors, [_sala]);
    });

    testWidgets('no deja sin días ni sin plantas y cabe en un móvil',
        (tester) async {
      await open(tester, size: const Size(320, 2400));
      for (var day = 1; day <= 5; day++) {
        await tester.tap(find.byKey(ValueKey('open-day-$day')));
      }
      await tester.pumpAndSettle();
      expect(find.text('Elige al menos un día de apertura.'), findsOneWidget);
      final button =
          find.widgetWithText(FilledButton, 'Guardar horario y plantas');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.byTooltip('Quitar Patio'));
      await tester.pumpAndSettle();
      final remove = find.ancestor(
          of: find.byIcon(Icons.delete_outline),
          matching: find.byType(IconButton));
      expect(tester.widget<IconButton>(remove).onPressed, isNull);
      await tester.tap(find.text('Sala'));
      await tester.pumpAndSettle();
      expect(find.text('Editar planta'), findsOneWidget);
    });
  });
}
