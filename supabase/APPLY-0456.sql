-- APPLY-0456 (R274: Closure's crew check also passes when attendance was confirmed on Closure - no more marking No-show). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. If 0268, 0282, 0372 or 0455 is ever pasted again, paste 0456 after it.
-- Same content as supabase/migrations/0456_r274_attendance_check.sql. The last result lists one row per check.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0456_r274_attendance_check.sql - R274 the closure check "Crew attendance confirmed" also passes when attendance was confirmed on Closure.
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0254 + 0268 (closure checklist body), 0282 (its wrapper), 0372 (crew_wage_confirmations), 0455 (the latest body edit).
--
-- In plain words (found while filming the end-to-end video, 30 Nov 2026): Closure kept saying "1 of 2 crew member(s) have no arrival
-- marked for the event day" although "Confirm attendance" on the same Closure page had already said who worked (a person who did not
-- come is confirmed with 0 days). The only way past it was to open the Event-day command page and mark that person No-show.
-- Now a crew member counts as done when EITHER an arrival is marked (arrived / left / no-show, as before) OR their attendance is
-- confirmed on Closure (a crew_wage_confirmations row for this event). The words of the failing check say both ways.
-- Old body kept: _r22_close_checks__pre0456 (the closure checklist body before this edit).
-- ZERO DATA LOSS: no table, column or stored row is changed or removed. One function body is edited by exact text; the old one is kept.

do $$ begin
  if to_regprocedure('public._r22_close_checks__pre0282(uuid,uuid)') is null or to_regprocedure('public._r22_close_checks(uuid,uuid)') is null then
    raise exception 'STOP 0456: apply 0254, 0268 and 0282 first (closure checklist)'; end if;
  if to_regclass('public.crew_wage_confirmations') is null then raise exception 'STOP 0456: apply 0372 first (crew attendance)'; end if;
  if position('r271-0455' in pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure)) = 0
     and position('r274-0456' in pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure)) = 0 then
    raise exception 'STOP 0456: apply 0455 first (the closure checklist is not the 0455 body) - nothing was changed'; end if;
end $$;

-- ---- exact text edits of the closure checklist body (kept as _r22_close_checks__pre0456) -------------------------------------------
do $$ declare v_def text := pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure); v_new text; i int;
  e_old text[] := array[
    'and d.ref_id = cm.id and d.status in (''arrived'', ''left'', ''no_show'')) as marked,',
    'n_crew_open || '' of '' || n_crew || '' crew member(s) have no arrival marked for the event day.''',
    '''Arrival marked for all '' || n_crew || '' crew member(s).'''];
  e_new text[] := array[
    'and d.ref_id = cm.id and d.status in (''arrived'', ''left'', ''no_show''))
                    or exists (select 1 from public.crew_wage_confirmations w where w.quote_id = p_quote and w.org_id = p_org and w.crew_id = cm.id) as marked, /* r274-0456: attendance confirmed on Closure counts */',
    'n_crew_open || '' of '' || n_crew || '' crew member(s) have no arrival marked for the event day and no attendance confirmed. Confirm attendance below, or mark them on the Event-day command page.''',
    '''Arrival marked or attendance confirmed for all '' || n_crew || '' crew member(s).'''];
begin
  if position('r274-0456' in v_def) > 0 then return; end if;
  for i in 1 .. array_length(e_old, 1) loop
    if (length(v_def) - length(replace(v_def, e_old[i], ''))) <> length(e_old[i]) then
      raise exception 'STOP 0456: the closure checklist has an unexpected body (part %) - nothing was changed', i; end if;
  end loop;
  if to_regprocedure('public._r22_close_checks__pre0456(uuid,uuid)') is null then
    execute replace(v_def, 'FUNCTION public._r22_close_checks__pre0282(', 'FUNCTION public._r22_close_checks__pre0456(');
  end if;
  v_new := v_def;
  for i in 1 .. array_length(e_old, 1) loop v_new := replace(v_new, e_old[i], e_new[i]); end loop;
  execute v_new;
end $$;

-- ---- server only (same rights as before) ---------------------------------------------------------------------------------------------
do $$ declare f text; r text; begin
  foreach f in array array['public._r22_close_checks__pre0282(uuid,uuid)', 'public._r22_close_checks__pre0456(uuid,uuid)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute 'grant execute on function ' || f || ' to service_role'; end if;
  end loop;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (456, '0456_r274_attendance_check') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 confirmed attendance counts for the crew check', position('r274-0456' in pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure)) > 0
      and position('crew_wage_confirmations' in pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure)) > 0),
  ('02 the earlier edits are still there', position('r271-0455' in pg_get_functiondef('public._r22_close_checks__pre0282(uuid,uuid)'::regprocedure)) > 0),
  ('03 the old body is kept', to_regprocedure('public._r22_close_checks__pre0456(uuid,uuid)') is not null
      and position('r274-0456' in pg_get_functiondef('public._r22_close_checks__pre0456(uuid,uuid)'::regprocedure)) = 0
      and position('r271-0455' in pg_get_functiondef('public._r22_close_checks__pre0456(uuid,uuid)'::regprocedure)) > 0),
  ('04 server only', not has_function_privilege('authenticated', 'public._r22_close_checks__pre0456(uuid,uuid)', 'execute')
      and not has_function_privilege('anon', 'public._r22_close_checks__pre0282(uuid,uuid)', 'execute'))
) c("check", ok);
commit;
