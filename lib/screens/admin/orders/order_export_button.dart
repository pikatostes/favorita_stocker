import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../export/file_export.dart';
import '../../../export/order_export.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';

/// Botón «Exportar» con la elección de formato (PDF o PNG).
class OrderExportButton extends StatelessWidget {
  /// Pedido que se exporta, leído al elegir el formato. Con `null` el botón se
  /// desactiva.
  final PurchaseOrder Function()? order;

  const OrderExportButton({super.key, required this.order});

  Future<void> _export(BuildContext context, OrderExportFormat format) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final current = order!();
      final bytes = await buildOrderFile(current, format);
      await exportFile(
        bytes,
        name: orderFileName(current, format),
        mimeType: format.mimeType,
        origin: origin,
      );
    } catch (error) {
      if (!context.mounted) return;
      showAppSnack(
        context,
        'No se pudo exportar el pedido: ${describeDbError(error)}',
        tone: AppTone.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          for (final format in OrderExportFormat.values)
            MenuItemButton(
              leadingIcon: Icon(
                switch (format) {
                  OrderExportFormat.pdf => Icons.picture_as_pdf_outlined,
                  OrderExportFormat.png => Icons.image_outlined,
                },
              ),
              onPressed: () => _export(context, format),
              child: Text('Exportar a ${format.label}'),
            ),
        ],
        builder: (_, menu, __) => OutlinedButton.icon(
          onPressed: order == null
              ? null
              : () => menu.isOpen ? menu.close() : menu.open(),
          icon: const Icon(Icons.ios_share, size: 18),
          label: const Text('Exportar'),
        ),
      );
}
