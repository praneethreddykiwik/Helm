-- APPLY-0475 - R297 phase B: the gate in front of the message sender timer. Paste the whole file. Safe to run twice.
-- Run on STAGING first, then on LIVE. NOTHING changes by running this: no job is touched until the owner runs comms_kick_adopt by hand.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0475_r297_dispatch_kick.sql - R297 (owner, 14 Dec 2026: sender efficiency - phase B, wake the sender only when needed).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0473 (the same queue list as comms_dispatch_due). Works without pg_cron (then there is simply nothing to adopt).
--
-- What existed before: a timer job calls the message sender every minute, also when no message is waiting. Since 0473 such
-- a run is cheap (one database call), but the edge function still starts about 1440 times a day.
--
-- In plain words:
--   1  A gate, comms_dispatch_kick(), can stand between the timer and the sender. It looks at the queues INSIDE the database
--      (no network) and passes the call on only when a message is waiting, or when the sender has not been called for
--      floor_minutes (10) - so the sender still runs at least every 10 minutes whatever happens.
--   2  NOTHING changes by running this file. The gate is used only after the owner runs comms_kick_adopt() by hand. That
--      keeps the job, its name, its schedule and its active flag, and only puts the gate in front: the command the job ran
--      before is kept and is exactly what the gate runs when it passes a call on (same address, same secret).
--   3  Three modes (comms_kick_mode): off = every run is passed on (the behaviour before, default). shadow = every run is
--      still passed on, and the gate only counts how often it WOULD have skipped. on = runs with nothing waiting are skipped.
--   4  comms_kick_release() gives the job its old command back, exactly. comms_kick_report() shows the state (never the
--      command, which can carry a secret).
--   5  The queue check is the 0473 list (not sent yet and still pending, no timing rules): too many calls are possible,
--      too few are not. A queue that cannot be read counts as waiting (fail open).
-- HQ System health stays green: the job stays active and runs every minute, and the sender heartbeat is at most
-- floor_minutes old (HQ turns red after 15 minutes).
-- ZERO DATA LOSS: one new one-row table, new functions. No queue row is read out, changed or deleted. No job is created,
-- paused or unscheduled. The only change to a job is its command, and only when the owner runs comms_kick_adopt().
-- ROLLBACK (manual): run comms_kick_mode with off, or run comms_kick_release (both are in the owner steps)

do $$ begin
  if to_regprocedure('public.comms_dispatch_due(integer)') is null then raise exception 'STOP 0475: 0473 (comms_dispatch_due) is not applied'; end if;
end $$;

create table if not exists public.comms_kick_state (
  id            boolean     primary key default true,
  mode          text        not null default 'off',
  floor_minutes integer     not null default 10,
  job_name      text,
  prev_command  text,
  adopted_at    timestamptz,
  last_run_at   timestamptz,
  last_call_at  timestamptz,
  gate_call_at  timestamptz,
  runs          bigint      not null default 0,
  calls         bigint      not null default 0,
  skips         bigint      not null default 0,
  would_skip    bigint      not null default 0,
  last_decision text,
  updated_at    timestamptz not null default now(),
  constraint comms_kick_state_one_row check (id),
  constraint comms_kick_state_mode_chk check (mode in ('off', 'shadow', 'on')),
  constraint comms_kick_state_floor_chk check (floor_minutes between 2 and 12)
);
comment on table public.comms_kick_state is
  'r297-0475: one row - the gate in front of the message sender timer: mode off / shadow / on, the job command kept from before the adoption (never shown), counters. Written only by the comms_kick_* functions.';
alter table public.comms_kick_state enable row level security;

