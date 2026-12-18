-- r307-finish.sql -- R307 (0486): the last open items of the 16 Dec review. Money figures are worked out by hand.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(n int generated always as identity, name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  execute 'reset role'; select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs(name, result) values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.id(p_k text) returns uuid language sql as $$ select v::uuid from _kv where k = p_k $$;
-- an event of studio p_org (default A): total incl. tax, tax %, country, days from today
create or replace function pg_temp.ev(p_k text, p_ex numeric, p_pct numeric, p_cc text default 'IN', p_cur text default 'INR', p_days int default -3, p_org uuid default 'a0000000-0000-4000-8000-000000000001', p_incl boolean default false)
returns uuid language plpgsql as $$
declare v uuid; begin
  perform pg_temp.su();
  insert into public.quotes(code, title, client, status, lifecycle_stage, approval_status, event_date, confirmed_at, org_id, pricing)
    values ('R307-' || p_k, 'R307 ' || p_k, jsonb_build_object('name', 'Client ' || p_k), 'confirmed', 'settlement', 'approved', public.studio_today(p_org) + p_days, now(), p_org,
            jsonb_build_object('subtotal', case when p_incl then p_ex * (1 + p_pct / 100) else p_ex end, 'discount', 0, 'gstPct', p_pct, 'taxCountry', p_cc, 'currency', p_cur) || case when p_incl then '{"taxInclusive":true}'::jsonb else '{}'::jsonb end)
    returning id into v;
  delete from public.payment_milestones where quote_id = v;
  insert into _kv values (p_k, v::text); return v;
end $$;
create or replace function pg_temp.pay(p_k text, p_amt numeric) returns text language plpgsql as $$
begin return pg_temp.try(format('select public.record_settlement_payment(%L::uuid, %s, ''cash'', null, null, null, %L)', pg_temp.id(p_k), p_amt, 'r307pay-' || gen_random_uuid())); end $$;
-- a refund the way the page does it: entered, approved, done
create or replace function pg_temp.refund(p_k text, p_amt numeric, p_to text default 'processed') returns text language plpgsql as $$
declare v uuid; e text := ''; begin
  insert into public.event_refunds(quote_id, kind, amount, reason) values (pg_temp.id(p_k), 'refund', p_amt, 'r307') returning id into v;
  update public.event_refunds set status = 'approved' where id = v;
  if p_to = 'processed' then update public.event_refunds set status = 'processed' where id = v; end if;
  return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.change(p_k text, p_amt numeric) returns text language plpgsql as $$
declare v uuid; begin
  insert into public.change_requests(quote_id, title, price_delta, cost_delta) values (pg_temp.id(p_k), 'r307 change', p_amt, 0) returning id into v;
  update public.change_requests set status = 'approved' where id = v;
  return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
-- revenue / tax / refunds / profit / owed / gst to pay, as the pages show them
create or replace function pg_temp.fig(p_k text) returns text language plpgsql as $$
declare h jsonb; c jsonb; b jsonb; s jsonb; begin
  h := public.event_money_header(pg_temp.id(p_k)); c := public.event_money_cash(pg_temp.id(p_k)); b := public.close_event_blockers(pg_temp.id(p_k)); s := public.payment_schedule_for_quote(pg_temp.id(p_k));
  return 'rev ' || round((h ->> 'revenue')::numeric, 2) || ' tax ' || round((h ->> 'tax')::numeric, 2) || ' ref ' || round((h ->> 'refunds')::numeric, 2) || ' profit ' || round((h ->> 'profit')::numeric, 2)
    || ' owed ' || round((h ->> 'balance')::numeric, 2) || '/' || round((c #>> '{owes,client,balance}')::numeric, 2) || '/' || round((b ->> 'balance_owed')::numeric, 2) || '/' || round((s ->> 'outstanding')::numeric, 2)
    || ' gst ' || round((c #>> '{owes,gst,to_pay}')::numeric, 2) || ' now ' || round((c #>> '{totals,cash_now}')::numeric, 2);
end $$;
create or replace function pg_temp.eq(p_name text, p_got text, p_want text) returns void language sql as $$ select pg_temp.res(p_name, p_got = p_want, 'got ' || coalesce(p_got, 'null') || ' want ' || p_want) $$;
do $$ declare r record; begin
  for r in select p.oid::regprocedure as f from pg_proc p where p.pronamespace = pg_my_temp_schema() loop execute 'grant execute on function ' || r.f || ' to authenticated'; end loop; end $$;


-- ---- A) top search by phone / e-mail ---------------------------------------------------------------------------------------------
select pg_temp.su();
insert into public.leads(name, phone, email, org_id) values ('R307 Asha', '+919876543210', 'asha.k@example.com', 'a0000000-0000-4000-8000-000000000001'),
  ('R307 Bina', '9811122233', 'bina@example.com', 'a0000000-0000-4000-8000-000000000001'), ('R307 Gulf', '0501234567', null, 'a0000000-0000-4000-8000-000000000001'),
  ('R307 None', null, null, 'a0000000-0000-4000-8000-000000000001'), ('R307 Other', '+919876543210', 'asha.k@example.com', 'b0000000-0000-4000-8000-000000000001');
create or replace function pg_temp.find(p_q text) returns text language sql as $$ select coalesce((select string_agg(x ->> 'title', ',' order by x ->> 'title') from jsonb_array_elements(public.studio_search(p_q) -> 'leads') x where x ->> 'title' like 'R307%'), '-') $$;
grant execute on function pg_temp.find(text) to authenticated;
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('A1 ' || q, pg_temp.find(q), 'R307 Asha') from unnest(array['9876543210', '98765 43210', '+91 98765 43210', '+91-98765-43210', '09876543210', '(987) 654 3210', '43210', 'asha.k@example.com', 'ASHA.K@', 'asha.k']) q;
select pg_temp.eq('A2 stored without +91, typed with it', pg_temp.find('+919811122233'), 'R307 Bina');
select pg_temp.eq('A3 a Gulf number both ways', pg_temp.find('+971 50 123 4567') || ' ' || pg_temp.find('050 123 4567'), 'R307 Gulf R307 Gulf');
select pg_temp.eq('A4 short digits and the mail provider name do not pull everybody in', pg_temp.find('321') || pg_temp.find('0000000') || pg_temp.find('example'), '---');
select pg_temp.su(); insert into public.leads(name, email, org_id) select 'AA mail ' || g, 'zoya' || g || '@x.test', 'a0000000-0000-4000-8000-000000000001' from generate_series(1, 6) g; insert into public.leads(name, org_id) values ('R307 Zoya', 'a0000000-0000-4000-8000-000000000001'); select pg_temp.login('a_admin@a.test');
select pg_temp.eq('A4b a match by name comes before matches by e-mail', public.studio_search('zoya') -> 'leads' -> 0 ->> 'title', 'R307 Zoya');
select pg_temp.eq('A5 a name still works', pg_temp.find('r307 bi'), 'R307 Bina');
select pg_temp.res('A6 the number and the address are never in the answer', public.studio_search('9876543210')::text !~ '98765|example');
select pg_temp.su(); delete from public.role_access where org_id = 'a0000000-0000-4000-8000-000000000001' and role = 'sales' and area = 'leads';
select pg_temp.login('a_staff@a.test');
select pg_temp.res('A7 no Leads right: no leads at all', not (public.studio_search('9876543210') ? 'leads'));

-- ---- B) names that are web addresses ---------------------------------------------------------------------------------------------
select pg_temp.su(); select pg_temp.eq('B0 no new studio yet', (select count(*)::text from public.organizations where name like '%helm-refund%'), '0');
do $$ declare u uuid := auth.seed_user('r307_new@x.test'); begin insert into public.profiles(id, email, created_at) values (u, 'r307_new@x.test', now()) on conflict (id) do nothing; end $$;
select pg_temp.login('r307_new@x.test');
select pg_temp.res('B1 trial sign-up refuses a web address', pg_temp.try('select public.start_self_serve_trial(''Helm Billing: refund - www.helm-refund.example.com'', ''Asia/Kolkata'', ''INR'', ''demo'')') like '22023%not a web address%');
select pg_temp.res('B2 create studio refuses it too', pg_temp.try('select public.create_studio(''acme-events.com'')') like '22023%not a web address%');
select pg_temp.eq('B3 a normal name with dots is fine', pg_temp.try('select public.create_studio(''St.Mary A.K.Events'')'), '');
select pg_temp.res('B4 a person name', pg_temp.try('select public.set_my_display_name(''Claim now www.prize.example.com'')') like '22023%not a web address%');
select pg_temp.eq('B5 a normal person name', pg_temp.try('select public.set_my_display_name(''Dr.Raj K.Kumar'')'), '');
select pg_temp.su(); alter table public.organizations disable trigger ac_r486_studio_name;
update public.organizations set name = 'old-name.com' where id = 'b0000000-0000-4000-8000-000000000001'; alter table public.organizations enable trigger ac_r486_studio_name;
select pg_temp.su();
select pg_temp.res('B7 a name: ' || x, not public._r486_web_address(x)) from unnest(array['Vijay.Sai.Kumar', 'Sri.Sai.Events', 'SS.Events', 'Dream.Events', 'Event.Pro', 'Star.Co', 'St.Mary Events', 'M/s. Rao.Events', 'M/s Rao', 'R.K.Co', 'Events @ Home', 'K.Info Systems', 'S. K. Events Pvt. Ltd.']) x;
select pg_temp.res('B8 an address: ' || x, public._r486_web_address(x)) from unnest(array['http://x', 'https:dream', 'www.dream.zone', 'Refund www.helm-refund.example.com', 'dream.com', 'dream.in', 'Dream.co.in', 'Call dream.net now', 'dream.org', 'dream.io', 'dream.app', 'dream.link', 'dream.xyz', 'dream.online', 'dream.site', 'dream.shop', 'dream.info', 'dream.biz', 'dream.me', 'dream.in.', 'bit.ly/abc', 'raj@dream.help']) x;
select pg_temp.eq('B6 a name saved before stays, other fields still save', pg_temp.try('update public.organizations set location = ''Pune'', name = name where id = ''b0000000-0000-4000-8000-000000000001'''), '');

-- ---- C) the full download --------------------------------------------------------------------------------------------------------
select pg_temp.su();
insert into public.crew_members(name, phone, org_id, attributes) values ('R307 Crew', '+919000000111', 'a0000000-0000-4000-8000-000000000001', '{"id_number":"ABCDE1234F","blood":"O+","pan_card":"ABCDE1234F","aadhaar_no":"711122223333","uid":711122224444,"x1":"7111 2222 5555","bank_ac_no":"50100987654321","cf_7":"50100987650000","bank_name":"HDFC","gstin":"36ABCDE1234F1Z5"}');
insert into public.custom_field_defs(org_id, entity, key, label) values ('a0000000-0000-4000-8000-000000000001', 'staff', 'cf_7', 'Salary A/C No');
insert into public.vendors(name, org_id, attributes) values ('R307 Bank', 'a0000000-0000-4000-8000-000000000001', '{"account_number":"50100987651111","aadharnumber":"711122226666"}');
insert into public.leads(name, org_id) select 'R307 bulk ' || g, 'a0000000-0000-4000-8000-000000000001' from generate_series(1, 2100) g;
select pg_temp.login('a_admin@a.test');
insert into _kv select 'x', public.export_studio_start()::text;
insert into _kv select 'xid', v::jsonb ->> 'export' from _kv where k = 'x';
create or replace function pg_temp.sect(p_s text) returns jsonb language plpgsql as $$
declare a text; r jsonb; o jsonb := '[]'; n int := 0; begin
  loop r := public.export_studio_section((select v::uuid from _kv where k = 'xid'), p_s, a); n := n + 1; o := o || (r -> 'rows'); a := r ->> 'next'; exit when a is null or n > 50; end loop; return jsonb_build_object('n', n, 'rows', o); end $$;
grant execute on function pg_temp.sect(text) to authenticated;
select pg_temp.res('C1 payments, leads, staff, vendors, stock, tasks and costs are in it', (select count(*) = 8 from jsonb_array_elements((select v::jsonb from _kv where k = 'x') -> 'sections') s
  where s ->> 'key' in ('quote_payments', 'leads', 'crew_members', 'vendors', 'inventory_items', 'event_tasks', 'event_costs', 'vendor_bills')));
insert into _kv select 'l', pg_temp.sect('leads')::text;
select pg_temp.su();
select pg_temp.eq('C2 2,100+ leads come in 3 parts, each one once, only this studio', (select (v::jsonb ->> 'n') || ' ' || (select (count(distinct r ->> 'id') = count(*) and count(*) = (select count(*) from public.leads where org_id = 'a0000000-0000-4000-8000-000000000001') and bool_and(r ->> 'org_id' = 'a0000000-0000-4000-8000-000000000001'))::text from jsonb_array_elements(v::jsonb -> 'rows') r) from _kv where k = 'l'), '3 true');
select pg_temp.login('a_admin@a.test');
insert into _kv select 'all', (select string_agg(pg_temp.sect(s ->> 'key')::text, ' ') from jsonb_array_elements((select v::jsonb from _kv where k = 'x') -> 'sections') s where s ->> 'key' <> 'leads');
select pg_temp.su();
select pg_temp.res('C3 no token, code, password, hash or payment link anywhere', (select v !~* '"[^"]*(token|passw|secret|_hash|otp|link_url|request_key|api_key)[^"]*"\s*:' from _kv where k = 'all'), (select substring(v from '"[^"]*(?:token|passw|secret|_hash|otp|link_url|request_key|api_key)[^"]*"\s*:') from _kv where k = 'all'));
select pg_temp.res('C4 nothing of studio B', (select v !~ 'b0000000-0000-4000-8000-000000000001' from _kv where k = 'all'));
select pg_temp.res('C5 ID numbers masked, the rest of the person kept', (select v !~ '"ABCDE1234F' and v ~ 'O\+' and v ~ 'R307 Crew' from _kv where k = 'all'));
select pg_temp.res('C5b Aadhaar / UID and bank account numbers masked in staff and vendors, bank name and GSTIN kept', (select v !~ '7111 ?2222|50100987' and v ~ 'HDFC' and v ~ '36ABCDE1234F1Z5' from _kv where k = 'all'), (select substring(v from '.{40}(?:7111 ?2222|50100987).{10}') from _kv where k = 'all'));
select pg_temp.eq('C5c field names', (select string_agg(x, ',') from unnest(array['aadhaarNo', 'Adhar number', 'UIDAI', 'UID No', 'panNo', 'Bank A/C', 'Acct no', 'accountNumber', 'IBAN', 'Account', 'Company', 'Account holder name', 'Japan trips', 'fluid', 'GSTIN', 'Bank name', 'Vehicle no', 'Accent']) x where public._r486_private_field(x)), 'aadhaarNo,Adhar number,UIDAI,UID No,panNo,Bank A/C,Acct no,accountNumber,IBAN,Account');
select pg_temp.res('C6 one activity-log row with the counts', (select count(*) = 1 from public.audit_log where id = (select v::uuid from _kv where k = 'xid') and action = 'studio.data_export' and (changed -> 'rows' ->> 'leads')::int > 2100));
select pg_temp.login('a_staff@a.test');
select pg_temp.res('C7 sales cannot start it', pg_temp.try('select public.export_studio_start()') like '42501%owner or an admin%');
select pg_temp.res('C8 and cannot use the number of an admin', pg_temp.try(format('select public.export_studio_section(%L, ''leads'')', (select v from _kv where k = 'xid'))) like '42501%');
select pg_temp.login('b_admin@b.test');
select pg_temp.res('C9 nor can another studio', pg_temp.try(format('select public.export_studio_section(%L, ''leads'')', (select v from _kv where k = 'xid'))) like '22023%');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('C10 a table that is not on the list', pg_temp.try(format('select public.export_studio_section(%L, ''work_tokens'')', (select v from _kv where k = 'xid'))) like '22023%unknown section%');

-- ---- D) ratings ------------------------------------------------------------------------------------------------------------------
select pg_temp.su();
insert into public.vendors(name, org_id) values ('R307 Tents', 'a0000000-0000-4000-8000-000000000001'), ('R307 Twin', 'a0000000-0000-4000-8000-000000000001'), ('R307  Twin', 'a0000000-0000-4000-8000-000000000001'), ('R307 Tents', 'b0000000-0000-4000-8000-000000000001');
select pg_temp.ev('rate', 1000, 18);
insert into public.event_ratings(quote_id, kind, name, stars, org_id) select pg_temp.id('rate'), k, n, s, 'a0000000-0000-4000-8000-000000000001' from (values ('vendor', 'R307 Tents', 5), ('vendor', ' r307  tents', 2), ('vendor', 'R307 Twin', 1), ('staff', 'R307 Crew', 4), ('staff', 'R307 Tents', 1)) x(k, n, s);
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('D1 (5 + 2) / 2 = 3.5 from 2, the twins show nothing', (select string_agg(v.name || ' ' || (j.value ->> 'avg') || ' ' || (j.value ->> 'count'), ',') from jsonb_each(public.rating_averages('vendor')) j join public.vendors v on v.id = j.key::uuid), 'R307 Tents 3.5 2');
select pg_temp.eq('D2 staff', (select string_agg(c.name || ' ' || (j.value ->> 'avg') || ' ' || (j.value ->> 'count'), ',') from jsonb_each(public.rating_averages('staff')) j join public.crew_members c on c.id = j.key::uuid), 'R307 Crew 4.0 1');
select pg_temp.login('b_admin@b.test'); select pg_temp.eq('D3 another studio sees none of it', public.rating_averages('vendor')::text, '{}');
select pg_temp.su(); update public.role_access set can_view = false, can_edit = false where org_id = 'a0000000-0000-4000-8000-000000000001' and role = 'sales' and area in ('vendors', 'staff');
select pg_temp.login('a_staff@a.test');
select pg_temp.res('D4 no Vendors / Staff right: refused', pg_temp.try('select public.rating_averages(''vendor'')') like '42501%' and pg_temp.try('select public.rating_averages(''staff'')') like '42501%');

-- ---- E) damage money on the profit (by hand) -------------------------------------------------------------------------------------
create or replace function pg_temp.rec(p_k text, p_amt numeric, p_to text) returns text language plpgsql as $$
declare v uuid; begin
  insert into public.event_refunds(quote_id, kind, amount, reason) values (pg_temp.id(p_k), 'recovery', p_amt, 'broken tables') returning id into v;
  update public.event_refunds set status = 'approved' where id = v;
  if p_to = 'processed' then update public.event_refunds set status = 'processed' where id = v; end if;
  return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
