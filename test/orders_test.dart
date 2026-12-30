import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/export/order_export.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/orders.dart';
import 'package:stock_bar/screens/admin/orders/order_editor_screen.dart';
import 'package:stock_bar/shifts.dart';

const _unit = MeasureUnit(id: 1, name: 'Unidad', factor: 1);
const _bottle = MeasureUnit(id: 2, name: 'Botella 0,7 L', factor: 1);
const _box = MeasureUnit(id: 3, name: 'Caja de 24', factor: 24);
const _measures = [_unit, _bottle, _box];

PurchaseOrder _order({int? id = 12, int lines = 2, String notes = ''}) =>
    PurchaseOrder(
      id: id,
      supplierName: 'Distribuciones Muñoz',
      notes: notes,
      createdAt: DateTime(2026, 12, 9),
      lines: [
        for (var i = 1; i <= lines; i++)
          OrderLine(
            productId: i,
            productName: 'Producto $i · año',
            measureName: 'Caja de 24',
            factor: 24,
            quantity: i,
          ),
      ],
    );

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('la cantidad se redondea hacia arriba según el factor', () {
    expect(_box.quantityFor(0), 0);
    expect(_box.quantityFor(24), 1);
    expect(_box.quantityFor(30), 2);
    expect(_unit.quantityFor(30), 30);
  });

  test('valida nombre y equivalencia de una unidad', () {
    expect(_box.validationError, isNull);
    expect(const MeasureUnit(name: ' ', factor: 1).validationError, isNotNull);
    expect(const MeasureUnit(name: 'X', factor: 0).validationError, isNotNull);
    expect(
      const MeasureUnit(name: 'X', factor: 10001).validationError,
      isNotNull,
    );
  });

  test('propone la unidad de la caja, la botella o la última usada', () {
    final beer = Product(id: 1, name: 'Cerveza');
    final rum = Product(
      id: 2,
      name: 'Ron',
      box: const CrateType('Botella', 1, 1, 1, 1, 24, isBottle: true),
    );
    expect(suggestedMeasure(beer, _measures), _box);
    expect(suggestedMeasure(rum, _measures), _bottle);
    expect(suggestedMeasure(beer, _measures, lastUsedId: 1), _unit);
    expect(suggestedMeasure(beer, _measures, lastUsedId: 99), _box);
    expect(suggestedMeasure(beer, const []), isNull);
  });

  test('lee un pedido con sus líneas ordenadas por nombre', () {
    final order = PurchaseOrder.fromRow({
      'id': 5,
      'supplier_name': '',
      'status': 'recibido',
      'parent_id': 4,
      'created_at': '2026-12-09T10:00:00Z',
      'purchase_order_line': [
        {
          'id': 2,
          'product_id': 8,
          'product_name': 'Sol',
          'measure_id': 3,
          'measure_name': 'Caja de 24',
          'factor': 24,
          'quantity': 2,
          'received': true,
        },
        {
          'id': 1,
          'product_id': 7,
          'product_name': 'agua',
          'measure_id': null,
          'measure_name': 'Unidad',
          'factor': 1,
          'quantity': 6,
          'received': false,
        },
      ],
    });
    expect(order.status, OrderStatus.received);
    expect(order.supplierLabel, 'Sin proveedor');
    expect(order.parentId, 4);
    expect(order.lines.map((line) => line.productName), ['agua', 'Sol']);
    expect(order.lines.last.units, 48);
    expect(order.missing, 1);
    // Una unidad borrada no se recuerda.
    expect(lastUsedMeasures([order]), {8: 3});
  });

  test('la planta es opcional', () {
    PurchaseOrder read(String? floor) => PurchaseOrder.fromRow({
          'id': 1,
          'floor': floor,
          'created_at': '2026-12-09T10:00:00Z',
        });
    expect(read(null).floor, isNull);
    expect(read(null).floorLabel, 'Todo el local');
    expect(read('terraza').floor, Floor.terraza);
    expect(read('terraza').toOwnStock, isTrue);
    expect(read('karaoke').toOwnStock, isFalse);
  });

  test('consumo de la última noche o de todo el periodo', () {
    const nights = {
      '2026-12-05': {1: 10, 2: 4},
      '2026-12-04': {1: 5},
    };
    expect(consumptionTotals(nights), {1: 15, 2: 4});
    expect(consumptionTotals(nights, onlyLast: true), {1: 10, 2: 4});
    expect(consumptionTotals(const {}, onlyLast: true), isEmpty);
  });

  test('nombre del archivo exportado', () {
    expect(orderFileName(_order(), OrderExportFormat.pdf), 'pedido-12.pdf');
    expect(
      orderFileName(_order(id: null), OrderExportFormat.png),
      'pedido-2026-12-09.png',
    );
  });

  test('el texto del PDF se adapta a los caracteres disponibles', () {
    expect(pdfSafeText('Añejo – 5€ · ½'), 'Añejo - 5EUR · ½');
    expect(pdfSafeText('Ron 🍹'), 'Ron ?');
  });

  test('exporta a PDF pedidos de varias páginas', () async {
    final bytes = await buildOrderFile(
      _order(lines: 120, notes: 'Entregar por la mañana 🍹\nPuerta trasera'),
      OrderExportFormat.pdf,
      establishment: 'Bar Peña',
    );
    expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    final pages =
        RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;
    expect(pages, greaterThan(1));
  });

  testWidgets('exporta a PNG', (tester) async {
    await tester.runAsync(() async {
      final bytes = await buildOrderFile(
        _order(lines: 300, notes: 'Nota'),
        OrderExportFormat.png,
        establishment: 'Bar Peña',
      );
      expect(bytes.sublist(1, 4), ascii.encode('PNG'));
    });
  });
}
