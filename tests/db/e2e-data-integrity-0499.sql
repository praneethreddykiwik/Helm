-- e2e-data-integrity-0499.sql - E2E-1226 LINKS-01 / LINKS-06 / DB-03 / DB-04. Proves: 0499 applied twice; a NEW or CHANGED quote
-- count or price written in an odd way ("+200000", "2e5", "1e9", "0x30D40", "Infinity", ...) is refused (22023 r499_plain_number) in
-- client.guests / client.chairs / pricing.guests / chairs / platePrice / chairPrice / other, plain numbers still save, and a row that
-- already holds an odd value keeps it and saves its other edits; vendor bookings (event_resources) on a CLOSED event cannot be added,
-- deleted or have money changed through the app (42501 event_closed, the expense_claims text), the note / label / contract still
-- can, server jobs are untouched, re-opening unlocks; a FROZEN event refuses money changes (money_frozen) but lets a vendor be
-- settled; an open event works as before (vendor_request_save + plain edits); a revoked client link answers the portal, its extras,
-- a payment and the OTP request like a link that does not exist and the shown-total check says ok; set_my_display_name is refused
-- at aal1 with 2FA on, on the admin-given temporary password and for a deactivated member, and works after 2FA / without 2FA;
-- a third run changes no row. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0499_e2e_data_integrity.sql
\ir ../../supabase/migrations/0499_e2e_data_integrity.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); perform set_config('request.jwt.claim.sub', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.put(p_k text, p_v text) returns void language sql as $$ insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v $$;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
-- run one statement as somebody ('su', 'anon', or an e-mail; aal = the 2FA level in the claims); every change is undone at once.
-- Answers 'ok:<rows>' or 'err:<sqlstate>:<hint>:<message>'
create or replace function pg_temp.as_try(p_who text, p_sql text, p_aal text default 'aal1') returns text language plpgsql as $$
declare n bigint; h text; m text; s text;
begin
  perform pg_temp.su();
  if p_who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', false);
    perform set_config('request.headers', '{"x-forwarded-for":"10.49.9.9"}', false);
    execute 'set role anon';
  elsif p_who <> 'su' then
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', p_aal)::text, false)
      from auth.users u where u.email = p_who;
    perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
    execute 'set role authenticated';
  end if;
  execute p_sql; get diagnostics n = row_count;
  raise exception 'UNDO:%', n;
exception when others then
  get stacked diagnostics h = pg_exception_hint; m := sqlerrm; s := sqlstate;
  perform pg_temp.su();
  if m like 'UNDO:%' then return 'ok:' || substr(m, 6); end if;
  return 'err:' || s || ':' || coalesce(h, '') || ':' || m;
end $$;
-- the same, but the change is kept (to set up a state for the next step)
create or replace function pg_temp.as_do(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.su();
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal1')::text, false)
    from auth.users u where u.email = p_who;
  perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
  execute 'set role authenticated';
  execute p_sql; get diagnostics n = row_count;
  perform pg_temp.su(); return 'ok:' || n;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
create temp table _md5 as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(r::text, '|' order by r.id), '')) from public.event_resources r) as res,
  (select md5(coalesce(string_agg(p::text, '|' order by p.id), '')) from public.profiles p) as profiles;

-- ================================================================================= applied twice, closed helpers
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 applied twice: both triggers are on, the helpers are closed to every app role, marker 499',
    exists (select 1 from pg_trigger where tgname = 'ab_quote_numbers_plain' and tgrelid = 'public.quotes'::regclass and not tgisinternal)
    and exists (select 1 from pg_trigger where tgname = 'aa_r499_resources_freeze' and tgrelid = 'public.event_resources'::regclass and not tgisinternal)
    and not has_function_privilege('authenticated', 'public._r499_plain_number_ok(jsonb)', 'execute')
    and not has_function_privilege('anon', 'public._r499_tg_quote_plain_numbers()', 'execute')
    and not has_function_privilege('authenticated', 'public._r499_tg_resources_freeze()', 'execute')
    and not has_function_privilege('anon', 'public._r125_uuid(text,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r125_uuid(text,uuid)', 'execute')
    and has_function_privilege('anon', 'public.approval_check_shown(uuid,numeric)', 'execute')
    and has_function_privilege('authenticated', 'public.set_my_display_name(text)', 'execute')
    and not has_function_privilege('anon', 'public.set_my_display_name(text)', 'execute')
    and (to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 499)));
  perform pg_temp.res('02 plain = missing, null, a JSON number, empty text, digits (+ decimals, spaces around)',
    public._r499_plain_number_ok(null) and public._r499_plain_number_ok('null') and public._r499_plain_number_ok('250')
    and public._r499_plain_number_ok('1e9') and public._r499_plain_number_ok('"250"') and public._r499_plain_number_ok('" 250 "')
    and public._r499_plain_number_ok('"12.5"') and public._r499_plain_number_ok('""') and public._r499_plain_number_ok('"  "'));
  perform pg_temp.res('03 not plain: + sign, exponent, hex, Infinity, NaN, minus, grouping comma, true, [], {}',
    not public._r499_plain_number_ok('"+200000"') and not public._r499_plain_number_ok('"2e5"') and not public._r499_plain_number_ok('"1e9"')
    and not public._r499_plain_number_ok('"0x30D40"') and not public._r499_plain_number_ok('"Infinity"') and not public._r499_plain_number_ok('"NaN"')
    and not public._r499_plain_number_ok('"-5"') and not public._r499_plain_number_ok('"1,000"') and not public._r499_plain_number_ok('true')
    and not public._r499_plain_number_ok('[]') and not public._r499_plain_number_ok('{}'));
