-- r303-lead-pick.sql -- R303: "Fill from a lead" on the quote flow (store-api.js leads.linkQuote / unlinkQuote, flow.html saveClient).
-- No SQL was added: this proves the existing rules (row security + sync_quote_to_lead) do the right thing with the page's own
-- statements, run as a signed-in person. One client never becomes two leads; a linked lead is never taken; a wrong pick is let go.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v uuid); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  execute 'reset role'; select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.id(p_k text) returns uuid language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.res(text, boolean, text) to authenticated; grant execute on function pg_temp.id(text) to authenticated;
-- the page's own two statements
create or replace function pg_temp.link(p_lead uuid, p_quote uuid) returns int language plpgsql as $$
declare n int; begin update public.leads set quote_id = p_quote where id = p_lead and quote_id is null; get diagnostics n = row_count; return n; end $$;
create or replace function pg_temp.unlink(p_lead uuid, p_quote uuid, p_status text) returns int language plpgsql as $$
declare n int; begin update public.leads set quote_id = null, status = p_status where id = p_lead and quote_id = p_quote; get diagnostics n = row_count; return n; end $$;

select pg_temp.login('a_admin@a.test');
with i as (insert into public.leads(name, phone, source, event_type, notes) values ('R303 Asha', '9899898999', 'enquiry', 'Wedding', 'r303 note') returning id) insert into _kv select 'A', id from i;
with i as (insert into public.leads(name, phone, email, source, status) values ('R303 Bina', '9000012345', 'r303b@example.com', 'instagram', 'qualified') returning id) insert into _kv select 'B', id from i;
reset role;   -- the app makes a quote through its own function; here the row is enough
with i as (insert into public.quotes(code, title, client, lifecycle_stage, org_id) select 'R303-01', 'R303', '{}'::jsonb, 'quote', (select org_id from public.leads where id = pg_temp.id('A')) returning id) insert into _kv select 'Q', id from i;
with i as (insert into public.quotes(code, title, client, lifecycle_stage, org_id) select 'R303-02', 'R303b', '{}'::jsonb, 'quote', (select org_id from public.leads where id = pg_temp.id('A')) returning id) insert into _kv select 'Q2', id from i;

select pg_temp.login('a_admin@a.test');
select pg_temp.res('1 an empty new quote makes no lead', (select count(*) = 0 from public.leads where quote_id in (pg_temp.id('Q'), pg_temp.id('Q2'))));
select pg_temp.res('2 link: one row', pg_temp.link(pg_temp.id('A'), pg_temp.id('Q')) = 1);
-- the lead had NO e-mail: before R303 typing one here made a second lead
reset role;
update public.quotes set client = '{"name":"R303 Asha","phone":"+919899898999","email":"r303a@example.com","source":"enquiry","guests":300}'::jsonb, event_type = 'Wedding' where id = pg_temp.id('Q');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('3 one client = one lead', (select count(*) = 1 from public.leads where name = 'R303 Asha'), (select count(*)::text from public.leads where name = 'R303 Asha'));
select pg_temp.res('4 the lead got the new e-mail and moved on, its source and notes stay', (select email = 'r303a@example.com' and status = 'quoted' and source = 'enquiry' and notes = 'r303 note' and quote_id = pg_temp.id('Q') from public.leads where id = pg_temp.id('A')),
  (select to_jsonb(l)::text from public.leads l where id = pg_temp.id('A')));
select pg_temp.res('5 a taken lead can not be linked to another quote', pg_temp.link(pg_temp.id('A'), pg_temp.id('Q2')) = 0 and (select quote_id = pg_temp.id('Q') from public.leads where id = pg_temp.id('A')));
-- wrong pick: B instead of A
select pg_temp.res('6 swap: link B, let A go', pg_temp.link(pg_temp.id('B'), pg_temp.id('Q')) = 1 and pg_temp.unlink(pg_temp.id('A'), pg_temp.id('Q'), 'new') = 1);
reset role;
update public.quotes set client = '{"name":"R303 Bina","phone":"+919000012345","email":"r303b@example.com","source":"instagram"}'::jsonb where id = pg_temp.id('Q');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('7 after the swap A is free, back in New and still A', (select quote_id is null and status = 'new' and name = 'R303 Asha' from public.leads where id = pg_temp.id('A')));
select pg_temp.res('8 B is the one lead of the quote', (select count(*) = 1 from public.leads where quote_id = pg_temp.id('Q')) and (select quote_id = pg_temp.id('Q') and status = 'quoted' from public.leads where id = pg_temp.id('B')));
select pg_temp.res('9 unlink touches only the exact pair', pg_temp.unlink(pg_temp.id('B'), pg_temp.id('Q2'), 'new') = 0 and (select quote_id = pg_temp.id('Q') from public.leads where id = pg_temp.id('B')));
select pg_temp.res('10 no lead was lost or doubled', (select count(*) = 2 from public.leads where name like 'R303 %'));
select pg_temp.login('b_admin@b.test');
select pg_temp.res('11 another studio can neither see nor link the lead', (select count(*) = 0 from public.leads where id = pg_temp.id('A')) and pg_temp.link(pg_temp.id('A'), pg_temp.id('Q')) = 0);
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 11 and bool_and(result = 'PASS') then 'R303-LEAD-PICK: ALL PASS (11/11)' else 'R303-LEAD-PICK: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
