-- APPLY-0461 (R282: Helm HQ -> Studios -> Free-trial deletion: see deletion on / off and every studio in the deletion list - name, trial end, deletion date, the 30 / 7 / 1-day warnings, scheduled / on hold / deleted - with search and filters, and hold / release one studio with a reason). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Needs 0184 (free-trial retention) and 0277 / 0332 (HQ roles); any order after 0459.
-- It deletes nothing and adds no way to delete: new read / hold functions only. Same content as supabase/migrations/0461_r282_hq_trial_deletion.sql. The last result lists one row per check.
-- If APPLY-0463 was already run, paste APPLY-0463 again after re-running APPLY-0461.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0461_r282_hq_trial_deletion.sql - R282 (owner, 8 Dec 2026: "the free-trial data deletion must be fully visible and easy to use
-- in Helm HQ, with simple navigation and search").
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0184 (+ 0296 / 0329: free-trial retention - helm_trial_retention, trial_retention_schedule / _notices / _runs,
--          trial_retention_set_hold, _trial_retention_block, _tr184_* helpers), 0277 + 0332 (_hq27_require, the HQ gate).
--
-- What existed before: the free-trial deletion (0184) was visible only to the platform (service role / SQL editor):
-- trial_retention_dry_run and trial_retention_set_hold are granted to service_role only. Helm HQ could not see which
-- studios are scheduled, warned, on hold or deleted, and could not put a studio on hold.
--
-- In plain words:
--   1  hq_trial_deletion_list (HQ staff with "See studios": Owner, Admin, Sales, Security, Support) - READ ONLY:
--        * the switch: deletion on / off, how many days trial data is kept, e-mail warning required, the two daily jobs
--        * every studio in the deletion list: studio name, last trial day, deletion date (or the date it would get),
--          days left, the 30 / 7 / 1-day warnings (made, e-mail sent / waiting / not sent), status (scheduled / on hold /
--          deleted / not finished / not scheduled yet / called off), hold reason, when it was deleted and how many rows
--          (the automatic deletion AND the owner's by-hand deletions, counts ? 'manual'), files still to remove by hand
--        * search by studio name or link, filter (all / scheduled / held / deleted / failed / waiting / cancelled)
--      No e-mail address, phone or business row is read or returned. One hq.view row per first page (like every HQ list).
--   2  hq_trial_deletion_hold (HQ staff with "Change a studio", i.e. Owner + Admin): put ONE studio on hold (it is never
--      deleted while on hold) or release the hold (it is scheduled again with at least 30 days' notice and new warning
--      e-mails, and only while it is still an ended, never-paid free trial). A written reason (5-300 characters) is
--      required and kept in the HQ log (audit_log 'hq.trial_deletion.hold' / '.release') + the 0184 run log. It calls
--      the 0184 trial_retention_set_hold - nothing else changes.
--   There is NO "delete now" call. Nothing here deletes, purges or schedules a deletion sooner. The purge functions
--   (_trial_retention_purge_org, trial_retention_purge_due) stay server only and are never called from here.
-- ZERO DATA LOSS: new functions only (create or replace). No table, column, row, policy or grant of another object changes.
-- No drop, no truncate, no delete. Functions: anon / authenticated / public revoked, then the two HQ calls granted to
-- authenticated (the HQ role is checked inside, exactly like the other hq_* calls); the helpers stay server only.
-- ROLLBACK (manual, only if ever needed): revoke execute on the two hq_trial_deletion_* functions from authenticated.

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_trial_retention') is null or to_regclass('public.trial_retention_schedule') is null
     or to_regclass('public.trial_retention_notices') is null or to_regclass('public.trial_retention_runs') is null then
    raise exception 'STOP 0461: 0184 (free-trial retention tables) is not applied'; end if;
  if to_regprocedure('public.trial_retention_set_hold(uuid,boolean,text)') is null or to_regprocedure('public._trial_retention_block(uuid)') is null
     or to_regprocedure('public._tr184_settings()') is null or to_regprocedure('public._tr184_wait_reason(uuid)') is null
     or to_regprocedure('public._tr184_last_day(uuid,text)') is null or to_regprocedure('public._trial_expired_at(uuid)') is null then
    raise exception 'STOP 0461: 0184 (free-trial retention functions) is not applied'; end if;
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0461: 0277 / 0332 (_hq27_require) is not applied'; end if;
  if to_regclass('public.audit_log') is null then raise exception 'STOP 0461: audit_log is missing'; end if;
end $$;

-- ---- 1) the two daily jobs (read only; null when pg_cron is not installed or not readable) ------------------------------------------
create or replace function public._r461_jobs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r282-0461
declare v jsonb;
begin
  if to_regclass('cron.job') is null then return null; end if;
  begin
    execute 'select jsonb_build_object(''check'', coalesce(bool_or(j.active) filter (where j.jobname = ''helm_trial_retention''), false),'
            ' ''delete'', coalesce(bool_or(j.active) filter (where j.jobname = ''helm_trial_retention_purge''), false))'
            ' from cron.job j where j.jobname in (''helm_trial_retention'', ''helm_trial_retention_purge'')' into v;
  exception when others then return null;
  end;
  return v;
end $$;

-- ---- 2) one studio as HQ sees it (no e-mail, phone or business data) ------------------------------------------------------------------
create or replace function public._r461_row(p_org uuid, p_cfg public.helm_trial_retention)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r282-0461
declare o record; sch public.trial_retention_schedule; v_tz text; v_today date; v_last date; v_state text; v_block text;
  v_del date; v_proj boolean := false; v_wait text; v_run record; v_rows bigint; v_held_at timestamptz; v_notices jsonb;
