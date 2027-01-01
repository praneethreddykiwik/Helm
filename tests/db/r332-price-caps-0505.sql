-- r332-price-caps-0505.sql - R332: a price per chair / plate (Settings, chair / plate types, quotes), a discount amount and the
-- studio's Max round tables get an upper limit on the server. Proves: 0505 applied twice; the helpers are server only; Settings
-- refuses a NEW or CHANGED chair / plate price over 10,00,000 and Max round tables over Max guests, but a stored value sent back
-- unchanged still saves; chair / plate types refuse a NEW or CHANGED price over the ceiling and keep an old one; quotes refuse a
-- NEW or CHANGED price over the ceiling and a discount larger than the subtotal, and a row that already holds them saves its
-- other edits; signed-in staff get the plain sentence (22023), never a permission error; nothing stored changes on a third run.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0505_r332_price_caps.sql
\ir ../../supabase/migrations/0505_r332_price_caps.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.as_try(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint;
begin
  perform auth.login_as((select id from auth.users where email = p_who));
  execute p_sql; get diagnostics n = row_count;
  perform auth.logout(); execute 'reset role';
  return 'ok:' || n;
exception when others then
  perform auth.logout(); execute 'reset role';
  return 'err:' || sqlstate || ':' || sqlerrm;
end $$;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 applied twice: the ceiling is 10,00,000 and every new helper is server only',
    public._r332_unit_price_max() = 1000000
    and public._r332_price_max_text('00000000-0000-4000-8000-0000000000ff') = '10,00,000'
    and not has_function_privilege('anon', 'public._r332_unit_price_max()', 'execute')
    and not has_function_privilege('authenticated', 'public._r332_unit_price_max()', 'execute')
    and not has_function_privilege('authenticated', 'public._r332_pricing_caps(jsonb,jsonb,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r332_tg_quote_prices()', 'execute')
    and not has_function_privilege('authenticated', 'public._r332_tg_type_price()', 'execute'));
  perform pg_temp.res('02 set_pricing_config carries the 0502 check and the 0505 check once each; the triggers exist',
    position('perform public._r332_pricing_caps(v_new, v_old, v_org);' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) > 0
    and position('perform public._r502_pricing_limits(v_new, v_old);' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) > 0
    and (select count(*) from pg_trigger where tgname = 'ab_r332_type_price' and not tgisinternal) = 2
    and exists (select 1 from pg_trigger where tgname = 'ab_r332_price_caps' and tgrelid = 'public.quotes'::regclass and not tgisinternal));
end $$;

-- ---- Settings ------------------------------------------------------------------------------------------------------------------
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; r text; r2 text; r3 text; r4 text; r5 text; r6 text; r7 text; begin
  perform pg_temp.su();
  insert into public.app_config(org_id, key, value) values (o, 'pricing', '{"chairPrice": 200, "platePrice": 500}'::jsonb)
    on conflict (org_id, key) do update set value = excluded.value;
  r := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "platePrice": 5000000}'::jsonb)$q$);
  r2 := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": "1000001", "platePrice": 500}'::jsonb)$q$);
  r3 := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 1000000, "platePrice": 999999.5}'::jsonb)$q$);
  perform pg_temp.res('03 Settings: a NEW price per plate / chair over 10,00,000 is refused with the plain sentence; 10,00,000 itself saves',
    r like 'err:22023:Price per plate can be at most 10,00,000.%' and r2 like 'err:22023:Price per chair can be at most 10,00,000.%' and r3 = 'ok:1',
    r || ' | ' || r2 || ' | ' || r3);
  -- an old price saved before 0505 (up to the old 1,00,00,000) sent back unchanged never blocks saving another setting
  update public.app_config set value = value || '{"platePrice": 5000000}'::jsonb where org_id = o and key = 'pricing';
  r4 := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
          ((select value from public.app_config where org_id = o and key = 'pricing') || '{"gstPct": 5}'::jsonb)::text));
  r5 := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
          ((select value from public.app_config where org_id = o and key = 'pricing') || '{"platePrice": 5000001}'::jsonb)::text));
  perform pg_temp.res('04 Settings: an old price over the ceiling sent back unchanged still saves the rest; changing it to another big one is refused',
    r4 = 'ok:1' and r5 like 'err:22023:Price per plate can be at most%'
    and (select value ->> 'platePrice' from public.app_config where org_id = o and key = 'pricing') = '5000000', r4 || ' | ' || r5);
  -- Max round tables: 1 .. 1,00,000, never more than Max guests (checked when tables or guests change)
  r := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": 500, "maxRoundTables": 600}'::jsonb)$q$);
  r2 := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": 500, "maxRoundTables": 0}'::jsonb)$q$);
  r3 := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": 500, "maxRoundTables": "12.5"}'::jsonb)$q$);
  r6 := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": 500, "maxRoundTables": 500}'::jsonb)$q$);
  perform pg_temp.res('05 Settings: Max round tables over Max guests / 0 / not whole is refused (22023); equal to Max guests saves',
    r like 'err:22023:Max round tables can''t be more than Max guests (500)%' and r2 like 'err:22023:Max round tables can be 1 to 1,00,000%'
    and r3 like 'err:22023:Max round tables can be 1 to 1,00,000%' and r6 = 'ok:1', r || ' | ' || r2 || ' | ' || r3 || ' | ' || r6);
  -- stored before 0505: 2000 tables with 500 guests; unchanged -> other edits save; lowering guests further with it -> refused
  update public.app_config set value = value || '{"maxRoundTables": 2000}'::jsonb where org_id = o and key = 'pricing';
  r4 := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
          ((select value from public.app_config where org_id = o and key = 'pricing') || '{"gstPct": 12}'::jsonb)::text));
  r7 := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
          ((select value from public.app_config where org_id = o and key = 'pricing') || '{"maxGuests": 400}'::jsonb)::text));
  perform pg_temp.res('06 Settings: tables stored over guests stay when neither changes; changing Max guests asks for tables <= guests',
    r4 = 'ok:1' and r7 like 'err:22023:Max round tables can''t be more than Max guests (400)%', r4 || ' | ' || r7);
  delete from public.app_config where org_id = o and key = 'pricing';
