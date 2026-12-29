-- ============================================================================
-- 0030 — Planta de un pedido
--
-- Un pedido puede ser para una planta concreta o para todo el local (`floor`
-- null). Al recibirlo, el de terraza suma al stock propio de la terraza
-- (`unit_in_terrace_stock`) y el resto al stock general, igual que descuentan
-- las listas en `save_night`. El pedido con lo que falta hereda la planta.
-- ============================================================================

alter table public.purchase_order
  add column if not exists floor text references public.floor(key);

-- Cambia la firma: se elimina la anterior para que no convivan las dos.
drop function if exists public.save_purchase_order(bigint, bigint, text, jsonb);

create or replace function public.save_purchase_order(
  p_id bigint,
  p_supplier_id bigint,
  p_floor text,
  p_notes text,
  p_lines jsonb
)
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
     and not exists (select 1 from public.floor where key = p_floor) then
    raise exception 'La planta no es válida';
  end if;
  if p_supplier_id is not null then
    select name into v_supplier from public.supplier where id = p_supplier_id;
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
    join public.product p on p.id = l.product_id
    join public.measure_unit m on m.id = l.measure_id;
  get diagnostics v_inserted = row_count;
  if v_inserted <> v_expected then
    raise exception 'Algún producto o unidad de medida ya no existe';
  end if;

  return v_id;
end $$;

-- Finaliza la recepción. Devuelve el id del pedido creado con lo que falta, o
-- null si llegó todo. Con p_add_stock suma lo recibido al stock de su planta.
create or replace function public.finalize_purchase_order(
  p_id bigint,
  p_line_ids bigint[],
  p_add_stock boolean
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_child bigint;
  v_terrace boolean;
begin
  perform public.set_purchase_order_received(p_id, p_line_ids);

  if p_add_stock then
    select floor is not distinct from 'terraza' into v_terrace
      from public.purchase_order
     where id = p_id;

    update public.product p
       set unit_in_stock = p.unit_in_stock
             + case when v_terrace then 0 else l.quantity * l.factor end,
           unit_in_terrace_stock = p.unit_in_terrace_stock
             + case when v_terrace then l.quantity * l.factor else 0 end,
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

revoke all on function
  public.save_purchase_order(bigint, bigint, text, text, jsonb),
  public.finalize_purchase_order(bigint, bigint[], boolean)
from public, anon;

grant execute on function
  public.save_purchase_order(bigint, bigint, text, text, jsonb),
  public.finalize_purchase_order(bigint, bigint[], boolean)
to authenticated;

-- La API debe conocer la nueva firma sin esperar.
notify pgrst, 'reload schema';
