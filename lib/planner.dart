import 'dart:math';
import 'models.dart';

class CrateLine {
  final Product product;
  final int qty;
  CrateLine(this.product, this.qty);
}

class Crate {
  final String name;
  final int capacity; // botellines que caben
  final int cost; // espacio que ocupa en el carro (en unidades enteras)
  final double size; // tamaño de la caja: limita qué botellines caben
  final bool dedicated; // caja completa de un solo producto
  final List<CrateLine> lines = [];
  Crate(
    this.name,
    this.capacity,
    this.cost, {
    required this.size,
    this.dedicated = false,
  });
  int get filled => lines.fold(0, (s, l) => s + l.qty);
}

/// Tipo de caja que se usa para montar las cajas mezcladas.
///
/// [products] son los productos que comparten exactamente la misma caja. El
/// orden de la lista importa: se procesan primero las cajas de mayor tamaño
/// para que los botellines pequeños puedan rellenar sus huecos.
class _CrateKind {
  final String name;
  final int units;
  final int cost;
  final double size;
  final double height;
  final double width;
  final List<Product> products;

  const _CrateKind({
    required this.name,
    required this.units,
    required this.cost,
    required this.size,
    required this.height,
    required this.width,
    required this.products,
  });
}

class Trip {
  final int capacity;
  final List<Crate> crates = [];
  int load = 0;
  Trip(this.capacity);
  int get percent => (load * 100 / capacity).round();
}

class Plan {
  final List<Trip> trips;
  final int bottles;
  Plan(this.trips, this.bottles);
  List<Crate> get crates => trips.expand((t) => t.crates).toList();
}

/// Monta las cajas y las reparte en viajes.
///
/// 0. Cajas completas de un solo producto: las que se piden expresamente
///    ([fullBoxes]) y, si [preferFull], las que salen de dividir cada
///    producto entre las unidades por caja. Van aparte, sin mezclar.
/// 1. El resto de botellines se mezcla: primero se llenan los huecos de las
///    cajas ya abiertas y, si no caben, se abre una caja nueva. Un botellín
///    cabe en cualquier caja de su mismo tamaño o mayor.
/// 2. Cada tipo de caja ocupa 1/N del carro (N = cajas de ese tipo por viaje)
///    y se reparten en viajes sumando fracciones hasta 1 (first-fit decreasing).
class Planner {
  static int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);
  static int _lcm(int a, int b) => a ~/ _gcd(a, b) * b;

  static Plan build(
    List<Product> products,
    Map<int, int> qty, {
    Map<int, int> fullBoxes = const {},
    bool preferFull = false,
  }) {
    final groups = <String, List<Product>>{};
    final loose = <int, int>{}; // botellines a mezclar
    final boxes = <int, int>{}; // cajas completas
    var bottles = 0;

    for (final p in products) {
      // Las botellas de alcohol no entran en el montaje de cajas ni en viajes.
      if (p.isBottle) continue;
      var l = qty[p.id] ?? 0;
      var b = fullBoxes[p.id] ?? 0;
      if (preferFull && p.unitsPerBox > 0) {
        b += l ~/ p.unitsPerBox;
        l = l % p.unitsPerBox;
      }
      if (l <= 0 && b <= 0) continue;
      loose[p.id!] = l;
      boxes[p.id!] = b;
      bottles += l + b * p.unitsPerBox;
      groups
          .putIfAbsent(
              '${p.size}|${p.height}|${p.width}|${p.format}|${p.unitsPerBox}',
              () => [])
          .add(p);
    }
    if (groups.isEmpty) return Plan([], 0);

    final perTrip = <String, int>{
      for (final e in groups.entries)
        e.key: e.value.map((p) => max(1, p.tripCapacity)).reduce(min),
    };
    var carro = 1; // capacidad del carro en unidades enteras
    for (final c in perTrip.values) {
      carro = _lcm(carro, c);
    }

    // Tipos de caja, de mayor a menor, para que los botellines pequeños puedan
    // rellenar los huecos de las cajas grandes ya abiertas.
    final kinds = <_CrateKind>[];
    for (final e in groups.entries) {
      final g = e.value;
      final first = g.first;
      kinds.add(_CrateKind(
        name: first.crateName.isEmpty ? 'Caja' : first.crateName,
        units: first.unitsPerBox,
        cost: carro ~/ perTrip[e.key]!,
        size: first.size,
        height: first.height,
        width: first.width,
        products: g,
      ));
    }
    kinds.sort((a, b) {
      final bySize = b.size.compareTo(a.size);
      if (bySize != 0) return bySize;
      final byHeight = b.height.compareTo(a.height);
      if (byHeight != 0) return byHeight;
      final byWidth = b.width.compareTo(a.width);
      if (byWidth != 0) return byWidth;
      final byUnits = b.units.compareTo(a.units);
      return byUnits != 0 ? byUnits : a.name.compareTo(b.name);
    });

    final crates = <Crate>[];

    // 0) Cajas completas de un solo producto: no se mezclan.
    for (final kind in kinds) {
      for (final p in kind.products) {
        for (var i = 0; i < boxes[p.id]!; i++) {
          final c = Crate(
            kind.name,
            kind.units,
            kind.cost,
            size: kind.size,
            dedicated: true,
          );
          c.lines.add(CrateLine(p, kind.units));
          crates.add(c);
        }
      }
    }

    // 1) Cajas mezcladas. Cada producto estrena caja de su tipo y, antes de
    // abrir otra, se rellenan los huecos de las cajas abiertas de su mismo
    // tamaño o mayor.
    final open = <Crate>[];
    for (final kind in kinds) {
      final mixed = kind.products.where((p) => loose[p.id]! > 0).toList()
        ..sort((a, b) {
          final byQty = loose[b.id]!.compareTo(loose[a.id]!);
          return byQty != 0 ? byQty : a.name.compareTo(b.name);
        });

      for (final p in mixed) {
        var left = loose[p.id]!;

        for (final c in open) {
          if (left <= 0) break;
          final free = c.capacity - c.filled;
          if (free <= 0 || p.size > c.size) continue;
          final take = min<int>(left, free);
          c.lines.add(CrateLine(p, take));
          left -= take;
        }

        while (left > 0) {
          final c = Crate(kind.name, kind.units, kind.cost, size: kind.size);
          final take = min<int>(left, kind.units);
          c.lines.add(CrateLine(p, take));
          left -= take;
          crates.add(c);
          if (c.filled < c.capacity) open.add(c);
        }
      }
    }

    // 2) Repartir en viajes (first-fit decreasing)
    crates.sort((a, b) {
      final c = b.cost.compareTo(a.cost);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    final trips = <Trip>[];
    for (final c in crates) {
      Trip? t;
      for (final x in trips) {
        if (x.load + c.cost <= carro) {
          t = x;
          break;
        }
      }
      if (t == null) {
        t = Trip(carro);
        trips.add(t);
      }
      t.crates.add(c);
      t.load += c.cost;
    }
    return Plan(trips, bottles);
  }
}
