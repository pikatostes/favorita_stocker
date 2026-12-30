import 'models.dart';
import 'shifts.dart' show Floor;

/// Proveedor al que se hacen los pedidos.
class Supplier {
  final int? id;
  final String name;
  final String phone;
  final String email;

  const Supplier({
    this.id,
    required this.name,
    this.phone = '',
    this.email = '',
  });

  factory Supplier.fromRow(Map<String, Object?> row) => Supplier(
        id: row['id'] as int?,
        name: (row['name'] as String?) ?? '',
        phone: (row['phone'] as String?) ?? '',
        email: (row['email'] as String?) ?? '',
      );

  /// Teléfono y email en una línea; vacío si no se han indicado.
  String get contact =>
      [phone.trim(), email.trim()].where((p) => p.isNotEmpty).join(' · ');

  String? get validationError {
    if (name.trim().isEmpty) return 'El nombre es obligatorio.';
    if (email.trim().isNotEmpty && !email.contains('@')) {
      return 'El email no es válido.';
    }
    return null;
  }
}

/// Unidad en la que se pide un producto («Caja de 24», «Botella 0,7 L»…).
///
/// [factor] es la conversión a unidades de inventario: cuántas unidades de
/// stock contiene una. Con él se pasa de cualquier unidad a otra.
class MeasureUnit {
  static const int maxFactor = 10000;

  final int? id;
  final String name;
  final int factor;

  const MeasureUnit({this.id, required this.name, required this.factor});

  factory MeasureUnit.fromRow(Map<String, Object?> row) => MeasureUnit(
        id: row['id'] as int?,
        name: (row['name'] as String?) ?? '',
        factor: (row['factor'] as int?) ?? 1,
      );

  /// Cantidad necesaria para cubrir [units] unidades. Redondea hacia arriba:
  /// 30 botellines son 2 cajas de 24.
  int quantityFor(int units) => units <= 0 ? 0 : (units / factor).ceil();

  String? get validationError {
    if (name.trim().isEmpty) return 'El nombre es obligatorio.';
    if (factor < 1 || factor > maxFactor) {
      return 'La equivalencia debe estar entre 1 y $maxFactor unidades.';
    }
    return null;
  }
}

/// Estado de un pedido. Solo se edita mientras está por confirmar.
enum OrderStatus {
  pending('pendiente', 'Por confirmar'),
  confirmed('confirmado', 'Confirmado'),
  received('recibido', 'Recibido');

  const OrderStatus(this.db, this.label);

  final String db;
  final String label;

  static OrderStatus fromDb(String? value) => values.firstWhere(
        (status) => status.db == value,
        orElse: () => OrderStatus.pending,
      );
}

/// Producto de un pedido. Nombre, unidad y factor son una copia del momento en
/// que se guardó, para que el histórico no cambie al editar el catálogo.
class OrderLine {
  final int? id;
  final int productId;
  final String productName;

  /// `null` si la unidad de medida se borró después de hacer el pedido.
  final int? measureId;
  final String measureName;
  final int factor;
  final int quantity;
  final bool received;

  const OrderLine({
    this.id,
    required this.productId,
    required this.productName,
    this.measureId,
    required this.measureName,
    this.factor = 1,
    required this.quantity,
    this.received = false,
  });

  factory OrderLine.fromRow(Map<String, Object?> row) => OrderLine(
        id: row['id'] as int?,
        productId: row['product_id'] as int,
        productName: (row['product_name'] as String?) ?? '',
        measureId: row['measure_id'] as int?,
        measureName: (row['measure_name'] as String?) ?? '',
        factor: (row['factor'] as int?) ?? 1,
        quantity: (row['quantity'] as int?) ?? 0,
        received: row['received'] == true,
      );

  /// Unidades de inventario que representa la línea.
  int get units => quantity * factor;

  /// «2 × Caja de 24».
  String get quantityLabel => '$quantity × $measureName';
}