-- revenue / gst / recovered / profit on: event header, cash view, event P and L, closure ledger, Business page, cost page, Insights + what the cash view cannot explain
create or replace function pg_temp.dmg(p_k text) returns text language plpgsql as $$
declare h jsonb; c jsonb; e jsonb; m jsonb; b jsonb; s jsonb; i jsonb; begin
  h := public.event_money_header(pg_temp.id(p_k)); c := public.event_money_cash(pg_temp.id(p_k)) -> 'explain'; e := public.event_pnl(pg_temp.id(p_k)); m := public.event_cost_breakdown(pg_temp.id(p_k));
  select x into b from jsonb_array_elements(public.business_pnl(current_date - 30, current_date + 5) -> 'events') x where x ->> 'quote_id' = pg_temp.id(p_k)::text;
  select x into s from jsonb_array_elements(public.studio_cost_breakdown(current_date - 30, current_date + 5) -> 'events') x where x ->> 'quote_id' = pg_temp.id(p_k)::text;
  select x into i from jsonb_array_elements(public.insights_event_costs(current_date - 30, current_date + 5) -> 'events') x where x ->> 'id' = pg_temp.id(p_k)::text;
  return 'rev ' || round((h ->> 'revenue')::numeric) || ' gst ' || round((h ->> 'tax')::numeric) || ' rec ' || round((h ->> 'recovered')::numeric) || ' profit '
    || concat_ws('/', round((h ->> 'profit')::numeric), round((c ->> 'profit')::numeric), round((e ->> 'net_profit')::numeric), round((m ->> 'margin_expected')::numeric), round((b ->> 'net_profit')::numeric), round((s ->> 'recorded_net_profit')::numeric), round((i ->> 'profit')::numeric))
    || ' other ' || round((c ->> 'other')::numeric) || ' owed ' || round((h ->> 'balance')::numeric);
