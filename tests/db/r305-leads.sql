-- r305-leads.sql -- 0478: converting a lead touches only that lead, archived leads stay archived, lost leads come back with their event,
-- two clients with one name stay apart, no quote details without Quotes access.
-- Local disposable PG only. Fake data only. Rolled back. (Two sessions converting at once: the row lock is checked by its text.)
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(n serial, name text, result text); grant all on _rs to authenticated; grant usage on sequence _rs_n_seq to authenticated;
create temp table _kv(k text primary key, v uuid); grant all on _kv to authenticated;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  execute 'reset role'; select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs(name, result) values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.id(p_k text) returns uuid language sql as $$ select v from _kv where k = p_k $$;
create or replace function pg_temp.lead(p_k text, p_name text, p_phone text, p_email text, p_type text, p_date date, p_budget numeric, p_status text default 'new') returns void language plpgsql as $$
declare i uuid; begin insert into public.leads(name, phone, email, event_type, event_date, budget, status, source, notes)
  values (p_name, p_phone, p_email, p_type, p_date, p_budget, p_status, 'referral', 'note ' || p_k) returning id into i; insert into _kv values (p_k, i); end $$;
create or replace function pg_temp.row(p_k text) returns text language sql as $$
  select concat_ws('|', name, phone, email, event_type, event_date, budget, status, notes, case when quote_id is null then 'free' else 'linked' end) from public.leads where id = pg_temp.id(p_k) $$;

-- ---- leads-0 / leads-11: Convert
select pg_temp.login('a_admin@a.test');
select pg_temp.lead('A', 'R305 Priya', '+919000000001', null, 'Wedding', '2027-02-10', 900000);
select pg_temp.lead('B', 'R305 Priya', '+918000000002', null, 'Birthday', '2027-05-01', 100000);
select pg_temp.lead('C', 'R305 Mail One', '+919000000003', 'r305.same@example.com', 'Wedding', '2027-03-10', 800000);
select pg_temp.lead('D', 'R305 Mail Two', '+918000000004', 'r305.same@example.com', 'Birthday', '2027-06-01', 50000);
reset role; set local session_replication_role = replica; update public.leads set updated_at = now() + interval '1 minute' where id in (pg_temp.id('B'), pg_temp.id('D')); set local session_replication_role = origin;   -- the other lead is the newer one
create temp table _before as select k, pg_temp.row(k) r from _kv; grant all on _before to authenticated;
select pg_temp.login('a_admin@a.test');
insert into _kv select 'QA', (public.convert_lead_to_quote(pg_temp.id('A'))).id;
insert into _kv select 'QC', (public.convert_lead_to_quote(pg_temp.id('C'))).id;
select pg_temp.res('1 same name: the other client is untouched', pg_temp.row('B') = (select r from _before where k = 'B'), pg_temp.row('B'));
select pg_temp.res('2 same e-mail: the other enquiry is untouched', pg_temp.row('D') = (select r from _before where k = 'D'), pg_temp.row('D'));
select pg_temp.res('3 the converted lead is quoted and tied to its quote, notes kept', (select status = 'quoted' and quote_id = pg_temp.id('QA') and notes = 'note A' and source = 'referral' from public.leads where id = pg_temp.id('A')), pg_temp.row('A'));
select pg_temp.res('4 no extra lead', (select count(*) = 4 from public.leads where name like 'R305 %'));
select pg_temp.res('5 converting again gives the same quote, in full for a planner', (select q.id = pg_temp.id('QA') and q.client ->> 'phone' = '+919000000001' from public.convert_lead_to_quote(pg_temp.id('A')) q));
insert into _kv select 'QB', (public.convert_lead_to_quote(pg_temp.id('B'))).id;
select pg_temp.res('6 the other client can still be converted on its own', pg_temp.id('QB') <> pg_temp.id('QA') and (select budget = 100000 and status = 'quoted' from public.leads where id = pg_temp.id('B')));
select pg_temp.res('7 the marker never outlives the convert', coalesce(current_setting('helm.convert_lead', true), '') = '');
reset role;
select pg_temp.res('8 the lead row is locked while it is converted', (select prosrc ~ 'current_org_id\(\) for update' from pg_proc where oid = 'public.convert_lead_to_quote(uuid)'::regprocedure));
-- a quote typed by hand (no Convert): the existing rule is unchanged (owner question Q-05)
select pg_temp.login('a_admin@a.test'); select pg_temp.lead('H', 'R305 Hand', null, 'r305.hand@example.com', 'Wedding', null, 1000);
reset role;
insert into public.quotes(code, title, client, lifecycle_stage, org_id) select 'R305-H', 'h', '{"name":"R305 Hand","email":"r305.hand@example.com"}', 'quote', org_id from public.leads where id = pg_temp.id('H');
select pg_temp.res('9 a hand-made quote still picks up its lead by e-mail', (select quote_id is not null and status = 'quoted' from public.leads where id = pg_temp.id('H')), pg_temp.row('H'));

