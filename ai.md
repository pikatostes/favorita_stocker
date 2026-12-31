# ai.md — Guía del proyecto para agentes IA

> Documento de consulta rápida. Léelo **antes** de tocar código.
> Última revisión: 2026-12-30.

---

## 1. Qué es

`stock_bar` (repo `favorita_stocker`) es una app **Flutter** para locales de
hostelería. Nació para La Favorita y ahora admite varios **establecimientos**,
cada uno con su dueño, su equipo y sus datos, sus plantas, su horario
y su logotipo (§6.2). Los puestos de trabajo son un catálogo fijo común, con nombre propio por local. Sirve para registrar el consumo de cada noche, **prever** qué reponer y **montar cajas/viajes**.

- **Todo el código y los comentarios están en español.** Respeta ese idioma en
  comentarios, textos de UI, nombres de dominio y mensajes de error.
- Es de un solo desarrollador (repo personal). No hay CI ni convenciones
  corporativas: la coherencia con lo que ya existe manda.
- `README.md` es el texto por defecto de Flutter, **no** documenta nada. Este es
  el documento de referencia real.

## 2. Stack y entorno

| Cosa | Valor |
|---|---|
| Framework | Flutter 3.35.7 (stable), Dart 3.9.2 |
| SDK | `>=3.0.0 <4.0.0` |
| Versión app | 0.2.0 (`pubspec.yaml`) |
| Dependencias | `supabase_flutter`, `intl`, `flutter_localizations` |
| Dev deps | `flutter_test`, `flutter_lints ^3.0.2` |
| Lint | `analysis_options.yaml` → `package:flutter_lints/flutter.yaml` (sin reglas propias) |
| Plataformas generadas | android, ios, linux, macos, web, windows (app de escritorio/móvil; sin lógica nativa propia) |

## 3. Cómo ejecutar y verificar

```powershell
flutter pub get
flutter analyze          # debe quedar limpio (flutter_lints)
flutter test             # toda la suite en test/
flutter run -d chrome --dart-define-from-file=env.json
```

`env.json` (ignorado por Git) contiene `SUPABASE_URL` y
`SUPABASE_PUBLISHABLE_KEY`. En producción se pasan con `--dart-define` o
`--dart-define-from-file`. **Nunca** se usa la clave secreta en el cliente.

**Despliegue web:** `vercel.json` usa `scripts/vercel_build.sh`, que compila con
`--dart-define` a partir de las variables del proyecto (incluida la
`VAPID_PUBLIC_KEY` opcional para Web Push). Los detalles (variables, protección
de despliegues y errores típicos) están en `DESPLIEGUE.md`. Si la compilación no
trae las claves, la app muestra una pantalla de aviso en vez de quedarse en
blanco.

**Regla de oro:** antes de dar por bueno un cambio, ejecuta `flutter analyze` y
`flutter test`. Si tocas lógica de dominio, **añade o ajusta tests** (ver §9).

La BD es **Supabase/Postgres** (online-first, sin caché local). Las migraciones
SQL viven en `supabase/migrations/` y se aplican desde el SQL Editor del
dashboard o con `supabase db push`. La app no crea tablas al arrancar.

## 4. Mapa de archivos

```
lib/
  main.dart              Arranque: Supabase.initialize, locale es y MaterialApp (temas claro/oscuro) con rutas.
  app_routes.dart        Rutas con nombre (`/`, `/login`, `/registro`, `/app`), redirecciones por sesión y URL de arranque.
  theme.dart             Paleta de marca (AppColors), tipografías (AppFonts), propuestas de tema (AppPalettes), selector y `setLegacyMode`.
  legacy/                Interfaz anterior al rediseño: tema y paletas (LegacyPalettes), cabecera de Inicio y portada.
  models.dart            Dominio: formatMeasure, kGroupImages, CrateType, Product, SpecialDay, Forecast(Result).
  schedule.dart          Calendario/horario del bar (apertura, día de servicio, retención).
  shifts.dart            Turnos: Floor, JobPosition, ShiftStatus, AppUser, Shift, ShiftPlanConfig y ShiftGenerator.
  establishments.dart   Establishment: local de la cuenta, rol en él y código de invitación.
  incidents.dart        Incidencias: IncidentCategory, IncidentStatus e Incident.
  orders.dart           Pedidos: Supplier, MeasureUnit, OrderStatus, OrderLine, PurchaseOrder y suggestedMeasure.
  export/               Exportación: `order_export.dart` (PDF/PNG de un pedido) y `file_export.dart` (descarga en web, compartir en el resto).
  tasks.dart            Tareas: TaskPriority, TaskStatus, TaskAssignee, BarTask y días de rutina.
  db.dart                Acceso a Supabase: singleton Db.i, vistas, RPC, Realtime y Auth.
  notifications.dart     Avisos: carga desde `notification`, campana, respaldo por Realtime, Web Push y detección de turnos/listas.
  notifications/         Modelo `AppNotice` (`notice.dart`), destino al tocar un aviso (`notice_navigation.dart`), puente web de Notification API y Push (`web_notifications_web.dart`) + versión vacía para el resto de plataformas.
  seed.dart              Catálogo inicial (initialProducts) en código (referencia histórica).
  prediction.dart        Predictor.forecast(): previsión en 2 pasos (base + temporada + margen).
  planner.dart           Planner.build(): monta cajas y reparte en viajes.
  product_entries.dart   buildProductEntries(): agrupa por grupo; buildProductSubgroups(): marcas dentro del alcohol.
  formats.dart           Fechas en español (larga, corta, mes) y `capitalize`.
  data/
    product_repository.dart Acceso a productos y cálculo del plan (PlanData).
    home_data.dart       Modelos de lectura de Inicio: HomeData y NightListSummary.
    home_repository.dart Carga en paralelo de los datos del panel de Inicio.
    consumption_stats.dart Periodos, agrupación y métricas del consumo (lógica pura).
    read_cache.dart      Caché de lecturas con invalidación por tabla.
    schedule_data.dart   ScheduleData: turnos del mes agrupados por fecha (byDate).
    schedule_repository.dart Carga en paralelo de turnos, usuarios y excepciones.
  screens/
    landing/             Portada pública (`/`, solo web): landing.dart, landing_content.dart (textos y secciones comunes con la legacy), landing_sections.dart, landing_demo.dart y crate_art.dart.
    home.dart            Navegación adaptativa (barra inferior o menú lateral) + IndexedStack; exporta home_tabs.dart.
    home/
      home_tabs.dart     HomeTab, visibleHomeTabs y modo de navegación por ancho.
      home_dashboard.dart Estado de Inicio: carga, refresco y acciones de planificación.
      admin_home_grid.dart Cuadrícula del administrador por prioridad (estrecho, medio y grande).
      home_content.dart  Composición responsive de tarjetas según rol y ancho.
      widgets/
        home_header.dart           Cabecera: saludo, estado del bar y calendario.
        maintenance_list_card.dart Aviso de lista para el puesto de mantenimiento.
        admin_tonight_card.dart    Turnos de la noche (admin).
        admin_planning_card.dart   Estado del mes, avisos y acciones (admin).
        admin_forecast_card.dart   Previsión de la próxima noche (admin).
        consumption_card.dart      Métricas de consumo por producto y periodo (admin).
        consumption_chart.dart     Gráfica de líneas propia (CustomPainter), colores y marcadores.
        consumption_product_dialog.dart Selector de productos a comparar.
        my_day_card.dart           Próximo turno y horas del empleado.
        employee_tonight_card.dart Equipo de la noche (empleado).
        incidents_card.dart        Resumen de incidencias.
        team_summary.dart          Métricas compartidas personas/áreas.
    registro.dart        "Lista": entrada de consumo de la noche + botón montar cajas.
    confirmar_lista.dart Pantalla intermedia: resumen del pedido y confirmación antes de guardar.
    turnos.dart          "Turnos": shell con TabBar perezoso (LazyTab); exporta turnos_tabs.dart y user_summary.dart.
    turnos/
      turnos_tabs.dart   TurnoTab y visibleTurnoTabs.
      schedule/schedule_tab.dart   Estado: mes/día, carga, generar, publicar y editar turnos.
  schedule/plan_config_dialog.dart Card de configuración previa a generar el mes.
      schedule/schedule_view.dart  Calendario, leyenda y composición responsive del horario.
      schedule/schedule_dates.dart nextOpenDay, firstOpenDay e initialSelectedDay (inyectables).
      schedule/day_card.dart       Turnos del día por planta y acciones de admin.
      schedule/day_actions.dart    Botones del día: añadir, publicar y generar.
      schedule/add_shift_dialog.dart   Añadir turnos: planta, horario y personas.
      schedule/shift_form_fields.dart  Planta, horarios rápidos y horas (alta y edición).
      schedule/shift_overlap.dart  Detección de solapes con la madrugada.
      schedule/user_option_list.dart Selector de personas con avisos de solape.
      schedule/shift_timeline.dart Línea temporal 16:00–04:00 con avatares.
      schedule/shift_dialog.dart   Edición de un turno.
      users/users_tab.dart         Listado de usuarios y activación.
      users/user_form_dialog.dart  Alta/edición de usuario.
      users/user_info_dialog.dart  Ficha pública para empleados.
      users/user_summary.dart      employeeUserSummary.
      positions/positions_tab.dart Catálogo fijo de puestos y plantas del local (admin).
    plan.dart            Pantalla "Montar cajas" (compartida por Lista y Calendario).
    cuenta.dart          "Cuenta": datos del usuario, foto de perfil, paleta y contraseña.
    incidents.dart       "Incidencias": listado, filtros, alta/edición y cambio de estado.
    tasks.dart           "Tareas": listado, filtros, alta/edición y cambio de estado.
    establishment.dart   Establecimientos: pantalla para crear, unirse o elegir, y tarjeta de Cuenta.
    forced_password.dart Bloqueo hasta cambiar la contraseña temporal.
    admin/
      admin.dart         "Admin": pestañas Calendario, Inventario, Pedidos e Incidencias.
      orders/            "Pedidos": listado, editor, recepción con checklist, proveedores y unidades de medida.
      calendario.dart    "Calendario": mes, días trabajados, excepciones, detalle del día y previsión.
      inventario.dart    "Inventario": catálogo con stock general o propio de una planta (selector), alta/edición, ajuste manual y eliminación desde el menú de kebab.
      product_form_dialog.dart Diálogo y carga de opciones para alta/edición de producto.
    venue_setup.dart     Configuración del local (Admin → Configuración y Cuenta → Configurar local).
  widgets/
    app_ui.dart          Componentes compartidos: AppSectionCard, MutedText, WarningLine, AppErrorState, AppStatsRow, snack y confirmación.
    shift_ui.dart        floorIcon, ShiftStatusChip y FloorShiftTabs (pestañas por planta).
    user_avatar.dart     Avatar compartido: foto de Storage o inicial de respaldo.
    notification_bell.dart Campana de Inicio: badge de no leídos, listado persistente y permiso del navegador / Web Push.
    month_calendar.dart  Calendario mensual reutilizable.
    category_tabs.dart   Pestañas por categoría (reutilizado en Lista e Inventario).
  img/                   Imágenes de productos/grupos referenciadas por ruta (assets).
supabase/
  config.toml            Configuración de Supabase CLI (auth local sin confirmación).
  migrations/            Esquema, RLS/grants y RPC, en orden de timestamp.
  seed_catalog.sql       Catálogo inicial de ejemplo (productos y stock), idempotente.
  functions/admin-users/ Edge Function que crea/edita cuentas con la clave secreta.
  functions/send-push/   Edge Function que envía por Web Push un aviso insertado.
scripts/
  migrate_sqlite.py      Exporta la SQLite antigua e importa en Supabase (export/push/verify).
  vercel_build.sh        Compila web pasando Supabase y la VAPID pública (Web Push).
web/
  push/push-sw.js        Service worker de Web Push (ámbito `/push/`, separado del de Flutter).
vercel.json              Build de Vercel → scripts/vercel_build.sh, salida build/web.
DESPLIEGUE.md            Puesta en marcha web (Vercel), variables y errores típicos.
test/                    Tests por módulo: models, planner, schedule, shifts, product_entries, etc.
```