end $$;

-- ---- chair / plate types -------------------------------------------------------------------------------------------------------
do $$ declare r text; r2 text; r3 text; r4 text; r5 text; o uuid := 'a0000000-0000-4000-8000-000000000001'; begin
  perform pg_temp.su();
  r := pg_temp.as_try('a_admin@a.test', $q$insert into public.chair_types(name, price) values ('R332 Gold', 1000000000)$q$);
  r2 := pg_temp.as_try('a_admin@a.test', $q$insert into public.plate_types(name, price) values ('R332 Royal', 1000001)$q$);
  r3 := pg_temp.as_try('a_admin@a.test', $q$insert into public.plate_types(name, price) values ('R332 Veg', 1000000)$q$);
  perform pg_temp.res('07 chair / plate types: a NEW price over 10,00,000 is refused (22023, plain sentence); 10,00,000 itself is added',
    r like 'err:22023:Price per chair can be at most 10,00,000.%' and r2 like 'err:22023:Price per plate can be at most 10,00,000.%' and r3 = 'ok:1',
    r || ' | ' || r2 || ' | ' || r3);
  -- a type saved before 0505 with a bigger price keeps it and saves its other edits; a new bigger price is refused
  set local session_replication_role = replica;
  insert into public.plate_types(org_id, name, price) values (o, 'R332 Old', 5000000);
  set local session_replication_role = origin;
  r4 := pg_temp.as_try('a_admin@a.test', $q$update public.plate_types set name = 'R332 Old Kept' where name = 'R332 Old'$q$);
  r5 := pg_temp.as_try('a_admin@a.test', $q$update public.plate_types set price = 6000000 where name = 'R332 Old Kept'$q$);
  perform pg_temp.res('08 an old type over the ceiling keeps its price and saves its other edits; a changed big price is refused',
    r4 = 'ok:1' and r5 like 'err:22023:%' and (select price from public.plate_types where name = 'R332 Old Kept') = 5000000, r4 || ' | ' || r5);
end $$;

