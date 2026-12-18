-- r305-stock.sql -- 0482: reserved stock is held until the last day, a part that came back never releases the rest, crew returns in
-- two trips, stuck lines can be finished by the office, + / - hides the cost, an open shift moves with the event.
-- After every step: what you own = free + reserved (not taken) + out, written off leaves what you own.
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
create or replace function pg_temp.err(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
-- one reservation as text: status|qty
create or replace function pg_temp.r(p_q text, p_i text) returns text language sql security definer as $$
  select string_agg(status || '|' || qty::text, ',' order by created_at) from public.inventory_reservations where quote_id = (select v from _kv where k = p_q) and item_id = (select v from _kv where k = p_i) $$;
-- one check-out as text: status|qty_in|written_off|what you own
create or replace function pg_temp.c(p_c text) returns text language sql security definer as $$
  select c.status || '|' || coalesce(c.qty_in, 0)::text || '|' || c.written_off::text || '|' || i.total_qty::text
    from public.inventory_checkouts c join public.inventory_items i on i.id = c.item_id where c.id = (select v from _kv where k = p_c) $$;
-- the books: free for another event today + held for this event + still out = what you own
create or replace function pg_temp.sum_ok(p_q text, p_i text) returns text language plpgsql security definer as $$
declare i uuid := (select v from _kv where k = p_i); q uuid := (select v from _kv where k = p_q); t numeric; o numeric; h numeric; f numeric; org uuid; begin
  select total_qty, org_id into t, org from public.inventory_items where id = i;
  select coalesce(sum(public._r24_not_back(qty_out, qty_in, written_off, qty_damaged)), 0) into o from public.inventory_checkouts where item_id = i and status in ('out', 'partial');
  select greatest(coalesce(sum(qty), 0) - o, 0) into h from public.inventory_reservations where item_id = i and quote_id = q and status in ('reserved', 'allocated');
  f := t - public._r374_load(i, (select v from _kv where k = 'OTHER'), org);
  return case when f + h + o = t then '' else format('own %s free %s held %s out %s', t, f, h, o) end; end $$;

do $$ declare o uuid; t date; v uuid; w uuid; k text; cr uuid; begin
  select org_id into o from public.profiles where id = (select id from auth.users where email = 'a_admin@a.test');
  t := public._a198_org_today(o); insert into _kv values ('org', o);
  insert into public.crew_members(name, phone, org_id) values ('R305 Ravi', '+919800030501', o) returning id into cr; insert into _kv values ('crew', cr);
  foreach k in array array['TODAY', 'OTHER', 'WIN', 'MULTI', 'PAST', 'CREW'] loop
    insert into public.quotes(code, title, client, status, lifecycle_stage, org_id, event_date, pricing)
      values ('R305-' || k, 'R305 ' || k, '{}', 'confirmed', 'confirmed', o, case when k in ('WIN', 'MULTI', 'PAST') then t - 1 else t end, '{"subtotal":0,"discount":0,"gstPct":18,"total":0}')
      returning id into v; insert into _kv values (k, v);
  end loop;
  foreach k in array array['chairs', 'lights', 'tables', 'linen', 'mics', 'lamps', 'plates', 'stage'] loop
    insert into public.inventory_items(name, total_qty, unit_cost, org_id) values ('R305 ' || k, 100, 1000, o) returning id into v; insert into _kv values (k, v); end loop;
  insert into public.event_stock_windows(org_id, quote_id, setup_from, teardown_to) values (o, pg_temp.id('WIN'), t - 2, t + 2);
  begin execute 'update public.quotes set event_end_date = $1 where id = $2' using t + 1, pg_temp.id('MULTI'); exception when undefined_column then null; end;
  insert into public.work_tokens(token, quote_id, phone, name, org_id) values (gen_random_uuid(), pg_temp.id('CREW'), '+919800030501', 'R305 Ravi', o) returning token into w;
  insert into _kv values ('tok', w);
end $$;

-- ---- A: the event day itself ----------------------------------------------------------------------------------------------------
select pg_temp.login('a_admin@a.test');
do $$ begin
  perform public.reserve_inventory(pg_temp.id('chairs'), pg_temp.id('TODAY'), 80, null);
  perform public.reserve_inventory(pg_temp.id('lights'), pg_temp.id('TODAY'), 100, null);
  perform public.reserve_inventory(pg_temp.id('tables'), pg_temp.id('WIN'), 90, null);
  perform public.reserve_inventory(pg_temp.id('linen'), pg_temp.id('MULTI'), 70, null);
  perform public.reserve_inventory(pg_temp.id('mics'), pg_temp.id('PAST'), 60, null);
end $$;
select pg_temp.res('1 opening Teardown on the day (false) keeps 80 reserved', (public.release_unused_stock(pg_temp.id('TODAY'), false) ->> 'released')::int = 0 and pg_temp.r('TODAY', 'chairs') = 'reserved|80', pg_temp.r('TODAY', 'chairs'));
select pg_temp.res('2 books: 20 free + 80 held + 0 out = 100', pg_temp.sum_ok('TODAY', 'chairs') = '', pg_temp.sum_ok('TODAY', 'chairs'));
select pg_temp.res('3 another event today can not take the 80', pg_temp.err(format('select public.reserve_inventory(%L, %L, 80, null)', pg_temp.id('chairs'), pg_temp.id('OTHER'))) like '%not enough%');
-- a part went out and came back (20 of 100)
with x as (select public.checkout_equipment_smart(pg_temp.id('lights'), pg_temp.id('TODAY'), 20, 'R305 Ravi', null, null, false) j) insert into _kv select 'co1', (j ->> 'checkout_id')::uuid from x;
select pg_temp.res('4 books while 20 are out', pg_temp.sum_ok('TODAY', 'lights') = '', pg_temp.sum_ok('TODAY', 'lights'));
do $$ begin perform public.checkin_stock_v2(pg_temp.id('co1'), 20, 0); end $$;
select pg_temp.res('5 20 back on the day: the 100 stay held (80 still needed)', pg_temp.r('TODAY', 'lights') = 'reserved|100', pg_temp.r('TODAY', 'lights'));
with x as (select public.checkout_equipment_smart(pg_temp.id('lights'), pg_temp.id('TODAY'), 80, 'R305 Ravi', null, null, false) j) insert into _kv select 'co2', (j ->> 'checkout_id')::uuid from x;
do $$ begin perform public.checkin_stock_v2(pg_temp.id('co2'), 80, 0); end $$;
select pg_temp.res('6 the other 80 out and back: now everything is released (as before)', pg_temp.r('TODAY', 'lights') = 'returned|100' and pg_temp.sum_ok('TODAY', 'lights') = '', pg_temp.r('TODAY', 'lights'));
select pg_temp.res('7 the button on the day (true) releases the 80 chairs', (public.release_unused_stock(pg_temp.id('TODAY'), true) ->> 'released')::int = 1 and pg_temp.r('TODAY', 'chairs') = 'returned|80' and pg_temp.sum_ok('TODAY', 'chairs') = '', pg_temp.r('TODAY', 'chairs'));

-- ---- B: more than one day -------------------------------------------------------------------------------------------------------
select pg_temp.res('8 stock dates until in two days: kept', (public.release_unused_stock(pg_temp.id('WIN'), true) ->> 'released')::int = 0 and pg_temp.r('WIN', 'tables') = 'reserved|90', pg_temp.r('WIN', 'tables'));
select pg_temp.res('9 an event that ends tomorrow: kept (a database without end dates releases it)',
  case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'quotes' and column_name = 'event_end_date')
       then (public.release_unused_stock(pg_temp.id('MULTI'), true) ->> 'released')::int = 0 and pg_temp.r('MULTI', 'linen') = 'reserved|70' else true end, pg_temp.r('MULTI', 'linen'));
