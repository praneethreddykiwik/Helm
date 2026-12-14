-- APPLY-0470 (R291: HQ sees the full user-manual reading log - filters, pages, CSV). STAGING first, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste AFTER APPLY-0467 and APPLY-0469.
-- Same content as supabase/migrations/0470_r291_hq_manual_reads.sql. The last result lists one row per check - every ok must be true.
-- Read only for every studio: one new HQ call, nothing else changes.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0470_r291_hq_manual_reads.sql - R291 (owner, 14 Dec 2026: the manual reading log must be fully visible in HQ).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0467 (manual_reads, manual_chapters, _r467_name), 0277 + 0332 (_hq27_require), 0298 (_r57_mask_email).
--
-- What existed before: HQ - Settings - User manual (hq_manual_admin, 0467) shows only the latest 50 openings, no filter, no paging.
--
-- In plain words:
--   1  ONE new HQ call hq_manual_reads(limit, offset, studio, person, result, days): the reading log newest first, a page at a time
--      (1 to 500 rows, default 100), filtered by studio name or link, person name or e-mail (case-insensitive, part of the text is
--      enough), result (ok = opened, limited = paused, hidden = not for their role, empty = all) and the last N days (1 to 366, default 30).
--      It answers total (all matching rows) and rows (when, studio, link, person, masked e-mail, role, chapter, chapter title, result, trial).
--   2  Who: HQ staff with settings.read only (the same check as hq_manual_admin - two-step, role permission, IP rules). One HQ audit
--      row hq.view per call. Studios, anon and everybody else are refused. No chapter text, no device or network marks.
--   3  Read only: no table, column, row, policy or existing function is changed or deleted.
-- ROLLBACK (manual, only if ever needed): revoke execute on function public.hq_manual_reads(integer,integer,text,text,text,integer) from authenticated

do $$ begin
  if to_regclass('public.manual_reads') is null or to_regclass('public.manual_chapters') is null then
    raise exception 'STOP 0470: 0467 (the per-role manual) is not applied';
  end if;
  if to_regprocedure('public._r467_name(uuid)') is null then raise exception 'STOP 0470: 0467 (_r467_name) is not applied'; end if;
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0470: 0277 (_hq27_require) is not applied'; end if;
  if to_regprocedure('public._r57_mask_email(text)') is null then raise exception 'STOP 0470: 0298 (_r57_mask_email) is not applied'; end if;
end $$;

create or replace function public.hq_manual_reads(p_limit integer default 100, p_offset integer default 0, p_studio text default null,
                                                  p_person text default null, p_outcome text default null, p_days integer default 30)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r291-0470: HQ - Settings - User manual - the full reading log (filters, pages). Read only, plus one HQ audit row.
declare
  v_uid uuid := auth.uid();
  v_limit integer := least(greatest(coalesce(p_limit, 100), 1), 500);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 100000);
  v_days integer := least(greatest(coalesce(p_days, 30), 1), 366);
  v_studio text := nullif(lower(btrim(left(coalesce(p_studio, ''), 80))), '');
  v_person text := nullif(lower(btrim(left(coalesce(p_person, ''), 80))), '');
  v_outcome text := nullif(lower(btrim(coalesce(p_outcome, ''))), '');
  v_total bigint; v_rows jsonb;
begin
  perform public._hq27_require('settings.read', false);
  if v_outcome is not null and v_outcome not in ('ok', 'limited', 'hidden') then
    raise exception 'unknown result filter' using errcode = '22023';
  end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
    select v_uid, u.email, 'hq.view', 'hq_manual', 'reads', null, now() from auth.users u where u.id = v_uid;

  with m as (
    select r.id, r.opened_at, r.org_id, r.user_id, r.chapter, r.role, r.trial, r.outcome,
           o.name as studio, o.slug as slug, public._r467_name(r.user_id) as person, p.email as email
      from public.manual_reads r
      left join public.organizations o on o.id = r.org_id
      left join public.profiles p on p.id = r.user_id
     where r.opened_at > now() - make_interval(days => v_days)
       and (v_outcome is null or r.outcome = v_outcome)
  ), f as (
    select * from m
     where (v_studio is null or position(v_studio in lower(coalesce(m.studio, ''))) > 0 or position(v_studio in lower(coalesce(m.slug, ''))) > 0)
       and (v_person is null or position(v_person in lower(coalesce(m.person, ''))) > 0 or position(v_person in lower(coalesce(m.email, ''))) > 0)
  )
  select (select count(*) from f),
         coalesce((select jsonb_agg(jsonb_build_object('at', z.opened_at, 'studio', z.studio, 'slug', z.slug, 'person', z.person,
                                     'email', public._r57_mask_email(z.email), 'role', z.role, 'chapter', z.chapter,
                                     'title', (select c.title from public.manual_chapters c where c.key = z.chapter limit 1),
                                     'outcome', z.outcome, 'trial', z.trial) order by z.opened_at desc, z.id)
                     from (select * from f order by f.opened_at desc, f.id limit v_limit offset v_offset) z), '[]'::jsonb)
    into v_total, v_rows;

  return jsonb_build_object('total', v_total, 'rows', v_rows, 'limit', v_limit, 'offset', v_offset, 'days', v_days, 'marker', 'r291-0470');
end $$;

-- ---- grants: HQ call for signed-in people (the HQ role is checked inside) - nothing for anon -------------------------------------
do $$
declare r text;
begin
  execute 'revoke all on function public.hq_manual_reads(integer,integer,text,text,text,integer) from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public.hq_manual_reads(integer,integer,text,text,text,integer) from %I', r);
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant execute on function public.hq_manual_reads(integer,integer,text,text,text,integer) to authenticated';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (470, '0470_r291_hq_manual_reads') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the HQ reading-log call exists', to_regprocedure('public.hq_manual_reads(integer,integer,text,text,text,integer)') is not null
      and position('r291-0470' in pg_get_functiondef('public.hq_manual_reads(integer,integer,text,text,text,integer)'::regprocedure)) > 0),
  ('02 it checks the HQ role settings.read', position('settings.read' in pg_get_functiondef('public.hq_manual_reads(integer,integer,text,text,text,integer)'::regprocedure)) > 0),
  ('03 signed-in people may call it, anon may not', has_function_privilege('authenticated', 'public.hq_manual_reads(integer,integer,text,text,text,integer)', 'execute')
      and not has_function_privilege('anon', 'public.hq_manual_reads(integer,integer,text,text,text,integer)', 'execute')),
  ('04 security definer with an empty search path', (select p.prosecdef and array_to_string(p.proconfig, ',') like '%search_path=%'
      from pg_proc p where p.oid = 'public.hq_manual_reads(integer,integer,text,text,text,integer)'::regprocedure)),
  ('05 the reading log is still closed to studios writing', not has_table_privilege('authenticated', 'public.manual_reads', 'insert')
      and not has_table_privilege('anon', 'public.manual_reads', 'select'))
) c(item, ok);
commit;
