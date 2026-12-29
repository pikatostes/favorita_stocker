import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:stock_bar/models.dart';
import 'package:stock_bar/orders.dart';
import 'package:stock_bar/screens/admin/orders/order_card.dart';
import 'package:stock_bar/screens/admin/orders/order_editor_screen.dart';
import 'package:stock_bar/screens/admin/orders/order_settings_dialogs.dart';
import 'package:stock_bar/screens/admin/orders/orders_header.dart';
import 'package:stock_bar/screens/admin/orders/receive_order_screen.dart';
import 'package:stock_bar/shifts.dart';

const _measures = [
  MeasureUnit(id: 1, name: 'Unidad', factor: 1),
  MeasureUnit(id: 3, name: 'Caja de 24', factor: 24),
];

PurchaseOrder _order(OrderStatus status, {Floor? floor}) => PurchaseOrder(
      id: 12,
      floor: floor,
      supplierName: 'Muñoz',
      status: status,
      createdAt: DateTime(2026, 12, 9),
      lines: const [
        OrderLine(
          id: 101,
          productId: 1,
          productName: 'Cruzcampo',
          measureId: 3,
          measureName: 'Caja de 24',
          factor: 24,
          quantity: 2,
          received: true,
        ),
        OrderLine(
          id: 102,
          productId: 2,
          productName: 'Sol',
          measureId: 1,
          measureName: 'Unidad',
          quantity: 6,
        ),
      ],
    );