select pg_temp.res('10 a one-day event yesterday: released as before', (public.release_unused_stock(pg_temp.id('PAST'), false) ->> 'released')::int = 1 and pg_temp.r('PAST', 'mics') = 'returned|60', pg_temp.r('PAST', 'mics'));
-- early teardown: everything that was held went out and came back before the last stock day
with x as (select public.checkout_equipment_smart(pg_temp.id('tables'), pg_temp.id('WIN'), 90, 'R305 Ravi', null, null, false) j) insert into _kv select 'co3', (j ->> 'checkout_id')::uuid from x;
do $$ begin perform public.checkin_stock_v2(pg_temp.id('co3'), 90, 0); end $$;
select pg_temp.res('11 early teardown: all 90 back -> free at once', pg_temp.r('WIN', 'tables') = 'returned|90' and pg_temp.sum_ok('WIN', 'tables') = '', pg_temp.r('WIN', 'tables') || pg_temp.sum_ok('WIN', 'tables'));
reset role;
update public.quotes set status = 'cancelled' where id = pg_temp.id('MULTI');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('12 a cancelled event releases at once (as before)', (public.release_unused_stock(pg_temp.id('MULTI'), false) ->> 'released')::int = 1);

-- ---- C: crew returns in two trips -----------------------------------------------------------------------------------------------
do $$ declare k text; begin
  foreach k in array array['lamps', 'plates', 'stage'] loop
    insert into _kv select 'c_' || k, (public.checkout_equipment_smart(pg_temp.id(k), pg_temp.id('CREW'), 20, 'R305 Ravi', pg_temp.id('crew'), null, false) ->> 'checkout_id')::uuid; end loop; end $$;
