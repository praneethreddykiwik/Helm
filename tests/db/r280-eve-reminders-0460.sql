-- r280-eve-reminders-0460.sql - R280 (0460): "your event is tomorrow" to the confirmed vendors and the crew of an event, the day before.
-- Proves: (1) applied twice: no stored row changed, tables closed to the app, every new function definer + empty search_path, server
-- functions not for anon / authenticated, settings / status for signed-in only, trial-retention lists, kept bodies once;
-- (2) OFF by default: nothing queued; Automations switch (Settings edit only, audit row), settings validation + rights;
-- (3) the tick: nothing before the studio hour / two days ahead / the event day; at the hour ONE e-mail per vendor contact (two
-- requests, one row) and per crew member (two tasks, one row); declined / still-asked / replaced / cancelled-booking vendors,
-- cancelled / refused / started tasks, vendor-kind tasks, deactivated staff = nothing; a re-run adds nothing; one team bell + one
-- event chat line; WhatsApp only with the studio number connected (crew yes, vendors only when ticked);
-- (4) free trial / sample event / cancelled event / closed event / other studio = nothing; a moved date reminds again;
-- (5) the claim: the facts (vendor products + quantities, never a price; event TYPE for vendors; crew tasks + pending; links), a fresh
-- 64-hex vendor token, the crew permanent link with &event=; re-checks (task cancelled, vendor cancelled, switched off, event moved,
-- trial) skip with a reason; mark sent once, retry, attempts limit; (6) status line: counts only, own studio only, rights; tenant guard.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.t(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: ' || coalesce(p_detail, '') end); end $$;
create or replace function pg_temp.as_val(p_who text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  if p_who = 'anon' then perform auth.login_anon();
  elsif p_who = 'service_role' then perform set_config('request.jwt.claims', '{"role":"service_role"}', false); execute 'set local role service_role';
  elsif p_who is not null then perform auth.login_as((select id from auth.users where email = p_who)); end if;
  execute p_sql into v;
  perform auth.logout(); execute 'reset role';
  return 'ok:' || coalesce(v, '<null>');
exception when others then
  perform auth.logout(); execute 'reset role';
  return sqlstate || ' ' || sqlerrm;
end $$;

-- ---- (1) the file, twice ---------------------------------------------------------------------------------------------------------
create temp table _before as select (select md5(coalesce(string_agg(t::text, '|' order by t.id), '')) from public.event_tasks t) as tasks,
  (select md5(coalesce(string_agg(v::text, '|' order by v.id), '')) from public.vendor_requests v) as vreq,
  (select md5(coalesce(string_agg(q.id::text || q.status, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select count(*) from public.notifications) as bells, (select count(*) from public.automation_settings) as autos;
\o /dev/null
\ir ../../supabase/migrations/0460_r280_eve_reminders.sql
\ir ../../supabase/migrations/0460_r280_eve_reminders.sql
\o
set client_min_messages = warning;
select pg_temp.t('1a no stored row changed by the migration (twice)', (select b.tasks = md5(coalesce((select string_agg(t::text, '|' order by t.id) from public.event_tasks t), ''))
  and b.vreq = md5(coalesce((select string_agg(v::text, '|' order by v.id) from public.vendor_requests v), ''))
  and b.quotes = md5(coalesce((select string_agg(q.id::text || q.status, '|' order by q.id) from public.quotes q), ''))
  and b.bells = (select count(*) from public.notifications) and b.autos = (select count(*) from public.automation_settings) from _before b)
  and not exists (select 1 from public.eve_reminder_settings) and not exists (select 1 from public.eve_reminder_outbox));
select pg_temp.t('1b tables: RLS on, nothing for anon / authenticated, service_role reads only',
  (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.eve_reminder_settings'::regclass, 'public.eve_reminder_outbox'::regclass, 'public.eve_reminder_events'::regclass))
  and not exists (select 1 from unnest(array['eve_reminder_settings', 'eve_reminder_outbox', 'eve_reminder_events']) t, unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) p
                   where has_table_privilege(r, 'public.' || t, p))
  and has_table_privilege('service_role', 'public.eve_reminder_outbox', 'select') and not has_table_privilege('service_role', 'public.eve_reminder_outbox', 'insert'));
select pg_temp.t('1c every new function: definer + empty search_path (except the immutable lane map)', not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and (p.proname like '\_r460\_%' or p.proname like 'eve\_reminder%') and not (p.prosecdef and p.proconfig @> array['search_path=""'])));
select pg_temp.t('1d server functions: not anon / authenticated, service_role yes', not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace, unnest(array['anon', 'authenticated']) r
     where n.nspname = 'public' and (p.proname like '\_r460\_%' or p.proname like '%\_\_pre0460' or p.proname in ('eve_reminders_tick', 'eve_reminder_claim', 'eve_reminder_mark'))
       and has_function_privilege(r, p.oid, 'execute'))
  and has_function_privilege('service_role', 'public.eve_reminders_tick(timestamptz)', 'execute') and has_function_privilege('service_role', 'public.eve_reminder_claim(integer,text)', 'execute')
  and has_function_privilege('service_role', 'public.eve_reminder_mark(uuid,text,text,text)', 'execute'));
select pg_temp.t('1e settings + status: signed-in only; the wrapped Automations calls keep their grants',
  has_function_privilege('authenticated', 'public.eve_reminder_settings_get()', 'execute') and has_function_privilege('authenticated', 'public.eve_reminder_settings_set(jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.eve_reminder_status(uuid)', 'execute') and not has_function_privilege('anon', 'public.eve_reminder_status(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.automation_overview()', 'execute') and has_function_privilege('authenticated', 'public.automation_switch(text,boolean)', 'execute')
  and not has_function_privilege('anon', 'public.automation_switch(text,boolean)', 'execute'));
select pg_temp.t('1f kept bodies once (automation_overview / automation_switch / _ops402_lane), the new bodies carry the marker',
  (select count(*) = 3 from pg_proc p where p.proname like '%\_\_pre0460') and (select bool_and(position('r280-0460' in p.prosrc) = 0) from pg_proc p where p.proname like '%\_\_pre0460')
  and position('r280-0460' in pg_get_functiondef('public.automation_overview()'::regprocedure)) > 0);
select pg_temp.t('1g trial retention: queue + events purged with the events, settings kept, once each',
  (select count(*) = 1 from unnest(public._tr184_purge_tables()) x where x = 'eve_reminder_outbox') and (select count(*) = 1 from unnest(public._tr184_purge_tables()) x where x = 'eve_reminder_events')
  and (select count(*) = 1 from unnest(public._tr184_keep_tables()) x where x = 'eve_reminder_settings')
  and array_position(public._tr184_purge_tables(), 'eve_reminder_outbox') < array_position(public._tr184_purge_tables(), 'vendor_requests')
  and array_position(public._tr184_purge_tables(), 'eve_reminder_outbox') < array_position(public._tr184_purge_tables(), 'quotes'));
select pg_temp.t('1h send ledger knows the new lane, the old lanes unchanged', public._ops402_lane('eve_reminder') = array['eve_reminder_outbox', 'sent_at']
  and public._ops402_lane('staff_email') = array['staff_email_outbox', 'sent_at'] and public._ops402_lane('nope') is null);

-- ---- fixtures: studio A, an event tomorrow (studio time), people, vendors -----------------------------------------------------------
\set A '\'a0000000-0000-4000-8000-000000000001\''
\set B '\'b0000000-0000-4000-8000-000000000001\''
\set Q '\'a0000000-0000-4000-8000-00000000da01\''
\set QB '\'b0000000-0000-4000-8000-00000000da01\''
update public.organizations set timezone = 'Asia/Kolkata' where id in (:A, :B);
delete from public.studio_subscriptions where org_id in (:A, :B);
create or replace function pg_temp.tomorrow() returns date language sql as $$ select (now() at time zone 'Asia/Kolkata')::date + 1 $$;
-- "today at hh:mm" in the studio zone, as a timestamptz (the tick's clock)
create or replace function pg_temp.at(p_hh integer, p_day_off integer default 0) returns timestamptz language sql as $$
  select (((now() at time zone 'Asia/Kolkata')::date + p_day_off) + make_time(p_hh, 0, 0)) at time zone 'Asia/Kolkata' $$;
update public.quotes set deleted_at = null, status = 'confirmed', title = 'Rao Wedding', event_type = 'wedding', event_date = pg_temp.tomorrow(), event_time = '18:00',
       is_demo = false, lifecycle_stage = 'planning' where id = :Q;
update public.quotes set deleted_at = null, status = 'confirmed', title = 'B Party', event_date = pg_temp.tomorrow(), is_demo = false, lifecycle_stage = 'planning' where id = :QB;
do $$ declare e text; u uuid; begin
  foreach e in array array['r280_ravi@a.test:sales:Ravi Kumar', 'r280_off@a.test:sales:Old Login'] loop
    select id into u from auth.users where email = split_part(e, ':', 1);
    if u is null then u := auth.seed_user(split_part(e, ':', 1)); end if;
    insert into public.profiles(id, email, full_name, role, org_id, must_change_password, created_at)
      values (u, split_part(e, ':', 1), split_part(e, ':', 3), split_part(e, ':', 2), 'a0000000-0000-4000-8000-000000000001', false, now())
    on conflict (id) do update set role = excluded.role, org_id = excluded.org_id, full_name = excluded.full_name, email = excluded.email;
  end loop;
  insert into public.team_member_status (user_id, org_id, status, deactivated_at)
  values ((select id from auth.users where email = 'r280_off@a.test'), 'a0000000-0000-4000-8000-000000000001', 'deactivated', now())
  on conflict (user_id, org_id) do update set status = 'deactivated';
end $$;
delete from public.automation_settings where org_id = :A;
insert into public.crew_members (id, name, phone, email, org_id, profile_id, active) values
  ('a0000000-0000-4000-8000-0000000c2801', 'Ravi Kumar', '+91 90000 28011', 'ravi280@example.org', :A, null, true),
  ('a0000000-0000-4000-8000-0000000c2802', 'Anu Rao', '+91 90000 28012', 'anu280@example.org', :A, null, true),
  ('a0000000-0000-4000-8000-0000000c2803', 'Gone Person', '+91 90000 28013', 'gone280@example.org', :A, null, false),
  ('a0000000-0000-4000-8000-0000000c2804', 'Old Login', '+91 90000 28014', 'r280_off@a.test', :A, (select id from auth.users where email = 'r280_off@a.test'), true),
  ('a0000000-0000-4000-8000-0000000c2805', 'Cancel Only', '+91 90000 28015', 'cancel280@example.org', :A, null, true),
  ('b0000000-0000-4000-8000-0000000c2801', 'B Crew', '+91 90000 28021', 'bcrew280@example.org', :B, null, true);
insert into public.vendors (id, name, org_id) values ('a0000000-0000-4000-8000-0000000d2801', 'Sri Flowers', :A), ('a0000000-0000-4000-8000-0000000d2802', 'Chair Co', :A),
  ('a0000000-0000-4000-8000-0000000d2803', 'Tent House', :A);
create or replace function pg_temp.task(p_n text, p_crew text, p_title text, p_status text, p_start timestamptz, p_kind text default 'in_house', p_q uuid default 'a0000000-0000-4000-8000-00000000da01')
returns uuid language plpgsql as $$
declare v uuid := ('a0000000-0000-4000-8000-00000f28' || p_n)::uuid; c public.crew_members;
begin
  select * into c from public.crew_members x where x.id = p_crew::uuid;
  insert into public.event_tasks (id, quote_id, org_id, category, title, crew_id, assignee_name, assignee_phone, status, planned_start, assignee_kind, vendor_id)
  values (v, p_q, c.org_id, 'Stage280', p_title, case when p_kind = 'in_house' then c.id end, c.name, c.phone, p_status, p_start, p_kind,
          case when p_kind <> 'in_house' then 'a0000000-0000-4000-8000-0000000d2801'::uuid end);
  delete from public.assign_notify_outbox where item_id = v; delete from public.staff_email_outbox where task_id = v;
  return v;
end $$;
\o /dev/null
select pg_temp.task('0001', 'a0000000-0000-4000-8000-0000000c2801', 'Stage lights', 'assigned', pg_temp.at(16, 1));
select pg_temp.task('0002', 'a0000000-0000-4000-8000-0000000c2801', 'Sound check', 'accepted', pg_temp.at(17, 1));
select pg_temp.task('0003', 'a0000000-0000-4000-8000-0000000c2802', 'Flowers', 'accepted', pg_temp.at(15, 1));
select pg_temp.task('0004', 'a0000000-0000-4000-8000-0000000c2803', 'Old job', 'accepted', pg_temp.at(15, 1));          -- deactivated staff record
select pg_temp.task('0005', 'a0000000-0000-4000-8000-0000000c2804', 'Login gone', 'accepted', pg_temp.at(15, 1));       -- deactivated login
select pg_temp.task('0006', 'a0000000-0000-4000-8000-0000000c2805', 'Was cancelled', 'cancelled', pg_temp.at(15, 1));
select pg_temp.task('0007', 'a0000000-0000-4000-8000-0000000c2805', 'Was refused', 'rejected', pg_temp.at(15, 1));
select pg_temp.task('0008', 'a0000000-0000-4000-8000-0000000c2805', 'Outsourced', 'assigned', pg_temp.at(15, 1), 'outsourced');
select pg_temp.task('0009', 'b0000000-0000-4000-8000-0000000c2801', 'B job', 'accepted', pg_temp.at(15, 1), 'in_house', 'b0000000-0000-4000-8000-00000000da01');
-- vendor requests: Sri Flowers has two confirmed requests (one e-mail), Chair Co one; the rest must never be told
create or replace function pg_temp.vreq(p_n text, p_vendor text, p_email text, p_what text, p_qty numeric, p_status text, p_lines jsonb default null)
returns uuid language plpgsql as $$
declare v uuid := ('a0000000-0000-4000-8000-0000000e28' || p_n)::uuid;
begin
  insert into public.vendor_requests (id, org_id, quote_id, vendor_id, vendor_name, contact_email, contact_phone, what, qty, when_at, where_text, agreed_amount, currency, respond_by, status, lines)
  values (v, 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-00000000da01', p_vendor::uuid, coalesce((select name from public.vendors where id = p_vendor::uuid), 'Walk-in vendor'),
          p_email, '+91900002809' || right(p_n, 1), p_what, p_qty, pg_temp.at(14, 1), 'Hall B gate', 25000, 'INR', now() + interval '1 day', p_status, p_lines);
  return v;
end $$;
select pg_temp.vreq('01', 'a0000000-0000-4000-8000-0000000d2801', 'sri280@example.org', 'Stage flowers', 200, 'accepted',
  '[{"id":"l1","name":"Roses","qty":200,"unit":"stems","price":50},{"id":"l2","name":"Garlands","qty":12,"unit":null,"price":400}]'::jsonb);
select pg_temp.vreq('02', 'a0000000-0000-4000-8000-0000000d2801', 'SRI280@example.org', 'Table flowers', 30, 'accepted');
select pg_temp.vreq('03', 'a0000000-0000-4000-8000-0000000d2802', 'chair280@example.org', 'Chairs', 120, 'accepted');
select pg_temp.vreq('04', 'a0000000-0000-4000-8000-0000000d2803', 'asked280@example.org', 'Tables', 10, 'sent');
select pg_temp.vreq('05', 'a0000000-0000-4000-8000-0000000d2802', 'no280@example.org', 'Lights', 10, 'rejected');
select pg_temp.vreq('06', 'a0000000-0000-4000-8000-0000000d2802', 'gone280v@example.org', 'Old tent', 1, 'cancelled');
\o
-- an event team chat group
insert into public.chat_conversations (id, org_id, kind, title, quote_id) values ('a0000000-0000-4000-8000-00000c28c001', :A, 'group', 'Rao Wedding team', :Q);

create or replace function pg_temp.n(p_aud text default null, p_ch text default null, p_q uuid default 'a0000000-0000-4000-8000-00000000da01') returns integer language sql as $$
  select count(*)::integer from public.eve_reminder_outbox o where o.quote_id = p_q and (p_aud is null or o.audience = p_aud) and (p_ch is null or o.channel = p_ch) $$;
create or replace function pg_temp.ok(p_sql text) returns boolean language plpgsql as $$
declare v boolean; begin execute p_sql into v; return coalesce(v, false); end $$;
create or replace function pg_temp.has(p_rcpt text) returns boolean language sql as $$ select exists (select 1 from public.eve_reminder_outbox o where lower(o.recipient) = lower(p_rcpt)) $$;

-- a_staff (role sales) may see Settings but not change them, for these checks (the fixture gives sales Settings edit)
update public.role_access set can_edit = false where org_id = :A and role = 'sales' and area = 'controls';
-- ---- (2) OFF by default; the switch and the settings ---------------------------------------------------------------------------------
select pg_temp.t('2a OFF by default: the tick at 11:00 the day before queues nothing', (public.eve_reminders_tick(pg_temp.at(11)) ->> 'queued') = '0' and pg_temp.n() = 0);
select pg_temp.t('2b Automations shows the switch off + the hour', pg_temp.as_val('a_admin@a.test', 'select (public.automation_overview() -> ''on'' ->> ''eve_reminders'') || ''/'' || (public.automation_overview() -> ''details'' ->> ''eve_hour'')') = 'ok:false/10',
  pg_temp.as_val('a_admin@a.test', 'select (public.automation_overview() -> ''on'' ->> ''eve_reminders'') || ''/'' || (public.automation_overview() -> ''details'' ->> ''eve_hour'')'));
select pg_temp.t('2c a staff member without Settings edit cannot switch it on', pg_temp.as_val('a_staff@a.test', 'select public.automation_switch(''eve_reminders'', true)::text') like '42501%'
  and not exists (select 1 from public.eve_reminder_settings), pg_temp.as_val('a_staff@a.test', 'select public.automation_switch(''eve_reminders'', true)::text'));
select pg_temp.t('2d anon cannot read or change anything', pg_temp.as_val('anon', 'select public.eve_reminder_settings_get()::text') like '42501%'
  and pg_temp.as_val('anon', 'select public.automation_switch(''eve_reminders'', true)::text') like '42501%');
create temp table _a2e as select pg_temp.as_val('a_admin@a.test', 'select public.automation_switch(''eve_reminders'', true) -> ''on'' ->> ''eve_reminders''') as on1;
create temp table _a2e2 as select pg_temp.as_val('a_admin@a.test', 'select public.automation_switch(''staff_email'', true) -> ''on'' ->> ''staff_email''') as on2;
select pg_temp.t('2e the admin switches it on (audit row), other keys still go to the kept body',
  (select on1 = 'ok:true' from _a2e) and (select on2 = 'ok:true' from _a2e2)
  and exists (select 1 from public.audit_log l where l.action = 'automation.switch' and l.entity_id = 'eve_reminders' and l.org_id = :A));
select pg_temp.t('2f settings: bad hour / unknown key / not a boolean refused, nothing changed',
  pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"send_hour": 23}'')::text') like '22023%'
  and pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"send_hour": "9"}'')::text') like '22023%'
  and pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"enabled": false}'')::text') like '22023%'
  and pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"to_crew": "yes"}'')::text') like '22023%'
  and (select s.send_hour = 10 and s.enabled from public.eve_reminder_settings s where s.org_id = :A));
