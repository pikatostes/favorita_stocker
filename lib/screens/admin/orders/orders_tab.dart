import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../models.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';
import 'order_card.dart';
import 'order_editor_screen.dart';
import 'order_settings_dialogs.dart';
import 'receive_order_screen.dart';

/// Datos que necesitan el listado y el editor de pedidos.
typedef _OrdersData = ({
  List<PurchaseOrder> orders,
  List<Supplier> suppliers,
  List<MeasureUnit> measures,
  List<Product> products,
});

/// Pestaña Pedidos de Admin: listado por estado y acceso a crear, confirmar y
/// recibir pedidos, y a los proveedores y unidades de medida.
class OrdersTab extends StatefulWidget {
  const OrdersTab({super.key});

  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  late Future<_OrdersData> _future = _load();
  late final VoidCallback _stopWatching;

  /// Estado que se muestra; `null` para todos.
  OrderStatus? _filter;

  static Future<_OrdersData> _load() async {
    // `Future.wait` y no `(…).wait`: conserva el error original de la consulta.
    final results = await Future.wait<Object>([
      Db.i.purchaseOrders(),
      Db.i.suppliers(),
      Db.i.measureUnits(),
      // Con borrados: un pedido pendiente puede incluir un producto retirado.
      Db.i.products(includeDeleted: true),
    ]);
    return (
      orders: results[0] as List<PurchaseOrder>,
      suppliers: results[1] as List<Supplier>,
      measures: results[2] as List<MeasureUnit>,
      products: results[3] as List<Product>,
    );
  }

  @override
  void initState() {
    super.initState();
    _stopWatching = Db.i.watchTables(
      {
        ...Db.orderTables,
        ...Db.productTables,
        'supplier',
        'measure_unit',
      },
      _reload,
    );
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _edit(_OrdersData data, [PurchaseOrder? order]) async {
    final inOrder = {
      for (final line in order?.lines ?? const <OrderLine>[]) line.productId,
    };
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => OrderEditorScreen(
          order: order,
          products: [
            for (final product in data.products)
              if (!product.deleted || inOrder.contains(product.id)) product,
          ],
          suppliers: data.suppliers,
          measures: data.measures,
          lastMeasures: lastUsedMeasures(data.orders),
        ),
      ),
    );
    if (id == null || !mounted) return;
    showAppSnack(
      context,
      'Pedido nº $id guardado, por confirmar.',
      tone: AppTone.success,
    );
  }

  Future<void> _receive(PurchaseOrder order) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => ReceiveOrderScreen(order: order)),
    );
    if (message == null || !mounted) return;
    showAppSnack(context, message, tone: AppTone.success);
  }

  Future<void> _confirm(PurchaseOrder order) => _ask(
        title: '¿Confirmar el ${order.title.toLowerCase()}?',
        message: 'Quedará como hecho al proveedor y ya no se podrá editar.',
        confirmLabel: 'Confirmar',
        action: () => Db.i.confirmPurchaseOrder(order.id!),
        done: '${order.title} confirmado.',
      );

  Future<void> _delete(PurchaseOrder order) => _ask(
        title: '¿Eliminar el ${order.title.toLowerCase()}?',
        message: 'Esta acción no se puede deshacer.',
        confirmLabel: 'Eliminar',
        action: () => Db.i.deletePurchaseOrder(order.id!),
        done: '${order.title} eliminado.',
      );

  Future<void> _ask({
    required String title,
    required String message,
    required String confirmLabel,
    required Future<void> Function() action,
    required String done,
  }) async {
    final ok = await showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
    );
    if (!ok) return;
    try {
      await action();
      if (mounted) showAppSnack(context, done, tone: AppTone.success);
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  Widget _header(_OrdersData data) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                onPressed: () => _edit(data),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nuevo pedido'),
              ),
              OutlinedButton.icon(
                onPressed: () => showSuppliersDialog(context),
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: const Text('Proveedores'),
              ),
              OutlinedButton.icon(
                onPressed: () => showMeasuresDialog(context),
                icon: const Icon(Icons.straighten, size: 18),
                label: const Text('Unidades de medida'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                showCheckmark: false,
                label: Text('Todos (${data.orders.length})'),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final status in OrderStatus.values)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(
                    '${status.label} '
                    '(${data.orders.where((o) => o.status == status).length})',
                  ),
                  selected: _filter == status,
                  onSelected: (_) => setState(() => _filter = status),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<_OrdersData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return AppErrorState(
              title: 'No se pudieron cargar los pedidos.',
              error: describeDbError(snapshot.error!),
              onRetry: _reload,
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return const AppLoadingState(label: 'Cargando pedidos…');
          }
          final orders = [
            for (final order in data.orders)
              if (_filter == null || order.status == _filter) order,
          ];
          return AppContentFrame(
            maxWidth: 860,
            child: ListView.builder(
              padding: const EdgeInsets.all(AppSpacing.lg),
              itemCount: orders.isEmpty ? 2 : orders.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _header(data);
                if (orders.isEmpty) {
                  return const AppEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No hay pedidos.',
                    message: 'Crea uno con «Nuevo pedido».',
                  );
                }
                final order = orders[index - 1];
                return OrderCard(
                  key: ValueKey(order.id),
                  order: order,
                  onEdit: () => _edit(data, order),
                  onConfirm: () => _confirm(order),
                  onReceive: () => _receive(order),
                  onDelete: () => _delete(order),
                );
              },
            ),
          );
        },
      );
}
