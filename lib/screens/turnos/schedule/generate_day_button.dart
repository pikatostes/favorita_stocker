import 'package:flutter/material.dart';

/// Botón para generar el horario de un día concreto.
///
/// Se muestra dentro del panel del día seleccionado, tanto en la tarjeta con
/// turnos como en el estado vacío, para que la acción quede siempre ligada a la
/// fecha que se está viendo.
class GenerateDayButton extends StatelessWidget {
  final VoidCallback onPressed;

  const GenerateDayButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
        key: const ValueKey('generate-day'),
        onPressed: onPressed,
        icon: const Icon(Icons.event_repeat, size: 18),
        label: const Text('Generar día'),
      );
}