-- ---- leads-4: archive + restore
select pg_temp.login('a_admin@a.test');
delete from public.leads where id = pg_temp.id('A');
reset role;
update public.quotes set client = client || '{"guests":"250"}' where id = pg_temp.id('QA');
select pg_temp.res('10 an archived lead does not come back as a bare copy', (select count(*) = 0 from public.leads where quote_id = pg_temp.id('QA')));
select pg_temp.res('11 the audit marker is put back', coalesce(current_setting('helm.audit_via', true), '') = '');
select pg_temp.login('a_admin@a.test');
select public.restore_archived_lead((select id from public.lead_archive where lead_id = pg_temp.id('A') and action = 'deleted'));
select pg_temp.res('12 Restore brings the one lead back with its notes', (select count(*) = 1 and min(notes) = 'note A' from public.leads where quote_id = pg_temp.id('QA')));
reset role;
update public.quotes set client = client || '{"guests":"260"}' where id = pg_temp.id('QA');
select pg_temp.res('13 after Restore the quote updates it again', (select guest_count = 260 from public.leads where id = pg_temp.id('A')));
-- a bare copy made before 0478: Restore refuses in plain words
select pg_temp.login('a_admin@a.test');
delete from public.leads where id = pg_temp.id('A');
insert into public.leads(name, source, quote_id) values ('R305 bare copy', 'quote', pg_temp.id('QA'));
do $$ declare m text := ''; begin
  begin perform public.restore_archived_lead((select id from public.lead_archive where lead_id = pg_temp.id('A') and action = 'deleted' and restored_at is null));
  exception when others then m := sqlstate || ' ' || sqlerrm; end;
  perform pg_temp.res('14 Restore refuses a second lead for one quote', m like '22023 Another lead on the board%' and (select count(*) = 1 from public.leads where quote_id = pg_temp.id('QA')), m);
end $$;
delete from public.leads where name = 'R305 bare copy';
select public.restore_archived_lead((select id from public.lead_archive where lead_id = pg_temp.id('A') and action = 'deleted' and restored_at is null));
select pg_temp.res('15 and works once the copy is archived', (select count(*) = 1 from public.leads where id = pg_temp.id('A')));

-- ---- leads-6: lost
reset role;
update public.quotes set status = 'cancelled' where id = pg_temp.id('QA');
select pg_temp.res('16 cancelled event = lost lead', (select status = 'lost' from public.leads where id = pg_temp.id('A')));
update public.quotes set status = 'quote' where id = pg_temp.id('QA');
select pg_temp.res('17 restored event = the lead is open again', (select status = 'discovery' from public.leads where id = pg_temp.id('A')), pg_temp.row('A'));
update public.leads set status = 'lost' where id = pg_temp.id('A');
update public.quotes set client = client || '{"guests":"270"}' where id = pg_temp.id('QA');
select pg_temp.res('18 a lead set to Lost by hand stays Lost on an ordinary quote edit', (select status = 'lost' from public.leads where id = pg_temp.id('A')));
select pg_temp.login('a_admin@a.test'); select pg_temp.lead('L', 'R305 Return', null, 'r305.back@example.com', 'Wedding', null, 1000, 'lost');
reset role;
insert into public.quotes(code, title, client, lifecycle_stage, org_id) select 'R305-L', 'l', '{"name":"R305 Return","email":"r305.back@example.com"}', 'quote', org_id from public.leads where id = pg_temp.id('L');
select pg_temp.res('19 a lost client with a new quote is open again', (select status = 'quoted' from public.leads where id = pg_temp.id('L')), pg_temp.row('L'));
update public.leads set status = 'won' where id = pg_temp.id('L');
update public.quotes set event_type = 'Birthday' where code = 'R305-L';
select pg_temp.res('20 Won is never taken back by a quote edit', (select status = 'won' from public.leads where id = pg_temp.id('L')));