select pg_temp.t('2g settings: Settings edit saves; staff cannot; studio B sees its own defaults only',
  pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"send_hour": 10, "wa_vendors": false}'') ->> ''send_hour''') = 'ok:10'
  and pg_temp.as_val('a_staff@a.test', 'select public.eve_reminder_settings_set(''{"send_hour": 12}'')::text') like '42501%'
  and pg_temp.as_val('b_admin@b.test', 'select public.eve_reminder_settings_get() ->> ''enabled''') = 'ok:false');

-- ---- (3) the tick ---------------------------------------------------------------------------------------------------------------------
select pg_temp.t('3a before the studio hour (09:00): nothing', (public.eve_reminders_tick(pg_temp.at(9)) ->> 'queued') = '0' and pg_temp.n() = 0);
select pg_temp.t('3b two days ahead / on the event day: nothing', (public.eve_reminders_tick(pg_temp.at(11, -1)) ->> 'queued') = '0'
  and (public.eve_reminders_tick(pg_temp.at(11, 1)) ->> 'queued') = '0' and pg_temp.n() = 0);
select pg_temp.t('3c late at night (22:00): nothing', (public.eve_reminders_tick(pg_temp.at(22)) ->> 'queued') = '0' and pg_temp.n() = 0);
create temp table _tick as select public.eve_reminders_tick(pg_temp.at(10)) as r;
select pg_temp.t('3d at 10:00 the day before: 2 vendor contacts + 2 crew, e-mail only (no studio WhatsApp)',
  pg_temp.n('vendor', 'email') = 2 and pg_temp.n('crew', 'email') = 2 and pg_temp.n(null, 'whatsapp') = 0 and ((select r from _tick) ->> 'queued') = '4',
  (select r::text from _tick) || ' rows ' || pg_temp.n());
