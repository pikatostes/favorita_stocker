import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Estado del permiso de notificaciones del navegador.
enum WebNotificationPermission {
  /// La plataforma actual no tiene Notification API.
  unsupported,
  notRequested,
  granted,
  denied,
}

/// Clave pública VAPID tal como llega del build.
///
/// Se inyecta al compilar:
/// `flutter build web --dart-define=VAPID_PUBLIC_KEY=...`.
/// Si está vacía, la app funciona solo con la campana y la Notification API.
const String _vapidPublicKeyRaw = String.fromEnvironment('VAPID_PUBLIC_KEY');

/// Longitud de una clave VAPID P-256 (65 bytes) en base64url sin padding.
const int _vapidKeyLength = 87;

/// Clave pública VAPID lista para `applicationServerKey`.
///
/// El navegador exige base64url **sin padding**; aquí se toleran espacios,
/// saltos de línea, comillas, base64 estándar (`+`/`/`) y `=` finales, que son
/// los errores habituales al copiar la clave en una variable de entorno.
String get vapidPublicKey => normalizeVapidPublicKey(_vapidPublicKeyRaw);

/// `true` si la compilación incluye una clave pública VAPID utilizable.
bool get pushNotificationsConfigured =>
    vapidPublicKey.length == _vapidKeyLength;

/// Limpia y valida el formato de una clave VAPID pública.
String normalizeVapidPublicKey(String raw) {
  var key = raw.replaceAll(RegExp(r'\s'), '');
  if (key.length >= 2) {
    final first = key[0];
    final last = key[key.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      key = key.substring(1, key.length - 1);
    }
  }
  return key
      .replaceAll('+', '-')
      .replaceAll('/', '_')
      .replaceAll(RegExp(r'=+$'), '');
}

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

/// Identificación del navegador; ayuda a distinguir dispositivos en la BD.
String get webUserAgent {
  try {
    return web.window.navigator.userAgent;
  } catch (_) {
    return '';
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

/// Registra el service worker de push y devuelve la suscripción del navegador.
///
/// Reutiliza la suscripción existente si ya la hay. Requiere HTTPS (o
/// localhost) y el permiso de notificaciones concedido. Devuelve `null` si la
/// plataforma no lo permite o falta la clave VAPID.
Future<WebPushSubscription?> subscribeToPush() async {
  if (!pushNotificationsConfigured) {
    if (_vapidPublicKeyRaw.trim().isNotEmpty) {
      debugPrint(
        'Web Push: VAPID_PUBLIC_KEY no es válida (${vapidPublicKey.length} '
        'caracteres; se esperan $_vapidKeyLength en base64url sin padding).',
      );
    }
    return null;
  }
  if (webNotificationPermission != WebNotificationPermission.granted) {
    return null;
  }
  try {
    final container = web.window.navigator.serviceWorker;
    final registration =
        await container.register('push/push-sw.js'.toJS).toDart;

    var subscription = await registration.pushManager.getSubscription().toDart;

    // Si la clave VAPID cambió, la suscripción antigua ya no sirve: se renueva.
    if (subscription != null) {
      final currentKey = _keyToBase64Url(
        subscription.options.applicationServerKey,
      );
      if (currentKey != vapidPublicKey) {
        await subscription.unsubscribe().toDart;
        subscription = null;
      }
    }

    subscription ??= await registration.pushManager
        .subscribe(
          web.PushSubscriptionOptionsInit(
            userVisibleOnly: true,
            applicationServerKey: vapidPublicKey.toJS,
          ),
        )
        .toDart;

    final p256dh = _keyToBase64Url(subscription.getKey('p256dh'));
    final auth = _keyToBase64Url(subscription.getKey('auth'));
    if (p256dh == null || auth == null) return null;

    return WebPushSubscription(
      endpoint: subscription.endpoint,
      p256dh: p256dh,
      auth: auth,
    );
  } catch (error) {
    debugPrint('Web Push: no se pudo suscribir el navegador ($error).');
    return null;
  }
}

/// Da de baja este navegador y devuelve el endpoint eliminado, si existía.
Future<String?> unsubscribeFromPush() async {
  try {
    final registration = await web.window.navigator.serviceWorker
        .getRegistration('push/')
        .toDart;
    if (registration == null) return null;
    final subscription =
        await registration.pushManager.getSubscription().toDart;
    if (subscription == null) return null;
    final endpoint = subscription.endpoint;
    await subscription.unsubscribe().toDart;
    return endpoint;
  } catch (error) {
    debugPrint('Web Push: no se pudo dar de baja el navegador ($error).');
    return null;
  }
}

String? _keyToBase64Url(JSArrayBuffer? buffer) {
  if (buffer == null) return null;
  final bytes = Uint8List.view(buffer.toDart);
  return base64Url.encode(bytes).replaceAll('=', '');
}

WebNotificationPermission _permissionFrom(String value) => switch (value) {
      'granted' => WebNotificationPermission.granted,
      'denied' => WebNotificationPermission.denied,
      _ => WebNotificationPermission.notRequested,
    };
