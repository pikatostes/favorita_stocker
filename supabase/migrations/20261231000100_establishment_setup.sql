-- ============================================================================
-- 0032 — Plantas, horario y logotipo de cada establecimiento
--
-- Hasta ahora todos los locales compartían las tres plantas, los días, las
-- horas y el logotipo de La Favorita. Pasan a ser datos de cada local:
--
--   floor          plantas del local (`establishment_id`, `key`), en orden. La
--                  primera activa es la principal: ahí trabaja mantenimiento.
--                  Una planta con historial no se borra: se retira
--                  (`active = false`) y sus datos conservan el nombre.
--   establishment  días y horas de apertura, y `logo_path`.
--
-- `floor.own_stock` generaliza la terraza: como mucho una planta por local
-- puede llevar su propio stock (`product.unit_in_terrace_stock`).
--
-- Los locales que ya existen conservan exactamente lo que tenían. Los nuevos
-- empiezan con una planta («Sala») y un horario genérico que se cambia en
-- Cuenta → Configurar local.
--
-- Se ejecuta entera o no se ejecuta: no la apliques por trozos. Va antes de
-- desplegar la app y la Edge Function `admin-users`.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- Horario y logotipo
-- ---------------------------------------------------------------------------

-- Minutos desde medianoche. `day_start_min` es el cambio de jornada: lo que
-- pasa antes de esa hora pertenece al servicio del día anterior.
alter table public.establishment
  add column open_weekdays smallint[] not null default '{1,2,3,4,5,6,7}',
  add column open_min smallint not null default 720,
  add column change_min smallint not null default 1080,
  add column close_min smallint not null default 0,
  add column day_start_min smallint not null default 360,
  add column logo_path text;

update public.establishment
   set open_weekdays = '{5,6}', open_min = 960, change_min = 1260,
       close_min = 240, day_start_min = 960;

-- El logotipo que ya venía dentro de la app.
update public.establishment
   set logo_path = 'asset:lib/img/la-favorita-logo.png'
 where name = 'La Favorita';

alter table public.establishment
  add constraint establishment_open_weekdays_check check (
    cardinality(open_weekdays) > 0
    and open_weekdays <@ '{1,2,3,4,5,6,7}'::smallint[]
  ),
  add constraint establishment_hours_check check (
    least(open_min, change_min, close_min, day_start_min) >= 0
    and greatest(open_min, change_min, close_min, day_start_min) < 1440
    -- Apertura, cambio y cierre van en ese orden, aunque crucen medianoche.
    and mod(change_min - open_min + 1440, 1440) > 0
    and mod(close_min - open_min + 1440, 1440)
        > mod(change_min - open_min + 1440, 1440)
    -- La jornada empieza con el local cerrado.
    and day_start_min <= open_min
    and (close_min > open_min or close_min <= day_start_min)
  );

grant select (
  open_weekdays, open_min, change_min, close_min, day_start_min, logo_path
) on public.establishment to authenticated;

-- ---------------------------------------------------------------------------
-- Plantas por establecimiento
-- ---------------------------------------------------------------------------

alter table public.establishment_member
  drop constraint establishment_member_floor_fkey,
  alter column floor drop default;
alter table public.purchase_order drop constraint purchase_order_floor_fkey;
alter table public.shift drop constraint shift_floor_check;
alter table public.incident drop constraint incident_floor_check;
alter table public.night
  drop constraint night_floor_check,
  alter column floor drop default;

drop table public.floor;

create table public.floor (
  establishment_id bigint not null
    references public.establishment(id) on delete cascade,
  key text not null check (key ~ '^[a-z0-9_]{1,40}$'),
  name text not null check (btrim(name) <> '' and length(name) <= 30),
  -- Para los controles compactos del móvil.
  short_name text not null
    check (btrim(short_name) <> '' and length(short_name) <= 8),
  icon text not null default 'storefront' check (length(icon) <= 30),
  position smallint not null default 0,
  active boolean not null default true,
  own_stock boolean not null default false,
  -- Días en que la planta entra directamente en el segundo tramo.
  late_weekdays smallint[] not null default '{}'
    check (late_weekdays <@ '{1,2,3,4,5,6,7}'::smallint[]),
  -- Personas mínimas por tramo al generar el horario.
  min_open smallint not null default 1 check (min_open between 0 and 20),
  min_peak smallint not null default 1 check (min_peak between 0 and 20),
  primary key (establishment_id, key),
  check (active or not own_stock)
);

create unique index floor_own_stock_key
  on public.floor(establishment_id) where own_stock;