begin
  select x.id, x.name, x.slug, x.timezone into o from public.organizations x where x.id = p_org;
  if o.id is null then return null; end if;
  select * into sch from public.trial_retention_schedule t where t.org_id = p_org;
  v_tz := public._tr184_tz(coalesce(sch.timezone, o.timezone));
  v_today := public._tr184_local_date(now(), v_tz);
  v_last := case when public._trial_expired_at(p_org) is not null then public._tr184_last_day(p_org, v_tz) end;
  v_state := case when sch.org_id is null then 'waiting' when sch.status = 'purging' then 'deleting' else sch.status end;
  if v_state not in ('deleted', 'deleting') then v_block := public._trial_retention_block(p_org); end if;
  v_del := sch.delete_on;
  if sch.org_id is null and v_last is not null then
    v_del := greatest(v_last + p_cfg.retention_days, v_today + 30); v_proj := true;
  end if;
  if v_state = 'scheduled' then v_wait := public._tr184_wait_reason(p_org); end if;
  if v_state = 'held' then
    select max(r.created_at) into v_held_at from public.trial_retention_runs r where r.org_id = p_org and r.action = 'hold' and r.ok;
  end if;
  select r.created_at, r.counts into v_run from public.trial_retention_runs r
   where r.org_id = p_org and r.action = 'purge' and r.ok order by r.created_at desc limit 1;
  if v_run.counts is not null and jsonb_typeof(v_run.counts -> 'rows') = 'object' then
    select coalesce(sum(case when e.value ~ '^-?[0-9]+$' then e.value::bigint else 0 end), 0) into v_rows
      from jsonb_each_text(v_run.counts -> 'rows') e;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('kind', n.kind, 'for_date', n.delete_on, 'email', n.email_status,
                                               'sent_at', n.email_sent_at, 'at', n.created_at) order by n.created_at), '[]'::jsonb)
    into v_notices from public.trial_retention_notices n where n.org_id = p_org and n.kind in ('del30', 'del7', 'del1');
  return jsonb_build_object(
    'org_id', o.id, 'studio', o.name, 'slug', o.slug, 'timezone', v_tz,
    'state', v_state, 'eligible', v_block is null, 'why_not', v_block,
    'trial_last_day', v_last, 'delete_on', v_del, 'projected', v_proj,
    'days_left', case when v_del is not null and v_state in ('scheduled', 'waiting', 'deleting') then v_del - v_today end,
    'wait', v_wait, 'failures', coalesce(sch.failures, 0),
    'hold_reason', case when v_state = 'held' then sch.hold_reason end, 'held_at', coalesce(v_held_at, case when v_state = 'held' then sch.updated_at end),
    'notices', v_notices,
    'deleted_at', case when v_state = 'deleted' then coalesce(sch.deleted_at, v_run.created_at) end,
    'rows_deleted', case when v_state = 'deleted' then v_rows end,
    'audit_copies_deleted', case when v_state = 'deleted' and (v_run.counts ->> 'audit_log_copies') ~ '^[0-9]+$' then (v_run.counts ->> 'audit_log_copies')::bigint end,
    'files_left', case when v_state = 'deleted' and (v_run.counts ->> 'storage_objects_left') ~ '^-?[0-9]+$' then (v_run.counts ->> 'storage_objects_left')::bigint end,
    'manual', v_state = 'deleted' and coalesce(v_run.counts ? 'manual', false),
    'manual_note', case when v_state = 'deleted' then left(v_run.counts ->> 'manual', 120) end,
    'updated_at', sch.updated_at);