-- is a message waiting in any queue (the 0473 list). Fail open: a queue that cannot be read counts as waiting.
create or replace function public._r475_anything_due()
returns boolean language plpgsql stable set search_path = '' as $$
-- r297-0475
declare q record; v_hit boolean;
begin
  for q in
    select * from (values
      ('comms',            'comms_outbox',            'sent_at is null and status = ''pending'''),
      ('trial_reminder',   'trial_reminders',         'email_sent_at is null and email_status = ''pending'''),
      ('trial_retention',  'trial_retention_notices', 'email_sent_at is null and email_status = ''pending'''),
      ('assign_notify',    'assign_notify_outbox',    'sent_at is null and status = ''pending'''),
      ('task_wa',          'task_wa_outbox',          'status = ''queued'''),
      ('delivery_reminder', 'delivery_reminder_sends', 'sent_at is null and status = ''pending'''),
      ('vendor_request',   'vendor_request_sends',    'sent_at is null and status = ''pending'' and channel = ''email'''),
      ('vendor_bill',      'vendor_bill_mail_outbox', 'sent_at is null and status = ''pending'''),
      ('runsheet',         'runsheet_reminder_sends', 'sent_at is null and status = ''pending'' and channel = ''email'''),
      ('staff_email',      'staff_email_outbox',      'sent_at is null and status = ''pending'''),
      ('staff_update',     'staff_update_outbox',     'sent_at is null and status = ''pending'''),
      ('eve_email',        'eve_reminder_outbox',     'sent_at is null and status = ''pending'' and channel = ''email'''),
      ('eve_whatsapp',     'eve_reminder_outbox',     'sent_at is null and status = ''pending'' and channel = ''whatsapp'''),
      ('cantwork',         'cantwork_email_outbox',   'sent_at is null and status = ''pending'''),
      ('enquiry_reply',    'lead_enquiries',          'sent_at is null and reply_status = ''pending'''),
      ('helm_notice',      'helm_notice_outbox',      'sent_at is null'),
      ('welcome',          'welcome_email_outbox',    'sent_at is null')
    ) v(lane, tbl, cond)
  loop
    begin
      if to_regclass('public.' || q.tbl) is null then return true; end if;
      execute format('select exists (select 1 from public.%I where %s)', q.tbl, q.cond) into v_hit;
    exception when query_canceled or others then   -- also a check that runs out of time: the sender is asked, as before
      return true;
    end;
    if coalesce(v_hit, true) then return true; end if;
  end loop;
  return false;
end $$;

-- the timer command after the adoption. Passes the call on (= runs the command the job had before) or skips it.
-- Not adopted -> a FAILED run (visible in HQ - Scheduled jobs), never a silent nothing.
create or replace function public.comms_dispatch_kick()
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r297-0475: definer like every comms function (house rule). No API role may run it - only the timer and the owner.
declare s public.comms_kick_state; v_due boolean; v_floor boolean; v_need boolean; v_call boolean; v_dec text;
begin
  select * into s from public.comms_kick_state x where x.id for update;
  if s.id is null or coalesce(s.prev_command, '') = '' then
    raise exception 'comms_dispatch_kick: not adopted - run comms_kick_adopt() or give the job its command back' using errcode = '55000';
  end if;

  v_due := public._r475_anything_due();
  v_floor := s.gate_call_at is null or s.gate_call_at <= now() - make_interval(mins => s.floor_minutes) + interval '20 seconds';
  v_need := v_due or v_floor;
  v_call := s.mode <> 'on' or v_need;
  v_dec := case when s.mode = 'off' then 'pass'
                when s.mode = 'shadow' and v_need then 'shadow_call'
                when s.mode = 'shadow' then 'shadow_would_skip'
                when v_due then 'call_due'
                when v_floor then 'call_floor'
                else 'skip' end;

  if v_call then
    -- the command the job ran before, in the same name search order a timer job has
    perform set_config('search_path', '"$user", public, extensions', true);
    execute s.prev_command;
  end if;

  update public.comms_kick_state x
     set last_run_at = now(), runs = x.runs + 1, last_decision = v_dec,
         last_call_at = case when v_call then now() else x.last_call_at end,
         gate_call_at = case when s.mode <> 'off' and v_need then now() else x.gate_call_at end,
         calls = x.calls + case when v_call then 1 else 0 end,
         skips = x.skips + case when v_call then 0 else 1 end,
         would_skip = x.would_skip + case when v_dec = 'shadow_would_skip' then 1 else 0 end,
         updated_at = now()
   where x.id;
  return v_dec;
end $$;

