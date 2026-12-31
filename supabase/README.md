# Puesta en marcha de Supabase

Guía para dejar el proyecto remoto listo. Se hace **una sola vez** (y luego una
vez por cada migración nueva).

## 1. Desactivar la confirmación por email

Los usuarios son internos (`@favorita.local`) y no reciben correo.

Dashboard → **Authentication** → **Sign In / Providers** → **Email**:

- **Confirm email**: desactivado.
- **Allow new users to sign up**: activado (si quieres permitir el registro
  desde la pantalla de la app).

Sin esto, `signUp` no devuelve sesión y los usuarios creados no pueden entrar.

## 2. Ejecutar las migraciones

Dashboard → **SQL Editor** → **New query**. Pega y ejecuta, **en este orden**:

1. `supabase/migrations/20261103000100_schema.sql`
2. `supabase/migrations/20261103000200_security.sql`
3. `supabase/migrations/20261103000300_rpc.sql`
4. `supabase/migrations/20261110000100_profile_avatars.sql`
5. `supabase/migrations/20261110000200_night_floor.sql`
6. `supabase/migrations/20261111000100_stock_adjust.sql`
7. `supabase/migrations/20261112000100_incidents.sql`
8. `supabase/migrations/20261113000100_add_agua_vilas.sql`
9. `supabase/migrations/20261114000100_add_nuevas_bebidas.sql`
10. `supabase/migrations/20261114000200_product_images.sql`
11. `supabase/migrations/20261114000300_night_finalized.sql`
12. `supabase/migrations/20261115000100_terrace_stock.sql`
13. `supabase/migrations/20261115000200_bottle_inventory.sql`
14. `supabase/migrations/20261116000100_alcohol_categories.sql`
15. `supabase/migrations/20261117000100_alcohol_as_category.sql`
16. `supabase/migrations/20261117000200_repair_save_product.sql`

Después, en el mismo orden por nombre de archivo:

- `20261119000100_multi_shift_per_day.sql` — varios turnos por día.
- `20261124000100_job_position_and_floor.sql` — catálogo `floor` /
  `job_position`, `profiles.floor`, `shift.position` y `user_view`.
- `20261201000100_replace_day_shifts.sql` — `replace_day_shifts`: regenerar un
  solo día sin tocar el resto del mes.
- `20261202000100_tasks.sql` — tareas, asignaciones y sus RPC.
- `20261202000200_publish_day.sql` — `publish_day`: publicar los borradores de un
  día (`borrador` → `publicado`).
- `20261207000100_multi_night_lists.sql` — varias listas por noche y planta,
  montaje por lista y `finalize_night` / `set_night_mounted`.
- `20261210000100_task_daily_completion.sql` — completado diario de rutinarias.
- `20261210000200_notification_signals.sql` — `night.confirmed_at`,
  `replica identity full` y `save_night` actualizado.
- `20261210000300_notifications_push.sql` — avisos persistentes
  (`notification`), suscripciones Web Push (`push_subscription`) y triggers que
  crean los avisos de turno publicado y lista confirmada.
- `20261214000100_notifications_dedupe.sql` — turnos agrupados por empleado,
  lista confirmada una sola vez por lista, índice único `(user_id, tag)` y
  `purge_old_notifications`.
- `20261214000200_notification_kinds_events.sql` — catálogo
  `notification_kind`, columna `notification.notification_kind` con clave
  foránea al catálogo y triggers de turno modificado/cancelado, tareas,
  incidencias, jornada finalizada y stock.
- `20261229000100_purchase_orders.sql` — pedidos a proveedores: `supplier`,
  `measure_unit` (con factor de conversión), `purchase_order`,
  `purchase_order_line` y sus RPC. Aplícala **antes** de desplegar la versión de
  la app que incluye Pedidos: el canal de Realtime escucha estas tablas.
- `20261229000200_purchase_order_floor.sql` — planta opcional de un pedido
  (`purchase_order.floor`). También antes de desplegar: cambia la firma de
  `save_purchase_order`.

