import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/notifications.dart';
import 'package:stock_bar/notifications/notice_navigation.dart';
import 'package:stock_bar/shifts.dart';
import 'package:stock_bar/widgets/notification_bell.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _shift({
  int id = 1,
  int userId = 7,
  String status = 'publicado',
  String date = '2026-12-11',
  String floor = 'terraza',
  int start = 21 * 60,
  int end = 4 * 60,
}) =>
    {
      'id': id,
      'user_id': userId,
      'status': status,
      'date': date,
      'floor': floor,
      'start_min': start,
      'end_min': end,
    };

Map<String, dynamic> _night({
  int id = 4,
  int listNo = 2,
  String date = '2026-12-11',
  String floor = 'planta_baja',
  Object? confirmedAt = '2026-12-11T23:00:00Z',
  Object? finalizedAt,
}) =>
    {
      'id': id,
      'list_no': listNo,
      'date': date,
      'floor': floor,
      'confirmed_at': confirmedAt,
      'finalized_at': finalizedAt,
    };

PostgresChangePayload _payload(
  PostgresChangeEvent event,
  Map<String, dynamic> newRecord, {
  Map<String, dynamic> oldRecord = const {},
  String table = 'night',
}) =>
    PostgresChangePayload(
      schema: 'public',
      table: table,
      commitTimestamp: DateTime(2026, 12, 11),
      eventType: event,
      newRecord: newRecord,
      oldRecord: oldRecord,
      errors: null,
    );

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  group('publishedShiftNotice', () {
    test('avisa al empleado de un turno insertado ya publicado', () {
      final notice = publishedShiftNotice(
        event: PostgresChangeEvent.insert,
        oldRecord: const {},
        newRecord: _shift(),
        currentUserId: 7,
      );

      expect(notice, isNotNull);
      expect(notice!.shiftId, 1);
      expect(notice.floor, Floor.terraza);
      expect(notice.startMin, 21 * 60);
      expect(notice.endMin, 4 * 60);
    });

    test('ignora turnos en borrador o de otra persona', () {
      expect(
        publishedShiftNotice(
          event: PostgresChangeEvent.insert,
          oldRecord: const {},
          newRecord: _shift(status: 'borrador'),
          currentUserId: 7,
        ),
        isNull,
      );
      expect(
        publishedShiftNotice(
          event: PostgresChangeEvent.insert,
          oldRecord: const {},
          newRecord: _shift(userId: 8),
          currentUserId: 7,
        ),
        isNull,
      );
      expect(
        publishedShiftNotice(
          event: PostgresChangeEvent.insert,
          oldRecord: const {},
          newRecord: _shift(),
          currentUserId: null,
        ),
        isNull,
      );
    });

    test('avisa al pasar de borrador a publicado una sola vez', () {
      final notice = publishedShiftNotice(
        event: PostgresChangeEvent.update,
        oldRecord: _shift(status: 'borrador'),
        newRecord: _shift(),
        currentUserId: 7,
      );
      expect(notice, isNotNull);

      expect(
        publishedShiftNotice(
          event: PostgresChangeEvent.update,
          oldRecord: _shift(),
          newRecord: _shift(),
          currentUserId: 7,
        ),
        isNull,
      );
    });

    test('ignora borrados', () {
      expect(
        publishedShiftNotice(
          event: PostgresChangeEvent.delete,
          oldRecord: _shift(),
          newRecord: const {},
          currentUserId: 7,
        ),
        isNull,
      );
    });
  });

  group('confirmedListNotice', () {
    test('reconoce una lista nueva', () {
      final notice = confirmedListNotice(
        event: PostgresChangeEvent.insert,
        oldRecord: const {},
        newRecord: _night(),
      );

      expect(notice, isNotNull);
      expect(notice!.nightId, 4);
      expect(notice.listNo, 2);
      expect(notice.floor, Floor.plantaBaja);
    });

    test('reconoce un guardado que cambia confirmed_at', () {
      final notice = confirmedListNotice(
        event: PostgresChangeEvent.update,
        oldRecord: _night(confirmedAt: '2026-12-11T21:00:00Z'),
        newRecord: _night(confirmedAt: '2026-12-11T23:00:00Z'),
      );
      expect(notice, isNotNull);
    });

    test('no repite el aviso si confirmed_at no cambia', () {
      expect(
        confirmedListNotice(
          event: PostgresChangeEvent.update,
          oldRecord: _night(),
          newRecord: _night(),
        ),
        isNull,
      );
    });

    test('sin confirmed_at detecta que se reabre una lista finalizada', () {
      final notice = confirmedListNotice(
        event: PostgresChangeEvent.update,
        oldRecord: _night(
          confirmedAt: null,
          finalizedAt: '2026-12-11T22:00:00Z',
        ),
        newRecord: _night(confirmedAt: null),
      );
      expect(notice, isNotNull);

      expect(
        confirmedListNotice(
          event: PostgresChangeEvent.update,
          oldRecord: _night(
            confirmedAt: null,
            finalizedAt: '2026-12-11T22:00:00Z',
          ),
          newRecord: _night(
            confirmedAt: null,
            finalizedAt: '2026-12-11T22:00:00Z',
          ),
        ),
        isNull,
      );
    });

    test('ignora borrados', () {
      expect(
        confirmedListNotice(
          event: PostgresChangeEvent.delete,
          oldRecord: _night(),
          newRecord: const {},
        ),
        isNull,
      );
    });
  });

  group('canReceiveListNotices', () {
    AppUser user({UserRole role = UserRole.employee, JobPosition? position}) =>
        AppUser(
          id: 7,
          name: 'Ana',
          role: role,
          jobPosition: position,
        );

    test('solo mantenimiento y administradores', () {
      expect(canReceiveListNotices(null), isFalse);
      expect(canReceiveListNotices(user()), isFalse);
      expect(
          canReceiveListNotices(user(position: JobPosition.manteni)), isTrue);
      expect(canReceiveListNotices(user(role: UserRole.admin)), isTrue);
    });
  });

  group('appNoticeFromRow', () {
    test('traduce los avisos guardados en el servidor', () {
      final notice = appNoticeFromRow({
        'id': 12,
        'notification_kind': 'shift_published',
        'title': 'Turno publicado',
        'body': 'Terraza · 21:00–04:00 · 11/12/2026',
        'tag': 'shift-1',
        'read_at': null,
        'created_at': '2026-12-11T20:00:00Z',
      });

      expect(notice, isNotNull);
      expect(notice!.id, 12);
      expect(notice.isPersisted, isTrue);
      expect(notice.kind, AppNoticeKind.shiftPublished);
      expect(notice.read, isFalse);
    });

    test('acepta la columna antigua kind mientras se aplica la migración', () {
      final notice = appNoticeFromRow({
        'id': 13,
        'kind': 'list_confirmed',
        'created_at': '2026-12-11T20:00:00Z',
      });
      expect(notice?.kind, AppNoticeKind.listConfirmed);
    });

    test('reconoce los tipos nuevos del primer lote', () {
      AppNoticeKind kindOf(String value) =>
          appNoticeFromRow({'id': 1, 'notification_kind': value})!.kind;

      expect(kindOf('shift_changed'), AppNoticeKind.shiftChanged);
      expect(kindOf('shift_cancelled'), AppNoticeKind.shiftCancelled);
      expect(kindOf('shift_assigned'), AppNoticeKind.shiftAssigned);
      expect(kindOf('task_assigned'), AppNoticeKind.taskAssigned);
      expect(kindOf('task_urgent'), AppNoticeKind.taskUrgent);
      expect(kindOf('task_completed'), AppNoticeKind.taskCompleted);
      expect(kindOf('incident_created'), AppNoticeKind.incidentCreated);
      expect(kindOf('incident_resolved'), AppNoticeKind.incidentResolved);
      expect(kindOf('night_finalized'), AppNoticeKind.nightFinalized);
      expect(kindOf('stock_low'), AppNoticeKind.stockLow);
      expect(kindOf('stock_out'), AppNoticeKind.stockOut);
    });

    test('marca como leído si read_at no es nulo y no pierde tipos raros', () {
      final read = appNoticeFromRow({
        'id': 4,
        'notification_kind': 'list_confirmed',
        'read_at': '2026-12-11T23:00:00Z',
        'created_at': '2026-12-11T22:00:00Z',
      });
      expect(read?.read, isTrue);

      final raro = appNoticeFromRow({
        'id': 5,
        'notification_kind': 'otra_cosa',
        'title': 'Aviso futuro',
        'body': 'Texto del servidor',
      });
      expect(raro, isNotNull);
      expect(raro!.kind, AppNoticeKind.other);
      expect(raro.title, 'Aviso futuro');
      expect(
        appNoticeFromRow({'id': 6, 'notification_kind': 'otra_cosa'})?.title,
        'Aviso',
      );
    });
  });

  group('NotificationsController', () {
    tearDown(NotificationsController.i.stop);

    test('inserta un aviso persistido y no lo duplica', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana'),
      );
      final payload = _payload(
        PostgresChangeEvent.insert,
        {
          'id': 33,
          'notification_kind': 'list_confirmed',
          'title': 'Lista confirmada',
          'body': 'Terraza · Lista 2 · 11/12/2026',
          'tag': 'night-4-1765',
          'read_at': null,
          'created_at': '2026-12-11T23:00:00Z',
        },
        table: 'notification',
      );

      NotificationsController.i.handleNotificationChange(payload);
      NotificationsController.i.handleNotificationChange(payload);

      expect(NotificationsController.i.items, hasLength(1));
      expect(NotificationsController.i.items.first.id, 33);
      expect(NotificationsController.i.unreadCount, 1);
    });

    test('un empleado no recibe avisos de listas', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana'),
      );
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );
      expect(NotificationsController.i.items, isEmpty);
    });

    test('un admin recibe la lista y puede marcar los avisos como leídos', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana', role: UserRole.admin),
      );
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );

      expect(NotificationsController.i.items, hasLength(1));
      expect(NotificationsController.i.unreadCount, 1);
      expect(
        NotificationsController.i.items.first.kind,
        AppNoticeKind.listConfirmed,
      );

      NotificationsController.i.markAllRead();
      expect(NotificationsController.i.unreadCount, 0);
    });

    test('mantenimiento recibe la lista salvo que la acabe de guardar', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana', jobPosition: JobPosition.manteni),
      );
      NotificationsController.i.markOwnListSave();
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );
      expect(NotificationsController.i.items, isEmpty);

      NotificationsController.i.cancelOwnListSave();
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );
      expect(NotificationsController.i.items, hasLength(1));
    });

    test('el aviso de turno llega solo al dueño', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana'),
      );
      NotificationsController.i.handleShiftChange(
        _payload(
          PostgresChangeEvent.insert,
          _shift(),
          table: 'shift',
        ),
      );
      expect(NotificationsController.i.items, hasLength(1));
      expect(
        NotificationsController.i.items.first.kind,
        AppNoticeKind.shiftPublished,
      );
    });

    test('stop vacía la sesión y los avisos', () {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana', role: UserRole.admin),
      );
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );
      NotificationsController.i.stop();
      expect(NotificationsController.i.items, isEmpty);
      expect(NotificationsController.i.unreadCount, 0);
    });
  });

  group('destino de los avisos', () {
    test('lee el jsonb de datos de la fila', () {
      final notice = appNoticeFromRow({
        'id': 9,
        'notification_kind': 'list_confirmed',
        'data': {'night_id': 42, 'date': '2026-12-11'},
      });
      expect(notice?.data['night_id'], 42);

      final asText = appNoticeFromRow({
        'id': 10,
        'notification_kind': 'task_assigned',
        'data': '{"task_id": 7}',
      });
      expect(asText?.data['task_id'], 7);

      final corrupt = appNoticeFromRow({
        'id': 11,
        'notification_kind': 'task_assigned',
        'data': 'no es json',
      });
      expect(corrupt?.data, isEmpty);
    });

    test('cada tipo de aviso lleva a su pantalla con sus datos', () {
      // Se construyen a partir de filas reales para probar también el mapeo
      // de `notification_kind` del servidor.
      NoticeTarget fromRow(String kind, Map<String, dynamic> data) =>
          NoticeTarget.fromNotice(
            appNoticeFromRow({
              'id': 1,
              'notification_kind': kind,
              'data': data,
            })!,
            seq: 1,
          )!;

      final shift = fromRow('shift_changed', {
        'first_date': '2026-12-20',
      });
      expect(shift.area, NoticeArea.shifts);
      expect(shift.date, '2026-12-20');

      final assigned = fromRow('shift_assigned', {
        'first_date': '2026-12-21',
      });
      expect(assigned.area, NoticeArea.shifts);
      expect(assigned.date, '2026-12-21');

      final list = fromRow('list_confirmed', {'night_id': 33});
      expect(list.area, NoticeArea.list);
      expect(list.nightId, 33);

      final night = fromRow('night_finalized', {'night_id': 34});
      expect(night.area, NoticeArea.list);
      expect(night.nightId, 34);

      final task = fromRow('task_urgent', {'task_id': 8});
      expect(task.area, NoticeArea.tasks);
      expect(task.taskId, 8);

      final incident = fromRow('incident_resolved', {'incident_id': 5});
      expect(incident.area, NoticeArea.incidents);
      expect(incident.incidentId, 5);

      final stock = fromRow('stock_out', {
        'products': [
          {'id': 1, 'name': 'Ron', 'stock': 0},
        ],
      });
      expect(stock.area, NoticeArea.inventory);

      final raro = NoticeTarget.fromNotice(
        appNoticeFromRow({
          'id': 1,
          'notification_kind': 'desconocido',
          'data': {'otra_cosa': true},
        })!,
        seq: 1,
      );
      expect(raro, isNull);
    });

    test('interpreta la URL de un Web Push', () {
      final shift = NoticeTarget.fromUri(
        Uri.parse('https://app.local/?aviso=turnos&fecha=2026-12-20'),
        seq: 2,
      )!;
      expect(shift.area, NoticeArea.shifts);
      expect(shift.date, '2026-12-20');
      expect(shift.seq, 2);

      expect(
        NoticeTarget.fromUri(
          Uri.parse('https://app.local/?aviso=lista&id=33'),
          seq: 1,
        )?.nightId,
        33,
      );
      expect(
        NoticeTarget.fromUri(
          Uri.parse('https://app.local/?aviso=tareas&id=8'),
          seq: 1,
        )?.taskId,
        8,
      );
      expect(
        NoticeTarget.fromUri(
          Uri.parse('https://app.local/?aviso=incidencias&id=5'),
          seq: 1,
        )?.incidentId,
        5,
      );
      expect(
        NoticeTarget.fromUri(
          Uri.parse('https://app.local/?aviso=stock'),
          seq: 1,
        )?.area,
        NoticeArea.inventory,
      );
      expect(
        NoticeTarget.fromUri(Uri.parse('https://app.local/'), seq: 1),
        isNull,
      );
      expect(
        NoticeTarget.fromUri(
          Uri.parse('https://app.local/?aviso=otra-cosa'),
          seq: 1,
        ),
        isNull,
      );

      // Flutter puede mover la query al hash con la estrategia por defecto.
      final hashed = NoticeTarget.fromUri(
        Uri.parse('https://app.local/#/?aviso=lista&id=44'),
        seq: 3,
      )!;
      expect(hashed.area, NoticeArea.list);
      expect(hashed.nightId, 44);
      expect(hashed.seq, 3);
    });

    test('genera la URL de la notificación del navegador', () {
      AppNotice notice(AppNoticeKind kind,
              [Map<String, dynamic> data = const {}]) =>
          AppNotice(
            id: 1,
            kind: kind,
            title: 't',
            body: 'b',
            createdAt: DateTime(2026),
            data: data,
          );

      expect(
        noticeWebUrl(notice(AppNoticeKind.shiftChanged, {
          'first_date': '2026-12-20',
        })),
        '?aviso=turnos&fecha=2026-12-20',
      );
      expect(
        noticeWebUrl(notice(AppNoticeKind.listConfirmed, {'night_id': 33})),
        '?aviso=lista&id=33',
      );
      expect(
        noticeWebUrl(notice(AppNoticeKind.taskAssigned, {'task_id': 8})),
        '?aviso=tareas&id=8',
      );
      expect(
        noticeWebUrl(notice(AppNoticeKind.incidentResolved, {
          'incident_id': 5,
        })),
        '?aviso=incidencias&id=5',
      );
      expect(
        noticeWebUrl(notice(AppNoticeKind.stockLow)),
        '?aviso=stock',
      );
      expect(noticeWebUrl(notice(AppNoticeKind.other)), isNull);
    });
  });

  group('NotificationBell', () {
    tearDown(NotificationsController.i.stop);

    testWidgets('muestra los avisos sin leer y los marca al abrirlos',
        (tester) async {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana', role: UserRole.admin),
      );
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: NotificationBell())),
      );
      expect(find.text('1'), findsWidgets);

      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();

      expect(find.text('Notificaciones'), findsOneWidget);
      expect(find.text('Lista confirmada'), findsOneWidget);
      expect(NotificationsController.i.unreadCount, 0);
    });

    testWidgets('al tocar un aviso cierra el listado y avisa del destino',
        (tester) async {
      NotificationsController.i.start(
        const AppUser(id: 7, name: 'Ana', role: UserRole.admin),
      );
      NotificationsController.i.handleNightChange(
        _payload(PostgresChangeEvent.insert, _night()),
      );
      AppNotice? opened;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationBell(onOpenNotice: (notice) => opened = notice),
          ),
        ),
      );

      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lista confirmada'));
      await tester.pumpAndSettle();

      expect(opened, isNotNull);
      expect(opened!.kind, AppNoticeKind.listConfirmed);
      expect(opened!.data['night_id'], 4);
      expect(find.text('Notificaciones'), findsNothing);
    });
  });
}