## 5. Modelo de dominio (`models.dart`)

- **`CrateType`** = tipo de caja: `name` (en BD, columna `type`), `units` (uds/caja),
  `size`, `height`, `width`, `format`, `trip` (cajas de este tipo por viaje).
  Varios productos **comparten** el mismo tipo de caja.
- **`Product`** = producto del catálogo. Campos de lectura `category`, `groupName`,
  `subcategory` se rellenan desde el JOIN. Delega los atributos físicos en `box`
  (atajos: `unitsPerBox`, `size`, `height`, `width`, `format`, `crateName`, `tripCapacity`).
  - `groupName` es **obligatorio** (la categoría se deriva del grupo).
  - `deleted` es **borrado lógico** (`deleted_at`).
  - `validationError` centraliza las validaciones; úsalo antes de guardar.
  - `Product.fromRow(map)` construye desde la fila del JOIN de `Db.products()`.
- **`SpecialDay`** = excepción de calendario: `date` (`yyyy-MM-dd`), `open` (bool), `note`.
- **`Forecast`** = (producto, unidades previstas); `boxes` = techo de `units/unitsPerBox`.
- **`ForecastResult`** = items + `recentNights` + `seasonalYears` (metadatos para la UI).
- `formatMeasure(double)`: quita decimales innecesarios (`1.0 -> "1"`).
- `kGroupImages`: imágenes por nombre de grupo; si no está o el archivo falta, la UI
  muestra placeholder.

### Turnos (`shifts.dart`)
- **`VenueSetup`** (`venue_setup.dart`) = horario, plantas y logotipo del
  establecimiento activo. Llega con la cuenta (`own_profile_view.setup`),
  `AuthController` lo deja en `venueSetup` y de ahí leen `Floor` y `Schedule`.
  Ese valor **no llega a los isolates** de `compute`: pásale lo que necesite.
- **`Floor`** = planta del local. Es una clase, no un enum: `Floor.values` son
  las que están en uso, `Floor.main` la principal (la primera) y
  `Floor.withOwnStock` la que lleva stock propio. Se comparan por clave. Al
  pintar datos guardados o un desplegable usa `Floor.including(...)`, que añade
  las retiradas que aparezcan. `Floor.plantaBaja/karaoke/terraza` son solo los
  valores por defecto (y los de los tests): no los uses en la app.
- **`JobPosition`** = puesto habitual fijo: `camarero`, `manteni` o
  `bar_maintainer`. Manteni trabaja siempre en la planta principal
  (`AppUser.effectiveFloor`). `bar_maintainer` puede crear y gestionar tareas
  además del administrador.
- **`UserRole`** = permiso de acceso: `admin`, `employee` o `bar_maintainer`.
  No confundir con `JobPosition`; un bar_maintainer puede tenerlo como puesto,
  como rol de acceso o ambos.
- **`AppUser`** = nombre, `floor` (planta habitual), `jobPosition` (puesto
  habitual, puede faltar al registrarse), un único `role`, `active` (baja
  lógica), `opener` (puede abrir el bar o su planta), `mustChangePassword`
  (contraseña temporal) y `workingDays` (días de la semana en que puede
  trabajar; vacío = cualquiera, solo se usa al generar el horario).
  `AppUser.isMaintenance` es `jobPosition == JobPosition.manteni` y
  `effectiveFloor` fuerza `Floor.main` en ese caso. `canManageTasks` es
  `role == admin || isBarMaintainer`.
- **`Shift`** = turno de una noche: `date` (día de servicio `yyyy-MM-dd`),
  empleado, `position`/`positionName` (puesto del turno, editable), `floor`
  (planta donde se trabaja, editable), `startMin`/`endMin` (minutos desde
  medianoche; si `endMin < startMin` termina al día siguiente), `breakMin`,
  `status` y `note`.
- `shiftDurationMinutes`, `breakMinutesFor` y `workedMinutesFor` centralizan la
  duración, el descanso y las horas efectivas.
- **`ShiftPlanConfig`** = estructura con la que se genera el mes: días
  (`weekdays`), horas de los tramos (`openingStart`, `openingEnd`, `closingEnd`),
  `allowFullShifts`, `lateFloors` y los mínimos cambiados (`minimums`; el resto
  salen de `Floor.minimums`). `ShiftPlanConfig.forVenue()` usa el horario del
  local; el constructor, el histórico. `validationError` explica por qué no se puede
  generar con esa combinación.
- `ShiftGenerator.generateMonth(month, employees, specialDays, config)` reparte
  los turnos (ver §7).

## 6. Base de datos (`db.dart` + `supabase/`)

### 6.1 Acceso
- **Singleton `Db.i`**. Nunca instancies `Db`. La API pública imita la antigua
  capa SQLite para no tocar las pantallas.
- `Db.i.version` es un `ValueNotifier<int>` que se incrementa en **cada escritura**
  y en cada evento de **Realtime** (`_changed()`). Las pantallas se suscriben
  para recargar (§8).
- `Db.i.connectRealtime()` se llama al restaurar/iniciar sesión y abre un canal
  con `postgres_changes` sobre las tablas de la UI; `logout()` lo cierra.
  Si `notification` está disponible, el canal escucha sus INSERT y los pasa a
  `NotificationsController.i.handleNotificationChange`; si la migración 0026
  aún no está aplicada, cae al respaldo con eventos de `shift` y `night`
  (`handleShiftChange`/`handleNightChange`, §8).
- Errores de PostgREST se traducen a mensajes en español con `_friendly`
  (permisos, duplicados, clave foránea, etc.).

### 6.2 Esquema (Postgres, `supabase/migrations`)
La mayoría de tablas usan inglés singular: `category`, `box_type`,
`product_group`, `subcategory`, `product`, `night`, `consumption`,
`special_day`, `floor`, `job_position`, `profiles`, `shift`, `incident`.
Las tareas usan `tasks` (plural, por compatibilidad con el requisito) y su
tabla puente N:M `task_assignment`.

**Establecimientos (migración 0031).** `establishment` es un local (`owner_id`,
`join_code`, `active`) y `establishment_member` une personas y locales con su
`role`, `floor`, `job_position`, `opener`, `working_days` y `active`. Una cuenta
puede estar en varios. `profiles` guarda solo la persona y
`active_establishment_id`, el local que usa ahora (el mismo en todos sus
dispositivos). El resto de tablas de datos llevan `establishment_id`.