reset role; select set_config('request.jwt.claims', '{"role":"anon"}', false); set role anon;
select pg_temp.res('13 12 of 20 back: still Given out', public.worker_checkin_equipment(pg_temp.id('tok'), pg_temp.id('c_lamps'), 12) ->> 'status' = 'out' and pg_temp.c('c_lamps') = 'out|12|0|100', pg_temp.c('c_lamps'));
select pg_temp.res('14 a lower number (8) is refused, nothing lost', pg_temp.err(format('select public.worker_checkin_equipment(%L, %L, 8)', pg_temp.id('tok'), pg_temp.id('c_lamps'))) like '22023 Already counted 12%' and pg_temp.c('c_lamps') = 'out|12|0|100', pg_temp.c('c_lamps'));
select pg_temp.res('15 the same number twice counts once', public.worker_checkin_equipment(pg_temp.id('tok'), pg_temp.id('c_lamps'), 12) ->> 'qty_in' = '12');
select pg_temp.res('16 books: 92 free + 8 out = 100', pg_temp.sum_ok('CREW', 'lamps') = '', pg_temp.sum_ok('CREW', 'lamps'));
select pg_temp.res('17 20 in total: back, 100 owned', public.worker_checkin_equipment(pg_temp.id('tok'), pg_temp.id('c_lamps'), 20) ->> 'status' = 'returned' and pg_temp.c('c_lamps') = 'returned|20|0|100', pg_temp.c('c_lamps'));
select pg_temp.res('18 pressed twice: same answer', public.worker_checkin_equipment(pg_temp.id('tok'), pg_temp.id('c_lamps'), 20) ->> 'ok' = 'true' and pg_temp.err(format('select public.worker_checkin_equipment(%L, %L, 5)', pg_temp.id('tok'), pg_temp.id('c_lamps'))) like '22023 The office already%');
select pg_temp.res('19 more than went out is refused', pg_temp.err(format('select public.worker_checkin_equipment(%L, %L, 21)', pg_temp.id('tok'), pg_temp.id('c_plates'))) like '%exceed%');
select pg_temp.res('20 18 of 20 plates by link', public.worker_checkin_equipment(pg_temp.id('tok'), pg_temp.id('c_plates'), 18) ->> 'status' = 'out');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('21 the office writes off the 2 missing: 98 owned, nothing out', public.checkin_stock(pg_temp.id('c_plates'), 0, 0, null) ->> 'missing' = '2' and pg_temp.c('c_plates') = 'partial|18|2|98' and pg_temp.sum_ok('CREW', 'plates') = '', pg_temp.c('c_plates'));
reset role; select set_config('request.jwt.claims', '{"role":"anon"}', false); set role anon;
select pg_temp.res('22 the crew link can not undo what the office wrote off', pg_temp.err(format('select public.worker_checkin_equipment(%L, %L, 20)', pg_temp.id('tok'), pg_temp.id('c_plates'))) like '22023 The office already%' and pg_temp.c('c_plates') = 'partial|18|2|98');
select pg_temp.res('23 the link lists only the open line', (select jsonb_agg(x ->> 'item') = '["R305 stage"]' from jsonb_array_elements(public.worker_get_equipment(pg_temp.id('tok')) -> 'equipment') x));
select pg_temp.login('a_admin@a.test');
select pg_temp.res('24 the office finds the 2: 100 again', public.stock_found(pg_temp.id('c_plates'), 2) ->> 'still_missing' = '0' and pg_temp.c('c_plates') = 'partial|18|2|100');
-- a line stuck by the old rule: partial 8 of 20, nobody confirmed, nothing written off
reset role; update public.inventory_checkouts set status = 'partial', qty_in = 8, checked_in_at = now() where id = pg_temp.id('c_stage');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('25 stuck line: the office counts a part, it is Given out again', public.checkin_stock_v2(pg_temp.id('c_stage'), 5, 0, null, true) ->> 'still_out' = '7' and pg_temp.c('c_stage') = 'out|13|0|100', pg_temp.c('c_stage'));
reset role; update public.inventory_checkouts set status = 'partial', qty_in = 8 where id = pg_temp.id('c_stage');
select pg_temp.login('a_admin@a.test');
select pg_temp.res('26 stuck line: the office finishes it, 12 back OK', public.checkin_stock(pg_temp.id('c_stage'), 12, 0, null) ->> 'status' = 'returned' and pg_temp.c('c_stage') = 'returned|20|0|100' and pg_temp.sum_ok('CREW', 'stage') = '', pg_temp.c('c_stage'));
select pg_temp.res('27 a finished line stays finished', pg_temp.err(format('select public.checkin_stock(%L, 0, 0, null)', pg_temp.id('c_stage'))) like '%Already marked back%' and pg_temp.err(format('select public.checkin_stock(%L, 0, 0, null)', pg_temp.id('c_plates'))) like '%Already marked back%');
select pg_temp.login('b_admin@b.test');
select pg_temp.res('28 another studio can not touch a line', pg_temp.err(format('select public.checkin_stock(%L, 0, 0, null)', pg_temp.id('co1'))) like '42501%' and pg_temp.err(format('select public.release_unused_stock(%L, true)', pg_temp.id('TODAY'))) like '42501%');

