-- ============================================================================
-- 0028 — Catálogo de tipos de aviso y primer lote de eventos
--
-- 1. Crea `public.notification_kind` como tabla de catálogo de los tipos de
--    aviso que puede guardar `public.notification`.
-- 2. La columna de tipo de `notification` pasa a llamarse `notification_kind`
--    y se convierte en clave foránea contra `notification_kind(key)`. Así no
--    puede entrar en la tabla un tipo que no esté dado de alta y añadir tipos
--    nuevos ya no requiere reescribir un `check`.
-- 3. Añade los triggers del primer lote de avisos:
--      * turno modificado, cancelado y reasignado;
--      * tarea asignada, urgente y completada;
--      * incidencia creada y resuelta;
--      * jornada finalizada;
--      * stock bajo y producto agotado (agrupados por operación).
--
-- Solo toca `notification`, el catálogo `notification_kind`, sus triggers y las
-- dos RPC de regeneración de turnos (para no avisar de cancelaciones masivas
-- cuando se sustituye el horario completo).
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. Catálogo `notification_kind`
-- ---------------------------------------------------------------------------
-- `key` es el valor que se guarda en la columna `notification.notification_kind`;
-- `label` es el texto de partida cuando la app no tiene un título concreto.
-- La tabla incluye ya tipos de fases posteriores (recordatorios, vencimientos,
-- etc.) para que se puedan activar con triggers o cron sin otra migración.

