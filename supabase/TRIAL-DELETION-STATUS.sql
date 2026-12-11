-- TRIAL-DELETION-STATUS.sql  READ-ONLY. Shows where trial deletion stands on this database. Changes nothing.
select 'switch' as item,
       (select case when delete_enabled then 'ON' else 'OFF' end || ', ' || retention_days || ' days, e-mail notice '
               || case when require_email_notice then 'required' else 'not required' end
          from public.helm_trial_retention where id) as status
union all
select 'hourly job (dates + warnings)',
       case when to_regclass('cron.job') is null then 'no pg_cron'
            else coalesce((xpath('/row/c/text()', query_to_xml('select count(*) as c from cron.job where active and jobname = ' || quote_literal('helm_trial_retention'), false, true, repeat('x', 0))))[1]::text, '0') || ' active' end
union all
select 'daily delete job',
       case when to_regclass('cron.job') is null then 'no pg_cron'
            else coalesce((xpath('/row/c/text()', query_to_xml('select count(*) as c from cron.job where active and jobname = ' || quote_literal('helm_trial_retention_purge'), false, true, repeat('x', 0))))[1]::text, '0') || ' active' end
union all
select 'studios scheduled', (select count(*)::text from public.trial_retention_schedule where status = 'scheduled')
union all
select 'studios deleted', (select count(*)::text from public.trial_retention_schedule where status = 'deleted')
union all
select 'deleted by hand (owner list)', (select count(*)::text from public.trial_retention_runs where action = 'purge' and counts ? 'manual')
union all
select 'warning e-mails sent', (select count(*)::text from public.trial_retention_notices where email_status = 'sent');
