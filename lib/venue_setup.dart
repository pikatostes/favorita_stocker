import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Nombre de la app, para cuando no hay un establecimiento activo.
const String appName = 'Stock Bar';

/// Personas mínimas por tramo en una planta.
///
/// [open] es el mínimo del primer tramo (desde la apertura hasta el cambio de
/// turno) y [peak] el del segundo (hasta el cierre). Un turno completo cuenta
/// para los dos.
class FloorMinimums {
  final int open;
  final int peak;

  const FloorMinimums({this.open = 1, this.peak = 1});

  FloorMinimums copyWith({int? open, int? peak}) =>
      FloorMinimums(open: open ?? this.open, peak: peak ?? this.peak);

  @override
  bool operator ==(Object other) =>
      other is FloorMinimums && other.open == open && other.peak == peak;

  @override
  int get hashCode => Object.hash(open, peak);

  @override
  String toString() => 'FloorMinimums(open: $open, peak: $peak)';
}

/// Planta o zona del local. Cada establecimiento tiene las suyas
/// ([VenueSetup.floors]); cada usuario tiene una habitual y los turnos, listas,
/// incidencias y pedidos se agrupan por ella.
///
/// Dos plantas son la misma si coincide su clave [db], aunque una lleve un
/// nombre anterior.
class Floor {
  /// Clave en la base de datos. Vacía en una planta que aún no se ha guardado.
  final String db;
  final String label;

  /// Etiqueta corta para los controles compactos de la lista.
  final String short;

  /// Nombre del icono (`floorIcons` en `widgets/shift_ui.dart`).
  final String icon;

  /// `false` si se ha retirado: conserva su historial, pero no se ofrece.
  final bool active;

  /// Lleva su propio stock (`Product.unitInTerraceStock`) en vez del general.
  final bool ownStock;

  /// Días en que entra directamente en el segundo tramo (1 = lunes).
  final Set<int> lateWeekdays;

  /// Personas mínimas al generar el horario.
  final FloorMinimums minimums;

  const Floor(
    this.db,
    this.label,
    this.short, {
    this.icon = 'storefront',
    this.active = true,
    this.ownStock = false,
    this.lateWeekdays = const {},
    this.minimums = const FloorMinimums(),
  });

  // Plantas de La Favorita: los valores de una configuración sin cargar.
  static const plantaBaja = Floor('planta_baja', 'Planta baja', 'P.B.');
  static const karaoke = Floor('karaoke', 'Karaoke', 'Kar.', icon: 'mic');
  static const terraza = Floor(
    'terraza',
    'Terraza',
    'Terr.',
    icon: 'deck',
    ownStock: true,
    lateWeekdays: {DateTime.friday},
    minimums: FloorMinimums(open: 2, peak: 2),
  );

  /// Plantas en uso del establecimiento activo, en orden. Nunca está vacía.
  static List<Floor> get values => venueSetup.value.openFloors;

  /// Planta principal: la primera. Mantenimiento siempre trabaja en ella.
  static Floor get main => values.first;

  /// La planta que lleva su propio stock, si hay alguna.
  static Floor? get withOwnStock {
    for (final floor in values) {
      if (floor.ownStock) return floor;
    }
    return null;
  }

  /// Las plantas en uso más las retiradas que aparezcan en [used], para que
  /// los datos antiguos sigan a la vista.
  static List<Floor> including(Iterable<Floor?> used) {
    final extra = {
      for (final floor in used)
        if (floor != null && !values.contains(floor)) floor,
    }.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return [...values, ...extra];
  }

  /// Planta con esa clave en el establecimiento activo. Sin clave, la
  /// principal; una clave desconocida se conserva como planta retirada.
  static Floor fromDb(String? value) => venueSetup.value.floor(value);

  factory Floor.fromJson(Map<String, Object?> json) => Floor(
        json['key'] as String,
        json['name'] as String,
        json['short_name'] as String,
        icon: json['icon'] as String,
        active: json['active'] == true,
        ownStock: json['own_stock'] == true,
        lateWeekdays: _days(json['late_weekdays']),
        minimums: FloorMinimums(
          open: json['min_open'] as int,
          peak: json['min_peak'] as int,
        ),
      );

  Map<String, Object?> toJson() => {
        'key': db,
        'name': label,
        'short_name': short,
        'icon': icon,
        'active': active,
        'own_stock': ownStock,
        'late_weekdays': lateWeekdays.toList()..sort(),
        'min_open': minimums.open,
        'min_peak': minimums.peak,
      };