**Configuración del local (migración 0032).** `establishment` guarda
`open_weekdays`, `open_min`, `change_min`, `close_min`, `day_start_min` (antes
de esa hora, todo es de la jornada anterior) y `logo_path` (bucket `logos`, o
`asset:` si va dentro de la app). `floor` son sus plantas. La migración 0033
añade sus normas (`VenueRules`): descansos (`break_*`), `allow_full_shifts`,
`forecast_margin`, `low_stock_boxes` y `position_names`. Todo se cambia con
`save_establishment_config(setup)` y `set_establishment_logo(path)`; no hay
escritura directa. Una norma nueva de un local va aquí, no como constante.

Al añadir una tabla o una RPC:
- Tabla: `establishment_id` NOT NULL con `default current_establishment_id()`,
  política RLS que lo compare y claves foráneas compuestas
  `(establishment_id, x_id)`. **Sustituye** la FK simple, no la dupliques:
  PostgREST deja de resolver los `select` anidados si hay dos.
- RPC `security definer`: se salta la RLS, así que **filtra siempre** por
  `current_establishment_id()`, también al buscar por `id`.
- Trigger de avisos: usa el `establishment_id` de la fila, no el de la sesión.

- Los ids siguen siendo `bigint` (`generated by default as identity`) para no
  cambiar los modelos de Dart. `profiles` añade `auth_id uuid` → `auth.users`.
- **Vistas planas** (`security_invoker = true`) que reproducen las columnas que
  esperan los `fromRow`: `product_view`, `product_group_view`,
  `subcategory_view`, `user_view`, `incident_view`.
- `product` guarda referencias: `box_id`, `group_id`, `subcategory_id`, `image`,
  `deleted_at` (borrado lógico) y dos contadores de botellines:
  `unit_in_stock` (stock general) y `unit_in_terrace_stock` (stock de la planta con
  `floor.own_stock`; el nombre viene de la terraza).
- Las **botellas de alcohol** son productos con un `box_type` marcado con
  `is_bottle` («Botella», 1 ud/caja). Se guardan en la categoría `Alcohol`: el
  **grupo** es el tipo de bebida (`Ron`, `Whisky`, `Ginebra`, `Vodka`, `Licor`,
  `Tequila`, `Brandy`) y la **subcategoría** es la marca (`Havana Club`,
  `Barceló`, `Brugal`, `Johnnie Walker`…). Se cuentan y descuentan como
  cualquier producto en Lista e Inventario, pero `Planner` y `Predictor` las
  ignoran: no generan cajas, viajes ni previsión.
- `consumption` = una fila por (noche, producto); `night` marca qué noches y
  plantas existen. Cada `night` tiene `floor` y UNIQUE(`date`,`floor`): una lista independiente por planta y
  noche. UNIQUE(`night_id`,`product_id`), `quantity >= 0`.
- `floor` (clave primaria `establishment_id`, `key`) son las plantas de cada
  local: nombre, abreviatura, icono, orden, `own_stock` (una como mucho),
  `late_weekdays` y personas mínimas. Con historial no se borran, se retiran
  (`active = false`). `shift`, `night`, `incident`, `purchase_order` y
  `establishment_member` las referencian con FK compuesta. `job_position`
  (`camarero`, `manteni`…) es un catálogo fijo común a todos los locales;
  `establishment_member.job_position` es nullable con FK a
  `job_position.key`. El trigger `enforce_maintenance_floor` pone la
  planta principal (`main_floor`) si el puesto es `manteni` o no hay planta. `establishment_member`
  guarda además `opener` y `working_days` (`"5,6"`; vacío = cualquiera), y
  `profiles`,
  `must_change_password` y `avatar_path` (ruta del objeto en el bucket
  `avatars` de Storage; `null` = sin foto).
- `shift` referencia `establishment_member`, guarda `floor`, `position` (FK a
  `job_position.key`) y `position_name` (copia visible del puesto). La migración
  `20261119000100` retira UNIQUE(`user_id`, `date`) para permitir varios turnos
  no solapados de la misma persona en una noche (por ejemplo, 17:00–20:00 y
  21:00–03:00); la app valida los solapes. Estados: `borrador`, `publicado`,
  `confirmado`. La migración `20261124000100` sustituye `job_role` por estos
  catálogos y recrea `user_view` con `floor`, `job_position` y
  `job_position_name`.
- `incident` = incidencia declarada por un usuario (`user_id` obligatorio, 1:N)
  en una planta, con `category` (`electrodomestico`, `electricidad`,
  `fontaneria`, `mobiliario`, `limpieza`, `stock`, `otro`), `title`,
  `description` y `status` (`abierta`, `en_proceso`, `resuelta`).
  `resolved_at` se rellena al resolverla y se limpia si se reabre.
- `tasks` = tarea con `title`, `details`, `is_routine`, `routine_days` (días
  de la semana "1,3,5"; vacío si no es rutinaria), `role_key` (FK a
  `job_position`: bar_maintainer, camarero, manteni…), `priority`
  (`baja`, `normal`, `alta`), `status` (`pendiente`, `en_proceso`,
  `completada`), `due_date`, `created_by` y `completed_at`.
- `task_assignment` = tabla puente N:M entre `tasks` y `profiles`. Una tarea
  puede asignarse a varias personas y una persona puede tener varias tareas.
- `supplier`, `measure_unit`, `purchase_order` y `purchase_order_line`
  (migración 0029) = pedidos a proveedores. `measure_unit.factor` es la
  conversión: unidades de inventario que contiene cada unidad de medida. Las
  líneas copian nombre del producto, unidad y factor, así que editar o borrar
  una unidad no cambia los pedidos hechos. Estados: `pendiente`, `confirmado`,
  `recibido`; `parent_id` enlaza el pedido creado con lo que faltó. `floor`
  (migración 0030) es la planta del pedido; `null` = todo el local.
- El alta de un usuario en `auth.users` crea su fila en `profiles` con el
  trigger `handle_new_user`.

### 6.3 Seguridad (RLS + grants)
- `anon` no tiene permisos; todo exige sesión `authenticated`. No basta con
  RLS: también hay `GRANT` explícitos (Postgres comprueba privilegios antes).
- Todo se limita al establecimiento activo. `is_admin()` e
  `is_bar_maintainer()` responden por ese local, no de forma global.
- Lectura: todo el equipo. Escritura directa de catálogo,
  excepciones y turnos: solo `is_admin()`.
- `night` y `consumption` solo se escriben por RPC (`save_night`).
- `incident` es de lectura para todo el equipo; las altas, ediciones y borrados
  pasan por `save_incident`/`delete_incident`, que fijan el autor y comprueban
  que solo el admin cambie el estado o toque incidencias ajenas.
- `tasks` y `task_assignment` son de lectura para todo el equipo. La escritura
  directa está revocada: crear/editar/borrar pasa por RPC, que solo permite
  administradores y bar_maintainers. El cambio de estado también lo puede
  hacer una persona asignada.
- Pedidos, proveedores y unidades de medida: solo `is_admin()`, también para
  leer. Los pedidos se escriben únicamente por RPC.
- `current_profile_id()` e `is_admin()` son `security definer` con
  `search_path = public`.
- Turnos: el empleado solo ve `publicado`/`confirmado`; el admin ve borradores.
- Fotos de perfil: bucket público `avatars` (2 MB; JPEG/PNG/WebP). La RLS de
  `storage.objects` solo permite listar y escribir en la carpeta
  `<auth.uid()>/`, también a los administradores. La ruta se guarda en
  `profiles.avatar_path`, no la URL completa.

### 6.4 RPC y Edge Function
- `my_establishments`, `create_establishment`, `join_establishment`,
  `set_active_establishment`, `rename_establishment` y `regenerate_join_code`:
  locales de la cuenta. Crear incluye categorías, cajas y unidades de medida
  básicas (el formulario de producto solo deja elegir las que existen). El
  código solo lo ven los administradores y no readmite a quien está de baja.
- `save_product`, `set_group_image`: catálogo + upsert de categoría/grupo/
  subcategoría/caja en una transacción. `save_product` solo fija el stock al
  crear el producto; al editar lo conserva.
- `adjust_product_stock(product_id, delta)`: ajuste manual del stock general
  (solo admin).
- `adjust_product_terrace_stock(product_id, delta)`: igual, pero para el stock
  propio de una planta (`product.unit_in_terrace_stock`), que arranca en 0 y se
  carga o corrige desde Inventario.
- `save_night(date, floor, items)`: sustituye la lista de esa noche y planta y
  descuenta del stock solo la diferencia respecto a la lista anterior. La
  planta con `own_stock` mueve `unit_in_terrace_stock` y deja el general
  intacto; las demás mueven `unit_in_stock`. Las botellas
  de alcohol se guardan y descuentan igual que el resto de productos. Si el
  stock disponible no cubre la nueva lista, la RPC falla con «Stock insuficiente
  para …» / «Stock insuficiente en Terraza para …» y no se guarda nada.
- `finalize_night(date, floor)`: marca `night.finalized_at` para que la Lista
  deje de precargar esa jornada. No borra consumo ni mueve stock; `save_night`
  vuelve a poner `finalized_at = null` al guardar una lista nueva.
- `save_incident(id, floor, category, title, description, status)` y
  `delete_incident(id)`: incidencias. Al crear fijan el autor a la sesión; el
  autor solo puede editar/borrar las suyas mientras estén abiertas y el admin
  puede editar cualquiera y cambiar el estado.