- `20261230000100_establishments.sql` — varios establecimientos: tablas
  `establishment` y `establishment_member`, y `establishment_id` en todas las
  tablas de datos. Lo existente pasa a «La Favorita». Ver el apartado siguiente.
- `20261231000100_establishment_setup.sql` — plantas, horario y logotipo de cada
  establecimiento: `floor` pasa a ser por local, columnas de horario y
  `logo_path` en `establishment`, bucket público `logos` y las RPC
  `save_establishment_setup` y `set_establishment_logo`. Los locales que ya
  existen conservan sus tres plantas y su horario. Ejecútala **entera** y antes
  de publicar la app; después vuelve a desplegar `admin-users`.
- `20261231000200_establishment_rules.sql` — normas de cada establecimiento:
  descansos, turnos completos, margen de previsión, umbral de stock bajo y
  nombres de los puestos, con la RPC `save_establishment_config`. Ejecútala
  **entera** y antes de publicar la app: sin ella no se puede guardar la
  configuración. Después vuelve a desplegar `admin-users`, que ya no pone la
  contraseña `favorita` cuando falta.

### Pasar una instalación existente a varios establecimientos

1. Haz una copia de seguridad: la migración mueve rol, puesto y planta de
   `profiles` a `establishment_member` y borra las columnas antiguas.
2. Ejecuta `20261230000100_establishments.sql` **entera**. Va en una
   transacción: si algo falla, no cambia nada.
3. Vuelve a desplegar `admin-users` y `send-push`. Hasta entonces no se pueden
   gestionar usuarios.
4. Publica la app. La versión anterior sigue funcionando con la base nueva para
   quien ya tenía cuenta; la nueva **no** funciona con la base antigua.

El dueño de «La Favorita» será el administrador activo más antiguo. Para
cambiarlo por otra persona del equipo:

```sql
begin;
update public.establishment_member m set role = 'admin', active = true
  from public.profiles p
 where p.id = m.user_id and m.establishment_id = 1
   and lower(p.email) = lower('nuevo@email.com');
update public.establishment
   set owner_id = (select id from public.profiles
                    where lower(email) = lower('nuevo@email.com'))
 where id = 1;
commit;
```

### Qué hace cada migración

La cuarta crea la columna `profiles.avatar_path`, la actualiza en `user_view`,
el bucket público `avatars` (2 MB; JPEG/PNG/WebP), sus políticas de Storage y la
RPC `set_own_avatar`. La quinta añade `night.floor`, cambia la unicidad a
(`date`, `floor`) y actualiza `save_night` para guardar una lista por planta. La
sexta añade `adjust_product_stock` (ajuste manual solo para administradores) y
hace que `save_night` descuente del stock solo la diferencia de la lista;
`save_product` deja de sobrescribir el stock al editar un producto. La séptima
crea `incident` + `incident_view`, con lectura para todo el equipo y escritura
solo por las RPC `save_incident` y `delete_incident`. La octava da de alta el
producto «Agua de cristal Vilas» (categoría Refrescos y zumos, caja `Agua`,
stock 0); es idempotente y se puede repetir sin duplicarlo. La novena da de alta
Monster, Sprite, Cruzcampo Especial Sin Gluten, Bliss Tónica Zero y Limón y Nada
(stock 0; Monster usa el tipo de caja nuevo `Energética`); también es
idempotente. La décima rellena `product.image` con el asset de `lib/img/` que
corresponde a cada producto que no tenía imagen (Heineken, Sol, Desperados,
variantes de Coca-Cola Zero y Bliss, zumos, Fanta, aguas, Monster, Limón y
Nada...). Solo escribe donde la imagen está vacía, así que no pisa lo que se
haya cambiado desde Admin → Inventario. La undécima añade `night.finalized_at` y
la RPC `finalize_night(date, floor)`: «Finalizar jornada» deja de precargar esa
lista en la pestaña Lista (el consumo se conserva para stock, plan e histórico),
y guardar una lista nueva la reabre. La duodécima añade
`product.unit_in_terrace_stock` (stock propio de la terraza) y la RPC
`adjust_product_terrace_stock`: la lista de la planta Terraza descuenta de ese
contador en vez de `unit_in_stock`, y el resto de plantas sigue igual.
Inventario → **Terraza** permite verlo y cargarlo o corregirlo (arranca en 0).
La decimotercera añade `box_type.is_bottle`, el tipo de caja «Botella» (1
unidad) y la categoría «Alcohol»: las botellas se dan de alta como productos,
se cuentan y descuentan en Lista e Inventario, pero quedan fuera del montaje de
cajas y de la previsión. La decimocuarta probó una jerarquía alternativa (cada
tipo de alcohol como categoría) y la decimoquinta fija el modelo definitivo:
categoría **Alcohol**, **grupos** = tipo (Ron, Whisky, Ginebra, Vodka, Licor,
Tequila, Brandy) y **subcategorías** = marca (Havana Club, Barceló, Brugal,
Johnnie Walker…). La decimoquinta reubica los datos si la decimocuarta o la
decimotercera ya estaban aplicadas y siembra las marcas habituales. Las botellas
concretas se crean desde Admin → Inventario (categoría Alcohol, grupo = tipo,
subcategoría = marca); los botones «+» de esos desplegables permiten añadir
grupos o subcategorías nuevas. La decimosexta repara `save_product` cuando la
API responde «Could not find the function public.save_product(…) in the schema
cache»: elimina cualquier versión con otra firma, vuelve a crear la canónica,
reaplica permisos y pide a PostgREST que recargue el esquema.

