import '../shifts.dart';

/// Una lista de consumo guardada.
///
/// Un mismo día de servicio y planta puede tener varias listas: la primera de
/// la noche y las reposiciones puntuales que se añadan después. Cada una tiene
/// su propio consumo, su número y su estado de finalizada.
class NightList {
  final int id;
  final String date; // yyyy-MM-dd
  final Floor floor;
  final int listNo;

  /// Hora local de creación. `null` si la BD no la devuelve.
  final DateTime? createdAt;
  final bool finalized;

  /// Número de productos distintos con cantidad positiva.
  final int products;

  /// Total de botellines de la lista.
  final int units;

  const NightList({
    required this.id,
    required this.date,
    required this.floor,
    required this.listNo,
    this.createdAt,
    this.finalized = false,
    this.products = 0,
    this.units = 0,
  });

  String get title => 'Lista $listNo';
}