- `save_task(...)`, `set_task_status(id, status)` y `delete_task(id)`: tareas.
  `save_task` valida que quien escribe sea admin o bar_maintainer, que el rol
  destinatario exista y que cada persona asignada tenga ese puesto; sustituye
  las asignaciones de forma atómica. `set_task_status` permite a las personas
  asignadas marcar avance.
- `replace_month_shifts`, `publish_month`, `publish_day`, `confirm_my_shift`:
  turnos. `publish_day` publica solo los borradores de una fecha concreta.
- `save_purchase_order`, `confirm_purchase_order`, `delete_purchase_order`,
  `set_purchase_order_received` y `finalize_purchase_order`: pedidos. Guardar
  solo vale en `pendiente` y recibir solo en `confirmado`; un pedido recibido no
  se borra. `finalize_purchase_order` suma lo recibido a `unit_in_stock` (o a
  `unit_in_terrace_stock` si el pedido es de la terraza) si `p_add_stock`, crea en la misma transacción un pedido `pendiente` con las
  líneas sin marcar y devuelve su id (`null` si llegó todo).
- `update_own_profile`, `mark_password_changed`, `set_own_avatar`: perfil
  propio. `set_own_avatar` valida que la ruta empiece por `auth.uid()`.
- `reset_sequences`, `purge_old_data`: solo `service_role` (importación y
  mantenimiento).
- **`admin-users`** (Edge Function): crear/editar/desactivar cuentas del local
  activo. No deja cambiar nombre, email ni contraseña de quien es dueño de un
  local o está en varios, y la baja solo afecta a ese equipo. Comprueba
  que quien llama es admin activo y usa la clave secreta, que nunca sale del
  servidor. La contraseña temporal es obligatoria: la escribe el administrador.

### 6.5 Autenticación
- `authenticate()` = `signInWithPassword` + perfil por `auth_id`; si el perfil
  no existe o está inactivo, cierra la sesión.
- `registerUser()` = `signUp`; requiere que la confirmación por email esté
  desactivada (los correos `@favorita.local` no reciben nada).
- `AppUser.mustChangePassword` bloquea la app con `ForcedPasswordScreen` hasta
  llamar a `setPassword()` + `mark_password_changed`.
- `changePassword()` desde Cuenta reautentica con la contraseña actual.

### 6.6 Importación desde SQLite
`scripts/migrate_sqlite.py`:
1. `export --db privado/stock_bar.db` → JSON (sin red).
2. `push --establishment <id>` con `SUPABASE_URL` + `SUPABASE_SECRET_KEY` en el entorno: crea las
   cuentas de Auth, actualiza `profiles`, inserta el resto y reajusta secuencias.
3. `verify` → conteos por tabla.

La clave secreta **nunca** se escribe en el repo ni se pasa por el chat.

Si no hay base antigua, `supabase/seed_catalog.sql` carga el catálogo de ejemplo
(41 productos con stock) desde el SQL Editor. Es idempotente y no pisa productos
existentes.

## 7. Reglas de negocio

### Calendario (`schedule.dart`)
- Días y horas de `venueSetup` (minutos desde medianoche). Por defecto, viernes
  y sábado de 16:00 a 04:00, con cambio de jornada a las 16:00. Puede cerrar el
  mismo día o de madrugada: usa `isOpenNow`, `nextService` y `serviceDay`.
- `serviceDay(now)`: la noche empieza a las 16:00 → a las 03:00 sigue siendo "ayer".
- `isOpen(d, special)`: las excepciones (`SpecialDay`) mandan sobre el calendario.
- `nextOpen(from, special)`, `fmt` (`yyyy-MM-dd`), `retentionLimit` (hoy − 2 años).
- `Schedule.peakMin` es el cambio de turno: desde ahí hay más gente y personal.

### Previsión (`prediction.dart`, `Predictor.forecast(target)`)
1. **Base**: media ponderada de las últimas 8 noches comparables (`maxNights=8`,
   decaimiento `decay=0.85`; si el objetivo es un día habitual de apertura, solo las de ese día; si no hay, cualquiera).
2. **Temporada**: factor que compara la época del objetivo con la época de las noches
   base en años anteriores (±21 días, mínimo 2 noches por ventana, ratio acotado a [0.5, 2.0]).
3. **Margen** de seguridad del local (`forecastMargin`, 10 % por defecto), redondeo hacia arriba.
Devuelve items ordenados de mayor a menor. Ampliaciones futuras previstas:
eventos, meteorología, stock sobrante.

En la UI, `Predictor.forecast` se usa en el panel de Inicio del administrador y
en el detalle del día del Calendario: al seleccionar un día abierto, desde hoy
en adelante y sin lista guardada, se muestra la previsión y el botón para
montar cajas según ella.

### Montaje de cajas (`planner.dart`, `Planner.build`)
- Las **botellas de alcohol** (`Product.isBottle`) se ignoran: no generan cajas
  ni viajes. `Predictor.calculate` también las excluye de la previsión.
- 0) **Cajas dedicadas** (un solo producto): las pedidas en `fullBoxes` y, si
  `preferFull`, las que salen de dividir por `unitsPerBox`.
- 1) El resto se **mezcla** rellenando primero los huecos de las cajas ya
  abiertas. Un botellín cabe en cualquier caja de su mismo `size` o mayor, así
  que una caja de cerveza a medio llenar se completa con refrescos u otras
  bebidas compatibles. Las cajas se procesan de mayor a menor tamaño para que
  los botellines pequeños aprovechen los huecos de las grandes; si no caben, se
  abre una caja nueva del tipo del producto.
- 2) Cada tipo de caja ocupa `1/N` del carro (N = `tripCapacity` de ese tipo). La
  capacidad del carro = **mcm** de esos N; el coste de una caja = `carro / N`.
  Reparto en viajes por **first-fit decreasing**.

### Turnos (`shifts.dart`, `ShiftGenerator`)
- La estructura del mes la define **`ShiftPlanConfig`**, que se edita en la card
  previa a generar (`screens/turnos/schedule/plan_config_dialog.dart`, abierta
  desde Inicio y Horario). La card tiene su propio botón «Generar horario»; la
  configuración se recuerda en memoria durante la sesión
  (`shiftPlanConfigNotifier`) y vuelve a los valores por defecto al reiniciar.
- **Días**: `weekdays` (1 = lunes .. 7 = domingo). Por defecto **viernes y
  sábado**. Se respetan los cierres de `SpecialDay` (`open=false`); las aperturas
  extra no se generan. El calendario, `schedule_dates` y `prediction` siguen
  usando `Schedule.openWeekdays`, así que generar otros días no cambia el día
  inicial del calendario.
- **Tramos**: `openingStart`, `openingEnd` y `closingEnd`, por defecto los del
  local. Si `closingEnd < openingEnd`, el segundo tramo termina al día
  siguiente. Se generan tres tipos de turno: apertura (`openingStart`–`openingEnd`),
  segundo (`openingEnd`–`closingEnd`) y completo (`openingStart`–`closingEnd`)
  cuando hace falta cubrir ambos tramos. El generador crea un turno por empleado
  y noche (no crea turnos partidos). La asignación manual desde Horario sí
  permite que una misma persona tenga varios turnos en la noche si no se solapan.
- **Descanso** según `VenueRules`. Por defecto, solo si se entra antes del
  cambio de turno del local: >8 h → 40 min; >6 h → 25 min. Se guarda en `shift.break_min` y no se cuenta como trabajado.
- **Plantas que entran más tarde**: con `lateFloors` (activo por defecto), una
  planta empieza directamente en el segundo tramo (`openingEnd`) los días de su
  `lateWeekdays` (la terraza de La Favorita, los viernes).
- **Mínimos de cobertura**: `FloorMinimums(open, peak)` de cada planta, que se
  pueden cambiar para un horario concreto con `minimums`. Un turno
  completo cuenta para los dos tramos. Si faltan empleados, se programa a todos
  los disponibles y la planta puede quedar incompleta.
- **Turnos completos**: `allowFullShifts` (activo por defecto). Si se desactiva,
  nunca se genera el turno completo; con una sola persona disponible en una
  planta se le pone en la apertura si puede abrir y, si no, en el segundo turno.
- **Validación**: `ShiftPlanConfig.validationError` impide generar (lista de
  días vacía, horas repetidas o fuera de orden; ver `shiftOrderError`). El botón «Generar horario» queda deshabilitado y
  `ShiftGenerator.generateMonth` devuelve una lista vacía.
- **Planta y puesto**: el generador agrupa a cada empleado por su planta
  habitual (`AppUser.effectiveFloor`, que fuerza la principal para `manteni`) y
  copia su puesto habitual a `shift.position`/`shift.position_name`. La nota del
  puesto ya no se copia al turno. Planta y puesto del turno se pueden cambiar
  después desde el diálogo de edición.
- **Equidad por planta**: dentro de cada `Floor` se ordenan los empleados por
  horas acumuladas del mes y los turnos más largos (completo > segundo >
  apertura) van a quien lleva menos. Si una planta tiene una sola persona, esa
  persona cubre la noche completa (o el segundo tramo si ese día la
  planta entra más tarde) para no dejar la planta vacía. La equidad
  global no se fuerza entre plantas con distinto número de personas.
- **Disponibilidad**: un empleado solo entra en un día si `workingDays` está
  vacío o contiene el día de la semana de esa fecha.