Cada archivo debe terminar en `Success`. Si algo falla, corrige y vuelve a
ejecutarlo: son idempotentes en su mayor parte (`if not exists`,
`create or replace`, `drop policy if exists`).

Comprobación rápida en el SQL Editor:

```sql
select table_name
from information_schema.tables
where table_schema = 'public'
order by table_name;
```

Deben aparecer `category`, `box_type`, `product_group`, `subcategory`,
`product`, `night`, `consumption`, `special_day`, `floor`, `job_position`,
`profiles`, `shift`, `tasks`, `task_assignment`, `incident`,
`notification_kind`, `notification`, `push_subscription`, `supplier`,
`measure_unit`, `purchase_order`, `purchase_order_line`, `establishment` y
`establishment_member` (además de las vistas
`*_view`).

### Catálogo inicial (opcional)

Si **no** vas a importar la base antigua, puedes cargar el catálogo de ejemplo
con stock:

`supabase/seed_catalog.sql` (SQL Editor → pegar → ejecutar). Necesita un
establecimiento ya creado (paso 4) y se carga en el más antiguo.

Crea 6 tipos de caja, 2 categorías, 14 grupos de variantes, 35 variantes y 41
productos con stock de ejemplo. Es idempotente: se puede repetir sin duplicar y
sin pisar el stock de productos que ya existan. Las cantidades son de
demostración; ajústalas desde **Admin → Inventario** o con `update`.

Si vas a importar `stock_bar.db`, sáltate este paso: el script de importación ya
trae el catálogo y el stock reales.

## 3. Desplegar la Edge Function `admin-users`

Solo ella puede crear/editar cuentas, porque necesita la clave secreta.

**Opción A — Dashboard:** **Edge Functions** → **Deploy a new function** →
nombre `admin-users` → pega el contenido de
`supabase/functions/admin-users/index.ts` → **Deploy**.

**Opción B — CLI:**

```powershell
supabase functions deploy admin-users
```

La función usa `SUPABASE_URL`, `SUPABASE_ANON_KEY`/`SUPABASE_PUBLISHABLE_KEY` y
`SUPABASE_SERVICE_ROLE_KEY`/`SUPABASE_SECRET_KEYS`, que Supabase inyecta sola.
**No** hay que configurar secretos a mano.

## 4. Crear el primer establecimiento

