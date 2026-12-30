import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/app_design.dart';
import 'package:stock_bar/legacy/legacy_theme.dart';
import 'package:stock_bar/theme.dart';
import 'package:stock_bar/widgets/app_ui.dart';
import 'package:stock_bar/widgets/palette_picker.dart';
import 'package:stock_bar/widgets/retro_art.dart';

void main() {
  tearDown(() {
    // Deja el estado global como al arrancar.
    setLegacyMode(false);
    selectedPalette.value = AppPalettes.diner;
    setLegacyMode(true);
    selectedPalette.value = LegacyPalettes.favorita;
  });

  test('la app arranca en modo legacy con la paleta Favorita', () {
    expect(selectedPalette.value, same(LegacyPalettes.favorita));
    expect(selectedPalette.value.light.legacyUi, isTrue);
    expect(selectedPalette.value.dark.legacyUi, isTrue);
  });

  test('cada modo recuerda su paleta', () {
    selectedPalette.value = LegacyPalettes.all.last;
    setLegacyMode(false);
    expect(selectedPalette.value, same(AppPalettes.diner));
    selectedPalette.value = AppPalettes.madera;
    setLegacyMode(true);
    expect(selectedPalette.value, same(LegacyPalettes.all.last));
    setLegacyMode(true); // Repetirlo no cambia nada.
    expect(selectedPalette.value, same(LegacyPalettes.all.last));
    setLegacyMode(false);
    expect(selectedPalette.value, same(AppPalettes.madera));
  });

  testWidgets('el interruptor cambia la interfaz ya montada y las paletas',
      (tester) async {
    await tester.pumpWidget(ValueListenableBuilder<AppPalette>(
      valueListenable: selectedPalette,
      builder: (_, palette, __) => MaterialApp(
        theme: palette.light,
        home: const Scaffold(
          body: Column(children: [
            LegacyModeTile(),
            PaletteTile(),
            AppEmptyState(icon: Icons.inbox, title: 'Vacío'),
          ]),
        ),
      ),
    ));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.byType(Starburst), findsNothing);

    await tester.tap(find.text('Modo legacy'));
    await tester.pumpAndSettle();
    expect(find.byType(Starburst), findsOneWidget);
    await tester.tap(find.text('Paleta de colores'));
    await tester.pumpAndSettle();
    expect(find.text('Happy Days Diner'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Modo legacy'));
    await tester.pumpAndSettle();
    expect(find.byType(Starburst), findsNothing);
    await tester.tap(find.text('Paleta de colores'));
    await tester.pumpAndSettle();
    expect(find.text('Happy Days Diner'), findsNothing);
  });
}