-- ---- D: cost ---------------------------------------------------------------------------------------------------------------------
select pg_temp.login('a_admin@a.test');
select pg_temp.res('29 + / - : a person with Finance still gets the cost', (select unit_cost = 1000 and total_qty = 101 from public.adjust_inventory_total(pg_temp.id('mics'), 1)));
reset role;
do $$ begin update public.role_access set can_view = false, can_edit = false where org_id = pg_temp.id('org') and role = 'sales' and area = 'finance';
  insert into public.role_access(org_id, role, area, can_view, can_edit) values (pg_temp.id('org'), 'sales', 'inventory', true, true), (pg_temp.id('org'), 'sales', 'finance', false, false)
  on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit; end $$;
select pg_temp.login('a_staff@a.test');
select pg_temp.res('30 stock staff without Finance: the number changes, no cost in the answer', (select unit_cost is null and total_qty = 100 from public.adjust_inventory_total(pg_temp.id('mics'), -1)));
reset role;
select pg_temp.res('31 the stored cost is untouched', (select unit_cost = 1000 from public.inventory_items where id = pg_temp.id('mics')));

-- ---- E: shifts -------------------------------------------------------------------------------------------------------------------
do $$ declare t date := public._a198_org_today(pg_temp.id('org')); v uuid; begin
  insert into public.open_shifts(org_id, quote_id, title, shift_date, needed) values (pg_temp.id('org'), pg_temp.id('TODAY'), 'Waiter', t + 3, 1) returning id into v; insert into _kv values ('sh', v);
  insert into public.open_shifts(org_id, quote_id, title, shift_date, needed, status) values (pg_temp.id('org'), pg_temp.id('TODAY'), 'Old', t + 3, 1, 'cancelled') returning id into v; insert into _kv values ('sh2', v); end $$;
create or replace function pg_temp.today() returns date language sql security definer as $$ select public._a198_org_today((select v from _kv where k = 'org')) $$;
create or replace function pg_temp.mv(p_s text, p_from int, p_to int) returns text language plpgsql as $$
begin return public.open_shift_move(pg_temp.id(p_s), pg_temp.today() + p_from, pg_temp.today() + p_to) ->> 'ok'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
select pg_temp.login('a_admin@a.test');
select pg_temp.res('32 the shift moves 10 days', pg_temp.mv('sh', 3, 13) = 'true');
select pg_temp.res('32b it is on the new day and still open', (select shift_date = pg_temp.today() + 13 and status = 'open' from public.open_shifts where id = pg_temp.id('sh')));
select pg_temp.res('33 pressed again with the old day: left alone', public.open_shift_move(pg_temp.id('sh'), pg_temp.today() + 3, pg_temp.today() + 23) ->> 'code' = 'changed');
select pg_temp.res('34 a past day and a cancelled shift are refused', pg_temp.mv('sh', 13, -1) like '22023%' and pg_temp.mv('sh2', 3, 13) like '22023%');
select pg_temp.login('b_admin@b.test');
select pg_temp.res('35 another studio can not move it', pg_temp.mv('sh', 13, 14) like 'P0002%', pg_temp.mv('sh', 13, 14));
reset role; set role anon;
select pg_temp.res('36 anon may not run it', pg_temp.err(format('select public.open_shift_move(%L, current_date, current_date)', pg_temp.id('sh'))) like '42501%');
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 37 and bool_and(result = 'PASS') then 'R305-STOCK: ALL PASS (37/37)' else 'R305-STOCK: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
