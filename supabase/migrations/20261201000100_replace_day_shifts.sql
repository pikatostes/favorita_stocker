-- ---------------------------------------------------------------------------
-- Regenerar el horario de un único día
-- ---------------------------------------------------------------------------
--
-- Permite al administrador volver a generar los turnos de la fecha elegida sin
-- tocar el resto del mes. Se mantiene la misma forma de payload que
-- `replace_month_shifts` para reutilizar el modelo `Shift` del cliente.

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
end $$;

revoke all on function public.replace_day_shifts(date, jsonb)
  from public, anon;
grant execute on function public.replace_day_shifts(date, jsonb)
  to authenticated;
