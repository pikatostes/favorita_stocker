import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../orders.dart';

/// Cabecera del listado de pedidos: filtro por estado y acceso a crear,
/// proveedores y unidades de medida.
///
/// En móvil ocupa una sola línea: los filtros se desplazan en horizontal, la
/// gestión va en un menú y crear es el botón flotante del listado.
class OrdersHeader extends StatelessWidget {
  final List<PurchaseOrder> orders;

  /// Estado que se muestra; `null` para todos.
  final OrderStatus? filter;
  final ValueChanged<OrderStatus?> onFilter;
  final VoidCallback onCreate;
  final VoidCallback onSuppliers;
  final VoidCallback onMeasures;

  const OrdersHeader({
    super.key,
    required this.orders,
    required this.filter,
    required this.onFilter,
    required this.onCreate,
    required this.onSuppliers,
    required this.onMeasures,
  });

  @override
  Widget build(BuildContext context) =>
      context.isMobileLayout ? _compact() : _regular();

  Widget _compact() => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: AppSpacing.xs,
                  children: [
                    for (final status in [null, ...OrderStatus.values])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(status?.label ?? 'Todos'),
                        selected: filter == status,
                        onSelected: (_) => onFilter(status),
                      ),
                  ],
                ),
              ),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Proveedores y unidades',
              icon: const Icon(Icons.more_vert),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: onSuppliers,
                  child: const Text('Proveedores'),
                ),
                PopupMenuItem(
                  value: onMeasures,
                  child: const Text('Unidades de medida'),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _regular() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nuevo pedido'),
              ),
              OutlinedButton.icon(
                onPressed: onSuppliers,
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: const Text('Proveedores'),
              ),
              OutlinedButton.icon(
                onPressed: onMeasures,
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
                label: Text('Todos (${orders.length})'),
                selected: filter == null,
                onSelected: (_) => onFilter(null),
              ),
              for (final status in OrderStatus.values)
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(
                    '${status.label} '
                    '(${orders.where((o) => o.status == status).length})',
                  ),
                  selected: filter == status,
                  onSelected: (_) => onFilter(status),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      );
}
