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

/// Sin navegador no hay Web Push.
bool get pushNotificationsConfigured => false;

String get webUserAgent => '';

/// En nativo no hay URL de navegador que abrir desde un Web Push.
String get currentBrowserUrl => '';

/// Sin navegador no hay parámetros de URL que limpiar.
void clearBrowserNoticeQuery() {}

/// Suscripción push del navegador actual.
class WebPushSubscription {
  final String endpoint;
  final String p256dh;
  final String auth;

  const WebPushSubscription({
    required this.endpoint,
    required this.p256dh,
    required this.auth,
  });
}

WebNotificationPermission get webNotificationPermission =>
    WebNotificationPermission.unsupported;

Future<WebNotificationPermission> requestWebNotificationPermission() async =>
    WebNotificationPermission.unsupported;

void showWebNotification({
  required String title,
  required String body,
  String? tag,
  String? url,
}) {
  // Sin Notification API no hay nada que mostrar; la campana de la app sigue
  // funcionando con el listado interno.
}

Future<WebPushSubscription?> subscribeToPush() async => null;

Future<String?> unsubscribeFromPush() async => null;