-- ---- quotes --------------------------------------------------------------------------------------------------------------------
do $$ declare q uuid := 'a0000000-0000-4000-8000-00000000da01'; base jsonb := '{"guests": 100, "platePrice": 500, "chairs": 100, "chairPrice": 50, "other": 0, "discount": 0, "gstPct": 18}';
  e1 text; e2 text; e3 text; e4 text; e5 text; e6 text; e7 text; begin
  perform pg_temp.su();
  e1 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"platePrice": 1000000000}')::text, q));
  e2 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"chairPrice": "2000000"}')::text, q));
  e3 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"platePrice": 1000000}')::text, q));
  perform pg_temp.res('09 quotes: a NEW price per plate / chair over 10,00,000 is refused; 10,00,000 itself saves',
    e1 like '22023 Price per plate can be at most 10,00,000.%' and e2 like '22023 Price per chair can be at most 10,00,000.%' and e3 = '', e1 || ' | ' || e2 || ' | ' || e3);
  -- subtotal = 100 x 500 + 100 x 50 = 55,000: a discount of 55,000 saves, 55,002 is refused, a discount % is not this check
  e4 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"discount": 55000}')::text, q));
  e5 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"discount": 55002}')::text, q));
  e6 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', (base || '{"discountPct": 100}')::text, q));
  perform pg_temp.res('10 quotes: a discount up to the subtotal saves (total 0), more is refused with the plain sentence; 100% saves',
    e4 = '' and e5 like '22023 The discount can''t be more than the subtotal.%' and e6 = ''
    and (select (pricing ->> 'total')::numeric from public.quotes where id = q) = 0, e4 || ' | ' || e5 || ' | ' || e6);
  -- the older precomputed-subtotal shape (no page sends it now) is left to the server cap as before: the total is 0, never negative
  e7 := pg_temp.try(format('update public.quotes set pricing = %L::jsonb where id = %L', '{"subtotal": 200000, "discount": 250000, "gstPct": 18}', q));
  perform pg_temp.res('11 quotes: the older subtotal shape keeps its old rule (discount capped, total 0)',
    e7 = '' and (select (pricing ->> 'total')::numeric from public.quotes where id = q) = 0, e7);
  -- a row that already holds a bigger price / discount (written before 0505) saves its other edits; neither number is changed
  set local session_replication_role = replica;
  update public.quotes set pricing = base || '{"platePrice": 5000000, "discount": 999999999}'::jsonb where id = q;
  set local session_replication_role = origin;
  e1 := pg_temp.try(format('update public.quotes set pricing = pricing || %L::jsonb where id = %L', '{"chairs": 120}', q));
  e2 := pg_temp.try(format('update public.quotes set title = %L where id = %L', 'R332 kept', q));
  perform pg_temp.res('12 an old quote over the limits saves its other edits; its plate price and discount stay as saved',
    e1 = '' and e2 = '' and (select pricing ->> 'platePrice' from public.quotes where id = q) = '5000000'
    and (select pricing ->> 'discount' from public.quotes where id = q) = '999999999'
    and (select (pricing ->> 'total')::numeric from public.quotes where id = q) = 0, e1 || ' | ' || e2);
end $$;

-- signed in (the role the app saves with): a normal price saves, a NEW 1,00,00,00,000 per plate is refused, never a permission error
do $$ declare r1 text; r2 text; r3 text; q uuid := 'a0000000-0000-4000-8000-00000000da01'; begin
  perform pg_temp.su();
  update public.quotes set pricing = '{"guests": 100, "platePrice": 500, "chairs": 100, "chairPrice": 50, "other": 0, "discount": 0, "gstPct": 18}'::jsonb where id = q;
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.quotes set pricing = pricing || %L::jsonb where id = %L', '{"platePrice": 650}', q));
  r2 := pg_temp.as_try('a_admin@a.test', format('update public.quotes set pricing = pricing || %L::jsonb where id = %L', '{"platePrice": 1000000000}', q));
  r3 := pg_temp.as_try('a_admin@a.test', format('update public.quotes set pricing = pricing || %L::jsonb where id = %L', '{"discount": 9000000}', q));
  perform pg_temp.res('13 signed in: a normal price saves; a NEW 1,00,00,00,000 per plate and a discount over the subtotal are refused (22023)',
    r1 = 'ok:1' and r2 like 'err:22023:Price per plate can be at most 10,00,000.%' and r3 like 'err:22023:The discount can''t be more than the subtotal.%',
    r1 || ' | ' || r2 || ' | ' || r3);
end $$;

-- zero data loss: a third run of 0505 changes no quote, type or setting (compared with the state just before it)
create temp table _md5b as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(c::text, '|' order by c.id), '')) from public.chair_types c) || (select md5(coalesce(string_agg(p::text, '|' order by p.id), '')) from public.plate_types p) as types,
  (select md5(coalesce(string_agg(a::text, '|' order by a.org_id, a.key), '')) from public.app_config a) as cfg;
set client_min_messages = error;
\ir ../../supabase/migrations/0505_r332_price_caps.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('14 a third run changes no quote, chair / plate type or setting row',
    (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) = (select quotes from _md5b)
    and (select md5(coalesce(string_agg(c::text, '|' order by c.id), '')) from public.chair_types c) || (select md5(coalesce(string_agg(p::text, '|' order by p.id), '')) from public.plate_types p) = (select types from _md5b)
    and (select md5(coalesce(string_agg(a::text, '|' order by a.org_id, a.key), '')) from public.app_config a) = (select cfg from _md5b));
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 14 then 'R332-PRICE-CAPS-0505: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R332-PRICE-CAPS-0505: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
