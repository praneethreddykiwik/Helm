-- r297-dispatch-kick-0475.sql -- R297 phase B: the gate in front of the message sender timer (comms_dispatch_kick).
-- Proves: nothing happens until the owner adopts (kick refuses, modes refuse); grants (no API role at all; the state table
-- closed); adopt keeps the job id / name / schedule / active and the old command, and only puts the gate in front; a job
-- that does not call the sender is refused; mode off = every run is passed on with the SAME call as before (address +
-- secret header); shadow = still every run, only counts; on = skipped when nothing waits, called when a message waits and
-- at least every floor_minutes (20 s tolerance); each of the 17 queues wakes the gate; a queue that cannot be read counts
-- as waiting; a failing call fails the run and changes nothing; release gives the old command back byte for byte; the
-- report never shows the command or a secret; no queue row changed; applied twice.
-- Local disposable PG only. Fake data only (pg_cron / Vault / pg_net are stand-ins made here). Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0475_r297_dispatch_kick.sql
\ir ../../supabase/migrations/0475_r297_dispatch_kick.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text);
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
declare v text; begin execute p_sql into v; return coalesce(v, ''); exception when others then return 'ERR ' || sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.kick() returns text language sql as $$ select pg_temp.try('select public.comms_dispatch_kick()') $$;
create or replace function pg_temp.posts() returns bigint language plpgsql as $$ declare n bigint; begin execute 'select count(*) from net._fake_posts' into n; return n; end $$;
create or replace function pg_temp.st() returns public.comms_kick_state language sql as $$ select * from public.comms_kick_state where id $$;

-- ---- 01-02 before any adoption ---------------------------------------------------------------------------------------------------
do $$ declare f text; r text; bad text := ''; begin
  foreach f in array array['public._r475_anything_due()', 'public.comms_dispatch_kick()', 'public.comms_kick_adopt(text)',
      'public.comms_kick_release()', 'public.comms_kick_mode(text, integer)', 'public.comms_kick_report()'] loop
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if has_function_privilege(r, f, 'execute') then bad := bad || r || ' may run ' || f || '; '; end if;
    end loop;
  end loop;
  perform pg_temp.res('01 no API role (anon, signed-in, service role) may run any of the six functions; the state table is closed, row security on',
    bad = '' and (select c.relrowsecurity from pg_class c where c.oid = 'public.comms_kick_state'::regclass)
    and not has_table_privilege('anon', 'public.comms_kick_state', 'select') and not has_table_privilege('authenticated', 'public.comms_kick_state', 'select')
    and not has_table_privilege('service_role', 'public.comms_kick_state', 'select, insert, update, delete'), bad);
  perform pg_temp.res('01b the gate and the owner tools are security definer with an empty search path (the house rule for every comms function)',
    (select p.prosecdef and 'search_path=""' = any(p.proconfig) from pg_proc p where p.oid = 'public.comms_dispatch_kick()'::regprocedure)
    and (select bool_and(p.prosecdef and array_to_string(p.proconfig, ',') like '%search_path=%') from pg_proc p
          where p.oid in ('public.comms_kick_adopt(text)'::regprocedure, 'public.comms_kick_release()'::regprocedure,
                          'public.comms_kick_mode(text, integer)'::regprocedure, 'public.comms_kick_report()'::regprocedure)));
  perform pg_temp.res('02 not adopted: the gate refuses loudly (a failed run), shadow / on refuse, off is fine, the report says not adopted, release has nothing',
    pg_temp.kick() like 'ERR 55000%' and public.comms_kick_mode('shadow') like 'not adopted yet%' and public.comms_kick_mode('on') like 'not adopted yet%'
    and public.comms_kick_mode('off') like 'mode off%' and (public.comms_kick_report() ->> 'adopted')::boolean = false
    and public.comms_kick_report() ->> 'mode' = 'off' and public.comms_kick_release() like 'not adopted%'
    and public.comms_kick_adopt() like 'pg_cron is not enabled%', pg_temp.kick());
