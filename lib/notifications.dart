import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'formats.dart';
import 'notifications/web_notifications.dart';
import 'shifts.dart';

/// Tipo de aviso que muestra la campana y, si hay permiso, el navegador.
enum AppNoticeKind { shiftPublished, listConfirmed }

/// Aviso guardado en memoria durante la sesión actual.
///
/// No se persiste en Supabase: es un aviso efímero para el usuario conectado.
/// El listado interno sirve de respaldo cuando el navegador no concede el
/// permiso de notificaciones.
class AppNotice {
  final int id;
  final AppNoticeKind kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;

  const AppNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
  });

  AppNotice copyWith({bool? read}) => AppNotice(
        id: id,
        kind: kind,
        title: title,
        body: body,
        createdAt: createdAt,
        read: read ?? this.read,
      );
}

/// Datos del turno recién publicado que interesan al empleado.
class PublishedShiftNotice {
  final int shiftId;
  final String date;
  final Floor floor;
  final int startMin;
  final int endMin;

  const PublishedShiftNotice({
    required this.shiftId,
    required this.date,
    required this.floor,
    required this.startMin,
    required this.endMin,
  });
}

/// Datos de la lista recién confirmada.
class ConfirmedListNotice {
  final int nightId;
  final int listNo;
  final String date;
  final Floor floor;
  final Object? confirmedAt;

  const ConfirmedListNotice({
    required this.nightId,
    required this.listNo,
    required this.date,
    required this.floor,
    this.confirmedAt,
  });
}

/// Decide si un evento de Realtime de `shift` debe avisar a [currentUserId].
///
/// Solo avisa al dueño del turno y solo cuando pasa a `publicado`. En un UPDATE
/// hace falta que la fila anterior venga completa (`replica identity full`) para
/// no repetir el aviso al editar un turno que ya estaba publicado.
PublishedShiftNotice? publishedShiftNotice({
  required PostgresChangeEvent event,
  required Map<String, dynamic> oldRecord,
  required Map<String, dynamic> newRecord,
  required int? currentUserId,
}) {
  if (currentUserId == null) return null;
  if (event == PostgresChangeEvent.delete) return null;
  if (event == PostgresChangeEvent.update &&
      oldRecord['status'] == ShiftStatus.published.db) {
    return null;
  }
  if (newRecord['status'] != ShiftStatus.published.db) return null;
  if (_asInt(newRecord['user_id']) != currentUserId) return null;

  final id = _asInt(newRecord['id']);
  final date = newRecord['date'] as String?;
  final start = _asInt(newRecord['start_min']);
  final end = _asInt(newRecord['end_min']);
  if (id == null || date == null || start == null || end == null) return null;

  return PublishedShiftNotice(
    shiftId: id,
    date: date,
    floor: Floor.fromDb(newRecord['floor'] as String?),
    startMin: start,
    endMin: end,
  );
}

/// Decide si un evento de Realtime de `night` corresponde a una lista
/// confirmada.
///
/// La señal principal es `confirmed_at`, que `save_night` actualiza en cada
/// guardado. El INSERT también vale aunque la migración todavía no esté
/// aplicada; en UPDATE se usa la reapertura de una lista finalizada como
/// respaldo.
ConfirmedListNotice? confirmedListNotice({
  required PostgresChangeEvent event,
  required Map<String, dynamic> oldRecord,
  required Map<String, dynamic> newRecord,
}) {
  if (event == PostgresChangeEvent.delete) return null;

  if (event == PostgresChangeEvent.update) {
    final sameConfirmedAt =
        oldRecord['confirmed_at'] == newRecord['confirmed_at'];
    if (newRecord['confirmed_at'] != null) {
      if (sameConfirmedAt) return null;
    } else {
      // Sin la columna `confirmed_at`: al menos detectar que una lista
      // finalizada se ha vuelto a guardar.
      final wasFinalized = oldRecord['finalized_at'] != null;
      final stillFinalized = newRecord['finalized_at'] != null;
      if (!wasFinalized || stillFinalized) return null;
    }
  }

  final id = _asInt(newRecord['id']);
  final date = newRecord['date'] as String?;
  if (id == null || date == null) return null;

  return ConfirmedListNotice(
    nightId: id,
    listNo: _asInt(newRecord['list_no']) ?? 1,
    date: date,
    floor: Floor.fromDb(newRecord['floor'] as String?),
    confirmedAt: newRecord['confirmed_at'],
  );
}

int? _asInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// Quién recibe los avisos de listas confirmadas: mantenimiento y admins.
bool canReceiveListNotices(AppUser? user) =>
    user != null && (user.role == UserRole.admin || user.isMaintenance);

