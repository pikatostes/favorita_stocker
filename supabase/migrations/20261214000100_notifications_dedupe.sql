-- ============================================================================
-- 0027 — Menos avisos: agrupación, deduplicación y retención
--
-- Objetivo: reducir el número de filas de `public.notification` y, con ello, el
-- de webhooks, pushes y mensajes de Realtime, sin cambiar el resto del esquema.
--
--   * Turnos publicados: los triggers pasan de fila a sentencia. Todos los
--     turnos que publica una misma operación (por ejemplo `publish_month`) se
--     agrupan en un único aviso por empleado, en vez de uno por turno.
--   * Listas confirmadas: el tag deja de incluir el epoch de `confirmed_at`, así
--     que volver a guardar la misma lista no crea otro aviso.
--   * Índice único `(user_id, tag)` + `on conflict do nothing`: red de seguridad
--     frente a reintentos y publicaciones repetidas.
--   * `purge_old_notifications`: borra avisos antiguos; si `pg_cron` está
--     instalado se programa a diario, y si no se puede llamar a mano.
--
-- Solo toca `public.notification` y las funciones/triggers de avisos. No
-- modifica tablas, columnas, políticas ni datos ajenos a las notificaciones.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- 1. Un aviso como máximo por destinatario y tag
-- ---------------------------------------------------------------------------
-- Las versiones anteriores usaban el epoch de `confirmed_at` dentro del tag de
-- las listas, así que cada guardado creaba una fila nueva. Antes de crear el
-- índice se eliminan los duplicados exactos que ya hubiera (mismo destinatario
-- y mismo tag); se conserva siempre el más reciente.

delete from public.notification
 where id in (
   select id
     from (
       select id,
              row_number() over (
                partition by user_id, tag
                order by id desc
              ) as posicion
         from public.notification
     ) duplicados
    where duplicados.posicion > 1
 );

create unique index if not exists notification_user_tag_uniq
  on public.notification (user_id, tag);

-- ---------------------------------------------------------------------------
-- 2. Texto de una línea de turno
-- ---------------------------------------------------------------------------
-- Se usa en los dos triggers de publicación para que el formato sea idéntico
-- al que tenía el aviso de un solo turno.

create or replace function public.shift_notice_line(
  p_floor text,
  p_start_min integer,
  p_end_min integer
)
returns text
language sql
stable
as $$
  select case p_floor
           when 'planta_baja' then 'Planta baja'
           when 'karaoke' then 'Karaoke'
           when 'terraza' then 'Terraza'
           else coalesce(p_floor, '')
         end
      || ' · '
      || to_char(make_interval(mins => p_start_min), 'HH24:MI')
      || '–' || to_char(make_interval(mins => p_end_min), 'HH24:MI')
$$;

revoke all on function public.shift_notice_line(text, integer, integer)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Turnos publicados, agrupados por empleado
-- ---------------------------------------------------------------------------
-- Un trigger de sentencia ve todas las filas que ha tocado la misma orden SQL.
-- Así `publish_month`, que actualiza decenas de turnos en un solo UPDATE,
-- genera un aviso por empleado en lugar de uno por turno.
--
-- Los dos triggers comparten cuerpo salvo el origen de las filas:
--   * INSERT: turnos que ya nacen publicados.
--   * UPDATE: turnos que pasan de borrador (o cualquier otro estado) a
--     publicado. Las tablas de transición no admiten `UPDATE OF`, así que el
--     filtro por estado se hace en el WHERE.

create or replace function public.notify_shifts_published_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification (user_id, kind, title, body, tag, data)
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

create or replace function public.notify_shifts_published_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification (user_id, kind, title, body, tag, data)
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
    and (public.current_profile_id() is null
         or n.user_id <> public.current_profile_id())
  group by n.user_id
  on conflict (user_id, tag) do nothing;

  return null;
end $$;

drop trigger if exists shift_published_notice on public.shift;

drop trigger if exists shift_published_insert_notice on public.shift;
create trigger shift_published_insert_notice
after insert on public.shift
referencing new table as new_rows
for each statement
execute function public.notify_shifts_published_insert();

drop trigger if exists shift_published_update_notice on public.shift;
create trigger shift_published_update_notice
after update on public.shift
referencing old table as old_rows new table as new_rows
for each statement
execute function public.notify_shifts_published_update();

-- El trigger anterior ya no se usa.
drop function if exists public.notify_shift_published();

revoke all on function public.notify_shifts_published_insert()
  from public, anon, authenticated;
revoke all on function public.notify_shifts_published_update()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lista confirmada, una vez por lista
-- ---------------------------------------------------------------------------
-- `save_night` pone `confirmed_at = now()` en cada guardado, también al editar
-- una lista ya confirmada. El tag ya no lleva el epoch: la primera confirmación
-- crea el aviso y los guardados posteriores no lo repiten.
--
-- `current_profile_id()` dentro del trigger devuelve quién llamó a la RPC: se
-- usa para no avisar al dispositivo que acaba de guardar la lista.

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

  insert into public.notification (user_id, kind, title, body, tag, data)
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

drop trigger if exists night_confirmed_notice on public.night;
create trigger night_confirmed_notice
after insert or update of confirmed_at on public.night
for each row execute function public.notify_list_confirmed();

-- ---------------------------------------------------------------------------
-- 5. Retención
-- ---------------------------------------------------------------------------
-- Los avisos son efímeros: la campana solo muestra los 30 últimos. Borrar los
-- antiguos mantiene pequeño el índice y la carga inicial. Se llama desde
-- pg_cron (abajo) o a mano: `select public.purge_old_notifications(60);`.

create or replace function public.purge_old_notifications(
  p_days integer default 60
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  if p_days is null or p_days < 1 then
    raise exception 'Los días deben ser un entero mayor que cero';
  end if;

  delete from public.notification
   where created_at < now() - make_interval(days => p_days);

  get diagnostics v_deleted = row_count;
  return v_deleted;
end $$;

revoke all on function public.purge_old_notifications(integer)
  from public, anon, authenticated;
grant execute on function public.purge_old_notifications(integer)
  to service_role;

-- Si el proyecto tiene pg_cron habilitado, se programa la limpieza diaria. Si
-- no, la función queda disponible para llamarla desde el panel o un cron
-- externo.
do $$
begin
  if to_regclass('cron.job') is null then
    raise notice
      'pg_cron no está instalado: llama a public.purge_old_notifications(60) a mano o prográmalo fuera.';
    return;
  end if;

  if exists (select 1 from cron.job where jobname = 'purge-notifications') then
    perform cron.unschedule('purge-notifications');
  end if;

  perform cron.schedule(
    'purge-notifications',
    '30 4 * * *',
    'select public.purge_old_notifications(60)'
  );
end $$;

notify pgrst, 'reload schema';
