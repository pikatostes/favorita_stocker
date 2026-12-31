import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth.dart';
import 'data/night_list.dart';
import 'data/read_cache.dart';
import 'establishments.dart';
import 'incidents.dart';
import 'models.dart';
import 'notifications.dart';
import 'orders.dart';
import 'schedule.dart';
import 'shifts.dart';
import 'venue_setup.dart';
import 'tasks.dart';

/// Convierte un error de la capa de datos en un texto para la UI.
///
/// [Db] ya envuelve los errores de PostgREST en [StateError] con un mensaje en
/// español; [ArgumentError] conserva el mensaje de validación.
String describeDbError(Object error) {
  if (error is StateError) return error.message.toString();
  if (error is ArgumentError) {
    return error.message?.toString() ?? 'Los datos no son válidos.';
  }
  return error.toString();
}

/// Acceso a Supabase.
///
/// Mantiene la misma API pública que la antigua capa SQLite (`Db.i`), de modo
/// que las pantallas siguen usando `FutureBuilder` sin cambios. Las escrituras
/// transaccionales se delegan a funciones RPC y la lectura usa vistas que
/// reproducen las columnas planas de los modelos.
///
/// Las lecturas se guardan en una caché en memoria (`data/read_cache.dart`)
/// con invalidación por tabla: repetir una consulta ya hecha no vuelve a
/// llamar a Supabase. Cada pantalla se suscribe solo a las tablas que usa con
/// [watchTables], que devuelve la función para cancelar la suscripción.
class Db {
  Db._();
  static final Db i = Db._();

  /// Se incrementa con cada escritura local o evento de Realtime. Las pantallas
  /// se suscriben solo a las tablas que usan mediante [watchTables].
  final ValueNotifier<int> version = ValueNotifier(0);

  /// Tablas afectadas por el último cambio. Una lista vacía significa «no se
  /// sabe qué cambió», y en ese caso se invalida toda la caché.
  Set<String> _lastChangedTables = const {};

  /// Caché de lecturas en memoria.
  ///
  /// Evita repetir la misma consulta al volver a una pantalla o pestaña. Cada
  /// entrada declara las tablas de las que depende y se descarta en cuanto una
  /// de ellas cambia.
  final ReadCache _readCache = ReadCache();

  /// Tablas del catálogo: cualquier cambio en ellas puede alterar un producto.
  static const Set<String> productTables = {
    'product',
    'category',
    'subcategory',
    'product_group',
    'box_type',
  };

  /// Tablas que alimentan las fichas de usuario.
  static const Set<String> userTables = {
    'profiles',
    'establishment_member',
    'floor',
    'job_position',
  };

  /// Tablas del histórico de consumo.
  static const Set<String> nightTables = {'night', 'consumption'};

  /// Tablas de los pedidos a proveedores.
  static const Set<String> orderTables = {
    'purchase_order',
    'purchase_order_line',
  };

  void _changed([Iterable<String>? tables]) {
    final changed =
        tables == null ? const <String>{} : Set<String>.unmodifiable(tables);
    _lastChangedTables = changed;
    _readCache.invalidate(changed);
    version.value++;
  }

  /// Escucha los cambios de [tables] y devuelve la función para dejar de
  /// escuchar. Una escritura sin tabla conocida notifica a todos los oyentes.
  VoidCallback watchTables(Iterable<String> tables, VoidCallback listener) {
    final wanted = Set<String>.unmodifiable(tables);
    void onChange() {
      final changed = _lastChangedTables;
      if (changed.isEmpty || changed.any(wanted.contains)) listener();
    }

    version.addListener(onChange);
    return () => version.removeListener(onChange);
  }

  /// Descarta todas las lecturas en memoria (por ejemplo, al cambiar de
  /// sesión, porque RLS puede devolver datos distintos).
  void clearCache() => _readCache.clear();

  /// Descarta todo y avisa a todas las pantallas abiertas para que recarguen.
  void reloadAll() => _changed();

  /// Invalida las lecturas de [tables] (o todas si se omite) para forzar una
  /// recarga manual, como el gesto de tirar para refrescar.
  void invalidateCache([Iterable<String>? tables]) =>
      _readCache.invalidate(tables ?? const []);

  /// Devuelve el resultado cacheado de [load] o lo ejecuta y lo guarda.
  Future<T> _cached<T>({
    required String key,
    required Iterable<String> tables,
    required Future<T> Function() load,
  }) =>
      _readCache.read(key: key, tables: tables, load: load);

  SupabaseClient get _client => Supabase.instance.client;
  RealtimeChannel? _channel;

  static const List<String> _watchedTables = [
    'category',
    'box_type',
    'product_group',
    'subcategory',
    'product',
    'night',
    'consumption',
    'special_day',
    'floor',
    'job_position',
    'profiles',
    'establishment_member',
    'shift',
    'incident',
    'tasks',
    'task_assignment',
    'supplier',
    'measure_unit',
    'purchase_order',
    'purchase_order_line',
  ];