select pg_temp.t('3e one row per vendor contact (two requests, upper / lower case address) and per crew member (two tasks)',
  (select count(*) = 1 from public.eve_reminder_outbox o where lower(o.recipient) = 'sri280@example.org') and pg_temp.has('chair280@example.org')
  and (select count(*) = 1 from public.eve_reminder_outbox o where o.recipient = 'ravi280@example.org') and pg_temp.has('anu280@example.org'));
select pg_temp.t('3f never: asked / declined / cancelled vendors, deactivated staff or login, cancelled / refused / outsourced tasks',
  not pg_temp.has('asked280@example.org') and not pg_temp.has('no280@example.org') and not pg_temp.has('gone280v@example.org')
  and not pg_temp.has('gone280@example.org') and not pg_temp.has('r280_off@a.test') and not pg_temp.has('cancel280@example.org'));
select pg_temp.t('3g studio B (switched off) untouched', pg_temp.n(null, null, :QB) = 0 and not pg_temp.has('bcrew280@example.org'));
select pg_temp.t('3h the team is told once: one bell (via comms, not forwarded) + one event chat line',
  (select count(*) = 1 from public.notifications n where n.quote_id = :Q and n.detail ->> 'source' = '0460' and n.detail ->> 'via' = 'comms')
  and (select count(*) = 1 from public.chat_messages m where m.conversation_id = 'a0000000-0000-4000-8000-00000c28c001' and m.body like 'Day-before reminders are going out for Rao Wedding: 2 vendors and 2 crew%')
  and (select e.vendors = 2 and e.crew = 2 and e.bell_posted and e.chat_posted from public.eve_reminder_events e where e.quote_id = :Q));
