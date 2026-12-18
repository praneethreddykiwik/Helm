-- APPLY-0474 - R297 phase D: the HQ health alert (a red System health that stays red is e-mailed to the HQ address). Paste the whole file. Safe to run twice.
-- Run on STAGING first, then on LIVE. Nothing is sent by running this: the alert is OFF until the owner switches it on.
-- The timer job is added only when the Vault secret helm_ops_alert_secret is there - run this file again after adding it.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0474_r297_ops_alert.sql - R297 (owner, 14 Dec 2026: sender efficiency - phase D, the alert).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0402 (_ops402_health, _ops402_base_url).
--
-- What existed before: HQ - Overview - System health shows when the message sender, a queue or a scheduled job is in trouble
-- (red), but nobody is told unless they open that page.
--
-- In plain words:
--   1  A red System health that stays red is e-mailed to the HQ alert address. OFF until the owner switches it on.
--   2  It does NOT go through the normal message sender (that sender may be the thing that is broken). A separate small
--      edge function ops-alert asks ops_alert_claim() every 5 minutes and sends the e-mail itself.
--   3  ops_alert_claim() (service role only) reads the same System health answer HQ shows. Red for at least 10 minutes and
--      no alert in the last 6 hours -> it answers with the red lines (labels and plain sentences only - never a name, an
--      address or message text) and the HQ address. ops_alert_mark() records that it went out (or frees it for a retry).
--   4  The timer job helm_ops_alert (every 5 minutes) is created only when it is missing AND the Vault holds
--      helm_ops_alert_secret + helm_functions_base_url. No existing job is changed.
--   5  Owner only, by hand: ops_alert_set(...) switches it on / off and sets the address and the two waits.
--      ops_alert_report() shows the state.
-- ZERO DATA LOSS: one new one-row table (settings + the alert clock), new functions, at most one new timer job.
-- No existing table, row, policy, function or job is changed or deleted. Nothing is sent while it is off.
-- ROLLBACK (manual, only if ever needed): select public.ops_alert_set(false)

do $$ begin
  if to_regprocedure('public._ops402_health()') is null then raise exception 'STOP 0474: 0402 (_ops402_health) is not applied'; end if;
  if to_regprocedure('public._ops402_base_url()') is null then raise exception 'STOP 0474: 0402 (_ops402_base_url) is not applied'; end if;
end $$;

create table if not exists public.ops_alert_state (
  id               boolean     primary key default true,
  enabled          boolean     not null default false,
  alert_email      text        not null default 'notifications@helm.events',
  min_red_minutes  integer     not null default 10,
  repeat_hours     integer     not null default 6,
  red_since        timestamptz,
  last_checked_at  timestamptz,
  last_keys        text[]      not null default array[]::text[],
  last_claim_at    timestamptz,
  last_sent_at     timestamptz,
  sent_count       bigint      not null default 0,
  updated_at       timestamptz not null default now(),
  constraint ops_alert_state_one_row check (id),
  constraint ops_alert_state_email_chk check (alert_email ~ '^[^[:space:]@<>",;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$'),
  constraint ops_alert_state_min_chk check (min_red_minutes between 5 and 240),
  constraint ops_alert_state_repeat_chk check (repeat_hours between 1 and 72)
);
comment on table public.ops_alert_state is
  'r297-0474: one row - the HQ health alert: on / off, the HQ address, the waits, since when health is red, when the last alert went out. Written only by the ops_alert_* functions.';
alter table public.ops_alert_state enable row level security;

-- the red lines of the System health answer: key + label + sentence (system text only). Health itself failing counts as red.
create or replace function public._r474_red_checks()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r297-0474
declare h jsonb; v jsonb;
begin
  begin
    h := public._ops402_health();
  exception when query_canceled or others then   -- a health check that runs into its own time limit (57014) is not caught by others alone
    return jsonb_build_array(jsonb_build_object('key', 'health', 'label', 'System health', 'text', 'the health check itself failed (' || sqlstate || ')'));
  end;
  select coalesce(jsonb_agg(jsonb_build_object('key', left(coalesce(c ->> 'key', ''), 40), 'label', left(coalesce(c ->> 'label', ''), 80),
                                               'text', left(coalesce(c ->> 'text', ''), 300)) order by c ->> 'key'), '[]'::jsonb)
    into v
    from jsonb_array_elements(coalesce(h -> 'checks', '[]'::jsonb)) c
   where c ->> 'level' = 'red';
  return v;
end $$;