- **Apertura solo con `opener`**: los turnos que empiezan en `openingStart`
  (apertura y completo) solo se asignan a empleados con `opener = true`. Los
  no-openers van siempre al segundo turno. Si una planta no tiene ningún opener
  disponible esa noche, **no se programa** (el hueco queda visible en el
  calendario); en una planta que ese día abre en `openingEnd` basta con
  que haya un opener entre el personal programado.
- `ShiftGenerator` usa el **día de servicio** (`Schedule.fmt`) y recorre el mes
  por componentes, no con `Duration(days: 1)`, para no perder el último día en
  los cambios de hora oficial.
- Regenerar un mes **sustituye** todos sus turnos (incluidos cambios manuales);
  la card avisa antes de confirmar. Publicar pasa los borradores a `publicado`
  y puede hacerse para todo el mes o solo para el día seleccionado; confirmar es
  por turno.
- **Generar día** (`ShiftGenerator.generateDay`) reutiliza la lógica diaria y
  sustituye solo los turnos de esa fecha con la RPC `replace_day_shifts`. Ignora
  `weekdays` porque la fecha se elige explícitamente; el botón vive en el panel
  del día y solo aparece para administradores en días abiertos.
- **Excepciones abiertas**: si `SpecialDay.open = true`, toda la plantilla
  disponible puede trabajar ese día sin mirar `AppUser.workingDays`. Los cierres
  siguen impidiendo generar.
- **Inicio del turno del día** (`DayShiftStart`): la hora de entrada más
  temprana se calcula desde los turnos reales, así que refleja tanto la
  generación automática como las ediciones manuales. `DayStartLine` muestra esa
  hora junto a las personas que entran a ella y `ShiftTimeline` empieza su eje
  en ese minuto (`serviceAxisMinute`, corte al mediodía).

### Retención
`purgeOld()` (llamado en `main`) borra consumo/noches/excepciones/turnos
anteriores a hoy − 2 años (`Schedule.retentionYears`).

### Agrupación para la UI (`product_entries.dart`)
- Un grupo se despliega **solo si tiene ≥2 productos**; si no, va suelto.
- Todos los productos se agrupan por su **grupo de producto** (`groupName`):
  refrescos por marca comercial, alcohol por tipo (Ron, Whisky…).
- **Botellas de alcohol**: dentro del tipo, `buildProductSubgroups` separa las
  botellas por **marca** (`subcategory`) en secciones; las que no tienen marca
  van al final, sin cabecera. La misma marca en tipos distintos nunca se mezcla
  porque el tipo es el grupo exterior.
- Etiqueta de variante = **siempre el nombre del producto** (la subcategoría ya
  no se usa como título).
- Orden: alfabético por el nombre visible (grupo o producto), sin distinguir
  mayúsculas ni tildes. Grupos y sueltos van entremezclados; las variantes de un
  grupo se ordenan por su etiqueta con el mismo criterio.
- En los grupos de botellas el subtítulo dice «N botellas · M marcas» y la
  imagen sale de la imagen del tipo o, si no hay, de la primera botella.

## 8. UI y patrones (`screens/`, `widgets/`)

- **Escritorio amplio** (`AppBreakpoints.wideMin = 1440`): a partir de este
  ancho de ventana (`context.isWideLayout`) las vistas operativas aprovechan el
  espacio extra sin cambiar móvil/tablet: el ancho máximo sube a
  `wideContentMaxWidth` (1640), Inventario usa rejilla de 2–3 columnas, Tareas
  e Incidencias pasan a panel lateral de filtros/resumen con tarjetas en dos
  columnas, Listas reparte las plantas en dos columnas, Registro mueve el
  resumen y las acciones a un panel lateral fijo, Horario y Calendario fijan
  el detalle del día a 520 px y Inicio integra `IncidentsCard` dentro de sus
  columnas en lugar de dejarla debajo. Por debajo de 1440 se conservan los
  layouts anteriores.
- **Configuración del local** (`VenueSetupScreen`): reparte sus tarjetas en
  columnas según el ancho útil: una (máx. 640), dos desde `twoColumnContent`
  (900) y tres desde `threeColumnContent` (1280). Cada tarjeta lleva una
  `GlobalKey` para conservar el foco al redimensionar. La barra inferior dice
  qué tarjetas tienen cambios sin guardar o qué impide guardar; lo que se guarda
  aparte (logotipo, cajas y unidades) lleva la etiqueta «Se guarda al momento».
- **Logotipo en la cabecera**: si el menú lateral ya lo muestra
  (`AppVenueInSidebar.of(context)`), Admin pone su título en vez de repetirlo.
- **Navegación**: `HomeScreen` con `IndexedStack` y una navegación adaptativa
  (`homeNavigationMode`): en **web** siempre es un **menú lateral a la izquierda**
  (`NavigationRail`), compacto en ventanas estrechas y extendido a partir de
  1080 px; en el resto de plataformas se usa `NavigationBar` en móvil y menú
  lateral cuando el ancho supera 840 px. Inicio es la primera pestaña; Lista,
  Turnos, Tareas y Cuenta son comunes. Admin agrupa Calendario, Inventario
  (catálogo y stock unificados) e Incidencias y solo aparece para
  `UserRole.admin`. En tablet y escritorio el
  Calendario de Admin usa dos columnas (mes y leyenda a la izquierda, detalle del
  día seleccionado y previsión a la derecha); en móvil se apila en una columna.
  La previsión está integrada en el detalle del día del Calendario: se muestra
  en días abiertos sin lista guardada y desde hoy en adelante. También se
  resume en el panel de Inicio del administrador.
- **Incidencias** (`screens/incidents.dart`): listado con filtros por planta,
  categoría y estado. Cualquier usuario puede declararlas desde Inicio o desde
  Admin → Incidencias; el autor edita/borra las suyas abiertas y el admin cambia
  el estado. Inicio muestra un resumen de las activas en `IncidentsCard`.
- **Tareas** (`screens/tasks.dart`): pestaña común. El administrador y los
  bar_maintainers ven todas, filtran por estado/rol y crean o editan tareas
  eligiendo rol destinatario (puesto) y una o varias personas de ese rol, con
  prioridad, fecha límite, rutina y días de la semana (L M X J V S D). El resto
  del equipo ve solo las suyas y puede cambiar su estado.
- **Inventario** (`screens/admin/inventario.dart`): catálogo. Si una planta
  lleva stock propio hay un selector **General / esa planta** que cambia tanto el
  stock que se muestra como el que se ajusta. El suyo es independiente: lo mueven
  su lista, sus pedidos y ese ajuste manual. Cada producto tiene un menú de kebab con **Editar
  producto**, **Editar stock** (diálogo por cajas/unidades o botellas) y
  **Eliminar producto**; el alta se hace con el botón `+`. Las botellas viven en
  la pestaña **Alcohol**, agrupadas por tipo (Ron, Whisky…) y con la marca como
  subcategoría; se muestran y ajustan como **botellas**, no como cajas.
- **Pedidos** (`screens/admin/orders/`): `orders_tab.dart` lista los pedidos por
  estado. El editor (`order_editor_screen.dart`) muestra todo el catálogo; en
  cada producto se elige la unidad de medida y luego la cantidad, y «Añadir lo
  consumido» propone cantidades (redondeadas hacia arriba) desde la última
  noche, 7 o 30 días. El pedido puede ser para una planta: el consumo se filtra
  por ella y, si lleva stock propio, se muestra y se suma el suyo. Se puede exportar a PDF o PNG sin guardar. «Recibir
  pedido» (`receive_order_screen.dart`) guarda cada marca al momento y, al
  finalizar, lo no marcado pasa a un pedido nuevo por confirmar. El PDF usa las
  fuentes estándar (solo Latin-1): pasa los textos por `pdfSafeText`.
  En móvil la interfaz se reduce a lo esencial: filtros en una línea, «+»
  flotante, tarjetas con una sola acción visible y el resto en menús ⋮; en el
  editor cada producto es una línea hasta que se añade.
- **Imagen «Happy Days Diner»** (`lib/style_guide_happy_days_diner.pdf`): rojo y
  crema de base, turquesa y mostaza de acento. Los contornos usan
  `ColorScheme.shadow` como tinta y `CartoonBorder`
  (`widgets/cartoon_border.dart`), que dibuja la sombra dura dentro del propio
  widget. Los adornos (`CheckerStrip`, `Sunburst`, `Starburst`, `RetroMascot`)
  están en `widgets/retro_art.dart`. Lilita One (titulares) solo tiene un peso:
  no le pongas `fontWeight`; Pacifico queda para frases cortas.
  La paleta `diner` usa solo los ocho colores de la guía, planos: no añadas
  tonos derivados (`lerp`, `alphaBlend`) ni hex nuevos. No tiene versión
  nocturna, así que se ve igual con el sistema en modo oscuro.
  El contorno negro queda para tarjetas y controles, no para lo de dentro. Los
  datos van en tono neutro y solo se colorea lo que pide atención; un único
  botón relleno por tarjeta y un único `AppSectionCard(prominent: true)` por
  pantalla. Cantidades con nombre: `formatCount` (`formats.dart`).