select pg_temp.t('3i a re-run (and every hour after) adds nothing', (public.eve_reminders_tick(pg_temp.at(10)) ->> 'queued') = '0'
  and (public.eve_reminders_tick(pg_temp.at(15)) ->> 'queued') = '0' and pg_temp.n() = 4
  and (select count(*) = 1 from public.notifications n where n.quote_id = :Q and n.detail ->> 'source' = '0460'));
-- a vendor confirmed later in the day: queued at the next tick, the team notice is not repeated (the count goes up)
update public.vendor_requests set status = 'accepted' where id = 'a0000000-0000-4000-8000-0000000e2804';
create temp table _a3j as select public.eve_reminders_tick(pg_temp.at(16)) as r;
select pg_temp.t('3j a vendor confirmed later the same day gets it at the next tick; no second team notice',
  ((select r from _a3j) ->> 'queued') = '1' and pg_temp.has('asked280@example.org')
  and (select e.vendors = 3 from public.eve_reminder_events e where e.quote_id = :Q)
  and (select count(*) = 1 from public.notifications n where n.quote_id = :Q and n.detail ->> 'source' = '0460'));
-- WhatsApp: the studio number connected -> crew yes, vendors only when ticked
insert into public.org_whatsapp_accounts (org_id, waba_id, phone_number_id, display_phone, token_secret_id, status)
  values (:A, '1280128', '2280228', '+91 90000 00280', gen_random_uuid(), 'connected')
  on conflict (org_id) do update set status = 'connected', phone_number_id = '2280228', token_secret_id = gen_random_uuid();