-- ---- leads-3: client page
select pg_temp.login('a_admin@a.test');
select pg_temp.lead('S1', 'R305 Sunita', null, 'sunita.one@example.com', 'Wedding', null, 1);
select pg_temp.lead('S2', 'R305 Sunita', '+917777777777', 'other.sunita@example.com', 'Birthday', null, 2);
select pg_temp.lead('S3', 'R305 Sunita', null, null, 'Engagement', null, 3);
insert into _kv select 'QS2', (public.convert_lead_to_quote(pg_temp.id('S2'))).id;
select pg_temp.res('21 a different e-mail = a different client', public.client_timeline(pg_temp.id('S1')) #> '{counts}' = '{"leads":2,"events":0}'::jsonb, (public.client_timeline(pg_temp.id('S1')) -> 'counts')::text);
select pg_temp.res('22 the same name with nothing against it is still joined', public.client_timeline(pg_temp.id('S1'))::text like '%' || pg_temp.id('S3')::text || '%' and public.client_timeline(pg_temp.id('S1'))::text not like '%' || pg_temp.id('S2')::text || '%');
select pg_temp.res('23 the other client keeps the event', public.client_timeline(pg_temp.id('S2')) #>> '{counts,events}' = '1');

-- ---- dbsec-0: Sales without Quotes access
reset role;
update public.quotes set pricing = '{"subtotal":590000,"gstPct":0,"total":590000}', approval_token = gen_random_uuid() where id = pg_temp.id('QS2');
insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
  select (select role from public.profiles where email = 'a_staff@a.test'), x.a, x.ok, x.ok, l.org_id, now() from public.leads l, (values ('leads', true), ('quotes', false)) x(a, ok) where l.id = pg_temp.id('S2')
  on conflict (role, area, org_id) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
select pg_temp.login('a_staff@a.test');
select pg_temp.res('24 (setup) leads yes, quotes no', public.has_area('leads', 'edit') and not public.has_area('quotes', 'view') and public.can_create());
select pg_temp.res('25 no price, link or client details come back', (select q.id = pg_temp.id('QS2') and q.code is not null and q.pricing is null and q.approval_token is null and q.client is null from public.convert_lead_to_quote(pg_temp.id('S2')) q));
select pg_temp.res('26 a first convert still works and gives the code', (select q.id is not null and q.code is not null and q.client is null from public.convert_lead_to_quote(pg_temp.id('S3')) q));
reset role;
select pg_temp.res('27 the stored quote keeps everything', (select pricing ->> 'total' = '590000' and approval_token is not null and client ->> 'name' = 'R305 Sunita' from public.quotes where id = pg_temp.id('QS2')) and (select quote_id is not null from public.leads where id = pg_temp.id('S3')));
-- ---- other studio
select pg_temp.login('b_admin@b.test');
do $$ declare m text := ''; begin begin perform public.convert_lead_to_quote(pg_temp.id('S1')); exception when others then m := sqlerrm; end;
  perform pg_temp.res('28 another studio can not convert the lead', m = 'lead not found', m); end $$;
reset role;
select name, result from _rs where result <> 'PASS' order by n;
select case when count(*) = 28 and bool_and(result = 'PASS') then 'R305-LEADS: ALL PASS (28/28)' else 'R305-LEADS: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
