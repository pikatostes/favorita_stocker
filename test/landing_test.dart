import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/legacy/landing/landing.dart';
import 'package:stock_bar/screens/landing/landing.dart';

void main() {
  group('portada actual',
      () => _tests((email) => LandingScreen(contactEmail: email)));
  group('portada legacy',
      () => _tests((email) => LegacyLandingScreen(contactEmail: email)));
}

void _tests(Widget Function(String email) landing) {
  Future<List<String?>> pump(
    WidgetTester tester,
    Size size, {
    String email = '',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <String?>[];
    await tester.pumpWidget(MaterialApp(
      home: landing(email),
      onGenerateRoute: (settings) {
        opened.add(settings.name);
        return MaterialPageRoute(builder: (_) => const Scaffold());
      },
    ));
    return opened;
  }

  for (final width in [320.0, 390.0, 700.0, 900.0, 1024.0, 1440.0, 1920.0]) {
    testWidgets('se adapta a $width px sin desbordar', (tester) async {
      await pump(tester, Size(width, 800), email: 'hola@example.com');
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -20000),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('12:00'), findsNWidgets(2)); // reloj y franja
    });
  }

  testWidgets('Entrar y Crear cuenta abren sus rutas', (tester) async {
    final opened = await pump(tester, const Size(1440, 900));
    await tester.tap(find.text('Entrar').first);
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cuenta').first);
    await tester.pumpAndSettle();
    expect(opened, ['/login', '/registro']);
  });

  testWidgets('la demo solo se ofrece si hay correo de contacto',
      (tester) async {
    await pump(tester, const Size(1440, 900));
    expect(find.text('Pedir una demo'), findsNothing);
    await pump(tester, const Size(1440, 900), email: 'hola@example.com');
    expect(find.text('Pedir una demo'), findsNWidgets(2));
  });

  testWidgets('la demo recalcula las cajas', (tester) async {
    await pump(tester, const Size(1440, 900));
    expect(find.text('6 cajas, 2 viajes'), findsOneWidget);
    for (final slider in tester.widgetList<Slider>(find.byType(Slider))) {
      slider.onChanged!(0);
    }
    await tester.pump();
    expect(find.text('Nada que subir'), findsOneWidget);
  });
}