Abre la app, pulsa **Registrarme** y después **Crear establecimiento**: quien lo
crea es su dueño y administrador. No hace falta tocar la base de datos.

El resto del equipo entra de dos formas:

- El administrador crea la cuenta en **Turnos → Usuarios** (contraseña temporal).
- La persona se registra y usa **Unirme con un código**. El código está en
  **Cuenta** y se puede cambiar si se filtra. Se entra siempre como empleado.

## 5. Arrancar la app

`env.json` (ignorado por Git) debe existir en la raíz:

```json
{
  "SUPABASE_URL": "https://<ref>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_..."
}
```

```powershell
flutter pub get
flutter run -d windows --dart-define-from-file=env.json
```

La clave **publicable** puede viajar al cliente. La clave **secreta**
(`sb_secret_...` / `service_role`) no se usa nunca en Flutter ni se sube al
repo.

## 6. Web Push (avisos con la app cerrada)

La campana y la Notification API funcionan mientras hay una pestaña abierta,
pero para recibir avisos con la app cerrada hace falta Web Push. La app ya
registra el service worker `web/push/push-sw.js`; faltan las claves VAPID y el
envío desde el servidor.

Requisitos: la web debe servirse por **HTTPS** (o `localhost`) y el usuario debe
conceder el permiso de notificaciones desde la campana.

### 6.1 Generar las claves VAPID

```powershell
npx web-push generate-vapid-keys --json
```

Guarda `publicKey` y `privateKey`. La pública también se pasa al build.

### 6.2 Configurar los secretos

```powershell
supabase secrets set `
  VAPID_PUBLIC_KEY="<publicKey>" `
  VAPID_PRIVATE_KEY="<privateKey>" `
  VAPID_SUBJECT="mailto:tu@email.com" `
  PUSH_WEBHOOK_SECRET="<cadena larga y aleatoria>"
```

`VAPID_SUBJECT` debe ser un contacto real (`mailto:` o una URL): lo usan los
servicios push (Chrome, Firefox…) si hay problemas con la aplicación.

### 6.3 Desplegar la Edge Function

**Opción A — Dashboard:** **Edge Functions** → **Deploy a new function** →
nombre `send-push` → pega `supabase/functions/send-push/index.ts` → **Deploy**.

**Opción B — CLI:**

```powershell
supabase functions deploy send-push
```

### 6.4 Crear el webhook de base de datos

Dashboard → **Integrations** → **Webhooks** → **Create a new hook**.

- **Table:** `public.notification`
- **Events:** solo `Insert` (desmarca Update y Delete)
- **Method:** `POST`

Hay dos formas válidas de autenticarlo; la función acepta las dos.

**Opción A - Tipo *HTTP Request* (recomendada).** URL completa y cabecera
propia:

- **URL:** `https://<project-ref>.supabase.co/functions/v1/send-push`
- **HTTP header:** `x-webhook-secret: <PUSH_WEBHOOK_SECRET>`

**Opción B - Tipo *Supabase Edge Functions*.** Elige la función `send-push` y
pulsa **Add secret key** en *HTTP Headers*: el webhook envía
`Authorization: Bearer <clave secreta del proyecto>`. Esta es la vía que
documenta Supabase para llamar a una función desde un webhook.

El tipo *Supabase Edge Functions* **no permite cabeceras propias**: si no pulsas
*Add secret key* la petición llega sin credenciales y la función responde
`401 {"error":"No autorizado."}` con las cabeceras que sí llegaron
(`recibido.x-webhook-secret`, `recibido.authorization`, `recibido.apikey`).
Ese campo `recibido` sirve para saber qué falta.

Cada aviso insertado por los triggers se envía a los navegadores suscritos del
destinatario. `notification.pushed_at` evita reenviarlo si el webhook reintenta;
las suscripciones caducadas (404/410) se borran solas.

