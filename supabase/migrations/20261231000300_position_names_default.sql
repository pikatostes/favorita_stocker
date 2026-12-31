-- ============================================================================
-- 0034 — Nombres generales de los puestos
--
-- 0033 dejó «Manteni» y «Bar maintainer» como nombres propios de los locales
-- que ya existían. Se quitan para que usen los de la app («Mantenimiento» y
-- «Encargado de tareas»). Un nombre que el local haya cambiado se conserva.
-- ============================================================================

begin;

update public.establishment
   set position_names = position_names - 'manteni'
 where position_names->>'manteni' = 'Manteni';

update public.establishment
   set position_names = position_names - 'bar_maintainer'
 where position_names->>'bar_maintainer' = 'Bar maintainer';

commit;