insert into public.floor (
  establishment_id, key, name, short_name, icon, position, own_stock,
  late_weekdays, min_open, min_peak
)
select e.id, f.*
  from public.establishment e
 cross join (values
   ('planta_baja', 'Planta baja', 'P.B.', 'storefront', 0::smallint, false,
    '{}'::smallint[], 1::smallint, 1::smallint),
   ('karaoke', 'Karaoke', 'Kar.', 'mic', 1::smallint, false,
    '{}'::smallint[], 1::smallint, 1::smallint),
   ('terraza', 'Terraza', 'Terr.', 'deck', 2::smallint, true,
    '{5}'::smallint[], 2::smallint, 2::smallint)
 ) f;

alter table public.establishment_member
  add constraint establishment_member_floor_fkey
    foreign key (establishment_id, floor)
    references public.floor(establishment_id, key);
alter table public.purchase_order
  add constraint purchase_order_floor_fkey
    foreign key (establishment_id, floor)
    references public.floor(establishment_id, key);
alter table public.shift
  add constraint shift_floor_fkey foreign key (establishment_id, floor)
    references public.floor(establishment_id, key);
alter table public.incident
  add constraint incident_floor_fkey foreign key (establishment_id, floor)
    references public.floor(establishment_id, key);
alter table public.night
  add constraint night_floor_fkey foreign key (establishment_id, floor)
    references public.floor(establishment_id, key);

comment on column public.product.unit_in_terrace_stock is
  'Stock de la planta con `floor.own_stock` (nació para la terraza).';

-- Solo lectura desde la app: se cambia con `save_establishment_setup`.
revoke all on public.floor from public, anon, authenticated;
grant select on public.floor to authenticated;
grant all on public.floor to service_role;

alter table public.floor enable row level security;
create policy floor_read on public.floor
  for select to authenticated
  using (establishment_id = (select public.current_establishment_id()));

do $$
begin
  alter publication supabase_realtime add table public.floor;
exception
  when duplicate_object then null;
end $$;

-- Planta principal: la primera activa.
create function public.main_floor(p_establishment_id bigint)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select key from public.floor
   where establishment_id = p_establishment_id and active
   order by position, key
   limit 1;
$$;

-- ¿Es una planta en uso del local activo?
create function public.is_open_floor(p_key text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.floor
     where establishment_id = public.current_establishment_id()
       and key = p_key and active
  );
$$;

-- Nombre de la planta para los avisos.
create function public.floor_label(p_establishment_id bigint, p_key text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select name from public.floor
      where establishment_id = p_establishment_id and key = p_key),
    p_key, ''
  );
$$;

create function public.shift_notice_line(
  p_establishment_id bigint, p_floor text, p_start_min int, p_end_min int
)
returns text
language sql
stable
set search_path = public
as $$
  select public.floor_label(p_establishment_id, p_floor)
      || ' · ' || public.shift_time_range(p_start_min, p_end_min)
$$;

revoke all on function public.main_floor(bigint),
  public.is_open_floor(text), public.floor_label(bigint, text),
  public.shift_notice_line(bigint, text, int, int)
  from public, anon, authenticated;

-- Mantenimiento trabaja en la planta principal, y quien no tiene planta
-- (alguien que se acaba de unir) empieza en ella.
create or replace function public.enforce_maintenance_floor()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.job_position = 'manteni' or new.floor is null then
    new.floor := public.main_floor(new.establishment_id);
  end if;
  return new;
end $$;

revoke all on function public.enforce_maintenance_floor()
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- La cuenta de la sesión incluye la configuración de su local
-- ---------------------------------------------------------------------------

create or replace view public.own_profile_view
with (security_invoker = true)
as
select
  u.id,
  u.auth_id,
  u.name,
  u.surname,
  u.email,
  coalesce(m.role, 'employee') as role,
  u.active::int as active,
  coalesce(m.opener, false)::int as opener,
  coalesce(m.working_days, '') as working_days,
  u.must_change_password,
  m.floor,
  m.job_position,
  p.name as job_position_name,
  u.avatar_path,
  m.establishment_id,
  e.name as establishment_name,
  coalesce(e.owner_id = u.id, false) as is_owner,
  case when e.id is not null then jsonb_build_object(
    'open_weekdays', to_jsonb(e.open_weekdays),
    'open_min', e.open_min,
    'change_min', e.change_min,
    'close_min', e.close_min,
    'day_start_min', e.day_start_min,
    'logo_path', e.logo_path,
    'floors', (
      select jsonb_agg(
               to_jsonb(f) - 'establishment_id' - 'position'
               order by f.active desc, f.position, f.key
             )
        from public.floor f
       where f.establishment_id = e.id
    )
  ) end as setup
from public.profiles u
left join public.establishment_member m
  on m.user_id = u.id
 and m.establishment_id = public.current_establishment_id()
