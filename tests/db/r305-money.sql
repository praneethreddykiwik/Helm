-- r305-money.sql -- R305 (0480): money fixes of the 16 Dec 2026 review. Every figure below is worked out by hand.
-- 18% GST inside 1,18,000 = 1,00,000 + 18,000. 5% VAT inside 1,05,000 = 1,00,000 + 5,000. Local disposable PG only. Fake data only. Rolled back.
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
    values ('R305-' || p_k, 'R305 ' || p_k, jsonb_build_object('name', 'Client ' || p_k), 'confirmed', 'settlement', 'approved', public.studio_today(p_org) + p_days, now(), p_org,
            jsonb_build_object('subtotal', case when p_incl then p_ex * (1 + p_pct / 100) else p_ex end, 'discount', 0, 'gstPct', p_pct, 'taxCountry', p_cc, 'currency', p_cur) || case when p_incl then '{"taxInclusive":true}'::jsonb else '{}'::jsonb end)
    returning id into v;
  delete from public.payment_milestones where quote_id = v;
  insert into _kv values (p_k, v::text); return v;
end $$;
create or replace function pg_temp.pay(p_k text, p_amt numeric) returns text language plpgsql as $$
begin return pg_temp.try(format('select public.record_settlement_payment(%L::uuid, %s, ''cash'', null, null, null, %L)', pg_temp.id(p_k), p_amt, 'r305pay-' || gen_random_uuid())); end $$;
-- a refund the way the page does it: entered, approved, done
create or replace function pg_temp.refund(p_k text, p_amt numeric, p_to text default 'processed') returns text language plpgsql as $$
declare v uuid; e text := ''; begin
  insert into public.event_refunds(quote_id, kind, amount, reason) values (pg_temp.id(p_k), 'refund', p_amt, 'r305') returning id into v;
  update public.event_refunds set status = 'approved' where id = v;
  if p_to = 'processed' then update public.event_refunds set status = 'processed' where id = v; end if;
  return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.change(p_k text, p_amt numeric) returns text language plpgsql as $$
declare v uuid; begin
  insert into public.change_requests(quote_id, title, price_delta, cost_delta) values (pg_temp.id(p_k), 'r305 change', p_amt, 0) returning id into v;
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