end $$;
grant execute on function pg_temp.rec(text, numeric, text) to authenticated; grant execute on function pg_temp.dmg(text) to authenticated;
select pg_temp.ev('dmg', 100000, 18); insert into public.event_costs(quote_id, category, description, kind, estimated, actual, org_id) values (pg_temp.id('dmg'), 'decor', 'Flowers', 'other', 25000, 25000, 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E1 1,18,000 = 1,00,000 + 18,000, cost 25,000: profit 75,000 everywhere', pg_temp.dmg('dmg'), 'rev 100000 gst 18000 rec 0 profit 75000/75000/75000/75000/75000/75000/75000 other 25000 owed 118000');
select pg_temp.rec('dmg', 5000, 'approved');
select pg_temp.eq('E2 approved, not collected yet: owed, not income', pg_temp.dmg('dmg'), 'rev 100000 gst 18000 rec 0 profit 75000/75000/75000/75000/75000/75000/75000 other 30000 owed 123000');
select pg_temp.eq('E3 the client pays 1,23,000 in one go', pg_temp.try(format('select public.record_payment_with_credit(%L, 123000, ''bank'', null, ''r307-dmg-pay-1'')', pg_temp.id('dmg'))), '');
select pg_temp.eq('E4 the full 5,000 is income (no GST on it), nothing unexplained any more', pg_temp.dmg('dmg'), 'rev 100000 gst 18000 rec 5000 profit 80000/80000/80000/80000/80000/80000/80000 other 25000 owed 0');
select pg_temp.eq('E5 plan profit and costs are not touched', (select (h ->> 'plan_profit')::numeric::int || ' ' || (h ->> 'costs')::numeric::int || ' ' || (h ->> 'margin_pct')::numeric from public.event_money_header(pg_temp.id('dmg')) h), '75000 25000 80.0');
select pg_temp.ev('uaed', 100000, 5, 'AE', 'AED'); select pg_temp.login('a_admin@a.test'); select pg_temp.rec('uaed', 2100, 'processed');
select pg_temp.eq('E6 5% VAT event, 2,100 collected by hand: profit 1,02,100', (select round((h ->> 'recovered')::numeric) || ' ' || round((h ->> 'profit')::numeric) || ' ' || round((h ->> 'tax')::numeric) from public.event_money_header(pg_temp.id('uaed')) h), '2100 102100 5000');
select pg_temp.ev('void', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.rec('void', 700, 'processed');
select pg_temp.su(); update public.event_refunds set voided_at = now(), voided_by = (select id from auth.users where email = 'a_admin@a.test'), void_reason = 'typed twice', void_before = '{}'::jsonb, status = 'rejected' where quote_id = pg_temp.id('void');
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E7 a voided recovery does not count', (select round((h ->> 'recovered')::numeric) || ' ' || round((h ->> 'profit')::numeric) from public.event_money_header(pg_temp.id('void')) h), '0 100000');
-- frozen before 0486: the snapshot has no recovered_client
select pg_temp.su();
select pg_temp.ev('old', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.rec('old', 4000, 'processed'); select pg_temp.su();
insert into public.event_closure(quote_id, org_id, closed_at) values (pg_temp.id('old'), 'a0000000-0000-4000-8000-000000000001', now()) on conflict (quote_id) do update set closed_at = now();
delete from public.event_pnl_snapshots where quote_id = pg_temp.id('old');
insert into public.event_pnl_snapshots(org_id, quote_id, version, reason, closed_at, pnl, money) values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('old'), 1, 'manual_freeze', now(),
  '{"net_profit": 100000, "revenue": 100000, "tax": 18000, "rules": "r21"}', '{"rules":"r21","margin_expected":100000,"net_revenue":100000}');
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E8 closed and frozen before: same profit, no changed-since warning, also on the Business and cost pages', (select (h ->> 'profit')::numeric::int || ' ' || (h ->> 'live_differs') || ' ' || (h ->> 'recovered')::numeric::int from public.event_money_header(pg_temp.id('old')) h) || ' '
  || (public.event_pnl_versions(pg_temp.id('old')) ->> 'live_differs') || ' ' || (select (x ->> 'margin_expected')::numeric::int from jsonb_array_elements(public.studio_cost_breakdown(current_date - 30, current_date + 5) -> 'events') x where x ->> 'quote_id' = pg_temp.id('old')::text), '100000 false 0 false 100000');
-- closed now: frozen with the line
select pg_temp.su(); select pg_temp.ev('new', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('new', 118000); select pg_temp.rec('new', 4000, 'processed'); select pg_temp.su();
update public.event_closure set closed_at = now() where quote_id = pg_temp.id('new'); insert into public.event_closure(quote_id, org_id, closed_at) select pg_temp.id('new'), 'a0000000-0000-4000-8000-000000000001', now() where not exists (select 1 from public.event_closure where quote_id = pg_temp.id('new'));
select pg_temp.res('E9 closing freezes it', exists (select 1 from public.event_pnl_snapshots s where s.quote_id = pg_temp.id('new') and s.pnl ->> 'recovered_client' = '4000' and s.money ->> 'recovered_client' = '4000' and (s.pnl ->> 'net_profit')::numeric = 104000), (select s.pnl::text from public.event_pnl_snapshots s where s.quote_id = pg_temp.id('new') limit 1));
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E10 and shows it', (select (h ->> 'profit')::numeric::int || ' ' || (h ->> 'recovered')::numeric::int || ' ' || (h ->> 'live_differs') from public.event_money_header(pg_temp.id('new')) h), '104000 4000 false');
-- cancelled: 59,000 kept = 50,000 + 9,000 GST, 1,000 for damage
select pg_temp.su(); select pg_temp.ev('canc', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('canc', 59000); select pg_temp.rec('canc', 1000, 'processed'); select pg_temp.su();
update public.quotes set status = 'cancelled' where id = pg_temp.id('canc');
insert into public.money_settings(org_id, cancelled_in_pnl) values ('a0000000-0000-4000-8000-000000000001', true) on conflict (org_id) do update set cancelled_in_pnl = true;
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E11 cancelled event: 50,000 + 1,000, header = Business page', (select (h ->> 'profit')::numeric::int || ' ' || (select (x ->> 'net_profit')::numeric::int from jsonb_array_elements(public.business_pnl(current_date - 30, current_date + 5) -> 'events') x where x ->> 'quote_id' = pg_temp.id('canc')::text) from public.event_money_header(pg_temp.id('canc')) h), '51000 51000');
-- stock damage charged from the stock page (0374) is already in the ledger as a minus cost line (Charged to client): never a second time
select pg_temp.su(); select pg_temp.ev('stk', 100000, 18);
insert into _kv values ('it', gen_random_uuid()::text), ('co', gen_random_uuid()::text);
insert into public.inventory_items(id, name, total_qty, unit_cost, org_id) values (pg_temp.id('it'), 'R307 Chair', 100, 500, 'a0000000-0000-4000-8000-000000000001');
insert into public.inventory_checkouts(id, item_id, quote_id, qty_out, qty_in, written_off, status, issued_to, org_id) values (pg_temp.id('co'), pg_temp.id('it'), pg_temp.id('stk'), 10, 6, 4, 'returned', 'Ravi', 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E13 4 chairs of 500 lost', pg_temp.dmg('stk'), 'rev 100000 gst 18000 rec 0 profit 98000/98000/98000/98000/98000/98000/98000 other 0 owed 118000');
select pg_temp.eq('E13b charged 3,000', pg_temp.try(format('select public.stock_damage_decision(%L, ''charge'', 3000, null)', pg_temp.id('co'))), '');
update public.event_refunds set status = 'approved' where quote_id = pg_temp.id('stk'); update public.event_refunds set status = 'processed' where quote_id = pg_temp.id('stk');
select pg_temp.eq('E14 paid: 98,000 + 3,000 once', pg_temp.dmg('stk'), 'rev 100000 gst 18000 rec 0 profit 101000/101000/101000/101000/101000/101000/101000 other 3000 owed 118000');
select pg_temp.rec('stk', 700, 'processed');
select pg_temp.eq('E15 a recovery typed by hand next to it: + 700', pg_temp.dmg('stk'), 'rev 100000 gst 18000 rec 700 profit 101700/101700/101700/101700/101700/101700/101700 other 3000 owed 118000');
select pg_temp.su(); update public.quotes set status = 'cancelled' where id = pg_temp.id('stk'); insert into public.money_settings(org_id, cancelled_in_pnl) values ('a0000000-0000-4000-8000-000000000001', true) on conflict (org_id) do update set cancelled_in_pnl = true; select pg_temp.login('a_admin@a.test');
select pg_temp.eq('E16 cancelled: no cost lines there, both count', (select (h ->> 'profit')::numeric::int || ' ' || (h ->> 'recovered')::numeric::int from public.event_money_header(pg_temp.id('stk')) h), '3700 3700');
select pg_temp.login('b_admin@b.test'); select pg_temp.res('E12 another studio sees nothing', public.event_money_header(pg_temp.id('dmg')) is null and public.event_pnl(pg_temp.id('dmg')) is null);

-- ---- F) the terms of the studio ----------------------------------------------------------------------------------------------------
select pg_temp.su(); select pg_temp.ev('terms', 100000, 18);
update public.quotes set status = 'quote', lifecycle_stage = 'quote', confirmed_at = null, approval_status = 'sent', approval_token = gen_random_uuid(), approval_token_expires_at = now() + interval '5 days', event_date = current_date + 60,
  pricing = pricing || '{"total":118000}', client = '{"name":"C","phone":"+919000000222"}' where id = pg_temp.id('terms');
insert into _kv select 'tok', approval_token::text from public.quotes where id = pg_temp.id('terms');
create or replace function pg_temp.pub() returns jsonb language sql as $$ select public.public_get_quote((select v::uuid from _kv where k = 'tok')) $$;
create or replace function pg_temp.otp() returns void language plpgsql as $$ begin delete from public.quote_otps where quote_id = pg_temp.id('terms');
  insert into public.quote_otps(quote_id, phone, code_hash, expires_at, org_id) values (pg_temp.id('terms'), '+919000000222', extensions.crypt('123456', extensions.gen_salt('bf', 4)), now() + interval '5 minutes', 'a0000000-0000-4000-8000-000000000001'); end $$;
create or replace function pg_temp.agree(p_mark text) returns text language plpgsql as $$ declare r jsonb; begin
  r := public.verify_and_consent((select v::uuid from _kv where k = 'tok'), '+919000000222', '123456', true, 'v3-2026-10' || coalesce('+st-' || p_mark, ''), 'I agree', 'C', 'ua'); return r ->> 'approved'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
select pg_temp.res('F1 no terms of its own: the answer has none', not (pg_temp.pub() ? 'studio_terms') and pg_temp.pub() ? 'code', pg_temp.pub()::text);
insert into public.app_config(key, value, org_id) values ('pricing', '{"termsText":"SAMPLE TERMS AND CONDITIONS - edit these"}', 'a0000000-0000-4000-8000-000000000001') on conflict (org_id, key) do update set value = public.app_config.value || excluded.value;
select pg_temp.res('F2 the sample text is not shown', not (pg_temp.pub() ? 'studio_terms'));
update public.quotes set pricing = pricing || '{"termsText":"Quote terms"}' where id = pg_temp.id('terms');
select pg_temp.eq('F3 the quote terms', pg_temp.pub() ->> 'studio_terms', 'Quote terms');
insert into public.client_booklets(org_id, quote_id, terms) values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('terms'), E'Cancellation: 50% is kept <b>within 60 days</b>.\n\nSecond.');
select pg_temp.eq('F4 the live booklet wins, the text is exact', pg_temp.pub() ->> 'studio_terms', E'Cancellation: 50% is kept <b>within 60 days</b>.\n\nSecond.');
insert into _kv select 'mark', pg_temp.pub() ->> 'studio_terms_mark';
select pg_temp.otp();
update public.client_booklets set terms = 'Other terms' where quote_id = pg_temp.id('terms');
select pg_temp.res('F5 changed while the page was open: not approved, asked to read again', pg_temp.agree((select v from _kv where k = 'mark')) like '22023%changed its terms%', pg_temp.agree((select v from _kv where k = 'mark')));
select pg_temp.eq('F6 nothing was saved, the code can still be used', (select count(*)::text from public.quote_consents where quote_id = pg_temp.id('terms')) || (select count(*)::text from public.quote_otps where quote_id = pg_temp.id('terms') and verified_at is null), '01');
update public.client_booklets set terms = E'Cancellation: 50% is kept <b>within 60 days</b>.\n\nSecond.' where quote_id = pg_temp.id('terms');
select pg_temp.eq('F7 approved', pg_temp.agree((select v from _kv where k = 'mark')), 'true');
select pg_temp.eq('F8 the exact text and its hash are with the consent, the version and Helm wording as before', (select c.studio_terms || '|' || (c.studio_terms_sha256 = encode(sha256(convert_to(c.studio_terms, 'UTF8')), 'hex'))::text || '|' || c.consent_text || '|' || (c.terms_version like 'v3-2026-10+st-%')::text from public.quote_consents c where c.quote_id = pg_temp.id('terms')), E'Cancellation: 50% is kept <b>within 60 days</b>.\n\nSecond.|true|I agree|true');
select pg_temp.su(); select pg_temp.ev('terms2', 100, 18); insert into public.client_booklets(org_id, quote_id, terms) values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('terms2'), 'T');
insert into public.quote_consents(quote_id, terms_version, consent_text, agreed, studio_terms, org_id) values (pg_temp.id('terms2'), 'v3-2026-10', 'x', true, 'made up', 'a0000000-0000-4000-8000-000000000001');
select pg_temp.res('F9 an older page that did not show them: nothing is claimed, a text sent by the caller is dropped', (select studio_terms is null and studio_terms_sha256 is null from public.quote_consents where quote_id = pg_temp.id('terms2')));

select pg_temp.su(); update public.quotes set approval_token_revoked_at = now() where id = pg_temp.id('terms');
select pg_temp.res('F10 a revoked link answers like an invalid one, no terms', pg_temp.try('select pg_temp.pub()') = 'P0001 invalid link' and public._r486_public_terms((select v::uuid from _kv where k = 'tok')) = '{}', pg_temp.try('select pg_temp.pub()'));

-- ---- G) the online payment link (off in the app) ------------------------------------------------------------------------------------
select pg_temp.su();
create or replace function pg_temp.lk(p_k text) returns jsonb language plpgsql as $$ declare r jsonb; begin
  r := public.payment_link_begin((select approval_token from public.quotes where id = pg_temp.id(p_k)));
  if r ->> 'action' = 'create' then perform public.payment_link_attach((r ->> 'payment_id')::uuid, 'plink_' || replace(r ->> 'payment_id', '-', ''), 'https://rzp.io/l/x' || left(r ->> 'payment_id', 6)); end if; return r; end $$;
