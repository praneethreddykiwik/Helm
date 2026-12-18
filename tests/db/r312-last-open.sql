-- r312-last-open.sql -- R312 (0492): (1) security / plan e-mails go to the CURRENT sign-in e-mail of someone who changed it
-- before 0484 (the profiles copy still holds the old one; nothing stored is changed); (2) Assign and send tasks off also
-- stops direct task writes (0486) and work links have no write right for a signed-in person. Admins keep working.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  execute 'reset role'; select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to authenticated;
-- a direct write as the signed-in person: 'ok' or the error code
create or replace function pg_temp.task_ins(p_title text) returns text language plpgsql as $$
begin insert into public.event_tasks(quote_id, category, title, assignee_name, assignee_phone) values ('a0000000-0000-4000-8000-00000000da01', 'R312', p_title, 'R312 crew', '919812300001'); return 'ok';
exception when others then return sqlstate; end $$;
create or replace function pg_temp.task_upd(p_title text) returns text language plpgsql as $$
declare n int; begin update public.event_tasks set assignee_name = 'R312 other' where title = p_title; get diagnostics n = row_count; return 'ok:' || n;
exception when others then return sqlstate; end $$;
create or replace function pg_temp.link_ins() returns text language plpgsql as $$
begin insert into public.work_tokens(quote_id, phone, name) values ('a0000000-0000-4000-8000-00000000da01', '919812300009', 'R312'); return 'ok';
exception when others then return sqlstate; end $$;
grant execute on function pg_temp.task_ins(text) to authenticated; grant execute on function pg_temp.task_upd(text) to authenticated; grant execute on function pg_temp.link_ins() to authenticated;

-- ---- 1) e-mails follow the sign-in address ----
-- a_admin changed the sign-in e-mail BEFORE 0484: the login has the new address, the profiles copy still the old one
alter table auth.users disable trigger zz_r305_login_email;
update auth.users set email = 'r312.new@a-studio.in' where email = 'a_admin@a.test';
alter table auth.users enable trigger zz_r305_login_email;
select pg_temp.res('0 fixture: profiles copy still has the old address', (select p.email = 'a_admin@a.test' from public.profiles p join auth.users u on u.id = p.id where u.email = 'r312.new@a-studio.in'));
insert into public.studio_security_events(org_id, kind, detail) values ('a0000000-0000-4000-8000-000000000001', 'payment_details_changed', '{"by":"R312"}'::jsonb);
select pg_temp.res('1 payment-details alert goes to the new sign-in address, never the old one',
  (select (m -> 'to') ? 'r312.new@a-studio.in' and not ((m -> 'to') ? 'a_admin@a.test')
     from (select public._r285_mail(e.id) m from public.studio_security_events e where e.detail ->> 'by' = 'R312') x),
  (select public._r285_mail(e.id)::text from public.studio_security_events e where e.detail ->> 'by' = 'R312'));
select pg_temp.res('2 plan notice goes to the new sign-in address, never the old one',
  (select (m -> 'to') ? 'r312.new@a-studio.in' and not ((m -> 'to') ? 'a_admin@a.test') from (select public._r120_plan_mail('a0000000-0000-4000-8000-000000000001', '{}'::jsonb) m) x),
  (select public._r120_plan_mail('a0000000-0000-4000-8000-000000000001', '{}'::jsonb)::text));
select pg_temp.res('3 normal case: someone who never changed keeps their address (studio B)',
  (select (m -> 'to') = '["b_admin@b.test"]'::jsonb from (select public._r120_plan_mail('b0000000-0000-4000-8000-000000000001', '{}'::jsonb) m) x),
  (select public._r120_plan_mail('b0000000-0000-4000-8000-000000000001', '{}'::jsonb)::text));
select pg_temp.res('4 nothing stored was changed (the profiles copy is untouched)', (select count(*) = 1 from public.profiles where email = 'a_admin@a.test'));
insert into public.email_optouts(org_key, email_lc, opted_out) values (public._eu165_key(null), public._eu165_norm('r312.new@a-studio.in'), true);
select pg_temp.res('5 the new address unsubscribed -> no e-mail to it, still never to the old one',
  (select (m -> 'to') = '[]'::jsonb from (select public._r120_plan_mail('a0000000-0000-4000-8000-000000000001', '{}'::jsonb) m) x),
  (select public._r120_plan_mail('a0000000-0000-4000-8000-000000000001', '{}'::jsonb)::text));

-- ---- 2) Assign and send tasks off cannot be bypassed (0486 + table rights; nothing new in 0492) ----
insert into public.role_access(org_id, role, area, can_view, can_edit) values
  ('a0000000-0000-4000-8000-000000000001', 'sales', 'staff', true, true), ('a0000000-0000-4000-8000-000000000001', 'sales', 'tasks', false, false)
  on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
insert into public.event_tasks(quote_id, category, title, org_id) values ('a0000000-0000-4000-8000-00000000da01', 'R312', 'R312 kept', 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_staff@a.test');
select pg_temp.res('6 Staff change on, Assign and send tasks off: a direct new task is refused', pg_temp.task_ins('R312 t1') = '42501', pg_temp.task_ins('R312 t1'));
select pg_temp.res('7 ... reassigning a task directly is refused', pg_temp.task_upd('R312 kept') = '42501', pg_temp.task_upd('R312 kept'));
select pg_temp.res('8 ... and a work link can not be written at all (no table right)', pg_temp.link_ins() = '42501', pg_temp.link_ins());
reset role;
update public.role_access set can_view = true, can_edit = true where org_id = 'a0000000-0000-4000-8000-000000000001' and role = 'sales' and area = 'tasks';
select pg_temp.login('a_staff@a.test');
select pg_temp.res('9 the switch on: the same task writes work', pg_temp.task_ins('R312 t2') = 'ok' and pg_temp.task_upd('R312 kept') = 'ok:1');
select pg_temp.login('r312.new@a-studio.in');
select pg_temp.res('10 an admin keeps working', pg_temp.task_ins('R312 t3') = 'ok');
select pg_temp.login('b_admin@b.test');
select pg_temp.res('11 another studio can not change this studio task', pg_temp.task_upd('R312 kept') = 'ok:0');
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 12 and bool_and(result = 'PASS') then 'R312-LAST-OPEN: ALL PASS (12/12)' else 'R312-LAST-OPEN: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