- **Modo legacy**: la app arranca siempre con la interfaz anterior al rediseño
  (la del commit `628e7b7`); se cambia en Cuenta con `LegacyModeTile`. No se
  guarda entre sesiones, igual que la paleta. El tema lleva la marca
  `AppUiMode`; los widgets la leen con `context.legacyUi` o `theme.legacyUi`.
  Las diferencias pequeñas se resuelven en el propio widget; lo que cambió por
  completo vive en `lib/legacy/`. Cada modo tiene sus paletas
  (`LegacyPalettes.all` / `AppPalettes.all`) y recuerda la última elegida. Al
  cambiar un widget compartido, comprueba los dos modos.
- **Gráfica de consumo**: `consumptionAxisMax` evita que un pico aislado aplaste
  la escala; el pico se dibuja recortado con su valor encima.
- **Paleta de colores** (`widgets/palette_picker.dart`): `PaletteTile` en Cuenta
  y `PaletteButton` para barras de acciones abren `showPalettePicker`, que
  actualiza `selectedPalette` (`theme.dart`).
- **Componentes compartidos**: `AppSectionCard`, `MutedText`, `WarningLine`,
  `AppErrorState`, `AppStatsRow`, `showAppSnack` y `showConfirmDialog` en
  `widgets/app_ui.dart`; `floorIcon`, `ShiftStatusChip` y `FloorShiftTabs` en
  `widgets/shift_ui.dart`; `UserAvatar` en `widgets/user_avatar.dart` (foto de
  Storage con la inicial como respaldo). Reutilízalos antes de crear otra
  variante local.
- **Inicio** (`screens/home/`): panel contextual por rol.
  `home_dashboard.dart` solo mantiene el `FutureBuilder`, el refresco y las
  acciones de generar/publicar; `home_content.dart` decide la composición
  responsive (dos columnas o apilado) y cada tarjeta vive en
  `screens/home/widgets/` (cabecera, mantenimiento, admin, empleado,
  incidencias y `TeamSummary` compartido). La carga está en
  `data/home_repository.dart` (`HomeRepository.i.load`), que lanza en paralelo
  las consultas independientes y devuelve un `HomeData` inmutable
  (`data/home_data.dart`) con los valores derivados (`shiftCounts`,
  `planningWarnings`, `publishedFocusShifts`…). El administrador ve turnos y personal
  de la noche, estado del mes, previsión y avisos, con acciones para
  generar/publicar. `AdminHomeGrid` coloca sus tarjetas por prioridad
  (noche e incidencias, previsión, planificación y, al final, consumo) según el ancho útil
  (`AppBreakpoints.dashboardMedium`/`dashboardLarge`). El empleado ve su próximo turno, sus horas, el equipo de la
  noche y avisos; los turnos en borrador no se muestran. Quien tiene el puesto
  de mantenimiento (`AppUser.isMaintenance`) ve además, destacada al principio,
  una tarjeta con la última lista guardada (`Db.latestNight()`): indica la
  fecha y la planta, resume productos/botellines y abre `PlanScreen` con los
  sueltos y las cajas completas reconstruidos.
  Los bar_maintainers (`AppUser.isBarMaintainer`) ven `MaintainerTasksCard`,
  que carga aparte el listado de tareas y muestra
  las rutinarias del día y las que tienen fecha límite hoy, con su estado,
  prioridad y personas asignadas; el botón «Ver tareas» cambia a la pestaña
  Tareas.
- **Avisos (campana + Web Push)**: `NotificationsController.i`
  (`lib/notifications.dart`) es un `ChangeNotifier` global de sesión.
  `AuthController` lo arranca al restaurar/iniciar sesión, llama a `refresh()`
  (carga los avisos guardados) y después abre Realtime; al cerrar sesión da de
  baja el dispositivo de Web Push y vacía la campana. Los avisos se crean en el
  servidor con triggers (migraciones 0026, 0027 y 0028) y se guardan en
  `notification` con la columna `notification_kind` como clave foránea al
  catálogo `notification_kind` (así los tipos se añaden con `insert` y no hay
  que reescribir un `check`). Hay triggers de turno publicado/modificado/
  cancelado/reasignado, lista confirmada, tarea asignada/urgente/completada,
  incidencia creada/resuelta, jornada finalizada y stock bajo/agotado
  (agrupado por operación y como máximo una vez al día). Siempre se excluye a
  quien provoca el aviso, y las RPC de regeneración de turnos
  (`replace_month_shifts`/`replace_day_shifts`) silencian las cancelaciones en
  masa. Los triggers de turno son de sentencia: todos los turnos que publica una
  misma operación (`publish_month`, `publish_day`) se agrupan en un único aviso
  por empleado, y el índice único `(user_id, tag)` con `on conflict do nothing`
  evita repetir avisos al volver a guardar la misma lista. La app acepta la
  columna antigua `kind` mientras se aplica 0028 y muestra cualquier tipo
  desconocido como `AppNoticeKind.other` con icono genérico. Al tocar un aviso
  en la campana (o al abrir un Web Push con la app cerrada), `NoticeTarget`
  (`lib/notifications/notice_navigation.dart`) lleva al destino usando el
  `jsonb` `data` del aviso: Turnos con el día seleccionado, la lista concreta
  abierta en `RegistroScreen`, Tareas/Incidencias resaltadas o Inventario (en
  solo lectura para mantenimiento). En Web Push el destino viaja como
  `?aviso=turnos&fecha=...`, `?aviso=lista&id=...`, `?aviso=tareas&id=...`,
  `?aviso=incidencias&id=...` o `?aviso=stock`; `HomeScreen` lo lee de la URL
  (también si Flutter la mueve al hash) y la limpia después. La notificación
  local del navegador reutiliza esa misma ruta (`noticeWebUrl`) al pincharla.
  `purge_old_notifications` borra los avisos de más de 60 días (programable con
  pg_cron). Realtime entrega los INSERT con RLS por destinatario; si la tabla no
  existe, `Db` registra el modo de respaldo sobre `shift`/`night` (con la
  ventana de 8 s de `Db.saveNight` para el guardado propio). Cada aviso se
  muestra en la campana y, con permiso, como notificación del navegador.
  `NotificationBell` (cabecera de Inicio) muestra el badge, abre el historial
  (marca leído en Supabase) y pide el permiso desde un gesto del usuario.
- **Web Push con la app cerrada**: al conceder el permiso, el cliente registra
  `web/push/push-sw.js` (ámbito `/push/`) y guarda endpoint + claves en
  `push_subscription` mediante la RPC `save_push_subscription` (reasigna el
  endpoint a la cuenta de la sesión en tablets compartidos). Un webhook de base
  de datos sobre `notification` llama a la Edge Function `send-push`, que relee
  el aviso, envía el push VAPID a los navegadores del destinatario, borra las
  suscripciones 404/410 y marca `pushed_at` para no repetir. La clave pública se
  inyecta con `--dart-define=VAPID_PUBLIC_KEY`; sin ella la app solo usa la
  campana y la Notification API mientras está abierta. Configuración completa en
  `supabase/README.md` §6.
- **Recarga reactiva y caché**: `Db.i` guarda las lecturas en memoria
  (`data/read_cache.dart`). Cada consulta declara sus tablas de dependencia y
  solo se descarta cuando una de ellas cambia; así, volver a una pestaña o
  cambiar de pantalla no repite las consultas. Cada pantalla se suscribe con
  `Db.i.watchTables({...}, _reload)`, que devuelve la función para cancelar la
  suscripción en `dispose`; ya no se usa `Db.i.version.addListener` directo.
  Una escritura sin tabla conocida invalida toda la caché, y al iniciar o cerrar
  sesión se vacía por completo (RLS puede devolver datos distintos). Las
  pestañas ya abiertas se mantienen vivas (`LazyTab` + keep-alive) para
  conservar estado y no repetir la primera carga. Las escrituras de `Db`
  indican las tablas afectadas (`_changed({'shift'})`); al añadir una consulta
  nueva, pásale su conjunto de tablas y añade esas tablas al `watchTables` de
  las pantallas que la usen. El callback de `setState` debe devolver `void`: usa
  cuerpo de bloque (`setState(() { _future = _load(); })`) y no una flecha que
  asigne el `Future`, porque Flutter lanza «setState() callback argument
  returned a Future».
- **Carga de datos**: siempre `FutureBuilder` con estados loading/error/vacío.
- **`CategoryTabs`**: genera las pestañas a partir de las categorías de los productos;
  recrea el `TabController` solo si cambian las categorías (evita la aserción de tabs).
