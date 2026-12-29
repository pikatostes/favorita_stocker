import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_routes.dart';
import '../auth_controller.dart';
import '../widgets/app_logo.dart';
import '../widgets/retro_art.dart';

/// Pantalla previa a la aplicación: inicio de sesión o creación de cuenta.
class AuthScreen extends StatefulWidget {
  /// `true` para abrir directamente el formulario de registro.
  final bool registering;

  const AuthScreen({super.key, this.registering = false});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _surname = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  late bool _registering = widget.registering;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _surname.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _toggleMode() {
    setState(() {
      _registering = !_registering;
      _error = null;
      _confirm.clear();
    });
    // La URL acompaña al formulario visible sin perder lo ya escrito.
    if (kIsWeb) {
      SystemNavigator.routeInformationUpdated(
        uri: Uri.parse(_registering ? AppRoutes.register : AppRoutes.login),
        replace: true,
      );
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final controller = AuthController.i;
    final error = _registering
        ? await controller.register(
            name: _name.text,
            surname: _surname.text,
            email: _email.text,
            password: _password.text,
          )
        : await controller.login(_email.text, _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  /// Vuelve a la página pública (solo en el navegador).
  void _backToHome() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.home);
    }
  }

  String? _validateEmail(String? value) {
    final email = (value ?? '').trim();
    if (email.isEmpty) return 'Introduce tu email.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'El email no es válido.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final password = value ?? '';
    if (password.isEmpty) return 'Introduce tu contraseña.';
    if (_registering && password.length < 6) {
      return 'Debe tener al menos 6 caracteres.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = scheme.brightness == Brightness.light;
    final sign = light ? scheme.secondary : scheme.surface;
    return Scaffold(
      body: Sunburst(
        color: sign,
        ray: light ? scheme.surface : scheme.surfaceContainerLow,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RetroMascot(height: 130),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const AppLogo(height: 56),
                              const SizedBox(height: 20),
                              Text(
                                _registering
                                    ? 'Crear cuenta'
                                    : 'Iniciar sesión',
                                style: theme.textTheme.headlineMedium
                                    ?.copyWith(color: scheme.primary),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _registering
                                    ? 'Regístrate para acceder a la aplicación.'
                                    : 'Accede con tu email y contraseña.',
                                style: theme.textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 20),
                              if (_registering) ...[
                                TextFormField(
                                  controller: _name,
                                  textInputAction: TextInputAction.next,
                                  textCapitalization: TextCapitalization.words,
                                  autofillHints: const [
                                    AutofillHints.givenName
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Nombre',
                                    prefixIcon: Icon(Icons.person_outline),
                                  ),
                                  validator: (value) =>
                                      (value ?? '').trim().isEmpty
                                          ? 'Introduce tu nombre.'
                                          : null,
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _surname,
                                  textInputAction: TextInputAction.next,
                                  textCapitalization: TextCapitalization.words,
                                  autofillHints: const [
                                    AutofillHints.familyName
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Apellidos',
                                    prefixIcon: Icon(Icons.badge_outlined),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextFormField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                  prefixIcon: Icon(Icons.mail_outline),
                                ),
                                validator: _validateEmail,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _password,
                                obscureText: _obscure,
                                textInputAction: _registering
                                    ? TextInputAction.next
                                    : TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                onFieldSubmitted:
                                    _registering ? null : (_) => _submit(),
                                decoration: InputDecoration(
                                  labelText: 'Contraseña',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    tooltip: _obscure
                                        ? 'Mostrar contraseña'
                                        : 'Ocultar contraseña',
                                    icon: Icon(
                                      _obscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                    onPressed: () =>
                                        setState(() => _obscure = !_obscure),
                                  ),
                                ),
                                validator: _validatePassword,
                              ),
                              if (_registering) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _confirm,
                                  obscureText: _obscure,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _submit(),
                                  decoration: const InputDecoration(
                                    labelText: 'Repetir contraseña',
                                    prefixIcon: Icon(Icons.lock_reset_outlined),
                                  ),
                                  validator: (value) => value != _password.text
                                      ? 'Las contraseñas no coinciden.'
                                      : null,
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 16),
                                Text(
                                  _error!,
                                  style: TextStyle(
                                    color: theme.colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 24),
                              FilledButton(
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Text(
                                        _registering
                                            ? 'Crear cuenta'
                                            : 'Entrar',
                                      ),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: _busy ? null : _toggleMode,
                                child: Text(
                                  _registering
                                      ? 'Ya tengo cuenta · Iniciar sesión'
                                      : 'No tengo cuenta · Registrarme',
                                ),
                              ),
                              if (kIsWeb)
                                TextButton.icon(
                                  onPressed: _busy ? null : _backToHome,
                                  icon: const Icon(Icons.arrow_back, size: 18),
                                  label: const Text(
                                      'Volver a la página principal'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
