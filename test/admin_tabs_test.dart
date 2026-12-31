import 'package:flutter_test/flutter_test.dart';
import 'package:stock_bar/screens/admin/admin.dart';

void main() {
  test(
      'Admin agrupa Calendario, Inventario, Pedidos, Incidencias y Configuración',
      () {
    expect(
      AdminTab.values.map((tab) => tab.label),
      [
        'Calendario',
        'Inventario',
        'Pedidos',
        'Incidencias',
        'Configuración',
      ],
    );
  });
}