create temp table _a3k as select public.eve_reminders_tick(pg_temp.at(17)) as r;
select pg_temp.t('3k studio WhatsApp connected: crew get a WhatsApp too (same person = still one notice), vendors not (off by default)',
  ((select r from _a3k) ->> 'queued') = '2' and pg_temp.n('crew', 'whatsapp') = 2 and pg_temp.n('vendor', 'whatsapp') = 0
  and pg_temp.has('919000028011') and (select count(*) = 1 from public.notifications n where n.quote_id = :Q and n.detail ->> 'source' = '0460'));
select null from pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"wa_vendors": true}'')::text');
create temp table _a3l as select public.eve_reminders_tick(pg_temp.at(18)) as r;
select pg_temp.t('3l vendors WhatsApp ticked: one per vendor (two requests with two phones = still one)', ((select r from _a3l) ->> 'queued') = '3' and pg_temp.n('vendor', 'whatsapp') = 3,
  pg_temp.n('vendor', 'whatsapp')::text);

-- ---- (4) never for a trial / sample / cancelled / closed event; a moved date reminds again -------------------------------------------------
create temp table _snap as select count(*) as n from public.eve_reminder_outbox;
update public.quotes set event_date = pg_temp.tomorrow() + 1 where id = :Q;
select pg_temp.t('4a the event moved to the day after: nothing at the old time', (public.eve_reminders_tick(pg_temp.at(11)) ->> 'queued') = '0');
create temp table _a4b as select public.eve_reminders_tick(pg_temp.at(10, 1)) as r;
select pg_temp.t('4b ...and at 10:00 the new day before: everyone again (new date = new key)', ((select r from _a4b) ->> 'queued') <> '0'
  and exists (select 1 from public.eve_reminder_outbox o where o.quote_id = :Q and o.event_date = pg_temp.tomorrow() + 1));
