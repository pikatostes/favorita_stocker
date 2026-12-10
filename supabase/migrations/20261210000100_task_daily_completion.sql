-- ============================================================================
-- Completado diario de tareas rutinarias
--
-- Las tareas rutinarias se repiten cada día de la semana, pero su estado
-- `completada` es único. La app compara el día de `completed_at` con el día que
-- muestra, de modo que la marca solo cuenta para el día en que se hizo. Para
-- que eso funcione, al completar una tarea se guarda siempre el momento actual
-- (y no se conserva una marca antigua).
-- ============================================================================

-- ---------------------------------------------------------------------------
-- Cambio de estado: al completar se guarda el día de la marca
-- ---------------------------------------------------------------------------

create or replace function public.set_task_status(
  p_id bigint,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_status text := coalesce(nullif(btrim(p_status), ''), '');
begin
  if v_actor is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  if v_status not in ('pendiente', 'en_proceso', 'completada') then
    raise exception 'El estado no es válido';
  end if;
  if not (
    public.is_admin()
    or public.is_bar_maintainer()
    or exists (
      select 1
      from public.task_assignment
      where task_id = p_id and user_id = v_actor
    )
  ) then
    raise exception 'No puedes cambiar el estado de esta tarea';
  end if;

  update public.tasks set
    status = v_status,
    completed_at = case
      when v_status = 'completada' then now()
      else null
    end
  where id = p_id;

  if not found then
    raise exception 'Tarea no encontrada';
  end if;
end $$;

revoke all on function public.set_task_status(bigint, text)
  from public, anon;
grant execute on function public.set_task_status(bigint, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Alta y edición: misma regla al guardar una rutinaria completada
-- ---------------------------------------------------------------------------

create or replace function public.save_task(
  p_id bigint,
  p_title text,
  p_details text,
  p_is_routine boolean,
  p_routine_days text,
  p_role_key text,
  p_priority text,
  p_status text,
  p_due_date date,
  p_user_ids jsonb
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor bigint := public.current_profile_id();
  v_id bigint;
  v_role text := btrim(coalesce(p_role_key, ''));
  v_priority text := coalesce(nullif(btrim(p_priority), ''), 'normal');
  v_status text := coalesce(nullif(btrim(p_status), ''), 'pendiente');
  v_days text;
  v_count int;
  v_user_id bigint;
begin
  if v_actor is null then
    raise exception 'Sesión no válida o cuenta desactivada';
  end if;
  if not (public.is_admin() or public.is_bar_maintainer()) then
    raise exception 'Solo el administrador o bar_maintainer pueden gestionar tareas';
  end if;
  if coalesce(btrim(p_title), '') = '' then
    raise exception 'El título es obligatorio';
  end if;
  if length(btrim(p_title)) > 160 then
    raise exception 'El título no puede superar los 160 caracteres';
  end if;
  if v_role = '' or not exists (
    select 1 from public.job_position where key = v_role
  ) then
    raise exception 'El rol destinatario no es válido';
  end if;
  if v_priority not in ('baja', 'normal', 'alta') then
    raise exception 'La prioridad no es válida';
  end if;
  if v_status not in ('pendiente', 'en_proceso', 'completada') then
    raise exception 'El estado no es válido';
  end if;

  -- Días de rutina: se normalizan a "1,3,5" (1 = lunes … 7 = domingo).
  if exists (
    select 1
    from regexp_split_to_table(
      coalesce(p_routine_days, ''), ','
    ) as parts(part)
    where btrim(parts.part) <> '' and btrim(parts.part) !~ '^[1-7]$'
  ) then
    raise exception 'Los días de rutina no son válidos';
  end if;
  select coalesce(string_agg(day::text, ',' order by day), '')
    into v_days
    from (
      select distinct btrim(parts.part)::int as day
      from regexp_split_to_table(
        coalesce(p_routine_days, ''), ','
      ) as parts(part)
      where btrim(parts.part) ~ '^[1-7]$'
    ) d;
  if coalesce(p_is_routine, false) and v_days = '' then
    raise exception 'Elige al menos un día para la rutina';
  end if;
  if not coalesce(p_is_routine, false) then
    v_days := '';
  end if;

  select count(distinct value::bigint)
    into v_count
    from jsonb_array_elements_text(coalesce(p_user_ids, '[]'::jsonb));
  if v_count = 0 then
    raise exception 'Asigna la tarea al menos a una persona';
  end if;

  for v_user_id in
    select distinct value::bigint
    from jsonb_array_elements_text(coalesce(p_user_ids, '[]'::jsonb))
  loop
    if not exists (
      select 1
      from public.profiles
      where id = v_user_id
        and active
        and job_position = v_role
    ) then
      raise exception 'El usuario seleccionado no tiene el rol %', v_role;
    end if;
  end loop;

  if p_id is null then
    insert into public.tasks (
      title, details, is_routine, routine_days, role_key, priority, status,
      due_date, created_by, completed_at
    )
    values (
      left(btrim(p_title), 160),
      left(coalesce(btrim(p_details), ''), 4000),
      coalesce(p_is_routine, false),
      v_days,
      v_role,
      v_priority,
      v_status,
      p_due_date,
      v_actor,
      case when v_status = 'completada' then now() else null end
    )
    returning id into v_id;
  else
    update public.tasks set
      title = left(btrim(p_title), 160),
      details = left(coalesce(btrim(p_details), ''), 4000),
      is_routine = coalesce(p_is_routine, false),
      routine_days = v_days,
      role_key = v_role,
      priority = v_priority,
      status = v_status,
      due_date = p_due_date,
      completed_at = case
        when v_status <> 'completada' then null
        -- Una rutinaria completada cuenta como hecha hoy: si la marca es de
        -- otro día, se refresca para que no se dé por hecha de nuevo.
        when coalesce(p_is_routine, false) then now()
        else coalesce(completed_at, now())
      end
    where id = p_id
    returning id into v_id;

    if v_id is null then
      raise exception 'Tarea no encontrada';
    end if;
    delete from public.task_assignment where task_id = p_id;
  end if;

  insert into public.task_assignment (task_id, user_id)
  select v_id, user_id
  from (
    select distinct value::bigint as user_id
    from jsonb_array_elements_text(coalesce(p_user_ids, '[]'::jsonb))
  ) u;

  return v_id;
end $$;

revoke all on function public.save_task(
  bigint, text, text, boolean, text, text, text, text, date, jsonb
) from public, anon;
grant execute on function public.save_task(
  bigint, text, text, boolean, text, text, text, text, date, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Recarga del esquema de PostgREST
-- ---------------------------------------------------------------------------

notify pgrst, 'reload schema';
