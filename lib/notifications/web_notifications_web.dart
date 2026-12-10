import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Estado del permiso de notificaciones del navegador.
enum WebNotificationPermission {
  /// La plataforma actual no tiene Notification API.
  unsupported,
  notRequested,
  granted,
  denied,
}

/// `true` si el navegador expone la Notification API.
bool get webNotificationsSupported {
  try {
    // Leer el permiso lanza si `window.Notification` no existe.
    web.Notification.permission;
    return true;
  } catch (_) {
    return false;
  }
}

WebNotificationPermission get webNotificationPermission {
  try {
    return _permissionFrom(web.Notification.permission);
  } catch (_) {
    return WebNotificationPermission.unsupported;
  }
}

/// Pide permiso al navegador. Debe llamarse desde un gesto del usuario
/// (pulsar un botón): los navegadores bloquean la petición automática.
Future<WebNotificationPermission> requestWebNotificationPermission() async {
  try {
    final result = await web.Notification.requestPermission().toDart;
    return _permissionFrom(result.toDart);
  } catch (_) {
    return WebNotificationPermission.unsupported;
  }
}

/// Muestra una notificación del sistema si el permiso ya está concedido.
void showWebNotification({
  required String title,
  required String body,
  String? tag,
}) {
  if (webNotificationPermission != WebNotificationPermission.granted) return;
  try {
    web.Notification(
      title,
      web.NotificationOptions(
        body: body,
        tag: tag ?? '',
        icon: 'icons/Icon-192.png',
      ),
    );
  } catch (_) {
    // El navegador puede rechazar la notificación aunque el permiso exista;
    // el aviso interno ya se ha guardado igualmente.
  }
}

WebNotificationPermission _permissionFrom(String value) => switch (value) {
      'granted' => WebNotificationPermission.granted,
      'denied' => WebNotificationPermission.denied,
      _ => WebNotificationPermission.notRequested,
    };