Sin `PUSH_WEBHOOK_SECRET` la función responde con error y no envía nada. El
secreto es obligatorio porque la verificación JWT de plataforma está desactivada
(`verify_jwt = false` en `supabase/config.toml`): el webhook no lleva un JWT de
usuario. Si despliegas la función desde el dashboard, desactiva también
**Verify JWT** en sus ajustes.

Para que el secreto no tenga caracteres problemáticos al pegarlo, genéralo en
hexadecimal:

```powershell
$bytes = New-Object byte[] 32
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
-join ($bytes | ForEach-Object { $_.ToString('x2') })
```

Comprobación en **Edge Functions → send-push → Logs** tras guardar una lista o
publicar un turno: debe aparecer la petición con `{ ok: true, sent: N }`.


### 6.5 Compilar la app con la clave pública

```powershell
flutter build web --release --dart-define=VAPID_PUBLIC_KEY="<publicKey>"
```

Si se compila sin `VAPID_PUBLIC_KEY`, la app sigue funcionando con la campana y
con notificaciones del navegador solo mientras está abierta.

### 6.6 Volumen de avisos y retención

Publicar un mes **no** crea un aviso por turno: los triggers de `shift` son de
sentencia y agrupan todos los turnos de la misma operación en un único aviso por
empleado (migración 0027). Publicar un mes con 90 turnos de 12 personas genera
12 filas en `notification`, no 90. El cuerpo resume el rango de fechas y, si es
un solo día, detalla cada turno:

- `Turno publicado · Planta baja · 18:00–02:00 · 14/12/2026`
- `2 turnos · Terraza · 18:00–02:00, Karaoke · 21:00–04:00 · 20/12/2026`
- `15 turnos · del 01/12/2026 al 15/12/2026`

Las listas confirmadas se avisan **una vez por lista**: el tag es
`night-<id>-<list_no>` y el índice único `(user_id, tag)` con
`on conflict do nothing` descarta los guardados posteriores. Editar una lista ya
confirmada no repite el aviso; la campana conserva el original.

Para limpiar avisos antiguos:

```sql
select public.purge_old_notifications(60);  -- borra los de más de 60 días
```

La migración lo programa a diario si `pg_cron` está instalado; si no, deja un
aviso en el log y la función se puede llamar desde un cron externo. Solo
`service_role` puede ejecutarla.

### 6.7 Tipos de aviso y eventos

Desde la migración 0028 los tipos viven en la tabla `public.notification_kind`
(`key`, `label`, `description`, `active`). La columna de tipo de
`notification` se llama `notification_kind` y es una clave foránea contra
`notification_kind.key`: no se puede guardar un tipo que no esté dado de alta y
añadir tipos nuevos no exige cambiar un `check`. La app lee el catálogo de forma
tolerante: si recibe un tipo que aún no conoce lo muestra con el icono genérico
en vez de ocultarlo.

Tipos con trigger activo:

| Tipo | Cuándo | Destinatario |
|---|---|---|
| `shift_published` | El turno pasa a `publicado` | Empleado dueño (salvo quien publica) |
| `shift_changed` | Cambia fecha, planta u horario de un turno publicado | Empleado dueño (salvo actor) |
| `shift_cancelled` | Vuelve a `borrador`, se borra o se reasigna | Dueño anterior (salvo actor) |
| `shift_assigned` | Un turno publicado cambia de dueño | Nuevo dueño (salvo actor) |
| `list_confirmed` | `night.confirmed_at` cambia | Mantenimiento y admins (salvo actor) |
| `task_assigned` | Nueva asignación en `task_assignment` | Persona asignada (salvo actor) |
| `task_urgent` | Igual, con `priority = 'alta'` | Persona asignada (salvo actor) |
| `task_completed` | `tasks.status` pasa a `completada` | Quien creó la tarea (salvo actor) |
| `incident_created` | Nueva fila en `incident` | Admins y mantenimiento (salvo autor y actor) |
| `incident_resolved` | `incident.status` pasa a `resuelta` | Autor de la incidencia (salvo actor) |
| `night_finalized` | `night.finalized_at` pasa de nulo a fecha | Admins (salvo actor) |
| `stock_low` | El stock general baja de una caja (`units_per_box`) | Admins y mantenimiento (salvo actor) |
| `stock_out` | El stock general pasa a 0 | Admins y mantenimiento (salvo actor) |