-- OWNER ONLY, by hand: put the gate in front of the sender timer. Keeps name, schedule and active - only the command changes.
create or replace function public.comms_kick_adopt(p_job text default 'helm_comms_dispatch')
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r297-0475
declare j record; v_kick constant text := 'select public.comms_dispatch_kick()';
begin
  if to_regclass('cron.job') is null or to_regproc('cron.alter_job') is null then return 'pg_cron is not enabled here - nothing to adopt'; end if;
  execute 'select jobid, command, schedule, active from cron.job where jobname = $1 order by jobid limit 1' into j using p_job;
  if j.jobid is null then return 'no job named ' || coalesce(p_job, '(null)') || ' - nothing changed'; end if;
  if position('comms_dispatch_kick' in coalesce(j.command, '')) > 0 then return 'already adopted - nothing changed'; end if;
  if position('/functions/v1/comms-dispatch' in coalesce(j.command, '')) = 0
     and position('ops_kick_mailer(''comms-dispatch'')' in coalesce(j.command, '')) = 0 then
    return 'job ' || p_job || ' does not call comms-dispatch - nothing changed';
  end if;
  insert into public.comms_kick_state (id) values (true) on conflict (id) do nothing;
  update public.comms_kick_state x
     set job_name = p_job, prev_command = j.command, adopted_at = now(), mode = 'off', gate_call_at = null, updated_at = now()
   where x.id;
  execute 'select cron.alter_job(job_id := $1, command := $2)' using j.jobid, v_kick;
  return 'adopted: job ' || p_job || ' now runs through the gate (mode off = every run is passed on, as before). Next: select public.comms_kick_mode(''shadow'')';
end $$;

-- OWNER ONLY, by hand: give the job its command from before the adoption back, exactly
create or replace function public.comms_kick_release()
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r297-0475
declare s public.comms_kick_state; j record;
begin
  select * into s from public.comms_kick_state x where x.id for update;
  if s.id is null or coalesce(s.prev_command, '') = '' then return 'not adopted - nothing changed'; end if;
  if to_regclass('cron.job') is null or to_regproc('cron.alter_job') is null then return 'pg_cron is not enabled here - nothing changed'; end if;
  execute 'select jobid, command from cron.job where jobname = $1 order by jobid limit 1' into j using s.job_name;
  if j.jobid is null then return 'job ' || coalesce(s.job_name, '(null)') || ' is gone - nothing changed'; end if;
  if position('comms_dispatch_kick' in coalesce(j.command, '')) = 0 then
    update public.comms_kick_state x set mode = 'off', prev_command = null, job_name = null, adopted_at = null, updated_at = now() where x.id;
    return 'the job no longer runs through the gate (changed by hand) - only the gate state was cleared';
  end if;
  execute 'select cron.alter_job(job_id := $1, command := $2)' using j.jobid, s.prev_command;
  update public.comms_kick_state x set mode = 'off', prev_command = null, job_name = null, adopted_at = null, gate_call_at = null, updated_at = now() where x.id;
  return 'released: job ' || s.job_name || ' has its old command back';
end $$;

-- OWNER ONLY, by hand: off / shadow / on (+ optionally the floor, 2..12 minutes)
create or replace function public.comms_kick_mode(p_mode text, p_floor_minutes integer default null)
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r297-0475
declare s public.comms_kick_state;
begin
  if coalesce(p_mode, '') not in ('off', 'shadow', 'on') then raise exception 'comms_kick_mode: off, shadow or on' using errcode = '22023'; end if;
  if p_floor_minutes is not null and p_floor_minutes not between 2 and 12 then raise exception 'comms_kick_mode: floor 2..12 minutes' using errcode = '22023'; end if;
  insert into public.comms_kick_state (id) values (true) on conflict (id) do nothing;
  select * into s from public.comms_kick_state x where x.id for update;
  if p_mode <> 'off' and coalesce(s.prev_command, '') = '' then return 'not adopted yet - run comms_kick_adopt() first; nothing changed'; end if;
  update public.comms_kick_state x
     set mode = p_mode, floor_minutes = coalesce(p_floor_minutes, x.floor_minutes),
         gate_call_at = case when x.mode is distinct from p_mode then null else x.gate_call_at end, updated_at = now()
   where x.id returning * into s;
  return 'mode ' || s.mode || ', the sender is called at least every ' || s.floor_minutes || ' minutes';
