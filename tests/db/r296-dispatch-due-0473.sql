-- r296-dispatch-due-0473.sql -- R296: comms_dispatch_due (which queues have a message waiting) + the full-sweep clock.
-- Proves: grants (service role only; anon / signed-in / a direct caller refused; definer, empty search path; the state table
-- is closed to every API role); the sweep clock (first call sweeps, the next does not, again after p_sweep_minutes with a
-- 20 s tolerance, 1 = always, limits 1..60); the list is EXACT on the fixture data (independent check per queue, so a lane
-- is never named only because its check failed); EVERY one of the 17 lanes appears when one waiting row is added to its
-- queue and only that lane; a sent row / another channel does not count; every claim's own row rule still contains the
-- rule used here (the list can name too many queues, never too few); nothing in a queue is changed; applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0473_r296_dispatch_due.sql
\ir ../../supabase/migrations/0473_r296_dispatch_due.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.svc() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"service_role"}', false); execute 'set role service_role'; end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.as_user() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000296"}', false); execute 'set role authenticated'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
-- the answer as the sender gets it (service role), then back to the superuser
create or replace function pg_temp.due(p_min integer default 10) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.svc(); v := public.comms_dispatch_due(p_min); perform pg_temp.su(); return v; end $$;
create or replace function pg_temp.lanes(p_min integer default 10) returns text[] language sql as $$
  select coalesce(array_agg(x order by x), array[]::text[]) from jsonb_array_elements_text(pg_temp.due(p_min) -> 'lanes') x $$;

-- the 17 lanes: queue table + the rule, written here on its own (not read from the function)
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
create or replace function pg_temp.expect() returns text[] language plpgsql as $$
declare r record; v boolean; out text[] := array[]::text[]; begin
  for r in select * from _lanes order by lane loop
    execute format('select exists (select 1 from public.%I where %s)', r.tbl, r.cond) into v;
    if v then out := out || r.lane; end if;
  end loop;
  return out;
end $$;

-- ---- 01-04 grants -------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.res('01 the service role may call it; anon and signed-in people may not',
    has_function_privilege('service_role', 'public.comms_dispatch_due(integer)', 'execute')
    and not has_function_privilege('anon', 'public.comms_dispatch_due(integer)', 'execute')
    and not has_function_privilege('authenticated', 'public.comms_dispatch_due(integer)', 'execute'));
  perform pg_temp.res('02 security definer with an empty search path; marker r296-0473',
    (select p.prosecdef and array_to_string(p.proconfig, ',') like '%search_path=%' and p.prosrc like '%r296-0473%'
       from pg_proc p where p.oid = 'public.comms_dispatch_due(integer)'::regprocedure));
  perform pg_temp.res('03 the state table: row security on, no privilege for anon / signed-in / service role',
    (select c.relrowsecurity from pg_class c where c.oid = 'public.comms_dispatch_state'::regclass)
    and not has_table_privilege('anon', 'public.comms_dispatch_state', 'select')
    and not has_table_privilege('authenticated', 'public.comms_dispatch_state', 'select')
    and not has_table_privilege('service_role', 'public.comms_dispatch_state', 'select, insert, update, delete'));
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare a text; b text; c text; begin
  perform pg_temp.as_anon(); a := pg_temp.try('select public.comms_dispatch_due(10)');
  perform pg_temp.as_user(); b := pg_temp.try('select public.comms_dispatch_due(10)');
  perform pg_temp.su();      c := pg_temp.try('select public.comms_dispatch_due(10)');   -- a direct caller without the service claim
  perform pg_temp.res('04 anon, a signed-in person and a direct caller are refused', a like '42501%' and b like '42501%' and c like '42501%', a || ' | ' || b || ' | ' || c);
