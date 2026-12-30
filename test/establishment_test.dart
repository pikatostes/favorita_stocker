import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/establishments.dart';
import 'package:stock_bar/screens/establishment.dart';
import 'package:stock_bar/shifts.dart';

Future<void> _pump(WidgetTester tester, List<Establishment> items) async {
  await tester.pumpWidget(
    MaterialApp(home: EstablishmentGateScreen(load: () async => items)),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('la fila de my_establishments se convierte en modelo', () {
    final item = Establishment.fromRow(const {
      'id': 3,
      'name': 'Bar Peña',
      'role': 'admin',
      'is_owner': true,
      'is_current': true,
      'join_code': 'AAAA-BBBB-CCCC',
    });
    expect(item.isAdmin, isTrue);
    expect(item.roleLabel, 'Dueño');
    expect(item.joinCode, 'AAAA-BBBB-CCCC');
  });

  test('una cuenta sin local no tiene establecimiento', () {
    const row = {'id': 1, 'name': 'Ana', 'active': 1, 'role': 'employee'};
    expect(AppUser.fromRow(row).establishmentId, isNull);
    final user = AppUser.fromRow(
      {...row, 'establishment_id': 3, 'establishment_name': 'Bar Peña'},
    );
    expect(user.establishmentId, 3);
    expect(user.establishmentName, 'Bar Peña');
  });

  testWidgets('sin locales ofrece crear uno o unirse', (tester) async {
    await _pump(tester, const []);
    expect(find.text('Crear establecimiento'), findsOneWidget);
    expect(find.text('Unirme con un código'), findsOneWidget);

    await tester.tap(find.text('Crear establecimiento'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Este campo es obligatorio.'), findsOneWidget);
  });

  testWidgets('el código solo aparece en el local en uso que se administra',
      (tester) async {
    await _pump(tester, const [
      Establishment(
        id: 1,
        name: 'La Favorita',
        isAdmin: true,
        isCurrent: true,
        joinCode: 'AAAA-BBBB-CCCC',
      ),
      Establishment(id: 2, name: 'Bar Peña'),
    ]);
    expect(find.text('Administrador · En uso'), findsOneWidget);
    expect(find.text('AAAA-BBBB-CCCC'), findsOneWidget);
    expect(find.text('Bar Peña'), findsOneWidget);
    expect(find.text('Código de invitación'), findsOneWidget);
  });
}