- **`TurnosScreen`** (`screens/turnos.dart`): shell con `TabBar` perezoso
  (`LazyTab`) para Horario, Usuarios y Puestos (este último solo para
  administradores). La configuración de pestañas vive en
  `screens/turnos/turnos_tabs.dart` y se exporta desde el shell, igual que
  `employeeUserSummary`.
  - **Horario** (`screens/turnos/schedule/`): `schedule_tab.dart` mantiene el
    mes/día, la carga (`ScheduleRepository.loadMonth`) y las acciones
    (generar, publicar mes, publicar día, editar/borrar turno, confirmar el
    propio);
    `schedule_view.dart` compone el calendario y la línea temporal sin estado
    ni acceso a BD. `ScheduleData.byDate` agrupa los turnos por fecha una sola
    vez al cargar, así que cambiar de día no vuelve a recorrer la lista.
    `schedule_dates.dart` expone `nextOpenDay`, `firstOpenDay` e
    `initialSelectedDay` (con `now` inyectable) para poder probarlos.
    Un día seleccionado muestra sus turnos en pestañas por planta
    (`day_card.dart`) con una **línea temporal horizontal** de 16:00 a 04:00
    (`shift_timeline.dart`): cada fila es un horario exacto y reúne a todas las
    personas que lo comparten. La barra rotula solo su entrada y su salida (sin
    eje horario completo ni columna lateral) y lleva los avatares dentro; si no
    caben, pasan a otra línea y la fila crece en vertical. El admin toca un
    avatar para editarlo o borrarlo (`shift_dialog.dart`; mantener pulsado
    también borra, siempre con confirmación); el empleado toca su turno publicado para
    confirmarlo y no puede editar los de nadie. En tablet y escritorio el
    horario usa dos columnas independientes (calendario a la izquierda y turnos
    del día a la derecha); en móvil se apila en una sola columna. En escritorio
    amplio el detalle del día queda fijado a 520 px y el calendario ocupa el
    resto del ancho operativo.
    Las acciones del administrador se separan por alcance: **Generar mes** y
    **Publicar mes** van bajo el título del calendario (se destaca generar si
    el mes está vacío y publicar si hay borradores) y las del día
    (`day_actions.dart`) en su tarjeta: **Añadir turno**, **Publicar día** y
    **Generar/Regenerar día**. Publicar muestra el número de borradores y se
    desactiva cuando no queda ninguno.
    **Añadir turno** (`add_shift_dialog.dart`) reúne planta, horario y
    personas, y también funciona en un día abierto sin turnos. Los horarios
    rápidos (`shiftTimePresets`) son las franjas que ya hay en la planta y los
    tramos de `shiftPlanConfigNotifier`; el «+» al final de cada barra abre el
    mismo diálogo con esa franja elegida. Una franja no se guarda aparte: son
    los turnos agrupados por `(start_min, end_min)`, así que al borrar a su
    última persona desaparece.
    El diálogo muestra a todo el equipo activo y desactiva a quien ya tiene un
    turno que **se solapa** (`shift_overlap.dart`, con la madrugada en un eje
    continuo) y a manteni fuera de planta baja; se permite asignar a alguien
    que ese día tenga otro turno en horas distintas. Al editar, el solape solo
    se avisa. Los turnos nuevos se insertan con `Db.addShifts` y, al añadir a
    una franja ya publicada, nacen publicados.
  - **Usuarios** (`screens/turnos/users/`): el administrador ve email, puesto
    con planta, días y apertura, y puede editar (`user_form_dialog.dart`) y
    activar/desactivar; el empleado solo ve nombre, rol de acceso, puesto y
    estado (`employeeUserSummary`), y una ficha de solo lectura
    (`user_info_dialog.dart`).
  - **Puestos** (`screens/turnos/roles/`): catálogo por planta con alta/edición
    (`role_dialog.dart`); los `StateError` de la BD se muestran tal cual.
- **Formulario de producto** (`_ProductDialog`): categoría, grupo, subcategoría y tipo
  de caja son **desplegables** de valores existentes en BD. Los botones «+» junto a
  grupo y subcategoría permiten crear un grupo o una subcategoría nuevos
  (`_NameDialog`); el valor se inserta al guardar el producto porque `save_product`
  hace upsert del grupo y la subcategoría. Los números describen la caja
  seleccionada, **compartida** por todos los productos de ese tipo. Si la
  categoría es **«Alcohol»**, el tipo de caja se fija a «Botella» (1 ud) y los
  campos de la caja quedan deshabilitados; al salir de esa categoría se elige
  otra caja automáticamente.
  El diálogo es dueño de sus `TextEditingController` y los destruye en `dispose`
  (no destruirlos antes de que el diálogo se desmonte: provocaba `_dependents.isEmpty`).
- **Lista por planta** (`screens/registro.dart`): un selector `Planta` permite
  crear o consultar la lista de cada planta para la fecha de
  servicio elegida. Al cambiar de planta se carga su lista guardada (o una
  lista vacía) y al guardar se sustituye solo la de esa planta. La RPC descuenta
  del stock solo la diferencia respecto a la lista anterior; si falta stock, el
  guardado falla y no se modifica nada. En móvil (<600 px) los controles de
  fecha, planta y modo de vista son tarjetas compactas de 44 px con el icono y
  el dato apilados (la fecha en dos líneas, la planta con `Floor.short`), dentro
  de la cabecera a la altura del título (`AppPageHeader.inlineActions`). Las
  **botellas de alcohol** se muestran con su propia etiqueta («Botellas») y se
  guardan como unidades sueltas, igual que cualquier producto de 1 ud/caja.

  Las cantidades están **limitadas por el stock de la planta**: el máximo de
  unidades de un producto es su stock (el general o el propio de la planta) más lo que ya consumía la lista guardada de esa misma noche, porque
  la RPC devuelve ese consumo antes de descontar la lista nueva
  (`Product.maxUnitsForFloor`). El subtítulo muestra «Máx. N»; los productos sin
  stock aparecen atenuados con «Sin stock» y sin controles, y un grupo se
  desactiva solo si ninguna de sus variantes tiene unidades. Los botones «+» se
  bloquean al alcanzar el máximo y, si el stock cambió desde otra sesión, el
  guardado avisa y no envía cantidades por encima de lo disponible.

  La acción «Guardar y montar cajas» de la barra inferior también se reduce a un
  botón compacto de 40 px con el color primario (icono y «Guardar», 128 px de
  ancho mínimo) a la derecha del resumen, nunca a todo el ancho. En tablet y escritorio se mantienen los controles y el botón
  anchos; en escritorio amplio (≥1440 px) la barra inferior se sustituye por un
  panel lateral fijo con el resumen de productos/cajas/unidades y las acciones.
- **Confirmación de la lista** (`screens/confirmar_lista.dart`): al pulsar
  "Guardar y montar cajas" en Lista se abre una pantalla intermedia con el
  resumen del pedido (por categoría, cajas/sueltos y totales). Solo si se
  confirma se guarda la noche y se navega a `PlanScreen`; volver no escribe nada.
  Tras guardar, el usuario recibe un SnackBar de éxito salvo que sea de
  mantenimiento: ese puesto sigue el estado desde la tarjeta de Inicio.
- **Finalizar jornada** (`screens/registro.dart`): si la fecha y planta tienen
  una lista guardada, la barra inferior muestra «Finalizar jornada» (icono en
  móvil). Pide confirmación y marca `night.finalized_at` por RPC; el consumo se
  conserva para stock, plan e histórico, pero la pestaña Lista ya no precarga esa
  lista y queda vacía para la siguiente. Guardar una lista nueva reabre la
  jornada. Mientras está finalizada se muestra un `AlertBanner` recordándolo,
  que se puede cerrar con su botón de aspa.
- **Montar cajas** (`screens/plan.dart`): dos vistas conmutables con un
  `SegmentedButton`. «Montaje» muestra viajes y cajas; «Lista» muestra cada
  producto una sola vez, en columna, con su miniatura, la caja y el total de
  botellines, y un checkbox local para ir marcando lo ya preparado (con
  contador y «Desmarcar todo»). Las marcas no se guardan en BD: son estado de
  la pantalla y se limpian al cambiar de planta.
- Imágenes por ruta/URI (`Image.asset` con `errorBuilder` → placeholder).
- Textos de UI, `NumberFormat`/`DateFormat` con locale `'es'` (`intl`, `initializeDateFormatting('es')`).

## 9. Tests (`test/`)

Un archivo por módulo, tests de **comportamiento** (sin mocks de UI salvo widgets):

