import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/app_routes.dart';

void main() {
  String web(String? name, {bool signedIn = false}) =>
      resolveRoute(name, signedIn: signedIn, isWeb: true);

  test('en web sin sesión la raíz es la portada y /app pide entrar', () {
    expect(web('/'), AppRoutes.home);
    expect(web('/login'), AppRoutes.login);
    expect(web('/registro/'), AppRoutes.register);
    expect(web('/app'), AppRoutes.login);
    expect(web('/no-existe'), AppRoutes.home);
    expect(web(null), AppRoutes.home);
  });

  test('con sesión todas las rutas abren la app', () {
    for (final name in ['/', '/login', '/registro', '/app', '/otra']) {
      expect(web(name, signedIn: true), AppRoutes.app);
    }
  });

  test('fuera de web no hay portada', () {
    expect(resolveRoute('/', signedIn: false, isWeb: false), AppRoutes.login);
    expect(
      initialRoutes('/', signedIn: false, isWeb: false),
      [AppRoutes.login],
    );
  });

  test('login y registro se apilan sobre la portada', () {
    List<String> stack(String name, {bool signedIn = false}) =>
        initialRoutes(name, signedIn: signedIn, isWeb: true);

    expect(stack('/'), [AppRoutes.home]);
    expect(stack('/login'), [AppRoutes.home, AppRoutes.login]);
    expect(stack('/registro'), [AppRoutes.home, AppRoutes.register]);
    expect(stack('/login', signedIn: true), [AppRoutes.app]);
  });

  test('un aviso sin sesión lleva al login, no a la portada', () {
    expect(
      initialRoutes('/?aviso=turnos', signedIn: false, isWeb: true),
      [AppRoutes.home, AppRoutes.login],
    );
  });
}
