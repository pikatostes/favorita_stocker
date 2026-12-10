-- ============================================================================
-- 0025 — Señales de Realtime para las notificaciones
--
-- La app avisa al empleado cuando se publica su turno y a mantenimiento/admin
-- cuando se confirma una lista. Para distinguir el cambio real del resto de
-- ediciones, Realtime debe enviar también la fila anterior completa en los
-- UPDATE (`replica identity full`).
--
-- `night.confirmed_at` se actualiza cada vez que `save_night` guarda una lista
-- (nueva o editada). `finalize_night` y `set_night_mounted` no lo tocan, así
-- que marcar el montaje o finalizar la jornada no genera avisos falsos.
-- ============================================================================

alter table public.shift replica identity full;
alter table public.night replica identity full;

alter table public.night
  add column if not exists confirmed_at timestamptz;

-- ---------------------------------------------------------------------------
-- save_night: crea una lista nueva o actualiza una existente
--
-- Misma lógica que 20261207000100, añadiendo `confirmed_at = now()` en cada
-- guardado para que el cliente pueda emitir el aviso de lista confirmada.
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
          where date = p_date and floor = v_floor),
        0
      ) + 1,
      now()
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

-- ---------------------------------------------------------------------------
-- Permisos y recarga de la caché de PostgREST
-- ---------------------------------------------------------------------------

revoke all on function public.save_night(date, text, jsonb, bigint)
  from public, anon;
grant execute on function public.save_night(date, text, jsonb, bigint)
  to authenticated;

notify pgrst, 'reload schema';