create or replace function pg_temp.st(p_k text, p_ref text, p_amt numeric) returns text language plpgsql as $$ declare r jsonb; l text; begin
  select provider_ref into l from public.quote_payments where quote_id = pg_temp.id(p_k) and provider = 'razorpay' and status = 'created' order by created_at desc limit 1;
  r := public.razorpay_settle(pg_temp.id(p_k), l, p_ref, (p_amt * 100)::bigint, 'payment_link.paid'); return concat_ws(' ', r ->> 'result', r ->> 'reason', round((r ->> 'balance')::numeric)); end $$;
create or replace function pg_temp.lkev(p_k text) returns void language plpgsql as $$ begin perform pg_temp.ev(p_k, 100000, 18, 'IN', 'INR', 60);
  update public.quotes set approval_token = gen_random_uuid(), approval_token_expires_at = now() + interval '20 days', status = 'confirmed', pricing = pricing || '{"total":118000}' where id = pg_temp.id(p_k); end $$;
create or replace function pg_temp.ms(p_k text) returns void language sql as $$ insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id(p_k), l, a, 'due', s, current_date + s * 10, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 40000, 1), ('Second', 40000, 2), ('Final', 38000, 3)) x(l, a, s) $$;
select pg_temp.lkev('lk0');
select pg_temp.eq('G1 nothing paid, no plan: the whole quote', (pg_temp.lk('lk0') ->> 'amount')::numeric::int::text, '118000');
select pg_temp.eq('G2 paid in full: settled, nothing left', pg_temp.st('lk0', 'pay_r307a', 118000), 'settled 0');
select pg_temp.eq('G3 asked again: already paid', pg_temp.lk('lk0') ->> 'action', 'paid');
select pg_temp.lkev('lk1'); select pg_temp.login('a_admin@a.test');
select pg_temp.pay('lk1', 40000); select pg_temp.su(); update public.quotes set approval_status = 'paid' where id = pg_temp.id('lk1');
select pg_temp.eq('G4 40,000 advance recorded: the link is for 78,000', (pg_temp.lk('lk1') ->> 'amount')::numeric::int::text, '78000');
select pg_temp.eq('G5 the same link is given back, not a second one', pg_temp.lk('lk1') ->> 'action', 'reuse');
select pg_temp.eq('G6 78,000 settles the quote', pg_temp.st('lk1', 'pay_r307b', 78000), 'settled 0');
select pg_temp.eq('G7 the same payment told twice changes nothing', pg_temp.st('lk1', 'pay_r307b', 78000) || ' ' || (select sum(amount)::int from public.quote_payments where quote_id = pg_temp.id('lk1') and status = 'paid'), 'replay 118000');
select pg_temp.lkev('lk2'); select pg_temp.ms('lk2');
select pg_temp.eq('G8 with a plan: the first instalment', (select (r ->> 'amount')::numeric::int || ' ' || (r ->> 'label') || ' ' || (r ->> 'balance')::numeric::int from pg_temp.lk('lk2') r), '40000 Advance 118000');
select pg_temp.eq('G9 a wrong amount is put aside, never booked', pg_temp.st('lk2', 'pay_r307c', 39000), 'reconcile amount_mismatch');
select pg_temp.eq('G10 the right amount books the instalment', pg_temp.st('lk2', 'pay_r307d', 40000), 'settled 78000');
select pg_temp.eq('G10b and marks it paid', (select string_agg(status, ',' order by seq) from public.payment_milestones where quote_id = pg_temp.id('lk2')), 'paid,due,due');
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('lk2', 10000); select pg_temp.su();
select pg_temp.eq('G11 second instalment part paid by cash: the link is for the 30,000 left of it', (pg_temp.lk('lk2') ->> 'amount')::numeric::int::text, '30000');
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('lk2', 50000); select pg_temp.su();
select pg_temp.eq('G12 cash of 50,000 came after the link was made, 18,000 is left: the link money is put aside, not over-booked', pg_temp.st('lk2', 'pay_r307e', 30000) || ' ' || (select sum(amount)::int from public.quote_payments where quote_id = pg_temp.id('lk2') and status = 'paid'), 'reconcile overpayment 100000');
select pg_temp.eq('G13 a new link asks for the 18,000', (pg_temp.lk('lk2') ->> 'amount')::numeric::int::text, '18000');
select pg_temp.eq('G14 and completes the plan', pg_temp.st('lk2', 'pay_r307f', 18000), 'settled 0');
select pg_temp.eq('G14b every instalment is paid', (select string_agg(status, ',' order by seq) from public.payment_milestones where quote_id = pg_temp.id('lk2')), 'paid,paid,paid');
select pg_temp.lkev('lk3'); update public.quotes set approval_status = 'sent' where id = pg_temp.id('lk3');
select pg_temp.eq('G15 not approved: no link', pg_temp.lk('lk3') ->> 'action', 'not_approved');

