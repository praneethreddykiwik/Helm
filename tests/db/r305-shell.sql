-- r305-shell.sql -- 0485 (R305 shell): payment reminders follow a moved date (nothing doubled on release day), STOP per studio,
-- server time on chat messages, event names kept out of the bell for people without Quotes view.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  execute 'reset role'; select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to authenticated;
create or replace function pg_temp.today() returns date language sql as $$ select (now() at time zone coalesce(o.timezone, 'Asia/Kolkata'))::date from public.organizations o where o.id = 'a0000000-0000-4000-8000-000000000001' $$;
-- how many automatic reminders exist for a payment (all dates and stages)
create or replace function pg_temp.n(p uuid) returns int language sql as $$ select count(*)::int from public.comms_outbox c where c.milestone_id = p and c.dedupe_key not like 'pay:now:%' $$;
create or replace function pg_temp.tick(p uuid) returns int language plpgsql as $$ declare b int := pg_temp.n(p); begin perform public.comms_tick(); return pg_temp.n(p) - b; end $$;

insert into public.comms_settings(org_id, pay_enabled, pay_max_overdue) values ('a0000000-0000-4000-8000-000000000001', true, 3)
  on conflict (org_id) do update set pay_enabled = true, pay_max_overdue = 3, pay_channels = excluded.pay_channels;
insert into public.quotes(id, code, title, status, client, pricing, org_id, event_date, approval_status) values
  ('a0000000-0000-4000-8000-00000000485e', 'R305-1', 'R305 Reminders', 'confirmed', '{"name":"Riya","email":"riya@example.test"}',
   '{"subtotal":100000,"discount":0,"gstPct":0,"total":100000}', 'a0000000-0000-4000-8000-000000000001', current_date + 60, 'approved');
insert into public.payment_milestones(id, quote_id, label, due_date, amount, status, org_id)
  select ('a0000000-0000-4000-8000-0000000485a' || i)::uuid, 'a0000000-0000-4000-8000-00000000485e', 'P' || i, pg_temp.today() + 2, 10000, 'due', 'a0000000-0000-4000-8000-000000000001' from generate_series(1, 7) i;