  Floor copyWith({bool? ownStock}) => Floor(
        db,
        label,
        short,
        icon: icon,
        active: active,
        ownStock: ownStock ?? this.ownStock,
        lateWeekdays: lateWeekdays,
        minimums: minimums,
      );

  /// Posición en el local, para ordenar.
  int get index {
    final floors = venueSetup.value.floors;
    final position = floors.indexOf(this);
    return position < 0 ? floors.length : position;
  }

  @override
  bool operator ==(Object other) => other is Floor && other.db == db;

  @override
  int get hashCode => db.hashCode;

  @override
  String toString() => 'Floor($db)';
}

/// Normas de trabajo de un establecimiento. Los valores por defecto son los de
/// un local nuevo (los mismos que en la base de datos).
class VenueRules {
  /// Un turno de más de [breakShortAfter] minutos lleva [breakShort] de
  /// descanso; de más de [breakLongAfter], [breakLong].
  final int breakShortAfter;
  final int breakShort;
  final int breakLongAfter;
  final int breakLong;

  /// `false`: solo descansa quien entra antes del cambio de turno.
  final bool breakAllShifts;

  /// El horario puede generar turnos de apertura a cierre si falta gente.
  final bool allowFullShifts;

  /// Margen que se añade a la previsión, en %.
  final int forecastMargin;

  /// Cajas por debajo de las que se avisa de stock bajo; 0 = solo al agotarse.
  /// Lo aplica el servidor (`notify_stock_levels`).
  final int lowStockBoxes;

  /// Nombre visible de los puestos por clave (`JobPosition.db`). Los que falten
  /// usan el de la app.
  final Map<String, String> positionNames;

  const VenueRules({
    this.breakShortAfter = 6 * 60,
    this.breakShort = 25,
    this.breakLongAfter = 8 * 60,
    this.breakLong = 40,
    this.breakAllShifts = false,
    this.allowFullShifts = true,
    this.forecastMargin = 10,
    this.lowStockBoxes = 1,
    this.positionNames = const {},
  });

  factory VenueRules.fromJson(Map<String, Object?> json) => VenueRules(
        breakShortAfter: json['break_short_after'] as int,
        breakShort: json['break_short'] as int,
        breakLongAfter: json['break_long_after'] as int,
        breakLong: json['break_long'] as int,
        breakAllShifts: json['break_all_shifts'] == true,
        allowFullShifts: json['allow_full_shifts'] == true,
        forecastMargin: json['forecast_margin'] as int,
        lowStockBoxes: json['low_stock_boxes'] as int,
        positionNames: Map<String, String>.from(json['position_names'] as Map),
      );

  Map<String, Object?> toJson() => {
        'break_short_after': breakShortAfter,
        'break_short': breakShort,
        'break_long_after': breakLongAfter,
        'break_long': breakLong,
        'break_all_shifts': breakAllShifts,
        'allow_full_shifts': allowFullShifts,
        'forecast_margin': forecastMargin,
        'low_stock_boxes': lowStockBoxes,
        'position_names': {
          for (final key in positionNames.keys.toList()..sort())
            key: positionNames[key],
        },
      };

  VenueRules copyWith({
    int? breakShortAfter,
    int? breakShort,
    int? breakLongAfter,
    int? breakLong,
    bool? breakAllShifts,
    bool? allowFullShifts,
    int? forecastMargin,
    int? lowStockBoxes,
    Map<String, String>? positionNames,
  }) =>
      VenueRules(
        breakShortAfter: breakShortAfter ?? this.breakShortAfter,
        breakShort: breakShort ?? this.breakShort,
        breakLongAfter: breakLongAfter ?? this.breakLongAfter,
        breakLong: breakLong ?? this.breakLong,
        breakAllShifts: breakAllShifts ?? this.breakAllShifts,
        allowFullShifts: allowFullShifts ?? this.allowFullShifts,
        forecastMargin: forecastMargin ?? this.forecastMargin,
        lowStockBoxes: lowStockBoxes ?? this.lowStockBoxes,
        positionNames: positionNames ?? this.positionNames,
      );

  /// Descanso de un turno de [duration] minutos.
  int breakFor(int duration) {
    if (duration > breakLongAfter) return breakLong;
    if (duration > breakShortAfter) return breakShort;
    return 0;
  }
}

/// Configuración de un establecimiento: plantas, horario, logotipo y normas.
///
/// Llega con la cuenta (`own_profile_view.setup`). Las horas son minutos desde
/// medianoche.
class VenueSetup {
  final String? name;