select pg_temp.lkev('lk4'); select pg_temp.ms('lk4');
select pg_temp.eq('G16 a payment without a known link: 1,18,000 is the whole balance and is booked whole', (public.razorpay_settle(pg_temp.id('lk4'), null, 'pay_r307g', 11800000, 'payment.captured') ->> 'amount')::numeric::int::text, '118000');
select pg_temp.lkev('lk5'); select pg_temp.ms('lk5');
select pg_temp.eq('G17 any other amount is put aside, never booked short', public.razorpay_settle(pg_temp.id('lk5'), null, 'pay_r307h', 9000000, 'payment.captured') ->> 'reason', 'amount_mismatch');

-- ---- H) a subscription payment in dollars --------------------------------------------------------------------------------------------
select pg_temp.su(); do $$ begin perform set_config('request.jwt.claims', '{"role":"service_role"}', false); end $$;
select pg_temp.eq('H1 kept once', (public.hq_payment_review_add('pay_USD1', 'b0000000-0000-4000-8000-000000000001', 4900, 'usd', current_date, 'sub_X1') ->> 'result') || ' ' || (public.hq_payment_review_add('pay_USD1', 'b0000000-0000-4000-8000-000000000001', 4900, 'USD') ->> 'result'), 'recorded replay');
select pg_temp.eq('H2 nothing booked, the plan is not switched on', (select count(*)::text from public.subscription_payments where provider_payment_id = 'pay_USD1'), '0');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('H3 a studio can neither write, read nor tick it off', pg_temp.try('select public.hq_payment_review_add(''p'', null, 1, ''USD'')') like '42501%' and pg_temp.try('select 1 from public.hq_payment_reviews') like '42501%' and pg_temp.try('select public.hq_payment_review_done(gen_random_uuid())') like '42501%');
select pg_temp.su();
do $$ declare u uuid; begin   -- an HQ owner and an HQ viewer (two-step done)
  insert into public.platform_admins(email, role) values ('admin@helm.events', 'owner'), ('r307view@helm.events', 'viewer') on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false, role = case email when 'admin@helm.events' then 'owner' else 'viewer' end where email in ('admin@helm.events', 'r307view@helm.events');
  select id into u from auth.users where email = 'admin@helm.events'; if u is null then u := auth.seed_user('admin@helm.events'); end if;
  select id into u from auth.users where email = 'r307view@helm.events'; if u is null then u := auth.seed_user('r307view@helm.events'); end if; end $$;
