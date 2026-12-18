-- r309-leftovers.sql -- 0488 (R309): (1) a quote without an e-mail joins a lead only by name AND phone, (2) too many tries on a crew
-- link answer PT429 (HTTP 429), (3) a payment has at most 2 decimals. Local disposable PG only. Fake data only. Rolled back.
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
create or replace function pg_temp.row(p_k text) returns text language sql as $$
  select concat_ws('|', name, phone, email, event_type, budget, status, notes, case when quote_id is null then 'free' else 'linked' end) from public.leads where id = pg_temp.id(p_k) $$;
create or replace function pg_temp.t(p_sql text) returns text language plpgsql as $$ declare r text; begin execute p_sql into r; return coalesce(r, 'null'); exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.res(text, boolean, text), pg_temp.id(text), pg_temp.row(text), pg_temp.t(text) to authenticated;
create or replace function pg_temp.lead(p_k text, p_name text, p_phone text, p_email text) returns void language plpgsql as $$
declare i uuid; begin insert into public.leads(name, phone, email, event_type, budget, source, notes) values (p_name, p_phone, p_email, 'Birthday', 100000, 'referral', 'note '||p_k) returning id into i; insert into _kv values (p_k, i); end $$;
-- a quote saved by hand: made empty, then its client is written (the way the pages do it)
create or replace function pg_temp.quote(p_k text, p_client jsonb) returns void language plpgsql as $$
declare i uuid; begin
  insert into public.quotes(code, title, client, lifecycle_stage, org_id) select 'R309-'||p_k, 'R309', '{}', 'quote', org_id from public.leads where id = pg_temp.id('A') returning id into i;
  update public.quotes set client = p_client, event_type = 'Wedding' where id = i; insert into _kv values ('Q'||p_k, i); end $$;

-- ---- 1) leads
select pg_temp.login('a_admin@a.test');
select pg_temp.lead('A', 'R309 Asha Rao', '+919000000001', 'r309.asha@example.com');
select pg_temp.lead('B', 'R309 Bina', '98989 98989', null);
select pg_temp.lead('C', 'R309 Only Name', null, null);
select pg_temp.lead('D', 'R309 Deepa', '+971 50 123 4567', null);
select pg_temp.lead('M', 'R309 Mail', null, 'r309.mail@example.com');
reset role;
create temp table _b as select k, pg_temp.row(k) r from _kv;
select pg_temp.quote('1', '{"name":"R309 Asha Rao","phone":"+918000000002"}');
select pg_temp.res('1 another person with the same name: the lead is untouched', pg_temp.row('A') = (select r from _b where k='A'), pg_temp.row('A'));
select pg_temp.res('2 and that quote has its own lead', (select count(*) = 1 and min(phone) = '+918000000002' and min(source) = 'quote' from public.leads where quote_id = pg_temp.id('Q1')));
select pg_temp.quote('2', '{"name":"R309 Only Name"}');
select pg_temp.res('3 a name alone never picks a lead', pg_temp.row('C') = (select r from _b where k='C') and (select count(*) = 1 from public.leads where quote_id = pg_temp.id('Q2')), pg_temp.row('C'));
select pg_temp.quote('3', '{"name":"r309 bina","phone":"+919898998989"}');
select pg_temp.res('4 same name and same phone (typed another way): still one lead, its notes stay',
  (select quote_id = pg_temp.id('Q3') and status = 'quoted' and notes = 'note B' and source = 'referral' from public.leads where id = pg_temp.id('B')) and (select count(*) = 1 from public.leads where lower(name) = 'r309 bina'), pg_temp.row('B'));
select pg_temp.quote('4', '{"name":"R309 Deepa","phone":"0501234567"}');
select pg_temp.res('5 the same for a UAE number', (select quote_id = pg_temp.id('Q4') from public.leads where id = pg_temp.id('D')), pg_temp.row('D'));
select pg_temp.quote('5', '{"name":"R309 Other Name","email":"R309.Mail@example.com"}');
select pg_temp.res('6 the match by e-mail is unchanged', (select quote_id = pg_temp.id('Q5') from public.leads where id = pg_temp.id('M')), pg_temp.row('M'));
update public.quotes set client = client || '{"phone":"+917000000009"}' where id = pg_temp.id('Q3');
select pg_temp.res('7 a quote keeps its own lead when its phone changes', (select quote_id = pg_temp.id('Q3') and phone = '+917000000009' from public.leads where id = pg_temp.id('B')) and (select count(*) = 1 from public.leads where quote_id = pg_temp.id('Q3')));
select pg_temp.login('a_admin@a.test');
insert into _kv select 'QC', (public.convert_lead_to_quote(pg_temp.id('C'))).id;
select pg_temp.res('8 Convert still ties exactly that lead', (select quote_id = pg_temp.id('QC') and notes = 'note C' from public.leads where id = pg_temp.id('C')) and (select count(*) = 1 from public.leads where quote_id = pg_temp.id('QC')), pg_temp.row('C'));
select pg_temp.login('b_admin@b.test');
select pg_temp.res('9 another studio sees none of it', (select count(*) = 0 from public.leads where name ilike 'R309 %'));
reset role;

-- ---- 2) crew link: over the limit
insert into public.a154_link_hits(k, window_start, hits) values ('t:a3090000-0000-4000-8000-000000000001', now(), 500);
select pg_temp.res('10 too many tries = PT429 with the same words', pg_temp.t($q$select public.crew_link_home('a3090000-0000-4000-8000-000000000001')::text$q$) like 'PT429 too many requests%', pg_temp.t($q$select public.crew_link_home('a3090000-0000-4000-8000-000000000001')::text$q$));
select pg_temp.res('11 an unknown link is refused as before', pg_temp.t($q$select public.crew_link_home('a3090000-0000-4000-8000-000000000002')::text$q$) not like 'PT429%');

-- ---- 3) payments
update public.quotes set pricing = '{"total":118000,"gstPct":18,"subtotal":100000}' where id = pg_temp.id('Q3');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('12 a third decimal is refused (advance)', pg_temp.t(format('select public.record_payment(%L, 100.005, ''cash'')::text', pg_temp.id('Q3'))) like '22023 Enter the amount%', pg_temp.t(format('select public.record_payment(%L, 100.005, ''cash'')::text', pg_temp.id('Q3'))));
select pg_temp.res('13 a third decimal is refused (settlement)', pg_temp.t(format('select public.record_settlement_payment(%L, 0.001, ''cash'')::text', pg_temp.id('Q3'))) like '22023 Enter the amount%');
select pg_temp.t(format('select public.record_settlement_payment(%L, 1000.50, ''cash'')::text', pg_temp.id('Q3'))) as ok14 \gset
select pg_temp.res('14 2 decimals are recorded exactly', :'ok14' like '%"amount": 1000.50%' and (select sum(amount) = 1000.50 from public.quote_payments where quote_id = pg_temp.id('Q3') and status = 'paid'), :'ok14');
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 14 and bool_and(result = 'PASS') then 'R309-LEFTOVERS: ALL PASS (14/14)' else 'R309-LEFTOVERS: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