  /// Ruta en el bucket `logos`, o `asset:<ruta>` si viene dentro de la app.
  final String? logoPath;

  /// Días habituales de apertura (1 = lunes .. 7 = domingo).
  final Set<int> openWeekdays;
  final int openMin;

  /// Cambio de turno: empieza el segundo tramo.
  final int changeMin;
  final int closeMin;

  /// Cambio de jornada: lo que pasa antes de esta hora pertenece al servicio
  /// del día anterior.
  final int dayStartMin;

  /// Todas las plantas, primero las que están en uso.
  final List<Floor> floors;

  final VenueRules rules;

  VenueSetup({
    this.name,
    this.logoPath,
    this.openWeekdays = const {DateTime.friday, DateTime.saturday},
    this.openMin = 16 * 60,
    this.changeMin = 21 * 60,
    this.closeMin = 4 * 60,
    this.dayStartMin = 16 * 60,
    this.floors = const [Floor.plantaBaja, Floor.karaoke, Floor.terraza],
    this.rules = const VenueRules(),
  });

  factory VenueSetup.fromJson(Map<String, Object?> json, {String? name}) =>
      VenueSetup(
        name: name,
        logoPath: json['logo_path'] as String?,
        openWeekdays: _days(json['open_weekdays']),
        openMin: json['open_min'] as int,
        changeMin: json['change_min'] as int,
        closeMin: json['close_min'] as int,
        dayStartMin: json['day_start_min'] as int,
        floors: [
          for (final floor in json['floors'] as List)
            Floor.fromJson(Map<String, Object?>.from(floor as Map)),
        ],
        // Falta mientras no se aplique la migración 0033.
        rules: json['rules'] is Map
            ? VenueRules.fromJson(
                Map<String, Object?>.from(json['rules'] as Map),
              )
            : const VenueRules(),
      );

  /// Lo que guarda `save_establishment_config`. Solo las plantas en uso, en
  /// orden.
  Map<String, Object?> toJson() => {
        'name': name,
        'open_weekdays': openWeekdays.toList()..sort(),
        'open_min': openMin,
        'change_min': changeMin,
        'close_min': closeMin,
        'day_start_min': dayStartMin,
        'floors': [for (final floor in openFloors) floor.toJson()],
        'rules': rules.toJson(),
      };

  late final List<Floor> openFloors = List.unmodifiable(
    floors.where((floor) => floor.active),
  );

  Floor floor(String? key) {
    if (key == null) return openFloors.first;
    return floors.firstWhere(
      (floor) => floor.db == key,
      orElse: () => Floor(key, key, key, active: false),
    );
  }

  /// Motivo por el que el horario no es válido, o `null`. Repite las reglas de
  /// `establishment_hours_check` para avisar antes de guardar.
  String? get hoursError {
    if (openWeekdays.isEmpty) return 'Elige al menos un día de apertura.';
    final order = shiftOrderError(openMin, changeMin, closeMin);
    if (order != null) return order;
    if (dayStartMin > openMin) {
      return 'El cambio de jornada no puede ser después de abrir.';
    }
    if (closeMin <= openMin && closeMin > dayStartMin) {
      return 'El cambio de jornada no puede ser antes de cerrar.';
    }
    return null;
  }

  late final String _signature = jsonEncode([
    logoPath,
    toJson(),
    for (final floor in floors) floor.toJson(),
  ]);

  @override
  bool operator ==(Object other) =>
      other is VenueSetup && other._signature == _signature;

  @override
  int get hashCode => _signature.hashCode;
}

/// Configuración del establecimiento activo. La actualiza `AuthController`; sin
/// sesión vale la de por defecto.
final ValueNotifier<VenueSetup> venueSetup = ValueNotifier(VenueSetup());

/// Comprueba que apertura, cambio y cierre van en ese orden, aunque crucen
/// medianoche. Devuelve el problema o `null`.
String? shiftOrderError(int open, int change, int close) {
  int sinceOpen(int minute) => (minute - open + 24 * 60) % (24 * 60);
  if (change == open) {
    return 'La apertura y el cambio de turno no pueden coincidir.';
  }
  if (close == change) {
    return 'El cierre no puede coincidir con el cambio de turno.';
  }
  if (close == open) return 'La apertura y el cierre no pueden coincidir.';
  if (sinceOpen(change) > sinceOpen(close)) {
    return 'La apertura debe empezar antes del cambio de turno, y este antes '
        'del cierre.';
  }
  return null;
}

Set<int> _days(Object? value) => {
      if (value is List)
        for (final day in value) day as int,
    };
