-- APPLY-0463 (R282: uploaded files of free-trial studios whose data the trial deletion has ALREADY deleted are removed automatically by the comms-dispatch job; HQ shows "Files: X removed automatically, Y left"). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Needs 0184 (free-trial retention) and 0461 (HQ deletion list): run after APPLY-0459, APPLY-0461 and APPLY-0462. Then deploy comms-dispatch.
-- It deletes nothing itself (SQL cannot delete Storage files): three empty columns, three service-role-only functions (one only records "0 left" for studios with nothing to remove), the HQ list helper re-issued. Switching deletion off stops the file clean-up too. Same content as supabase/migrations/0463_r282_trial_files_cleanup.sql. The last result lists one row per check.
-- If APPLY-0463 was already run, paste APPLY-0463 again after re-running APPLY-0461.
-- Deploy order (docs/release/RELEASE-R284-OWNER-STEPS.md): deploy email-unsubscribe (--no-verify-jwt) FIRST, before comms-dispatch or any mailer
-- that sends the new (v2) unsubscribe links, and never roll email-unsubscribe back once v2 links have gone out. On production, before
-- deploying comms-dispatch, run the read-only checks (TRIAL-DELETION-RUNBOOK step 4 and select count(*) from public.trial_retention_files_due(1000);)
-- and confirm the list: Storage files it removes cannot be restored (database backups do not contain Storage files).
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0463_r282_trial_files_cleanup.sql - R282 (owner, 9 Dec 2026: "remove the uploaded files of free-trial studios whose data the
-- trial deletion has already deleted, automatically - and make it safe, so it never touches anything else").
-- Forward-only, additive, safe to run twice. ASCII only. No doubled quotes and no empty-string literal except the usual
-- set search_path = '' of every definer function (the owner pastes the APPLY file into the Supabase editor, which once
-- misread doubled quotes inside a string).
-- REQUIRES 0184 (free-trial retention: helm_trial_retention, trial_retention_schedule, _trial_retention_block, _tr184_settings),
--          0461 (_r461_row, the HQ deletion list), 0166 (organizations.is_sample_master), Supabase Storage (storage.objects).
--
-- What existed before: the nightly deletion (0184 _trial_retention_purge_org, and the owner's by-hand TRIAL-DELETION-4) deletes
-- a free-trial studio's rows and sets trial_retention_schedule.status = 'deleted'. It cannot delete the studio's uploaded files:
-- Supabase allows deleting Storage files only through the Storage API with the service key, never with SQL. So the owner
-- deleted the leftover studio folders by hand in Supabase -> Storage.
--
-- In plain words:
--   1  Three new empty columns on trial_retention_schedule: files_removed (how many files the automatic clean-up removed, added
--      up), files_left (how many it saw still there at its last check) and files_checked_at (when it last checked).
--   2  trial_retention_files_due(p_limit)  (service role only, i.e. the comms-dispatch job) lists the uploaded files that may be
--      removed. A file is listed ONLY when ALL of these hold:
--        * the deletion switch helm_trial_retention.delete_enabled is ON (switching deletion off also stops the file clean-up:
--          that is the emergency stop);
--        * the studio's schedule row says status = 'deleted';
--        * _trial_retention_block(studio) = 'already_deleted' - the 0184 safety answer. A studio that later paid, is active, ever
--          paid, had a paid period, a checkout subscription, is the sample master, or whose trial is running again gets a
--          DIFFERENT answer and is skipped (prod: the owner's paid test studio is 'deleted' but on an active plan - skipped);
--        * the studio is not the 00000000-0000-4000-8000-000000000001 template and not a sample master;
--        * the file is in one of the seven studio-upload buckets (booklet-snapshots, chat-media, event-docs, invite-media,
--          member-avatars, task-proof, vendor-invoices). helm-manual (Helm's own manual) and any other bucket are never listed;
--        * the file's FIRST folder is exactly the studio id: split_part(name, '/', 1) = studio id (and the name has a folder).
--          Never a LIKE, never a prefix, so a look-alike folder (<id>x/..., <id>-copy/...) or the id deeper in a path
--          (other/<id>/...) never matches. The upload-quarantine bucket keeps <bucket>/<studio>/... and is never listed.
--      A studio whose files were all removed at its last check is looked at again at most once a day (no work every minute).
--   3  trial_retention_files_mark(studio, removed, left)  (service role only) records the result of one clean-up on that studio's
--      schedule row: files_removed += removed, files_left = left, files_checked_at = now(). Only the three new columns, only on a
--      row whose status is 'deleted'. Nothing else.
--   3b trial_retention_files_mark_empty()  (service role only; R284 review) sets files_left = 0, files_checked_at = now() on the
--      rows trial_retention_files_due would look at (same filters) that have no file left in the seven buckets, so a studio with
--      nothing to remove is looked at again at most once a day instead of on every run. Deletion switched off -> does nothing.
--   4  _r461_row (the HQ deletion list, 0461) also returns files_removed and files_checked_at; files_left comes from the last
--      check when there was one (else, as before, from the count the deletion itself recorded). HQ shows
--      "Files: X removed automatically, Y left" with the time of the last check.
--   The Storage files themselves are removed by comms-dispatch (trial-files.mjs re-checks every row again before it removes
--   anything). Nothing in this file deletes a file or a row.
-- ZERO DATA LOSS: three nullable columns (add column if not exists), new functions, one helper re-issued (same signature, same
-- grants). No drop, no truncate, no delete, no new table, no grant of another object changes. The three new functions are
-- revoked from public / anon / authenticated and granted to service_role only.
-- ROLLBACK (manual, only if ever needed): revoke execute on trial_retention_files_due, trial_retention_files_mark and
-- trial_retention_files_mark_empty from service_role (the dispatcher then removes nothing). The emergency stop needs no rollback: switch deletion off.

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_trial_retention') is null or to_regclass('public.trial_retention_schedule') is null then
    raise exception 'STOP 0463: 0184 (free-trial retention tables) is not applied'; end if;
  if to_regprocedure('public._trial_retention_block(uuid)') is null or to_regprocedure('public._tr184_settings()') is null
     or to_regprocedure('public._tr184_tz(text)') is null or to_regprocedure('public._tr184_local_date(timestamp with time zone,text)') is null
     or to_regprocedure('public._tr184_last_day(uuid,text)') is null or to_regprocedure('public._trial_expired_at(uuid)') is null
     or to_regprocedure('public._tr184_wait_reason(uuid)') is null then
    raise exception 'STOP 0463: 0184 (free-trial retention functions) is not applied'; end if;
  if to_regprocedure('public._r461_row(uuid,public.helm_trial_retention)') is null then
    raise exception 'STOP 0463: 0461 (HQ free-trial deletion list) is not applied - paste APPLY-0461 first'; end if;
  if not exists (select 1 from pg_attribute a where a.attrelid = 'public.organizations'::regclass and a.attname = 'is_sample_master' and not a.attisdropped) then
    raise exception 'STOP 0463: 0166 (organizations.is_sample_master) is not applied'; end if;
  if to_regclass('storage.objects') is null then raise exception 'STOP 0463: storage.objects is missing (Supabase Storage)'; end if;
end $$;

-- ---- 1) three empty columns on the schedule row (no new table: a new org_id table would join the 0184 purge / keep lists) ----------
alter table public.trial_retention_schedule add column if not exists files_removed integer;
alter table public.trial_retention_schedule add column if not exists files_left integer;
alter table public.trial_retention_schedule add column if not exists files_checked_at timestamptz;

-- ---- 2) the files that may be removed (service role only) -------------------------------------------------------------------------
create or replace function public.trial_retention_files_due(p_limit integer default 200)
returns table(org_id uuid, bucket text, name text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
-- r282-0463: ONLY files of a studio whose free-trial data the deletion has already deleted, in a studio-upload bucket, whose
-- first folder is exactly the studio id. Switch off -> nothing.
declare cfg public.helm_trial_retention; v_lim int := greatest(1, least(coalesce(p_limit, 200), 1000)); v_orgs uuid[];
begin
  cfg := public._tr184_settings();
  if not coalesce(cfg.delete_enabled, false) then return; end if;
  select coalesce(array_agg(s.org_id order by s.org_id), array[]::uuid[]) into v_orgs
    from public.trial_retention_schedule s
    join public.organizations o on o.id = s.org_id
   where s.status = 'deleted'
     and s.org_id <> '00000000-0000-4000-8000-000000000001'::uuid
     and not coalesce(o.is_sample_master, false)
     and (s.files_checked_at is null or coalesce(s.files_left, 1) > 0 or s.files_checked_at < now() - interval '1 day')
     and public._trial_retention_block(s.org_id) = 'already_deleted';
  if cardinality(v_orgs) = 0 then return; end if;
  return query
    select x.id, so.bucket_id::text, so.name::text
      from unnest(v_orgs) x(id)
      join storage.objects so on split_part(so.name, '/', 1) = x.id::text
     where so.bucket_id in ('booklet-snapshots', 'chat-media', 'event-docs', 'invite-media', 'member-avatars', 'task-proof', 'vendor-invoices')
       and so.name is not null and strpos(so.name, '/') > 0
     order by x.id, so.bucket_id, so.name
     limit v_lim;
end $$;

-- ---- 3) record one clean-up on the schedule row (service role only; the three new columns, deleted rows only) -----------------------
create or replace function public.trial_retention_files_mark(p_org uuid, p_removed integer, p_left integer)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r282-0463: files_removed adds up, files_left is the last count, files_checked_at = now(). Nothing else changes.
declare n int;
begin
  if p_org is null then return false; end if;
  update public.trial_retention_schedule t
     set files_removed = coalesce(t.files_removed, 0) + greatest(0, least(coalesce(p_removed, 0), 1000000)),
         files_left = greatest(0, least(coalesce(p_left, 0), 1000000)),
         files_checked_at = now()
   where t.org_id = p_org and t.status = 'deleted';
  get diagnostics n = row_count;
  return n > 0;
end $$;

-- ---- 3b) studios with nothing left to remove: record "0 left" so they are not looked at again every run (service role only) -------
-- R284 review: a deleted trial that never uploaded anything (or whose files were all removed by hand) is never listed by
-- trial_retention_files_due, so trial_retention_files_mark was never called for it and it was scanned again on every run.
-- This sets files_left = 0, files_checked_at = now() on exactly the rows trial_retention_files_due would look at (same filters)
-- that have NO file left in the seven studio-upload buckets under their own folder. Then the once-a-day rule applies to them.
-- It only writes those two columns; it never removes a file or a row. Deletion switched off -> 0 (does nothing).
create or replace function public.trial_retention_files_mark_empty()
returns integer language plpgsql volatile security definer set search_path = '' as $$
-- r282-0463 (R284 review): mark due-but-empty studios as checked. Two columns only; never removes anything.
declare cfg public.helm_trial_retention; n int;
begin
  cfg := public._tr184_settings();
  if not coalesce(cfg.delete_enabled, false) then return 0; end if;
  update public.trial_retention_schedule t
     set files_left = 0,
         files_checked_at = now()
    from public.organizations o
   where o.id = t.org_id
     and t.status = 'deleted'
     and t.org_id <> '00000000-0000-4000-8000-000000000001'::uuid
     and not coalesce(o.is_sample_master, false)
     and (t.files_checked_at is null or coalesce(t.files_left, 1) > 0 or t.files_checked_at < now() - interval '1 day')
     and public._trial_retention_block(t.org_id) = 'already_deleted'
     and not exists (select 1 from storage.objects so
                      where so.bucket_id in ('booklet-snapshots', 'chat-media', 'event-docs', 'invite-media', 'member-avatars', 'task-proof', 'vendor-invoices')
                        and so.name is not null and strpos(so.name, '/') > 0
                        and split_part(so.name, '/', 1) = t.org_id::text);
  get diagnostics n = row_count;
  return n;
end $$;

-- ---- 4) the HQ list row (0461) + files removed automatically / left / last check -------------------------------------------------
create or replace function public._r461_row(p_org uuid, p_cfg public.helm_trial_retention)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r282-0461 + r282-0463 (files removed automatically, files left at the last check, when)
declare o record; sch public.trial_retention_schedule; v_tz text; v_today date; v_last date; v_state text; v_block text;
  v_del date; v_proj boolean := false; v_wait text; v_run record; v_rows bigint; v_held_at timestamptz; v_notices jsonb;
  v_files_run bigint;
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
  if (v_run.counts ->> 'storage_objects_left') ~ '^-?[0-9]+$' then v_files_run := (v_run.counts ->> 'storage_objects_left')::bigint; end if;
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
    'files_left', case when v_state = 'deleted' then case when sch.files_checked_at is not null then coalesce(sch.files_left, 0)::bigint else v_files_run end end,
    'files_removed', case when v_state = 'deleted' then sch.files_removed end,
    'files_checked_at', case when v_state = 'deleted' then sch.files_checked_at end,
    'manual', v_state = 'deleted' and coalesce(v_run.counts ? 'manual', false),
    'manual_note', case when v_state = 'deleted' then left(v_run.counts ->> 'manual', 120) end,
    'updated_at', sch.updated_at);
