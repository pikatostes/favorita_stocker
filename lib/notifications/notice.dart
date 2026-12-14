import 'dart:convert';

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

  /// Datos estructurados que acompañan al aviso (`night_id`, `task_id`,
  /// `incident_id`, fechas…). La campana los usa para llevar al usuario a la
  /// pantalla concreta que menciona el aviso.
  final Map<String, dynamic> data;

  const AppNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
    this.tag,
    this.data = const {},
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
        data: data,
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
    data: _asMap(row['data']),
  );
}

/// Normaliza el `jsonb` de `notification.data` a un mapa.
Map<String, dynamic> _asMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is String && value.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Dato corrupto o de una versión anterior: se ignora.
    }
  }
  return const {};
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