left join public.establishment e on e.id = m.establishment_id
left join public.job_position p on p.key = m.job_position
where u.auth_id = auth.uid();

-- ---------------------------------------------------------------------------
-- Guardar la configuración
-- ---------------------------------------------------------------------------

-- Guarda días, horas y la lista completa de plantas, en orden. Las plantas que
-- falten se borran o, si tienen historial, se retiran. Las que no traen `key`
-- son nuevas (o recuperan una retirada con el mismo nombre).
create function public.save_establishment_setup(p_setup jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_est bigint := public.current_establishment_id();
  v_floors jsonb := p_setup->'floors';
  v_keys text[] := '{}';
  v_old_stock text;
  v_new_stock text;
  v_main text;
  v_floor record;
  v_name text;
  v_base text;
  v_key text;
  v_n int;
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede cambiar el establecimiento';
  end if;
  if jsonb_typeof(v_floors) is distinct from 'array'
     or jsonb_array_length(v_floors) not between 1 and 20 then
    raise exception 'El local necesita entre 1 y 20 plantas';
  end if;

  -- Dos administradores guardando a la vez van uno detrás de otro.
  perform 1 from public.establishment where id = v_est for update;

  begin
    update public.establishment set
      open_weekdays = coalesce((
        select array_agg(distinct d::smallint order by d::smallint)
          from jsonb_array_elements_text(p_setup->'open_weekdays') d
      ), '{}'),
      open_min = (p_setup->>'open_min')::smallint,
      change_min = (p_setup->>'change_min')::smallint,
      close_min = (p_setup->>'close_min')::smallint,
      day_start_min = (p_setup->>'day_start_min')::smallint
    where id = v_est;
  exception
    when check_violation or not_null_violation then
      raise exception 'Revisa los días y las horas de apertura';
  end;

  if exists (
    select 1 from jsonb_array_elements(v_floors) f
     group by lower(btrim(f->>'name')) having count(*) > 1
  ) then
    raise exception 'Hay dos plantas con el mismo nombre';
  end if;
  if (select count(*) from jsonb_array_elements(v_floors) f
       where (f->>'own_stock')::boolean) > 1 then
    raise exception 'Solo una planta puede llevar stock propio';
  end if;

  select key into v_old_stock from public.floor
   where establishment_id = v_est and own_stock
   for update;
  -- Se vuelve a marcar abajo: así el índice único no ve dos a la vez.
  update public.floor set own_stock = false
   where establishment_id = v_est and own_stock;

  for v_floor in
    select f as item, n
      from jsonb_array_elements(v_floors) with ordinality as t(f, n)
     -- Primero las que ya existen, para que una nueva no les quite la clave.
     order by (nullif(f->>'key', '') is null), n
  loop
    v_name := btrim(coalesce(v_floor.item->>'name', ''));
    v_key := nullif(v_floor.item->>'key', '');
    if v_name = '' or length(v_name) > 30 then
      raise exception 'El nombre de la planta debe tener entre 1 y 30 caracteres';
    end if;

    if v_key is null then
      select key into v_key from public.floor
       where establishment_id = v_est and not active
         and lower(name) = lower(v_name) and key <> all (v_keys)
       limit 1;
    elsif not exists (
      select 1 from public.floor where establishment_id = v_est and key = v_key
    ) then
      raise exception 'Una de las plantas ya no existe. Vuelve a abrir la configuración';
    end if;
    if v_key = any (v_keys) then
      raise exception 'Hay una planta repetida';
    end if;

    if v_key is null then
      v_base := left(btrim(regexp_replace(
        translate(lower(v_name), 'áàéèíìóòúùüñç', 'aaeeiioouuunc'),
        '[^a-z0-9]+', '_', 'g'
      ), '_'), 30);
      if v_base = '' then
        v_base := 'planta';
      end if;
      v_key := v_base;
      v_n := 1;
      while exists (
        select 1 from public.floor
         where establishment_id = v_est and key = v_key
      ) loop
        v_n := v_n + 1;
        v_key := v_base || '_' || v_n;
      end loop;
    end if;

    begin
      insert into public.floor as cur (
        establishment_id, key, name, short_name, icon, position, active,
        own_stock, late_weekdays, min_open, min_peak
      )
      values (
        v_est, v_key, v_name,
        left(coalesce(nullif(btrim(v_floor.item->>'short_name'), ''), v_name), 8),
        coalesce(nullif(v_floor.item->>'icon', ''), 'storefront'),
        v_floor.n, true,
        coalesce((v_floor.item->>'own_stock')::boolean, false),
        coalesce((
          select array_agg(distinct d::smallint order by d::smallint)
            from jsonb_array_elements_text(
              coalesce(v_floor.item->'late_weekdays', '[]')
            ) d
        ), '{}'),
        coalesce((v_floor.item->>'min_open')::smallint, 1),
        coalesce((v_floor.item->>'min_peak')::smallint, 1)
      )
      on conflict (establishment_id, key) do update set
        name = excluded.name,
        short_name = excluded.short_name,
        icon = excluded.icon,
        position = excluded.position,
        active = true,
        own_stock = excluded.own_stock,
        late_weekdays = excluded.late_weekdays,
        min_open = excluded.min_open,
        min_peak = excluded.min_peak;
    exception
      when check_violation then
        raise exception 'Revisa los datos de la planta «%»', v_name;
    end;
    v_keys := v_keys || v_key;
  end loop;

  -- Un turno pendiente en una planta que desaparece se quedaría sin sitio.
  select f.name into v_name
    from public.floor f
   where f.establishment_id = v_est and f.active and f.key <> all (v_keys)
     and exists (
       select 1 from public.shift s
        where s.establishment_id = v_est and s.floor = f.key
          and s.date >= current_date
     )
   limit 1;
  if v_name is not null then
    raise exception 'Hay turnos desde hoy en «%»: muévelos o bórralos antes de quitar la planta', v_name;
  end if;

  update public.floor set active = false
   where establishment_id = v_est and active and key <> all (v_keys);

  -- El equipo de una planta retirada, y mantenimiento, a la principal.
  v_main := public.main_floor(v_est);
  update public.establishment_member
     set floor = v_main
   where establishment_id = v_est
     and floor <> v_main
     and (job_position = 'manteni' or floor <> all (v_keys));

  -- Sin historial no hace falta conservarla.
  delete from public.floor f
   where f.establishment_id = v_est and not f.active
     and not exists (select 1 from public.night x
                      where x.establishment_id = v_est and x.floor = f.key)
     and not exists (select 1 from public.shift x
                      where x.establishment_id = v_est and x.floor = f.key)
     and not exists (select 1 from public.incident x
                      where x.establishment_id = v_est and x.floor = f.key)
     and not exists (select 1 from public.purchase_order x
                      where x.establishment_id = v_est and x.floor = f.key);

  -- Si la planta con stock propio deja de tenerlo, sus unidades vuelven al
  -- stock general: no se pierden ni aparecen en otra planta.
  select key into v_new_stock from public.floor
   where establishment_id = v_est and own_stock;
  if v_old_stock is not null and v_old_stock is distinct from v_new_stock then
    update public.product
       set unit_in_stock = unit_in_stock + unit_in_terrace_stock,
           unit_in_terrace_stock = 0,
           updated_at = now()
     where establishment_id = v_est and unit_in_terrace_stock <> 0;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Logotipo
--
-- Ruta: logos/<establishment_id>/<timestamp>.<ext>
-- ---------------------------------------------------------------------------

insert into storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
)
values (
  'logos', 'logos', true, 2 * 1024 * 1024,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create policy logos_admin_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'logos' and public.is_admin()
    and (storage.foldername(name))[1] = public.current_establishment_id()::text
  );
