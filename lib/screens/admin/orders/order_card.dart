import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../formats.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';
import 'order_export_button.dart';

/// Etiqueta con el estado de un pedido.
class OrderStatusPill extends StatelessWidget {
  final OrderStatus status;

  const OrderStatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) => StatusPill(
        label: status.label,
        dense: true,
        icon: switch (status) {
          OrderStatus.pending => Icons.edit_note,
          OrderStatus.confirmed => Icons.local_shipping_outlined,
          OrderStatus.received => Icons.inventory_outlined,
        },
        tone: switch (status) {
          OrderStatus.pending => AppTone.warning,
          OrderStatus.confirmed => AppTone.info,
          OrderStatus.received => AppTone.success,
        },
      );
}

/// Pedido en el listado, con sus productos desplegables y las acciones que
/// permite su estado.
class OrderCard extends StatelessWidget {
  final PurchaseOrder order;
  final VoidCallback onEdit;
  final VoidCallback onConfirm;
  final VoidCallback onReceive;
  final VoidCallback onDelete;

  const OrderCard({
    super.key,
    required this.order,
    required this.onEdit,
    required this.onConfirm,
    required this.onReceive,
    required this.onDelete,
  });

  String get _dates => switch (order.status) {
        OrderStatus.pending => 'Creado ${formatShortDate(order.createdAt)}',
        OrderStatus.confirmed =>
          'Pedido ${formatShortDate(order.confirmedAt ?? order.createdAt)}',
        OrderStatus.received =>
          'Recibido ${formatShortDate(order.receivedAt ?? order.createdAt)}',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final received = order.status == OrderStatus.received;
    final count = order.lines.length;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        order.title,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    OrderStatusPill(status: order.status),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text('${order.supplierLabel} · $_dates'),
                MutedText('Para: ${order.floorLabel}'),
                if (order.parentId != null)
                  MutedText('Lo que faltó del pedido nº ${order.parentId}'),
                if (order.notes.trim().isNotEmpty)
                  MutedText(order.notes.trim(), maxLines: 3),
              ],
            ),
          ),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: PageStorageKey('order-lines-${order.id}'),
              dense: true,
              title: Text(
                '$count ${count == 1 ? 'producto' : 'productos'}'
                '${received && order.missing > 0 ? ' · ${order.missing} sin recibir' : ''}',
              ),
              children: [
                for (final line in order.lines)
                  ListTile(
                    dense: true,
                    leading: received
                        ? Icon(
                            line.received ? Icons.check_circle : Icons.cancel,
                            size: 20,
                            color: line.received
                                ? AppSemanticColors.of(context).success
                                : theme.colorScheme.error,
                            semanticLabel:
                                line.received ? 'Recibido' : 'No recibido',
                          )
                        : null,
                    title: Text(line.productName),
                    trailing: Text(line.quantityLabel),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (order.status == OrderStatus.pending) ...[
                  FilledButton.icon(
                    onPressed: onConfirm,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Confirmar pedido'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Editar'),
                  ),
                ],
                if (order.status == OrderStatus.confirmed)
                  FilledButton.icon(
                    onPressed: onReceive,
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Recibir pedido'),
                  ),
                OrderExportButton(order: () => order),
                if (!received)
                  IconButton(
                    tooltip: 'Eliminar pedido',
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
