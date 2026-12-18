-- 0473_r296_dispatch_due.sql - R296 (owner, 14 Dec 2026: make the message sender efficient - phase A).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES nothing new: it only READS the queue tables that exist (a queue table that is missing is simply reported as due).
--
-- What existed before: comms-dispatch runs every minute and asks EVERY queue whether it has anything to send, each with its own claim call
-- (about 20 database calls per run, 1440 runs a day), although almost every answer is: nothing.
--
-- In plain words:
--   1  ONE new call comms_dispatch_due(p_sweep_minutes): the list of queues that have at least one message waiting. The sender
--      then opens only those queues. A quiet minute costs one call instead of about twenty.
--   2  Safety net: every p_sweep_minutes (10 by default, 1 = every run = exactly the old behaviour) the answer says sweep, and
--      the sender opens EVERY queue as before. So even if this list were ever wrong, a message waits 10 minutes at most.
--      The time of the last sweep is kept in ONE row of the new table comms_dispatch_state.
--   3  Waiting means: the own rule of each claim WITHOUT its timing rules (lease, retry wait, send window): not sent yet and still
--      pending. So the list can only ever name too MANY queues (the claim then answers nothing, as today), never too few.
--      If a queue cannot be read, it is named as due (fail open).
--   4  Who: the service role only (the sender). Studios, signed-in people and anon are refused.
-- ZERO DATA LOSS: one new one-row table (a timestamp), one new function. No queue row is read out, changed or deleted here.
-- No existing table, column, policy, function or cron job is changed. The claims, the marks and what is sent stay the same.
-- ROLLBACK (manual, only if ever needed): set the edge secret COMMS_FULL_SWEEP_MIN=1 (the sender opens every queue on every
-- run again), or revoke execute on function public.comms_dispatch_due(integer) from service_role (the sender falls back).

create table if not exists public.comms_dispatch_state (
  id                 boolean     primary key default true,
  last_full_sweep_at timestamptz,
  updated_at         timestamptz not null default now(),
  constraint comms_dispatch_state_one_row check (id)
);
comment on table public.comms_dispatch_state is
  'r296-0473: one row - when comms-dispatch last opened every queue (the full sweep). Written only by comms_dispatch_due (service role).';
alter table public.comms_dispatch_state enable row level security;

create or replace function public.comms_dispatch_due(p_sweep_minutes integer default 10)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r296-0473: which queues have something waiting (names only - never a row, an address or message text)
declare
  v_min   integer := greatest(1, least(coalesce(p_sweep_minutes, 10), 60));
  v_last  timestamptz;
  v_sweep boolean;
  v_lanes text[] := array[]::text[];
  v_hit   boolean;
  q       record;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not authorized' using errcode = '42501';
  end if;

  -- the safety net: a full sweep when the last one is v_min minutes old (20 s early, so a timer that fires a little late
  -- still sweeps on every v_min-th run). v_min = 1 -> every run
  insert into public.comms_dispatch_state (id) values (true) on conflict (id) do nothing;
  select s.last_full_sweep_at into v_last from public.comms_dispatch_state s where s.id for update;
  v_sweep := v_min <= 1 or v_last is null or v_last <= now() - make_interval(mins => v_min) + interval '20 seconds';
  if v_sweep then
    update public.comms_dispatch_state s set last_full_sweep_at = now(), updated_at = now() where s.id;
  end if;

  -- one cheap check per queue: is there a waiting row (each table has an index on its unsent rows)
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
      if to_regclass('public.' || q.tbl) is null then
        v_hit := true;   -- cannot tell -> the sender asks the claim itself, as before
      else
        execute format('select exists (select 1 from public.%I where %s)', q.tbl, q.cond) into v_hit;
      end if;
    exception when others then
      v_hit := true;     -- fail open: never hide a queue because its check failed
    end;
    if coalesce(v_hit, true) then v_lanes := v_lanes || q.lane; end if;
  end loop;

  return jsonb_build_object('marker', 'r296-0473', 'sweep', v_sweep, 'sweep_minutes', v_min,
                            'lanes', to_jsonb(v_lanes), 'at', now());
end $$;

-- ---- grants: the service role only (the sender) - nothing for anon / signed-in people ------------------------------------------
do $$
declare r text;
begin
  execute 'revoke all on function public.comms_dispatch_due(integer) from public';
  execute 'revoke all on table public.comms_dispatch_state from public';
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public.comms_dispatch_due(integer) from %I', r);
      execute format('revoke all on table public.comms_dispatch_state from %I', r);
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.comms_dispatch_due(integer) to service_role';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (473, '0473_r296_dispatch_due') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';
