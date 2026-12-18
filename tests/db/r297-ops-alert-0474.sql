-- r297-ops-alert-0474.sql -- R297 phase D: the HQ health alert (ops_alert_claim / ops_alert_mark + the owner tools).
-- Proves: grants (the two sender calls for the service role only; owner tools for no API role; the state table closed);
-- anon / signed-in / a direct caller refused; OFF by default; the red lines come from the real System health answer (key,
-- label, sentence - nothing else) and a failing health check is itself a red line; the alert clock (green = nothing and
-- the clock resets; red but off = nothing; red for less than the wait = nothing; then ONE alert with the HQ address and
-- the red lines; not again while it is being sent, not again inside the repeat window, again after it; a failed send is
-- freed for the next run); the owner switch validates its input; the report shows no secret; the timer command calls
-- ops-alert with the Vault secret or fails loudly; the timer job is added only when missing and set up; applied twice.
-- Local disposable PG only. Fake data only (pg_cron / Vault / pg_net are stand-ins made here). Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0474_r297_ops_alert.sql
\ir ../../supabase/migrations/0474_r297_ops_alert.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _red(v jsonb); grant all on _red to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.svc() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"service_role"}', false); execute 'set role service_role'; end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.as_user() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000297"}', false); execute 'set role authenticated'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
declare v text; begin execute p_sql into v; return coalesce(v, ''); exception when others then return 'ERR ' || sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.claim() returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.svc(); v := public.ops_alert_claim(); perform pg_temp.su(); return v; end $$;
create or replace function pg_temp.mark(p boolean) returns boolean language plpgsql as $$
declare v boolean; begin perform pg_temp.svc(); v := public.ops_alert_mark(p); perform pg_temp.su(); return v; end $$;
create or replace function pg_temp.st() returns public.ops_alert_state language sql as $$ select * from public.ops_alert_state where id $$;

-- ---- 01-03 grants, refusals, defaults ----------------------------------------------------------------------------------------------
do $$ declare f text; r text; bad text := ''; a text; b text; c text; d text; begin
  foreach f in array array['public._r474_red_checks()', 'public.ops_alert_set(boolean, text, integer, integer)', 'public.ops_alert_kick()', 'public.ops_alert_report()'] loop
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if has_function_privilege(r, f, 'execute') then bad := bad || r || ' may run ' || f || '; '; end if;
    end loop;
  end loop;
  perform pg_temp.res('01 the service role may run claim + mark only; anon / signed-in nothing; the owner tools no API role; the state table closed, row security on',
    bad = '' and has_function_privilege('service_role', 'public.ops_alert_claim()', 'execute') and has_function_privilege('service_role', 'public.ops_alert_mark(boolean)', 'execute')
    and not has_function_privilege('anon', 'public.ops_alert_claim()', 'execute') and not has_function_privilege('authenticated', 'public.ops_alert_claim()', 'execute')
    and not has_function_privilege('anon', 'public.ops_alert_mark(boolean)', 'execute') and not has_function_privilege('authenticated', 'public.ops_alert_mark(boolean)', 'execute')
    and (select c2.relrowsecurity from pg_class c2 where c2.oid = 'public.ops_alert_state'::regclass)
    and not has_table_privilege('anon', 'public.ops_alert_state', 'select') and not has_table_privilege('authenticated', 'public.ops_alert_state', 'select')
    and not has_table_privilege('service_role', 'public.ops_alert_state', 'select, insert, update, delete')
    and (select bool_and(p.prosecdef and array_to_string(p.proconfig, ',') like '%search_path=%') from pg_proc p
          where p.pronamespace = 'public'::regnamespace and p.proname in ('_r474_red_checks', 'ops_alert_claim', 'ops_alert_mark', 'ops_alert_set', 'ops_alert_kick', 'ops_alert_report')), bad);
  perform pg_temp.as_anon(); a := pg_temp.try('select public.ops_alert_claim()::text'); b := pg_temp.try('select public.ops_alert_mark(true)::text');
  perform pg_temp.as_user(); c := pg_temp.try('select public.ops_alert_claim()::text');
  perform pg_temp.su();      d := pg_temp.try('select public.ops_alert_claim()::text') || pg_temp.try('select public.ops_alert_mark(true)::text');
  perform pg_temp.res('02 anon, a signed-in person and a direct caller are refused (claim and mark)',
    a like 'ERR 42501%' and b like 'ERR 42501%' and c like 'ERR 42501%' and d like 'ERR 42501%ERR 42501%', a || b || c || d);
  perform pg_temp.res('03 OFF by default; the HQ alert address, 10 minutes red, 6 hours between alerts; nothing sent yet',
    not (pg_temp.st()).enabled and (pg_temp.st()).alert_email = 'notifications@helm.events' and (pg_temp.st()).min_red_minutes = 10
    and (pg_temp.st()).repeat_hours = 6 and (pg_temp.st()).sent_count = 0 and (pg_temp.st()).last_sent_at is null);
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 04 the red lines come from the real System health answer ----------------------------------------------------------------------
do $$ declare v jsonb; w jsonb; bad text := ''; e jsonb; begin
  perform pg_temp.su();
  v := public._r474_red_checks();   -- this database has no pg_cron: "Scheduled jobs" is red in the real health answer
  for e in select x from jsonb_array_elements(v) x loop
    if (select array_agg(k order by k) from jsonb_object_keys(e) k) <> array['key', 'label', 'text'] or coalesce(e ->> 'key', '') = '' or coalesce(e ->> 'label', '') = '' or coalesce(e ->> 'text', '') = ''
      then bad := bad || e::text; end if;
  end loop;
  perform pg_temp.res('04 red lines of the REAL health answer: only key + label + sentence; "Scheduled jobs" is red here (no pg_cron); green lines are left out',
    jsonb_typeof(v) = 'array' and bad = '' and exists (select 1 from jsonb_array_elements(v) x where x ->> 'key' = 'jobs')
    and jsonb_array_length(v) = (select count(*) from jsonb_array_elements(public._ops402_health() -> 'checks') c where c ->> 'level' = 'red'), v::text);
  create or replace function public._ops402_health() returns jsonb language plpgsql as $f$ begin raise exception 'broken' using errcode = '57014'; end $f$;
  w := public._r474_red_checks();
  perform pg_temp.res('04b a health check that itself fails - here by running into its time limit (57014, which a plain catch-all does not catch) - is one red line, never an error for the sender',
    jsonb_array_length(w) = 1 and w -> 0 ->> 'key' = 'health' and w -> 0 ->> 'text' like '%57014%', w::text);
