import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/notifications.dart';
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

  group('NotificationsController', () {
    tearDown(NotificationsController.i.stop);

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
  });
}
