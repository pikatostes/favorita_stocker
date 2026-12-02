import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/screens/home/widgets/maintainer_tasks_card.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/tasks.dart';

BarTask _task({
  required String title,
  bool routine = false,
  Set<int> days = const {},
  String? dueDate,
  TaskPriority priority = TaskPriority.normal,
}) =>
    BarTask(
      title: title,
      role: JobPosition.barMaintainer,
      isRoutine: routine,
      routineDays: days,
      dueDate: dueDate,
      priority: priority,
      assignees: const [
        TaskAssignee(userId: 4, name: 'Lucía'),
      ],
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  final now = DateTime(2026, 12, 2); // miércoles

  testWidgets('muestra las rutinarias y las que vencen hoy', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tasks = [
      _task(title: 'Reponer botellines', routine: true, days: {3}),
      _task(title: 'Limpiar tiradores', dueDate: '2026-12-02'),
      _task(title: 'Otra rutina', routine: true, days: {5}),
      _task(title: 'Para mañana', dueDate: '2026-12-03'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MaintainerTasksCard(
            now: now,
            loadTasks: () async => tasks,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tareas de hoy'), findsOneWidget);
    expect(find.text('Reponer botellines'), findsOneWidget);
    expect(find.text('Limpiar tiradores'), findsOneWidget);
    expect(find.text('Otra rutina'), findsNothing);
    expect(find.text('Para mañana'), findsNothing);
    expect(find.text('1 rutinaria · 1 con fecha de hoy'), findsOneWidget);
  });

  testWidgets('el botón abre la pestaña Tareas', (tester) async {
    var opened = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MaintainerTasksCard(
            now: now,
            loadTasks: () async => [
              _task(title: 'Reponer botellines', routine: true, days: {3}),
            ],
            onOpenTasks: () => opened++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ver tareas'));
    await tester.pump();

    expect(opened, 1);
  });
}
