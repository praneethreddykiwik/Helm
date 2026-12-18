-- r305-crew.sql -- R305 (0481): crew, shifts, run-sheet and task fixes from the review of the live site.
-- Proves, acting as the office (signed-in admin) and as the crew link (anon): (1) a changed number / a reactivation / new work gives a working
-- link, the old address stays dead, quietly; (2) deactivated people: staff link, task link, WhatsApp, run-sheet owner, open work list;
-- (3) times + venue on the crew page, never the office note; (4) the night after the event (check-in, Live today, run-sheet order);
-- (5) overlapping shifts wait for the office; (6) cancelled / restored = at most one message per change; (7) my tasks in studio days; (8) wage.
-- Re-applies 0481 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\o /dev/null
\ir ../../supabase/migrations/0481_r305_crew.sql
\ir ../../supabase/migrations/0481_r305_crew.sql
\o
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.t(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: ' || coalesce(p_detail, '') end); end $$;
create or replace function pg_temp.as_val(p_who text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  if p_who = 'anon' then perform auth.login_anon();
  elsif p_who is not null then perform auth.login_as((select id from auth.users where email = p_who)); end if;
  execute p_sql into v;
  perform auth.logout(); execute 'reset role';
  return 'ok:' || coalesce(v, '<null>');
exception when others then
  perform auth.logout(); execute 'reset role';
  return sqlstate || ' ' || sqlerrm;
end $$;
create or replace function pg_temp.office() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', jsonb_build_object('sub', (select id from auth.users where email = 'a_admin@a.test')::text, 'role', 'authenticated')::text, false); end $$;
create or replace function pg_temp.kv(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.kv(text) to anon, authenticated;

-- fixture: the studio clock shows about 02:00 (a fixed-offset zone), EV1 = last evening 19:00 (still running), EV2 / EV3 = in 5 days
select (2 - extract(hour from now() at time zone 'UTC')::int + 36) % 24 - 12 as off \gset
update public.organizations set timezone = case when :off = 0 then 'Etc/GMT' when :off > 0 then 'Etc/GMT-' || :off else 'Etc/GMT+' || abs(:off) end
 where id = 'a0000000-0000-4000-8000-000000000001';
insert into _kv select 'tz', public._r23_tz('a0000000-0000-4000-8000-000000000001');
insert into _kv select 'today', (now() at time zone pg_temp.kv('tz'))::date::text;
delete from public.automation_settings where org_id = 'a0000000-0000-4000-8000-000000000001';
insert into public.quotes (id, code, title, client, status, lifecycle_stage, org_id, event_date, event_time) values
  ('a0000000-0000-4000-8000-0000000e3051', 'R305-1', 'Night wedding', '{"venue":"Lake Hall"}', 'confirmed', 'event_day', 'a0000000-0000-4000-8000-000000000001', pg_temp.kv('today')::date - 1, '19:00'),
  ('a0000000-0000-4000-8000-0000000e3052', 'R305-2', 'Rao wedding', '{"venue":"Sea Hall"}', 'confirmed', 'planning', 'a0000000-0000-4000-8000-000000000001', pg_temp.kv('today')::date + 5, '7:00 PM'),
  ('a0000000-0000-4000-8000-0000000e3053', 'R305-3', 'Iyer party', '{}', 'confirmed', 'planning', 'a0000000-0000-4000-8000-000000000001', pg_temp.kv('today')::date + 5, '7:00 PM');
insert into public.crew_members (id, name, phone, email, org_id, profile_id) values
  ('a0000000-0000-4000-8000-0000000c3051', 'Suresh Rao', '+919800000001', 'suresh305@example.org', 'a0000000-0000-4000-8000-000000000001', null),
  ('a0000000-0000-4000-8000-0000000c3052', 'Meena Das', '+919800000002', 'meena305@example.org', 'a0000000-0000-4000-8000-000000000001', null),
  ('a0000000-0000-4000-8000-0000000c3053', 'Staff Login', '+919800000003', null, 'a0000000-0000-4000-8000-000000000001', (select id from auth.users where email = 'a_staff@a.test'));

-- ---- 1) a new number, a reactivation, new work ---------------------------------------------------------------------------------
create or replace function pg_temp.give(p_q text, p_title text, p_crew text) returns text language sql as $$
  select pg_temp.as_val('a_admin@a.test', format('select public.assign_tasks(%L, ''Decor'', array[%L], %L, (select name from public.crew_members where id = %L), (select phone from public.crew_members where id = %L)) ->> ''work_token''', p_q, p_title, p_crew, p_crew, p_crew)) $$;
insert into _kv select 'l1', substr(pg_temp.give('a0000000-0000-4000-8000-0000000e3052', 'Set up stage', 'a0000000-0000-4000-8000-0000000c3051'), 4);
select pg_temp.t('1a the first link works', pg_temp.as_val('anon', format('select jsonb_array_length(public.worker_get_tasks(%L) -> ''tasks'')', pg_temp.kv('l1'))) = 'ok:1', pg_temp.kv('l1'));
update public.event_tasks set status = 'accepted' where quote_id = 'a0000000-0000-4000-8000-0000000e3052';
-- evidence grants point at the old link: renewing must not touch them
insert into public.task_evidence_grants (work_token, org_id, quote_id, task_id, kind, path, mime)
  select pg_temp.kv('l1')::uuid, 'a0000000-0000-4000-8000-000000000001', quote_id, id, 'proof_photo', 'a0000000-0000-4000-8000-000000000001/x.jpg', 'image/jpeg' from public.event_tasks where quote_id = 'a0000000-0000-4000-8000-0000000e3052' limit 1;
update public.staff_email_outbox set status = 'sent', sent_at = now() where sent_at is null;
delete from public.staff_update_outbox; delete from public.assign_notify_outbox;
select pg_temp.office();
update public.crew_members set phone = '+919811111111' where id = 'a0000000-0000-4000-8000-0000000c3051';
select set_config('request.jwt.claims', '', false);
select pg_temp.t('1b the open task carries the new number, its status stays', (select bool_and(assignee_phone = '+919811111111' and status = 'accepted') from public.event_tasks where quote_id = 'a0000000-0000-4000-8000-0000000e3052'));
insert into _kv select 'l2', token::text from public.work_tokens where quote_id = 'a0000000-0000-4000-8000-0000000e3052' and phone = '+919811111111' and revoked_at is null;
select pg_temp.t('1c a new link for the new number works, the old one is dead', pg_temp.as_val('anon', format('select jsonb_array_length(public.worker_get_tasks(%L) -> ''tasks'')', pg_temp.kv('l2'))) = 'ok:1'
  and pg_temp.as_val('anon', format('select public.worker_get_tasks(%L)::text', pg_temp.kv('l1'))) like '%revoked%');
select pg_temp.t('1d quiet: no message of any kind for a corrected number', (select count(*) from public.staff_email_outbox where sent_at is null and quote_id = 'a0000000-0000-4000-8000-0000000e3052') = 0
  and (select count(*) from public.staff_update_outbox) = 0 and (select count(*) from public.assign_notify_outbox) = 0);
select pg_temp.office();
update public.crew_members set active = false where id = 'a0000000-0000-4000-8000-0000000c3051';
select set_config('request.jwt.claims', '', false);
select pg_temp.t('1e switched off: the link stops, and giving work by hand does not bring it back', pg_temp.as_val('anon', format('select public.worker_get_tasks(%L)::text', pg_temp.kv('l2'))) like '%revoked%'
  and public._r481_live_link('a0000000-0000-4000-8000-0000000e3052', 'a0000000-0000-4000-8000-000000000001', '+919811111111', null)::text = pg_temp.kv('l2'));
select pg_temp.office();
update public.crew_members set active = true where id = 'a0000000-0000-4000-8000-0000000c3051';
select set_config('request.jwt.claims', '', false);
insert into _kv select 'l3', token::text from public.work_tokens where quote_id = 'a0000000-0000-4000-8000-0000000e3052' and phone = '+919811111111' and revoked_at is null;
select pg_temp.t('1f switched on again: another new link, the two old ones stay dead', pg_temp.kv('l3') not in (pg_temp.kv('l1'), pg_temp.kv('l2'))
  and pg_temp.as_val('anon', format('select jsonb_array_length(public.worker_get_tasks(%L) -> ''tasks'')', pg_temp.kv('l3'))) = 'ok:1'
  and pg_temp.as_val('anon', format('select public.worker_get_tasks(%L)::text', pg_temp.kv('l2'))) like '%revoked%');
-- the admin turns the link off by hand: reading the staff link does not undo it, giving new work does
update public.work_tokens set revoked_at = now() where token::text = pg_temp.kv('l3');
insert into _kv select 's1', substr(pg_temp.as_val('a_admin@a.test', $q$select public.staff_link_get('a0000000-0000-4000-8000-0000000c3051') ->> 'path'$q$), length('ok:work.html?staff=') + 1);
select pg_temp.t('1g reading the staff link never undoes a switched-off link', pg_temp.as_val('anon', format('select coalesce(public.staff_link_view(%L) #>> ''{events,0,link}'', ''none'')', pg_temp.kv('s1'))) = 'ok:none');
insert into _kv select 'l4', substr(pg_temp.give('a0000000-0000-4000-8000-0000000e3052', 'Flowers', 'a0000000-0000-4000-8000-0000000c3051'), 4);
select pg_temp.t('1h new work = a working link with every open task', pg_temp.kv('l4') <> pg_temp.kv('l3') and pg_temp.as_val('anon', format('select jsonb_array_length(public.worker_get_tasks(%L) -> ''tasks'')', pg_temp.kv('l4'))) = 'ok:2', pg_temp.kv('l4'));
select pg_temp.t('1i the same link again for more work (normal case)', substr(pg_temp.give('a0000000-0000-4000-8000-0000000e3052', 'Lights', 'a0000000-0000-4000-8000-0000000c3051'), 4) = pg_temp.kv('l4'));
select pg_temp.t('1j the staff link opens it, the office list has only the working one', pg_temp.as_val('anon', format('select public.staff_link_view(%L) #>> ''{events,0,link}''', pg_temp.kv('s1'))) = 'ok:' || pg_temp.kv('l4')
  and pg_temp.as_val('a_admin@a.test', $q$select string_agg(token::text, ',') from public.work_links_for_event('a0000000-0000-4000-8000-0000000e3052')$q$) = 'ok:' || pg_temp.kv('l4'));
select pg_temp.t('1k no link row was lost', (select count(*) from public.work_tokens where quote_id = 'a0000000-0000-4000-8000-0000000e3052') = 4 and (select count(*) from public.task_evidence_grants where work_token::text = pg_temp.kv('l1')) = 1);

-- ---- 3) time, place, no office note ---------------------------------------------------------------------------------------------
update public.event_tasks set planned_start = (event_date + time '18:00') at time zone pg_temp.kv('tz'), planned_end = (event_date + time '23:30') at time zone pg_temp.kv('tz'), note = 'SECRET client owes money'
  from public.quotes q where q.id = event_tasks.quote_id and event_tasks.title = 'Flowers' and q.code = 'R305-2';
insert into _kv select 'w', substr(pg_temp.as_val('anon', format('select public.worker_get_tasks(%L)::text', pg_temp.kv('l4'))), 4);
select pg_temp.t('3a start, end, day and venue are in the answer', (select bool_or(x ->> 'start' = '6:00 PM' and x ->> 'end' = '11:30 PM' and x ->> 'day' is not null) from jsonb_array_elements(pg_temp.kv('w')::jsonb -> 'tasks') x)
  and pg_temp.kv('w')::jsonb #>> '{event,venue}' = 'Sea Hall', pg_temp.kv('w'));
select pg_temp.t('3b the office note is not', pg_temp.kv('w') not like '%SECRET%');

-- ---- 4) the night after the event -----------------------------------------------------------------------------------------------
select set_config('request.jwt.claims', '', false);
insert into public.event_tasks (quote_id, org_id, category, title, crew_id, assignee_name, assignee_phone, status, planned_start, planned_end)
  select id, org_id, 'Teardown', 'Pack up stage', 'a0000000-0000-4000-8000-0000000c3052', 'Meena Das', '+919800000002', 'accepted',
         (event_date + time '23:45') at time zone pg_temp.kv('tz'), (event_date + 1 + time '04:00') at time zone pg_temp.kv('tz') from public.quotes where code = 'R305-1';
insert into public.work_tokens (token, quote_id, phone, name, org_id) values ('a0000000-0000-4000-8000-0000000f3051', 'a0000000-0000-4000-8000-0000000e3051', '+919800000002', 'Meena Das', 'a0000000-0000-4000-8000-000000000001');
select pg_temp.t('4a after midnight the page offers check-in for the event day', pg_temp.as_val('anon', $q$select (h #>> '{checkin,today_ok}') || ' ' || (h #>> '{checkin,day}') from public.crew_link_home('a0000000-0000-4000-8000-0000000f3051') h$q$)
  = 'ok:true ' || (pg_temp.kv('today')::date - 1)::text);
select pg_temp.t('4b and the server takes it', pg_temp.as_val('anon', $q$select public.crew_check('a0000000-0000-4000-8000-0000000f3051', 'in') ->> 'ok'$q$) = 'ok:true');
select pg_temp.t('4c saved on the event day, late counted from their own start', (select work_day = pg_temp.kv('today')::date - 1 and late_min between 120 and 200 from public.crew_checkins where crew_id = 'a0000000-0000-4000-8000-0000000c3052'),
  (select work_day::text || ' ' || coalesce(late_min, -1) from public.crew_checkins where crew_id = 'a0000000-0000-4000-8000-0000000c3052'));
select pg_temp.t('4d a second press is the same check-in', pg_temp.as_val('anon', $q$select public.crew_check('a0000000-0000-4000-8000-0000000f3051', 'in') ->> 'already'$q$) = 'ok:true' and (select count(*) = 1 from public.crew_checkins where crew_id = 'a0000000-0000-4000-8000-0000000c3052'));
select pg_temp.t('4e an event in 5 days still opens on its day', pg_temp.as_val('anon', format('select public.crew_check(%L, ''in'')::text', pg_temp.kv('l4'))) like '%opens on the event day%');
select pg_temp.t('4f Live today keeps the running event with its check-in', pg_temp.as_val('a_admin@a.test', $q$select (x ->> 'is_today') || ' ' || (x ->> 'checked_in') from jsonb_array_elements(public.live_events_today(24) -> 'events') x where x ->> 'code' = 'R305-1'$q$) = 'ok:true 1');
-- review: a check-in forgotten on an earlier day must not hide the finished record of this work day
insert into public.crew_checkins (org_id, quote_id, crew_id, work_day, check_in_at) values ('a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3051', 'a0000000-0000-4000-8000-0000000c3052', pg_temp.kv('today')::date - 2, now() - interval '30 hours');
select pg_temp.as_val('anon', $q$select public.crew_check('a0000000-0000-4000-8000-0000000f3051', 'out')::text$q$) as x \gset
select pg_temp.t('4h checked in and out today: recorded, although an older check-out is missing', pg_temp.as_val('anon', $q$select (h #>> '{checkin,work_day}') || ' ' || (h #>> '{checkin,check_out}' is not null) from public.crew_link_home('a0000000-0000-4000-8000-0000000f3051') h$q$)
  = 'ok:' || (pg_temp.kv('today')::date - 1)::text || ' true', pg_temp.as_val('anon', $q$select (public.crew_link_home('a0000000-0000-4000-8000-0000000f3051') -> 'checkin')::text$q$));
insert into public.run_sheet_items (quote_id, org_id, title, start_time) values ('a0000000-0000-4000-8000-0000000e3053', 'a0000000-0000-4000-8000-000000000001', 'Vidaai night', '00:45');
select pg_temp.t('4i the event day (floor plan lock) starts 1 hour before the guests, not the night before', public._r441_auto_at('a0000000-0000-4000-8000-0000000e3053') = (pg_temp.kv('today')::date + 5 + time '18:00') at time zone pg_temp.kv('tz'), public._r441_auto_at('a0000000-0000-4000-8000-0000000e3053')::text);
update public.organizations set timezone = case when pg_temp.kv('tz') = 'Etc/GMT' then 'Etc/GMT-8' else pg_temp.kv('tz') end where id = 'a0000000-0000-4000-8000-000000000001';
select pg_temp.t('4g line rule: evening event only, before 6 only', public._r481_next_day('7:00 PM', '00:45') = 1 and public._r481_next_day('19:00', '05:59') = 1 and public._r481_next_day('19:00', '06:00') = 0
  and public._r481_next_day('9:00 AM', '04:30') = 0 and public._r481_next_day(null, '00:45') = 0 and public._r481_next_day('evening', '00:45') = 0 and public._r481_next_day('19:00', null) = 0);
update public.organizations set timezone = pg_temp.kv('tz') where id = 'a0000000-0000-4000-8000-000000000001';

-- ---- 5) two shifts at the same hours --------------------------------------------------------------------------------------------
insert into public.open_shifts (id, org_id, quote_id, title, shift_date, start_time, end_time, wage, needed, claim_mode) values
  ('a0000000-0000-4000-8000-000000053051', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3052', 'Waiter', pg_temp.kv('today')::date + 5, '18:00', '23:30', 1800, 2, 'first_come'),
  ('a0000000-0000-4000-8000-000000053052', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3053', 'Waiter', pg_temp.kv('today')::date + 5, '18:00', '23:30', 1800, 2, 'first_come'),
  ('a0000000-0000-4000-8000-000000053053', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3053', 'Cleaner', pg_temp.kv('today')::date + 5, '23:30', '02:00', null, 2, 'first_come');
select pg_temp.t('5a the first shift is theirs at once (normal case)', pg_temp.as_val('anon', $q$select (c ->> 'status') || coalesce(c ->> 'clash', '-') from public.crew_claim_shift('a0000000-0000-4000-8000-0000000f3051', 'a0000000-0000-4000-8000-000000053051') c$q$) = 'ok:approved-',
  pg_temp.as_val('anon', $q$select public.crew_claim_shift('a0000000-0000-4000-8000-0000000f3051', 'a0000000-0000-4000-8000-000000053051')::text$q$));
insert into _kv select 'c2', pg_temp.as_val('anon', $q$select public.crew_claim_shift('a0000000-0000-4000-8000-0000000f3051', 'a0000000-0000-4000-8000-000000053052')::text$q$);
select pg_temp.t('5b the second at the same hours waits for the office, times only', pg_temp.kv('c2') like '%"pending"%' and pg_temp.kv('c2') like '%18:00%' and pg_temp.kv('c2') not like '%R305%' and pg_temp.kv('c2') not like '%Rao%', pg_temp.kv('c2'));
select pg_temp.t('5c one that starts when the other ends is no clash', pg_temp.as_val('anon', $q$select public.crew_claim_shift('a0000000-0000-4000-8000-0000000f3051', 'a0000000-0000-4000-8000-000000053053') ->> 'status'$q$) = 'ok:approved');
select pg_temp.t('5d the office sees why', pg_temp.as_val('a_admin@a.test', $q$select x #>> '{claims,0,clash,code}' from jsonb_array_elements(public.open_shifts_for_event('a0000000-0000-4000-8000-0000000e3053') -> 'shifts') x where x ->> 'title' = 'Waiter'$q$) = 'ok:R305-2');

-- ---- 6) cancelled, then back on -------------------------------------------------------------------------------------------------
create or replace function pg_temp.st(p text) returns void language plpgsql as $$
begin perform pg_temp.office(); update public.quotes set status = p where code = 'R305-2'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.wait() returns text language sql as $$ select coalesce(string_agg(u.recipient || '=' || (u.changes ->> 0) || case when u.cancelled then '!' else '' end, ';' order by u.recipient), '')
  from public.staff_update_outbox u join public.quotes q on q.id = u.quote_id and q.code = 'R305-2' where u.status = 'pending' and u.sent_at is null $$;
update public.staff_email_outbox set status = 'sent', sent_at = now() where sent_at is null;
update public.event_tasks set status = 'cancelled' where quote_id = 'a0000000-0000-4000-8000-0000000e3052' and crew_id = 'a0000000-0000-4000-8000-0000000c3052';
delete from public.staff_update_outbox;
select pg_temp.st('cancelled');
select pg_temp.t('6a cancelled: one waiting notice', pg_temp.wait() = 'suresh305@example.org=The event has been cancelled - your tasks for it are off!', pg_temp.wait());
select pg_temp.st('confirmed'); select pg_temp.st('cancelled'); select pg_temp.st('confirmed');
select pg_temp.t('6b back on before it left (twice): nothing is sent', pg_temp.wait() = '', pg_temp.wait());
select pg_temp.st('cancelled');
update public.staff_update_outbox set not_before = now() where status = 'pending';
insert into _kv select 'cl', public.staff_update_claim(25)::text;
update public.staff_update_outbox set status = 'sent', sent_at = now() where status = 'pending' and claimed_at is not null;
select pg_temp.t('6c a real cancellation is sent', pg_temp.kv('cl') like '%tasks for it are off%', pg_temp.kv('cl'));
select pg_temp.st('confirmed');
select pg_temp.t('6d after it left, back on is told once', pg_temp.wait() = 'suresh305@example.org=The event is back on - your tasks for it are on again', pg_temp.wait());
select pg_temp.st('cancelled');
select pg_temp.t('6e off again before that left: they already know, nothing waits', pg_temp.wait() = '', pg_temp.wait());
select pg_temp.st('confirmed');
update public.staff_update_outbox set not_before = now() where status = 'pending';
insert into _kv select 'cl2', public.staff_update_claim(25)::text;
select pg_temp.t('6f the sender gets the good news with their tasks', pg_temp.kv('cl2') like '%back on%' and pg_temp.kv('cl2') like '%Flowers%' and pg_temp.kv('cl2') not like '%tasks for it are off%', pg_temp.kv('cl2'));
delete from public.staff_update_outbox;
insert into public.staff_update_outbox (org_id, quote_id, crew_id, phone, recipient, name, changes, change_count, cancelled, not_before)
  values ('a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3052', 'a0000000-0000-4000-8000-0000000c3051', null, 'suresh305@example.org', 'Suresh', '["The event has been cancelled - your tasks for it are off"]', 1, true, now());
insert into _kv select 'cl3', public.staff_update_claim(25)::text;
select pg_temp.t('6g a cancellation notice of a live event never leaves', pg_temp.kv('cl3') = '[]' and (select reason from public.staff_update_outbox limit 1) = 'event_back_on', (select to_jsonb(u)::text from public.staff_update_outbox u limit 1));
delete from public.staff_update_outbox;
select pg_temp.office(); update public.quotes set event_time = '8:00 PM' where code = 'R305-2'; select set_config('request.jwt.claims', '', false);
select pg_temp.t('6h an ordinary change is told as before', pg_temp.wait() like '%Event time changed from 7:00 PM to 8:00 PM', pg_temp.wait());

delete from public.staff_update_outbox;
insert into public.staff_update_outbox (org_id, quote_id, crew_id, recipient, name, changes, change_count, cancelled, status, sent_at) select 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-0000000e3052', 'a0000000-0000-4000-8000-0000000c3051', 'suresh305@example.org', 'Suresh', x.c::jsonb, 1, x.o, 'sent', now() - x.a
  from (values ('["The event has been cancelled - your tasks for it are off"]', true, interval '9 days'), ('["Event time changed from 6:00 PM to 7:00 PM"]', false, interval '2 days')) x(c, o, a);
select pg_temp.st('cancelled');
select pg_temp.t('6j cancelled and restored before this file, then worked with again: a new cancellation is told', pg_temp.wait() like '%tasks for it are off!', pg_temp.wait());
select pg_temp.st('confirmed'); delete from public.staff_update_outbox;

-- the real Cancel and Restore buttons
create or replace function pg_temp.rpc(p text) returns text language sql as $$ select pg_temp.as_val('a_admin@a.test', format('select public.%I(%L, ''Client changed their mind'')::text', p, 'a0000000-0000-4000-8000-0000000e3052')) $$;
insert into _kv select 'ce', pg_temp.rpc('cancel_event');
update public.staff_update_outbox set status = 'sent', sent_at = now() where status = 'pending';
insert into _kv select 're', pg_temp.rpc('restore_event');
select pg_temp.t('6k the Cancel and Restore buttons: told once each', (select count(*) from public.staff_update_outbox) = 2 and pg_temp.wait() = 'suresh305@example.org=The event is back on - your tasks for it are on again', pg_temp.kv('ce') || pg_temp.kv('re') || pg_temp.wait());

-- ---- 7) my tasks in studio days -------------------------------------------------------------------------------------------------
update public.organizations set timezone = 'Asia/Kolkata' where id = 'a0000000-0000-4000-8000-000000000001';
insert into _kv select 'ist', (now() at time zone 'Asia/Kolkata')::date::text;
insert into public.event_tasks (quote_id, org_id, category, title, crew_id, assignee_name, assignee_phone, status, planned_start)
  select 'a0000000-0000-4000-8000-0000000e3053', 'a0000000-0000-4000-8000-000000000001', 'Ops', x.t, 'a0000000-0000-4000-8000-0000000c3053', 'Staff Login', '+919800000003', 'assigned', (pg_temp.kv('ist')::date + x.d + x.h) at time zone 'Asia/Kolkata'
    from (values ('D-1 23:59', -1, time '23:59'), ('D 00:00', 0, time '00:00'), ('D 23:59', 0, time '23:59'), ('D+1 00:00', 1, time '00:00')) x(t, d, h);
select pg_temp.t('7a overdue / today / upcoming follow India days at any hour', pg_temp.as_val('a_staff@a.test', $q$select (select string_agg(x ->> 'title', ',') from jsonb_array_elements(m -> 'overdue') x where x ->> 'title' like 'D%') || '|' || (select string_agg(x ->> 'title', ',') from jsonb_array_elements(m -> 'today') x where x ->> 'title' like 'D%') || '|' || (select string_agg(x ->> 'title', ',') from jsonb_array_elements(m -> 'upcoming') x where x ->> 'title' like 'D%') from public.my_tasks() m$q$)
  = 'ok:D-1 23:59|D 00:00,D 23:59|D+1 00:00', pg_temp.as_val('a_staff@a.test', 'select public.my_tasks()::text'));

-- ---- 2) deactivated people ------------------------------------------------------------------------------------------------------
insert into public.run_sheet_items (quote_id, org_id, title, start_time, owner, owner_kind, owner_user_id, remind, remind_offsets)
  select 'a0000000-0000-4000-8000-0000000e3053', 'a0000000-0000-4000-8000-000000000001', 'Cake cutting', '20:00', 'Staff Login', 'user', id, true, '{0}' from auth.users where email = 'a_staff@a.test';
insert into _kv select 's3', substr(pg_temp.as_val('a_admin@a.test', $q$select public.staff_link_get('a0000000-0000-4000-8000-0000000c3053') ->> 'path'$q$), length('ok:work.html?staff=') + 1);
select pg_temp.t('2a active: the staff link works and they can own a run-sheet line', pg_temp.as_val('anon', format('select public.staff_link_view(%L) ->> ''ok''', pg_temp.kv('s3'))) = 'ok:true'
  and pg_temp.as_val('a_admin@a.test', 'select public.runsheet_team_options()::text') like '%' || (select id::text from auth.users where email = 'a_staff@a.test') || '%');
insert into public.team_member_status (user_id, org_id, status) select id, 'a0000000-0000-4000-8000-000000000001', 'deactivated' from auth.users where email = 'a_staff@a.test'
  on conflict (user_id, org_id) do update set status = 'deactivated';
delete from public.work_tokens where phone = '+919800000003';
select pg_temp.t('2b already deactivated before this file: the link is refused, no new task link is made', pg_temp.as_val('anon', format('select public.staff_link_view(%L) ->> ''ok''', pg_temp.kv('s3'))) = 'ok:false'
  and (public._r370_staff_of_link(pg_temp.kv('s3'))).id is null and (select count(*) = 0 from public.work_tokens where quote_id = 'a0000000-0000-4000-8000-0000000e3053' and phone = '+919800000003'), (select count(*)::text from public.work_tokens where phone = '+919800000003'));
select pg_temp.office();
select public._r283_do_deactivate('a0000000-0000-4000-8000-000000000001', (select id from auth.users where email = 'a_staff@a.test'), 'left', null) is not null as x \gset
select set_config('request.jwt.claims', '', false);
select pg_temp.t('2c deactivating marks the staff link itself as stopped', (select revoked_at is not null from public.staff_links where token = pg_temp.kv('s3')));
select pg_temp.t('2d not offered as a run-sheet owner', pg_temp.as_val('a_admin@a.test', 'select public.runsheet_team_options()::text') not like '%' || (select id::text from auth.users where email = 'a_staff@a.test') || '%');
select pg_temp.t('2e their run-sheet line is in the open work list', pg_temp.as_val('a_admin@a.test', format('select public.team_member_open_work(%L) #>> ''{runsheet,0,title}''', (select id from auth.users where email = 'a_staff@a.test'))) = 'ok:Cake cutting');
insert into public.task_wa_outbox (org_id, quote_id, task_id, kind, slot, phone, template, params, slot_key, due_at)
  select t.org_id, t.quote_id, t.id, k.kind, '5', k.phone, 'x', '[]', t.id::text || '|' || extract(epoch from t.planned_start)::bigint::text || '|' || k.kind, now()
    from public.event_tasks t, (values ('reminder', '919800000003'), ('office_alert', '919822222222')) k(kind, phone) where t.title = 'D 23:59';
insert into _kv select 'wa', public.task_wa_claim(50)::text;
select pg_temp.t('2f no WhatsApp reminder to the person, the office alert still goes', (select reason from public.task_wa_outbox where phone = '919800000003') = 'deactivated' and pg_temp.kv('wa') like '%919822222222%' and pg_temp.kv('wa') not like '%919800000003%', pg_temp.kv('wa'));

-- ---- 6b) the run-sheet reminder job: the night line fires now, the manager hears about the switched-off owner ---------------------
update public.organizations set timezone = pg_temp.kv('tz') where id = 'a0000000-0000-4000-8000-000000000001';
insert into public.automation_settings (org_id) values ('a0000000-0000-4000-8000-000000000001') on conflict do nothing;
update public.automation_settings set runsheet_enabled = true where org_id = 'a0000000-0000-4000-8000-000000000001';
insert into public.run_sheet_items (id, quote_id, org_id, title, start_time, owner, owner_kind, owner_user_id, remind, remind_offsets)
  select x.id::uuid, q.id, q.org_id, x.t, (date_trunc('minute', now()) at time zone pg_temp.kv('tz'))::time, 'P', 'user', u.id, true, '{0}'
    from public.quotes q, auth.users u, (values ('a0000000-0000-4000-8000-000000073051', 'Vidaai', 'a_admin@a.test'), ('a0000000-0000-4000-8000-000000073052', 'Pack up', 'a_staff@a.test')) x(id, t, e)
   where q.code = 'R305-1' and u.email = x.e;
select public.runsheet_reminders_tick() is not null as x \gset
select pg_temp.t('6i the line after midnight reminds in the night after the event', (select count(*) >= 1 from public.runsheet_reminder_sends where item_id = 'a0000000-0000-4000-8000-000000073051' and channel = 'bell' and recipient = (select id::text from auth.users where email = 'a_admin@a.test')));
select pg_temp.t('2g a switched-off owner: the manager or admins get the bell, nothing to the person', (select count(*) = 1 from public.runsheet_reminder_sends where item_id = 'a0000000-0000-4000-8000-000000073052')
  and (select count(*) = 1 from public.notifications where detail ->> 'source' = '0481' and detail ->> 'label' like '%Pack up%' and detail -> 'notify' ? (select id::text from auth.users where email = 'a_admin@a.test')
        and not detail -> 'notify' ? (select id::text from auth.users where email = 'a_staff@a.test')), (select string_agg(detail::text, ' ') from public.notifications where detail ->> 'source' = '0481'));

-- ---- 8) the wage ----------------------------------------------------------------------------------------------------------------
select pg_temp.t('8 the wage is not readable from the table, the rest is', pg_temp.as_val('a_admin@a.test', 'select max(wage)::text from public.open_shifts') like '42501%'
  and pg_temp.as_val('a_admin@a.test', $q$select count(*)::text from (select id, title, needed from public.open_shifts where title = 'Waiter') x$q$) = 'ok:2'
  and pg_temp.as_val('a_admin@a.test', $q$select x ->> 'wage' from jsonb_array_elements(public.open_shifts_for_event('a0000000-0000-4000-8000-0000000e3052') -> 'shifts') x limit 1$q$) like 'ok:1800%');
select pg_temp.t('9 another studio sees none of it', pg_temp.as_val('b_admin@b.test', $q$select count(*)::text from public.open_shifts where title = 'Waiter'$q$) = 'ok:0'
  and pg_temp.as_val('b_admin@b.test', $q$select count(*)::text from public.work_links_for_event('a0000000-0000-4000-8000-0000000e3052')$q$) = 'ok:0');
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 47 and bool_and(result = 'PASS') then 'R305-CREW-0481: ALL PASS (47/47)' else 'R305-CREW-0481: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