end $$;

-- ================================================================================= LINKS-01 quote counts and prices
do $$ declare q text := 'a0000000-0000-4000-8000-00000000da01'; k text; v text; r text; bad text := ''; n int := 0; begin
  perform pg_temp.su();
  update public.quotes set pricing = '{"chairs": 100, "chairPrice": 200, "guests": 100, "platePrice": 500, "other": 0, "gstPct": 18, "discount": 0}'::jsonb,
                           client = '{"name": "Alice", "guests": 100, "chairs": 100}'::jsonb where id = q::uuid;
  foreach k in array array['client:guests', 'client:chairs', 'pricing:guests', 'pricing:chairs', 'pricing:platePrice', 'pricing:chairPrice', 'pricing:other'] loop
    foreach v in array array['+200000', '2e5', '1e9', '0x30D40', 'Infinity', '-5'] loop
      r := pg_temp.as_try('a_admin@a.test', format('update public.quotes set %I = %I || jsonb_build_object(%L, %L::text) where id = %L',
             split_part(k, ':', 1), split_part(k, ':', 1), split_part(k, ':', 2), v, q));
      n := n + 1;
      if r not like 'err:22023:r499_plain_number:%must be a plain number%' then bad := bad || k || '=' || v || ' -> ' || r || ' | '; end if;
    end loop;
  end loop;
  perform pg_temp.res('04 signed in: 42 odd values (7 keys x +N, NeM, 1e9, 0x.., Infinity, -5) are all refused with r499_plain_number',
    n = 42 and bad = '', bad);
  r := pg_temp.as_try('a_admin@a.test', format('update public.quotes set pricing = pricing || ''{"guests":"1e9","platePrice":1}''::jsonb where id = %L', q));
  perform pg_temp.res('05 the reported case: "1e9" plates is refused (it used to save a 1,000,000,000-plate quote)', r like 'err:22023:r499_plain_number:Plates%', r);
  r := pg_temp.as_try('a_admin@a.test', format('update public.quotes set pricing = pricing || ''{"guests": 300, "platePrice": 650, "chairPrice": "250", "other": " 1200 "}''::jsonb, client = client || ''{"guests": "300", "chairs": 210}''::jsonb where id = %L', q));
  perform pg_temp.res('06 plain numbers still save (JSON numbers, digit text, spaces around), signed in', r = 'ok:1', r);
  r := pg_temp.as_try('su', format('update public.quotes set client = client || ''{"guests": "2e5"}''::jsonb where id = %L', q));
  perform pg_temp.res('07 the database refuses it for every caller (like the 0497 ceiling), not only the app', r like 'err:22023:r499_plain_number:Guests%', r);
  r := pg_temp.as_try('su', format('insert into public.quotes(id, code, title, status, client, pricing, current_version, approval_status, org_id) values (gen_random_uuid(), ''A-0499'', ''x'', ''quote'', ''{"guests":"+5"}'', ''{}'', 1, ''draft'', %L)', 'a0000000-0000-4000-8000-000000000001'));
  perform pg_temp.res('08 a NEW quote with an odd count is refused too', r like 'err:22023:r499_plain_number:Guests%', r);
  -- a row written before 0499 that already holds an odd value: its other edits still save, the value is kept as it is
  set local session_replication_role = replica;
  update public.quotes set client = client || '{"guests": "+250"}'::jsonb, pricing = pricing || '{"other": "0x10"}'::jsonb where id = q::uuid;
  set local session_replication_role = origin;
  r := pg_temp.as_do('a_admin@a.test', format('update public.quotes set client = client || ''{"name": "Kept As Saved"}''::jsonb where id = %L', q));
  perform pg_temp.res('09 a row that already holds "+250" / "0x10" saves its other edits; the odd values are never changed by 0499',
    r = 'ok:1' and (select client ->> 'guests' from public.quotes where id = q::uuid) = '+250'
    and (select pricing ->> 'other' from public.quotes where id = q::uuid) = '0x10'
    and (select client ->> 'name' from public.quotes where id = q::uuid) = 'Kept As Saved', r);
  r := pg_temp.as_try('a_admin@a.test', format('update public.quotes set client = client || ''{"guests": "+260"}''::jsonb where id = %L', q));
  perform pg_temp.res('10 ... but CHANGING that odd value to another odd value is refused', r like 'err:22023:r499_plain_number:%', r);
