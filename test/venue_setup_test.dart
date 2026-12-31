import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/prediction.dart';
import 'package:stock_bar/schedule.dart';
import 'package:stock_bar/screens/admin/orders/order_settings_dialogs.dart';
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
    Future<List<VenueSetup>> open(
      WidgetTester tester, {
      Size? size,
      String? error = 'error de prueba', // Se queda en la pantalla.
      bool embedded = false,
    }) async {
      tester.view.physicalSize = size ?? const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <VenueSetup>[];
      await tester.pumpWidget(
        MaterialApp(
          home: VenueSetupScreen(
            embedded: embedded,
            save: (setup) async {
              saved.add(setup);
              if (error == null) venueSetup.value = setup;
              return error;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return saved;
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Guardar cambios'));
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
      await open(tester, size: const Size(320, 4200));
      for (var day = 1; day <= 5; day++) {
        await tester.tap(find.byKey(ValueKey('open-day-$day')));
      }
      await tester.pumpAndSettle();
      expect(find.text('Elige al menos un día de apertura.'), findsOneWidget);
      final button = find.widgetWithText(FilledButton, 'Guardar cambios');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.byTooltip('Quitar Patio'));
      await tester.pumpAndSettle();
      // La principal no se puede quitar.
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await tester.tap(find.text('Sala'));
      await tester.pumpAndSettle();
      expect(find.text('Editar planta'), findsOneWidget);
    });

    testWidgets('cambia las normas del local desde Admin', (tester) async {
      final saved = await open(tester, error: null, embedded: true);
      final button = find.widgetWithText(FilledButton, 'Guardar cambios');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(find.byType(AppBar), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('venue-name')), '');
      await tester.pump();
      expect(find.text('El nombre es obligatorio.'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('venue-name')), 'Café Luna');
      for (final key in [
        'break-short-Más',
        'break-long-after-Menos',
        'forecast-margin-Más',
        'low-stock-Menos',
      ]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pump();
      }
      await tester.tap(find.text('Turnos completos'));
      await tester.enterText(
          find.byKey(const ValueKey('position-manteni')), 'Almacén');
      await tester.pump();
      await save(tester);

      expect(saved.single.name, 'Café Luna');
      expect(saved.single.rules.toJson(), {
        'break_short_after': 360,
        'break_short': 30,
        'break_long_after': 450,
        'break_long': 40,
        'break_all_shifts': false,
        'allow_full_shifts': false,
        'forecast_margin': 15,
        'low_stock_boxes': 0,
        'position_names': {'manteni': 'Almacén'},
      });
      // Sigue en la pestaña, sin nada pendiente.
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(JobPosition.manteni.label, 'Almacén');
    });

    testWidgets('la barra dice qué falta por guardar y permite descartarlo',
        (tester) async {
      await open(tester, size: const Size(1400, 3600), embedded: true);
      expect(find.text('Sin cambios pendientes'), findsOneWidget);
      expect(find.text('Descartar'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('open-day-6')));
      await tester.tap(find.byKey(const ValueKey('forecast-margin-Más')));
      await tester.pump();
      expect(find.text('15%'), findsOneWidget);
      expect(
        find.text('Horario de apertura · Stock y previsión'),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const ValueKey('venue-name')), '');
      await tester.pump();
      expect(find.text('No se puede guardar todavía'), findsOneWidget);
      await tester.tap(find.text('Descartar'));
      await tester.pump();
      expect(find.text('Sin cambios pendientes'), findsOneWidget);
      expect(find.text('10%'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Café Sol'), findsOneWidget);
    });

    testWidgets('los días van en una fila y los botones alineados',
        (tester) async {
      for (final width in [320.0, 932.0, 1312.0]) {
        await open(tester, size: Size(width, 4200), embedded: true);
        expect(
          {
            for (var day = 1; day <= 7; day++)
              tester.getTopLeft(find.byKey(ValueKey('open-day-$day'))).dy,
          },
          hasLength(1),
        );
        for (final side in ['Menos', 'Más']) {
          expect(
            {
              for (final key in [
                'break-short-after',
                'break-short',
                'break-long-after',
                'break-long',
              ])
                tester.getTopLeft(find.byKey(ValueKey('$key-$side'))).dx,
            },
            hasLength(1),
            reason: '$side a $width px',
          );
        }
      }
    });

    testWidgets('reparte las tarjetas en columnas según el ancho',
        (tester) async {
      const titles = [
        'Nombre y logotipo',
        'Horario de apertura',
        'Turnos y descansos',
        'Plantas y zonas',
        'Stock y previsión',
        'Nombres de los puestos',
      ];
      await open(tester, embedded: true);
      final name = find.byKey(const ValueKey('venue-name'));
      await tester.enterText(name, 'Café Luna');
      for (final (width, columns) in [
        (800.0, 1),
        (931.0, 1),
        (932.0, 2),
        (1311.0, 2),
        (1312.0, 3),
        (1920.0, 3),
      ]) {
        tester.view.physicalSize = Size(width, 3600);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          {
            for (final t in titles)
              tester.getTopLeft(find.widgetWithText(Card, t)).dx
          },
          hasLength(columns),
          reason: '$width px',
        );
        // Lo que se está escribiendo sigue ahí, con el foco puesto.
        final field = tester.widget<EditableText>(
          find.descendant(of: name, matching: find.byType(EditableText)),
        );
        expect(field.controller.text, 'Café Luna');
        expect(field.focusNode.hasFocus, isTrue, reason: '$width px');
      }
    });

    testWidgets('un cambio de otro administrador no pisa lo que se edita',
        (tester) async {
      await open(tester, embedded: true);
      VenueSetup named(String name) => VenueSetup.fromJson({
            ..._cafe().toJson(),
            'logo_path': null,
          }, name: name);
      venueSetup.value = named('Café Mar');
      await tester.pump();
      expect(find.widgetWithText(TextField, 'Café Mar'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('venue-name')), 'Café Río');
      venueSetup.value = named('Café Sur');
      await tester.pump();
      expect(find.widgetWithText(TextField, 'Café Río'), findsOneWidget);
    });
  });

  testWidgets('el tipo de caja valida y conserva el resto de medidas',
      (tester) async {
    CrateType? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog<CrateType>(
            context: context,
            builder: (_) => const BoxTypeFormDialog(
              box: CrateType('Cola', 24, 1, 0.5, 3, 6, id: 7),
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('box-trip')), '0');
    await tester.enterText(find.byKey(const ValueKey('box-size')), '1,5');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Debe ser al menos 1.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('box-trip')), '8');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect((result!.id, result!.trip, result!.size), (7, 8, 1.5));
    expect((result!.height, result!.format), (0.5, 3));
  });

  group('normas', () {
    void use(VenueRules rules) => venueSetup.value = VenueSetup(rules: rules);

    test('descansos por duración y turno', () {
      use(const VenueRules());
      int rest(int start, int end) =>
          breakMinutesFor(startMin: start * 60, endMin: end * 60);
      expect([rest(16, 22), rest(16, 23), rest(16, 4), rest(21, 4)],
          [0, 25, 40, 0]);
      use(const VenueRules(
          breakShortAfter: 300, breakShort: 15, breakAllShifts: true));
      expect([rest(16, 22), rest(21, 4)], [15, 15]);
    });

    test('la previsión usa el margen del local', () {
      final product = Product(id: 1, name: 'Agua');
      int forecast() => Predictor.calculate(
            target: DateTime(2026, 6, 26),
            products: [product],
            history: {
              DateTime(2026, 6, 19): {1: 100},
            },
          ).items.single.units;
      use(const VenueRules(forecastMargin: 0));
      expect(forecast(), 100);
      use(const VenueRules(forecastMargin: 50));
      expect(forecast(), 150);
    });

    test('sin turnos completos no se proponen al generar', () {
      use(const VenueRules(allowFullShifts: false));
      expect(ShiftPlanConfig.forVenue().allowFullShifts, isFalse);
    });

    test('una base sin la migración usa los valores por defecto', () {
      final json = {..._cafe().toJson(), 'logo_path': null}..remove('rules');
      expect(VenueSetup.fromJson(json).rules.toJson(),
          const VenueRules().toJson());
    });
  });
}