| Archivo | Cubre |
|---|---|
| `models_test.dart` | Defaults, validación, `fromRow`, `boxInfo`, cajas del stock general y de terraza, máximo por planta de la lista (`stockForFloor`/`maxUnitsForFloor`), botellas de alcohol, `Forecast.boxes`, `SpecialDay`. |
| `inventario_test.dart` | Stock en cajas completas + unidades sueltas, agrupación de variantes y `SpecialDay` boolean/entero. |
| `planner_test.dart` | Cajas dedicadas/mezcladas, relleno de huecos con botellines compatibles (mismo tamaño o mayor), reparto en viajes y exclusión de botellas. |
| `schedule_test.dart` | Formato, `serviceDay`, apertura y excepciones, `nextOpen`, retención. |
| `venue_setup_test.dart` | Plantas y horario por local (de día y de noche), generador con ellos, logotipo de respaldo y pantalla de configuración. |
| `shifts_test.dart` | Duración, descansos, reparto por planta, equidad, cierres, notas, plantas, `ShiftPlanConfig` y generación configurable. |
| `plan_config_dialog_test.dart` | Card de configuración: valores por defecto, vista previa, días, mínimos, turnos completos y aviso de borrado. |
| `product_entries_test.dart` | Agrupación, etiquetas, orden, imágenes. |
| `category_tabs_test.dart` | Widget: añadir/quitar categorías y alternar pantalla sin excepciones. |
| `admin_tabs_test.dart` | Pestañas internas de Admin (Calendario, Inventario, Pedidos e Incidencias). |
| `orders_test.dart` | Conversión de unidades, unidad propuesta, `PurchaseOrder.fromRow` y exportación a PDF/PNG. |
| `order_screens_test.dart` | Widget: editor, recepción con faltantes, acciones por estado y equivalencias. |
| `incidents_test.dart` | Lectura de incidencias, categorías, estados, autoría y validación. |
| `tasks_test.dart` | Días de rutina, `BarTask.fromRow`, roles nuevos, programación por día, validación y vencimiento. |
| `calendario_test.dart` | Widget: leyenda según el mes, resumen del día y menú de la excepción con confirmación. |
| `tasks_screen_test.dart` | Widget: chips de estado con contador, filtro por rol, prioridad atenuada y menú de acciones. |
| `maintainer_tasks_card_test.dart` | Widget: tareas rutinarias y con fecha de hoy en Inicio, y acceso a Tareas. |
| `confirmar_lista_test.dart` | Widget: resumen del pedido y resultado de confirmar/volver. |
| `home_cards_test.dart` | Tarjetas de Inicio, `QuantityStepper` (áreas táctiles y bloqueo del incremento sin stock). |
| `consumption_stats_test.dart` | Periodos, agrupación por noche/semana/mes y métricas de consumo. |
| `consumption_card_test.dart` | Widget: selección y comparación de productos, periodo, tabla y reintento. |
| `admin_home_grid_test.dart` | Widget: posición y tamaño de las tarjetas del admin por ancho, y selección conservada al redimensionar. |
| `home_data_test.dart` | `NightListSummary.fromConsumption` y contadores `HomeData.shiftCounts`. |
| `home_tabs_test.dart` | Pestañas visibles de Inicio según el rol. |
| `turnos_tabs_test.dart` | Pestañas internas de Turnos y acceso a Puestos. |
| `schedule_dates_test.dart` | `nextOpenDay`, `firstOpenDay` e `initialSelectedDay`. |
| `schedule_data_test.dart` | Agrupación `ScheduleData.byDate` y listas inmutables. |
| `add_shift_dialog_test.dart` | Widget: alta de turnos, horarios rápidos, estado inicial y personas no disponibles. |
| `shift_overlap_test.dart` | Solapes de franjas (incluida la madrugada) y filtrado por persona. |
| `read_cache_test.dart` | Reutilización, consultas concurrentes, invalidación por tabla y errores. |
| `notifications_test.dart` | `appNoticeFromRow`, deduplicación de avisos persistidos, detección de turnos/listas (respaldo), destinatarios, ventana de guardado propio, destino/URL de cada aviso y ciclo de la campana. |
| `retro_theme_test.dart` | Paleta por defecto (solo colores de la guía), contraste de los textos y geometría de `CartoonBorder`. |
| `legacy/` | Modo legacy: arranque, interruptor, paletas y disposición antigua de Inicio y consumo. |
| `lazy_tab_test.dart` | Construcción perezosa y conservación del estado de pestañas ya abiertas. |

Convención: helpers `_p(...)`/`_product(...)` para construir objetos de prueba.
Al cambiar dominio o esquema, actualiza/crea el test correspondiente. La capa de
datos ya no se testea con SQLite: los tests cubren lógica pura y widgets; las
migraciones se validan con `pglast`/el SQL Editor y el script de importación.

## 10. Convenciones de código

- Español en todo lo visible (comentarios `///`, UI, mensajes).
- Estilo Flutter estándar, `flutter_lints` limpio. Preferencia por expresiones y
  colecciones (`for` en literales, `Map`/`Set` funcionales).
- `dart format` con 80 columnas de facto (el código existente las respeta).
- Modelos inmutables (`final`), `copyWith` donde hace falta (`CrateType`).
- Comentarios `///` con `[referencias]` a símbolos; explican **por qué**, no qué.
- No introduces estado global fuera de `Db.i.version` y de los servicios de
  sesión (`AuthController`, `NotificationsController.i`); no añadas
  `ChangeNotifier` por pantalla (regla: los datos cambian por escritura en BD).

## 11. Checklist antes de terminar un cambio

1. ¿Cambié el esquema? → nueva migración en `supabase/migrations/` con timestamp
   posterior, aplicar en local/remoto y ajustar vistas/RPC/RLS.
2. ¿Cambié dominio/schedule/planner/predicción? → actualizar/añadir test.
3. ¿Nueva escritura en BD? → llamar a `_changed()` (ya lo hacen los métodos de `Db`).
4. ¿Cambié UI con datos de BD? → respetar el patrón `version.addListener(_reload)`.
5. `flutter analyze` y `flutter test` en verde.
6. Textos/comentarios en español, coherentes con el resto.

## 12. Trampas conocidas (gotchas)

- **`groupName` obligatorio**: sin grupo, `validationError` no es null y el guardado falla.
- **Cajas compartidas por `type`**: editar los números de un producto con un tipo de
  caja existente cambia los atributos para **todos** los productos de ese tipo.
- **Borrado lógico**: `deleteProduct` no borra datos; el histórico se conserva y
  `Calendario` lista productos con `includeDeleted: true` para mostrarlo.
- **`serviceDay`**: no uses `DateTime.now().date` para la "noche"; antes de las 16:00
  pertenece al día anterior.
- **Migraciones**: cada cambio de esquema es un archivo nuevo en
  `supabase/migrations/`; no edites uno ya aplicado. Mantén las vistas y los
  `fromRow` sincronizados.
- **RLS + grants**: añadir una política no basta; sin `grant` al rol
  `authenticated` PostgREST sigue devolviendo permiso denegado.
- **Clave secreta**: `service_role`/`sb_secret_…` solo en la Edge Function o en
  el script de importación (variable de entorno). Nunca en Flutter ni en Git.
- **Web/Vercel**: `String.fromEnvironment` se resuelve al compilar. Sin
  `--dart-define` la app no ve las claves (muestra la pantalla «Falta configurar
  Supabase»); el build de Vercel está en `vercel.json` + `scripts/vercel_build.sh`.
  `VAPID_PUBLIC_KEY` también se pasa ahí; si falta, Web Push queda desactivado
  y solo funcionan la campana y la Notification API con la app abierta.
- **Controllers en diálogos**: crea y destruye junto al diálogo (ver §8).
- **Assets**: las imágenes se referencian por ruta `lib/img/...` y están declaradas
  en `pubspec.yaml`; un archivo inexistente cae al placeholder, no rompe.
- **Fotos de perfil**: `profiles.avatar_path` guarda la ruta del objeto (no la
  URL) y debe empezar por `auth.uid()`. El bucket `avatars` es público: quien
  tenga la URL puede ver la foto. Para ocultarlas, pásalo a privado y usa
  `createSignedUrl`. El cliente reduce a 512 px/JPEG antes de subir.
- **Turnos y DST**: no recorras días con `Duration(days: 1)`; en el cambio de
  hora oficial se pierde el último día. Usa componentes (`DateTime(y, m, day)`).
- **Regenerar un mes** borra los turnos de ese mes, también los publicados o
  confirmados. Si en el futuro hay que conservarlos, cambia
  `replaceMonthShifts` y añade tests.
- **Equidad de turnos** es por planta: una planta con una sola persona trabaja
  12 h cada noche. Para repartir mejor, añade más personal a esa planta.
- **Mínimo de terraza**: con pocos openers no se pueden cubrir las dos personas
  desde la apertura; el generador programa a todos los disponibles y el hueco
  queda visible, pero no inventa personal. Los mínimos se ajustan en la card de
  configuración (por defecto terraza 2/2).
- **Configuración del horario**: `ShiftPlanConfig` no se guarda en Supabase; vive
  en `shiftPlanConfigNotifier` y se pierde al reiniciar. Si debe persistir, añade
  una tabla de una fila y cárgala al arrancar.
- **Notificaciones**: la campana funciona siempre y los avisos se guardan en
  `notification` (migración 0025/0026). `web_notifications.dart` usa import
  condicional, así que no importes `package:web` fuera de
  `web_notifications_web.dart`. La entrega con la app cerrada es Web Push:
  requiere HTTPS, permiso, `web/push/push-sw.js`, claves VAPID en la Edge
  Function y la clave pública en el build. El webhook de `notification` se crea
  en el dashboard (no hay migración posible sin la URL del proyecto). Si un
  cambio toca `save_night`, conserva `confirmed_at = now()`: es la señal que
  dispara el aviso y la que evita falsos positivos de `finalize_night` /
  `set_night_mounted`.
- **Migraciones de notificaciones**: 0025 añade `night.confirmed_at` y
  `replica identity full` (ya no es imprescindible para los avisos, pero
  mantiene el modo de respaldo); 0026 crea `notification`,
  `push_subscription` y los triggers `notify_list_confirmed` /
  `notify_shift_published`; 0027 sustituye este último por dos triggers de
  sentencia (`notify_shifts_published_insert` / `notify_shifts_updated`) que
  agrupan los turnos publicados por empleado, cambia el tag de las listas a
  `night-<id>-<list_no>` con índice único `(user_id, tag)` y añade
  `purge_old_notifications`; 0028 crea el catálogo `notification_kind`, renombra
  `notification.kind` a `notification_kind` con FK al catálogo y añade los
  triggers del primer lote (turnos modificados/cancelados/reasignados, tareas,
  incidencias, jornada finalizada, stock bajo/agotado). Aplícalas en orden.
  Si una migración futura añade un tipo, insértalo primero en
  `notification_kind`.
- **Confirmación multidispositivo**: el estado `confirmado` ya se guarda en
  Supabase y se sincroniza por Realtime. Requiere que la publicación
  `supabase_realtime` incluya la tabla `shift` (lo hace la migración 0002).