create policy logos_admin_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'logos' and public.is_admin()
    and (storage.foldername(name))[1] = public.current_establishment_id()::text
  );
create policy logos_admin_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'logos' and public.is_admin()
    and (storage.foldername(name))[1] = public.current_establishment_id()::text
  );

create function public.set_establishment_logo(p_path text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_est bigint := public.current_establishment_id();
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede cambiar el logotipo';
  end if;
  if p_path is not null and split_part(p_path, '/', 1) <> v_est::text then
    raise exception 'Ruta de imagen no válida';
  end if;
  update public.establishment
     set logo_path = nullif(btrim(p_path), '')
   where id = v_est;
end $$;

revoke all on function public.save_establishment_setup(jsonb),
  public.set_establishment_logo(text) from public, anon;
grant execute on function public.save_establishment_setup(jsonb),
  public.set_establishment_logo(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Funciones que tenían las tres plantas escritas dentro
-- ---------------------------------------------------------------------------

create or replace function public.create_establishment(p_name text)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user bigint := public.current_profile_id();
  v_name text := btrim(coalesce(p_name, ''));
  v_id bigint;
begin
  if v_user is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  if v_name = '' or length(v_name) > 80 then
    raise exception 'El nombre debe tener entre 1 y 80 caracteres';
  end if;

  insert into public.establishment (name, owner_id)
  values (v_name, v_user)
  returning id into v_id;

  insert into public.floor (establishment_id, key, name, short_name)
  values (v_id, 'sala', 'Sala', 'Sala');

  insert into public.establishment_member (establishment_id, user_id, role)
  values (v_id, v_user, 'admin');

  insert into public.category (establishment_id, name)
  values (v_id, 'Cervezas y similares'), (v_id, 'Refrescos y zumos'),
         (v_id, 'Alcohol'), (v_id, 'Otros');

  insert into public.box_type (
    establishment_id, type, units_per_box, size, height, width, format,
    trip_capacity, is_bottle
  )
  values
    (v_id, 'Cerveza', 24, 1, 1, 1, 2, 5, false),
    (v_id, 'Cerveza grande', 24, 2, 1, 1, 2, 5, false),
    (v_id, 'Cola', 24, 1, 0.5, 1, 1, 6, false),
    (v_id, 'Agua', 20, 2, 1, 1, 3, 5, false),
    (v_id, 'Energética', 24, 2, 1, 1, 4, 5, false),
    (v_id, 'Botella', 1, 1, 1, 1, 1, 24, true);

  insert into public.measure_unit (establishment_id, name, factor)
  values (v_id, 'Unidad', 1), (v_id, 'Botella 0,7 L', 1),
         (v_id, 'Botella 1 L', 1), (v_id, 'Caja de 20', 20),
         (v_id, 'Caja de 24', 24);

  update public.profiles set active_establishment_id = v_id where id = v_user;
  return v_id;
end $$;

create or replace function public.save_night(p_date date, p_floor text, p_items jsonb, p_night_id bigint DEFAULT NULL::bigint)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_est bigint := public.current_establishment_id();
  v_night_id bigint := p_night_id;
  v_floor text := coalesce(
    nullif(trim(p_floor), ''),
    public.main_floor(public.current_establishment_id())
  );
  v_own_stock boolean;
  v_missing text;
begin
  if v_est is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  -- Una planta retirada conserva sus listas, pero no admite nuevas.
  if p_night_id is null and not public.is_open_floor(v_floor) then
    raise exception 'La planta no es válida';
  end if;

  -- Los productos tienen que ser de este local.
  if exists (
    select 1
      from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
     where not exists (
       select 1 from public.product p
        where p.id = (e->>'product_id')::bigint
          and p.establishment_id = v_est
     )
  ) then
    raise exception 'Producto no encontrado';
  end if;

  -- Serializa la creación de listas de la misma noche y planta para que dos
  -- guardados simultáneos no calculen el mismo número.
  perform pg_advisory_xact_lock(
    hashtext(v_est || ':' || p_date::text || ':' || v_floor)
  );

  if v_night_id is not null then
    -- Al editar manda la planta guardada en la lista, no la que envíe la app.
    select id, floor into v_night_id, v_floor
      from public.night
     where id = p_night_id and establishment_id = v_est
     for update;
    if v_night_id is null then
      raise exception 'Lista no encontrada';
    end if;

    -- Guardar una lista editada reabre su jornada y marca la confirmación.
    update public.night
       set finalized_at = null,
           confirmed_at = now()
     where id = v_night_id;
  else
    insert into public.night (date, floor, list_no, confirmed_at)
    values (
      p_date,
      v_floor,
      coalesce(
        (select max(list_no) from public.night
          where establishment_id = v_est
            and date = p_date and floor = v_floor),
        0
      ) + 1,
      now()
    )
    returning id into v_night_id;
  end if;

  -- `for share`: la configuración no cambia de stock a media lista.
  select own_stock into v_own_stock
    from public.floor
   where establishment_id = v_est and key = v_floor
   for share;

  -- El stock disponible debe cubrir la lista nueva una vez devuelto lo que
  -- consumía esta misma lista (si se está editando). La planta con stock
  -- propio mira el suyo; el resto, el general.
  if v_own_stock then
    select p.name into v_missing
      from public.product p
      left join (
        select product_id, sum(quantity)::int as quantity
          from public.consumption
         where night_id = v_night_id
         group by product_id
      ) prev_cons on prev_cons.product_id = p.id
      left join (
        select (e->>'product_id')::bigint as product_id,
               sum((e->>'quantity')::int) as quantity
          from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
         where (e->>'quantity')::int > 0
         group by 1
      ) next_cons on next_cons.product_id = p.id
     where (prev_cons.product_id is not null or next_cons.product_id is not null)
       and p.unit_in_terrace_stock + coalesce(prev_cons.quantity, 0)
           < coalesce(next_cons.quantity, 0)
     limit 1;
  else
    select p.name into v_missing
      from public.product p
      left join (
        select product_id, sum(quantity)::int as quantity
          from public.consumption
         where night_id = v_night_id
         group by product_id
      ) prev_cons on prev_cons.product_id = p.id
      left join (
        select (e->>'product_id')::bigint as product_id,
               sum((e->>'quantity')::int) as quantity
          from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
         where (e->>'quantity')::int > 0
         group by 1
      ) next_cons on next_cons.product_id = p.id
     where (prev_cons.product_id is not null or next_cons.product_id is not null)
       and p.unit_in_stock + coalesce(prev_cons.quantity, 0)
           < coalesce(next_cons.quantity, 0)
     limit 1;
  end if;

  if v_missing is not null then
    if v_own_stock then
      raise exception 'Stock insuficiente en % para %',
        public.floor_label(v_est, v_floor), v_missing;
    end if;
    raise exception 'Stock insuficiente para %', v_missing;
  end if;

  if v_own_stock then
    -- Devuelve a la planta lo que consumía esta lista y descuenta lo nuevo.
    -- El stock general no se toca.
    update public.product p
       set unit_in_terrace_stock = p.unit_in_terrace_stock + d.delta,
           updated_at = now()
      from (
        select product_id, sum(delta)::int as delta
          from (
            select product_id, sum(quantity)::int as delta
              from public.consumption
             where night_id = v_night_id
             group by product_id
            union all
            select (e->>'product_id')::bigint,
                   -sum((e->>'quantity')::int) as delta
              from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
             where (e->>'quantity')::int > 0
             group by 1
          ) x
         group by product_id
      ) d
     where p.id = d.product_id;
  else
    -- Devuelve al stock general lo que tenía esta lista antes de editarla.
    update public.product p
       set unit_in_stock = p.unit_in_stock + o.quantity,
           updated_at = now()
      from (
        select product_id, sum(quantity)::int as quantity
          from public.consumption
         where night_id = v_night_id
         group by product_id
      ) o
     where p.id = o.product_id;

    -- Descuenta del stock general la lista guardada.
    update public.product p
       set unit_in_stock = p.unit_in_stock - n.quantity,
           updated_at = now()
      from (
        select (e->>'product_id')::bigint as product_id,
               sum((e->>'quantity')::int) as quantity
          from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
         where (e->>'quantity')::int > 0
         group by 1
      ) n
     where p.id = n.product_id;
  end if;

  delete from public.consumption where night_id = v_night_id;

  insert into public.consumption (night_id, product_id, quantity)
  select
    v_night_id,
    (e->>'product_id')::bigint,
    (e->>'quantity')::int
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
  where (e->>'quantity')::int > 0;

  -- Al editar la lista, el montaje conserva solo los productos que siguen en
  -- ella. Los que se quitan o se añaden de nuevo empiezan sin marcar.
  update public.night n
     set mounted_products = coalesce((
           select array_agg(distinct pid)
             from unnest(n.mounted_products) pid
            where pid is not null
              and pid in (
                select (e->>'product_id')::bigint
                  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) e
              )
         ), '{}'::bigint[])
   where n.id = v_night_id;

  return v_night_id;
end $$;

create or replace function public.save_incident(p_id bigint, p_floor text, p_category text, p_title text, p_description text, p_status text)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile_id bigint := public.current_profile_id();
  v_owner bigint;
  v_status text;
  v_id bigint;
begin
  if v_profile_id is null or public.current_establishment_id() is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  if coalesce(btrim(p_title), '') = '' then
    raise exception 'El título es obligatorio';
  end if;
  if not public.is_open_floor(p_floor)
     and not exists (
       select 1 from public.incident
        where id = p_id and floor = p_floor
          and establishment_id = public.current_establishment_id()
     ) then
    raise exception 'La planta no es válida';
  end if;
  if p_category not in (
    'electrodomestico', 'electricidad', 'fontaneria',
    'mobiliario', 'limpieza', 'stock', 'otro'
  ) then
    raise exception 'La categoría no es válida';
  end if;

  if p_id is null then
    -- El autor siempre es quien declara la incidencia.
    insert into public.incident (
      user_id, floor, category, title, description, status
    )
    values (
      v_profile_id,
      p_floor,
      p_category,
      left(btrim(p_title), 120),
      left(coalesce(btrim(p_description), ''), 2000),
      'abierta'
    )
    returning id into v_id;
    return v_id;
  end if;

  select user_id, status into v_owner, v_status
    from public.incident
   where id = p_id
     and establishment_id = public.current_establishment_id()
   for update;

  if v_owner is null then
    raise exception 'Incidencia no encontrada';
  end if;

  if public.is_admin() then
    v_status := coalesce(nullif(btrim(p_status), ''), v_status);
    if v_status not in ('abierta', 'en_proceso', 'resuelta') then
      raise exception 'El estado no es válido';
    end if;
  else
    if v_owner <> v_profile_id then
      raise exception 'Solo puedes editar tus propias incidencias';
    end if;
    if v_status <> 'abierta' then
      raise exception 'Solo se pueden editar las incidencias abiertas';
    end if;
  end if;

  update public.incident set
    floor = p_floor,
    category = p_category,
    title = left(btrim(p_title), 120),
    description = left(coalesce(btrim(p_description), ''), 2000),
    status = v_status,
    resolved_at = case
      when v_status = 'resuelta' then coalesce(resolved_at, now())
      else null
    end
  where id = p_id
  returning id into v_id;

  return v_id;
end $$;

create or replace function public.save_purchase_order(p_id bigint, p_supplier_id bigint, p_floor text, p_notes text, p_lines jsonb)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id bigint := p_id;
  v_supplier text := '';
  v_expected int := jsonb_array_length(coalesce(p_lines, '[]'::jsonb));
  v_inserted int;
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede gestionar los pedidos';
  end if;
  if v_expected = 0 then
    raise exception 'Añade al menos un producto al pedido';
  end if;
  if p_floor is not null
     and not public.is_open_floor(p_floor)
     and not exists (
       select 1 from public.purchase_order
        where id = p_id and floor = p_floor
          and establishment_id = public.current_establishment_id()
     ) then
    raise exception 'La planta no es válida';
  end if;
  if p_supplier_id is not null then
    select name into v_supplier
      from public.supplier
     where id = p_supplier_id
       and establishment_id = public.current_establishment_id();
    if v_supplier is null then
      raise exception 'Proveedor no encontrado';
    end if;
  end if;

  if v_id is null then
    insert into public.purchase_order (
      supplier_id, supplier_name, floor, notes, created_by
    )
    values (
      p_supplier_id, v_supplier, p_floor,
      left(btrim(coalesce(p_notes, '')), 1000), public.current_profile_id()
    )
    returning id into v_id;
  else
    perform public.lock_purchase_order(v_id, 'pendiente');
    update public.purchase_order set
      supplier_id = p_supplier_id,
      supplier_name = v_supplier,
      floor = p_floor,
      notes = left(btrim(coalesce(p_notes, '')), 1000)
    where id = v_id;
    delete from public.purchase_order_line where order_id = v_id;
  end if;

  insert into public.purchase_order_line (
    order_id, product_id, product_name, measure_id, measure_name, factor,
    quantity
  )
  select v_id, p.id, p.name, m.id, m.name, m.factor, l.quantity
    from jsonb_to_recordset(p_lines)
      as l(product_id bigint, measure_id bigint, quantity int)
    join public.product p
      on p.id = l.product_id and p.establishment_id = public.current_establishment_id()
    join public.measure_unit m
      on m.id = l.measure_id and m.establishment_id = public.current_establishment_id();
  get diagnostics v_inserted = row_count;
  if v_inserted <> v_expected then
    raise exception 'Algún producto o unidad de medida ya no existe';
  end if;

  return v_id;
end $$;

create or replace function public.finalize_purchase_order(p_id bigint, p_line_ids bigint[], p_add_stock boolean)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_child bigint;
  v_own_stock boolean;
begin
  perform public.set_purchase_order_received(p_id, p_line_ids);

  if p_add_stock then
    select exists (
      select 1
        from public.purchase_order o
        join public.floor f
          on f.establishment_id = o.establishment_id and f.key = o.floor
       where o.id = p_id and f.own_stock
    ) into v_own_stock;

    update public.product p
       set unit_in_stock = p.unit_in_stock
             + case when v_own_stock then 0 else l.quantity * l.factor end,
           unit_in_terrace_stock = p.unit_in_terrace_stock
             + case when v_own_stock then l.quantity * l.factor else 0 end,
           updated_at = now()
      from public.purchase_order_line l
     where l.order_id = p_id and l.received and p.id = l.product_id;
  end if;

  if exists (
    select 1 from public.purchase_order_line
     where order_id = p_id and not received
  ) then
    insert into public.purchase_order (
      supplier_id, supplier_name, floor, parent_id, created_by
    )
    select supplier_id, supplier_name, floor, id, public.current_profile_id()
      from public.purchase_order
     where id = p_id
    returning id into v_child;

    insert into public.purchase_order_line (
      order_id, product_id, product_name, measure_id, measure_name, factor,
      quantity
    )
    select v_child, product_id, product_name, measure_id, measure_name, factor,
           quantity
      from public.purchase_order_line
     where order_id = p_id and not received;
  end if;

  update public.purchase_order
     set status = 'recibido', received_at = now()
   where id = p_id;

  return v_child;
end $$;

create or replace function public.adjust_product_terrace_stock(p_product_id bigint, p_delta integer)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_stock int;
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede cambiar el stock';
  end if;
  if p_delta is null or p_delta = 0 then
    select unit_in_terrace_stock into v_stock
      from public.product
     where id = p_product_id
     and establishment_id = public.current_establishment_id();
    if v_stock is null then
      raise exception 'Producto no encontrado';
    end if;
    return v_stock;
  end if;

  select unit_in_terrace_stock into v_stock
    from public.product
   where id = p_product_id
     and establishment_id = public.current_establishment_id()
   for update;

  if v_stock is null then
    raise exception 'Producto no encontrado';
  end if;
  if v_stock + p_delta < 0 then
    raise exception 'El stock propio de la planta no puede quedar por debajo de cero';
  end if;

  update public.product
     set unit_in_terrace_stock = v_stock + p_delta,
         updated_at = now()
   where id = p_product_id
     and establishment_id = public.current_establishment_id();

  return v_stock + p_delta;
end $$;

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
  v_floor := public.floor_label(new.establishment_id, new.floor);
  v_category := case new.category
    when 'electrodomestico' then 'Electrodoméstico'
    when 'electricidad' then 'Electricidad'
    when 'fontaneria' then 'Fontanería'
    when 'mobiliario' then 'Mobiliario'
    when 'limpieza' then 'Limpieza'
    when 'stock' then 'Stock'
    else 'Otro'
  end;

  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    p.establishment_id,
    p.user_id,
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
  from public.establishment_member p
  where p.establishment_id = new.establishment_id
    and p.active
    and (p.role = 'admin' or p.job_position = 'manteni')
    and p.user_id <> new.user_id
    and (v_actor is null or p.user_id <> v_actor)
  on conflict (user_id, establishment_id, tag) do nothing;

  return new;
end $$;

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

  v_floor := public.floor_label(new.establishment_id, new.floor);

  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  values (
    new.establishment_id,
    new.user_id,
    'incident_resolved',
    'Incidencia resuelta',
    new.title || ' · ' || v_floor,
    'incident-resolved-' || new.id || '-' || txid_current(),
    jsonb_build_object('incident_id', new.id)
  )
  on conflict (user_id, establishment_id, tag) do nothing;

  return new;
end $$;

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

  v_floor := public.floor_label(new.establishment_id, new.floor);

  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    p.establishment_id,
    p.user_id,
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
  from public.establishment_member p
  where p.establishment_id = new.establishment_id
    and p.active
    and (p.role = 'admin' or p.job_position = 'manteni')
    and (v_actor is null or p.user_id <> v_actor)
  on conflict (user_id, establishment_id, tag) do nothing;

  return new;
end $$;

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

  v_floor := public.floor_label(new.establishment_id, new.floor);

  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    p.establishment_id,
    p.user_id,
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
  from public.establishment_member p
  where p.establishment_id = new.establishment_id
    and p.active
    and p.role = 'admin'
    and (v_actor is null or p.user_id <> v_actor)
  on conflict (user_id, establishment_id, tag) do nothing;

  return new;
end $$;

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

  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    o.establishment_id,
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
             public.shift_notice_line(o.establishment_id, o.floor, o.start_min, o.end_min),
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
  group by o.establishment_id, o.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  return null;
end $$;

create or replace function public.notify_shifts_published_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    n.establishment_id,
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
             public.shift_notice_line(n.establishment_id, n.floor, n.start_min, n.end_min),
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
  group by n.establishment_id, n.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  return null;
end $$;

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
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    n.establishment_id,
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
             public.shift_notice_line(n.establishment_id, n.floor, n.start_min, n.end_min),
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
  group by n.establishment_id, n.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  -- 2) Un turno ya publicado cambia de dueño: aviso al nuevo dueño.
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    n.establishment_id,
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
             public.shift_notice_line(n.establishment_id, n.floor, n.start_min, n.end_min),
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
  group by n.establishment_id, n.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  -- 3) Mismo dueño y cambia fecha, planta u horario.
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    n.establishment_id,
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
                 public.floor_label(n.establishment_id, n.floor) || ' · '
                 || public.shift_time_range(o.start_min, o.end_min)
                 || ' → '
                 || public.shift_time_range(n.start_min, n.end_min)
               else
                 public.shift_notice_line(o.establishment_id, o.floor, o.start_min, o.end_min)
                 || ' → '
                 || public.shift_notice_line(n.establishment_id, n.floor, n.start_min, n.end_min)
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
  group by n.establishment_id, n.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  -- 4) Vuelve a borrador o se reasigna: aviso al dueño anterior.
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    o.establishment_id,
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
             public.shift_notice_line(o.establishment_id, o.floor, o.start_min, o.end_min),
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
  group by o.establishment_id, o.user_id
  on conflict (user_id, establishment_id, tag) do nothing;

  return null;
end $$;

drop function public.shift_notice_line(text, int, int);
drop function public.shift_floor_label(text);

notify pgrst, 'reload schema';

commit;
