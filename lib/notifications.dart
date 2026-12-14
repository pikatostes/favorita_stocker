import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'formats.dart';
import 'notifications/web_notifications.dart';
import 'shifts.dart';

/// Tipo de aviso que muestra la campana y, si hay permiso, el navegador.
///
/// [other] recoge cualquier tipo nuevo que esta versión de la app todavía no
/// conoce: se muestra igualmente con su título y cuerpo en vez de perderse.
enum AppNoticeKind {
  shiftPublished,
  shiftChanged,
  shiftCancelled,
  shiftAssigned,
  listConfirmed,
  taskAssigned,
  taskUrgent,
  taskCompleted,
  incidentCreated,
  incidentResolved,
  nightFinalized,
  stockLow,
  stockOut,
  other,
}

/// Aviso de la campana.
///
/// Cuando viene de la tabla `notification`, [id] es el id del servidor y el
/// aviso sobrevive al cierre de la app. Los avisos de respaldo (sin migración
/// aplicada) usan un id negativo y viven solo en memoria.
class AppNotice {
  final int id;
  final AppNoticeKind kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
  final String? tag;

  const AppNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
    this.tag,
  });

  /// `true` si el aviso está guardado en Supabase.
  bool get isPersisted => id > 0;

  AppNotice copyWith({bool? read}) => AppNotice(
        id: id,
        kind: kind,
        title: title,
        body: body,
        createdAt: createdAt,
        read: read ?? this.read,
        tag: tag,
      );
}