  /// Se suscribe a los cambios de las tablas que alimentan la UI.
  Future<void> connectRealtime() async {
    if (_channel != null) return;
    // Al empezar una sesión nueva no debe reutilizarse lo que se leyó con otra.
    clearCache();
    final channel = _client.channel('db-changes');
    for (final table in _watchedTables) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => _changed({table}),
      );
    }
    // Los avisos se crean en el servidor (trigger) y llegan por `notification`,
    // que Realtime filtra por RLS: cada usuario solo recibe los suyos. Si la
    // migración 0026 todavía no está aplicada, se mantiene el modo de respaldo
    // que detecta turnos y listas directamente en `shift` y `night`.
    if (NotificationsController.i.persistenceAvailable) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notification',
        callback: NotificationsController.i.handleNotificationChange,
      );
    } else {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'shift',
        callback: NotificationsController.i.handleShiftChange,
      );
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'night',
        callback: NotificationsController.i.handleNightChange,
      );
    }
    _channel = channel;
    channel.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        debugPrint('Realtime: canal suscrito.');
      } else if (error != null) {
        debugPrint('Realtime: no se pudo suscribir ($status): $error');
      } else {
        debugPrint('Realtime: estado $status.');
      }
    });
  }

  Future<void> disconnectRealtime() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await channel.unsubscribe();
  }

  /// Emite `true` cuando Supabase cierra la sesión (token caducado, cuenta
  /// bloqueada, cierre desde otro dispositivo…).
  Stream<bool> get signedOut => _client.auth.onAuthStateChange
      .map((state) => state.event == AuthChangeEvent.signedOut);

  // ---------------------------------------------------------------------------
  // Utilidades
  // ---------------------------------------------------------------------------

  static String _nowIso() => DateTime.now().toUtc().toIso8601String();
  static String _normalizeEmail(String email) => email.trim().toLowerCase();

  static String _friendly(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'No tienes permisos para esta acción.';
      }
      if (error.code == '23505') {
        return 'Ya existe un registro con esos datos.';
      }
      if (error.code == '23503') {
        return 'El registro está en uso y no se puede borrar.';
      }
      if (error.code == 'PGRST116') {
        return 'No se encontró el registro.';
      }
      return error.message;
    }
    if (error is AuthException) return error.message;
    if (error is StorageException) {
      final message = error.message.toLowerCase();
      if (message.contains('maximum') && message.contains('size')) {
        return 'La imagen es demasiado grande.';
      }
      if (message.contains('mime')) {
        return 'El formato de la imagen no es válido.';
      }
      return error.message;
    }
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['error'] != null) {
        return details['error'].toString();
      }
      return error.toString();
    }
    return error.toString();
  }

  Future<Map<String, dynamic>> _invokeAdmin(Map<String, dynamic> body) async {
    try {
      final response =
          await _client.functions.invoke('admin-users', body: body);
      final data = response.data;
      if (response.status >= 400) {
        final message = data is Map && data['error'] != null
            ? data['error'].toString()
            : 'No se pudo gestionar el usuario.';
        throw StateError(message);
      }
      return data is Map ? Map<String, dynamic>.from(data) : {};
    } on FunctionException catch (error) {
      throw StateError(_friendly(error));
    }
  }

  // ---------------------------------------------------------------------------
  // Productos
  // ---------------------------------------------------------------------------

  /// Productos vivos (o todos, con [includeDeleted]) con su grupo y caja.
  Future<List<Product>> products({bool includeDeleted = false}) => _cached(
        key: 'products:deleted=$includeDeleted',
        tables: productTables,
        load: () async {
          var query = _client.from('product_view').select();
          if (!includeDeleted) {
            query = query.isFilter('deleted_at', null);
          }
          final rows = await query.order('category').order('name');
          return [
            for (final row in rows)
              Product.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  /// Categorías existentes.
  Future<List<String>> categories() => _cached(
        key: 'categories',
        tables: const {'category'},
        load: () async {
          final rows =
              await _client.from('category').select('name').order('name');
          return [for (final row in rows) row['name'] as String];
        },
      );

  /// Tipos de caja existentes (tabla `box_type`).
  Future<List<CrateType>> boxTypes() => _cached(
        key: 'boxTypes',
        tables: const {'box_type'},
        load: () async {
          final rows = await _client.from('box_type').select().order('type');
          return [
            for (final row in rows)
              CrateType(
                row['type'] as String,
                row['units_per_box'] as int,
                (row['size'] as num).toDouble(),
                (row['height'] as num).toDouble(),
                row['format'] as int,
                row['trip_capacity'] as int,
                width: (row['width'] as num).toDouble(),
                id: row['id'] as int,
                isBottle: (row['is_bottle'] as bool?) ?? false,
              ),
          ];
        },
      );

  /// Crea ([CrateType.id] nulo) o actualiza un tipo de caja. Cambia para todos
  /// los productos que lo usan.
  Future<int> saveBoxType(CrateType box) => _saveRow('box_type', box.id, {
        'type': box.name.trim(),
        'units_per_box': box.units,
        'size': box.size,
        'height': box.height,
        'width': box.width,
        'format': box.format,
        'trip_capacity': box.trip,
      });

  /// Borra un tipo de caja. Falla si algún producto lo usa.
  Future<void> deleteBoxType(int id) => _deleteRow('box_type', id);

  /// Grupos de variantes (categoría y nombre) existentes en la BD.
  Future<List<({String category, String name})>> productGroups() => _cached(
        key: 'productGroups',
        tables: const {'product_group', 'category', 'subcategory', 'product'},
        load: () async {
          final rows = await _client
              .from('product_group_view')
              .select('category, name')
              .order('category')
              .order('name');
          return [
            for (final row in rows)
              (
                category: row['category'] as String,
                name: row['name'] as String,
              ),
          ];
        },
      );

  /// Subcategorías con su categoría y grupo.
  Future<List<({String category, String group, String name})>>
      subcategories() => _cached(
            key: 'subcategories',
            tables: const {
              'subcategory',
              'product_group',
              'category',
              'product',
            },
            load: () async {
              final rows = await _client
                  .from('subcategory_view')
                  .select('category, grp, name')
                  .order('category')
                  .order('grp')
                  .order('name');
              return [
                for (final row in rows)
                  (
                    category: row['category'] as String,
                    group: row['grp'] as String,
                    name: row['name'] as String,
                  ),
              ];
            },
          );

  Map<String, dynamic> _productParams(Product p, String? groupImage) => {
        'p_id': p.id,
        'p_name': p.name.trim(),
        'p_category': p.category.trim(),
        'p_group': p.groupName!.trim(),
        'p_subcategory': p.subcategory?.trim(),
        'p_box': {
          'type': p.box.name.trim(),
          'units': p.box.units,
          'size': p.box.size,
          'height': p.box.height,
          'width': p.box.width,
          'format': p.box.format,
          'trip': p.box.trip,
        },
        'p_image': p.image,
        'p_group_image': groupImage,
        'p_unit_in_stock': p.unitInStock,
      };

  Future<void> addProduct(Product p, {required String? groupImage}) async {
    final validationError = p.validationError;
    if (validationError != null) {
      throw ArgumentError.value(p, 'product', validationError);
    }
    try {
      await _client.rpc('save_product', params: _productParams(p, groupImage));
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(productTables);
  }

  Future<void> updateProduct(Product p, {required String? groupImage}) async {
    if (p.id == null) {
      throw ArgumentError.value(p.id, 'id', 'El producto debe tener un id.');
    }
    final validationError = p.validationError;
    if (validationError != null) {
      throw ArgumentError.value(p, 'product', validationError);
    }
    try {
      await _client.rpc('save_product', params: _productParams(p, groupImage));
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(productTables);
  }

  Future<String?> productGroupImage({
    required String category,
    required String name,
  }) =>
      _cached(
        key: 'productGroupImage:${category.trim()}:${name.trim()}',
        tables: const {'product_group'},
        load: () async {
          final row = await _client
              .from('product_group_view')
              .select('image')
              .eq('category', category.trim())
              .eq('name', name.trim())
              .maybeSingle();
          return row == null ? null : row['image'] as String?;
        },
      );

  Future<void> setProductGroupImage({
    required String category,
    required String name,
    required String? image,
  }) async {
    if (category.trim().isEmpty || name.trim().isEmpty) {
      throw ArgumentError(
          'La categoría y el nombre del grupo son obligatorios.');
    }
    try {
      await _client.rpc('set_group_image', params: {
        'p_category': category.trim(),
        'p_group': name.trim(),
        'p_image': image,
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'product_group'});
  }

  /// Borrado lógico: el producto deja de mostrarse pero se conserva el histórico.
  Future<void> deleteProduct(int id) async {
    final now = _nowIso();
    try {
      await _client.from('product').update({
        'deleted_at': now,
        'updated_at': now,
      }).eq('id', id);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(productTables);
  }

  /// Suma [delta] unidades al stock de un producto (negativo para quitarlas) y
  /// devuelve el stock resultante.
  ///
  /// Con [terrace] mueve el contador de la planta con stock propio; si no, el
  /// stock general.
  /// Es la misma operación que usa `save_night` al guardar una lista: el stock
  /// siempre se mueve en unidades sueltas (botellines).
  Future<int> adjustStock(
    int productId,
    int delta, {
    bool terrace = false,
  }) async {
    try {
      final stock = await _client.rpc(
        terrace ? 'adjust_product_terrace_stock' : 'adjust_product_stock',
        params: {
          'p_product_id': productId,
          'p_delta': delta,
        },
      );
      _changed(const {'product'});
      return (stock as num).toInt();
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  // ---------------------------------------------------------------------------
  // Consumo
  // ---------------------------------------------------------------------------

  /// Guarda una lista de una noche y planta.
  ///
  /// Si [nightId] es `null`, crea la siguiente lista de esa fecha y planta. Si
  /// se indica, actualiza esa lista concreta. Devuelve el id de la lista
  /// guardada. Los productos no incluidos cuentan como consumo 0.
  Future<int> saveNight(
    String date,
    Floor floor,
    Map<int, int> qty, {
    int? nightId,
  }) async {
    // El evento de Realtime llega también a este cliente; se marca la ventana
    // para no avisarle de su propia confirmación.
    NotificationsController.i.markOwnListSave();
    try {
      final result = await _client.rpc('save_night', params: {
        'p_date': date,
        'p_floor': floor.db,
        'p_items': [
          for (final entry in qty.entries.where((e) => e.value > 0))
            {'product_id': entry.key, 'quantity': entry.value},
        ],
        'p_night_id': nightId,
      });
      // La ventana se alarga al confirmar: en redes lentas el evento puede
      // llegar después de la respuesta de la RPC.
      NotificationsController.i.markOwnListSave();
      _changed(const {'night', 'consumption', 'product'});
      return (result as num).toInt();
    } catch (error) {
      NotificationsController.i.cancelOwnListSave();
      throw StateError(_friendly(error));
    }
  }

  /// Finaliza una lista concreta.
  ///
  /// No borra nada: el consumo sigue contando para stock, plan e histórico.
  /// Solo marca la lista como cerrada; guardarla de nuevo la reabre.
  Future<void> finalizeNightList(int nightId) async {
    try {
      await _client.rpc('finalize_night', params: {
        'p_night_id': nightId,
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'night'});
  }

  /// Indica si todas las listas guardadas de esa fecha y planta están
  /// finalizadas. Sin listas devuelve `false`.
  Future<bool> nightFinalized(String date, Floor floor) => _cached(
        key: 'nightFinalized:$date:${floor.db}',
        tables: const {'night'},
        load: () async {
          final rows = await _client
              .from('night')
              .select('finalized_at')
              .eq('date', date)
              .eq('floor', floor.db);
          if (rows.isEmpty) return false;
          return rows.every((row) => row['finalized_at'] != null);
        },
      );

  /// Listas guardadas de un día de servicio, ordenadas por planta y número.
  Future<List<NightList>> nightListsForDate(String date) => _cached(
        key: 'nightLists:$date',
        tables: {...nightTables, ...productTables},
        load: () async {
          final products = await this.products(includeDeleted: true);
          final byId = {
            for (final product in products)
              if (product.id != null) product.id!: product,
          };
          final rows = await _client
              .from('night')
              .select('id, date, floor, list_no, created_at, finalized_at, '
                  'mounted_products, consumption(quantity, product_id)')
              .eq('date', date);
          final lists = <NightList>[
            for (final row in rows) _nightListFromRow(row, byId),
          ]..sort((a, b) {
              final byFloor = a.floor.index.compareTo(b.floor.index);
              return byFloor != 0 ? byFloor : a.listNo.compareTo(b.listNo);
            });
          return lists;
        },
      );

  /// Una lista concreta con sus totales, o `null` si ya no existe.
  Future<NightList?> nightList(int nightId) => _cached(
        key: 'nightList:$nightId',
        tables: {...nightTables, ...productTables},
        load: () async {
          final products = await this.products(includeDeleted: true);
          final byId = {
            for (final product in products)
              if (product.id != null) product.id!: product,
          };
          final row = await _client
              .from('night')
              .select('id, date, floor, list_no, created_at, finalized_at, '
                  'mounted_products, consumption(quantity, product_id)')
              .eq('id', nightId)
              .maybeSingle();
          return row == null ? null : _nightListFromRow(row, byId);
        },
      );

  NightList _nightListFromRow(
    Map<String, dynamic> row,
    Map<int, Product> products,
  ) {
    final consumption = row['consumption'];
    var productCount = 0;
    var units = 0;
    final consumed = <int>{};
    if (consumption is List) {
      for (final line in consumption) {
        if (line is! Map) continue;
        final quantity = (line['quantity'] as num?)?.toInt() ?? 0;
        if (quantity <= 0) continue;
        final productId = _productId(line['product_id']);
        if (productId != null) consumed.add(productId);
        productCount++;
        units += quantity;
      }
    }
    final mounted = <int>{};
    final mountedRaw = row['mounted_products'];
    if (mountedRaw is List) {
      for (final value in mountedRaw) {
        final id = _productId(value);
        if (id != null) mounted.add(id);
      }
    }
    final mountable = <int>{
      for (final id in consumed)
        if (products[id] != null && !products[id]!.isBottle) id,
    };
    final createdAt = row['created_at'] as String?;
    return NightList(
      id: row['id'] as int,
      date: row['date'] as String,
      floor: Floor.fromDb(row['floor'] as String?),
      listNo: (row['list_no'] as int?) ?? 1,
      createdAt:
          (createdAt == null ? null : DateTime.tryParse(createdAt))?.toLocal(),
      finalized: row['finalized_at'] != null,
      products: productCount,
      units: units,
      mounted: mounted,
      mountable: mountable,
    );
  }

  int? _productId(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// Sustituye los productos ya montados de una lista.
  ///
  /// Es idempotente: la app envía el conjunto completo cada vez que se marca o
  /// desmarca una línea. La RPC descarta ids que no pertenezcan a la lista.
  Future<void> setNightMounted(int nightId, Iterable<int> productIds) async {
    try {
      await _client.rpc('set_night_mounted', params: {
        'p_night_id': nightId,
        'p_products': productIds.toList(),
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'night'});
  }

  /// Filas por petición. Supabase corta cada respuesta en `max_rows` (1000).
  static const int _pageSize = 1000;

  /// Filas crudas de consumo, opcionalmente filtradas por fecha y planta.
  ///
  /// Se leen por páginas: sin ellas, un histórico largo llegaría incompleto y
  /// sin ningún error.
  Future<List<Map<String, dynamic>>> _consumptionRows({
    String? since,
    Floor? floor,
  }) async {
    var query = _client
        .from('consumption')
        .select('quantity, product_id, night!inner(date, floor)');
    if (since != null) {
      query = query.gte('night.date', since);
    }
    if (floor != null) {
      query = query.eq('night.floor', floor.db);
    }
    final out = <Map<String, dynamic>>[];
    while (true) {
      final page = await query
          .order('id', ascending: true)
          .range(out.length, out.length + _pageSize - 1);
      out.addAll(page);
      if (page.length < _pageSize) return out;
    }
  }

  /// date -> (productId -> cantidad), sumando todas las plantas.
  ///
  /// Se usa para la previsión y los resúmenes globales. Para separar las listas
  /// por planta está [nightsByFloor] o el filtro [floor].
  Future<Map<String, Map<int, int>>> nights({
    String? since,
    Floor? floor,
  }) =>
      _cached(
        key: 'nights:since=${since ?? ''}:floor=${floor?.db ?? ''}',
        tables: nightTables,
        load: () async {
          final rows = await _consumptionRows(since: since, floor: floor);
          final out = <String, Map<int, int>>{};
          for (final row in rows) {
            final night = row['night'];
            final date =
                night is Map ? night['date'] as String : night as String;
            final productId = row['product_id'] as int;
            final quantity = row['quantity'] as int;
            final day = out.putIfAbsent(date, () => {});
            day[productId] = (day[productId] ?? 0) + quantity;
          }
          return out;
        },
      );

  /// date -> planta -> (productId -> cantidad).
  Future<Map<String, Map<Floor, Map<int, int>>>> nightsByFloor([
    String? since,
  ]) =>
      _cached(
        key: 'nightsByFloor:since=${since ?? ''}',
        tables: nightTables,
        load: () async {
          final rows = await _consumptionRows(since: since);
          final out = <String, Map<Floor, Map<int, int>>>{};
          for (final row in rows) {
            final night = row['night'];
            final date =
                night is Map ? night['date'] as String : night as String;
            final floor = Floor.fromDb(
              night is Map ? night['floor'] as String? : null,
            );
            final productId = row['product_id'] as int;
            final quantity = row['quantity'] as int;
            final byFloor = out.putIfAbsent(date, () => {});
            final day = byFloor.putIfAbsent(floor, () => {});
            day[productId] = (day[productId] ?? 0) + quantity;
          }
          return out;
        },
      );

  /// Botellines guardados de una noche y planta (productId -> cantidad).
  ///
  /// Suma todas las listas de esa fecha y planta. Para una lista concreta usar
  /// [nightConsumptionForList].
  Future<Map<int, int>> nightConsumption(String date, Floor floor) => _cached(
        key: 'nightConsumption:$date:${floor.db}',
        tables: nightTables,
        load: () async {
          final rows = await _client
              .from('consumption')
              .select('product_id, quantity, night!inner(date, floor)')
              .eq('night.date', date)
              .eq('night.floor', floor.db);
          final out = <int, int>{};
          for (final row in rows) {
            final productId = row['product_id'] as int;
            final quantity = row['quantity'] as int;
            out[productId] = (out[productId] ?? 0) + quantity;
          }
          return out;
        },
      );

  /// Botellines guardados de una lista concreta (productId -> cantidad).
  Future<Map<int, int>> nightConsumptionForList(int nightId) => _cached(
        key: 'nightConsumption:list:$nightId',
        tables: nightTables,
        load: () async {
          final rows = await _client
              .from('consumption')
              .select('product_id, quantity')
              .eq('night_id', nightId);
          return {
            for (final row in rows)
              row['product_id'] as int: row['quantity'] as int,
          };
        },
      );

  /// Última lista guardada, con su fecha, planta y número, o `null` si no hay
  /// ninguna.
  Future<({int id, int listNo, String date, Floor floor})?> latestNight() =>
      _cached(
        key: 'latestNight',
        tables: nightTables,
        load: () async {
          final rows = await _client
              .from('night')
              .select('id, list_no, date, floor, consumption!inner(id)')
              .order('date', ascending: false)
              .order('created_at', ascending: false)
              .limit(1);
          if (rows.isEmpty) return null;
          final row = rows.first;
          return (
            id: row['id'] as int,
            listNo: (row['list_no'] as int?) ?? 1,
            date: row['date'] as String,
            floor: Floor.fromDb(row['floor'] as String?),
          );
        },
      );

  // ---------------------------------------------------------------------------
  // Calendario de excepciones
  // ---------------------------------------------------------------------------

  Future<Map<String, SpecialDay>> specialDays() => _cached(
        key: 'specialDays',
        tables: const {'special_day'},
        load: () async {
          final rows = await _client.from('special_day').select();
          return {
            for (final row in rows)
              row['date'] as String:
                  SpecialDay.fromMap(Map<String, Object?>.from(row)),
          };
        },
      );

  Future<void> setSpecialDay(SpecialDay s) async {
    try {
      await _client.from('special_day').upsert({
        'date': s.date,
        'open': s.open,
        'note': s.note,
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'special_day'});
  }

  Future<void> deleteSpecialDay(String date) async {
    try {
      await _client.from('special_day').delete().eq('date', date);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'special_day'});
  }

  // ---------------------------------------------------------------------------
  // Incidencias
  // ---------------------------------------------------------------------------

  /// Incidencias del local, de la más reciente a la más antigua.
  ///
  /// Cualquier persona del equipo puede leerlas; los filtros se aplican en el
  /// servidor para no traer histórico innecesario.
  Future<List<Incident>> incidents({
    Floor? floor,
    IncidentStatus? status,
    IncidentCategory? category,
  }) =>
      _cached(
        key: 'incidents:floor=${floor?.db ?? ''}:'
            'status=${status?.db ?? ''}:category=${category?.db ?? ''}',
        tables: const {'incident'},
        load: () async {
          var query = _client.from('incident_view').select();
          if (floor != null) query = query.eq('floor', floor.db);
          if (status != null) query = query.eq('status', status.db);
          if (category != null) query = query.eq('category', category.db);
          final rows = await query.order('created_at', ascending: false);
          return [
            for (final row in rows)
              Incident.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  /// Crea una incidencia ([Incident.id] nulo) o actualiza la existente.
  ///
  /// La RPC fija el autor al usuario de la sesión y comprueba que solo el
  /// administrador puede cambiar el estado. Devuelve el id guardado.
  Future<int> saveIncident(Incident incident) async {
    final error = incident.validationError;
    if (error != null) throw ArgumentError.value(incident, 'incident', error);
    try {
      final id = await _client.rpc('save_incident', params: {
        'p_id': incident.id,
        'p_floor': incident.floor.db,
        'p_category': incident.category.db,
        'p_title': incident.title.trim(),
        'p_description': incident.description.trim(),
        'p_status': incident.status.db,
      });
      _changed(const {'incident'});
      return (id as num).toInt();
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  /// Borra una incidencia. El administrador puede borrar cualquiera; el autor,
  /// solo mientras siga abierta.
  Future<void> deleteIncident(int id) async {
    try {
      await _client.rpc('delete_incident', params: {'p_id': id});
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'incident'});
  }

  // ---------------------------------------------------------------------------
  // Tareas
  // ---------------------------------------------------------------------------

  /// Tareas del local con sus personas asignadas.
  ///
  /// Todo el equipo puede leerlas; la pantalla decide si un empleado ve solo
  /// las suyas. Las tareas y sus asignaciones se cargan en paralelo y se unen
  /// por `task_id`.
  Future<List<BarTask>> tasks() => _cached(
        key: 'tasks',
        tables: const {'tasks', 'task_assignment', 'profiles', 'job_position'},
        load: () async {
          final tasksFuture = _client
              .from('task_view')
              .select()
              .order('created_at', ascending: false);
          final assignmentsFuture = _client
              .from('task_assignment_view')
              .select()
              .order('user_name')
              .order('user_surname');

          final rows = await tasksFuture;
          final assignmentRows = await assignmentsFuture;
          final byTask = <int, List<TaskAssignee>>{};
          for (final row in assignmentRows) {
            final taskId = row['task_id'] as int;
            byTask.putIfAbsent(taskId, () => []).add(
                  TaskAssignee.fromRow(Map<String, Object?>.from(row)),
                );
          }
          return [
            for (final row in rows)
              BarTask.fromRow(
                Map<String, Object?>.from(row),
                assignees: byTask[row['id'] as int] ?? const [],
              ),
          ];
        },
      );

  /// Crea una tarea ([BarTask.id] nulo) o actualiza la existente.
  ///
  /// La RPC fija el creador, valida que quien escribe sea administrador o
  /// bar_maintainer y que las personas asignadas tengan el rol destinatario.
  /// Devuelve el id guardado.
  Future<int> saveTask(BarTask task) async {
    final error = task.validationError;
    if (error != null) throw ArgumentError.value(task, 'task', error);
    try {
      final id = await _client.rpc('save_task', params: {
        'p_id': task.id,
        'p_title': task.title.trim(),
        'p_details': task.details.trim(),
        'p_is_routine': task.isRoutine,
        'p_routine_days': formatRoutineDays(task.routineDays),
        'p_role_key': task.role.db,
        'p_priority': task.priority.db,
        'p_status': task.status.db,
        'p_due_date': task.dueDate,
        'p_user_ids': task.assignedUserIds,
      });
      _changed(const {'tasks', 'task_assignment'});
      return (id as num).toInt();
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  /// Cambia el estado de una tarea. Puede hacerlo quien la gestiona o
  /// cualquiera de las personas asignadas.
  Future<void> setTaskStatus(int id, TaskStatus status) async {
    try {
      await _client.rpc('set_task_status', params: {
        'p_id': id,
        'p_status': status.db,
      });
      _changed(const {'tasks'});
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  /// Borra una tarea y sus asignaciones.
  Future<void> deleteTask(int id) async {
    try {
      await _client.rpc('delete_task', params: {'p_id': id});
      _changed(const {'tasks', 'task_assignment'});
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  // ---------------------------------------------------------------------------
  // Pedidos a proveedores (solo administradores)
  // ---------------------------------------------------------------------------

  /// Últimos pedidos con sus productos, del más reciente al más antiguo.
  Future<List<PurchaseOrder>> purchaseOrders() => _cached(
        key: 'purchaseOrders',
        tables: orderTables,
        load: () async {
          final rows = await _client
              .from('purchase_order')
              .select('*, purchase_order_line(*)')
              .order('created_at', ascending: false)
              .order('id', ascending: false)
              .limit(200);
          return [
            for (final row in rows)
              PurchaseOrder.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  Future<List<Supplier>> suppliers() => _cached(
        key: 'suppliers',
        tables: const {'supplier'},
        load: () async {
          final rows = await _client.from('supplier').select().order('name');
          return [
            for (final row in rows)
              Supplier.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  /// Unidades de medida, de la más pequeña a la más grande.
  Future<List<MeasureUnit>> measureUnits() => _cached(
        key: 'measureUnits',
        tables: const {'measure_unit'},
        load: () async {
          final rows = await _client
              .from('measure_unit')
              .select()
              .order('factor', ascending: true)
              .order('name', ascending: true);
          return [
            for (final row in rows)
              MeasureUnit.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  /// Crea ([id] nulo) o actualiza una fila de [table] y devuelve su id.
  Future<int> _saveRow(
    String table,
    int? id,
    Map<String, Object?> values,
  ) async {
    try {
      final row = id == null
          ? await _client.from(table).insert(values).select('id').single()
          : await _client
              .from(table)
              .update(values)
              .eq('id', id)
              .select('id')
              .single();
      _changed({table});
      return row['id'] as int;
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  Future<void> _deleteRow(String table, int id) async {
    try {
      await _client.from(table).delete().eq('id', id);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    // Los pedidos guardan el id del proveedor y de la unidad, que se vacían.
    _changed({table, ...orderTables});
  }

  Future<int> saveSupplier(Supplier supplier) {
    final error = supplier.validationError;
    if (error != null) throw ArgumentError.value(supplier, 'supplier', error);
    return _saveRow('supplier', supplier.id, {
      'name': supplier.name.trim(),
      'phone': supplier.phone.trim(),
      'email': supplier.email.trim(),
    });
  }

  /// Borra un proveedor. Sus pedidos conservan el nombre.
  Future<void> deleteSupplier(int id) => _deleteRow('supplier', id);

  Future<int> saveMeasureUnit(MeasureUnit measure) {
    final error = measure.validationError;
    if (error != null) throw ArgumentError.value(measure, 'measure', error);
    return _saveRow('measure_unit', measure.id, {
      'name': measure.name.trim(),
      'factor': measure.factor,
    });
  }

  /// Borra una unidad. Los pedidos conservan su nombre y equivalencia.
  Future<void> deleteMeasureUnit(int id) => _deleteRow('measure_unit', id);

  Future<Object?> _orderRpc(
    String name,
    Map<String, Object?> params, {
    Set<String> tables = orderTables,
  }) async {
    try {
      final result = await _client.rpc(name, params: params);
      _changed(tables);
      return result;
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  /// Crea un pedido por confirmar ([PurchaseOrder.id] nulo) o sustituye el
  /// contenido del existente. Devuelve su id.
  Future<int> savePurchaseOrder(PurchaseOrder order) async {
    final id = await _orderRpc('save_purchase_order', {
      'p_id': order.id,
      'p_supplier_id': order.supplierId,
      'p_floor': order.floor?.db,
      'p_notes': order.notes.trim(),
      'p_lines': [
        for (final line in order.lines)
          {
            'product_id': line.productId,
            'measure_id': line.measureId,
            'quantity': line.quantity,
          },
      ],
    });
    return (id as num).toInt();
  }

  Future<void> confirmPurchaseOrder(int id) =>
      _orderRpc('confirm_purchase_order', {'p_id': id});

  Future<void> deletePurchaseOrder(int id) =>
      _orderRpc('delete_purchase_order', {'p_id': id});

  /// Guarda las líneas marcadas en la checklist de recepción.
  Future<void> setPurchaseOrderReceived(int id, Iterable<int> lineIds) =>
      _orderRpc('set_purchase_order_received', {
        'p_id': id,
        'p_line_ids': lineIds.toList(),
      });

  /// Finaliza la recepción de un pedido. Con [addStock] suma lo recibido al
  /// stock de la terraza, si es su planta, o al general. Devuelve el id del pedido creado con lo que falta, o `null`
  /// si llegó todo.
  Future<int?> finalizePurchaseOrder(
    int id,
    Iterable<int> lineIds, {
    required bool addStock,
  }) async {
    final child = await _orderRpc(
      'finalize_purchase_order',
      {
        'p_id': id,
        'p_line_ids': lineIds.toList(),
        'p_add_stock': addStock,
      },
      tables: {...orderTables, if (addStock) 'product'},
    );
    return (child as num?)?.toInt();
  }

  // ---------------------------------------------------------------------------
  // Turnos: puestos, usuarios y turnos
  // ---------------------------------------------------------------------------

  /// Usuarios (solo activos salvo [includeInactive]), con su planta y puesto
  /// habituales.
  Future<List<AppUser>> users({bool includeInactive = false}) => _cached(
        key: 'users:inactive=$includeInactive',
        tables: userTables,
        load: () async {
          var query = _client.from('user_view').select();
          if (!includeInactive) {
            query = query.eq('active', 1);
          }
          final rows = await query;
          final list = [
            for (final row in rows)
              AppUser.fromRow(Map<String, Object?>.from(row)),
          ];
          list.sort((a, b) {
            final floor =
                a.effectiveFloor.index.compareTo(b.effectiveFloor.index);
            if (floor != 0) return floor;
            final position =
                (a.jobPosition?.db ?? '').compareTo(b.jobPosition?.db ?? '');
            if (position != 0) return position;
            final name = a.name.compareTo(b.name);
            return name != 0 ? name : a.surname.compareTo(b.surname);
          });
          return list;
        },
      );

  Future<AppUser?> userById(int id) => _cached(
        key: 'userById:$id',
        tables: userTables,
        load: () async {
          final row = await _client
              .from('user_view')
              .select()
              .eq('id', id)
              .maybeSingle();
          return row == null
              ? null
              : AppUser.fromRow(Map<String, Object?>.from(row));
        },
      );

  /// Cuenta de la sesión con su puesto en el establecimiento activo, si tiene.
  Future<AppUser?> _profileByAuthId(String authId) async {
    final row = await _client
        .from('own_profile_view')
        .select()
        .eq('auth_id', authId)
        .maybeSingle();
    return row == null ? null : AppUser.fromRow(Map<String, Object?>.from(row));
  }

  /// Crea una cuenta. La contraseña real la gestiona Supabase Auth; la Edge
  /// Function `admin-users` es la única que puede crear usuarios con clave
  /// temporal, porque necesita la clave secreta.
  Future<int> addUser(AppUser user, {required String password}) async {
    _validateUser(user);
    _validatePassword(password);
    final data = await _invokeAdmin({
      'action': 'create',
      'email': _normalizeEmail(user.email),
      'name': user.name.trim(),
      'surname': user.surname.trim(),
      'password': password,
      'role': user.role.db,
      'floor': user.effectiveFloor.db,
      'job_position': user.jobPosition?.db,
      'active': user.active,
      'opener': user.opener,
      'working_days': AppUser.formatWorkingDays(user.workingDays),
    });
    final id = data['id'];
    if (id is! num) {
      throw StateError('No se pudo crear la cuenta.');
    }
    _changed(userTables);
    return id.toInt();
  }

  /// Actualiza los datos del usuario. Si [password] no es nulo ni vacío,
  /// también cambia la contraseña.
  Future<void> updateUser(AppUser user, {String? password}) async {
    final id = user.id;
    if (id == null) throw ArgumentError('El usuario debe tener un id.');
    _validateUser(user);
    await _invokeAdmin({
      'action': 'update',
      'id': id,
      'email': _normalizeEmail(user.email),
      'name': user.name.trim(),
      'surname': user.surname.trim(),
      if (password != null && password.isNotEmpty) 'password': password,
      'role': user.role.db,
      'floor': user.effectiveFloor.db,
      'job_position': user.jobPosition?.db,
      'active': user.active,
      'opener': user.opener,
      'working_days': AppUser.formatWorkingDays(user.workingDays),
    });
    _changed(userTables);
  }

  /// Baja en el establecimiento activo: conserva los turnos históricos.
  Future<void> setUserActive(int id, bool active) async {
    await _invokeAdmin({
      'action': 'setActive',
      'id': id,
      'active': active,
    });
    _changed(const {'establishment_member'});
  }

  // ---------------------------------------------------------------------------
  // Establecimientos
  // ---------------------------------------------------------------------------

  /// Establecimientos a los que tiene acceso la cuenta. No se guarda en caché:
  /// depende de la persona, no del establecimiento activo.
  Future<List<Establishment>> establishments() async {
    try {
      final rows = await _client.rpc('my_establishments') as List;
      return [
        for (final row in rows)
          Establishment.fromRow(Map<String, Object?>.from(row as Map)),
      ];
    } catch (error) {
      throw StateError(_friendly(error));
    }
  }

  /// Crea un establecimiento, con esta cuenta como dueña, y lo deja activo.
  Future<void> createEstablishment(String name) =>
      _establishmentRpc('create_establishment', {'p_name': name.trim()});

  /// Entra en el equipo del código de invitación y lo deja activo.
  Future<void> joinEstablishment(String code) =>
      _establishmentRpc('join_establishment', {'p_code': code.trim()});

  Future<void> setActiveEstablishment(int id) =>
      _establishmentRpc('set_active_establishment', {'p_id': id});

  Future<void> renameEstablishment(String name) =>
      _establishmentRpc('rename_establishment', {'p_name': name.trim()});

  /// Cambia el código de invitación; el anterior deja de servir.
  Future<void> regenerateJoinCode() =>
      _establishmentRpc('regenerate_join_code', const {});

  /// Guarda nombre, horario, plantas y normas del establecimiento activo.
  Future<void> saveVenueSetup(VenueSetup setup) => _establishmentRpc(
      'save_establishment_config', {'p_setup': setup.toJson()});

  static const String _logoBucket = 'logos';

  String logoPublicUrl(String path) =>
      _client.storage.from(_logoBucket).getPublicUrl(path);

  /// Cambia el logotipo del establecimiento activo por [png], ya reducido, o lo
  /// quita si es `null`. [previous] es la ruta que se sustituye.
  Future<void> updateLogo(
    int establishmentId, {
    Uint8List? png,
    String? previous,
  }) async {
    final bucket = _client.storage.from(_logoBucket);
    String? path;
    if (png != null) {
      path = '$establishmentId/${DateTime.now().millisecondsSinceEpoch}.png';
      try {
        await bucket.uploadBinary(
          path,
          png,
          fileOptions: const FileOptions(
            contentType: 'image/png',
            cacheControl: '3600',
          ),
        );
      } catch (error) {
        throw StateError('No se pudo subir la imagen: ${_friendly(error)}');
      }
    }

    // El archivo que deja de usarse: el anterior o, si falla el cambio, el que
    // se acaba de subir. Los `asset:` vienen con la app y no están en Storage.
    var unused = previous;
    try {
      await _establishmentRpc('set_establishment_logo', {'p_path': path});
    } catch (_) {
      unused = path;
      rethrow;
    } finally {
      if (unused != null && !unused.startsWith('asset:')) {
        try {
          await bucket.remove([unused]);
        } catch (_) {
          // Ningún establecimiento apunta ya a ese archivo.
        }
      }
    }
  }

  Future<void> _establishmentRpc(
    String name,
    Map<String, Object?> params,
  ) async {
    try {
      await _client.rpc(name, params: params);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    // El servidor filtra por el establecimiento activo: nada de lo leído antes
    // sirve después de cambiarlo.
    clearCache();
  }

  // ---------------------------------------------------------------------------
  // Foto de perfil
  // ---------------------------------------------------------------------------

  static const String _avatarBucket = 'avatars';

  /// URL pública de una foto guardada en el bucket `avatars`.
  String avatarPublicUrl(String path) =>
      _client.storage.from(_avatarBucket).getPublicUrl(path);

  /// Sube la foto de perfil del usuario actual y la asigna a su perfil.
  ///
  /// [bytes] debe llegar ya reducida (JPEG). Se guarda con un nombre único para
  /// que el CDN no sirva una imagen anterior y para que la fila de `profiles`
  /// cambie y el resto de dispositivos lo reciba por Realtime. Devuelve la
  /// ruta almacenada.
  Future<String> updateOwnAvatar({required Uint8List bytes}) async {
    final session = _client.auth.currentSession;
    if (session == null) throw StateError('No hay una sesión iniciada.');
    final current = await _profileByAuthId(session.user.id);
    final path =
        '${session.user.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      await _client.storage.from(_avatarBucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              cacheControl: '3600',
            ),
          );
    } catch (error) {
      throw StateError('No se pudo subir la imagen: ${_friendly(error)}');
    }

    try {
      await _client.rpc('set_own_avatar', params: {'p_path': path});
    } catch (error) {
      // Si no se pudo guardar la ruta, no dejamos el archivo huérfano.
      try {
        await _client.storage.from(_avatarBucket).remove([path]);
      } catch (_) {
        // Sin importancia: el archivo no está referenciado por ningún perfil.
      }
      throw StateError(_friendly(error));
    }

    final previous = current?.avatarPath;
    if (previous != null && previous.isNotEmpty && previous != path) {
      try {
        await _client.storage.from(_avatarBucket).remove([previous]);
      } catch (_) {
        // La foto nueva ya está asignada; un archivo antiguo no impide usar
        // la app.
      }
    }
    _changed(const {'profiles'});
    return path;
  }

  /// Quita la foto de perfil del usuario actual.
  Future<void> removeOwnAvatar() async {
    final session = _client.auth.currentSession;
    if (session == null) throw StateError('No hay una sesión iniciada.');
    final current = await _profileByAuthId(session.user.id);
    try {
      await _client.rpc('set_own_avatar', params: {'p_path': null});
    } catch (error) {
      throw StateError(_friendly(error));
    }

    final path = current?.avatarPath;
    if (path != null && path.isNotEmpty) {
      try {
        await _client.storage.from(_avatarBucket).remove([path]);
      } catch (_) {
        // El perfil ya no apunta a la imagen; el archivo sobrante no afecta.
      }
    }
    _changed(const {'profiles'});
  }

  // ---------------------------------------------------------------------------
  // Autenticación y sesión
  // ---------------------------------------------------------------------------

  /// Comprueba email y contraseña y, si son correctos, abre la sesión.
  ///
  /// Devuelve `null` si las credenciales no coinciden. Lanza [StateError] si
  /// la cuenta existe pero está desactivada.
  Future<AppUser?> authenticate(String email, String password) async {
    // No reutilizar lecturas de una sesión anterior: RLS puede devolver otros
    // datos para esta cuenta.
    clearCache();
    try {
      final response = await _client.auth.signInWithPassword(
        email: _normalizeEmail(email),
        password: password,
      );
      final authUser = response.user;
      if (authUser == null) return null;
      final user = await _profileByAuthId(authUser.id);
      if (user == null) {
        await _client.auth.signOut();
        return null;
      }
      if (!user.active) {
        await _client.auth.signOut();
        throw StateError('La cuenta está desactivada.');
      }
      return user;
    } on AuthException catch (error) {
      if (error.code == 'email_not_confirmed') {
        throw StateError('La cuenta todavía no está confirmada.');
      }
      if (error.code == 'user_banned') {
        throw StateError('La cuenta está desactivada.');
      }
      return null;
    }
  }

  /// Crea una cuenta desde el registro y la deja con la sesión iniciada.
  Future<AppUser> registerUser({
    required String name,
    required String surname,
    required String email,
    required String password,
  }) async {
    clearCache();
    _validatePassword(password);
    final normalized = _normalizeEmail(email);
    if (!isValidEmail(normalized)) {
      throw ArgumentError('El email no es válido.');
    }
    final response = await _client.auth.signUp(
      email: normalized,
      password: password,
      data: {'name': name.trim(), 'surname': surname.trim()},
    );
    final authUser = response.user;
    if (authUser == null) {
      throw StateError('No se pudo crear la cuenta.');
    }
    if (response.session == null) {
      throw StateError(
        'Revisa tu correo para confirmar la cuenta antes de entrar.',
      );
    }
    final user = await _profileByAuthId(authUser.id);
    if (user == null) {
      throw StateError('No se pudo crear el perfil.');
    }
    // El usuario acaba de elegir su contraseña: no hay que forzar el cambio.
    try {
      await _client.rpc('mark_password_changed');
    } catch (_) {
      // No es crítico: si falla, el usuario podrá cambiarla desde Cuenta.
    }
    return user;
  }

  /// Usuario de la sesión actual, o `null` si no hay sesión válida.
  Future<AppUser?> currentUser() async {
    final session = _client.auth.currentSession;
    if (session == null) return null;
    final user = await _profileByAuthId(session.user.id);
    if (user == null || !user.active) {
      await _client.auth.signOut();
      return null;
    }
    return user;
  }

  Future<void> logout() async {
    await _client.auth.signOut();
    clearCache();
    await disconnectRealtime();
  }

  /// Cambia la contraseña verificando antes la actual.
  Future<void> changePassword(
    int userId,
    String currentPassword,
    String newPassword,
  ) async {
    _validatePassword(newPassword);
    final session = _client.auth.currentSession;
    if (session == null) {
      throw StateError('No hay una sesión iniciada.');
    }
    final email = session.user.email;
    if (email == null || email.isEmpty) {
      throw StateError('La cuenta no tiene un email asociado.');
    }

    try {
      await _client.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
    } on AuthException {
      throw StateError('La contraseña actual no es correcta.');
    }

    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
      await _client.rpc('mark_password_changed');
    } on AuthException catch (error) {
      throw StateError(error.message);
    }
    _changed(const {'profiles'});
  }

  /// Cambia la contraseña sin pedir la actual. Solo se usa en el cambio
  /// obligatorio tras entrar con la contraseña temporal, cuando la sesión ya
  /// está abierta con esas credenciales.
  Future<void> setPassword(String newPassword) async {
    _validatePassword(newPassword);
    if (_client.auth.currentSession == null) {
      throw StateError('No hay una sesión iniciada.');
    }
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
      await _client.rpc('mark_password_changed');
    } on AuthException catch (error) {
      throw StateError(error.message);
    }
    _changed(const {'profiles'});
  }

  static void _validateUser(AppUser user) {
    if (user.name.trim().isEmpty) {
      throw ArgumentError('El nombre del usuario es obligatorio.');
    }
    if (!isValidEmail(user.email)) {
      throw ArgumentError('El email no es válido.');
    }
  }

  static void _validatePassword(String password) {
    if (password.length < 6) {
      throw ArgumentError('La contraseña debe tener al menos 6 caracteres.');
    }
  }

  // ---------------------------------------------------------------------------
  // Turnos
  // ---------------------------------------------------------------------------

  /// Turnos de un mes completo, ordenados por fecha y planta.
  Future<List<Shift>> shiftsForMonth(DateTime month) {
    final first = Schedule.fmt(DateTime(month.year, month.month, 1));
    final last = Schedule.fmt(DateTime(month.year, month.month + 1, 0));
    return _cached(
      key: 'shiftsForMonth:${month.year}-${month.month}',
      tables: const {'shift'},
      load: () async {
        final rows = await _client
            .from('shift')
            .select()
            .gte('date', first)
            .lte('date', last)
            .order('date')
            .order('floor')
            .order('position_name')
            .order('user_name');
        return [
          for (final row in rows) Shift.fromRow(Map<String, Object?>.from(row)),
        ];
      },
    );
  }

  /// Turnos de un día concreto, opcionalmente de un solo usuario.
  Future<List<Shift>> shiftsForDate(String date, {int? userId}) => _cached(
        key: 'shiftsForDate:$date:${userId ?? ''}',
        tables: const {'shift'},
        load: () async {
          var query = _client.from('shift').select().eq('date', date);
          if (userId != null) query = query.eq('user_id', userId);
          final rows = await query.order('start_min');
          return [
            for (final row in rows)
              Shift.fromRow(Map<String, Object?>.from(row)),
          ];
        },
      );

  /// Genera y guarda el horario de [month] a partir de los usuarios activos
  /// con puesto, usando la estructura indicada en [config] (por defecto, el
  /// horario del establecimiento). Devuelve cuántos turnos se han creado.
  Future<int> generateMonthShifts(
    DateTime month, {
    ShiftPlanConfig? config,
  }) async {
    final users = (await this.users())
        .where((user) => user.canWorkShifts)
        .toList(growable: false);
    final special = await specialDays();
    final generated = ShiftGenerator.generateMonth(
      month: month,
      users: users,
      specialDays: special,
      config: config,
    );
    await replaceMonthShifts(month, generated);
    return generated.length;
  }

  /// Sustituye todos los turnos del mes por [shifts].
  Future<void> replaceMonthShifts(DateTime month, List<Shift> shifts) async {
    final first = Schedule.fmt(DateTime(month.year, month.month, 1));
    final payload = [for (final shift in shifts) _shiftPayload(shift)];
    try {
      await _client.rpc('replace_month_shifts', params: {
        'p_month': first,
        'p_shifts': payload,
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  /// Sustituye los turnos de un único día por [shifts].
  ///
  /// Se usa al generar el horario del día seleccionado: el resto del mes queda
  /// intacto. La RPC es atómica y solo la puede ejecutar un administrador.
  Future<void> replaceDayShifts(DateTime day, List<Shift> shifts) async {
    final payload = [for (final shift in shifts) _shiftPayload(shift)];
    try {
      await _client.rpc('replace_day_shifts', params: {
        'p_day': Schedule.fmt(day),
        'p_shifts': payload,
      });
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  /// Añade turnos sueltos sin tocar el resto del mes.
  ///
  /// Se usa para la asignación manual de personas a una franja horaria desde
  /// Horario. El administrador puede tener varios turnos el mismo día siempre
  /// que no se solapen; esa comprobación se hace en la app.
  Future<void> addShifts(List<Shift> shifts) async {
    if (shifts.isEmpty) return;
    try {
      await _client.from('shift').insert([
        for (final shift in shifts) _shiftPayload(shift),
      ]);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  Map<String, Object?> _shiftPayload(Shift shift) => {
        'date': shift.date,
        'user_id': shift.userId,
        'user_name': shift.userName,
        'position': shift.position.db,
        'position_name': shift.positionName,
        'floor': shift.floor.db,
        'start_min': shift.startMin,
        'end_min': shift.endMin,
        'break_min': shift.breakMin,
        'status': shift.status.db,
        'note': shift.note.trim().isEmpty ? null : shift.note.trim(),
      };

  Future<void> updateShift(Shift shift) async {
    final id = shift.id;
    if (id == null) {
      throw ArgumentError('El turno debe tener un id.');
    }
    final note = shift.note.trim();
    try {
      await _client.from('shift').update({
        'floor': shift.floor.db,
        'position': shift.position.db,
        'position_name': shift.positionName,
        'start_min': shift.startMin,
        'end_min': shift.endMin,
        'break_min': shift.breakMin,
        'status': shift.status.db,
        'note': note.isEmpty ? null : note,
      }).eq('id', id);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  Future<void> deleteShift(int id) async {
    try {
      await _client.from('shift').delete().eq('id', id);
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  /// Pasa a publicado todos los borradores del mes.
  Future<void> publishMonth(DateTime month) async {
    final first = Schedule.fmt(DateTime(month.year, month.month, 1));
    try {
      await _client.rpc('publish_month', params: {'p_month': first});
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  /// Pasa a publicado solo los borradores del día indicado.
  Future<void> publishDay(DateTime day) async {
    try {
      await _client.rpc('publish_day', params: {'p_date': Schedule.fmt(day)});
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }

  Future<void> confirmShift(int id) async {
    try {
      await _client.rpc('confirm_my_shift', params: {'p_shift_id': id});
    } catch (error) {
      throw StateError(_friendly(error));
    }
    _changed(const {'shift'});
  }
}