exception when others then perform pg_temp.su(); insert into _rs values ('04', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 05-09 the sweep clock ----------------------------------------------------------------------------------------------------
do $$ declare v1 jsonb; v2 jsonb; v3 jsonb; v4 jsonb; v5 jsonb; t timestamptz; begin
  perform pg_temp.su(); delete from public.comms_dispatch_state;   -- this suite's own clock row only (rolled back)
  v1 := pg_temp.due(10); v2 := pg_temp.due(10);
  perform pg_temp.res('05 first call: sweep, one state row; the answer has marker / sweep / sweep_minutes / lanes / at',
    (v1 ->> 'sweep')::boolean and v1 ->> 'marker' = 'r296-0473' and (v1 ->> 'sweep_minutes')::int = 10
    and jsonb_typeof(v1 -> 'lanes') = 'array' and (v1 ->> 'at') is not null
    and (select count(*) = 1 and bool_and(last_full_sweep_at is not null) from public.comms_dispatch_state), v1::text);
  perform pg_temp.res('06 the next call is not a sweep', not (v2 ->> 'sweep')::boolean, v2::text);
  update public.comms_dispatch_state set last_full_sweep_at = now() - interval '9 minutes 30 seconds';
  v3 := pg_temp.due(10);
  update public.comms_dispatch_state set last_full_sweep_at = now() - interval '9 minutes 45 seconds';
  v4 := pg_temp.due(10);
  select last_full_sweep_at into t from public.comms_dispatch_state;
  perform pg_temp.res('07 9 min 30 s after a sweep: not yet; 9 min 45 s (a late timer): sweep, and the clock restarts',
    not (v3 ->> 'sweep')::boolean and (v4 ->> 'sweep')::boolean and t > now() - interval '5 seconds', v3::text || v4::text);
  v5 := pg_temp.due(5);
  update public.comms_dispatch_state set last_full_sweep_at = now() - interval '4 minutes 50 seconds';
  perform pg_temp.res('08 a 5-minute sweep: not right after one, yes 4 min 50 s later',
    not (v5 ->> 'sweep')::boolean and (pg_temp.due(5) ->> 'sweep')::boolean);
  perform pg_temp.res('09 1 = every run is a sweep; null = 10; 0 / -5 = 1; 500 = 60',
    (pg_temp.due(1) ->> 'sweep')::boolean and (pg_temp.due(1) ->> 'sweep')::boolean
    and (pg_temp.due(null) ->> 'sweep_minutes')::int = 10 and (pg_temp.due(0) ->> 'sweep_minutes')::int = 1
    and (pg_temp.due(-5) ->> 'sweep_minutes')::int = 1 and (pg_temp.due(500) ->> 'sweep_minutes')::int = 60);
exception when others then perform pg_temp.su(); insert into _rs values ('0y', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 10 exact on the fixture data ---------------------------------------------------------------------------------------------
do $$ declare got text[]; want text[]; begin
  perform pg_temp.su(); got := pg_temp.lanes(); want := pg_temp.expect();
  perform pg_temp.res('10 fixture data: the list is exactly the queues with a waiting row (no lane named because its check failed)',
    got = want, 'got ' || got::text || ' want ' || want::text);
  insert into _kv values ('base', want::text);
exception when others then perform pg_temp.su(); insert into _rs values ('10', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 11-13 every lane appears with one waiting row, and only then --------------------------------------------------------------
-- quiet start: close every waiting fixture row (rolled back), then add ONE waiting row per queue (keys are not checked:
-- session_replication_role = replica; the rows exist only inside this transaction)
do $$ declare r record; got text[]; begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  for r in select distinct tbl from _lanes loop
    if r.tbl = 'task_wa_outbox' then update public.task_wa_outbox set status = 'skipped' where status = 'queued';
    elsif r.tbl in ('trial_reminders', 'trial_retention_notices') then execute format('update public.%I set email_sent_at = now(), email_status = ''skipped'' where email_sent_at is null', r.tbl);
    elsif r.tbl = 'lead_enquiries' then update public.lead_enquiries set sent_at = now(), reply_status = 'skipped' where sent_at is null;
    else execute format('update public.%I set sent_at = now(), status = ''skipped'' where sent_at is null', r.tbl);
    end if;
  end loop;
  got := pg_temp.lanes();
  perform pg_temp.res('11 nothing waiting anywhere: the list is empty', got = array[]::text[], got::text);
exception when others then perform pg_temp.su(); insert into _rs values ('11', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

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

do $$ declare r record; got text[]; v_org uuid; v_id uuid := gen_random_uuid(); bad text := ''; n integer := 0; begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  select id into v_org from public.organizations order by created_at limit 1;
  for r in select a.lane, a.ins, a.undo from _add a order by a.lane loop
    execute r.ins using v_org, v_id;
    got := pg_temp.lanes();
    if got <> array[r.lane] then bad := bad || r.lane || ' -> ' || got::text || '; '; end if;
    execute r.undo using v_org, v_id;   -- this suite's own row only
    if pg_temp.lanes() <> array[]::text[] then bad := bad || r.lane || ' not quiet after undo; '; end if;
    n := n + 1;
  end loop;
  perform pg_temp.res('12 each of the 17 lanes: one waiting row in its queue names exactly that lane, and no lane once it is gone', bad = '' and n = 17, bad || ' n=' || n);
exception when others then perform pg_temp.su(); insert into _rs values ('12', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare v_org uuid; v_id uuid := gen_random_uuid(); a text[]; b text[]; c text[]; d text[]; begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  select id into v_org from public.organizations order by created_at limit 1;
  -- a row already sent does not count
  insert into public.comms_outbox(org_id,purpose,channel,recipient,dedupe_key,status,sent_at) values (v_org,'pay_reminder','email','a@b.test','r296-sent','sent',now());
  a := pg_temp.lanes();
  -- WhatsApp rows of the vendor-request / run-sheet queues belong to other senders: not these lanes
  insert into public.vendor_request_sends(org_id,request_id,kind,channel,recipient,dedupe_key) values (v_org,v_id,'request','whatsapp','919999999999','r296-vw');
  b := pg_temp.lanes();
  -- a row waiting for its retry / lease / later start time still counts (the claim decides the timing, not this list)
  insert into public.staff_email_outbox(org_id,quote_id,kind,recipient,dedupe_key,not_before,claimed_at) values (v_org,v_id,'task_assigned','a@b.test','r296-later',now() + interval '3 hours',now());
  c := pg_temp.lanes();
  -- two queues at once
  insert into public.helm_notice_outbox(kind,dedupe_key) values ('sales_request','r296-n2');
  d := pg_temp.lanes();
  perform pg_temp.res('13 a sent row and another channel do not count; a row waiting for a later time still counts; two queues -> two lanes',
    a = array[]::text[] and b = array[]::text[] and c = array['staff_email'] and d = array['helm_notice', 'staff_email'],
    a::text || b::text || c::text || d::text);
exception when others then perform pg_temp.su(); insert into _rs values ('13', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 14 the rule used here is part of every claim's own row rule (the list can only name too many queues) ---------------------
-- every "... for update ... skip locked" selection on the lane's queue table, in the claim and in the bodies it wraps
create temp table _claims(lane text, fn text, need text[]);
insert into _claims values
  ('comms', 'comms_outbox_claim', array['sent_at is null', 'status = ''pending''']),
  ('trial_reminder', 'trial_reminder_email_claim', array['email_sent_at is null', 'email_status = ''pending''']),
  ('trial_retention', 'trial_retention_email_claim', array['email_sent_at is null', 'email_status = ''pending''']),
  ('trial_retention', 'trial_followup_email_claim', array['email_sent_at is null', 'email_status = ''pending''']),
  ('assign_notify', 'assign_notify_claim', array['sent_at is null', 'status = ''pending''']),
  ('task_wa', 'task_wa_claim', array['status = ''queued''']),
  ('delivery_reminder', 'delivery_reminder_claim', array['sent_at is null', 'status = ''pending''']),
  ('vendor_request', 'vendor_request_claim', array['sent_at is null', 'status = ''pending''', 'channel = p_channel']),
  ('vendor_request', 'vendor_flow_claim', array['sent_at is null', 'status = ''pending''', 'channel = ''email''']),
  ('vendor_bill', 'vendor_bill_reminder_claim', array['sent_at is null', 'status = ''pending''']),
  ('runsheet', 'runsheet_reminder_claim', array['sent_at is null', 'status = ''pending''', 'channel = ''email''']),
  ('staff_email', 'staff_email_claim', array['sent_at is null', 'status = ''pending''']),
  ('staff_update', 'staff_update_claim', array['sent_at is null', 'status = ''pending''']),
  ('eve_email', 'eve_reminder_claim', array['sent_at is null', 'status = ''pending''', 'channel = p_channel']),
  ('cantwork', 'cantwork_email_claim', array['sent_at is null', 'status = ''pending''']),
  ('enquiry_reply', 'enquiry_reply_claim', array['sent_at is null', 'reply_status = ''pending''']),
  ('helm_notice', 'helm_notice_outbox_claim', array['sent_at is null']),
  ('welcome', 'welcome_email_outbox_claim', array['sent_at is null']);
do $$ declare c record; p record; m text[]; sel text; frag text; bad text := ''; n integer := 0; v_tbl text; begin
  perform pg_temp.su();
  for c in select * from _claims order by fn loop
    select l.tbl into v_tbl from _lanes l where l.lane = c.lane;
    if to_regprocedure('public.' || c.fn || '(integer)') is null and to_regprocedure('public.' || c.fn || '(integer,text)') is null then
      bad := bad || c.fn || ' missing; '; continue; end if;
    for p in select pr.proname, pr.prosrc from pg_proc pr
              where pr.pronamespace = 'public'::regnamespace and pr.proname ~ ('^' || c.fn || '(__pre[0-9]+)*$') loop
      for m in select regexp_matches(lower(p.prosrc), 'from public\.' || v_tbl || ' [a-z]{1,2}\M((?:(?!;).)*?)for update[^;]{0,20}skip locked', 'gs') loop
        -- strip the row alias ("x.sent_at" -> "sent_at")
        sel := regexp_replace(m[1], '\m[a-z]{1,2}\.', '', 'g');
        n := n + 1;
        foreach frag in array c.need loop
          if position(frag in sel) = 0 then bad := bad || p.proname || ' lacks "' || frag || '"; '; end if;
        end loop;
      end loop;
    end loop;
  end loop;
  perform pg_temp.res('14 every claim selection on a queue table still contains the rule used by the list (too many is possible, too few is not)',
    bad = '' and n >= 30, bad || ' selections=' || n);
exception when others then perform pg_temp.su(); insert into _rs values ('14', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 15-16 read only for the queues; applied twice ------------------------------------------------------------------------------
do $$ declare before bigint; after bigint; begin
  perform pg_temp.su();
  select sum(n) into before from (select count(*) n from public.comms_outbox union all select count(*) from public.helm_notice_outbox
    union all select count(*) from public.staff_email_outbox union all select count(*) from public.assign_notify_outbox) x;
  create temp table _snap as select md5(string_agg(o::text, '|' order by o.id)) h from public.assign_notify_outbox o;
  perform pg_temp.due(10); perform pg_temp.due(1);
  select sum(n) into after from (select count(*) n from public.comms_outbox union all select count(*) from public.helm_notice_outbox
    union all select count(*) from public.staff_email_outbox union all select count(*) from public.assign_notify_outbox) x;
  perform pg_temp.res('15 the call changes no queue row (same rows, same content); only the one clock row',
    before = after and (select h from _snap) is not distinct from (select md5(string_agg(o::text, '|' order by o.id)) from public.assign_notify_outbox o)
    and (select count(*) from public.comms_dispatch_state) = 1);
  perform pg_temp.res('16 applied twice: one function, one table, marker 473',
    (select count(*) from pg_proc where proname = 'comms_dispatch_due' and pronamespace = 'public'::regnamespace) = 1
    and to_regclass('public.comms_dispatch_state') is not null
    and exists (select 1 from public.helm_schema_markers where num = 473));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R296-DISPATCH-DUE-0473: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R296-DISPATCH-DUE-0473: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