update public.quotes set event_date = pg_temp.tomorrow() where id = :Q;
delete from public.eve_reminder_outbox where quote_id = :Q and event_date = pg_temp.tomorrow() + 1;
-- a second event tomorrow for the next checks
update public.quotes set is_demo = true where id = :Q;
create temp table _snap2 as select count(*) as n from public.eve_reminder_outbox;
\o /dev/null
select pg_temp.vreq('07', null, 'new280@example.org', 'Late tent', 1, 'accepted');   -- would be new
\o
select pg_temp.t('4c a sample (demo) event: nothing', (public.eve_reminders_tick(pg_temp.at(19)) ->> 'queued') = '0' and not pg_temp.has('new280@example.org'));
update public.quotes set is_demo = false, status = 'cancelled' where id = :Q;
select pg_temp.t('4d a cancelled event: nothing', (public.eve_reminders_tick(pg_temp.at(19)) ->> 'queued') = '0');
update public.quotes set status = 'confirmed', lifecycle_stage = 'closed' where id = :Q;
select pg_temp.t('4e a closed event: nothing', (public.eve_reminders_tick(pg_temp.at(19)) ->> 'queued') = '0');
update public.quotes set lifecycle_stage = 'planning' where id = :Q;
insert into public.studio_subscriptions (org_id, status, trial_ends_at) values (:A, 'trial', now() + interval '5 days')
  on conflict (org_id) do update set status = 'trial', trial_ends_at = now() + interval '5 days', current_period_end = null;
select pg_temp.t('4f a free-trial studio: nothing leaves Helm', public.trial_send_blocked(:A, :Q, null) and (public.eve_reminders_tick(pg_temp.at(19)) ->> 'queued') = '0'
  and not pg_temp.has('new280@example.org'));
create temp table _a4g as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('4g ...and the claim skips what was queued before the trial (nothing handed out)',
  (select jsonb_array_length(r) = 0 from _a4g)
  and (select count(*) > 0 from public.eve_reminder_outbox o where o.quote_id = :Q and o.status = 'skipped' and o.reason = 'event_or_studio'));
delete from public.studio_subscriptions where org_id = :A;
update public.vendor_requests set status = 'cancelled' where id = 'a0000000-0000-4000-8000-0000000e2807';

-- ---- (5) the claim -------------------------------------------------------------------------------------------------------------------
-- fresh rows for the claim checks (the trial check above skipped the earlier ones)
delete from public.eve_reminder_outbox where quote_id = :Q;
delete from public.eve_reminder_events where quote_id = :Q;
select null from public.eve_reminders_tick(pg_temp.at(10));
create temp table _cl as select x as j from jsonb_array_elements(public.eve_reminder_claim(50, 'email')) x;
select pg_temp.t('5a the e-mail claim hands out every e-mail row once (3 vendor contacts + 2 crew), WhatsApp rows stay',
  (select count(*) = 5 from _cl) and (select count(*) = 0 from _cl where j ->> 'channel' <> 'email')
  and (select jsonb_array_length(public.eve_reminder_claim(50, 'email'))) = 0, (select count(*)::text from _cl));
select pg_temp.t('5b vendor row: event TYPE (not the client title), date, start 18:00, both requests, products + quantities, NO price anywhere',
  (select j ->> 'event' <> 'Rao Wedding' and j ->> 'time' = '18:00' and j ->> 'date' = to_char(pg_temp.tomorrow(), 'FMDD Mon YYYY') and jsonb_array_length(j -> 'items') = 2
      and j -> 'items' -> 0 -> 'lines' @> '[{"name": "Roses", "qty": 200}]' and position('price' in j::text) = 0 and position('25000' in j::text) = 0
      and j -> 'items' -> 0 ->> 'where' = 'Hall B gate' and j -> 'items' -> 0 ->> 'when_time' is not null
     from _cl where lower(j ->> 'to') = 'sri280@example.org'), (select j::text from _cl where lower(j ->> 'to') = 'sri280@example.org'));