-- ---- A) the normal cases stay as they were ---------------------------------------------------------------------------------------
select pg_temp.ev('plain', 100000, 18); select pg_temp.login('a_admin@a.test');
select pg_temp.eq('A1 plain, nothing paid', pg_temp.fig('plain'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 118000.00/118000.00/118000.00/118000.00 gst 18000.00 now 0.00');
select pg_temp.pay('plain', 59000);
select pg_temp.eq('A2 part payment 59,000', pg_temp.fig('plain'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 59000.00/59000.00/59000.00/59000.00 gst 18000.00 now 59000.00');
select pg_temp.change('plain', 23600);
select pg_temp.eq('A3 change order up 23,600 = 20,000 + 3,600', pg_temp.fig('plain'), 'rev 120000.00 tax 21600.00 ref 0.00 profit 120000.00 owed 82600.00/82600.00/82600.00/82600.00 gst 21600.00 now 59000.00');
select pg_temp.change('plain', -11800);
select pg_temp.eq('A4 change order down 11,800, nothing overpaid', pg_temp.fig('plain'), 'rev 110000.00 tax 19800.00 ref 0.00 profit 110000.00 owed 70800.00/70800.00/70800.00/70800.00 gst 19800.00 now 59000.00');
select pg_temp.ev('good', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('good', 118000); select pg_temp.refund('good', 11800);
select pg_temp.eq('A5 goodwill refund, price unchanged: takes 10,000 + 1,800 GST off, no new debt', pg_temp.fig('good'), 'rev 100000.00 tax 18000.00 ref 10000.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 16200.00 now 106200.00');

-- ---- B) refund, then the lower price (money-0) -----------------------------------------------------------------------------------
select pg_temp.ev('cut', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('cut', 118000);
select pg_temp.res('B1 a cut below what was paid still asks for a refund first', pg_temp.change('cut', -11800) like '23514%refund first%');
select pg_temp.refund('cut', 11800);
select pg_temp.eq('B2 the same cut is accepted after the refund', pg_temp.change('cut', -11800), '');
select pg_temp.eq('B3 kept 1,06,200 = 90,000 + 16,200, nothing owed', pg_temp.fig('cut'), 'rev 90000.00 tax 16200.00 ref 0.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 16200.00 now 106200.00');
select pg_temp.eq('B4 the cash explanation adds up with nothing unexplained', (public.event_money_cash(pg_temp.id('cut')) #>> '{explain,other}')::numeric::int::text, '0');
select pg_temp.change('cut', 11800);
select pg_temp.eq('B5 a later extra of 11,800 is due', pg_temp.fig('cut'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 11800.00/11800.00/11800.00/11800.00 gst 18000.00 now 106200.00');
select pg_temp.eq('B6 more than that is still refused', left(pg_temp.pay('cut', 12800), 5), '23514');
select pg_temp.eq('B7 and can be paid', pg_temp.pay('cut', 11800), '');
select pg_temp.eq('B8 settled', pg_temp.fig('cut'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 0.00/0.00/0.00/0.00 gst 18000.00 now 118000.00');
select pg_temp.ev('part', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('part', 118000); select pg_temp.refund('part', 20000); select pg_temp.change('part', -11800);
select pg_temp.eq('B9 refund 20,000, cut 11,800: 8,200 stays a discount (6,949.15 + 1,250.85)', pg_temp.fig('part'), 'rev 90000.00 tax 16200.00 ref 6949.15 profit 83050.85 owed 0.00/0.00/0.00/0.00 gst 14949.15 now 98000.00');
select pg_temp.ev('late', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('late', 118000); select pg_temp.refund('late', 11800, 'approved'); select pg_temp.change('late', -11800);
update public.event_refunds set status = 'processed' where quote_id = pg_temp.id('late');
select pg_temp.eq('B10 refund paid out after the cut', pg_temp.fig('late'), 'rev 90000.00 tax 16200.00 ref 0.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 16200.00 now 106200.00');
select pg_temp.ev('price', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('price', 118000); select pg_temp.refund('price', 11800);
update public.quotes set pricing = pricing || '{"subtotal":90000}' where id = pg_temp.id('price');
select pg_temp.eq('B11 price lowered on the quote itself', pg_temp.fig('price'), 'rev 90000.00 tax 16200.00 ref 0.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 16200.00 now 106200.00');
update public.quotes set pricing = pricing || '{"subtotal":100000}' where id = pg_temp.id('price');
select pg_temp.eq('B12 price raised again: the 11,800 is due again', pg_temp.fig('price'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 11800.00/11800.00/11800.00/11800.00 gst 18000.00 now 106200.00');
select pg_temp.ev('aed', 100000, 5, 'AE', 'AED', -3, 'a0000000-0000-4000-8000-000000000001', true); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('aed', 105000); select pg_temp.refund('aed', 10500); select pg_temp.change('aed', -10500);
select pg_temp.eq('B13 AED, tax inclusive 5%: 94,500 = 90,000 + 4,500', pg_temp.fig('aed'), 'rev 90000.00 tax 4500.00 ref 0.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 4500.00 now 94500.00');
select pg_temp.ev('tds0', 100000, 18); select pg_temp.login('a_admin@a.test'); select public.client_tds_record(pg_temp.id('tds0'), 2000, '194C', 2); select pg_temp.pay('tds0', 116000); select pg_temp.refund('tds0', 11800); select pg_temp.change('tds0', -11800);
select pg_temp.eq('B14 with client TDS 2,000', pg_temp.fig('tds0'), 'rev 90000.00 tax 16200.00 ref 0.00 profit 90000.00 owed 0.00/0.00/0.00/0.00 gst 16200.00 now 104200.00');
select pg_temp.ev('rev', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('rev', 59000); select pg_temp.pay('rev', 59000); select pg_temp.refund('rev', 11800); select pg_temp.change('rev', -11800);
select public.payment_reverse((select id from public.quote_payments where quote_id = pg_temp.id('rev') order by created_at limit 1), 'cheque bounced', 'r305-reverse-1');
select pg_temp.eq('B15 one receipt of 59,000 reversed after the cut: 59,000 is due', pg_temp.fig('rev'), 'rev 90000.00 tax 16200.00 ref 0.00 profit 90000.00 owed 59000.00/59000.00/59000.00/59000.00 gst 16200.00 now 47200.00');
-- data from before this release (nothing noted on the refund): still right, and kept when an extra comes later
select pg_temp.ev('old', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('old', 118000); select pg_temp.refund('old', 11800); select pg_temp.change('old', -11800);
select pg_temp.su(); update public.event_refunds set settles_overpaid = 0 where quote_id = pg_temp.id('old'); select pg_temp.login('a_admin@a.test');
select pg_temp.change('old', 11800);
select pg_temp.eq('B16 old rows: a later extra is due', pg_temp.fig('old'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 11800.00/11800.00/11800.00/11800.00 gst 18000.00 now 106200.00');
update public.event_refunds set settles_overpaid = 5 where quote_id = pg_temp.id('good');
select pg_temp.res('B17 the app can not write the new column', (select settles_overpaid = 0 from public.event_refunds where quote_id = pg_temp.id('good')));

-- the client's own pages: schedule, paid status, booklet (after the refund + cut + extra of B5-B8 and B3)
select pg_temp.su(); update public.quotes set approval_token = gen_random_uuid(), approval_token_expires_at = now() + interval '30 days', event_date = current_date + 30 where id in (pg_temp.id('late'), pg_temp.id('old'));
select pg_temp.eq('B18 client schedule and paid status: 1,06,200 paid', (public.public_payment_schedule((select approval_token from public.quotes where id = pg_temp.id('late'))) ->> 'paid')::numeric::int || ' ' || (public.public_quote_paid_status((select approval_token from public.quotes where id = pg_temp.id('late'))) ->> 'paid')::numeric::int, '106200 106200');
select pg_temp.eq('B19 client booklet: no credit; after the extra 11,800 is due', (public._bk_payments(pg_temp.id('late'), 'a0000000-0000-4000-8000-000000000001', '{}') ->> 'outstanding')::numeric::int || ' ' || (public._bk_payments(pg_temp.id('old'), 'a0000000-0000-4000-8000-000000000001', '{}') ->> 'outstanding')::numeric::int, '0 11800');

-- ---- C) Paid on a part-paid instalment (money-1) ---------------------------------------------------------------------------------
select pg_temp.ev('ms', 100000, 18); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id('ms'), l, a, 'due', s, public.studio_today('a0000000-0000-4000-8000-000000000001') + s * 10, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 35400, 1), ('Second', 59000, 2), ('Final', 23600, 3)) x(l, a, s);
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('ms', 20000);
insert into _kv select 'ms1', id::text from public.payment_milestones where quote_id = pg_temp.id('ms') and label = 'Advance';
insert into _kv select 'ms2', id::text from public.payment_milestones where quote_id = pg_temp.id('ms') and label = 'Second';
insert into _kv select 'ms3', id::text from public.payment_milestones where quote_id = pg_temp.id('ms') and label = 'Final';
select pg_temp.eq('C1 20,000 paid of 35,400: Paid records 15,400', public.settle_milestone(pg_temp.id('ms1'), 'upi', 'r305-ms1-key') ->> 'amount', '15400.00');
select pg_temp.eq('C2 outstanding 82,600', (public.payment_schedule_for_quote(pg_temp.id('ms')) ->> 'outstanding')::numeric::int::text, '82600');
select pg_temp.eq('C3 the same click again adds nothing', public.settle_milestone(pg_temp.id('ms1'), 'upi', 'r305-ms1-key') ->> 'idempotent_replay', 'true');
select pg_temp.eq('C4 Undo paid takes the 15,400 back', (public.milestone_undo_paid(pg_temp.id('ms1'), 'wrong client', 'r305-undo-key') ->> 'amount')::numeric::int::text, '-15400');
select pg_temp.eq('C5 and the instalment is open again, 98,000 due', (select status from public.payment_milestones where id = pg_temp.id('ms1')) || ' ' || (public.payment_schedule_for_quote(pg_temp.id('ms')) ->> 'outstanding')::numeric::int::text, 'due 98000');
select public.settle_milestone(pg_temp.id('ms1'), 'cash', 'r305-ms1-key2');
select pg_temp.eq('C6 an untouched instalment is recorded in full', public.settle_milestone(pg_temp.id('ms2'), 'cash', 'r305-ms2-key') ->> 'amount', '59000');
select public.client_tds_record(pg_temp.id('ms'), 2000, '194C', 2);
select pg_temp.eq('C7 the schedule row shows 21,600 left after 2,000 TDS', (select (r ->> 'remaining')::numeric::int::text from jsonb_array_elements(public.payment_schedule_for_quote(pg_temp.id('ms')) -> 'rows') r where r ->> 'label' = 'Final'), '21600');
select pg_temp.eq('C8 and Paid records 21,600', public.settle_milestone(pg_temp.id('ms3'), 'cash', 'r305-ms3-key') ->> 'amount', '21600.00');
select pg_temp.eq('C9 settled: 1,16,000 + 2,000', (public.close_event_blockers(pg_temp.id('ms')) ->> 'paid')::numeric::int || ' ' || (public.close_event_blockers(pg_temp.id('ms')) ->> 'balance_owed')::numeric::int, '116000 0');

-- both instalments of 59,000 paid, refund + cut of 11,800, then an extra of 11,800 as its own instalment: 5,000 and then the last 6,800 of it
select pg_temp.ev('ext', 100000, 18); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id('ext'), l, 59000, 'due', s, public.studio_today('a0000000-0000-4000-8000-000000000001') - 20 + s, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 1), ('Final', 2)) x(l, s);
select pg_temp.login('a_admin@a.test');
select public.settle_milestone((select id from public.payment_milestones where quote_id = pg_temp.id('ext') and label = 'Advance'), 'upi', 'r305-ext-key1'), public.settle_milestone((select id from public.payment_milestones where quote_id = pg_temp.id('ext') and label = 'Final'), 'upi', 'r305-ext-key2');
select pg_temp.refund('ext', 11800); select pg_temp.change('ext', -11800); select pg_temp.change('ext', 11800);
insert into public.payment_milestones(quote_id, label, amount, seq, due_date) values (pg_temp.id('ext'), 'Extra', 11800, 3, current_date - 2);
insert into _kv select 'ext3', id::text from public.payment_milestones where quote_id = pg_temp.id('ext') and label = 'Extra';
create or replace function pg_temp.rem(p_k text, p_l text) returns text language sql as $$ select (r ->> 'remaining')::numeric::int::text || ' ' || (public.payment_schedule_for_quote(pg_temp.id(p_k)) ->> 'outstanding')::numeric::int from jsonb_array_elements(public.payment_schedule_for_quote(pg_temp.id(p_k)) -> 'rows') r where r ->> 'label' = p_l $$;
select pg_temp.eq('C10 the extra is fully open', pg_temp.rem('ext', 'Extra'), '11800 11800');
select pg_temp.pay('ext', 5000);
select pg_temp.eq('C11 after 5,000: 6,800 left on the instalment and on the event', pg_temp.rem('ext', 'Extra'), '6800 6800');
select pg_temp.eq('C12 the dashboard says the same', (select (o ->> 'balance')::numeric::int::text from jsonb_array_elements(public.dashboard_money_for(12, 'INR') -> 'overdue') o where o ->> 'milestone_id' = pg_temp.id('ext3')::text), '6800');
select pg_temp.eq('C13 Paid on it records 6,800', (public.settle_milestone(pg_temp.id('ext3'), 'cash', 'r305-ext-key3') ->> 'amount')::numeric::int::text, '6800');
select pg_temp.eq('C14 settled', pg_temp.fig('ext'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 0.00/0.00/0.00/0.00 gst 18000.00 now 118000.00');
-- the cut while the plan is still open (not marked paid): 1,06,200 kept covers the first 59,000 and 47,200 of the second
select pg_temp.ev('opn', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('opn', 118000); select pg_temp.refund('opn', 11800); select pg_temp.change('opn', -11800); select pg_temp.change('opn', 11800);
select pg_temp.su(); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id('opn'), l, 59000, 'due', s, current_date + s, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 1), ('Final', 2)) x(l, s);
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('C15 open plan: 11,800 left on the last instalment', pg_temp.rem('opn', 'Final'), '11800 11800');

-- ---- D) cancelled events (money-2, money-11) -------------------------------------------------------------------------------------
select pg_temp.ev('can', 100000, 18, 'IN', 'INR', -3); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  values (pg_temp.id('can'), 'Balance', 59000, 'due', 2, public.studio_today('a0000000-0000-4000-8000-000000000001') - 2, 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('can', 59000); select public.cancel_event(pg_temp.id('can'), 'client called it off');
select pg_temp.eq('D1 cancelled, 59,000 kept = 50,000 + 9,000, nothing owed', pg_temp.fig('can'), 'rev 50000.00 tax 9000.00 ref 0.00 profit 50000.00 owed 0.00/0.00/0.00/0.00 gst 9000.00 now 59000.00');
select pg_temp.res('D2 no collect reminder, nothing still to come', not (public.event_money_header(pg_temp.id('can')) -> 'attention')::text like '%collect%' and (public.event_money_cash(pg_temp.id('can')) #>> '{totals,to_come}')::numeric = 0 and public.payment_schedule_for_quote(pg_temp.id('can')) ->> 'next' is null);
select pg_temp.refund('can', 59000);
select pg_temp.eq('D3 fully refunded: earned nothing', pg_temp.fig('can'), 'rev 0.00 tax 0.00 ref 0.00 profit 0.00 owed 0.00/0.00/0.00/0.00 gst 0.00 now 0.00');
select pg_temp.eq('D4 closes without an override', pg_temp.try(format('select public.close_event(%L, true)', pg_temp.id('can'))), '');
select pg_temp.su(); select pg_temp.eq('D5 the frozen version says 0 too', (select (pnl ->> 'net_profit')::numeric::int::text from public.event_pnl_snapshots where quote_id = pg_temp.id('can') order by version desc limit 1), '0');
select pg_temp.ev('back', 100000, 18); select pg_temp.login('a_admin@a.test'); select pg_temp.pay('back', 59000); select public.cancel_event(pg_temp.id('back'), 'mistake by the office');
select pg_temp.su(); update public.quotes set status = 'confirmed' where id = pg_temp.id('back'); select pg_temp.login('a_admin@a.test');
select pg_temp.eq('D6 restored: the full figures are back', pg_temp.fig('back'), 'rev 100000.00 tax 18000.00 ref 0.00 profit 100000.00 owed 59000.00/59000.00/59000.00/59000.00 gst 18000.00 now 59000.00');
select pg_temp.ev('canv', 100000, 18); insert into public.event_resources(quote_id, kind, label, cost, advance, status, org_id) values (pg_temp.id('canv'), 'sound', 'Sound R305', 5000, 5000, 'booked', 'a0000000-0000-4000-8000-000000000001');
insert into public.vendor_bills(quote_id, booking_id, amount, org_id) select quote_id, id, 5000, org_id from public.event_resources where quote_id = pg_temp.id('canv');
insert into public.vendor_payouts(bill_id, org_id, amount, source, method) select b.id, b.org_id, 5000, 'advance', 'Advance' from public.vendor_bills b where b.quote_id = pg_temp.id('canv') and not exists (select 1 from public.vendor_payouts p where p.bill_id = b.id);
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('canv', 59000); select pg_temp.su(); update public.quotes set status = 'cancelled' where id = pg_temp.id('canv');
select pg_temp.eq('D7 advance on a bill counted once: 50,000 - 5,000', (public._r372_cancelled_row(pg_temp.id('canv'), 'a0000000-0000-4000-8000-000000000001') ->> 'vendors')::numeric::int || ' ' || (public._r372_cancelled_row(pg_temp.id('canv'), 'a0000000-0000-4000-8000-000000000001') ->> 'net_profit')::numeric::int, '5000 45000');

-- ---- E) credit on account (money-5) ----------------------------------------------------------------------------------------------
select pg_temp.ev('cred', 100000, 18); select pg_temp.login('a_admin@a.test');
select public.record_payment_with_credit(pg_temp.id('cred'), 130000, 'upi', null, 'r305-credit-1');
select pg_temp.eq('E1 1,30,000 came in, 12,000 owed back, profit unchanged', (select (c #>> '{totals,came_in}')::numeric::int || ' ' || (c #>> '{owes,you_owe}')::numeric::int || ' ' || (c #>> '{owes,credits,total}')::numeric::int || ' ' || (c #>> '{totals,cash_left}')::numeric::int || ' ' || (c #>> '{explain,profit}')::numeric::int || ' ' || (c #>> '{explain,other}')::numeric::int from public.event_money_cash(pg_temp.id('cred')) c), '130000 12000 12000 118000 100000 0');
select pg_temp.su();
select pg_temp.eq('E2 the closing list warns, it does not block', (select c ->> 'status' || ' ' || (c ->> 'amount')::numeric::int from jsonb_array_elements(public._r22_close_checks(pg_temp.id('cred'), 'a0000000-0000-4000-8000-000000000001') -> 'checks') c where c ->> 'key' = 'refunds') || ' ' || (select count(*) from jsonb_array_elements(public._r22_close_checks(pg_temp.id('cred'), 'a0000000-0000-4000-8000-000000000001') -> 'failed') c where c ->> 'key' = 'refunds'), 'warn 12000 0');
select pg_temp.eq('E3 no credit: the check is green', (select c ->> 'status' from jsonb_array_elements(public._r22_close_checks(pg_temp.id('cut'), 'a0000000-0000-4000-8000-000000000001') -> 'checks') c where c ->> 'key' = 'refunds'), 'ok');
select pg_temp.login('a_admin@a.test');
select public.money_credit_refund((select (public.money_credits_list(pg_temp.id('cred')) #>> '{rows,0,id}')::uuid), 'sent back by UPI', null);
select pg_temp.eq('E4 given back: in 1,30,000, out 12,000, nothing owed', (select (c #>> '{totals,came_in}')::numeric::int || ' ' || (c #>> '{totals,went_out}')::numeric::int || ' ' || (c #>> '{owes,you_owe}')::numeric::int || ' ' || (c #>> '{totals,cash_now}')::numeric::int from public.event_money_cash(pg_temp.id('cred')) c), '130000 12000 0 118000');

-- ---- F) a cancelled vendor booking with an advance (money-10) --------------------------------------------------------------------
select pg_temp.ev('adv', 100000, 18); insert into public.event_resources(quote_id, kind, label, cost, advance, status, org_id) values (pg_temp.id('adv'), 'sound', 'Stage R305', 20000, 5000, 'booked', 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('F1 booked: cost 20,000, the advance is cash out', (public.event_money_header(pg_temp.id('adv')) ->> 'profit')::numeric::int || ' ' || (public.event_money_cash(pg_temp.id('adv')) #>> '{totals,went_out}')::numeric::int, '80000 5000');
update public.event_resources set status = 'cancelled' where quote_id = pg_temp.id('adv');
select pg_temp.eq('F2 cancelled: the 5,000 stays a cost and cash out', (public.event_money_header(pg_temp.id('adv')) ->> 'profit')::numeric::int || ' ' || (public.event_money_cash(pg_temp.id('adv')) #>> '{totals,went_out}')::numeric::int, '95000 5000');
update public.event_resources set advance = 0 where quote_id = pg_temp.id('adv');
select pg_temp.eq('F3 returned (advance 0): no cost left', (public.event_money_header(pg_temp.id('adv')) ->> 'profit')::numeric::int || ' ' || (public.event_money_cash(pg_temp.id('adv')) #>> '{totals,went_out}')::numeric::int, '100000 0');

-- ---- G) overdue lists (money-3, money-6) -----------------------------------------------------------------------------------------
select pg_temp.ev('od', 100000, 18); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id('od'), l, a, st, s, public.studio_today('a0000000-0000-4000-8000-000000000001') - 20 + s, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 35400, 'due', 1), ('Advance', 35400, 'waived', 2), ('Second', 59000, 'due', 3), ('Final', 23600, 'due', 4)) x(l, a, st, s);
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('od', 118000);
create or replace function pg_temp.od(p_k text) returns text language sql as $$
  select coalesce((select string_agg(o ->> 'label' || ' ' || (o ->> 'balance')::numeric::int, ',' order by o ->> 'due_date') from jsonb_array_elements(public.dashboard_money_for(12, 'INR') -> 'overdue') o where o ->> 'quote_id' = pg_temp.id(p_k)::text), '-')
    || ' | ' || coalesce((select string_agg(o ->> 'label' || ' ' || (o ->> 'balance')::numeric::int, ',' order by o ->> 'due_date') from jsonb_array_elements(public.insights_overview(current_date - 30, current_date, 'INR') #> '{payments,overdue,list}') o where o ->> 'quote_id' = pg_temp.id(p_k)::text), '-') $$;
select pg_temp.eq('G1 fully paid with a voided row: nothing overdue', pg_temp.od('od'), '- | -');
select pg_temp.ev('od2', 100000, 18); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  values (pg_temp.id('od2'), 'Advance', 35400, 'due', 1, public.studio_today('a0000000-0000-4000-8000-000000000001') - 10, 'a0000000-0000-4000-8000-000000000001');
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('od2', 35400);
insert into public.payment_milestones(quote_id, label, amount, seq, due_date) values (pg_temp.id('od2'), 'Extra lights', 11800, 0, current_date + 30);
select pg_temp.eq('G2 a hand-added row (seq 0) does not reopen the paid advance', pg_temp.od('od2'), '- | -');
select pg_temp.ev('od3', 100000, 18); insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
  select pg_temp.id('od3'), l, a, 'due', s, public.studio_today('a0000000-0000-4000-8000-000000000001') - 20 + s, 'a0000000-0000-4000-8000-000000000001' from (values ('Advance', 35400, 1), ('Second', 59000, 2), ('Final', 23600, 3)) x(l, a, s);
select pg_temp.login('a_admin@a.test'); select pg_temp.pay('od3', 55400);
select pg_temp.eq('G3 really overdue rows still show: 39,000 + 23,600', pg_temp.od('od3'), 'Second 39000,Final 23600 | Second 39000,Final 23600');
insert into _kv select 'out0', public.dashboard_money_for(12, 'INR') #>> '{totals,outstanding}';
select public.client_tds_record(pg_temp.id('od3'), 2000, '194C', 2); select pg_temp.pay('od3', 60600);
select pg_temp.eq('G4 paid 1,16,000 + TDS 2,000: nothing overdue', pg_temp.od('od3'), '- | -');
select pg_temp.eq('G5 outstanding fell by the whole 62,600', ((select v::numeric from _kv where k = 'out0') - (public.dashboard_money_for(12, 'INR') #>> '{totals,outstanding}')::numeric)::int::text, '62600');
select pg_temp.eq('G6 Insights rows: 0 outstanding', (select (e ->> 'outstanding')::numeric::int::text from jsonb_array_elements(public.insights_events(current_date - 30, current_date) -> 'events') e where e ->> 'id' = pg_temp.id('od3')::text) || ' ' || (select (e ->> 'outstanding')::numeric::int::text from jsonb_array_elements(public.insights_event_costs(current_date - 30, current_date) -> 'events') e where e ->> 'id' = pg_temp.id('od3')::text), '0 0');

-- ---- H) closed events keep their frozen figures ----------------------------------------------------------------------------------
select pg_temp.su();
insert into public.event_closure(quote_id, org_id, closed_at) values (pg_temp.id('good'), 'a0000000-0000-4000-8000-000000000001', now()) on conflict (quote_id) do update set closed_at = now();
insert into public.event_pnl_snapshots(org_id, quote_id, version, reason, closed_at, pnl, money)
  values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('good'), 2, 'manual_freeze', now(), '{"net_profit": 77777, "revenue": 99999, "tax": 1, "rules": "r21"}'::jsonb, '{"rules":"r21"}'::jsonb);
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('H1 the frozen profit is shown as it was stored', (public.event_money_header(pg_temp.id('good')) ->> 'profit')::numeric::int::text, '77777');
select pg_temp.res('H2 a cost on a closed event is refused', pg_temp.try(format('insert into public.event_costs(quote_id, description, estimated) values (%L, ''late'', 5)', pg_temp.id('good'))) like '42501%closed%');

-- ---- I) country rules (gap_uae-6) ------------------------------------------------------------------------------------------------
select pg_temp.su(); delete from public.money_settings where org_id = 'b0000000-0000-4000-8000-000000000001';
select pg_temp.eq('I1 an Indian studio (or no country): TDS on', public._r372_cfg('b0000000-0000-4000-8000-000000000001') ->> 'tds_enabled', 'true');
update public.organizations set country = 'AE' where id = 'b0000000-0000-4000-8000-000000000001';
select pg_temp.eq('I2 a UAE studio: TDS off', public._r372_cfg('b0000000-0000-4000-8000-000000000001') ->> 'tds_enabled', 'false');
insert into public.money_settings(org_id, tds_enabled) values ('b0000000-0000-4000-8000-000000000001', true);
select pg_temp.eq('I3 a saved choice is kept', public._r372_cfg('b0000000-0000-4000-8000-000000000001') ->> 'tds_enabled', 'true');
select pg_temp.ev('uae', 100000, 5, 'AE', 'AED', -3, 'b0000000-0000-4000-8000-000000000001');
insert into public.vendor_bills(quote_id, amount, org_id, currency) values (pg_temp.id('uae'), 12000, 'b0000000-0000-4000-8000-000000000001', 'AED'); insert into public.vendor_bills(quote_id, amount, org_id, currency) values (pg_temp.id('plain'), 12000, 'a0000000-0000-4000-8000-000000000001', 'INR');
insert into _kv select 'bu', id::text from public.vendor_bills where quote_id = pg_temp.id('uae'); insert into _kv select 'bi', id::text from public.vendor_bills where quote_id = pg_temp.id('plain');
select pg_temp.login('b_admin@b.test');
select pg_temp.eq('I4 UAE: no 40A(3) cash warning', jsonb_array_length(public.vendor_bill_pay(pg_temp.id('bu'), 12000, 0, null, null, 'cash', null, 'r305-vpay-1') -> 'warnings')::text, '0');
select pg_temp.res('I5 another studio sees no money of studio A', public.event_money_cash(pg_temp.id('cut')) is null and public.event_money_header(pg_temp.id('cut')) is null);
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('I6 India: the cash warning stays', jsonb_array_length(public.vendor_bill_pay(pg_temp.id('bi'), 12000, 0, null, null, 'cash', null, 'r305-vpay-2') -> 'warnings')::text, '1');

-- ---- J) vendor invoice against the agreed price (stock-9) ------------------------------------------------------------------------
select pg_temp.su();
do $j$ declare v uuid; begin
  insert into public.vendor_requests(org_id, quote_id, vendor_name, what, when_at, agreed_amount, respond_by, status)
    values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('plain'), 'Tent R305', 'Tent', now() + interval '3 days', 50000, now() + interval '1 day', 'accepted') returning id into v;
  insert into _kv values ('vr', v::text);
  insert into public.vendor_invoices(org_id, quote_id, request_id, invoice_no, invoice_date, fy, taxable_amount, cgst, sgst, total_amount)
    values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('plain'), v, 'T-1', current_date, '2026-27', 50000, 4500, 4500, 59000) returning id into v;
  insert into _kv values ('vi', v::text); end $j$;
select pg_temp.login('a_admin@a.test');
create or replace function pg_temp.over() returns text language sql as $$ select (r ->> 'over_agreed') || ' ' || (r ->> 'billed')::numeric::int from jsonb_path_query(public.vendor_requests_list(pg_temp.id('plain')), 'strict $.**') r where jsonb_typeof(r) = 'object' and r ->> 'id' = pg_temp.id('vr')::text and r ? 'over_agreed' limit 1 $$;
select pg_temp.eq('J1 50,000 + 9,000 GST on 50,000 agreed is not above', pg_temp.over(), 'false 59000');
select pg_temp.eq('J2 and is approved without the extra tick', pg_temp.try(format('select public.vendor_invoice_review(%L, ''approve'')', pg_temp.id('vi'))), '');
select pg_temp.su(); alter table public.vendor_invoices disable trigger r452_invoice_price;
insert into public.vendor_invoices(org_id, quote_id, request_id, invoice_no, invoice_date, fy, taxable_amount, total_amount)
  values ('a0000000-0000-4000-8000-000000000001', pg_temp.id('plain'), pg_temp.id('vr'), 'T-2', current_date, '2026-27', 1000, 1000);
insert into _kv select 'vi2', id::text from public.vendor_invoices where invoice_no = 'T-2'; alter table public.vendor_invoices enable trigger r452_invoice_price;
select pg_temp.login('a_admin@a.test');
select pg_temp.eq('J3 a second bill that goes over is flagged', pg_temp.over(), 'true 60000');
select pg_temp.res('J4 and still needs the tick', pg_temp.try(format('select public.vendor_invoice_review(%L, ''approve'')', pg_temp.id('vi2'))) like '23514%51000.00%50000.00%');

select pg_temp.su();
select pg_temp.res('K1 the new helpers are server only', not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_r480\_%' and p.proname <> '_r480_tg_refund_col' and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))));
select n, name, result from _rs where result <> 'PASS' order by n;
select case when bool_and(result = 'PASS') then 'R305-MONEY: ALL PASS (' || count(*) || '/' || count(*) || ')' else 'R305-MONEY: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