void _mobile(WidgetTester tester, {double width = 360}) {
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Abre [page] sobre otra pantalla y devuelve los resultados al cerrarse.
Future<List<Object?>> _open(
  WidgetTester tester,
  Widget page, {
  double width = 360,
}) async {
  _mobile(tester, width: width);
  final results = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => results.add(
              await Navigator.of(context).push<Object?>(
                MaterialPageRoute(builder: (_) => page),
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return results;
}

Finder _row(int id) => find.byKey(ValueKey('order-product-$id'));

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  group('editor', () {
    late List<PurchaseOrder> saved;

    Widget editor({PurchaseOrder? order}) => OrderEditorScreen(
          order: order,
          products: [
            Product(id: 1, name: 'Cruzcampo', unitInTerraceStock: 7),
            Product(id: 2, name: 'Sol'),
          ],
          suppliers: const [Supplier(id: 9, name: 'Muñoz')],
          measures: _measures,
          onSave: (order) async {
            saved.add(order);
            return 12;
          },
          onLoadConsumption: (_, floor) async =>
              floor == Floor.terraza ? {1: 60, 2: 24} : {1: 30, 99: 5},
        );

    setUp(() => saved = []);

    testWidgets('guarda cantidad, unidad y proveedor', (tester) async {
      final results = await _open(tester, editor(), width: 1000);
      final save = find.byKey(const ValueKey('save-order'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.tap(find.text('Sin proveedor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Muñoz').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: _row(2), matching: find.text('Caja de 24')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unidad').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: _row(2), matching: find.byType(TextField)),
        '6',
      );
      await tester.tap(find.byTooltip('Añadir Cruzcampo'));
      await tester.pump();
      expect(find.textContaining('Pides 24 uds'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(results, [12]);
      expect(saved.single.supplierId, 9);
      expect(
        saved.single.lines.map((l) => (l.productId, l.measureId, l.quantity)),
        [(1, 3, 1), (2, 1, 6)],
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('rellena lo consumido y recalcula al cambiar de unidad', (
      tester,
    ) async {
      await _open(tester, editor());
      await tester.tap(find.text('Añadir lo consumido'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Última noche'));
      await tester.pumpAndSettle();

      // 30 unidades son 2 cajas de 24, y solo se ve lo añadido.
      expect(find.textContaining('Pides 48 uds'), findsOneWidget);
      expect(_row(2), findsNothing);

      await tester.tap(
        find.descendant(of: _row(1), matching: find.text('Caja de 24')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unidad').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-order')));
      await tester.pumpAndSettle();
      expect(saved.single.lines.single.quantity, 30);
    });

    testWidgets('cambiar de planta recalcula el consumo y respeta lo manual', (
      tester,
    ) async {
      await _open(tester, editor());
      await tester.tap(find.byTooltip('Añadir Sol'));
      await tester.pump();
      await tester.tap(find.text('Añadir lo consumido'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Última noche'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('order-floor')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terraza').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Stock terraza: 7 uds'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save-order')));
      await tester.pumpAndSettle();

      expect(saved.single.floor, Floor.terraza);
      expect(
        saved.single.lines.map((l) => (l.productId, l.quantity)),
        [(1, 3), (2, 1)],
      );
    });

    testWidgets('en móvil el producto se despliega al añadirlo', (
      tester,
    ) async {
      await _open(tester, editor());
      Finder field(int id) =>
          find.descendant(of: _row(id), matching: find.byType(TextField));
      expect(field(1), findsNothing);
      expect(find.text('Notas (opcional)'), findsNothing);

      await tester.tap(find.byTooltip('Añadir Cruzcampo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Añadidos'));
      await tester.pumpAndSettle();
      // Vaciar el campo para escribir otra cantidad no lo hace desaparecer.
      await tester.enterText(field(1), '');
      await tester.pumpAndSettle();
      await tester.enterText(field(1), '3');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      expect(find.text('Exportar a PDF'), findsOneWidget);
      await tester.tap(find.text('Añadir nota'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Notas (opcional)'),
        'Por la mañana',
      );
      await tester.tap(find.byKey(const ValueKey('save-order')));
      await tester.pumpAndSettle();
      expect(saved.single.lines.single.quantity, 3);
      expect(saved.single.notes, 'Por la mañana');
      expect(tester.takeException(), isNull);
    });

    testWidgets('pide confirmación al salir con cambios', (tester) async {
      final results = await _open(
        tester,
        editor(order: _order(OrderStatus.pending)),
      );
      await tester.tap(find.byTooltip('Añadir Sol'));
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin guardar?'), findsOneWidget);
      await tester.tap(find.text('Salir'));
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(saved, isEmpty);
    });
  });

  group('recepción', () {
    testWidgets('finalizar con faltantes avisa del pedido nuevo', (
      tester,
    ) async {
      final marks = <Set<int>>[];
      (Set<int>, bool)? finalized;
      final results = await _open(
        tester,
        ReceiveOrderScreen(
          order: _order(OrderStatus.confirmed),
          onMark: (ids) async => marks.add(ids),
          onFinalize: (ids, addStock) async {
            finalized = (ids, addStock);
            return 13;
          },
        ),
      );
      // Respeta lo marcado antes y guarda cada cambio.
      expect(find.text('1 de 2 recibidos'), findsOneWidget);
      await tester.tap(find.text('Sol'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cruzcampo'));
      await tester.pumpAndSettle();
      expect(marks, [
        {101, 102},
        {102},
      ]);

      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('finalize-order')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Falta 1 producto'), findsOneWidget);
      await tester.tap(find.text('Finalizar'));
      await tester.pumpAndSettle();

      expect(finalized!.$1, {102});
      expect(finalized!.$2, isFalse);
      expect(results.single, contains('pedido nº 13'));
    });

    testWidgets('si falla, sigue abierta para reintentar', (tester) async {
      final results = await _open(
        tester,
        ReceiveOrderScreen(
          order: _order(OrderStatus.confirmed),
          onMark: (_) async {},
          onFinalize: (_, __) async => throw StateError('Sin conexión'),
        ),
      );
      await tester.tap(find.text('Marcar todo'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('finalize-order')));
      await tester.pumpAndSettle();
      expect(find.textContaining('todos los productos'), findsOneWidget);
      await tester.tap(find.text('Finalizar'));
      await tester.pumpAndSettle();

      expect(find.text('Sin conexión'), findsOneWidget);
      expect(find.text('Marcar como finalizado'), findsOneWidget);
      expect(results, isEmpty);
    });
  });

  testWidgets('un pedido de terraza se suma al stock de terraza', (
    tester,
  ) async {
    await _open(
      tester,
      ReceiveOrderScreen(
        order: _order(OrderStatus.confirmed, floor: Floor.terraza),
      ),
    );
    expect(find.text('Muñoz · Terraza'), findsOneWidget);
    expect(
      find.text('Sumar lo recibido al stock de terraza'),
      findsOneWidget,
    );
  });

  testWidgets('en móvil solo se ve la acción principal de cada estado', (
    tester,
  ) async {
    _mobile(tester);
    for (final (status, primary, menu) in [
      (
        OrderStatus.pending,
        'Confirmar',
        ['Editar', 'Exportar a PDF', 'Exportar a PNG', 'Eliminar'],
      ),
      (
        OrderStatus.confirmed,
        'Recibir pedido',
        ['Exportar a PDF', 'Exportar a PNG', 'Eliminar'],
      ),
      (OrderStatus.received, null, ['Exportar a PDF', 'Exportar a PNG']),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderCard(
              key: ValueKey(status),
              order: _order(status),
              onEdit: () {},
              onConfirm: () {},
              onReceive: () {},
              onDelete: () {},
            ),
          ),
        ),
      );
      final buttons = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(TextButton),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data);
      expect(buttons, [if (primary != null) primary]);
      expect(find.text('Editar'), findsNothing);

      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      for (final option in ['Editar', 'Exportar a PDF', 'Eliminar']) {
        expect(
          find.text(option),
          menu.contains(option) ? findsOneWidget : findsNothing,
          reason: '$status: $option',
        );
      }
      await tester.tapAt(const Offset(5, 1100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('la cabecera en móvil agrupa la gestión en un menú', (
    tester,
  ) async {
    _mobile(tester);
    var suppliers = 0;
    OrderStatus? filter;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrdersHeader(
            orders: [_order(OrderStatus.pending)],
            filter: null,
            onFilter: (status) => filter = status,
            onCreate: () {},
            onSuppliers: () => suppliers++,
            onMeasures: () {},
          ),
        ),
      ),
    );
    expect(find.text('Nuevo pedido'), findsNothing);
    await tester.tap(find.text('Por confirmar'));
    expect(filter, OrderStatus.pending);
    await tester.tap(find.byTooltip('Proveedores y unidades'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proveedores'));
    await tester.pumpAndSettle();
    expect(suppliers, 1);
  });

  testWidgets('cada estado ofrece solo sus acciones', (tester) async {
    _mobile(tester, width: 1000);
    const actions = [
      'Confirmar pedido',
      'Editar',
      'Recibir pedido',
      'Exportar',
    ];
    for (final (status, expected) in [
      (OrderStatus.pending, {'Confirmar pedido', 'Editar', 'Exportar'}),
      (OrderStatus.confirmed, {'Recibir pedido', 'Exportar'}),
      (OrderStatus.received, {'Exportar'}),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderCard(
              order: _order(status),
              onEdit: () {},
              onConfirm: () {},
              onReceive: () {},
              onDelete: () {},
            ),
          ),
        ),
      );
      for (final action in actions) {
        expect(
          find.text(action),
          expected.contains(action) ? findsOneWidget : findsNothing,
          reason: '$status: $action',
        );
      }
      expect(
        find.byTooltip('Eliminar pedido'),
        status == OrderStatus.received ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('la equivalencia se puede dar en otra unidad', (tester) async {
    MeasureUnit? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<MeasureUnit>(
              context: context,
              builder: (_) => const MeasureFormDialog(measures: _measures),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Palé');
    await tester.enterText(find.byKey(const ValueKey('measure-amount')), '40');
    await tester.tap(find.text('unidades'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caja de 24').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Equivale a 960 unidades de inventario.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(result!.name, 'Palé');
    expect(result!.factor, 960);
  });
}
