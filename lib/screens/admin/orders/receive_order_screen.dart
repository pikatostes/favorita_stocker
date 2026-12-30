import 'package:flutter/material.dart';

import '../../../app_design.dart';
import '../../../db.dart';
import '../../../orders.dart';
import '../../../widgets/app_ui.dart';

/// Checklist para recibir un pedido confirmado.
///
/// Las marcas se guardan al momento, así que se puede salir y continuar luego.
/// Al finalizar, lo que quede sin marcar pasa a un pedido nuevo por confirmar.
/// Se cierra devolviendo el mensaje que debe mostrar el listado.
class ReceiveOrderScreen extends StatefulWidget {
  final PurchaseOrder order;

  /// Guarda las marcas actuales. Se puede sustituir en pruebas.
  final Future<void> Function(Set<int> lineIds)? onMark;

  /// Finaliza la recepción y devuelve el id del pedido con lo que falta.
  final Future<int?> Function(Set<int> lineIds, bool addStock)? onFinalize;

  const ReceiveOrderScreen({
    super.key,
    required this.order,
    this.onMark,
    this.onFinalize,
  });

  @override
  State<ReceiveOrderScreen> createState() => _ReceiveOrderScreenState();
}

class _ReceiveOrderScreenState extends State<ReceiveOrderScreen> {
  late final Set<int> _received = {
    for (final line in widget.order.lines)
      if (line.received) line.id!,
  };
  bool _addStock = true;
  bool _working = false;

  /// Encadena los guardados: si dos se cruzasen, podría quedar el más antiguo.
  Future<void> _sync = Future.value();

  int get _total => widget.order.lines.length;
  int get _missing => _total - _received.length;

  void _mark(VoidCallback change) {
    setState(change);
    final ids = {..._received};
    _sync = _sync.then((_) async {
      try {
        await (widget.onMark?.call(ids) ??
            Db.i.setPurchaseOrderReceived(widget.order.id!, ids));
      } catch (error) {
        if (!mounted) return;
        showAppSnack(
          context,
          'No se pudo guardar la marca: ${describeDbError(error)}',
          tone: AppTone.danger,
        );
      }
    });
  }

  Future<void> _finalize() async {
    final missing = _missing;
    final ok = await showConfirmDialog(
      context,
      title: '¿Finalizar el pedido?',
      message: missing == 0
          ? 'Has recibido todos los productos. No se podrá modificar después.'
          : '${missing == 1 ? 'Falta 1 producto' : 'Faltan $missing productos'}'
              ' por recibir. Se creará un pedido nuevo, por confirmar, con lo '
              'que falta.',
      confirmLabel: 'Finalizar',
    );
    if (!ok || !mounted) return;
    setState(() => _working = true);
    try {
      await _sync;
      final ids = {..._received};
      final child = await (widget.onFinalize?.call(ids, _addStock) ??
          Db.i.finalizePurchaseOrder(
            widget.order.id!,
            ids,
            addStock: _addStock,
          ));
      if (!mounted) return;
      Navigator.pop(
        context,
        child == null
            ? 'Pedido recibido completo.'
            : 'Pedido finalizado. Lo que falta está en el pedido nº $child, '
                'por confirmar.',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      showAppSnack(context, describeDbError(error), tone: AppTone.danger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.order.lines;
    final all = _missing == 0;
    final mobile = context.isMobileLayout;
    return Scaffold(
      appBar:
          AppBar(title: Text('Recibir ${widget.order.title.toLowerCase()}')),
      body: AppContentFrame(
        maxWidth: AppBreakpoints.formMaxWidth,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              '${widget.order.supplierLabel} · ${widget.order.floorLabel}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: MutedText('${_received.length} de $_total recibidos'),
                ),
                TextButton(
                  onPressed: _working
                      ? null
                      : () => _mark(() {
                            if (all) {
                              _received.clear();
                            } else {
                              _received.addAll(lines.map((line) => line.id!));
                            }
                          }),
                  child: Text(all ? 'Desmarcar todo' : 'Marcar todo'),
                ),
              ],
            ),
            LinearProgressIndicator(
              value: _total == 0 ? 0 : _received.length / _total,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            const SizedBox(height: AppSpacing.md),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final line in lines)
                    CheckboxListTile(
                      value: _received.contains(line.id),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(line.productName),
                      subtitle: Text(
                        mobile || line.factor == 1
                            ? line.quantityLabel
                            : '${line.quantityLabel} · ${line.units} uds',
                      ),
                      onChanged: _working
                          ? null
                          : (value) => _mark(() {
                                if (value == true) {
                                  _received.add(line.id!);
                                } else {
                                  _received.remove(line.id);
                                }
                              }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _addStock,
              title: Text(
                widget.order.toOwnStock
                    ? 'Sumar lo recibido al stock de ${widget.order.floorLabel}'
                    : 'Sumar lo recibido al stock general',
              ),
              subtitle: mobile
                  ? null
                  : const Text(
                      'Desactívalo si ya has ajustado el inventario a mano.',
                    ),
              onChanged: _working
                  ? null
                  : (value) => setState(() => _addStock = value),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            heightFactor: 1,
            child: FilledButton.icon(
              style: mobile
                  ? FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(AppSizes.touchTarget),
                    )
                  : null,
              key: const ValueKey('finalize-order'),
              onPressed: _working ? null : _finalize,
              icon: const Icon(Icons.done_all, size: 18),
              label: Text(_working ? 'Finalizando…' : 'Marcar como finalizado'),
            ),
          ),
        ),
      ),
    );
  }
}
