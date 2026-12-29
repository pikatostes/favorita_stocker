import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../export/order_export.dart';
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

/// Acciones secundarias de un pedido en móvil.
enum _OrderAction { edit, pdf, png, delete }

/// Pedido en el listado, con sus productos desplegables y las acciones que
/// permite su estado.
///
/// En móvil solo se ve la acción principal; el resto va en un menú y los
/// detalles aparecen al desplegar la tarjeta.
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
  Widget build(BuildContext context) =>
      context.isMobileLayout ? _compact(context) : _regular(context);

  Widget _line(BuildContext context, OrderLine line) => ListTile(
        dense: true,
        leading: order.status == OrderStatus.received
            ? Icon(
                line.received ? Icons.check_circle : Icons.cancel,
                size: 20,
                color: line.received
                    ? AppSemanticColors.of(context).success
                    : Theme.of(context).colorScheme.error,
                semanticLabel: line.received ? 'Recibido' : 'No recibido',
              )
            : null,
        title: Text(line.productName),
        trailing: Text(line.quantityLabel),
      );

  Widget _compact(BuildContext context) {
    final theme = Theme.of(context);
    final noSupplier = order.supplierName.trim().isEmpty;
    final received = order.status == OrderStatus.received;
    final incomplete = received && order.missing > 0;
    final count = order.lines.length;
    final color = appToneColors(
      context,
      switch (order.status) {
        OrderStatus.pending => AppTone.warning,
        OrderStatus.confirmed => AppTone.info,
        OrderStatus.received => incomplete ? AppTone.warning : AppTone.success,
      },
    ).foreground;
    final date = switch (order.status) {
      OrderStatus.pending => order.createdAt,
      OrderStatus.confirmed => order.confirmedAt ?? order.createdAt,
      OrderStatus.received => order.receivedAt ?? order.createdAt,
    };
    final extra = [
      if (order.parentId != null)
        'Lo que faltó del pedido nº ${order.parentId}',
      if (order.notes.trim().isNotEmpty) order.notes.trim(),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: PageStorageKey('order-lines-${order.id}'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text(
                noSupplier ? order.title : order.supplierLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              subtitle: MutedText(
                [
                  if (!noSupplier) 'Nº ${order.id}',
                  if (order.floor != null) order.floorLabel,
                  '$count ${count == 1 ? 'producto' : 'productos'}',
                  formatDayMonth(date),
                ].join(' · '),
              ),
              children: [
                for (final text in extra)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: MutedText(text),
                  ),
                for (final line in order.lines) _line(context, line),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(Icons.circle, size: 8, color: color),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    incomplete
                        ? '${order.missing} sin recibir'
                        : order.status.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                ),
                if (order.status == OrderStatus.pending)
                  TextButton(
                    onPressed: onConfirm,
                    child: const Text('Confirmar'),
                  ),
                if (order.status == OrderStatus.confirmed)
                  TextButton(
                    onPressed: onReceive,
                    child: const Text('Recibir pedido'),
                  ),
                _menu(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context) => PopupMenuButton<_OrderAction>(
        tooltip: 'Más opciones',
        icon: const Icon(Icons.more_vert),
        onSelected: (action) {
          switch (action) {
            case _OrderAction.edit:
              onEdit();
            case _OrderAction.pdf:
              exportOrder(context, order, OrderExportFormat.pdf);
            case _OrderAction.png:
              exportOrder(context, order, OrderExportFormat.png);
            case _OrderAction.delete:
              onDelete();
          }
        },
        itemBuilder: (_) => [
          if (order.status == OrderStatus.pending)
            const PopupMenuItem(
              value: _OrderAction.edit,
              child: Text('Editar'),
            ),
          const PopupMenuItem(
            value: _OrderAction.pdf,
            child: Text('Exportar a PDF'),
          ),
          const PopupMenuItem(
            value: _OrderAction.png,
            child: Text('Exportar a PNG'),
          ),
          if (order.status != OrderStatus.received)
            const PopupMenuItem(
              value: _OrderAction.delete,
              child: Text('Eliminar'),
            ),
        ],
      );

  Widget _regular(BuildContext context) {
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
                for (final line in order.lines) _line(context, line),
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
