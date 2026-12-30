import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../export/file_export.dart';
import '../../../auth_controller.dart';
import '../../../export/order_export.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';

/// Icono de cada formato en los menús.
IconData orderExportIcon(OrderExportFormat format) => switch (format) {
      OrderExportFormat.pdf => Icons.picture_as_pdf_outlined,
      OrderExportFormat.png => Icons.image_outlined,
    };

/// Genera y entrega el archivo de [order]; si falla, avisa en pantalla.
Future<void> exportOrder(
  BuildContext context,
  PurchaseOrder order,
  OrderExportFormat format,
) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  try {
    await exportFile(
      await buildOrderFile(
        order,
        format,
        establishment: AuthController.i.user?.establishmentName ?? '',
      ),
      name: orderFileName(order, format),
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

/// Botón «Exportar» con la elección de formato (PDF o PNG).
class OrderExportButton extends StatelessWidget {
  /// Pedido que se exporta, leído al elegir el formato. Con `null` el botón se
  /// desactiva.
  final PurchaseOrder Function()? order;

  const OrderExportButton({super.key, required this.order});

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          for (final format in OrderExportFormat.values)
            MenuItemButton(
              leadingIcon: Icon(orderExportIcon(format)),
              onPressed: () => exportOrder(context, order!(), format),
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
