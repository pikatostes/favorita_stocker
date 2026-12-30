import 'dart:async';

import 'package:flutter/foundation.dart';

import 'db.dart';
import 'notifications.dart';
import 'shifts.dart';
import 'venue_setup.dart';

/// Estado global de la sesión. La pantalla raíz escucha este controlador para
/// mostrar el login, el cambio de contraseña obligatorio o la aplicación.
class AuthController extends ChangeNotifier {
  AuthController._();
  static final AuthController i = AuthController._();

  AppUser? _user;
  StreamSubscription<bool>? _authSubscription;
  VoidCallback? _stopWatching;
  bool _switching = false;

  AppUser? get user => _user;
  bool get isSignedIn => _user != null;

  /// `true` mientras la cuenta siga usando la contraseña temporal.
  bool get mustChangePassword => _user?.mustChangePassword ?? false;

  /// `true` si la cuenta tiene que crear, elegir o unirse a un establecimiento
  /// antes de entrar.
  bool get needsEstablishment =>
      _user != null && _user!.establishmentId == null;

  /// Recupera la sesión guardada por Supabase Auth al arrancar.
  Future<void> restore() async {
    _authSubscription ??= Db.i.signedOut.listen((signedOut) {
      if (!signedOut || _user == null) return;
      _setUser(null);
      _unwatch();
      NotificationsController.i.stop();
      unawaited(Db.i.disconnectRealtime());
      notifyListeners();
    });

    final restored = await Db.i.currentUser();
    if (restored != null) {
      await _enter(restored);
    } else {
      _setUser(null);
    }
    notifyListeners();
  }

  /// Cambia la cuenta y, con ella, las plantas, el horario y el logotipo que
  /// usa toda la app.
  void _setUser(AppUser? user) {
    _user = user;
    venueSetup.value = user?.setup ?? VenueSetup(name: user?.establishmentName);
  }

  Future<void> _enter(AppUser user) async {
    _setUser(user);
    NotificationsController.i.start(user);
    // Cargar los avisos guardados antes de abrir Realtime: así `Db` sabe si
    // debe escuchar `notification` o el modo de respaldo.
    await NotificationsController.i.refresh();
    await Db.i.connectRealtime();
    _stopWatching ??= Db.i.watchTables(
      const {'profiles', 'establishment_member', 'floor'},
      () => unawaited(_syncOwnUser()),
    );
  }

  void _unwatch() {
    _stopWatching?.call();
    _stopWatching = null;
  }

  /// Recoge los cambios hechos desde fuera: otro dispositivo cambia de
  /// establecimiento o un administrador cambia el rol o da de baja la cuenta.
  Future<void> _syncOwnUser() async {
    if (_switching || _user == null) return;
    try {
      await _reload();
    } catch (error) {
      debugPrint('Sesión: no se pudo actualizar el usuario ($error).');
    }
  }

  /// Vuelve a leer la cuenta y, si ha cambiado de establecimiento, descarta los
  /// datos y avisos del anterior.
  Future<void> _reload() async {
    final previous = _user;
    final updated = await Db.i.currentUser();
    if (previous == null || _user == null) return; // Sesión cerrada entretanto.
    if (updated == null) {
      await logout();
      return;
    }
    if (updated.establishmentId != previous.establishmentId) {
      Db.i.clearCache();
      NotificationsController.i.stop();
    }
    final previousSetup = venueSetup.value;
    _setUser(updated);
    NotificationsController.i.start(updated);
    await NotificationsController.i.refresh();
    notifyListeners();
    // Lo que hay en pantalla lleva las plantas y horas anteriores.
    if (updated.establishmentId == previous.establishmentId &&
        venueSetup.value != previousSetup) {
      Db.i.reloadAll();
    }
  }

  /// Ejecuta [action] (crear, unirse, cambiar o renombrar un establecimiento) y
  /// actualiza la sesión. Devuelve `null` si fue bien o el mensaje de error.
  Future<String?> updateEstablishment(Future<void> Function() action) async {
    if (_user == null) return 'No hay una sesión iniciada.';
    if (_switching) return 'Espera a que termine el cambio anterior.';
    _switching = true;
    try {
      await action();
      await _reload();
      return null;
    } catch (error) {
      return describeDbError(error);
    } finally {
      _switching = false;
    }
  }

  /// Inicia sesión. Devuelve `null` si fue bien o el mensaje de error.
  Future<String?> login(String email, String password) async {
    try {
      final user = await Db.i.authenticate(email, password);
      if (user == null) return 'Email o contraseña incorrectos.';
      await _enter(user);
      notifyListeners();
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      return 'No se pudo iniciar sesión: $e';
    }
  }

  /// Crea una cuenta y deja la sesión iniciada.
  Future<String?> register({
    required String name,
    required String surname,
    required String email,
    required String password,
  }) async {
    try {
      final user = await Db.i.registerUser(
        name: name,
        surname: surname,
        email: email,
        password: password,
      );
      await _enter(user);
      notifyListeners();
      return null;
    } on StateError catch (e) {
      return e.message;
    } on ArgumentError catch (e) {
      return e.message?.toString() ?? 'Datos de registro no válidos.';
    } catch (e) {
      return 'No se pudo crear la cuenta: $e';
    }
  }

  /// Vuelve a leer el usuario de la base de datos (tras editar el perfil).
  Future<void> refresh() async {
    if (_user == null) return;
    await _reload();
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final id = _user?.id;
    if (id == null) return 'No hay una sesión iniciada.';
    try {
      await Db.i.changePassword(id, currentPassword, newPassword);
      await refresh();
      return null;
    } on StateError catch (e) {
      return e.message;
    } on ArgumentError catch (e) {
      return e.message?.toString() ?? 'La contraseña no es válida.';
    } catch (e) {
      return 'No se pudo cambiar la contraseña: $e';
    }
  }

  /// Sustituye la contraseña temporal. El usuario ya tiene sesión iniciada, así
  /// que no se le pide la contraseña actual.
  Future<String?> setInitialPassword(String newPassword) async {
    if (_user == null) return 'No hay una sesión iniciada.';
    try {
      await Db.i.setPassword(newPassword);
      await refresh();
      return null;
    } on StateError catch (e) {
      return e.message;
    } on ArgumentError catch (e) {
      return e.message?.toString() ?? 'La contraseña no es válida.';
    } catch (e) {
      return 'No se pudo cambiar la contraseña: $e';
    }
  }

  Future<void> logout() async {
    // Antes de cerrar la sesión: dar de baja este navegador de Web Push para
    // que el dispositivo no siga recibiendo avisos de la cuenta.
    _unwatch();
    await NotificationsController.i.forgetThisDevice();
    await Db.i.logout();
    _setUser(null);
    NotificationsController.i.stop();
    notifyListeners();
  }
}