create or replace function public.ops_alert_claim()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r297-0474: is there a health alert to send now (at most one per repeat window)
declare s public.ops_alert_state; v_red jsonb; v_keys text[];
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  insert into public.ops_alert_state (id) values (true) on conflict (id) do nothing;
  select * into s from public.ops_alert_state x where x.id for update;

  v_red := public._r474_red_checks();
  select coalesce(array_agg(c ->> 'key' order by c ->> 'key'), array[]::text[]) into v_keys from jsonb_array_elements(v_red) c;

  if jsonb_array_length(v_red) = 0 then
    update public.ops_alert_state x set red_since = null, last_checked_at = now(), last_keys = v_keys, last_claim_at = null, updated_at = now() where x.id;
    return jsonb_build_object('marker', 'r297-0474', 'send', false, 'reason', 'green');
  end if;

  update public.ops_alert_state x set red_since = coalesce(x.red_since, now()), last_checked_at = now(), last_keys = v_keys, updated_at = now()
   where x.id returning * into s;

  if not s.enabled then return jsonb_build_object('marker', 'r297-0474', 'send', false, 'reason', 'off'); end if;
  if s.red_since > now() - make_interval(mins => s.min_red_minutes) + interval '20 seconds' then
    return jsonb_build_object('marker', 'r297-0474', 'send', false, 'reason', 'too_soon'); end if;
  if s.last_sent_at is not null and s.last_sent_at > now() - make_interval(hours => s.repeat_hours) then
    return jsonb_build_object('marker', 'r297-0474', 'send', false, 'reason', 'sent_recently'); end if;
  if s.last_claim_at is not null and s.last_claim_at > now() - interval '10 minutes' then
    return jsonb_build_object('marker', 'r297-0474', 'send', false, 'reason', 'in_progress'); end if;

  update public.ops_alert_state x set last_claim_at = now(), updated_at = now() where x.id;
  return jsonb_build_object('marker', 'r297-0474', 'send', true, 'to', s.alert_email, 'since', s.red_since, 'checks', v_red);
end $$;

create or replace function public.ops_alert_mark(p_sent boolean)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r297-0474: the alert went out (starts the repeat wait) or did not (free for the next run)
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if coalesce(p_sent, false) then
    update public.ops_alert_state x set last_sent_at = now(), sent_count = x.sent_count + 1, last_claim_at = null, updated_at = now()
     where x.id and x.last_claim_at is not null;
  else
    update public.ops_alert_state x set last_claim_at = null, updated_at = now() where x.id;
  end if;
  return found;
end $$;

-- OWNER ONLY, by hand: on / off, the address, the two waits (null = keep)
create or replace function public.ops_alert_set(p_enabled boolean, p_email text default null, p_min_red_minutes integer default null, p_repeat_hours integer default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r297-0474
declare s public.ops_alert_state;
begin
  if p_enabled is null then raise exception 'ops_alert_set: say true or false' using errcode = '22023'; end if;
  insert into public.ops_alert_state (id) values (true) on conflict (id) do nothing;
  update public.ops_alert_state x
     set enabled = p_enabled,
         alert_email = coalesce(nullif(btrim(lower(p_email)), ''), x.alert_email),
         min_red_minutes = coalesce(p_min_red_minutes, x.min_red_minutes),
         repeat_hours = coalesce(p_repeat_hours, x.repeat_hours),
         updated_at = now()
   where x.id returning * into s;
  return jsonb_build_object('enabled', s.enabled, 'alert_email', s.alert_email, 'min_red_minutes', s.min_red_minutes, 'repeat_hours', s.repeat_hours);
end $$;

-- the timer command: one call to the ops-alert edge function with its Vault secret, or a FAILED run when not set up
create or replace function public.ops_alert_kick()
returns bigint language plpgsql volatile security definer set search_path = '' as $$
-- r297-0474
declare v_secret text; v_base text; v_id bigint;
begin
  if to_regnamespace('net') is null or to_regclass('vault.decrypted_secrets') is null then
    raise exception 'ops_alert_kick: pg_net / Vault not available' using errcode = '55000'; end if;
  execute 'select decrypted_secret from vault.decrypted_secrets where name = $1 limit 1' into v_secret using 'helm_ops_alert_secret';
  if coalesce(v_secret, '') = '' then raise exception 'ops_alert_kick: Vault secret helm_ops_alert_secret is missing' using errcode = '55000'; end if;
  v_base := public._ops402_base_url();
  if v_base is null then raise exception 'ops_alert_kick: Vault secret helm_functions_base_url is missing or not a functions address' using errcode = '55000'; end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := $4)' into v_id
    using v_base || '/ops-alert', '{}'::jsonb, jsonb_build_object('Content-Type', 'application/json', 'x-helm-cron-secret', v_secret), 15000;
  return v_id;
end $$;