/// Convierte una fila de `public.notification` en un aviso de la campana.
///
/// Acepta tanto la columna nueva `notification_kind` como la antigua `kind`
/// para que la app siga funcionando mientras se aplica la migración 0028.
AppNotice? appNoticeFromRow(Map<String, dynamic> row) {
  final id = _asInt(row['id']);
  if (id == null) return null;
  final kind = _kindFromDb(row['notification_kind'] ?? row['kind']);

  final createdAt = DateTime.tryParse(row['created_at'] as String? ?? '');
  return AppNotice(
    id: id,
    kind: kind,
    title: row['title'] as String? ?? _defaultTitle(kind),
    body: row['body'] as String? ?? '',
    createdAt: (createdAt ?? DateTime.now()).toLocal(),
    read: row['read_at'] != null,
    tag: row['tag'] as String?,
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
/// Se usa como respaldo cuando la tabla `notification` todavía no existe. En
/// instalaciones con la migración 0026 el aviso lo crea un trigger y la app
/// escucha `notification`, así que no depende de `old_record`.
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
/// Respaldo para instalaciones sin la migración 0026: la señal principal es
/// `confirmed_at`, que `save_night` actualiza en cada guardado. En UPDATE se
/// usa la reapertura de una lista finalizada como respaldo.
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

AppNoticeKind _kindFromDb(Object? value) => switch (value) {
      'shift_published' => AppNoticeKind.shiftPublished,
      'shift_changed' => AppNoticeKind.shiftChanged,
      'shift_cancelled' => AppNoticeKind.shiftCancelled,
      'shift_assigned' => AppNoticeKind.shiftAssigned,
      'list_confirmed' => AppNoticeKind.listConfirmed,
      'task_assigned' => AppNoticeKind.taskAssigned,
      'task_urgent' => AppNoticeKind.taskUrgent,
      'task_completed' => AppNoticeKind.taskCompleted,
      'incident_created' => AppNoticeKind.incidentCreated,
      'incident_resolved' => AppNoticeKind.incidentResolved,
      'night_finalized' => AppNoticeKind.nightFinalized,
      'stock_low' => AppNoticeKind.stockLow,
      'stock_out' => AppNoticeKind.stockOut,
      _ => AppNoticeKind.other,
    };

String _defaultTitle(AppNoticeKind kind) => switch (kind) {
      AppNoticeKind.shiftPublished => 'Turno publicado',
      AppNoticeKind.shiftChanged => 'Turno modificado',
      AppNoticeKind.shiftCancelled => 'Turno cancelado',
      AppNoticeKind.shiftAssigned => 'Turno asignado',
      AppNoticeKind.listConfirmed => 'Lista confirmada',
      AppNoticeKind.taskAssigned => 'Nueva tarea',
      AppNoticeKind.taskUrgent => 'Tarea urgente',
      AppNoticeKind.taskCompleted => 'Tarea completada',
      AppNoticeKind.incidentCreated => 'Nueva incidencia',
      AppNoticeKind.incidentResolved => 'Incidencia resuelta',
      AppNoticeKind.nightFinalized => 'Jornada finalizada',
      AppNoticeKind.stockLow => 'Stock bajo',
      AppNoticeKind.stockOut => 'Producto agotado',
      AppNoticeKind.other => 'Aviso',
    };

/// Quién recibe los avisos de listas confirmadas: mantenimiento y admins.
bool canReceiveListNotices(AppUser? user) =>
    user != null && (user.role == UserRole.admin || user.isMaintenance);

/// Estado de las notificaciones de la sesión.
///
/// Es un servicio global, como `AuthController`, no un estado por pantalla.
/// Al iniciar sesión carga los avisos guardados en `notification` y escucha los
/// nuevos por Realtime. Si esa tabla no existe (migración pendiente) cae al
/// modo antiguo: detecta turnos y listas a partir de los eventos de `shift` y
/// `night`.
class NotificationsController extends ChangeNotifier {
  NotificationsController._();
  static final NotificationsController i = NotificationsController._();

  static const int _maxNotices = 30;
  static const Duration _ownSaveWindow = Duration(seconds: 8);

  final List<AppNotice> _items = [];
  final Set<int> _seen = {};

  AppUser? _user;
  int _nextLocalId = -1;
  DateTime? _ownListSaveUntil;
  WebNotificationPermission _permission = webNotificationPermission;

  /// `true` cuando `notification` existe y la campana se sincroniza con ella.
  bool _persistent = false;

  /// `true` cuando este navegador ya tiene una suscripción push registrada.
  bool _pushRegistered = false;
  Future<void>? _pushAttempt;

  List<AppNotice> get items => List.unmodifiable(_items);
  int get unreadCount => _items.where((notice) => !notice.read).length;
  bool get webSupported => webNotificationsSupported;
  bool get pushSupported =>
      webNotificationsSupported && pushNotificationsConfigured;
  bool get persistenceAvailable => _persistent;
  WebNotificationPermission get permission => _permission;

  /// Sesión actual. La llama `AuthController` al restaurar o iniciar sesión.
  ///
  /// No hace ninguna llamada de red: [refresh] carga los avisos guardados.
  void start(AppUser user) {
    if (_user?.id != user.id) {
      _items.clear();
      _seen.clear();
      _persistent = false;
      _pushRegistered = false;
      _pushAttempt = null;
      _ownListSaveUntil = null;
    }
    _user = user;
    _permission = webNotificationPermission;
    notifyListeners();
  }

  /// Carga los avisos guardados y, si hay permiso, registra Web Push.
  Future<void> refresh() async {
    final user = _user;
    if (user == null) return;

    final notices = await _fetchNotices();
    if (_user?.id != user.id) return; // La sesión cambió mientras cargaba.

    _permission = webNotificationPermission;
    if (notices != null) {
      _persistent = true;
      _items
        ..clear()
        ..addAll(notices);
      _seen
        ..clear()
        ..addAll(notices.map((notice) => notice.id));
    }
    notifyListeners();

    if (_permission == WebNotificationPermission.granted) {
      unawaited(_ensurePushSubscription());
    }
  }

  /// Cierra la sesión y descarta los avisos en memoria.
  void stop() {
    _user = null;
    _items.clear();
    _seen.clear();
    _ownListSaveUntil = null;
    _persistent = false;
    _pushRegistered = false;
    _pushAttempt = null;
    notifyListeners();
  }

  /// Da de baja este navegador de Web Push. Se llama al cerrar sesión, antes
  /// de borrar la sesión de Supabase, para que el dispositivo deje de recibir
  /// avisos de la cuenta.
  Future<void> forgetThisDevice() async {
    final endpoint = await unsubscribeFromPush();
    _pushRegistered = false;
    _pushAttempt = null;
    if (endpoint == null || endpoint.isEmpty) return;
    try {
      await _client.from('push_subscription').delete().eq('endpoint', endpoint);
    } catch (_) {
      // Sin red o sin migración: la suscripción caducará sola en el servicio
      // push cuando el navegador la revoque.
    }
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
    if (_permission == WebNotificationPermission.granted) {
      unawaited(_ensurePushSubscription());
    }
  }

  void markAllRead() {
    final unread = [
      for (final notice in _items)
        if (!notice.read) notice,
    ];
    if (unread.isEmpty) return;
    for (var i = 0; i < _items.length; i++) {
      _items[i] = _items[i].copyWith(read: true);
    }
    notifyListeners();

    if (!_persistent) return;
    final ids = [
      for (final notice in unread)
        if (notice.isPersisted) notice.id,
    ];
    if (ids.isNotEmpty) unawaited(_markReadOnServer(ids));
  }

  void clearAll() {
    if (_items.isEmpty) return;
    final ids = [
      for (final notice in _items)
        if (notice.isPersisted) notice.id,
    ];
    _items.clear();
    _seen.clear();
    notifyListeners();

    if (_persistent && ids.isNotEmpty) unawaited(_deleteOnServer(ids));
  }

  /// Evita avisar al usuario que acaba de guardar la lista desde este mismo
  /// dispositivo. Solo se usa en el modo de respaldo: con `notification`, el
  /// trigger ya excluye a quien guarda.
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

  /// Evento de Realtime de la tabla `notification`.
  void handleNotificationChange(PostgresChangePayload payload) {
    if (payload.eventType != PostgresChangeEvent.insert) return;
    final notice = appNoticeFromRow(payload.newRecord);
    if (notice == null || !notice.isPersisted) return;
    if (!_seen.add(notice.id)) return;

    _items.insert(0, notice);
    if (_items.length > _maxNotices) {
      final removed = _items.removeLast();
      _seen.remove(removed.id);
    }
    notifyListeners();
    _showSystemNotification(notice);
  }

  /// Evento de Realtime de la tabla `shift` (modo de respaldo).
  void handleShiftChange(PostgresChangePayload payload) {
    final notice = publishedShiftNotice(
      event: payload.eventType,
      oldRecord: payload.oldRecord,
      newRecord: payload.newRecord,
      currentUserId: _user?.id,
    );
    if (notice == null) return;
    _pushLocal(
      kind: AppNoticeKind.shiftPublished,
      title: 'Turno publicado',
      body: '${notice.floor.label} · '
          '${formatMinutes(notice.startMin)}–${formatMinutes(notice.endMin)} · '
          '${formatShortDateIso(notice.date)}',
      tag: 'shift-${notice.shiftId}-${notice.startMin}-${notice.endMin}',
    );
  }

  /// Evento de Realtime de la tabla `night` (modo de respaldo).
  void handleNightChange(PostgresChangePayload payload) {
    if (!canReceiveListNotices(_user)) return;
    if (_isOwnListSaveWindow) return;
    final notice = confirmedListNotice(
      event: payload.eventType,
      oldRecord: payload.oldRecord,
      newRecord: payload.newRecord,
    );
    if (notice == null) return;
    _pushLocal(
      kind: AppNoticeKind.listConfirmed,
      title: 'Lista confirmada',
      body: '${notice.floor.label} · Lista ${notice.listNo} · '
          '${formatShortDateIso(notice.date)}',
      tag: 'night-${notice.nightId}-${notice.confirmedAt ?? notice.date}',
    );
  }

  void _pushLocal({
    required AppNoticeKind kind,
    required String title,
    required String body,
    required String tag,
  }) {
    final notice = AppNotice(
      id: _nextLocalId--,
      kind: kind,
      title: title,
      body: body,
      createdAt: DateTime.now(),
      tag: tag,
    );
    _items.insert(0, notice);
    if (_items.length > _maxNotices) _items.removeLast();
    notifyListeners();
    _showSystemNotification(notice);
  }

  void _showSystemNotification(AppNotice notice) {
    showWebNotification(
      title: notice.title,
      body: notice.body,
      // El mismo tag que envía la Edge Function hace que la notificación local
      // y la push se sustituyan en vez de duplicarse.
      tag: notice.isPersisted ? 'notice-${notice.id}' : notice.tag,
    );
  }

  SupabaseClient get _client => Supabase.instance.client;

  Future<List<AppNotice>?> _fetchNotices() async {
    try {
      // Se leen todas las columnas para no depender del nombre de la columna de
      // tipo (`kind` antes de 0028, `notification_kind` después).
      final rows = await _client
          .from('notification')
          .select()
          .order('created_at', ascending: false)
          .limit(_maxNotices);
      final notices = <AppNotice>[];
      for (final row in rows) {
        final notice = appNoticeFromRow(Map<String, dynamic>.from(row));
        if (notice != null) notices.add(notice);
      }
      return notices;
    } catch (error) {
      // Migración pendiente o sin red: el modo de respaldo sigue funcionando.
      debugPrint('Avisos: no se pudo leer notification ($error).');
      return null;
    }
  }

  Future<void> _markReadOnServer(List<int> ids) async {
    try {
      await _client.from('notification').update({
        'read_at': DateTime.now().toUtc().toIso8601String(),
      }).inFilter('id', ids);
    } catch (_) {
      // El aviso ya se ha marcado en memoria; se reintentará en otra sesión.
    }
  }

  Future<void> _deleteOnServer(List<int> ids) async {
    try {
      await _client.from('notification').delete().inFilter('id', ids);
    } catch (_) {
      // Sin red: volverán a aparecer al recargar; no es crítico.
    }
  }

  Future<void> _ensurePushSubscription() {
    if (!pushSupported) return Future.value();
    if (_permission != WebNotificationPermission.granted) return Future.value();
    if (_pushRegistered) return Future.value();
    return _pushAttempt ??= _registerPush();
  }

  Future<void> _registerPush() async {
    final user = _user;
    if (user == null) return;
    try {
      final subscription = await subscribeToPush();
      if (subscription == null) {
        // Permiso revocado, navegador sin soporte o sin HTTPS: se reintentará
        // en el próximo inicio de sesión o al volver a pulsar «Activar».
        debugPrint('Web Push: el navegador no ha creado la suscripción.');
        _pushAttempt = null;
        return;
      }
      if (_user?.id != user.id) return;
      // La RPC reasigna el endpoint a la cuenta actual (tablets compartidos).
      await _client.rpc('save_push_subscription', params: {
        'p_endpoint': subscription.endpoint,
        'p_p256dh': subscription.p256dh,
        'p_auth': subscription.auth,
        'p_user_agent': webUserAgent,
      });
      _pushRegistered = true;
      debugPrint('Web Push: suscripción guardada para el usuario ${user.id}.');
    } catch (error) {
      // Sin migración o sin red: la campana y la Notification API siguen.
      debugPrint('Web Push: no se pudo guardar la suscripción ($error).');
      _pushAttempt = null;
    }
  }
}
