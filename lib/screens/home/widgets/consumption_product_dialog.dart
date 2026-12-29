import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../models.dart';
import '../../../widgets/app_ui.dart';
import 'consumption_chart.dart';

/// Selector de los productos que se comparan. Devuelve los ids elegidos o
/// `null` si se cancela.
Future<List<int>?> showConsumptionProductDialog(
  BuildContext context, {
  required List<Product> products,
  required List<int> selected,
}) =>
    showDialog<List<int>>(
      context: context,
      builder: (_) => _ProductDialog(products: products, selected: selected),
    );

class _ProductDialog extends StatefulWidget {
  final List<Product> products;
  final List<int> selected;

  const _ProductDialog({required this.products, required this.selected});

  @override
  State<_ProductDialog> createState() => _ProductDialogState();
}

class _ProductDialogState extends State<_ProductDialog> {
  late final List<int> _selected = [...widget.selected];
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final visible = [
      for (final product in widget.products)
        if ('${product.name} ${product.groupName ?? ''} ${product.category}'
            .toLowerCase()
            .contains(query))
          product,
    ];
    final full = _selected.length >= kMaxConsumptionSeries;

    return AlertDialog(
      title: const Text('Productos a comparar'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'Buscar producto',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: AppSpacing.sm),
            MutedText(
              '${_selected.length} de $kMaxConsumptionSeries seleccionados',
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: visible.isEmpty
                  ? const Center(child: MutedText('No hay resultados.'))
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final product = visible[index];
                        final checked = _selected.contains(product.id);
                        return CheckboxListTile(
                          key: ValueKey('consumo-producto-${product.id}'),
                          contentPadding: EdgeInsets.zero,
                          value: checked,
                          title: Text(product.name),
                          subtitle: Text(
                            {
                              product.category,
                              if (product.groupName != null) product.groupName!,
                            }.join(' · '),
                          ),
                          onChanged: full && !checked
                              ? null
                              : (value) => setState(() {
                                    if (value == true) {
                                      _selected.add(product.id!);
                                    } else {
                                      _selected.remove(product.id);
                                    }
                                  }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selected),
          child: const Text('Aplicar'),
        ),
      ],
    );
  }
}
