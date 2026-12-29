import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/app_design.dart';
import 'package:stock_bar/data/home_data.dart';
import 'package:stock_bar/data/schedule_data.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/screens/home/home_content.dart';
import 'package:stock_bar/screens/home/widgets/consumption_card.dart';
import 'package:stock_bar/screens/home/widgets/incidents_card.dart';
import 'package:stock_bar/screens/turnos/schedule/schedule_view.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/theme.dart';
import 'package:stock_bar/widgets/app_ui.dart';
import 'package:stock_bar/widgets/month_calendar.dart';

AppUser _user({UserRole role = UserRole.admin, String name = 'Alejandro'}) =>
    AppUser(
      id: 1,
      name: name,
      surname: 'Ribera',
      role: role,
      jobPosition: JobPosition.camarero,
      opener: true,
    );

HomeData _homeData() => HomeData(
      now: DateTime(2026, 11, 9, 20, 30),
      serviceDay: DateTime(2026, 11, 9),
      focusDay: DateTime(2026, 11, 9),
      nextOpen: DateTime(2026, 11, 10),
      openNow: true,
      opensLaterToday: false,
      special: const {},
      users: [_user(), _user(role: UserRole.employee, name: 'Lucía')],
      monthShifts: const [
        Shift(
          date: '2026-11-09',
          userId: 1,
          userName: 'Alejandro Ribera',
          position: JobPosition.camarero,
          positionName: 'Camarero',
          floor: Floor.plantaBaja,
          startMin: 16 * 60,
          endMin: 24 * 60,
          breakMin: 25,
          status: ShiftStatus.published,
        ),
      ],
      focusShifts: const [
        Shift(
          date: '2026-11-09',
          userId: 1,
          userName: 'Alejandro Ribera',
          position: JobPosition.camarero,
          positionName: 'Camarero',
          floor: Floor.plantaBaja,
          startMin: 16 * 60,
          endMin: 24 * 60,
          breakMin: 25,
          status: ShiftStatus.published,
        ),
      ],
      myUpcoming: const [
        Shift(
          date: '2026-11-09',
          userId: 1,
          userName: 'Alejandro Ribera',
          position: JobPosition.camarero,
          positionName: 'Camarero',
          floor: Floor.plantaBaja,
          startMin: 16 * 60,
          endMin: 24 * 60,
          breakMin: 25,
          status: ShiftStatus.published,
        ),
      ],
      mySchedulePending: false,
      forecast: null,
      nightList: null,
    );

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ScheduleData _scheduleData() => ScheduleData(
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
      special: <String, SpecialDay>{},
    );

Widget _scheduleView({double? width}) {
  final view = ScheduleView(
    data: _scheduleData(),
    isAdmin: true,
    month: DateTime(2026, 10),
    selected: DateTime(2026, 10, 9),
    onSelectDay: (_) {},
    onMonthChanged: (_) {},
    onGoToday: () {},
    onGenerate: () {},
    onGenerateDay: () {},
    onPublish: () {},
    onPublishDay: () {},
    onEditShift: (_) {},
    onDeleteShift: (_) {},
    onCreateShifts: (_) async {},
  );
  return MaterialApp(
    home: Scaffold(
      body: width == null
          ? view
          : Center(child: SizedBox(width: width, child: view)),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('breakpoint amplio', () {
    test('se activa desde 1440 px y amplía solo las vistas operativas', () {
      expect(AppBreakpoints.wideMin, 1440);
      expect(AppBreakpoints.isWide(1439), isFalse);
      expect(AppBreakpoints.isWide(1440), isTrue);
      expect(
        AppBreakpoints.operationalWidth(1439),
        AppBreakpoints.contentMaxWidth,
      );
      expect(
        AppBreakpoints.operationalWidth(1440),
        AppBreakpoints.wideContentMaxWidth,
      );
    });
  });

  group('Inicio en escritorio amplio', () {
    for (final size in const [Size(390, 844), Size(1440, 900)]) {
      testWidgets('integra Incidencias solo en ${size.width.toInt()} px', (
        tester,
      ) async {
        await _setSize(tester, size);
        final isWide = size.width >= AppBreakpoints.wideMin;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppPalettes.favorita.dark,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  // Simula el ancho útil que deja el menú lateral en 1440.
                  width: isWide ? 1184 : size.width,
                  height: size.height,
                  child: HomeContent(
                    data: _homeData(),
                    user: _user(),
                    working: false,
                    onGenerate: () {},
                    onPublish: () {},
                    onOpenPlan: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // En amplio Incidencias se monta dentro del mismo marco que el resto
        // del panel; en móvil se conserva la tarjeta separada y perezosa.
        if (size.width >= AppBreakpoints.wideMin) {
          expect(find.byType(IncidentsCard), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byType(IncidentsCard),
              matching: find.byType(AppContentFrame),
            ),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }

    for (final role in UserRole.values) {
      testWidgets('el consumo solo lo ve el administrador (${role.name})', (
        tester,
      ) async {
        await _setSize(tester, const Size(1440, 2000));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppPalettes.favorita.dark,
            home: Scaffold(
              body: HomeContent(
                data: _homeData(),
                user: AppUser(id: 1, name: 'Ana', role: role),
                working: false,
                onGenerate: () {},
                onPublish: () {},
                onOpenPlan: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(ConsumptionCard),
          role == UserRole.admin ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group('Horario en escritorio amplio', () {
    testWidgets('separa calendario y detalle en columnas sin desbordes', (
      tester,
    ) async {
      await _setSize(tester, const Size(1440, 900));
      // Ancho útil real dentro del menú lateral de escritorio.
      await tester.pumpWidget(_scheduleView(width: 1184));
      await tester.pumpAndSettle();

      final calendar = find.byType(MonthCalendar);
      final generate = find.byKey(const ValueKey('generate-day'));
      expect(calendar, findsOneWidget);
      expect(generate, findsOneWidget);
      expect(
        tester.getTopLeft(generate).dx,
        greaterThan(tester.getTopRight(calendar).dx),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('en móvil el detalle sigue apilado bajo el calendario', (
      tester,
    ) async {
      await _setSize(tester, const Size(390, 844));
      await tester.pumpWidget(_scheduleView());
      await tester.pumpAndSettle();

      final calendar = find.byType(MonthCalendar);
      final generate = find.byKey(const ValueKey('generate-day'));
      await tester.ensureVisible(generate);
      expect(
        tester.getTopLeft(generate).dy,
        greaterThan(tester.getBottomLeft(calendar).dy - 1),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