exception when others then perform pg_temp.su(); insert into _rs values ('04', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- from here the red lines are set by this suite (the clock logic is what is tested)
create or replace function public._r474_red_checks() returns jsonb language sql as $$ select coalesce((select v from _red limit 1), '[]'::jsonb) $$;

-- ---- 05-10 the alert clock ----------------------------------------------------------------------------------------------------------
do $$ declare a jsonb; b jsonb; c jsonb; d jsonb; e jsonb; f jsonb;
  v_red jsonb := '[{"key":"dispatcher","label":"E-mail / WhatsApp sender (comms-dispatch)","text":"last run 14 Dec 10:02 UTC - not running every 5 minutes"},{"key":"queues","label":"Message queues","text":"1 queue(s) with messages waiting over an hour - the sender may be off"}]';
begin
  perform pg_temp.su(); delete from _red;
  a := pg_temp.claim();
  perform pg_temp.res('05 green: nothing to send, no red clock', (a ->> 'send')::boolean = false and a ->> 'reason' = 'green' and (pg_temp.st()).red_since is null
    and (pg_temp.st()).last_checked_at is not null and a ->> 'marker' = 'r297-0474', a::text);
  insert into _red values (v_red);
  b := pg_temp.claim();
  perform pg_temp.res('06 red but switched off: nothing is sent, the red clock starts, the red keys are noted',
    (b ->> 'send')::boolean = false and b ->> 'reason' = 'off' and (pg_temp.st()).red_since is not null and (pg_temp.st()).last_keys = array['dispatcher', 'queues']
    and not (b ? 'to') and not (b ? 'checks'), b::text);
  perform public.ops_alert_set(true);
  c := pg_temp.claim();
  update public.ops_alert_state set red_since = now() - interval '9 minutes 30 seconds'; d := pg_temp.claim();
  update public.ops_alert_state set red_since = now() - interval '9 minutes 45 seconds'; e := pg_temp.claim(); f := pg_temp.claim();
  perform pg_temp.res('07 on: red for less than 10 minutes = nothing; then ONE alert: the HQ address, since when, the red lines (key / label / sentence); the next run does not send it again',
    c ->> 'reason' = 'too_soon' and d ->> 'reason' = 'too_soon' and (e ->> 'send')::boolean and e ->> 'to' = 'notifications@helm.events'
    and (e ->> 'since') is not null and e -> 'checks' = v_red and (f ->> 'send')::boolean = false and f ->> 'reason' = 'in_progress', c::text || d::text || e::text || f::text);
exception when others then perform pg_temp.su(); insert into _rs values ('0y', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a boolean; b jsonb; c boolean; d jsonb; e jsonb; f jsonb; g jsonb; h boolean; n bigint; begin
  perform pg_temp.su();
  a := pg_temp.mark(false); b := pg_temp.claim();
  perform pg_temp.res('08 a send that failed is freed: the next run gets the alert again; nothing counted as sent',
    a and (b ->> 'send')::boolean and (pg_temp.st()).sent_count = 0 and (pg_temp.st()).last_sent_at is null, b::text);
  c := pg_temp.mark(true); d := pg_temp.claim();
  update public.ops_alert_state set last_sent_at = now() - interval '5 hours 59 minutes'; e := pg_temp.claim();
  update public.ops_alert_state set last_sent_at = now() - interval '6 hours 1 minute'; f := pg_temp.claim();
  perform pg_temp.res('09 sent: counted once; still red -> not again inside 6 hours, again after 6 hours',
    c and (pg_temp.st()).sent_count = 1 and d ->> 'reason' = 'sent_recently' and e ->> 'reason' = 'sent_recently' and (f ->> 'send')::boolean, d::text || e::text || f::text);
  perform pg_temp.mark(true); n := (pg_temp.st()).sent_count;
  h := pg_temp.mark(true);
  perform pg_temp.res('10 a mark without an alert handed out changes nothing', n = 2 and not h and (pg_temp.st()).sent_count = 2);
  delete from _red; g := pg_temp.claim();
  insert into _red values ('[{"key":"jobs","label":"Scheduled jobs","text":"1 job(s) missing, paused or not running on time"}]');
  perform pg_temp.res('11 back to green: the red clock is cleared; red again later starts a new clock (and the 6-hour wait still holds)',
    g ->> 'reason' = 'green' and (pg_temp.st()).red_since is null and pg_temp.claim() ->> 'reason' = 'too_soon' and (pg_temp.st()).red_since > now() - interval '5 seconds'
    and (pg_temp.st()).last_keys = array['jobs']);
exception when others then perform pg_temp.su(); insert into _rs values ('0z', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 12 the owner switch + the report --------------------------------------------------------------------------------------------------
do $$ declare a text; b text; c text; d text; v jsonb; w jsonb; begin
  perform pg_temp.su();
  a := pg_temp.try($q$select public.ops_alert_set(null)::text$q$);
  b := pg_temp.try($q$select public.ops_alert_set(true, 'not an address')::text$q$);
  c := pg_temp.try($q$select public.ops_alert_set(true, null, 4)::text$q$);
  d := pg_temp.try($q$select public.ops_alert_set(true, null, null, 73)::text$q$);
  v := public.ops_alert_set(false, '  Ops@Helm.Events ', 15, 12);
  w := public.ops_alert_report();
  perform pg_temp.res('12 the owner switch: true / false required; a bad address or wait is refused and nothing changes; the address is trimmed + lower-cased; the report shows the state and no secret',
    a like 'ERR 22023%' and b like 'ERR 23514%' and c like 'ERR 23514%' and d like 'ERR 23514%'
    and v = '{"enabled": false, "alert_email": "ops@helm.events", "min_red_minutes": 15, "repeat_hours": 12}'::jsonb
    and w ->> 'marker' = 'r297-0474' and (w ->> 'enabled')::boolean = false and w ->> 'alert_email' = 'ops@helm.events' and (w ->> 'sent_count')::int = 2
    and w -> 'timer_job' = 'null'::jsonb, a || b || c || d || v::text || w::text);
  perform pg_temp.res('12b switched off: red for a long time still sends nothing',
    (select (x ->> 'send')::boolean = false and x ->> 'reason' = 'off' from (select pg_temp.claim() x) q));
exception when others then perform pg_temp.su(); insert into _rs values ('12', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 13-14 the timer command and the timer job -------------------------------------------------------------------------------------------
do $$ begin perform pg_temp.su();
  perform pg_temp.res('13 without pg_net / Vault the timer command fails loudly (a failed run), it never does nothing silently', pg_temp.try('select public.ops_alert_kick()::text') like 'ERR 55000%');
exception when others then perform pg_temp.su(); insert into _rs values ('13', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
create schema if not exists cron;
create table cron.job (jobid bigserial primary key, jobname text, schedule text, command text, active boolean default true);
create table cron.job_run_details (runid bigserial, jobid bigint, status text, start_time timestamptz, end_time timestamptz, return_message text);
create or replace function cron.schedule(p_name text, p_schedule text, p_command text) returns bigint language sql as $$
  insert into cron.job(jobname, schedule, command) values (p_name, p_schedule, p_command) returning jobid $$;
create or replace function cron.alter_job(job_id bigint, schedule text default null, command text default null, database text default null,
  username text default null, active boolean default null) returns void language sql as $$
  update cron.job j set schedule = coalesce(alter_job.schedule, j.schedule), command = coalesce(alter_job.command, j.command),
         active = coalesce(alter_job.active, j.active) where j.jobid = alter_job.job_id $$;
create schema if not exists vault;
create table if not exists vault.secrets (id uuid primary key default gen_random_uuid(), secret text, name text, description text);
create or replace view vault.decrypted_secrets as select id, secret as decrypted_secret, name from vault.secrets;
create schema if not exists net;
create table net._fake_posts (id bigserial, url text, headers jsonb, body jsonb, timeout_ms int);
create table net._http_response (id bigint, status_code int, content_type text, headers jsonb, content text, timed_out boolean, error_msg text, created timestamptz default now());
create or replace function net.http_post(url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb, headers jsonb default '{}'::jsonb,
  timeout_milliseconds int default 5000) returns bigint language sql as $$
  insert into net._fake_posts(url, headers, body, timeout_ms) values (url, headers, body, timeout_milliseconds) returning id $$;

do $$ declare a text; b text; c text; p record; begin
  perform cron.schedule('some_other_job', '*/7 * * * *', 'select 1');
  a := pg_temp.try('select public.ops_alert_kick()::text');
  insert into vault.secrets(secret, name) values ('r297-alert-secret', 'helm_ops_alert_secret');
  b := pg_temp.try('select public.ops_alert_kick()::text');
  insert into vault.secrets(secret, name) values ('https://abcdefghijklmnopqrst.supabase.co/functions/v1/', 'helm_functions_base_url');
  c := pg_temp.try('select public.ops_alert_kick()::text');
  select * into p from net._fake_posts order by id desc limit 1;
  perform pg_temp.res('13b the timer command: no Vault secret -> fails; no functions address -> fails; both -> ONE call to ops-alert with the secret header and a 15 s wait',
    a like 'ERR 55000%helm_ops_alert_secret%' and b like 'ERR 55000%helm_functions_base_url%' and c ~ '^[0-9]+$' and (select count(*) from net._fake_posts) = 1
    and p.url = 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/ops-alert' and p.headers ->> 'x-helm-cron-secret' = 'r297-alert-secret' and p.timeout_ms = 15000, a || b || c);
  perform pg_temp.res('13c the report with the timer set up: secret + address present, still no secret value in it',
    (public.ops_alert_report() ->> 'vault_secret_set')::boolean and (public.ops_alert_report() ->> 'functions_address_set')::boolean
    and public.ops_alert_report()::text not like '%r297-alert-secret%');
  delete from vault.secrets where name = 'helm_ops_alert_secret';
exception when others then insert into _rs values ('1y', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
-- the file again with pg_cron there but no Vault secret: no job; then with the secret: the job; then again: still one job
set client_min_messages = error;
\ir ../../supabase/migrations/0474_r297_ops_alert.sql
do $$ begin insert into _rs values ('_n0', (select count(*) from cron.job where jobname = 'helm_ops_alert')::text);
  insert into vault.secrets(secret, name) values ('r297-alert-secret', 'helm_ops_alert_secret'); end $$;
\ir ../../supabase/migrations/0474_r297_ops_alert.sql
\ir ../../supabase/migrations/0474_r297_ops_alert.sql
set client_min_messages = warning;
do $$ declare j record; begin
  select * into j from cron.job where jobname = 'helm_ops_alert';
  perform pg_temp.res('14 the timer job: not created without the Vault secret; created once it is there (every 5 minutes, the timer command); a third run adds nothing; other jobs untouched',
    (select result from _rs where name = '_n0') = '0' and (select count(*) from cron.job where jobname = 'helm_ops_alert') = 1
    and j.schedule = '*/5 * * * *' and j.command = 'select public.ops_alert_kick()' and j.active
    and (select command = 'select 1' and schedule = '*/7 * * * *' from cron.job where jobname = 'some_other_job') and (select count(*) from cron.job) = 2
    and (public.ops_alert_report() -> 'timer_job' ->> 'schedule') = '*/5 * * * *');
  perform pg_temp.res('15 applied again: the owner settings are kept (address, waits, off), one table, marker 474',
    (pg_temp.st()).alert_email = 'ops@helm.events' and (pg_temp.st()).min_red_minutes = 15 and (pg_temp.st()).sent_count = 2 and not (pg_temp.st()).enabled
    and (select count(*) from public.ops_alert_state) = 1 and exists (select 1 from public.helm_schema_markers where num = 474));
exception when others then insert into _rs values ('1z', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

delete from _rs where name like '\_%';
select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R297-OPS-ALERT-0474: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R297-OPS-ALERT-0474: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