-- 1 payment reminders -----------------------------------------------------------------------------------------------
\set p1 '''a0000000-0000-4000-8000-0000000485a1''::uuid'
select pg_temp.tick(:p1) as t1 \gset
select pg_temp.res('01 first tick reminds, under the key used before', :t1 = 1 and exists (select 1 from public.comms_outbox where dedupe_key = 'pay:a0000000-0000-4000-8000-0000000485a1:pre:email'));
select pg_temp.res('02 the next tick does not remind again', pg_temp.tick(:p1) = 0);
update public.payment_milestones set due_date = pg_temp.today() + 20 where id = :p1;
select pg_temp.res('03 moved far ahead: nothing yet', pg_temp.tick(:p1) = 0);
-- the new date comes near (the test moves the payment instead of the clock)
update public.payment_milestones set due_date = pg_temp.today() + 3 where id = :p1;
select pg_temp.res('04 the new date gets its own reminder', pg_temp.tick(:p1) = 1);
select pg_temp.res('05 ... once', pg_temp.tick(:p1) = 0);
update public.payment_milestones set due_date = pg_temp.today() + 2 where id = :p1;
select pg_temp.res('06 back to the first date: already reminded, stays quiet', pg_temp.tick(:p1) = 0);
update public.payment_milestones set due_date = pg_temp.today() where id = :p1;
select pg_temp.res('07 the due-today reminder goes out once', pg_temp.tick(:p1) = 1 and pg_temp.tick(:p1) = 0);

-- release day: rows queued before 0485 (no due_date in the payload)
\set p2 '''a0000000-0000-4000-8000-0000000485a2''::uuid'
update public.comms_outbox set payload = payload - 'due_date' where milestone_id <> :p1 and purpose = 'pay_reminder';
select pg_temp.res('08 release: a date already reminded is not doubled (pre)', pg_temp.tick(:p2) = 0);
-- queued 3 days ago as "due in 5 days": the same date, 2 days left now
update public.comms_outbox set created_at = now() - interval '3 days', payload = jsonb_set(payload, '{text}', '"Advance is due in 5 days"') where milestone_id = :p2;
select pg_temp.res('09 release: older reminder for the same date is not doubled', pg_temp.tick(:p2) = 0);
-- queued 40 days ago as "due in 3 days": that was another date
update public.comms_outbox set created_at = now() - interval '40 days', payload = jsonb_set(payload, '{text}', '"Advance is due in 3 days"') where milestone_id = :p2;
select pg_temp.res('10 an old reminder for a moved date: the new date is reminded, once', pg_temp.tick(:p2) = 1 and pg_temp.tick(:p2) = 0);
\set p3 '''a0000000-0000-4000-8000-0000000485a3''::uuid'
update public.comms_outbox set payload = jsonb_set(payload - 'due_date', '{text}', '"Please pay soon"') where milestone_id = :p3;
select pg_temp.res('11 own wording without the days: in doubt, not doubled', pg_temp.tick(:p3) = 0);
\set p4 '''a0000000-0000-4000-8000-0000000485a4''::uuid'
update public.payment_milestones set due_date = pg_temp.today() - 4 where id = :p4; select pg_temp.tick(:p4) as _ \gset
update public.comms_outbox set payload = payload - 'due_date' where milestone_id = :p4;
select pg_temp.res('12 release: overdue reminder is not doubled', exists (select 1 from public.comms_outbox where dedupe_key = 'pay:a0000000-0000-4000-8000-0000000485a4:od1:email') and pg_temp.tick(:p4) = 0);
\set p5 '''a0000000-0000-4000-8000-0000000485a5''::uuid'
update public.payment_milestones set due_date = pg_temp.today() where id = :p5; select pg_temp.tick(:p5) as _ \gset
update public.comms_outbox set payload = payload - 'due_date' where milestone_id = :p5;
select pg_temp.res('13 release: due-today reminder is not doubled', pg_temp.tick(:p5) = 0);
\set p6 '''a0000000-0000-4000-8000-0000000485a6''::uuid'
update public.comms_outbox set payload = jsonb_set(payload - 'due_date', '{text}', '"Balance due in 30 days is due in 2 days"') where milestone_id = :p6;
select pg_temp.res('13b release: a payment name that itself says due in 30 days is not doubled', pg_temp.tick(:p6) = 0);
\set p7 '''a0000000-0000-4000-8000-0000000485a7''::uuid'
update public.comms_outbox set created_at = now() - interval '9 days', payload = jsonb_set(payload - 'due_date', '{text}', to_jsonb('Balance due in 30 days (due ' || to_char(pg_temp.today() + 2, 'DD Mon YYYY') || ')')) where milestone_id = :p7;
select pg_temp.res('13c release: the message names the same date, not doubled', pg_temp.tick(:p7) = 0);
select pg_temp.res('14 the helper is for the server only', not has_function_privilege('authenticated', 'public._r485_pay_moved(text,date,uuid)', 'execute') and not has_function_privilege('anon', 'public._r485_pay_moved(text,date,uuid)', 'execute'));

-- 2 STOP per studio -------------------------------------------------------------------------------------------------
insert into public.whatsapp_opt_outs(phone, org_id, opted_out) values ('919812300485', 'a0000000-0000-4000-8000-000000000001', true), ('919812300486', null, true);
select pg_temp.res('15 before: the old check stopped studio B too', public.wa_recipient_opted_out('919812300485'));
select pg_temp.res('16 a STOP to A stops A, not B', public.wa_recipient_opted_out_for('919812300485', 'a0000000-0000-4000-8000-000000000001') and not public.wa_recipient_opted_out_for('919812300485', 'b0000000-0000-4000-8000-000000000001'));
select pg_temp.res('17 a Helm-wide STOP stops both', public.wa_recipient_opted_out_for('919812300486', 'a0000000-0000-4000-8000-000000000001') and public.wa_recipient_opted_out_for('919812300486', 'b0000000-0000-4000-8000-000000000001'));
select pg_temp.res('18 no studio given = any STOP counts; server only', public.wa_recipient_opted_out_for('919812300485', null) and not has_function_privilege('authenticated', 'public.wa_recipient_opted_out_for(text,uuid)', 'execute')
  and not has_function_privilege('anon', 'public.wa_recipient_opted_out_for(text,uuid)', 'execute') and has_function_privilege('service_role', 'public.wa_recipient_opted_out_for(text,uuid)', 'execute'));

-- 3 chat time -------------------------------------------------------------------------------------------------------
select pg_temp.login('a_admin@a.test');
insert into _kv select 'c', public.chat_ensure_broadcast()::text;
select pg_temp.login('a_staff@a.test');
insert into public.chat_messages(conversation_id, kind, body, created_at, edited_at) values ((select v::uuid from _kv where k = 'c'), 'text', 'r305 future', '2099-01-01', '2020-01-01');
insert into _kv select 's', public.chat_send((select v::uuid from _kv where k = 'c'), 'text', 'r305 normal')::text;
reset role;
select pg_temp.res('19 a made-up time becomes the server time', (select created_at = now() and edited_at is null from public.chat_messages where body = 'r305 future'), (select created_at::text from public.chat_messages where body = 'r305 future'));
select pg_temp.res('20 a normal message still goes through', exists (select 1 from public.chat_messages where body = 'r305 normal' and sender_id is not null));
insert into public.chat_messages(conversation_id, org_id, sender_id, kind, body, created_at) values ((select v::uuid from _kv where k = 'c'), 'a0000000-0000-4000-8000-000000000001', null, 'system', 'r305 server', '2026-01-02');
select pg_temp.res('21 the server itself may still set a time (restores, copies)', (select created_at = '2026-01-02'::timestamptz from public.chat_messages where body = 'r305 server'));

-- 4 bell ------------------------------------------------------------------------------------------------------------
delete from public.notifications where org_id = 'a0000000-0000-4000-8000-000000000001';
insert into public.notifications(quote_id, channel, kind, status, detail, org_id) values
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'event_reminder', 'simulated', '{"label":"Event in 7 days: Meera and Arjun wedding on 24 Dec 2026 - check the checklist","event_date":"2026-12-24","event_code":"R305-1","source":"0129"}', 'a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'event_restored', 'simulated', '{"label":"R305-1 was restored by a_admin@a.test","event_code":"R305-1"}', 'a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'event_reminder', 'simulated', jsonb_build_object('label', 'Run sheet: lights at 5 pm', 'source', '0269', 'notify', jsonb_build_array((select id::text from auth.users where email = 'a_staff@a.test'))), 'a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'event_reminder', 'simulated', '{"label":"Flowers for Meera and Arjun wedding: vendor declined","vendor_request_id":"x","notify":[],"event_date":"2026-02-31"}', 'a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'invite_passcode_tries', 'simulated', '{"label":"Many wrong passcode tries on the invitation \"Meera and Arjun\" - 30 in 15 minutes."}', 'a0000000-0000-4000-8000-000000000001'),
  ('a0000000-0000-4000-8000-00000000485e', 'in_app', 'task_assigned', 'simulated', '{"label":"Set the stage for Meera"}', 'a0000000-0000-4000-8000-000000000001');
insert into public.role_access(org_id, role, area, can_view, can_edit) values ('a0000000-0000-4000-8000-000000000001', 'sales', 'quotes', false, false)
  on conflict (org_id, role, area) do update set can_view = false, can_edit = false;
select pg_temp.login('a_staff@a.test');
insert into _kv select 'bell', public.bell_feed(20)::text;
insert into _kv select 'inbox', public.inbox_feed('all', null, null, 50, null)::text;
select pg_temp.login('a_admin@a.test');
insert into _kv select 'abell', public.bell_feed(20)::text;
reset role;
select pg_temp.res('22 without Quotes view: no event name, code or teammate e-mail', v not like '%Meera and Arjun%' and v not like '%R305-1%' and v not like '%a_admin@a.test%' and v like '%An event is coming up on 24 Dec 2026.%' and v like '%A cancelled event was restored.%' and v like '%There is an update on an event.%' and v like '%on the invitation - 30 in%', v) from _kv where k = 'bell';
select pg_temp.res('23 their own run sheet and task notices keep their text', v like '%lights at 5 pm%' and v like '%Set the stage for Meera%', v) from _kv where k = 'bell';
select pg_temp.res('24 the inbox page follows the same rule', v not like '%Meera and Arjun%' and v not like '%R305-1%', v) from _kv where k = 'inbox';
select pg_temp.res('25 with Quotes view nothing changes', v like '%Meera and Arjun%' and v like '%restored by a_admin@a.test%', v) from _kv where k = 'abell';
select pg_temp.res('26 same number of notices for both', (select jsonb_array_length(v::jsonb -> 'items') from _kv where k = 'bell') = 6 and (select jsonb_array_length(v::jsonb -> 'items') from _kv where k = 'abell') = 6);
select name, left(result, 400) from _rs where result <> 'PASS';
select case when count(*) = 28 and bool_and(result = 'PASS') then 'R305-SHELL: ALL PASS (28/28)' else 'R305-SHELL: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
