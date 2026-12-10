/// Estado del permiso de notificaciones del navegador.
enum WebNotificationPermission {
  /// La plataforma actual no tiene Notification API.
  unsupported,
  notRequested,
  granted,
  denied,
}

/// En escritorio/móvil nativo no hay notificaciones web.
bool get webNotificationsSupported => false;

WebNotificationPermission get webNotificationPermission =>
    WebNotificationPermission.unsupported;

Future<WebNotificationPermission> requestWebNotificationPermission() async =>
    WebNotificationPermission.unsupported;

void showWebNotification({
  required String title,
  required String body,
  String? tag,
}) {
  // Sin Notification API no hay nada que mostrar; la campana de la app sigue
  // funcionando con el listado interno.
}