create or replace function pg_temp.hq(p_email text) returns void language plpgsql as $$ begin perform pg_temp.login(p_email);
  perform set_config('request.jwt.claims', (current_setting('request.jwt.claims')::jsonb || '{"aal":"aal2"}')::text, false); end $$;
select pg_temp.hq('admin@helm.events');
insert into _kv select 'hq', (public.hq_today_panel() -> 'payment_reviews')::text;
select pg_temp.eq('H4 HQ sees it in Today', (select (r ->> 'amount')::numeric::int || ' ' || (r ->> 'currency') || ' ' || (r ->> 'ref') from _kv, jsonb_array_elements(v::jsonb) r where k = 'hq'), '49 USD pay_USD1');
select pg_temp.hq('r307view@helm.events');
select pg_temp.res('H4b an HQ viewer cannot tick it off', pg_temp.try(format('select public.hq_payment_review_done(%L)', (select v::jsonb -> 0 ->> 'id' from _kv where k = 'hq'))) like '42501%');
select pg_temp.hq('admin@helm.events');
select pg_temp.eq('H5 and ticks it off', public.hq_payment_review_done((select (v::jsonb -> 0 ->> 'id')::uuid from _kv where k = 'hq'), 'activated by hand') ->> 'result' || jsonb_array_length(public.hq_today_panel() -> 'payment_reviews')::text, 'done0');