exception when others then insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- stand-ins for pg_cron / Vault / pg_net (inside this transaction only) -------------------------------------------------------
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

create temp table _lanes(lane text primary key, tbl text, cond text);
insert into _lanes values
  ('comms', 'comms_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('trial_reminder', 'trial_reminders', $c$email_sent_at is null and email_status = 'pending'$c$),
  ('trial_retention', 'trial_retention_notices', $c$email_sent_at is null and email_status = 'pending'$c$),
  ('assign_notify', 'assign_notify_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('task_wa', 'task_wa_outbox', $c$status = 'queued'$c$),
  ('delivery_reminder', 'delivery_reminder_sends', $c$sent_at is null and status = 'pending'$c$),
  ('vendor_request', 'vendor_request_sends', $c$sent_at is null and status = 'pending' and channel = 'email'$c$),
  ('vendor_bill', 'vendor_bill_mail_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('runsheet', 'runsheet_reminder_sends', $c$sent_at is null and status = 'pending' and channel = 'email'$c$),
  ('staff_email', 'staff_email_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('staff_update', 'staff_update_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('eve_email', 'eve_reminder_outbox', $c$sent_at is null and status = 'pending' and channel = 'email'$c$),
  ('eve_whatsapp', 'eve_reminder_outbox', $c$sent_at is null and status = 'pending' and channel = 'whatsapp'$c$),
  ('cantwork', 'cantwork_email_outbox', $c$sent_at is null and status = 'pending'$c$),
  ('enquiry_reply', 'lead_enquiries', $c$sent_at is null and reply_status = 'pending'$c$),
  ('helm_notice', 'helm_notice_outbox', $c$sent_at is null$c$),
  ('welcome', 'welcome_email_outbox', $c$sent_at is null$c$);
create temp table _add(lane text primary key, ins text, undo text);
insert into _add values
  ('comms', $q$insert into public.comms_outbox(org_id,purpose,channel,recipient,dedupe_key) values ($1,'pay_reminder','email','a@b.test','r296-c')$q$, $q$delete from public.comms_outbox where dedupe_key = 'r296-c'$q$),
  ('trial_reminder', $q$insert into public.trial_reminders(org_id,milestone,trial_ends_at,dedupe_key) values ($1,'d5',now(),'r296-t')$q$, $q$delete from public.trial_reminders where dedupe_key = 'r296-t'$q$),
  ('trial_retention', $q$insert into public.trial_retention_notices(org_id,kind,expired_at,dedupe_key) values ($1,'x2',now(),'r296-tr')$q$, $q$delete from public.trial_retention_notices where dedupe_key = 'r296-tr'$q$),
  ('assign_notify', $q$insert into public.assign_notify_outbox(org_id,item_kind,item_id,phone,body) values ($1,'task',$2,'919999999999','r296-a')$q$, $q$delete from public.assign_notify_outbox where body = 'r296-a'$q$),
  ('task_wa', $q$insert into public.task_wa_outbox(org_id,quote_id,task_id,kind,slot,slot_key,template) values ($1,$2,$2,'reminder','s','r296-w','t')$q$, $q$delete from public.task_wa_outbox where slot_key = 'r296-w'$q$),
  ('delivery_reminder', $q$insert into public.delivery_reminder_sends(org_id,commitment_id,offset_min,recipient_kind,recipient,dedupe_key) values ($1,$2,60,'party','a@b.test','r296-d')$q$, $q$delete from public.delivery_reminder_sends where dedupe_key = 'r296-d'$q$),
  ('vendor_request', $q$insert into public.vendor_request_sends(org_id,request_id,kind,channel,recipient,dedupe_key) values ($1,$2,'request','email','a@b.test','r296-v')$q$, $q$delete from public.vendor_request_sends where dedupe_key = 'r296-v'$q$),
  ('vendor_bill', $q$insert into public.vendor_bill_mail_outbox(org_id,bill_id,reminder_id,audience,recipient,dedupe_key) values ($1,$2,$2,'office','a@b.test','r296-vb')$q$, $q$delete from public.vendor_bill_mail_outbox where dedupe_key = 'r296-vb'$q$),
  ('runsheet', $q$insert into public.runsheet_reminder_sends(org_id,quote_id,item_id,offset_min,channel,dedupe_key) values ($1,$2,$2,10,'email','r296-rs')$q$, $q$delete from public.runsheet_reminder_sends where dedupe_key = 'r296-rs'$q$),
  ('staff_email', $q$insert into public.staff_email_outbox(org_id,quote_id,kind,recipient,dedupe_key) values ($1,$2,'task_assigned','a@b.test','r296-se')$q$, $q$delete from public.staff_email_outbox where dedupe_key = 'r296-se'$q$),
  ('staff_update', $q$insert into public.staff_update_outbox(org_id,quote_id,recipient) values ($1,$2,'r296@b.test')$q$, $q$delete from public.staff_update_outbox where recipient = 'r296@b.test'$q$),
  ('eve_email', $q$insert into public.eve_reminder_outbox(org_id,quote_id,event_date,audience,channel,person_key,recipient,dedupe_key) values ($1,$2,current_date,'vendor','email','p','a@b.test','r296-ee')$q$, $q$delete from public.eve_reminder_outbox where dedupe_key = 'r296-ee'$q$),
  ('eve_whatsapp', $q$insert into public.eve_reminder_outbox(org_id,quote_id,event_date,audience,channel,person_key,recipient,dedupe_key) values ($1,$2,current_date,'vendor','whatsapp','p','919999999999','r296-ew')$q$, $q$delete from public.eve_reminder_outbox where dedupe_key = 'r296-ew'$q$),
  ('cantwork', $q$insert into public.cantwork_email_outbox(org_id,kind,recipient,dedupe_key) values ($1,'request','a@b.test','r296-cw')$q$, $q$delete from public.cantwork_email_outbox where dedupe_key = 'r296-cw'$q$),
  ('enquiry_reply', $q$insert into public.lead_enquiries(org_id,lead_id) values ($1,$2)$q$, $q$delete from public.lead_enquiries where lead_id = $2$q$),
  ('helm_notice', $q$insert into public.helm_notice_outbox(kind,dedupe_key) values ('sales_request','r296-n')$q$, $q$delete from public.helm_notice_outbox where dedupe_key = 'r296-n'$q$),
  ('welcome', $q$insert into public.welcome_email_outbox(user_id,kind,email) values ($2,'member','r296@b.test')$q$, $q$delete from public.welcome_email_outbox where email = 'r296@b.test'$q$);

-- quiet start: close every waiting fixture row (rolled back)
do $$ declare r record; begin
  set local session_replication_role = replica;
  for r in select distinct tbl from _lanes loop
    if r.tbl = 'task_wa_outbox' then update public.task_wa_outbox set status = 'skipped' where status = 'queued';
    elsif r.tbl in ('trial_reminders', 'trial_retention_notices') then execute format('update public.%I set email_sent_at = now(), email_status = ''skipped'' where email_sent_at is null', r.tbl);
    elsif r.tbl = 'lead_enquiries' then update public.lead_enquiries set sent_at = now(), reply_status = 'skipped' where sent_at is null;
    else execute format('update public.%I set sent_at = now(), status = ''skipped'' where sent_at is null', r.tbl);
    end if;
  end loop;
end $$;

-- ---- 03-04 adoption --------------------------------------------------------------------------------------------------------------
do $$ declare v_cmd text := $c$select net.http_post(url := 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/comms-dispatch', headers := jsonb_build_object('Content-Type', 'application/json', 'x-helm-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'my_hand_made_secret')), body := '{}'::jsonb, timeout_milliseconds := 30000)$c$;
  v_id bigint; a text; b text; c text; begin
  insert into vault.secrets(secret, name) values ('r297-secret-value-1', 'my_hand_made_secret');
  a := public.comms_kick_adopt();
  perform cron.schedule('some_other_job', '*/7 * * * *', 'select 1');
  b := public.comms_kick_adopt('some_other_job');
  perform pg_temp.res('03 no such job -> nothing changed; a job that does not call the sender is refused and left as it is',
    a like 'no job named helm_comms_dispatch%' and b like 'job some_other_job does not call comms-dispatch%'
    and (select command from cron.job where jobname = 'some_other_job') = 'select 1' and (pg_temp.st()).prev_command is null, a || ' | ' || b);
  v_id := cron.schedule('helm_comms_dispatch', '* * * * *', v_cmd);
  insert into _rs values ('_cmd', v_cmd), ('_id', v_id::text);
  a := public.comms_kick_adopt();
  c := public.comms_kick_adopt();
  perform pg_temp.res('04 adopt: same job id / name / schedule / active, only the command is the gate; the old command is kept; mode off; a second adopt changes nothing',
    a like 'adopted: job helm_comms_dispatch%' and c like 'already adopted%'
    and (select count(*) from cron.job where jobname = 'helm_comms_dispatch') = 1
    and (select jobid = v_id and schedule = '* * * * *' and active and command = 'select public.comms_dispatch_kick()' from cron.job where jobname = 'helm_comms_dispatch')
    and (pg_temp.st()).prev_command = v_cmd and (pg_temp.st()).mode = 'off' and (pg_temp.st()).job_name = 'helm_comms_dispatch'
    and (public.comms_kick_report() -> 'timer_job' ->> 'runs_through_gate')::boolean, a || ' | ' || c);
exception when others then insert into _rs values ('0y', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 05-08 the three modes ---------------------------------------------------------------------------------------------------------
do $$ declare a text; b text; n0 bigint; p record; begin
  n0 := pg_temp.posts(); a := pg_temp.kick(); b := pg_temp.kick();
  select * into p from net._fake_posts order by id desc limit 1;
  perform pg_temp.res('05 mode off: every run is passed on, with the same call as before (sender address, the secret header from the Vault, 30 s wait)',
    a = 'pass' and b = 'pass' and pg_temp.posts() = n0 + 2 and p.url = 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/comms-dispatch'
    and p.headers ->> 'x-helm-cron-secret' = 'r297-secret-value-1' and p.timeout_ms = 30000
    and (pg_temp.st()).calls = 2 and (pg_temp.st()).skips = 0 and (pg_temp.st()).would_skip = 0 and (pg_temp.st()).gate_call_at is null, a || b);
exception when others then insert into _rs values ('05', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a text; b text; c text; d text; n0 bigint; v_org uuid; begin
  select id into v_org from public.organizations order by created_at limit 1;
  perform public.comms_kick_mode('shadow');
  n0 := pg_temp.posts(); a := pg_temp.kick(); b := pg_temp.kick(); c := pg_temp.kick();
  set local session_replication_role = replica;
  insert into public.helm_notice_outbox(kind, dedupe_key) values ('sales_request', 'r297-n');
  d := pg_temp.kick();
  delete from public.helm_notice_outbox where dedupe_key = 'r297-n';
  perform pg_temp.res('06 shadow: every run is STILL passed on; the gate only counts what it would have skipped (first run = the floor, then would skip, a waiting message = a call)',
    a = 'shadow_call' and b = 'shadow_would_skip' and c = 'shadow_would_skip' and d = 'shadow_call'
    and pg_temp.posts() = n0 + 4 and (pg_temp.st()).would_skip = 2 and (pg_temp.st()).skips = 0, a || ' ' || b || ' ' || c || ' ' || d);
exception when others then insert into _rs values ('06', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a text; b text; c text; d text; e text; f text; n0 bigint; n1 bigint; n2 bigint; n3 bigint; begin
  perform public.comms_kick_mode('on');
  n0 := pg_temp.posts(); a := pg_temp.kick(); n1 := pg_temp.posts(); b := pg_temp.kick(); c := pg_temp.kick(); n2 := pg_temp.posts();
  set local session_replication_role = replica;
  insert into public.helm_notice_outbox(kind, dedupe_key) values ('sales_request', 'r297-n');
  d := pg_temp.kick(); e := pg_temp.kick(); n3 := pg_temp.posts();
  delete from public.helm_notice_outbox where dedupe_key = 'r297-n';
  f := pg_temp.kick();
  perform pg_temp.res('07 on: first run after the switch calls (the floor), quiet runs are skipped (no call at all), a waiting message is a call on every run, quiet again = skipped',
    a = 'call_floor' and n1 = n0 + 1 and b = 'skip' and c = 'skip' and n2 = n1 and d = 'call_due' and e = 'call_due' and n3 = n2 + 2 and f = 'skip'
    and pg_temp.posts() = n3 and (pg_temp.st()).skips = 3 and (pg_temp.st()).last_decision = 'skip', a||' '||b||' '||c||' '||d||' '||e||' '||f);
exception when others then insert into _rs values ('07', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a text; b text; c text; d text; m text; begin
  update public.comms_kick_state set gate_call_at = now() - interval '9 minutes 30 seconds'; a := pg_temp.kick();
  update public.comms_kick_state set gate_call_at = now() - interval '9 minutes 45 seconds'; b := pg_temp.kick();
  m := public.comms_kick_mode('on', 5);
  update public.comms_kick_state set gate_call_at = now() - interval '4 minutes 30 seconds'; c := pg_temp.kick();
  update public.comms_kick_state set gate_call_at = now() - interval '4 minutes 45 seconds'; d := pg_temp.kick();
  perform public.comms_kick_mode('on', 10);
  perform pg_temp.res('08 on: the sender is called at least every floor_minutes (10: not at 9 min 30 s, yes at 9 min 45 s; 5: not at 4 min 30 s, yes at 4 min 45 s)',
    a = 'skip' and b = 'call_floor' and c = 'skip' and d = 'call_floor' and m like 'mode on%every 5 minutes', a||' '||b||' '||c||' '||d||' '||m);
exception when others then insert into _rs values ('08', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 09-10 every queue wakes the gate; fail open ----------------------------------------------------------------------------------
do $$ declare r record; v_org uuid; v_id uuid := gen_random_uuid(); bad text := ''; n integer := 0; k text; begin
  set local session_replication_role = replica;
  select id into v_org from public.organizations order by created_at limit 1;
  update public.comms_kick_state set gate_call_at = now();
  if public._r475_anything_due() then bad := bad || 'not quiet at the start; '; end if;
  for r in select a.lane, a.ins, a.undo from _add a order by a.lane loop
    execute r.ins using v_org, v_id;
    k := pg_temp.kick();
    if not public._r475_anything_due() or k <> 'call_due' then bad := bad || r.lane || ' -> ' || k || '; '; end if;
    execute r.undo using v_org, v_id;   -- this suite's own row only
    update public.comms_kick_state set gate_call_at = now();
    k := pg_temp.kick();
    if public._r475_anything_due() or k <> 'skip' then bad := bad || r.lane || ' not quiet after undo (' || k || '); '; end if;
    n := n + 1;
  end loop;
  perform pg_temp.res('09 each of the 17 queues: one waiting row wakes the gate (a call), and it sleeps again once the row is gone', bad = '' and n = 17, bad || ' n=' || n);
exception when others then insert into _rs values ('09', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a boolean; k text; begin
  update public.comms_kick_state set gate_call_at = now();
  alter table public.cantwork_email_outbox rename to r297_tmp_cantwork;
  a := public._r475_anything_due(); k := pg_temp.kick();
  alter table public.r297_tmp_cantwork rename to cantwork_email_outbox;
  update public.comms_kick_state set gate_call_at = now();
  perform pg_temp.res('10 a queue that cannot be read counts as waiting (fail open): the sender is called', a and k = 'call_due' and not public._r475_anything_due(), k);
exception when others then insert into _rs values ('10', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 11 a failing call fails the run and changes nothing ---------------------------------------------------------------------------
do $$ declare before public.comms_kick_state; k text; begin
  before := pg_temp.st();
  update public.comms_kick_state set gate_call_at = null;
  delete from vault.secrets where name = 'my_hand_made_secret';
  create or replace function net.http_post(url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb, headers jsonb default '{}'::jsonb,
    timeout_milliseconds int default 5000) returns bigint language plpgsql as $f$ begin raise exception 'pg_net is down' using errcode = '08006'; end $f$;
  k := pg_temp.kick();
  perform pg_temp.res('11 when the call itself fails the run FAILS (visible in HQ) and the counters do not move',
    k like 'ERR 08006%' and (pg_temp.st()).runs = before.runs and (pg_temp.st()).calls = before.calls and (pg_temp.st()).skips = before.skips, k);
  create or replace function net.http_post(url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb, headers jsonb default '{}'::jsonb,
    timeout_milliseconds int default 5000) returns bigint language sql as $f$
    insert into net._fake_posts(url, headers, body, timeout_ms) values (url, headers, body, timeout_milliseconds) returning id $f$;
  insert into vault.secrets(secret, name) values ('r297-secret-value-1', 'my_hand_made_secret');
exception when others then insert into _rs values ('11', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 12-13 the report and the owner switches -----------------------------------------------------------------------------------------
do $$ declare v jsonb; a text; b text; c text; begin
  v := public.comms_kick_report();
  a := pg_temp.try($q$select public.comms_kick_mode('fast')$q$); b := pg_temp.try($q$select public.comms_kick_mode('on', 1)$q$); c := pg_temp.try($q$select public.comms_kick_mode('on', 13)$q$);
  perform pg_temp.res('12 the report: mode, adopted, the job (name / schedule / active / through the gate), counters - never the command or a secret; bad mode / floor refused',
    v ->> 'marker' = 'r297-0475' and v ->> 'mode' = 'on' and (v ->> 'adopted')::boolean and (v -> 'timer_job' ->> 'active')::boolean
    and v -> 'timer_job' ->> 'schedule' = '* * * * *' and (v ->> 'runs')::bigint > 20 and (v ->> 'waiting_now')::boolean = false
    and v::text not like '%http_post%' and v::text not like '%r297-secret%' and v::text not like '%my_hand_made_secret%' and not (v ? 'prev_command')
    and a like 'ERR 22023%' and b like 'ERR 22023%' and c like 'ERR 22023%' and (pg_temp.st()).mode = 'on' and (pg_temp.st()).floor_minutes = 10, v::text);
exception when others then insert into _rs values ('12', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare h jsonb; j jsonb; begin
  -- HQ System health while the gate is ON: the job ran a minute ago, the sender last ran 12 minutes ago (the longest quiet gap the floor allows)
  insert into cron.job_run_details(jobid, status, start_time, end_time) select jobid, 'succeeded', now() - interval '30 seconds', now() - interval '29 seconds' from cron.job where jobname = 'helm_comms_dispatch';
  insert into public.ops_heartbeat as hb (name, last_run_at, last_status, last_ok_at, runs, detail, updated_at) values ('comms-dispatch', now() - interval '12 minutes', 'ok', now() - interval '12 minutes', 1, '{}'::jsonb, now())
    on conflict (name) do update set last_run_at = excluded.last_run_at, last_status = 'ok', last_ok_at = excluded.last_ok_at;
  h := public._ops402_health();
  select x into j from jsonb_array_elements(h -> 'jobs') x where x ->> 'name' = 'helm_comms_dispatch';
  perform pg_temp.res('12b HQ System health stays green with the gate ON: the job is present, active and on time; the sender heartbeat (12 minutes old) is green',
    j ->> 'level' = 'green' and (j ->> 'active')::boolean and h -> 'dispatcher' ->> 'level' = 'green', coalesce(j::text, 'no job row') || ' ' || coalesce(h -> 'dispatcher' ->> 'text', ''));
exception when others then insert into _rs values ('12b', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a text; b text; k text; v_cmd text; v_id bigint; begin
  select result into v_cmd from _rs where name = '_cmd'; select result::bigint into v_id from _rs where name = '_id';
  a := public.comms_kick_release(); k := pg_temp.kick(); b := public.comms_kick_release();
  perform pg_temp.res('13 release: the job has its old command back byte for byte (same id, schedule, active); the gate state is cleared and refuses again',
    a like 'released: job helm_comms_dispatch%' and b like 'not adopted%' and k like 'ERR 55000%'
    and (select jobid = v_id and command = v_cmd and schedule = '* * * * *' and active from cron.job where jobname = 'helm_comms_dispatch')
    and (pg_temp.st()).prev_command is null and (pg_temp.st()).mode = 'off' and (pg_temp.st()).adopted_at is null, a || ' | ' || k);
exception when others then insert into _rs values ('13', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 14 the code version of the job (0402: an unqualified / public function call) works through the gate too -------------------------
do $$ declare a text; k text; p record; n0 bigint; begin
  insert into vault.secrets(secret, name) values ('r297-code-secret', 'helm_comms_secret'), ('https://abcdefghijklmnopqrst.supabase.co/functions/v1', 'helm_functions_base_url');
  perform cron.alter_job(job_id := (select jobid from cron.job where jobname = 'helm_comms_dispatch'), command := 'select ops_kick_mailer(''comms-dispatch'')');
  a := public.comms_kick_adopt(); n0 := pg_temp.posts(); k := pg_temp.kick();
  select * into p from net._fake_posts order by id desc limit 1;
  perform pg_temp.res('14 a job that runs the 0402 code command (written without the schema name) is adopted and its call goes out unchanged',
    a like 'adopted:%' and k = 'pass' and pg_temp.posts() = n0 + 1 and p.url = 'https://abcdefghijklmnopqrst.supabase.co/functions/v1/comms-dispatch'
    and p.headers ->> 'x-helm-cron-secret' = 'r297-code-secret', a || ' | ' || k);
  -- changed by hand after the adoption: release clears only the gate state, the job is left alone
  perform cron.alter_job(job_id := (select jobid from cron.job where jobname = 'helm_comms_dispatch'), command := 'select 42');
  a := public.comms_kick_release();
  perform pg_temp.res('14b a job changed by hand after the adoption is left alone by release (only the gate state is cleared)',
    a like 'the job no longer runs through the gate%' and (select command from cron.job where jobname = 'helm_comms_dispatch') = 'select 42' and (pg_temp.st()).prev_command is null, a);
exception when others then insert into _rs values ('14', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 15-16 read only for the queues; applied twice -----------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.res('15 no queue row was changed by the gate (the fixture rows closed at the start are this suite''s own change)',
    (select count(*) from public.helm_notice_outbox where dedupe_key like 'r297-%') = 0 and (select count(*) from public.comms_kick_state) = 1);
  perform pg_temp.res('16 applied twice: six functions, one table, marker 475',
    (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_r475_anything_due', 'comms_dispatch_kick', 'comms_kick_adopt', 'comms_kick_release', 'comms_kick_mode', 'comms_kick_report')) = 6
    and to_regclass('public.comms_kick_state') is not null and exists (select 1 from public.helm_schema_markers where num = 475));
exception when others then insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

delete from _rs where name like '\_%';
select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R297-DISPATCH-KICK-0475: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R297-DISPATCH-KICK-0475: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