select pg_temp.t('5c vendor links: a fresh 64-hex token per request, only its hash stored (a link row for each)',
  (select bool_and((i ->> 'token') ~ '^[0-9a-f]{64}$') from _cl, jsonb_array_elements(j -> 'items') i where j ->> 'audience' = 'vendor')
  and (select count(*) >= 3 from public.vendor_request_links l where l.request_id in ('a0000000-0000-4000-8000-0000000e2801', 'a0000000-0000-4000-8000-0000000e2802', 'a0000000-0000-4000-8000-0000000e2803')));
select pg_temp.t('5d crew row: the event title, their open tasks in start order, which wait for Accept, permanent link with this event',
  (select j ->> 'event' = 'Rao Wedding' and jsonb_array_length(j -> 'tasks') = 2 and j -> 'tasks' -> 0 ->> 'title' = 'Stage lights' and (j -> 'tasks' -> 0 ->> 'pending')::boolean
      and not (j -> 'tasks' -> 1 ->> 'pending')::boolean and j ->> 'link_path' ~ ('^work\.html\?staff=[0-9a-f]{64}&event=' || 'a0000000-0000-4000-8000-00000000da01' || '$')
      and j ->> 'name' = 'Ravi' and position('919000028011' in j::text) = 0
     from _cl where j ->> 'to' = 'ravi280@example.org'), (select j::text from _cl where j ->> 'to' = 'ravi280@example.org'));
select null from public.eve_reminder_mark((select (j ->> 'id')::uuid from _cl where j ->> 'to' = 'ravi280@example.org'), 'sent', 'wamid.TEST1', null);
create temp table _a5e as select o.status, o.sent_at from public.eve_reminder_outbox o where o.recipient = 'ravi280@example.org';
select null from public.eve_reminder_mark((select (j ->> 'id')::uuid from _cl where j ->> 'to' = 'ravi280@example.org'), 'failed', null, 'x');
select null from public.eve_reminder_mark((select (j ->> 'id')::uuid from _cl where j ->> 'to' = 'anu280@example.org'), 'retry', null, 'smtp');
select pg_temp.t('5e mark sent: once; a repeat changes nothing; retry puts a claimed row back',
  (select status = 'sent' and sent_at is not null from _a5e)
  and (select o.status = 'sent' and o.sent_at = (select sent_at from _a5e) and o.wamid = 'wamid.TEST1' from public.eve_reminder_outbox o where o.recipient = 'ravi280@example.org')
  and (select o.status = 'pending' and o.claimed_at is null and o.reason = 'smtp' from public.eve_reminder_outbox o where o.recipient = 'anu280@example.org'));
-- re-checks at send time
update public.event_tasks set status = 'cancelled', cancelled_at = now() where id = 'a0000000-0000-4000-8000-00000f280003';
create temp table _c5f as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('5f Anu task cancelled after the queue: skipped (no_open_tasks), nothing handed out',
  (select jsonb_array_length(r) = 0 from _c5f)
  and (select o.status = 'skipped' and o.reason = 'no_open_tasks' from public.eve_reminder_outbox o where o.recipient = 'anu280@example.org'));
-- WhatsApp rows: switched off -> skipped; then the rest
select null from pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_settings_set(''{"wa_vendors": false}'')::text');
create temp table _wa as select x as j from jsonb_array_elements(public.eve_reminder_claim(50, 'whatsapp')) x;
select pg_temp.t('5g WhatsApp claim: vendor rows skipped once vendors WhatsApp is unticked (switched_off), crew row handed out with the phone',
  (select count(*) = 0 from _wa where j ->> 'audience' = 'vendor') and (select count(*) = 1 from _wa where j ->> 'to' = '919000028011')
  and (select count(*) = 3 from public.eve_reminder_outbox o where o.channel = 'whatsapp' and o.audience = 'vendor' and o.reason = 'switched_off')
  and not exists (select 1 from _wa where j ->> 'to' = '919000028014'),
  (select string_agg(j::text, ' ') from _wa));
insert into public.whatsapp_opt_outs (phone, org_id, opted_out) values ('919000028012', :A, true) on conflict do nothing;
update public.eve_reminder_outbox set status = 'pending', sent_at = null, reason = null, claimed_at = null where recipient = '919000028012';
update public.event_tasks set status = 'accepted', cancelled_at = null where id = 'a0000000-0000-4000-8000-00000f280003';
create temp table _c5h as select public.eve_reminder_claim(50, 'whatsapp') as r;
select pg_temp.t('5h a phone that replied STOP: skipped (opted_out)', (select jsonb_array_length(r) = 0 from _c5h)
  and (select o.reason = 'opted_out' from public.eve_reminder_outbox o where o.recipient = '919000028012'));
