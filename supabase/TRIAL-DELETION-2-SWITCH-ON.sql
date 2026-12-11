-- TRIAL-DELETION-2-SWITCH-ON.sql  (R282f)  Switches ON the free-trial data deletion that the trial terms promise.
-- Run ONLY after TRIAL-DELETION-1-PRECHECK.sql shows ok = true on every row. STAGING first, then PRODUCTION.
-- Safe to run twice (the second run changes nothing).
--
-- WHAT THIS CHANGES (and nothing else):
--   a) helm_trial_retention: delete_enabled = true (60 days, e-mail notice required, at most 5 studios a day)
--   b) adds the daily job helm_trial_retention_purge (22:13 UTC = 03:43 India) and, if missing, the hourly job
--      helm_trial_retention
-- WHAT HAPPENS AFTER:
--   * Nothing is deleted today. Within the hour each ended, never-paid free trial gets a deletion date:
--     trial end + 60 days, but NEVER sooner than 30 days from today.
--   * The studio owner gets e-mails 30, 7 and 1 day before that date (and a bell note). A studio is deleted only if
--     at least one of those e-mails was really sent, the final notice is 20 hours to 14 days old, it is still an
--     unpaid trial, it is not on hold, and no other studio's data points at it.
--   * Paying at any time cancels the deletion. Paid studios are never touched.
--   * Deleted: the workspace content (events, quotes, clients, leads, stock, vendors, staff, layouts, chat, ...).
--     Kept: the studio row, logins, subscription, billing, consent, security records and settings.
--     Uploaded files in Storage are NOT removed by SQL - see the runbook (our team removes them).
--   * Undo before a date: TRIAL-DELETION-3-SWITCH-OFF.sql (stops everything; nothing already deleted comes back).
--   * Keep one studio: select public.trial_retention_set_hold('<studio id>', true, 'reason');

do $$
begin
  if to_regprocedure('public.trial_retention_purge_due(integer)') is null
     or to_regprocedure('public._trial_retention_purge_org(uuid)') is null
     or to_regprocedure('public.trial_retention_email_claim(integer)') is null
     or to_regprocedure('public._r55_purge_allowed(uuid,boolean)') is null then
    raise exception 'STOP: trial deletion code (0184 / 0296 / 0329) is not installed - run the precheck';
  end if;
  if exists (select 1 from unnest(public._tr184_org_tables()) u(tab)
              where not (u.tab = any(public._tr184_purge_tables())) and not (u.tab = any(public._tr184_keep_tables()))) then
    raise exception 'STOP: some studio tables are not sorted into delete / keep - run the precheck (row 05)';
  end if;
  if exists (select 1 from public.trial_retention_schedule where status in ('purging', 'failed')) then
    raise exception 'STOP: a studio is stuck in purging / failed - run the precheck (row 09)';
  end if;
  if to_regclass('cron.job') is null then
    raise exception 'STOP: pg_cron is not installed on this database';
  end if;
end $$;

update public.helm_trial_retention
   set delete_enabled = true, retention_days = 60, require_email_notice = true, max_deletes_per_run = 5,
       notes = 'Switched on by the owner (R282f): 60 days after the trial ends, e-mails 30 / 7 / 1 day before.',
       updated_at = now()
 where id = true
   and (delete_enabled is distinct from true or retention_days is distinct from 60
        or require_email_notice is distinct from true or max_deletes_per_run is distinct from 5);

select cron.schedule('helm_trial_retention', '27 * * * *', 'select public.trial_retention_tick()')
 where not exists (select 1 from cron.job where jobname = 'helm_trial_retention');

select cron.schedule('helm_trial_retention_purge', '13 22 * * *', 'select public.trial_retention_purge_due()')
 where not exists (select 1 from cron.job where jobname = 'helm_trial_retention_purge');

-- a job that exists but was paused (for example by SWITCH-OFF) is switched back on
select cron.alter_job(jobid, active := true) from cron.job
 where jobname in ('helm_trial_retention', 'helm_trial_retention_purge') and not active;

-- VERIFY: every row must say true
select check_name, ok from (values
  ('1 deletion switch on, 60 days, e-mail notice required',
     (select delete_enabled and retention_days = 60 and require_email_notice and max_deletes_per_run = 5
        from public.helm_trial_retention where id)),
  ('2 hourly job helm_trial_retention active',
     (select count(*) = 1 from cron.job where jobname = 'helm_trial_retention' and active)),
  ('3 daily job helm_trial_retention_purge active',
     (select count(*) = 1 from cron.job where jobname = 'helm_trial_retention_purge' and active)),
  ('4 nothing deleted by this script',
     (select count(*) = 0 from public.trial_retention_runs where action = 'purge' and created_at > now() - interval '10 minutes'))
) as v(check_name, ok)
order by check_name;
