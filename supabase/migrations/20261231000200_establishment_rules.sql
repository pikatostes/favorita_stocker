-- ============================================================================
-- 0033 — Reglas de trabajo de cada establecimiento
--
-- Quedaban escritas en el código las normas de La Favorita. Pasan a ser datos
-- de cada local, con los mismos valores de partida:
--
--   break_*            descansos: minutos y a partir de cuánta duración.
--   allow_full_shifts  si el horario puede generar turnos completos.
--   forecast_margin    margen de la previsión, en %.
--   low_stock_boxes    cajas por debajo de las que se avisa (0 = solo agotado).
--   position_names     nombre visible de los puestos, {"manteni": "..."}.
--
-- Va después de 0032 y antes de publicar la app. Se ejecuta entera.
-- ============================================================================

begin;

alter table public.establishment
  add column break_short_after smallint not null default 360,
  add column break_short smallint not null default 25,
  add column break_long_after smallint not null default 480,
  add column break_long smallint not null default 40,
  add column break_all_shifts boolean not null default false,
  add column allow_full_shifts boolean not null default true,
  add column forecast_margin smallint not null default 10,
  add column low_stock_boxes smallint not null default 1,
  add column position_names jsonb not null default '{}',
  add constraint establishment_breaks_check check (
    break_short_after between 0 and 1440
    and break_long_after between 0 and 1440
    and break_short_after < break_long_after
    and break_short between 0 and 180
    and break_long between 0 and 180
  ),
  add constraint establishment_forecast_margin_check
    check (forecast_margin between 0 and 100),
  add constraint establishment_low_stock_boxes_check
    check (low_stock_boxes between 0 and 50),
  add constraint establishment_position_names_check
    check (jsonb_typeof(position_names) = 'object');

-- Los locales que ya existen siguen viendo los nombres de siempre.
update public.establishment
   set position_names =
     '{"manteni": "Manteni", "bar_maintainer": "Bar maintainer"}';

grant select (
  break_short_after, break_short, break_long_after, break_long,
  break_all_shifts, allow_full_shifts, forecast_margin, low_stock_boxes,
  position_names
) on public.establishment to authenticated;

-- ---------------------------------------------------------------------------
-- La cuenta de la sesión incluye las reglas de su local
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
    'rules', jsonb_build_object(
      'break_short_after', e.break_short_after,
      'break_short', e.break_short,
      'break_long_after', e.break_long_after,
      'break_long', e.break_long,
      'break_all_shifts', e.break_all_shifts,
      'allow_full_shifts', e.allow_full_shifts,
      'forecast_margin', e.forecast_margin,
      'low_stock_boxes', e.low_stock_boxes,
      'position_names', e.position_names
    ),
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
-- Guardar toda la configuración en una sola transacción
-- ---------------------------------------------------------------------------

-- `save_establishment_setup` comprueba que es administrador, bloquea la fila
-- del local y guarda horario y plantas; aquí se añaden el nombre y las reglas.
create function public.save_establishment_config(p_setup jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_est bigint := public.current_establishment_id();
  v_rules jsonb := p_setup->'rules';
begin
  perform public.save_establishment_setup(p_setup);
  perform public.rename_establishment(p_setup->>'name');

  update public.establishment set
    break_short_after = (v_rules->>'break_short_after')::smallint,
    break_short = (v_rules->>'break_short')::smallint,
    break_long_after = (v_rules->>'break_long_after')::smallint,
    break_long = (v_rules->>'break_long')::smallint,
    break_all_shifts = (v_rules->>'break_all_shifts')::boolean,
    allow_full_shifts = (v_rules->>'allow_full_shifts')::boolean,
    forecast_margin = (v_rules->>'forecast_margin')::smallint,
    low_stock_boxes = (v_rules->>'low_stock_boxes')::smallint,
    -- Solo puestos que existen y con nombre; el resto usa el de la app.
    position_names = coalesce((
      select jsonb_object_agg(
               j.key, left(btrim(v_rules->'position_names'->>j.key), 30)
             )
        from public.job_position j
       where btrim(coalesce(v_rules->'position_names'->>j.key, '')) <> ''
    ), '{}')
  where id = v_est;
exception
  when check_violation or not_null_violation then
    raise exception 'Revisa los descansos, la previsión y el aviso de stock';
end $$;

revoke all on function public.save_establishment_config(jsonb)
  from public, anon;
grant execute on function public.save_establishment_config(jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Aviso de stock bajo con el umbral del local
-- ---------------------------------------------------------------------------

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
      n.establishment_id,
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
    join public.establishment e on e.id = n.establishment_id
    where n.deleted_at is null
      and (
        (n.unit_in_stock = 0 and o.unit_in_stock > 0)
        or (
          n.unit_in_stock > 0
          and n.unit_in_stock < b.units_per_box * e.low_stock_boxes
          and o.unit_in_stock >= b.units_per_box * e.low_stock_boxes
        )
      )
  ),
  destinatarios as (
    select p.establishment_id, p.user_id
      from public.establishment_member p
     where p.active
       and (p.role = 'admin' or p.job_position = 'manteni')
       and (v_actor is null or p.user_id <> v_actor)
  )
  insert into public.notification (
    establishment_id, user_id, notification_kind, title, body, tag, data
  )
  select
    d.establishment_id,
    d.user_id,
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
  join cambios c on c.establishment_id = d.establishment_id
  group by d.establishment_id, d.user_id, c.nivel
  on conflict (user_id, establishment_id, tag) do nothing;

  return null;
end $$;

commit;