end $$;

-- ---- 3) HQ: the list (read only) ------------------------------------------------------------------------------------------------------
create or replace function public.hq_trial_deletion_list(p_search text default null, p_show text default 'all', p_org uuid default null,
                                                         p_limit integer default 100, p_offset integer default 0)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r282-0461: HQ -> Studios -> Free-trial deletion. p_show: all | scheduled | held | deleted | failed | waiting | cancelled
declare v_uid uuid := auth.uid(); cfg public.helm_trial_retention; v_q text := nullif(lower(btrim(coalesce(p_search, ''))), '');
  v_show text := lower(btrim(coalesce(p_show, 'all'))); v_lim int := greatest(1, least(coalesce(p_limit, 100), 500));
  v_off int := greatest(0, least(coalesce(p_offset, 0), 100000)); v_all jsonb; v_rows jsonb; v_total int; v_counts jsonb;
begin
  perform public._hq27_require('studios.read', false);
  if v_show not in ('all', 'scheduled', 'held', 'deleted', 'failed', 'waiting', 'cancelled') then
    raise exception 'show must be all, scheduled, held, deleted, failed, waiting or cancelled' using errcode = '22023'; end if;
  if v_q is not null and char_length(v_q) > 80 then v_q := left(v_q, 80); end if;
  cfg := public._tr184_settings();
  -- every studio with a deletion record + every ended, never-paid free trial that has none yet
  select coalesce(jsonb_agg(z.r), '[]'::jsonb) into v_all from (
    select public._r461_row(c.id, cfg) as r from (
      select t.org_id as id from public.trial_retention_schedule t
       where p_org is null or t.org_id = p_org
      union
      select o.id from public.organizations o join public.studio_subscriptions s on s.org_id = o.id
       where (p_org is null or o.id = p_org)
         and o.trial_ends_at is not null and o.trial_ends_at <= now() and s.status in ('trial', 'past_due')
         and not exists (select 1 from public.trial_retention_schedule t where t.org_id = o.id)
         and public._trial_retention_block(o.id) is null
    ) c
  ) z where z.r is not null;
  select jsonb_build_object(
      'all', count(*),
      'scheduled', count(*) filter (where e ->> 'state' in ('scheduled', 'deleting')),
      'held', count(*) filter (where e ->> 'state' = 'held'),
      'deleted', count(*) filter (where e ->> 'state' = 'deleted'),
      'failed', count(*) filter (where e ->> 'state' = 'failed'),
      'waiting', count(*) filter (where e ->> 'state' = 'waiting'),
      'cancelled', count(*) filter (where e ->> 'state' = 'cancelled'),
      'next_delete_on', min((e ->> 'delete_on')::date) filter (where e ->> 'state' = 'scheduled'))
    into v_counts from jsonb_array_elements(v_all) e;
  select count(*) into v_total from jsonb_array_elements(v_all) e
   where (v_show = 'all' or e ->> 'state' = v_show or (v_show = 'scheduled' and e ->> 'state' = 'deleting'))
     and (v_q is null or strpos(lower(coalesce(e ->> 'studio', '')), v_q) > 0 or strpos(lower(coalesce(e ->> 'slug', '')), v_q) > 0);
  select coalesce(jsonb_agg(x.e order by x.k1, x.k2, x.k3), '[]'::jsonb) into v_rows from (
    select e,
           case e ->> 'state' when 'failed' then 0 when 'deleting' then 1 when 'scheduled' then 2 when 'waiting' then 3
                              when 'held' then 4 when 'cancelled' then 5 else 6 end as k1,
           case when e ->> 'state' = 'deleted' then -extract(epoch from (e ->> 'deleted_at')::timestamptz)
                else extract(epoch from coalesce((e ->> 'delete_on')::date, date '9999-12-31')::timestamp) end as k2,
           lower(coalesce(e ->> 'studio', '')) || (e ->> 'org_id') as k3
      from jsonb_array_elements(v_all) e
     where (v_show = 'all' or e ->> 'state' = v_show or (v_show = 'scheduled' and e ->> 'state' = 'deleting'))
       and (v_q is null or strpos(lower(coalesce(e ->> 'studio', '')), v_q) > 0 or strpos(lower(coalesce(e ->> 'slug', '')), v_q) > 0)
     order by k1, k2, k3 limit v_lim offset v_off) x;
  if v_off = 0 then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
      select v_uid, u.email, 'hq.view', 'hq_trial_deletion', left(coalesce(p_org::text, coalesce(v_q, '') || '|' || v_show), 80), null, now()
        from auth.users u where u.id = v_uid;
  end if;
  return jsonb_build_object(
    'settings', jsonb_build_object('delete_enabled', cfg.delete_enabled, 'retention_days', cfg.retention_days,
                                   'require_email_notice', cfg.require_email_notice, 'max_deletes_per_run', cfg.max_deletes_per_run,
                                   'jobs', public._r461_jobs()),
    'counts', v_counts, 'total', v_total, 'limit', v_lim, 'offset', v_off, 'rows', v_rows);