end $$;

-- ================================================================================= LINKS-06 vendor bookings on a closed / frozen event
do $$ declare q uuid := 'a0000000-0000-4000-8000-00000000da01'; o uuid := 'a0000000-0000-4000-8000-000000000001'; b uuid; v uuid; r1 text; r2 text; r3 text; r4 text; x jsonb; begin
  perform pg_temp.su();
  update public.quotes set client = '{"name": "Alice", "guests": 100}'::jsonb where id = q;
  insert into public.vendors(name, org_id) values ('E2E 0499 Tent House', o) returning id into v;
  perform pg_temp.put('vendor', v::text);
  insert into public.event_resources(quote_id, org_id, vendor_id, kind, label, qty, cost, status)
    values (q, o, v, 'vendor', 'Tent', 1, 25000, 'confirmed') returning id into b;
  perform pg_temp.put('booking', b::text);
  -- open event: the normal flows
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set cost = 26000, advance = 5000 where id = %L', b));
  r2 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_resources(quote_id, vendor_id, kind, label, cost) values (%L, %L, ''vendor'', ''Lights'', 9000)', q, v));
  r3 := pg_temp.as_try('a_admin@a.test', format('delete from public.event_resources where id = %L', b));
  perform pg_temp.res('11 open event: a signed-in admin adds, re-prices and removes a vendor booking as before', r1 = 'ok:1' and r2 = 'ok:1' and r3 = 'ok:1', r1 || ' | ' || r2 || ' | ' || r3);
  r1 := pg_temp.as_try('a_admin@a.test', format('select public.vendor_request_save(%L::jsonb)', jsonb_build_object('quote_id', q, 'vendor_id', v, 'what', 'Generator',
          'qty', 1, 'when_at', (now() + interval '3 days')::text, 'agreed_amount', 7000, 'send', false)));
  perform pg_temp.res('12 open event: vendor_request_save (Vendors tab) still saves a booking with its agreed price', r1 like 'ok:%', r1);
  -- close the event
  insert into public.event_closure(quote_id, org_id, closed_at) values (q, o, now())
    on conflict (quote_id) do update set closed_at = excluded.closed_at;
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set cost = 1 where id = %L', b));
  r2 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_resources(quote_id, vendor_id, kind, label, cost) values (%L, %L, ''vendor'', ''late'', 99999)', q, v));
  r3 := pg_temp.as_try('a_admin@a.test', format('delete from public.event_resources where id = %L', b));
  r4 := pg_temp.as_try('a_admin@a.test', format('insert into public.expense_claims(quote_id, who, description, amount) values (%L, ''x'', ''y'', 5)', q));
  perform pg_temp.res('13 closed: a new cost, a new booking and a deleted booking are refused - same code, hint and text as expense_claims',
    r1 like 'err:42501:event_closed:This event is closed - re-open it first%' and r2 like 'err:42501:event_closed:This event is closed%'
    and r3 like 'err:42501:event_closed:This event is closed%' and split_part(r1, ':', 4) = split_part(r4, ':', 4),
    r1 || ' | ' || r2 || ' | ' || r3 || ' | ' || r4);
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set advance = 1 where id = %L', b));
  r2 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set status = ''cancelled'' where id = %L', b));
  r3 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set settled = true, settled_at = now() where id = %L', b));
  r4 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set quote_id = null where id = %L', b));
  perform pg_temp.res('14 closed: the advance, the status, the settled mark and moving the booking off the event are refused too',
    r1 like 'err:42501:event_closed:%' and r2 like 'err:42501:event_closed:%' and r3 like 'err:42501:event_closed:%' and r4 like 'err:42501:event_closed:%',
    r1 || ' | ' || r2 || ' | ' || r3 || ' | ' || r4);
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set note = ''late note'', label = ''Tent (big)'', contract = true where id = %L', b));
  perform pg_temp.res('15 closed: the note, label and contract tick (no money) still save', r1 = 'ok:1', r1);
  r1 := pg_temp.as_try('a_admin@a.test', format('select public.vendor_request_save(%L::jsonb)', jsonb_build_object('quote_id', q, 'vendor_id', v, 'what', 'Late generator',
          'qty', 1, 'when_at', (now() + interval '3 days')::text, 'agreed_amount', 7000, 'send', false)));
  perform pg_temp.res('16 closed: vendor_request_save cannot add a booking either', r1 like 'err:42501:event_closed:%', r1);
  r1 := pg_temp.as_try('su', format('update public.event_resources set cost = 25001 where id = %L', b));
  perform pg_temp.res('17 closed: a server job (no API role) is not touched', r1 = 'ok:1', r1);
  -- re-open
  update public.event_closure set closed_at = null where quote_id = q;
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set cost = 27000 where id = %L', b));
  perform pg_temp.res('18 re-opened: the cost can change again', r1 = 'ok:1', r1);
  -- money frozen (Settlement page)
  insert into public.event_money_freezes(quote_id, org_id, frozen, reason) values (q, o, true, 'e2e 0499 audit');
  r1 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set cost = 1 where id = %L', b));
  r2 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_resources(quote_id, vendor_id, kind, label, cost) values (%L, %L, ''vendor'', ''late'', 1)', q, v));
  r3 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set settled = true, settled_at = now() where id = %L', b));
  r4 := pg_temp.as_try('a_admin@a.test', format('update public.event_resources set note = ''frozen note'' where id = %L', b));
  perform pg_temp.res('19 frozen: a new cost or booking is refused (money_frozen); settling the vendor and the note still save',
    r1 like 'err:42501:money_frozen:The money on this event is frozen (e2e 0499 audit)%' and r2 like 'err:42501:money_frozen:%' and r3 = 'ok:1' and r4 = 'ok:1',
    r1 || ' | ' || r2 || ' | ' || r3 || ' | ' || r4);
  delete from public.event_money_freezes where quote_id = q;