-- OWNER ONLY, by hand: the state in one answer (never a secret)
create or replace function public.ops_alert_report()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r297-0474
declare s public.ops_alert_state; v_job jsonb := null; v_secret boolean := null; r record;
begin
  select * into s from public.ops_alert_state x where x.id;
  if to_regclass('cron.job') is not null then
    execute 'select schedule, active from cron.job where jobname = $1 order by jobid limit 1' into r using 'helm_ops_alert';
    if r.schedule is not null then v_job := jsonb_build_object('schedule', r.schedule, 'active', r.active); end if;
  end if;
  if to_regclass('vault.decrypted_secrets') is not null then
    execute 'select exists (select 1 from vault.decrypted_secrets where name = $1 and coalesce(decrypted_secret, '''') <> '''')' into v_secret using 'helm_ops_alert_secret';
  end if;
  return jsonb_build_object('marker', 'r297-0474', 'enabled', coalesce(s.enabled, false), 'alert_email', s.alert_email,
    'min_red_minutes', s.min_red_minutes, 'repeat_hours', s.repeat_hours, 'red_since', s.red_since, 'red_now', s.last_keys,
    'last_checked_at', s.last_checked_at, 'last_sent_at', s.last_sent_at, 'sent_count', coalesce(s.sent_count, 0),
    'timer_job', v_job, 'vault_secret_set', v_secret, 'functions_address_set', public._ops402_base_url() is not null);
end $$;

-- ---- grants: the two sender calls for the service role - everything else the database owner only -------------------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r474_red_checks()', 'public.ops_alert_claim()', 'public.ops_alert_mark(boolean)',
      'public.ops_alert_set(boolean, text, integer, integer)', 'public.ops_alert_kick()', 'public.ops_alert_report()'] loop
    execute format('revoke all on function %s from public', f);
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  execute 'revoke all on table public.ops_alert_state from public';
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on table public.ops_alert_state from %I', r); end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.ops_alert_claim() to service_role';
    execute 'grant execute on function public.ops_alert_mark(boolean) to service_role';
  end if;
  insert into public.ops_alert_state (id) values (true) on conflict (id) do nothing;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (474, '0474_r297_ops_alert') on conflict (num) do nothing;
  end if;
end $$;

-- ---- the timer job: only ADDED when missing and both Vault secrets are there - never altered, never unscheduled ----------------
do $$
declare v_has boolean := false; v_secret boolean := false;
begin
  if to_regclass('cron.job') is null or to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice '0474: pg_cron is not enabled here - no timer job created'; return;
  end if;
  execute 'select exists (select 1 from cron.job where jobname = $1)' into v_has using 'helm_ops_alert';
  if v_has then return; end if;
  if to_regnamespace('net') is null or to_regclass('vault.decrypted_secrets') is null then
    raise notice '0474: pg_net / Vault not available - no timer job created'; return;
  end if;
  execute 'select exists (select 1 from vault.decrypted_secrets where name = $1 and coalesce(decrypted_secret, '''') <> '''')' into v_secret using 'helm_ops_alert_secret';
  if not v_secret then
    raise notice '0474: timer job not created - add the Vault secret helm_ops_alert_secret (same value as the edge secret HELM_OPS_ALERT_SECRET), then run this file again'; return;
  end if;
  if public._ops402_base_url() is null then
    raise notice '0474: timer job not created - add the Vault secret helm_functions_base_url, then run this file again'; return;
  end if;
  execute 'select cron.schedule($1, $2, $3)' using 'helm_ops_alert', '*/5 * * * *', 'select public.ops_alert_kick()';
  raise notice '0474: timer job helm_ops_alert created (every 5 minutes)';
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the two alert calls exist', to_regprocedure('public.ops_alert_claim()') is not null and to_regprocedure('public.ops_alert_mark(boolean)') is not null
      and position('r297-0474' in pg_get_functiondef('public.ops_alert_claim()'::regprocedure)) > 0),
  ('02 only the service role may call them', has_function_privilege('service_role', 'public.ops_alert_claim()', 'execute')
      and has_function_privilege('service_role', 'public.ops_alert_mark(boolean)', 'execute')
      and not has_function_privilege('authenticated', 'public.ops_alert_claim()', 'execute') and not has_function_privilege('anon', 'public.ops_alert_claim()', 'execute')
      and not has_function_privilege('authenticated', 'public.ops_alert_mark(boolean)', 'execute') and not has_function_privilege('anon', 'public.ops_alert_mark(boolean)', 'execute')),
  ('03 the owner tools are closed to every API role', not has_function_privilege('service_role', 'public.ops_alert_set(boolean, text, integer, integer)', 'execute')
      and not has_function_privilege('authenticated', 'public.ops_alert_set(boolean, text, integer, integer)', 'execute')
      and not has_function_privilege('authenticated', 'public.ops_alert_report()', 'execute') and not has_function_privilege('anon', 'public.ops_alert_kick()', 'execute')),
  ('04 the settings table is closed to the API roles (row security on)', (select c2.relrowsecurity from pg_class c2 where c2.oid = 'public.ops_alert_state'::regclass)
      and not has_table_privilege('authenticated', 'public.ops_alert_state', 'select') and not has_table_privilege('anon', 'public.ops_alert_state', 'select')),
  ('05 one settings row exists (the alert stays as the owner left it - off on a first run)', (select count(*) = 1 from public.ops_alert_state))
) c(item, ok);
commit;
