-- TRIAL-DELETION-1-PRECHECK.sql  (R282f)  READ-ONLY. Changes nothing, deletes nothing. Safe to run any time.
-- Run in the Supabase SQL editor: STAGING first, then PRODUCTION. Run it twice; both runs must look the same.
-- Every row in result 1 must say ok = true before you run TRIAL-DELETION-2-SWITCH-ON.sql.
-- Result 2 lists the ended free trials and the date each one WOULD be deleted (never sooner than 30 days from today).

-- RESULT 1: readiness checks
select check_name, ok, detail from (values
  ('01 trial deletion code installed (0184)',
     to_regprocedure('public.trial_retention_purge_due(integer)') is not null
     and to_regprocedure('public._trial_retention_purge_org(uuid)') is not null
     and to_regprocedure('public.trial_retention_tick()') is not null
     and to_regprocedure('public.trial_retention_dry_run(uuid,boolean)') is not null,
     'purge, tick and dry-run functions'),
  ('02 deletion warning e-mails installed (0329)',
     to_regprocedure('public.trial_retention_email_claim(integer)') is not null
     and to_regprocedure('public.trial_retention_email_mark(uuid,text)') is not null,
     'comms-dispatch sends the 30 / 7 / 1 day e-mails through these'),
  ('03 accidental-delete guard installed (0296)',
     to_regprocedure('public._r55_purge_allowed(uuid,boolean)') is not null,
     'only the trial purge may delete inside a trial studio'),
  ('04 switch row present',
     exists (select 1 from public.helm_trial_retention where id),
     (select 'delete_enabled=' || delete_enabled || ', retention_days=' || retention_days || ', require_email_notice='
             || require_email_notice || ', max_deletes_per_run=' || max_deletes_per_run from public.helm_trial_retention where id)),
  ('05 every studio table is sorted (purge or keep)',
     (select count(*) = 0 from unnest(public._tr184_org_tables()) u(tab)
       where not (u.tab = any(public._tr184_purge_tables())) and not (u.tab = any(public._tr184_keep_tables()))),
     coalesce((select 'NOT SORTED: ' || string_agg(u.tab, ', ') from unnest(public._tr184_org_tables()) u(tab)
       where not (u.tab = any(public._tr184_purge_tables())) and not (u.tab = any(public._tr184_keep_tables()))), 'all sorted')),
  ('06 pg_cron available',
     to_regclass('cron.job') is not null, 'needed for the hourly + daily jobs'),
  ('07 hourly job helm_trial_retention present (gives dates + sends warnings)',
     case when to_regclass('cron.job') is null then false else (xpath('/row/c/text()', query_to_xml('select count(*) as c from cron.job where jobname = ' || quote_literal('helm_trial_retention'), false, true, repeat('x', 0))))[1]::text::int > 0 end,
     'if false, SWITCH-ON adds it'),
  ('08 info: daily delete job helm_trial_retention_purge',
     true,
     case when to_regclass('cron.job') is null then 'no pg_cron'
          when (xpath('/row/c/text()', query_to_xml('select count(*) as c from cron.job where jobname = ' || quote_literal('helm_trial_retention_purge'), false, true, repeat('x', 0))))[1]::text::int > 0 then 'already present'
          else 'not present yet - SWITCH-ON adds it' end),
  ('09 nothing stuck from an earlier attempt',
     (select count(*) = 0 from public.trial_retention_schedule where status in ('purging', 'failed')),
     (select count(*) || ' studio(s) purging/failed' from public.trial_retention_schedule where status in ('purging', 'failed')))
) as c(check_name, ok, detail)
order by check_name;

-- RESULT 2: who would be affected (read-only report; studio names and dates only)
select s->>'name'                         as studio,
       (s->>'eligible')::boolean          as will_be_deleted,
       s->>'block_reason'                 as why_not,
       s->>'last_trial_day'               as trial_ended,
       s->>'days_since_trial_end'         as days_ago,
       coalesce(s->>'delete_on', s->>'projected_delete_on') as deletion_date_if_switched_on_today,
       s->>'hold_reason'                  as on_hold
  from jsonb_array_elements(public.trial_retention_dry_run(null, false)->'studios') s
 order by (s->>'eligible')::boolean desc, s->>'last_trial_day';