/// Estado de las notificaciones de la sesión.
///
/// Es un servicio global, como `AuthController`, no un estado por pantalla:
/// escucha los eventos de Realtime que le pasa `Db` y avisa a la campana y al
/// navegador. Los avisos viven en memoria y se vacían al cerrar sesión.
class NotificationsController extends ChangeNotifier {
  NotificationsController._();
  static final NotificationsController i = NotificationsController._();

  static const int _maxNotices = 30;
  static const Duration _ownSaveWindow = Duration(seconds: 8);

  final List<AppNotice> _items = [];
  AppUser? _user;
  int _nextId = 1;
  DateTime? _ownListSaveUntil;
  WebNotificationPermission _permission = webNotificationPermission;

  List<AppNotice> get items => List.unmodifiable(_items);
  int get unreadCount => _items.where((notice) => !notice.read).length;
  bool get webSupported => webNotificationsSupported;
  WebNotificationPermission get permission => _permission;

  /// Sesión actual. La llama `AuthController` al restaurar o iniciar sesión.
  void start(AppUser user) {
    if (_user?.id != user.id) _items.clear();
    _user = user;
    _permission = webNotificationPermission;
    notifyListeners();
  }

  /// Cierra la sesión y descarta los avisos en memoria.
  void stop() {
    _user = null;
    _items.clear();
    _ownListSaveUntil = null;
    notifyListeners();
  }

  /// Vuelve a leer el permiso del navegador (puede haber cambiado desde la
  /// configuración del sitio).
  void refreshPermission() {
    final next = webNotificationPermission;
    if (next == _permission) return;
    _permission = next;
    notifyListeners();
  }

  /// Pide permiso al navegador. Debe llamarse desde un gesto del usuario.
  Future<void> requestPermission() async {
    _permission = await requestWebNotificationPermission();
    notifyListeners();
  }

  void markAllRead() {
    if (unreadCount == 0) return;
    for (var i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(read: true);
    }
    notifyListeners();
  }

  void clearAll() {
    if (_items.isEmpty) return;
    _items.clear();
    notifyListeners();
  }

  /// Evita avisar al usuario que acaba de guardar la lista desde este mismo
  /// dispositivo. La ventana cubre el retardo de Realtime.
  void markOwnListSave() {
    _ownListSaveUntil = DateTime.now().add(_ownSaveWindow);
  }

  /// Cancela la ventana si el guardado ha fallado.
  void cancelOwnListSave() {
    _ownListSaveUntil = null;
  }

  bool get _isOwnListSaveWindow {
    final until = _ownListSaveUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  /// Evento de Realtime de la tabla `shift`.
  void handleShiftChange(PostgresChangePayload payload) {
    final notice = publishedShiftNotice(
      event: payload.eventType,
      oldRecord: payload.oldRecord,
      newRecord: payload.newRecord,
      currentUserId: _user?.id,
    );
    if (notice == null) return;
    _push(
      kind: AppNoticeKind.shiftPublished,
      title: 'Turno publicado',
      body: '${notice.floor.label} · '
          '${formatMinutes(notice.startMin)}–${formatMinutes(notice.endMin)} · '
          '${formatShortDateIso(notice.date)}',
      tag: 'shift-${notice.shiftId}-${notice.startMin}-${notice.endMin}',
    );
  }

  /// Evento de Realtime de la tabla `night`.
  void handleNightChange(PostgresChangePayload payload) {
    if (!canReceiveListNotices(_user)) return;
    if (_isOwnListSaveWindow) return;
    final notice = confirmedListNotice(
      event: payload.eventType,
      oldRecord: payload.oldRecord,
      newRecord: payload.newRecord,
    );
    if (notice == null) return;
    _push(
      kind: AppNoticeKind.listConfirmed,
      title: 'Lista confirmada',
      body: '${notice.floor.label} · Lista ${notice.listNo} · '
          '${formatShortDateIso(notice.date)}',
      tag: 'night-${notice.nightId}-${notice.confirmedAt ?? notice.date}',
    );
  }

  void _push({
    required AppNoticeKind kind,
    required String title,
    required String body,
    required String tag,
  }) {
    _items.insert(
      0,
      AppNotice(
        id: _nextId++,
        kind: kind,
        title: title,
        body: body,
        createdAt: DateTime.now(),
      ),
    );
    if (_items.length > _maxNotices) _items.removeLast();
    notifyListeners();
    showWebNotification(title: title, body: body, tag: tag);
  }
}
