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

/// URL actual del navegador, para leer el destino de un Web Push
/// (`?aviso=...`) cuando la app arranca o el service worker la enfoca.
String get currentBrowserUrl {
  try {
    return web.window.location.href;
  } catch (_) {
    return '';
  }
}

/// Quita los parámetros `?aviso=...` de la barra de direcciones después de
/// navegar, para que recargar la página no repita la apertura del aviso.
///
/// Se limpian tanto la query normal como la que Flutter mueve al hash
/// (`#/?aviso=...`) con la estrategia de URL por defecto.
void clearBrowserNoticeQuery() {
  try {
    final location = web.window.location;
    if (!location.search.contains('aviso=') &&
        !location.hash.contains('aviso=')) {
      return;
    }
    final search = _cleanNoticeQuery(location.search) ?? '';
    final hash = location.hash;
    var nextHash = hash;
    final question = hash.indexOf('?');
    if (question >= 0) {
      final cleaned = _cleanNoticeQuery(hash.substring(question));
      nextHash = cleaned == null
          ? hash.substring(0, question)
          : '${hash.substring(0, question)}?$cleaned';
    }
    final clean =
        '${location.pathname}${search.isEmpty ? '' : '?$search'}$nextHash';
    web.window.history.replaceState(null, '', clean);
  } catch (_) {
    // Sin History API el parámetro se queda; no impide navegar.
  }
}

/// Devuelve la query sin los parámetros del aviso, o `null` si queda vacía.
String? _cleanNoticeQuery(String rawQuery) {
  final bare = rawQuery.startsWith('?') ? rawQuery.substring(1) : rawQuery;
  if (bare.isEmpty) return null;
  final Map<String, String> params;
  try {
    params = Uri.splitQueryString(bare);
  } catch (_) {
    return bare;
  }
  if (!params.containsKey('aviso')) return bare;
  params.remove('aviso');
  params.remove('fecha');
  params.remove('id');
  if (params.isEmpty) return null;
  return Uri(queryParameters: params).query;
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
  String? url,
}) {
  if (webNotificationPermission != WebNotificationPermission.granted) return;
  try {
    final notification = web.Notification(
      title,
      web.NotificationOptions(
        body: body,
        tag: tag ?? '',
        icon: 'icons/Icon-192.png',
      ),
    );
    if (url != null && url.isNotEmpty) {
      notification.onclick = ((web.Event _) {
        notification.close();
        try {
          web.window.focus();
          final target = Uri.parse(web.window.location.href).resolve(url);
          web.window.location.assign(target.toString());
        } catch (_) {
          // Si no se puede navegar, al menos la ventana queda enfocada.
        }
      }).toJS;
    }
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
