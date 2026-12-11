-- TRIAL-DELETION-3-SWITCH-OFF.sql  (R282f)  Emergency stop. Deletes nothing. Safe to run any time, any number of times.
-- Turns the free-trial deletion switch off and pauses the daily delete job. Studios already given a date keep their
-- schedule row, but nothing is deleted and no more warnings go out while the switch is off.
-- Data that was already deleted does NOT come back (only a database backup could restore it).
-- To switch on again later: TRIAL-DELETION-2-SWITCH-ON.sql (dates only ever move later, never earlier).

update public.helm_trial_retention
   set delete_enabled = false,
       notes = 'Switched OFF by the owner (R282f emergency stop).',
       updated_at = now()
 where id = true and delete_enabled;

do $$
begin
  if to_regclass('cron.job') is not null then
    perform cron.alter_job(jobid, active := false) from cron.job
     where jobname = 'helm_trial_retention_purge' and active;
  end if;
end $$;

-- VERIFY: both rows must say true
select check_name, ok from (values
  ('1 deletion switch off', (select not delete_enabled from public.helm_trial_retention where id)),
  ('2 daily delete job paused or absent',
     (to_regclass('cron.job') is null or (xpath('/row/c/text()', query_to_xml('select count(*) as c from cron.job where jobname = ' || quote_literal('helm_trial_retention_purge') || ' and active', false, true, repeat('x', 0))))[1]::text::int = 0))
) as v(check_name, ok)
order by check_name;