El catálogo ya incluye además tipos preparados para fases posteriores
(`task_due`, `shift_reminder`, `shift_pending`, `list_pending`,
`month_published`, `month_unpublished`, `stock_adjusted`, `day_closed`,
`password_pending`). Para activarlos basta crear su trigger o cron sin tocar la
estructura de `notification`.

Detalles de comportamiento:

- **Regenerar un mes o un día** (`replace_month_shifts` / `replace_day_shifts`)
  no emite cancelaciones en masa: las dos RPC marcan la operación con
  `app.silent_shift_cancel` antes del `DELETE` y los turnos que siguen
  publicados se agrupan en el aviso de publicación.
- **Tareas**: `save_task` borra y reinserta asignaciones al editar; el tag
  `task-assigned-<id>-<prioridad>` con `on conflict do nothing` evita repetir el
  aviso ya recibido y sí avisa si cambia la prioridad o se añade otra persona.
- **Stock**: se agrupa por nivel y operación en un solo aviso por destinatario
  (p. ej. `2 productos: Ginebra, Ron`) y como máximo se repite una vez al día
  por producto/nivel. Solo se vigila `product.unit_in_stock`, no el stock de
  terraza.
- **Navegación al tocar un aviso**: la campana usa el `jsonb` `data` de la
  notificación. Los avisos de turno llevan a la pestaña Turnos con el día
  seleccionado; los de lista o jornada finalizada abren directamente
  `RegistroScreen` de esa lista; los de tarea o incidencia abren su pantalla y
  resaltan el elemento; los de stock llevan a Inventario (para mantenimiento,
  en modo solo lectura). En Web Push el destino viaja en la URL relativa que
  añade `send-push` (`?aviso=turnos&fecha=...`, `?aviso=lista&id=...`,
  `?aviso=tareas&id=...`, `?aviso=incidencias&id=...`, `?aviso=stock`) y
  `push-sw.js` la abre o navega a ella; `HomeScreen` la interpreta al arrancar.
  La notificación local del navegador (con la app abierta) usa la misma ruta al
  pincharla.

## 7. Importar la base antigua (opcional)

Con la app antigua cerrada y una copia de `stock_bar.db`:

```powershell
python scripts/migrate_sqlite.py export --db privado/stock_bar.db

$env:SUPABASE_URL = "https://<ref>.supabase.co"
$env:SUPABASE_SECRET_KEY = "sb_secret_..."   # solo en esta terminal
python scripts/migrate_sqlite.py push --establishment 1

Remove-Item Env:\SUPABASE_SECRET_KEY
python scripts/migrate_sqlite.py verify
```

Solo en un proyecto con un único establecimiento, creado antes desde la app: los
ids se conservan y chocarían con los de otro local.

`push` crea las cuentas de Auth con contraseña temporal **`favorita`**, marca
`must_change_password` y conserva ids, catálogo, consumo y turnos. Al entrar por
primera vez, la app obliga a elegir una contraseña nueva.

## Problemas frecuentes

| Síntoma | Causa |
|---|---|
| `PGRST205: Could not find the table ...` | Las migraciones no se han ejecutado. |
| `new row violates row-level security policy` | Falta la política **o** el `grant` a `authenticated`. |
| `permission denied for table ...` | Falta el `grant` (la RLS por sí sola no basta). |
| `Invalid login credentials` | Usuario inexistente o contraseña distinta de `favorita`. |
| `Email not confirmed` | Vuelve al paso 1 o crea la cuenta con “Auto Confirm”. |
| La app arranca y se queda en el login | Revisa `env.json` y que `--dart-define-from-file` apunte a él. |
| Los cambios no llegan a otros dispositivos | Comprueba que la tabla está en la publicación `supabase_realtime` (migración 0002). |