update public.eve_reminder_outbox set status = 'pending', sent_at = null, reason = null, claimed_at = null, attempts = 5 where recipient = 'chair280@example.org';
create temp table _c5i as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('5i five tries: failed (too_many_attempts), never handed out again', (select jsonb_array_length(r) = 0 from _c5i)
  and (select o.status = 'failed' and o.reason = 'too_many_attempts' from public.eve_reminder_outbox o where o.recipient = 'chair280@example.org'));
update public.eve_reminder_outbox set status = 'pending', sent_at = null, reason = null, claimed_at = null, attempts = 0 where recipient = 'chair280@example.org';
update public.vendor_requests set status = 'cancelled' where id = 'a0000000-0000-4000-8000-0000000e2803';
create temp table _c5j as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('5j the vendor cancelled after the queue: skipped (vendor_not_confirmed)', (select jsonb_array_length(r) = 0 from _c5j)
  and (select o.reason = 'vendor_not_confirmed' from public.eve_reminder_outbox o where o.recipient = 'chair280@example.org'));
update public.eve_reminder_outbox set status = 'pending', sent_at = null, reason = null, claimed_at = null where recipient = 'asked280@example.org';
update public.quotes set event_date = pg_temp.tomorrow() + 3 where id = :Q;
create temp table _c5k as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('5k the event moved after the queue: skipped (not_tomorrow)', (select jsonb_array_length(r) = 0 from _c5k)
  and (select o.reason = 'not_tomorrow' from public.eve_reminder_outbox o where o.recipient = 'asked280@example.org'));
update public.quotes set event_date = pg_temp.tomorrow() where id = :Q;
update public.eve_reminder_outbox set status = 'pending', sent_at = null, reason = null, claimed_at = null where recipient = 'asked280@example.org';
select null from pg_temp.as_val('a_admin@a.test', 'select public.automation_switch(''eve_reminders'', false)::text');
create temp table _c5l as select public.eve_reminder_claim(50, 'email') as r;
select pg_temp.t('5l the studio switched it off after the queue: skipped (switched_off)', (select jsonb_array_length(r) = 0 from _c5l)
  and (select o.reason = 'switched_off' from public.eve_reminder_outbox o where o.recipient = 'asked280@example.org'));
select pg_temp.t('5m claim / mark / tick: refused for signed-in members and anon; service role may',
  pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_claim(5, ''email'')::text') like '42501%'
  and pg_temp.as_val('anon', 'select public.eve_reminders_tick(null)::text') like '42501%'
  and pg_temp.as_val('service_role', 'select jsonb_typeof(public.eve_reminder_claim(5, ''email''))') = 'ok:array'
  and pg_temp.as_val(null, 'select public.eve_reminder_claim(5, ''sms'')::text') like '22023%');

-- ---- (6) the Day before line + tenant guard ----------------------------------------------------------------------------------------------
select pg_temp.t('6a status: counts per person (sent beats waiting), never an address or a phone',
  pg_temp.as_val('a_admin@a.test', 'select (public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'') -> ''crew'' ->> ''sent'') || ''/'' || (public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'') -> ''crew'' ->> ''people'')') = 'ok:1/2'
  and position('@' in pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'')::text')) = 0
  and position('9190000' in pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'')::text')) = 0,
  pg_temp.as_val('a_admin@a.test', 'select public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'')::text'));
select pg_temp.t('6b status: another studio gets nothing (null), anon refused', pg_temp.as_val('b_admin@b.test', 'select public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'')::text') = 'ok:<null>'
  and pg_temp.as_val('anon', 'select public.eve_reminder_status(''a0000000-0000-4000-8000-00000000da01'')::text') like '42501%');
select pg_temp.t('6c tenant guard: a row naming studio B for a studio A event is refused', (select pg_temp.as_val(null,
  'insert into public.eve_reminder_outbox (org_id, quote_id, event_date, audience, channel, person_key, recipient, dedupe_key) values (''b0000000-0000-4000-8000-000000000001'', ''a0000000-0000-4000-8000-00000000da01'', current_date, ''crew'', ''email'', ''x'', ''x280@example.org'', ''evr460:test'') returning id::text')) not like 'ok:%');
select pg_temp.t('6d bad rows refused by the table: unknown audience / channel, a phone in an e-mail row', pg_temp.as_val(null,
  'insert into public.eve_reminder_outbox (org_id, quote_id, event_date, audience, channel, person_key, recipient, dedupe_key) values (''a0000000-0000-4000-8000-000000000001'', ''a0000000-0000-4000-8000-00000000da01'', current_date, ''crew'', ''email'', ''x'', ''919000028011'', ''evr460:test2'') returning id::text') like '23514%');

select case when not exists (select 1 from _rs where result <> 'PASS') then 'R280-EVE-REMINDERS-0460: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R280-EVE-REMINDERS-0460: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end from _rs;
select name, result from _rs where result <> 'PASS' order by name;
rollback;