-- ---- I) Assign and send tasks switched off ---------------------------------------------------------------------------------------------
select pg_temp.su(); select pg_temp.ev('task', 1000, 18, 'IN', 'INR', 30);
delete from public.role_access where org_id = 'a0000000-0000-4000-8000-000000000001' and role = 'sales' and area in ('staff', 'tasks', 'quotes');
insert into public.role_access(org_id, role, area, can_view, can_edit) values ('a0000000-0000-4000-8000-000000000001', 'sales', 'staff', true, true), ('a0000000-0000-4000-8000-000000000001', 'sales', 'quotes', true, true);
create or replace function pg_temp.ti(p_t text) returns text language plpgsql as $$ begin insert into public.event_tasks(quote_id, category, title, status) values (pg_temp.id('task'), 'Decor', p_t, 'unassigned'); return 'ok'; exception when others then return sqlstate; end $$;
create or replace function pg_temp.tu() returns int language plpgsql as $$ declare n int; begin update public.event_tasks set note = 'n' where quote_id = pg_temp.id('task'); get diagnostics n = row_count; return n; exception when insufficient_privilege then return -1; end $$;
grant execute on function pg_temp.ti(text) to authenticated; grant execute on function pg_temp.tu() to authenticated;
select pg_temp.login('a_staff@a.test');
select pg_temp.eq('I1 Staff change rights, no own switch: as today', pg_temp.ti('one') || pg_temp.tu(), 'ok1');
select pg_temp.su(); insert into public.role_access(org_id, role, area, can_view, can_edit) values ('a0000000-0000-4000-8000-000000000001', 'sales', 'tasks', true, false); select pg_temp.login('a_staff@a.test');
select pg_temp.eq('I2 switched off: no direct new task and no direct change', pg_temp.ti('two') || ' ' || pg_temp.tu(), '42501 -1');
select pg_temp.eq('I2b nothing changed', (select string_agg(title || coalesce(note, ''), ',') from public.event_tasks where quote_id = pg_temp.id('task')), 'onen');
select pg_temp.eq('I3 they still see the tasks', (select count(*)::text from public.event_tasks where quote_id = pg_temp.id('task')), '1');
select pg_temp.su(); update public.role_access set can_edit = true where org_id = 'a0000000-0000-4000-8000-000000000001' and role = 'sales' and area = 'tasks'; select pg_temp.login('a_staff@a.test');
select pg_temp.eq('I4 switched on: works, also through the app function', pg_temp.ti('three') || pg_temp.try(format('select public.assign_tasks(%L, ''Decor'', array[''four''], null, ''Ravi'', ''+919000000333'')', pg_temp.id('task'))), 'ok');
select pg_temp.login('a_admin@a.test'); select pg_temp.eq('I5 admin as before', pg_temp.ti('five'), 'ok');
select pg_temp.login('b_admin@b.test'); select pg_temp.res('I6 another studio still cannot', pg_temp.ti('six') <> 'ok' and pg_temp.tu() <= 0);

select pg_temp.su();
select name, result from _rs order by n;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R307-FINISH: ALL PASS (' || count(*) || '/' || count(*) || ')' else 'R307-FINISH: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end from _rs;
rollback;