end $$;

-- ---- 4) HQ: hold / release one studio (never deletes; no "delete now") ---------------------------------------------------------------
create or replace function public.hq_trial_deletion_hold(p_org uuid, p_hold boolean, p_reason text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r282-0461: Owner + Admin ("Change a studio"). Hold = never deleted while on hold. Release = back in the normal schedule
-- (0184 re-arms it with at least 30 days' notice, only while it is still an ended, never-paid free trial).
declare v_uid uuid := auth.uid(); v_reason text := btrim(coalesce(p_reason, '')); v_hold boolean := coalesce(p_hold, false);
  v_st text; v_r jsonb; v_name text;
begin
  perform public._hq27_require('studios.edit', true);
  if p_org is null then raise exception 'choose a studio' using errcode = '22023'; end if;
  select o.name into v_name from public.organizations o where o.id = p_org;
  if not found then raise exception 'unknown studio' using errcode = '22023'; end if;
  if char_length(v_reason) < 5 or char_length(v_reason) > 300 then
    raise exception 'write a reason (5 to 300 characters)' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:trial_retention:' || p_org::text, 0));
  select t.status into v_st from public.trial_retention_schedule t where t.org_id = p_org;
  if v_hold then
    if v_st in ('deleted', 'purging') then raise exception 'this studio''s trial data is already deleted' using errcode = '22023'; end if;
    if v_st = 'held' then raise exception 'this studio is already on hold' using errcode = '22023'; end if;
    -- no record yet, or called off (paid / trial extended): only an ended, never-paid free trial can be held
    if (v_st is null or v_st = 'cancelled') and public._trial_retention_block(p_org) is distinct from null then
      raise exception 'this studio is not in the free-trial deletion list' using errcode = '22023'; end if;
  else
    if v_st is distinct from 'held' then raise exception 'this studio is not on hold' using errcode = '22023'; end if;
  end if;
  v_r := public.trial_retention_set_hold(p_org, v_hold, v_reason);
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    select v_uid, u.email, case when v_hold then 'hq.trial_deletion.hold' else 'hq.trial_deletion.release' end, 'organizations', p_org::text,
           jsonb_build_object('reason', v_reason, 'status', jsonb_build_array(v_st, v_r ->> 'status')), null, now()
      from auth.users u where u.id = v_uid;
  return jsonb_build_object('org_id', p_org, 'studio', v_name, 'held', v_hold, 'changed', coalesce((v_r ->> 'changed')::boolean, false),
                            'status', v_r ->> 'status');
end $$;

-- ---- 5) grants: the two HQ calls for signed-in people (the HQ role is checked inside); the helpers server only ------------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r461_jobs()', 'public._r461_row(uuid,public.helm_trial_retention)',
                           'public.hq_trial_deletion_list(text,text,uuid,integer,integer)', 'public.hq_trial_deletion_hold(uuid,boolean,text)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant execute on function public.hq_trial_deletion_list(text,text,uuid,integer,integer) to authenticated';
    execute 'grant execute on function public.hq_trial_deletion_hold(uuid,boolean,text) to authenticated';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (461, '0461_r282_hq_trial_deletion') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the two HQ calls exist: signed-in yes (HQ role checked inside), anon no',
      has_function_privilege('authenticated', 'public.hq_trial_deletion_list(text,text,uuid,integer,integer)', 'execute')
      and has_function_privilege('authenticated', 'public.hq_trial_deletion_hold(uuid,boolean,text)', 'execute')
      and not has_function_privilege('anon', 'public.hq_trial_deletion_list(text,text,uuid,integer,integer)', 'execute')
      and not has_function_privilege('anon', 'public.hq_trial_deletion_hold(uuid,boolean,text)', 'execute')),
  ('02 helpers server only', not has_function_privilege('authenticated', 'public._r461_row(uuid,public.helm_trial_retention)', 'execute')
      and not has_function_privilege('authenticated', 'public._r461_jobs()', 'execute') and not has_function_privilege('anon', 'public._r461_jobs()', 'execute')),
  ('03 the list checks See studios, hold checks Change a studio', position('_hq27_require(''studios.read'', false)' in pg_get_functiondef('public.hq_trial_deletion_list(text,text,uuid,integer,integer)'::regprocedure)) > 0
      and position('_hq27_require(''studios.edit'', true)' in pg_get_functiondef('public.hq_trial_deletion_hold(uuid,boolean,text)'::regprocedure)) > 0),
  ('04 the deletion itself stays server only (purge, tick, dry run, set hold)', not exists (select 1 from unnest(array['public._trial_retention_purge_org(uuid)',
        'public.trial_retention_purge_due(integer)', 'public.trial_retention_tick()', 'public.trial_retention_dry_run(uuid,boolean)',
        'public.trial_retention_set_hold(uuid,boolean,text)']) f where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute'))),
  ('05 the retention tables stay closed to the app', not exists (select 1 from unnest(array['public.helm_trial_retention', 'public.trial_retention_schedule',
        'public.trial_retention_notices', 'public.trial_retention_runs']) t where has_table_privilege('authenticated', t, 'select,insert,update,delete')
        or has_table_privilege('anon', t, 'select,insert,update,delete'))),
  ('06 no delete in the new functions', not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
        and p.proname in ('hq_trial_deletion_list', 'hq_trial_deletion_hold', '_r461_row', '_r461_jobs') and p.prosrc ~* '\mdelete\s+from\M|\mtruncate\M|_purge_org|purge_due'))
) c("check", ok);
commit;
