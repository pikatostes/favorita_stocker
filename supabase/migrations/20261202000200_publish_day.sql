-- ============================================================================
-- Publicar los turnos de un día concreto
--
-- Hasta ahora `publish_month` pasaba a publicado todos los borradores del mes.
-- Esta RPC permite publicar solo la fecha indicada sin tocar el resto, para
-- revisar y publicar el horario día a día.
-- ============================================================================

create or replace function public.publish_day(p_date date)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Solo un administrador puede publicar turnos';
  end if;
  if p_date is null then
    raise exception 'La fecha es obligatoria';
  end if;

  update public.shift
     set status = 'publicado'
   where date = p_date
     and status = 'borrador';
end $$;

revoke all on function public.publish_day(date) from public, anon;
grant execute on function public.publish_day(date) to authenticated;

notify pgrst, 'reload schema';