end $$;

-- OWNER ONLY, by hand: the state in one answer (never the command)
create or replace function public.comms_kick_report()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r297-0475
declare s public.comms_kick_state; j record; v_job jsonb := null;
begin
  select * into s from public.comms_kick_state x where x.id;
  if to_regclass('cron.job') is not null then
    execute 'select jobname, schedule, active, position(''comms_dispatch_kick'' in command) > 0 as gated from cron.job where jobname = $1 order by jobid limit 1'
      into j using coalesce(s.job_name, 'helm_comms_dispatch');
    if j.jobname is not null then v_job := jsonb_build_object('name', j.jobname, 'schedule', j.schedule, 'active', j.active, 'runs_through_gate', j.gated); end if;
  end if;
  return jsonb_build_object('marker', 'r297-0475', 'mode', coalesce(s.mode, 'off'), 'adopted', coalesce(s.prev_command, '') <> '',
    'adopted_at', s.adopted_at, 'floor_minutes', coalesce(s.floor_minutes, 10), 'timer_job', v_job,
    'last_run_at', s.last_run_at, 'last_call_at', s.last_call_at, 'last_decision', s.last_decision,
    'runs', coalesce(s.runs, 0), 'calls', coalesce(s.calls, 0), 'skips', coalesce(s.skips, 0), 'would_skip', coalesce(s.would_skip, 0),
    'waiting_now', public._r475_anything_due());
end $$;

-- ---- grants: nobody but the database owner (the timer and the owner by hand) - no API role ---------------------------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r475_anything_due()', 'public.comms_dispatch_kick()', 'public.comms_kick_adopt(text)',
      'public.comms_kick_release()', 'public.comms_kick_mode(text, integer)', 'public.comms_kick_report()'] loop
    execute format('revoke all on function %s from public', f);
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  execute 'revoke all on table public.comms_kick_state from public';
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on table public.comms_kick_state from %I', r); end if;
  end loop;
  insert into public.comms_kick_state (id) values (true) on conflict (id) do nothing;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (475, '0475_r297_dispatch_kick') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the gate and its four owner tools exist', to_regprocedure('public.comms_dispatch_kick()') is not null and to_regprocedure('public.comms_kick_adopt(text)') is not null
      and to_regprocedure('public.comms_kick_release()') is not null and to_regprocedure('public.comms_kick_mode(text, integer)') is not null
      and to_regprocedure('public.comms_kick_report()') is not null),
  ('02 no API role may run any of them', not has_function_privilege('service_role', 'public.comms_dispatch_kick()', 'execute')
      and not has_function_privilege('authenticated', 'public.comms_dispatch_kick()', 'execute') and not has_function_privilege('anon', 'public.comms_dispatch_kick()', 'execute')
      and not has_function_privilege('service_role', 'public.comms_kick_adopt(text)', 'execute') and not has_function_privilege('authenticated', 'public.comms_kick_adopt(text)', 'execute')
      and not has_function_privilege('authenticated', 'public.comms_kick_mode(text, integer)', 'execute') and not has_function_privilege('authenticated', 'public.comms_kick_report()', 'execute')),
  ('03 the gate state table is closed to the API roles (row security on)', (select c2.relrowsecurity from pg_class c2 where c2.oid = 'public.comms_kick_state'::regclass)
      and not has_table_privilege('authenticated', 'public.comms_kick_state', 'select') and not has_table_privilege('anon', 'public.comms_kick_state', 'select')
      and not has_table_privilege('service_role', 'public.comms_kick_state', 'select')),
  ('04 one state row exists (the mode is what the owner chose - off on a first run)', (select count(*) = 1 from public.comms_kick_state)),
  ('05 the queue check answers (a message waiting: yes or no)', public._r475_anything_due() is not null)
) c(item, ok);
commit;
