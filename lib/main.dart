import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_design.dart';
import 'app_routes.dart';
import 'auth_controller.dart';
import 'legacy/landing/landing.dart';
import 'screens/auth.dart';
import 'screens/establishment.dart';
import 'screens/forced_password.dart';
import 'screens/home.dart';
import 'screens/landing/landing.dart';
import 'theme.dart';

/// URL y clave pública del proyecto Supabase.
///
/// Se pasan en tiempo de compilación para no guardarlas en el código:
///
///     flutter run --dart-define-from-file=env.json
///
/// La clave es la publicable (`sb_publishable_…`): la seguridad real la
/// imponen las políticas RLS del servidor.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

Future<void> main() async {
  // URL limpias (`/login`) en lugar de `/#/login`. No hace nada fuera de web.
  usePathUrlStrategy();
  captureLaunchUrl();
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');

  // Sin las claves no se puede hablar con el backend. En vez de lanzar una
  // excepción (que en web deja la página en blanco), se muestra una pantalla
  // que explica cómo compilar correctamente.
  if (_supabaseUrl.isEmpty || _supabaseKey.isEmpty) {
    runApp(const _MissingConfigApp());
    return;
  }

  await Supabase.initialize(
    url: _supabaseUrl.replaceFirst(RegExp(r'/+$'), ''),
    publishableKey: _supabaseKey,
  );
  await AuthController.i.restore();

  runApp(const StockBarApp());
}

/// Pantalla que sustituye a la app cuando la compilación no trae las claves.
///
/// Es el caso típico de un despliegue web (Vercel, Netlify…) que ejecuta
/// `flutter build web` sin `--dart-define`.
class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppPalette>(
        valueListenable: selectedPalette,
        builder: (_, palette, __) => MaterialApp(
          title: 'La Favorita - Stock Bar',
          debugShowCheckedModeBanner: false,
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: palette.light,
          darkTheme: palette.dark,
          home: const _MissingConfigScreen(),
        ),
      );
}

/// Contenido de la pantalla de configuración ausente. Usa el `Theme` ya
/// resuelto por [MaterialApp] para respetar el modo claro/oscuro del sistema.
class _MissingConfigScreen extends StatelessWidget {
  const _MissingConfigScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = [
      if (_supabaseUrl.isEmpty) 'SUPABASE_URL',
      if (_supabaseKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
    ].join(' y ');

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.settings_ethernet,
                            color: theme.colorScheme.error,
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Falta configurar Supabase',
                              style: theme.textTheme.headlineSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Esta compilación no incluye $missing, así que la app '
                        'no puede conectarse a la base de datos.',
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 20),
                      Text('En local', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      const _Command(
                        'flutter run -d windows '
                        '--dart-define-from-file=env.json',
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'En Vercel (u otro CI)',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Define SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY en el '
                        'proyecto y pásalas al compilar:',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      const _Command(
                        'flutter build web --release \\\n'
                        '  --dart-define=SUPABASE_URL="\$SUPABASE_URL" \\\n'
                        '  --dart-define=SUPABASE_PUBLISHABLE_KEY="\$SUPABASE_PUBLISHABLE_KEY"',
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Solo hace falta la clave publicable. La clave secreta '
                        '(service_role) nunca se usa en el cliente. El resto '
                        'de la puesta en marcha está en supabase/README.md.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloque de código con fondo tenue, para copiar los comandos.
class _Command extends StatelessWidget {
  final String text;
  const _Command(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SelectableText(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontFamily: 'monospace',
          height: 1.5,
        ),
      ),
    );
  }
}

class StockBarApp extends StatefulWidget {
  const StockBarApp({super.key});

  @override
  State<StockBarApp> createState() => _StockBarAppState();
}

class _StockBarAppState extends State<StockBarApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late bool _signedIn = AuthController.i.isSignedIn;

  @override
  void initState() {
    super.initState();
    AuthController.i.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    AuthController.i.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// Al entrar o salir de la cuenta se vacía la pila, para que «atrás» no
  /// vuelva al login con sesión ni a la app sin ella.
  void _onAuthChanged() {
    final signedIn = AuthController.i.isSignedIn;
    if (signedIn == _signedIn) return;
    _signedIn = signedIn;
    _navigator.currentState?.pushNamedAndRemoveUntil(
      signedIn ? AppRoutes.app : AppRoutes.login,
      (_) => false,
    );
  }

  Route<void> _route(String name) => MaterialPageRoute(
        settings: RouteSettings(name: name),
        builder: (context) => switch (name) {
          AppRoutes.home => context.legacyUi
              ? const LegacyLandingScreen()
              : const LandingScreen(),
          AppRoutes.register => const AuthScreen(registering: true),
          AppRoutes.app => const _SignedInApp(),
          _ => const AuthScreen(),
        },
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppPalette>(
        valueListenable: selectedPalette,
        builder: (_, palette, __) => MaterialApp(
          navigatorKey: _navigator,
          title: 'La Favorita - Stock Bar',
          debugShowCheckedModeBanner: false,
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: palette.light,
          darkTheme: palette.dark,
          onGenerateInitialRoutes: (name) => [
            for (final route in initialRoutes(
              name,
              signedIn: _signedIn,
              isWeb: kIsWeb,
            ))
              _route(route),
          ],
          onGenerateRoute: (settings) => _route(
            resolveRoute(settings.name, signedIn: _signedIn, isWeb: kIsWeb),
          ),
        ),
      );
}

/// Contenido de `/app`: el cambio de contraseña obligatorio, la elección de
/// establecimiento o la app.
class _SignedInApp extends StatelessWidget {
  const _SignedInApp();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: AuthController.i,
        builder: (_, __) {
          final auth = AuthController.i;
          // Solo se ve durante la transición al cerrar sesión.
          if (!auth.isSignedIn) return const Scaffold();
          if (auth.mustChangePassword) return const ForcedPasswordScreen();
          if (auth.needsEstablishment) return const EstablishmentGateScreen();
          // Al cambiar de establecimiento, todas las pantallas empiezan de cero.
          return HomeScreen(key: ValueKey(auth.user!.establishmentId));
        },
      );
}
