import 'notice.dart';

/// Pantalla o sección a la que lleva un aviso al tocarlo.
enum NoticeArea {
  /// Horario: pestaña Turnos con el día seleccionado.
  shifts,

  /// Listas del día: abre la lista concreta que menciona el aviso.
  list,

  /// Tareas: resalta la tarea del aviso.
  tasks,

  /// Incidencias: abre el listado y resalta la incidencia.
  incidents,

  /// Inventario: stock general (solo lectura si el usuario no es admin).
  inventory,
}

/// Destino de un aviso dentro de la app.
///
/// [seq] aumenta con cada apertura para que las pantallas que ya estaban
/// construidas sepan que hay una petición nueva aunque el destino coincida.
class NoticeTarget {
  final int seq;
  final NoticeArea area;
  final String? date;
  final int? nightId;
  final int? taskId;
  final int? incidentId;

  const NoticeTarget({
    required this.seq,
    required this.area,
    this.date,
    this.nightId,
    this.taskId,
    this.incidentId,
  });

  /// Datos del aviso que entienden las pantallas de navegación.
  ///
  /// En web el mismo aviso puede llegar desde un Web Push con una URL
  /// (`?aviso=...`) en lugar de desde la campana.
  static NoticeTarget? fromNotice(AppNotice notice, {required int seq}) {
    final data = notice.data;
    String? text(String key) {
      final value = data[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    int? number(String key) {
      final value = data[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value);
      return null;
    }

    switch (notice.kind) {
      case AppNoticeKind.shiftPublished:
      case AppNoticeKind.shiftChanged:
      case AppNoticeKind.shiftCancelled:
      case AppNoticeKind.shiftAssigned:
        return NoticeTarget(
          seq: seq,
          area: NoticeArea.shifts,
          date: text('first_date') ?? text('date') ?? text('last_date'),
        );
      case AppNoticeKind.listConfirmed:
      case AppNoticeKind.nightFinalized:
        return NoticeTarget(
          seq: seq,
          area: NoticeArea.list,
          nightId: number('night_id'),
          date: text('date'),
        );
      case AppNoticeKind.taskAssigned:
      case AppNoticeKind.taskUrgent:
      case AppNoticeKind.taskCompleted:
        return NoticeTarget(
          seq: seq,
          area: NoticeArea.tasks,
          taskId: number('task_id'),
        );
      case AppNoticeKind.incidentCreated:
      case AppNoticeKind.incidentResolved:
        return NoticeTarget(
          seq: seq,
          area: NoticeArea.incidents,
          incidentId: number('incident_id'),
        );
      case AppNoticeKind.stockLow:
      case AppNoticeKind.stockOut:
        return NoticeTarget(seq: seq, area: NoticeArea.inventory);
      case AppNoticeKind.other:
        // Tipo desconocido: si trae datos de alguna pantalla conocida se
        // aprovecha; si no, no hay destino al que llevar al usuario.
        if (number('night_id') != null) {
          return NoticeTarget(
            seq: seq,
            area: NoticeArea.list,
            nightId: number('night_id'),
          );
        }
        if (number('task_id') != null) {
          return NoticeTarget(
            seq: seq,
            area: NoticeArea.tasks,
            taskId: number('task_id'),
          );
        }
        if (number('incident_id') != null) {
          return NoticeTarget(
            seq: seq,
            area: NoticeArea.incidents,
            incidentId: number('incident_id'),
          );
        }
        return null;
    }
  }

  /// Interpreta la URL que abre un Web Push.
  ///
  /// Los parámetros son los mismos que genera la Edge Function `send-push`:
  /// `?aviso=turnos&fecha=...`, `?aviso=lista&id=...`,
  /// `?aviso=tareas&id=...`, `?aviso=incidencias&id=...` y `?aviso=stock`.
  /// Se miran tanto la query normal como la que Flutter puede mover al hash
  /// (`#/?aviso=...`) con la estrategia de URL por defecto.
  static NoticeTarget? fromUri(Uri uri, {required int seq}) {
    final query = _queryParameters(uri);
    final aviso = query['aviso'];
    if (aviso == null || aviso.isEmpty) return null;
    final id = int.tryParse(query['id'] ?? '');
    final fecha = query['fecha'];
    final date = fecha != null && fecha.isNotEmpty ? fecha : null;

    return switch (aviso) {
      'turnos' => NoticeTarget(seq: seq, area: NoticeArea.shifts, date: date),
      'lista' => NoticeTarget(
          seq: seq,
          area: NoticeArea.list,
          nightId: id,
          date: date,
        ),
      'tareas' => NoticeTarget(seq: seq, area: NoticeArea.tasks, taskId: id),
      'incidencias' => NoticeTarget(
          seq: seq,
          area: NoticeArea.incidents,
          incidentId: id,
        ),
      'stock' => NoticeTarget(seq: seq, area: NoticeArea.inventory),
      _ => null,
    };
  }
}

/// Parámetros de una URL, también los que quedan dentro del fragmento.
Map<String, String> _queryParameters(Uri uri) {
  final params = Map<String, String>.from(uri.queryParameters);
  final fragment = uri.fragment;
  final index = fragment.indexOf('?');
  if (index < 0) return params;
  try {
    params.addAll(Uri.splitQueryString(fragment.substring(index + 1)));
  } catch (_) {
    // Fragmento con una query mal formada: se queda solo con la parte normal.
  }
  return params;
}

/// Ruta relativa que abre el destino de un aviso en el navegador.
///
/// Es la misma que construye la Edge Function `send-push` para el payload del
/// Web Push; aquí se usa al pinchar una notificación local del navegador.
/// Devuelve `null` si el tipo de aviso no tiene una pantalla asociada.
String? noticeWebUrl(AppNotice notice) {
  final data = notice.data;
  String? text(String key) {
    final value = data[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  int? number(String key) {
    final value = data[key];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  switch (notice.kind) {
    case AppNoticeKind.shiftPublished:
    case AppNoticeKind.shiftChanged:
    case AppNoticeKind.shiftCancelled:
    case AppNoticeKind.shiftAssigned:
      final date = text('first_date') ?? text('date') ?? text('last_date');
      return date == null
          ? '?aviso=turnos'
          : '?aviso=turnos&fecha=${Uri.encodeQueryComponent(date)}';
    case AppNoticeKind.listConfirmed:
    case AppNoticeKind.nightFinalized:
      final id = number('night_id');
      return id == null ? '?aviso=lista' : '?aviso=lista&id=$id';
    case AppNoticeKind.taskAssigned:
    case AppNoticeKind.taskUrgent:
    case AppNoticeKind.taskCompleted:
      final id = number('task_id');
      return id == null ? '?aviso=tareas' : '?aviso=tareas&id=$id';
    case AppNoticeKind.incidentCreated:
    case AppNoticeKind.incidentResolved:
      final id = number('incident_id');
      return id == null ? '?aviso=incidencias' : '?aviso=incidencias&id=$id';
    case AppNoticeKind.stockLow:
    case AppNoticeKind.stockOut:
      return '?aviso=stock';
    case AppNoticeKind.other:
      return null;
  }
}
