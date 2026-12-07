-- ============================================================================
-- 0023 — Varias listas de consumo por noche y planta
--
-- Hasta ahora `night` tenía una fila por (fecha, planta). A partir de aquí una
-- misma noche y planta puede tener varias listas: la primera de la noche y las
-- reposiciones puntuales que se pidan después.
--
-- Cada lista conserva su propio consumo, su estado de finalizada y su hora de
-- creación. Las listas ya existentes pasan a ser la «Lista 1» de su noche.
-- ============================================================================

alter table public.night
  add column if not exists list_no int not null default 1;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'night_list_no_check'
      and conrelid = 'public.night'::regclass
  ) then
    alter table public.night
      add constraint night_list_no_check check (list_no > 0);
  end if;
end $$;

-- La unicidad pasa de (fecha, planta) a (fecha, planta, número de lista).
alter table public.night
  drop constraint if exists night_date_floor_key;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'night_date_floor_list_no_key'
      and conrelid = 'public.night'::regclass
  ) then
    alter table public.night
      add constraint night_date_floor_list_no_key
      unique (date, floor, list_no);
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- save_night: crea una lista nueva o actualiza una existente
--
-- p_night_id = null  -> crea la siguiente lista de esa fecha y planta.
-- p_night_id = <id>  -> actualiza esa lista concreta y reabre su jornada.
--
-- En ambos casos devuelve el id de la lista guardada. El stock se ajusta solo
-- para la lista afectada: si se edita, se devuelve primero su consumo anterior;
-- las demás listas de la noche no se tocan. La terraza sigue usando su propio
-- contador (`unit_in_terrace_stock`), como en la migración de stock de terraza.
-- ---------------------------------------------------------------------------

drop function if exists public.save_night(date, text, jsonb);

create or replace function public.save_night(
  p_date date,
  p_floor text,
  p_items jsonb,
  p_night_id bigint default null
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_night_id bigint := p_night_id;
  v_floor text := coalesce(nullif(trim(p_floor), ''), 'planta_baja');
  v_terrace boolean;
  v_missing text;
begin
  if public.current_profile_id() is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  if v_floor not in ('planta_baja', 'karaoke', 'terraza') then
    raise exception 'La planta no es válida';
  end if;

  -- Serializa la creación de listas de la misma noche y planta para que dos
  -- guardados simultáneos no calculen el mismo número.
  perform pg_advisory_xact_lock(hashtext(p_date::text || ':' || v_floor));

  if v_night_id is not null then
    -- Al editar manda la planta guardada en la lista, no la que envíe la app.
    select id, floor into v_night_id, v_floor
      from public.night
     where id = p_night_id
     for update;
    if v_night_id is null then
      raise exception 'Lista no encontrada';
    end if;

    -- Guardar una lista editada reabre su jornada.
    update public.night
       set finalized_at = null
     where id = v_night_id;
  else
    insert into public.night (date, floor, list_no)
    values (
      p_date,
      v_floor,
      coalesce(
        (select max(list_no) from public.night
          where date = p_date and floor = v_floor),
        0
      ) + 1
    )
    returning id into v_night_id;
  end if;

  v_terrace := v_floor = 'terraza';

  -- El stock disponible debe cubrir la lista nueva una vez devuelto lo que
  -- consumía esta misma lista (si se está editando). La terraza mira su propio
  -- stock; el resto de plantas, el general.
  if v_terrace then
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
    if v_terrace then
      raise exception 'Stock insuficiente en terraza para %', v_missing;
    end if;
    raise exception 'Stock insuficiente para %', v_missing;
  end if;

  if v_terrace then
    -- Devuelve a la terraza lo que consumía esta lista y descuenta lo nuevo.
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

  return v_night_id;
end $$;

-- ---------------------------------------------------------------------------
-- finalize_night: finaliza una lista concreta
-- ---------------------------------------------------------------------------

drop function if exists public.finalize_night(date, text);
drop function if exists public.finalize_night(bigint);

create or replace function public.finalize_night(p_night_id bigint)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.current_profile_id() is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;

  update public.night
     set finalized_at = now()
   where id = p_night_id
     and finalized_at is null;

  if not found then
    raise exception 'Lista no encontrada o ya finalizada';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Permisos
-- ---------------------------------------------------------------------------

revoke all on function public.save_night(date, text, jsonb, bigint)
  from public, anon;
grant execute on function public.save_night(date, text, jsonb, bigint)
  to authenticated;

revoke all on function public.finalize_night(bigint) from public, anon;
grant execute on function public.finalize_night(bigint) to authenticated;

-- Las dos RPC cambian de firma: PostgREST debe recargar la caché del esquema.
notify pgrst, 'reload schema';

-- Comprobación informativa: listas por noche y planta.
select date, floor, count(*) as listas, max(list_no) as ultima
from public.night
group by date, floor
order by date desc, floor;
