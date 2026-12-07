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

  /// Productos marcados como montados por el manteni.
  final Set<int> mounted;

  /// Productos de la lista que entran en el montaje de cajas (los botellines
  /// de alcohol se montan aparte y no cuentan para este progreso).
  final Set<int> mountable;

  const NightList({
    required this.id,
    required this.date,
    required this.floor,
    required this.listNo,
    this.createdAt,
    this.finalized = false,
    this.products = 0,
    this.units = 0,
    this.mounted = const {},
    this.mountable = const {},
  });

  String get title => 'Lista $listNo';

  /// Productos del montaje ya marcados que siguen perteneciendo a la lista.
  int get mountedCount => mounted.intersection(mountable).length;

  /// Productos del montaje que hay que preparar.
  int get mountTotal => mountable.length;

  bool get mountComplete => mountTotal > 0 && mountedCount >= mountTotal;

  /// Progreso entre 0 y 1. Una lista sin productos de montaje queda a 0.
  double get mountProgress => mountTotal == 0 ? 0 : mountedCount / mountTotal;
}
