import 'notifications/web_notifications.dart';

/// Rutas con nombre de la app. En web son la URL visible (`/login`, `/app`…).
abstract final class AppRoutes {
  /// Página pública de presentación. Solo existe en el navegador.
  static const String home = '/';
  static const String login = '/login';
  static const String register = '/registro';

  /// Aplicación con la sesión iniciada.
  static const String app = '/app';
}

/// Traduce una ruta pedida a la que se debe mostrar.
///
/// - Con sesión iniciada siempre se entra en la app.
/// - Sin sesión, `/app` lleva al inicio de sesión.
/// - Fuera del navegador no hay página pública: se abre el inicio de sesión.
String resolveRoute(
  String? name, {
  required bool signedIn,
  required bool isWeb,
}) {
  if (signedIn) return AppRoutes.app;
  var path = Uri.tryParse(name ?? '')?.path ?? '';
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return switch (path) {
    AppRoutes.login || AppRoutes.app => AppRoutes.login,
    AppRoutes.register => AppRoutes.register,
    _ => isWeb ? AppRoutes.home : AppRoutes.login,
  };
}

/// Pila de rutas al arrancar. En web, el login y el registro se apilan sobre la
/// página pública para que «atrás» vuelva a ella.
///
/// Un Web Push abre la raíz con `?aviso=…`: si la sesión ha caducado se pide
/// iniciarla en vez de enseñar la página pública.
List<String> initialRoutes(
  String? name, {
  required bool signedIn,
  required bool isWeb,
}) {
  var top = resolveRoute(name, signedIn: signedIn, isWeb: isWeb);
  final hasNotice =
      Uri.tryParse(name ?? '')?.queryParameters.containsKey('aviso') ?? false;
  if (top == AppRoutes.home && hasNotice) top = AppRoutes.login;
  final overHome =
      isWeb && (top == AppRoutes.login || top == AppRoutes.register);
  return [if (overHome) AppRoutes.home, top];
}

String _launchUrl = '';

/// Guarda la URL con la que se abrió la app, antes de que la navegación la
/// sustituya: puede traer el destino de un Web Push (`?aviso=…`).
void captureLaunchUrl() => _launchUrl = currentBrowserUrl;

/// Devuelve la URL de arranque una sola vez.
String takeLaunchUrl() {
  final url = _launchUrl;
  _launchUrl = '';
  return url;
}