create table if not exists public.notification_kind (
  key text primary key
    check (key ~ '^[a-z][a-z0-9_]*$'),
  label text not null,
  description text not null default '',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

insert into public.notification_kind (key, label, description) values
  ('shift_published', 'Turno publicado',
    'Se ha publicado un turno tuyo.'),
  ('shift_changed', 'Turno modificado',
    'Ha cambiado la fecha, la planta o el horario de un turno publicado.'),
  ('shift_cancelled', 'Turno cancelado',
    'Se ha eliminado o despublicado un turno que tenías.'),
  ('shift_assigned', 'Turno asignado',
    'Te han asignado un turno publicado.'),
  ('list_confirmed', 'Lista confirmada',
    'Se ha confirmado una lista de consumo.'),
  ('task_assigned', 'Nueva tarea',
    'Te han asignado una tarea.'),
  ('task_urgent', 'Tarea urgente',
    'Te han asignado una tarea de prioridad alta.'),
  ('task_completed', 'Tarea completada',
    'Se ha completado una tarea que creaste.'),
  ('task_due', 'Tarea vencida',
    'Una tarea asignada ha superado su fecha límite.'),
  ('incident_created', 'Nueva incidencia',
    'Se ha registrado una incidencia.'),
  ('incident_resolved', 'Incidencia resuelta',
    'Se ha resuelto una incidencia que abriste.'),
  ('night_finalized', 'Jornada finalizada',
    'Se ha finalizado una lista de la jornada.'),
  ('stock_low', 'Stock bajo',
    'Un producto ha bajado de una caja disponible.'),
  ('stock_out', 'Producto agotado',
    'Un producto se ha quedado sin unidades.'),
  ('shift_reminder', 'Recordatorio de turno',
    'Tu turno empieza pronto.'),
  ('shift_pending', 'Turno sin confirmar',
    'Tienes un turno publicado sin confirmar.'),
  ('list_pending', 'Lista sin confirmar',
    'Una lista de la noche sigue sin confirmarse.'),
  ('month_published', 'Horario del mes disponible',
    'Se ha publicado el horario de un mes.'),
  ('month_unpublished', 'Horario del mes sin publicar',
    'El próximo mes aún no tiene horario publicado.'),
  ('stock_adjusted', 'Ajuste de stock',
    'Se ha ajustado manualmente el stock de un producto.'),
  ('day_closed', 'Día cerrado',
    'El local no abre en una fecha especial.'),
  ('password_pending', 'Contraseña temporal pendiente',
    'Tu cuenta sigue usando la contraseña temporal.')
on conflict (key) do update set
  label = excluded.label,
  description = excluded.description;

alter table public.notification_kind enable row level security;

grant select on public.notification_kind to authenticated;

drop policy if exists notification_kind_read on public.notification_kind;
create policy notification_kind_read on public.notification_kind
  for select to authenticated
  using (true);

-- ---------------------------------------------------------------------------
-- 2. `notification.kind` -> `notification.notification_kind` + clave foránea
-- ---------------------------------------------------------------------------
-- Primero se elimina el `check` antiguo (solo admitía dos tipos), después se
-- renombra la columna y por último se crea la FK. Los valores ya existentes
-- (`shift_published` y `list_confirmed`) están en el catálogo, así que la FK se
-- puede validar sin limpiar datos.

do $$
declare
  r record;
begin
  for r in
    select conname
      from pg_constraint
     where conrelid = 'public.notification'::regclass
       and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%kind%'
  loop
    execute format('alter table public.notification drop constraint %I', r.conname);
  end loop;
end $$;

do $$
begin
  if exists (
    select 1
      from information_schema.columns
     where table_schema = 'public'
       and table_name = 'notification'
       and column_name = 'kind'
  ) then
    alter table public.notification
      rename column kind to notification_kind;
  end if;
end $$;

do $$
begin
  if not exists (
    select 1
      from pg_constraint
     where conrelid = 'public.notification'::regclass
       and conname = 'notification_kind_fkey'
  ) then
    alter table public.notification
      add constraint notification_kind_fkey
      foreign key (notification_kind)
      references public.notification_kind(key)
      on update cascade
      on delete restrict;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Turnos publicados (se conserva la agrupación de la migración 0027)
-- ---------------------------------------------------------------------------
-- Se separan las piezas de `shift_notice_line` para poder escribir un cambio de
-- horario sin repetir la planta: `Planta baja · 18:00–02:00 → 19:00–03:00`.

create or replace function public.shift_floor_label(p_floor text)
returns text
language sql
immutable
as $$
  select case p_floor
           when 'planta_baja' then 'Planta baja'
           when 'karaoke' then 'Karaoke'
           when 'terraza' then 'Terraza'
           else coalesce(p_floor, '')
         end
$$;

create or replace function public.shift_time_range(
  p_start_min integer,
  p_end_min integer
)
returns text
language sql
immutable
as $$
  select to_char(make_interval(mins => p_start_min), 'HH24:MI')
      || '–' || to_char(make_interval(mins => p_end_min), 'HH24:MI')
$$;

create or replace function public.shift_notice_line(
  p_floor text,
  p_start_min integer,
  p_end_min integer
)
returns text
language sql
immutable
as $$
  select public.shift_floor_label(p_floor)
      || ' · ' || public.shift_time_range(p_start_min, p_end_min)
$$;

revoke all on function public.shift_floor_label(text)
  from public, anon, authenticated;
revoke all on function public.shift_time_range(integer, integer)
  from public, anon, authenticated;
revoke all on function public.shift_notice_line(text, integer, integer)
  from public, anon, authenticated;

create or replace function public.notify_shifts_published_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    n.user_id,
    'shift_published',
    case
      when count(*) = 1 then 'Turno publicado'
      else 'Turnos publicados'
    end,
    case
      when min(n.date) = max(n.date) then
        case
          when count(*) > 1 then count(*) || ' turnos · '
          else ''
        end
        || string_agg(
             public.shift_notice_line(n.floor, n.start_min, n.end_min),
             ', ' order by n.start_min
           )
        || ' · ' || to_char(min(n.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos · del ' || to_char(min(n.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(n.date), 'DD/MM/YYYY')
    end,
    'shift-' || to_char(min(n.date), 'YYYY-MM-DD')
      || case
           when min(n.date) <> max(n.date)
             then '_' || to_char(max(n.date), 'YYYY-MM-DD')
           else ''
         end
      || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(n.date),
      'last_date', max(n.date),
      'shift_ids', jsonb_agg(n.id order by n.date, n.start_min)
    )
  from new_rows n
  where n.status = 'publicado'
    and n.user_id is not null
    and (public.current_profile_id() is null
         or n.user_id <> public.current_profile_id())
  group by n.user_id
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

-- Una sola pasada sobre las filas del UPDATE para los cuatro avisos de turno:
-- publicado (cuando cambia de estado), reasignado, modificado y cancelado.

create or replace function public.notify_shifts_updated()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  -- 1) El turno pasa a publicado.
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    n.user_id,
    'shift_published',
    case
      when count(*) = 1 then 'Turno publicado'
      else 'Turnos publicados'
    end,
    case
      when min(n.date) = max(n.date) then
        case
          when count(*) > 1 then count(*) || ' turnos · '
          else ''
        end
        || string_agg(
             public.shift_notice_line(n.floor, n.start_min, n.end_min),
             ', ' order by n.start_min
           )
        || ' · ' || to_char(min(n.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos · del ' || to_char(min(n.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(n.date), 'DD/MM/YYYY')
    end,
    'shift-' || to_char(min(n.date), 'YYYY-MM-DD')
      || case
           when min(n.date) <> max(n.date)
             then '_' || to_char(max(n.date), 'YYYY-MM-DD')
           else ''
         end
      || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(n.date),
      'last_date', max(n.date),
      'shift_ids', jsonb_agg(n.id order by n.date, n.start_min)
    )
  from new_rows n
  join old_rows o on o.id = n.id
  where n.status = 'publicado'
    and o.status is distinct from 'publicado'
    and n.user_id is not null
    and (v_actor is null or n.user_id <> v_actor)
  group by n.user_id
  on conflict (user_id, tag) do nothing;

  -- 2) Un turno ya publicado cambia de dueño: aviso al nuevo dueño.
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    n.user_id,
    'shift_assigned',
    case
      when count(*) = 1 then 'Turno asignado'
      else 'Turnos asignados'
    end,
    case
      when min(n.date) = max(n.date) then
        case
          when count(*) > 1 then count(*) || ' turnos · '
          else ''
        end
        || string_agg(
             public.shift_notice_line(n.floor, n.start_min, n.end_min),
             ', ' order by n.start_min
           )
        || ' · ' || to_char(min(n.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos · del ' || to_char(min(n.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(n.date), 'DD/MM/YYYY')
    end,
    'shift-assigned-' || n.user_id || '-' || v_stamp || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(n.date),
      'last_date', max(n.date),
      'shift_ids', jsonb_agg(n.id order by n.date, n.start_min)
    )
  from new_rows n
  join old_rows o on o.id = n.id
  where n.status in ('publicado', 'confirmado')
    and o.status in ('publicado', 'confirmado')
    and n.user_id is distinct from o.user_id
    and n.user_id is not null
    and (v_actor is null or n.user_id <> v_actor)
  group by n.user_id
  on conflict (user_id, tag) do nothing;

  -- 3) Mismo dueño y cambia fecha, planta u horario.
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    n.user_id,
    'shift_changed',
    case
      when count(*) = 1 then 'Turno modificado'
      else 'Turnos modificados'
    end,
    case
      when min(n.date) = max(n.date) then
        case
          when count(*) > 1 then count(*) || ' turnos: '
          else ''
        end
        || string_agg(
             case
               when o.floor = n.floor then
                 public.shift_floor_label(n.floor) || ' · '
                 || public.shift_time_range(o.start_min, o.end_min)
                 || ' → '
                 || public.shift_time_range(n.start_min, n.end_min)
               else
                 public.shift_notice_line(o.floor, o.start_min, o.end_min)
                 || ' → '
                 || public.shift_notice_line(n.floor, n.start_min, n.end_min)
             end,
             '; ' order by n.start_min
           )
        || ' · ' || to_char(min(n.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos modificados · del '
        || to_char(min(n.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(n.date), 'DD/MM/YYYY')
    end,
    'shift-change-' || n.user_id || '-' || v_stamp || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(n.date),
      'last_date', max(n.date),
      'shift_ids', jsonb_agg(n.id order by n.date, n.start_min)
    )
  from new_rows n
  join old_rows o on o.id = n.id
  where o.status in ('publicado', 'confirmado')
    and n.status in ('publicado', 'confirmado')
    and n.user_id = o.user_id
    and n.user_id is not null
    and (v_actor is null or n.user_id <> v_actor)
    and (n.date, n.floor, n.start_min, n.end_min)
        is distinct from (o.date, o.floor, o.start_min, o.end_min)
  group by n.user_id
  on conflict (user_id, tag) do nothing;

  -- 4) Vuelve a borrador o se reasigna: aviso al dueño anterior.
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    o.user_id,
    'shift_cancelled',
    case
      when count(*) = 1 then 'Turno cancelado'
      else 'Turnos cancelados'
    end,
    case
      when min(o.date) = max(o.date) then
        case
          when count(*) > 1 then count(*) || ' turnos · '
          else ''
        end
        || string_agg(
             public.shift_notice_line(o.floor, o.start_min, o.end_min),
             ', ' order by o.start_min
           )
        || ' · ' || to_char(min(o.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos cancelados · del '
        || to_char(min(o.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(o.date), 'DD/MM/YYYY')
    end,
    'shift-cancel-' || o.user_id || '-' || v_stamp || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(o.date),
      'last_date', max(o.date),
      'shift_ids', jsonb_agg(o.id order by o.date, o.start_min)
    )
  from new_rows n
  join old_rows o on o.id = n.id
  where o.status in ('publicado', 'confirmado')
    and o.user_id is not null
    and (v_actor is null or o.user_id <> v_actor)
    and (n.status = 'borrador' or n.user_id is distinct from o.user_id)
  group by o.user_id
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

-- Borrado directo de un turno publicado. Las regeneraciones completas
-- (`replace_month_shifts` / `replace_day_shifts`) activan la marca
-- `app.silent_shift_cancel` antes del DELETE para no generar cancelaciones en
-- masa: los turnos que sigan publicados se vuelven a insertar y ya se agrupan
-- en el aviso de publicación.

create or replace function public.notify_shifts_cancelled_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  if current_setting('app.silent_shift_cancel', true) = 'on' then
    return null;
  end if;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    o.user_id,
    'shift_cancelled',
    case
      when count(*) = 1 then 'Turno cancelado'
      else 'Turnos cancelados'
    end,
    case
      when min(o.date) = max(o.date) then
        case
          when count(*) > 1 then count(*) || ' turnos · '
          else ''
        end
        || string_agg(
             public.shift_notice_line(o.floor, o.start_min, o.end_min),
             ', ' order by o.start_min
           )
        || ' · ' || to_char(min(o.date), 'DD/MM/YYYY')
      else
        count(*) || ' turnos cancelados · del '
        || to_char(min(o.date), 'DD/MM/YYYY')
        || ' al ' || to_char(max(o.date), 'DD/MM/YYYY')
    end,
    'shift-cancel-' || o.user_id || '-' || v_stamp || '-' || count(*),
    jsonb_build_object(
      'count', count(*),
      'first_date', min(o.date),
      'last_date', max(o.date),
      'shift_ids', jsonb_agg(o.id order by o.date, o.start_min)
    )
  from old_rows o
  where o.status in ('publicado', 'confirmado')
    and o.user_id is not null
    and (v_actor is null or o.user_id <> v_actor)
  group by o.user_id
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

drop trigger if exists shift_published_notice on public.shift;
drop trigger if exists shift_published_update_notice on public.shift;
drop trigger if exists shift_updated_notice on public.shift;
create trigger shift_updated_notice
after update on public.shift
referencing old table as old_rows new table as new_rows
for each statement
execute function public.notify_shifts_updated();

drop trigger if exists shift_cancelled_delete_notice on public.shift;
create trigger shift_cancelled_delete_notice
after delete on public.shift
referencing old table as old_rows
for each statement
execute function public.notify_shifts_cancelled_delete();

drop function if exists public.notify_shifts_published_update();

revoke all on function public.notify_shifts_published_insert()
  from public, anon, authenticated;
revoke all on function public.notify_shifts_updated()
  from public, anon, authenticated;
revoke all on function public.notify_shifts_cancelled_delete()
  from public, anon, authenticated;

-- Las RPC que sustituyen un mes o un día completo no deben disparar avisos de
-- cancelación uno a uno. Se mantiene exactamente su comportamiento y solo se
-- marca la operación como silenciosa dentro de la transacción.

create or replace function public.replace_month_shifts(
  p_month date,
  p_shifts jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_first date := date_trunc('month', p_month)::date;
  v_last date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede regenerar turnos';
  end if;

  perform set_config('app.silent_shift_cancel', 'on', true);
  delete from public.shift where date between v_first and v_last;

  insert into public.shift (
    date, user_id, user_name, position, position_name, floor,
    start_min, end_min, break_min, status, note
  )
  select
    (e->>'date')::date,
    (e->>'user_id')::bigint,
    e->>'user_name',
    coalesce(nullif(e->>'position', ''), 'camarero'),
    coalesce(nullif(e->>'position_name', ''), 'Camarero'),
    e->>'floor',
    (e->>'start_min')::int,
    (e->>'end_min')::int,
    coalesce((e->>'break_min')::int, 0),
    coalesce(e->>'status', 'borrador'),
    nullif(e->>'note', '')
  from jsonb_array_elements(coalesce(p_shifts, '[]'::jsonb)) e;

  perform set_config('app.silent_shift_cancel', 'off', true);
end $$;

create or replace function public.replace_day_shifts(
  p_day date,
  p_shifts jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_day date := p_day;
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede regenerar turnos';
  end if;

  if v_day is null then
    raise exception 'El día es obligatorio';
  end if;

  -- Evita que un cliente con un error sustituya turnos de otras fechas.
  if exists (
    select 1
    from jsonb_array_elements(coalesce(p_shifts, '[]'::jsonb)) e
    where (e->>'date')::date is distinct from v_day
  ) then
    raise exception 'Todos los turnos deben pertenecer al día indicado';
  end if;

  perform set_config('app.silent_shift_cancel', 'on', true);
  delete from public.shift where date = v_day;

  insert into public.shift (
    date, user_id, user_name, position, position_name, floor,
    start_min, end_min, break_min, status, note
  )
  select
    (e->>'date')::date,
    (e->>'user_id')::bigint,
    e->>'user_name',
    coalesce(nullif(e->>'position', ''), 'camarero'),
    coalesce(nullif(e->>'position_name', ''), 'Camarero'),
    e->>'floor',
    (e->>'start_min')::int,
    (e->>'end_min')::int,
    coalesce((e->>'break_min')::int, 0),
    coalesce(e->>'status', 'borrador'),
    nullif(e->>'note', '')
  from jsonb_array_elements(coalesce(p_shifts, '[]'::jsonb)) e;

  perform set_config('app.silent_shift_cancel', 'off', true);
end $$;

revoke all on function public.replace_month_shifts(date, jsonb)
  from public, anon;
grant execute on function public.replace_month_shifts(date, jsonb)
  to authenticated;

revoke all on function public.replace_day_shifts(date, jsonb)
  from public, anon;
grant execute on function public.replace_day_shifts(date, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lista confirmada (misma lógica que 0027 con la nueva columna)
-- ---------------------------------------------------------------------------

create or replace function public.notify_list_confirmed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_floor text;
begin
  if new.confirmed_at is null then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and new.confirmed_at is not distinct from old.confirmed_at then
    return new;
  end if;

  v_floor := case new.floor
    when 'planta_baja' then 'Planta baja'
    when 'karaoke' then 'Karaoke'
    when 'terraza' then 'Terraza'
    else new.floor
  end;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    p.id,
    'list_confirmed',
    'Lista confirmada',
    v_floor || ' · Lista ' || new.list_no
      || ' · ' || to_char(new.date, 'DD/MM/YYYY'),
    'night-' || new.id || '-' || new.list_no,
    jsonb_build_object(
      'night_id', new.id,
      'date', new.date,
      'floor', new.floor,
      'list_no', new.list_no
    )
  from public.profiles p
  where p.active
    and (p.role = 'admin' or p.job_position = 'manteni')
    and (v_actor is null or p.id <> v_actor)
  on conflict (user_id, tag) do nothing;

  return new;
end $$;

revoke all on function public.notify_list_confirmed()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Tareas: asignada / urgente y completada
-- ---------------------------------------------------------------------------
-- `save_task` borra y reinserta las asignaciones al editar. El tag
-- `task-assigned-<id>-<prioridad>` con el índice único evita repetir el aviso
-- a quien ya lo recibió; si cambia la prioridad o se añade otra persona, sí
-- avisa. Las tareas ya completadas no generan aviso de asignación.

create or replace function public.notify_task_assigned()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
begin
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    na.user_id,
    case when t.priority = 'alta' then 'task_urgent' else 'task_assigned' end,
    case when t.priority = 'alta' then 'Tarea urgente' else 'Nueva tarea' end,
    t.title
      || case
           when t.due_date is not null
             then ' · vence ' || to_char(t.due_date, 'DD/MM/YYYY')
           else ''
         end,
    'task-assigned-' || t.id || '-' || t.priority,
    jsonb_build_object(
      'task_id', t.id,
      'priority', t.priority,
      'due_date', t.due_date
    )
  from new_rows na
  join public.tasks t on t.id = na.task_id
  where t.status <> 'completada'
    and (v_actor is null or na.user_id <> v_actor)
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

drop trigger if exists task_assigned_notice on public.task_assignment;
create trigger task_assigned_notice
after insert on public.task_assignment
referencing new table as new_rows
for each statement
execute function public.notify_task_assigned();

create or replace function public.notify_task_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_actor_name text;
begin
  if new.status <> 'completada'
     or old.status is not distinct from 'completada' then
    return new;
  end if;
  if new.created_by is null
     or (v_actor is not null and new.created_by = v_actor) then
    return new;
  end if;

  if v_actor is not null then
    select coalesce(nullif(btrim(name || ' ' || surname), ''), 'Alguien')
      into v_actor_name
      from public.profiles
     where id = v_actor;
  end if;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  values (
    new.created_by,
    'task_completed',
    'Tarea completada',
    new.title
      || case when v_actor_name is not null then ' · por ' || v_actor_name else '' end,
    'task-completed-' || new.id || '-' || txid_current(),
    jsonb_build_object(
      'task_id', new.id,
      'completed_by', v_actor
    )
  )
  on conflict (user_id, tag) do nothing;

  return new;
end $$;

drop trigger if exists task_completed_notice on public.tasks;
create trigger task_completed_notice
after update of status on public.tasks
for each row execute function public.notify_task_completed();

revoke all on function public.notify_task_assigned()
  from public, anon, authenticated;
revoke all on function public.notify_task_completed()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Incidencias: nueva y resuelta
-- ---------------------------------------------------------------------------
-- La nueva incidencia avisa a administradores y mantenimiento (salvo al autor
-- y a quien la acaba de crear). Al resolverla se avisa solo a su autor.

create or replace function public.notify_incident_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_floor text;
  v_category text;
begin
  v_floor := case new.floor
    when 'planta_baja' then 'Planta baja'
    when 'karaoke' then 'Karaoke'
    when 'terraza' then 'Terraza'
    else new.floor
  end;
  v_category := case new.category
    when 'electrodomestico' then 'Electrodoméstico'
    when 'electricidad' then 'Electricidad'
    when 'fontaneria' then 'Fontanería'
    when 'mobiliario' then 'Mobiliario'
    when 'limpieza' then 'Limpieza'
    when 'stock' then 'Stock'
    else 'Otro'
  end;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    p.id,
    'incident_created',
    'Nueva incidencia',
    new.title || ' · ' || v_floor || ' · ' || v_category,
    'incident-' || new.id,
    jsonb_build_object(
      'incident_id', new.id,
      'floor', new.floor,
      'category', new.category,
      'author_id', new.user_id
    )
  from public.profiles p
  where p.active
    and (p.role = 'admin' or p.job_position = 'manteni')
    and p.id <> new.user_id
    and (v_actor is null or p.id <> v_actor)
  on conflict (user_id, tag) do nothing;

  return new;
end $$;

drop trigger if exists incident_created_notice on public.incident;
create trigger incident_created_notice
after insert on public.incident
for each row execute function public.notify_incident_created();

create or replace function public.notify_incident_resolved()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_floor text;
begin
  if new.status <> 'resuelta'
     or old.status is not distinct from 'resuelta' then
    return new;
  end if;
  if new.user_id is null
     or (v_actor is not null and new.user_id = v_actor) then
    return new;
  end if;

  v_floor := case new.floor
    when 'planta_baja' then 'Planta baja'
    when 'karaoke' then 'Karaoke'
    when 'terraza' then 'Terraza'
    else new.floor
  end;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  values (
    new.user_id,
    'incident_resolved',
    'Incidencia resuelta',
    new.title || ' · ' || v_floor,
    'incident-resolved-' || new.id || '-' || txid_current(),
    jsonb_build_object('incident_id', new.id)
  )
  on conflict (user_id, tag) do nothing;

  return new;
end $$;

drop trigger if exists incident_resolved_notice on public.incident;
create trigger incident_resolved_notice
after update of status on public.incident
for each row execute function public.notify_incident_resolved();

revoke all on function public.notify_incident_created()
  from public, anon, authenticated;
revoke all on function public.notify_incident_resolved()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 7. Jornada finalizada
-- ---------------------------------------------------------------------------
-- `finalize_night` rellena `finalized_at`; editar una lista lo vuelve a poner a
-- null, así que una nueva finalización vuelve a avisar. Solo a admins.

create or replace function public.notify_night_finalized()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_floor text;
begin
  if old.finalized_at is not null or new.finalized_at is null then
    return new;
  end if;

  v_floor := case new.floor
    when 'planta_baja' then 'Planta baja'
    when 'karaoke' then 'Karaoke'
    when 'terraza' then 'Terraza'
    else new.floor
  end;

  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    p.id,
    'night_finalized',
    'Jornada finalizada',
    v_floor || ' · Lista ' || new.list_no
      || ' · ' || to_char(new.date, 'DD/MM/YYYY'),
    'night-finalized-' || new.id || '-' || txid_current(),
    jsonb_build_object(
      'night_id', new.id,
      'date', new.date,
      'floor', new.floor,
      'list_no', new.list_no
    )
  from public.profiles p
  where p.active
    and p.role = 'admin'
    and (v_actor is null or p.id <> v_actor)
  on conflict (user_id, tag) do nothing;

  return new;
end $$;

drop trigger if exists night_finalized_notice on public.night;
create trigger night_finalized_notice
after update of finalized_at on public.night
for each row execute function public.notify_night_finalized();

revoke all on function public.notify_night_finalized()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 8. Stock bajo y producto agotado
-- ---------------------------------------------------------------------------
-- Se considera stock bajo quedarse por debajo de una caja (`units_per_box`).
-- El trigger es de sentencia para agrupar en un único aviso todos los productos
-- que cruzan el umbral en la misma operación (por ejemplo, al guardar una
-- lista). Se avisa una vez al día por nivel y destinatario.
--
-- Solo mira el stock general (`unit_in_stock`), no el de terraza.

create or replace function public.notify_stock_levels()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_stamp text := to_char(clock_timestamp(), 'YYYYMMDD');
begin
  with cambios as (
    select
      n.id,
      n.name,
      n.unit_in_stock,
      case
        when n.unit_in_stock = 0 then 'stock_out'
        else 'stock_low'
      end as nivel
    from new_rows n
    join old_rows o on o.id = n.id
    join public.box_type b on b.id = n.box_id
    where n.deleted_at is null
      and (
        (n.unit_in_stock = 0 and o.unit_in_stock > 0)
        or (
          n.unit_in_stock > 0
          and n.unit_in_stock < b.units_per_box
          and o.unit_in_stock >= b.units_per_box
        )
      )
  ),
  destinatarios as (
    select p.id
      from public.profiles p
     where p.active
       and (p.role = 'admin' or p.job_position = 'manteni')
       and (v_actor is null or p.id <> v_actor)
  )
  insert into public.notification (user_id, notification_kind, title, body, tag, data)
  select
    d.id,
    c.nivel,
    case
      when c.nivel = 'stock_out' then
        case when count(*) = 1 then 'Producto agotado' else 'Productos agotados' end
      else
        case when count(*) = 1 then 'Stock bajo' else 'Productos con stock bajo' end
    end,
    case
      when count(*) = 1 then
        min(c.name) || ' · ' ||
        case
          when min(c.unit_in_stock) = 0 then 'sin unidades'
          else 'quedan ' || min(c.unit_in_stock) || ' uds'
        end
      else
        count(*) || ' productos: ' ||
        string_agg(c.name, ', ' order by c.name)
    end,
    c.nivel || '-' || v_stamp,
    jsonb_build_object(
      'level', c.nivel,
      'products', jsonb_agg(
        jsonb_build_object(
          'id', c.id,
          'name', c.name,
          'stock', c.unit_in_stock
        ) order by c.name
      )
    )
  from destinatarios d
  cross join cambios c
  group by d.id, c.nivel
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

drop trigger if exists product_stock_notice on public.product;
create trigger product_stock_notice
after update on public.product
referencing old table as old_rows new table as new_rows
for each statement
execute function public.notify_stock_levels();

revoke all on function public.notify_stock_levels()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 9. Recarga de la caché de PostgREST
-- ---------------------------------------------------------------------------

notify pgrst, 'reload schema';
