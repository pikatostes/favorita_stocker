import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/app_design.dart';
import 'package:stock_bar/screens/tasks.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/tasks.dart';
import 'package:stock_bar/theme.dart';
import 'package:stock_bar/widgets/app_ui.dart';

BarTask _task(int id, String status, {String role = 'camarero'}) =>
    BarTask.fromRow({
      'id': id,
      'title': 'Tarea $id',
      'details': '',
      'is_routine': false,
      'routine_days': '',
      'role_key': role,
      'priority': 'alta',
      'status': status,
      'due_date': '2099-12-15',
      'created_at': '2026-12-01T10:00:00Z',
    });

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppPalettes.favorita.light,
      home: Scaffold(
        body: TasksScreen(
          user: const AppUser(id: 1, name: 'Ana', role: UserRole.admin),
          load: () async => (
            tasks: [
              _task(1, 'pendiente'),
              _task(2, 'completada'),
              _task(3, 'completada', role: 'manteni'),
            ],
            users: <AppUser>[],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets('los contadores filtran a $width px', (tester) async {
      await _pump(tester, Size(width, 1200));
      expect(find.text('Todas 3'), findsOneWidget);
      expect(find.text('Pendientes 1'), findsOneWidget);
      expect(find.text('Completadas 2'), findsOneWidget);

      final done = find.byKey(const ValueKey('task-status-completada'));
      await tester.ensureVisible(done);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(find.text('Tarea 1'), findsNothing);
      expect(find.text('Tarea 2'), findsOneWidget);
      // Los demás contadores no cambian al filtrar.
      expect(find.text('Pendientes 1'), findsOneWidget);

      final role = find.byKey(const ValueKey('task-role'));
      await tester.ensureVisible(role);
      await tester.tap(role);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Mantenimiento'));
      await tester.pumpAndSettle();
      expect(find.text('Completadas 1'), findsOneWidget);
      expect(find.text('Tarea 2'), findsNothing);
      expect(find.text('Tarea 3'), findsOneWidget);

      await tester.ensureVisible(done);
      await tester.tap(done);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const ValueKey('task-status-todas')),
            )
            .selected,
        isTrue,
      );
    });
  }

  testWidgets('la prioridad se atenúa al completar y la fecha va en minúscula',
      (tester) async {
    await _pump(tester, const Size(390, 1200));
    final tones = [
      for (final pill in tester.widgetList<StatusPill>(
        find.widgetWithText(StatusPill, 'Alta'),
      ))
        pill.tone,
    ];
    expect(tones, [AppTone.danger, AppTone.neutral, AppTone.neutral]);
    expect(find.text('Para el mar 15 dic'), findsNWidgets(3));
  });

  testWidgets('borrar está en el menú y pide confirmación', (tester) async {
    await _pump(tester, const Size(390, 1200));
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    await tester.tap(find.byTooltip('Opciones de la tarea').first);
    await tester.pumpAndSettle();
    expect(find.text('Marcar como completada'), findsOneWidget);
    expect(find.text('Marcar como pendiente'), findsNothing);
    expect(find.text('Editar tarea'), findsOneWidget);
    await tester.tap(find.text('Borrar tarea'));
    await tester.pumpAndSettle();
    expect(find.text('¿Quieres borrar «Tarea 1»?'), findsOneWidget);
  });
}
