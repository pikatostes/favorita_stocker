import 'package:flutter/material.dart';

import '../../../app_design.dart';

/// Acciones del administrador sobre el día seleccionado.
///
/// Se muestran igual en un día con turnos y en uno vacío, siempre en el mismo
/// orden: añadir a mano, publicar los borradores y generar automáticamente.
class DayActions extends StatelessWidget {
  final VoidCallback? onAdd;

  /// Si es `null` no se muestra «Publicar día» (por ejemplo, sin turnos).
  final VoidCallback? onPublish;
  final VoidCallback? onGenerate;

  /// Borradores del día. Sin borradores no hay nada que publicar.
  final int drafts;

  /// El día ya tiene turnos, así que generar los sustituye.
  final bool hasShifts;

  const DayActions({
    super.key,
    this.onAdd,
    this.onPublish,
    this.onGenerate,
    this.drafts = 0,
    this.hasShifts = false,
  });

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          if (onAdd != null)
            FilledButton.icon(
              key: const ValueKey('add-shift'),
              onPressed: onAdd,
              icon: const Icon(Icons.person_add_alt_1, size: 18),
              label: const Text('Añadir turno'),
            ),
          if (onPublish != null)
            OutlinedButton.icon(
              key: const ValueKey('publish-day'),
              onPressed: drafts == 0 ? null : onPublish,
              icon: const Icon(Icons.publish, size: 18),
              label: Text(
                drafts == 0 ? 'Publicar día' : 'Publicar día ($drafts)',
              ),
            ),
          if (onGenerate != null)
            TextButton.icon(
              key: const ValueKey('generate-day'),
              onPressed: onGenerate,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: Text(hasShifts ? 'Regenerar día' : 'Generar día'),
            ),
        ],
      );
}