end $$;

-- ================================================================================= DB-03 a revoked client link
do $$ declare tok uuid := 'a0000000-0000-4000-8000-0000000000aa'; f text; r text; z text; bad text := ''; begin
  perform pg_temp.su();
  -- the fixture's link token, set again here: in the shared run-all database an earlier suite may have given quote A a new link
  -- (the fixture's upsert keeps the token) - rolled back with the rest of this file
  update public.quotes set approval_token = tok, approval_token_revoked_at = null where id = 'a0000000-0000-4000-8000-00000000da01';
  perform pg_temp.res('20 a live link still passes through _r125_uuid unchanged',
    public._r125_uuid('quote', tok) = tok and public._r125_uuid('booklet', tok) = tok);
  update public.quotes set approval_token_revoked_at = now() where approval_token = tok;
  perform pg_temp.res('21 a revoked link (event not cancelled) becomes the token that cannot exist; other kinds are unchanged',
    public._r125_uuid('quote', tok) = '00000000-0000-0000-0000-000000000000'::uuid and public._r125_uuid('booklet', tok) = tok
    and (select status from public.quotes where approval_token = tok) <> 'cancelled');
  foreach f in array array['public.public_get_portal(%L)', 'public.public_portal_extras(%L)', 'public.create_payment(%L)', 'public.request_otp(%L, ''+919999999999'')'] loop
    r := pg_temp.as_try('anon', 'select ' || format(f, tok));
    z := pg_temp.as_try('anon', 'select ' || format(f, gen_random_uuid()));
    if r not like 'err:%' or split_part(r, ':', 2) <> split_part(z, ':', 2) or split_part(r, ':', 4) <> split_part(z, ':', 4) then
      bad := bad || f || ' -> ' || r || ' (random: ' || z || ') | '; end if;
  end loop;
  perform pg_temp.res('22 revoked: the portal, its extras, a payment and the OTP request answer like a link that does not exist', bad = '', bad);
  r := pg_temp.as_try('anon', format('select public.public_get_quote(%L)', tok));
  perform pg_temp.res('23 revoked: the approval page itself still says invalid link (unchanged)', r like 'err:P0001::invalid link%', r);
  r := pg_temp.as_try('anon', format('select 1 where public.approval_check_shown(%L, 1) = ''{"ok": true}''::jsonb', tok));
  perform pg_temp.res('24 revoked: the shown-total check no longer says whether a guessed total is right (ok, like an unknown link)', r = 'ok:1', r);
  update public.quotes set approval_token_revoked_at = null where approval_token = tok;
  r := pg_temp.as_try('anon', format('select 1 where public.approval_check_shown(%L, 1) ->> ''error'' = ''price_changed''', tok));
  perform pg_temp.res('25 a live link: the shown-total check still answers price_changed for a wrong total', r = 'ok:1', r);
end $$;

-- ================================================================================= DB-04 set_my_display_name gates
do $$ declare u uuid := (select id from auth.users where email = 'a_staff@a.test'); r1 text; r2 text; r3 text; begin
  perform pg_temp.su();
  r1 := pg_temp.as_try('a_staff@a.test', 'select public.set_my_display_name(''Asha Rao'')');
  perform pg_temp.res('26 no 2FA: naming yourself works as before', r1 = 'ok:1', r1);
  insert into auth.mfa_factors(id, user_id, friendly_name, factor_type, status, created_at, updated_at)
    values (gen_random_uuid(), u, 'e2e0499', 'totp', 'verified', now(), now());
  r1 := pg_temp.as_try('a_staff@a.test', 'select public.set_my_display_name(''Renamed at aal1'')', 'aal1');
  r2 := pg_temp.as_try('a_staff@a.test', 'select public.set_my_display_name(''Asha R'')', 'aal2');
  perform pg_temp.res('27 2FA on: refused before the code (aal1, 42501), works after it (aal2)', r1 like 'err:42501:%' and r2 = 'ok:1', r1 || ' | ' || r2);
  delete from auth.mfa_factors where user_id = u and friendly_name = 'e2e0499';
  insert into public.team_member_status(user_id, org_id, status) values (u, 'a0000000-0000-4000-8000-000000000001', 'deactivated')
    on conflict (user_id, org_id) do update set status = excluded.status;
  r1 := pg_temp.as_try('a_staff@a.test', 'select public.set_my_display_name(''Deactivated rename'')');
  perform pg_temp.res('28 a deactivated member: refused (42501)', r1 like 'err:42501:%', r1);
  update public.team_member_status set status = 'active' where user_id = u and org_id = 'a0000000-0000-4000-8000-000000000001';
  update public.profiles set must_change_password = true where id = u;
  insert into public.auth_temp_passwords(user_id, pw_hash) select u, encrypted_password from auth.users where id = u
    on conflict (user_id) do update set pw_hash = excluded.pw_hash;
  r1 := pg_temp.as_try('a_staff@a.test', 'select public.set_my_display_name(''Temp pw rename'')');
  perform pg_temp.res('29 still on the admin-given temporary password: refused (42501)', r1 like 'err:42501:%', r1);
  update public.profiles set must_change_password = false where id = u;
  delete from public.auth_temp_passwords where user_id = u;
  perform pg_temp.res('30 none of the refused calls changed the name or wrote an audit row',
    (select full_name from public.profiles where id = u) is distinct from 'Renamed at aal1'
    and not exists (select 1 from public.audit_log a where a.actor = u and a.action = 'profile.display_name'
                      and a.changed -> 'full_name' ->> 'new' in ('Renamed at aal1', 'Deactivated rename', 'Temp pw rename')));
end $$;

-- ================================================================================= zero data loss: a third run changes no row
create temp table _md5b as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(r::text, '|' order by r.id), '')) from public.event_resources r) as res,
  (select md5(coalesce(string_agg(p::text, '|' order by p.id), '')) from public.profiles p) as profiles;
set client_min_messages = error;
\ir ../../supabase/migrations/0499_e2e_data_integrity.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('31 a third run changes no quote, vendor booking or profile row',
    (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) = (select quotes from _md5b)
    and (select md5(coalesce(string_agg(r::text, '|' order by r.id), '')) from public.event_resources r) = (select res from _md5b)
    and (select md5(coalesce(string_agg(p::text, '|' order by p.id), '')) from public.profiles p) = (select profiles from _md5b));
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 31 then 'E2E-DATA-INTEGRITY-0499: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'E2E-DATA-INTEGRITY-0499: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