end $$;

-- ---- 5) grants: the two new functions for the service role only; the HQ helper stays server only ------------------------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public.trial_retention_files_due(integer)', 'public.trial_retention_files_mark(uuid,integer,integer)',
                           'public.trial_retention_files_mark_empty()', 'public._r461_row(uuid,public.helm_trial_retention)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.trial_retention_files_due(integer) to service_role';
    execute 'grant execute on function public.trial_retention_files_mark(uuid,integer,integer) to service_role';
    execute 'grant execute on function public.trial_retention_files_mark_empty() to service_role';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (463, '0463_r282_trial_files_cleanup') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the three file functions: service role only (anon and signed-in people refused)',
      has_function_privilege('service_role', 'public.trial_retention_files_due(integer)', 'execute')
      and has_function_privilege('service_role', 'public.trial_retention_files_mark(uuid,integer,integer)', 'execute')
      and has_function_privilege('service_role', 'public.trial_retention_files_mark_empty()', 'execute')
      and not has_function_privilege('anon', 'public.trial_retention_files_mark_empty()', 'execute')
      and not has_function_privilege('authenticated', 'public.trial_retention_files_mark_empty()', 'execute')
      and not has_function_privilege('anon', 'public.trial_retention_files_due(integer)', 'execute')
      and not has_function_privilege('authenticated', 'public.trial_retention_files_due(integer)', 'execute')
      and not has_function_privilege('anon', 'public.trial_retention_files_mark(uuid,integer,integer)', 'execute')
      and not has_function_privilege('authenticated', 'public.trial_retention_files_mark(uuid,integer,integer)', 'execute')),
  ('02 the three new columns are there', (select count(*) from pg_attribute a where a.attrelid = 'public.trial_retention_schedule'::regclass
      and a.attname in ('files_removed', 'files_left', 'files_checked_at') and not a.attisdropped) = 3),
  ('03 the HQ list helper stays server only and the HQ list still checks See studios', not has_function_privilege('authenticated', 'public._r461_row(uuid,public.helm_trial_retention)', 'execute')
      and not has_function_privilege('anon', 'public._r461_row(uuid,public.helm_trial_retention)', 'execute')
      and position('studios.read' in (select p.prosrc from pg_proc p where p.oid = 'public.hq_trial_deletion_list(text,text,uuid,integer,integer)'::regprocedure)) > 0),
  ('04 no delete, truncate or insert in the new functions', not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname in ('trial_retention_files_due', 'trial_retention_files_mark', 'trial_retention_files_mark_empty', '_r461_row')
        and p.prosrc ~* '\mdelete\M|\mtruncate\M|\minsert\M|_purge_org|purge_due')),
  ('05 every file listed now belongs to a studio whose trial data is already deleted, under its own folder', not exists (
      select 1 from public.trial_retention_files_due(1000) f
       where public._trial_retention_block(f.org_id) is distinct from 'already_deleted' or split_part(f.name, '/', 1) <> f.org_id::text)),
  ('06 the retention tables stay closed to the app', not exists (select 1 from unnest(array['public.helm_trial_retention', 'public.trial_retention_schedule',
        'public.trial_retention_notices', 'public.trial_retention_runs']) t where has_table_privilege('authenticated', t, 'select,insert,update,delete')
        or has_table_privilege('anon', t, 'select,insert,update,delete')))
) c("check", ok);
commit;