/// Nombre de la planta de un pedido; sin planta es para todo el local.
String orderFloorLabel(Floor? floor) => floor?.label ?? 'Todo el local';

/// Pedido a un proveedor (o sin proveedor, si solo se quiere exportar).
class PurchaseOrder {
  final int? id;
  final int? supplierId;
  final String supplierName;

  /// Planta para la que se pide; `null` si es para todo el local.
  final Floor? floor;
  final OrderStatus status;
  final String notes;

  /// Pedido del que procede, si se creó con lo que faltó por recibir.
  final int? parentId;
  final DateTime createdAt;
  final DateTime? confirmedAt;
  final DateTime? receivedAt;
  final List<OrderLine> lines;

  const PurchaseOrder({
    this.id,
    this.supplierId,
    this.supplierName = '',
    this.floor,
    this.status = OrderStatus.pending,
    this.notes = '',
    this.parentId,
    required this.createdAt,
    this.confirmedAt,
    this.receivedAt,
    this.lines = const [],
  });

  factory PurchaseOrder.fromRow(Map<String, Object?> row) {
    DateTime? date(String key) =>
        DateTime.tryParse((row[key] as String?) ?? '')?.toLocal();
    final rawLines = row['purchase_order_line'];
    return PurchaseOrder(
      id: row['id'] as int?,
      supplierId: row['supplier_id'] as int?,
      supplierName: (row['supplier_name'] as String?) ?? '',
      floor:
          row['floor'] == null ? null : Floor.fromDb(row['floor'] as String?),
      status: OrderStatus.fromDb(row['status'] as String?),
      notes: (row['notes'] as String?) ?? '',
      parentId: row['parent_id'] as int?,
      createdAt: date('created_at') ?? DateTime.now(),
      confirmedAt: date('confirmed_at'),
      receivedAt: date('received_at'),
      lines: [
        if (rawLines is List)
          for (final line in rawLines)
            OrderLine.fromRow(Map<String, Object?>.from(line as Map)),
      ]..sort((a, b) =>
          a.productName.toLowerCase().compareTo(b.productName.toLowerCase())),
    );
  }

  String get title => id == null ? 'Pedido' : 'Pedido nº $id';

  String get supplierLabel =>
      supplierName.trim().isEmpty ? 'Sin proveedor' : supplierName.trim();

  String get floorLabel => orderFloorLabel(floor);

  /// Lo recibido va al stock propio de la planta y no al general.
  bool get toOwnStock => floor?.ownStock ?? false;

  /// Productos que no llegaron en un pedido ya recibido.
  int get missing => lines.where((line) => !line.received).length;
}

/// Unidad con la que se pidió cada producto la última vez (producto -> unidad).
///
/// [orders] debe venir del más reciente al más antiguo.
Map<int, int> lastUsedMeasures(Iterable<PurchaseOrder> orders) {
  final result = <int, int>{};
  for (final order in orders) {
    for (final line in order.lines) {
      final measure = line.measureId;
      if (measure != null) result.putIfAbsent(line.productId, () => measure);
    }
  }
  return result;
}

/// Unidad propuesta para [product]: la última que se usó o, si nunca se ha
/// pedido, la que coincide con su caja (o una botella, en el alcohol).
///
/// Devuelve `null` solo si no hay ninguna unidad creada.
MeasureUnit? suggestedMeasure(
  Product product,
  List<MeasureUnit> measures, {
  int? lastUsedId,
}) {
  if (measures.isEmpty) return null;
  MeasureUnit? first(bool Function(MeasureUnit) test) {
    for (final measure in measures) {
      if (test(measure)) return measure;
    }
    return null;
  }

  return first((m) => lastUsedId != null && m.id == lastUsedId) ??
      (product.isBottle
          ? first((m) =>
              m.factor == 1 && m.name.toLowerCase().startsWith('botella'))
          : first((m) => m.factor == product.unitsPerBox)) ??
      first((m) => m.factor == 1) ??
      measures.first;
}
