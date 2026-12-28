-- r324-guest-limits-0497.sql - R324: the studio's Max guests (Settings) on the public enquiry form and the client booklet's
-- package choice, checked on the server; and a quote never takes a NEW guest / plate / chair count above 1,00,000. Proves: 0497
-- applied twice; the private helpers (closed to app roles) follow the same rule as BPStore.limits (defaults 20000, 1..100000,
-- plates >= guests, chairs >= 70% of guests, India / other number format); the four inner bodies use the studio limit and the
-- wrappers in front are untouched; the quote safety net refuses a NEW count over 1,00,000 but lets a row that already holds
-- more save its other edits; nothing stored changes. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0497_r324_guest_limits.sql
\ir ../../supabase/migrations/0497_r324_guest_limits.sql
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
create temp table _md5 as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(l::text, '|' order by l.id), '')) from public.leads l) as leads,
  (select md5(coalesce(string_agg(a::text, '|' order by a.org_id, a.key), '')) from public.app_config a) as cfg;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 applied twice: the helpers exist and no app role may call them',
    to_regprocedure('public._studio_guest_limits(uuid)') is not null and to_regprocedure('public._r324_limit_one(jsonb)') is not null
    and to_regprocedure('public._r324_count_text(integer,boolean)') is not null and to_regprocedure('public._r324_count(jsonb)') is not null
    and not has_function_privilege('anon', 'public._studio_guest_limits(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._studio_guest_limits(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r324_tg_quote_counts()', 'execute'));
  perform pg_temp.res('02 a studio that never saved limits: 20000 / 20000 / 20000, written 20,000',
    public._studio_guest_limits('00000000-0000-4000-8000-0000000000ff') @> '{"guests": 20000, "plates": 20000, "chairs": 20000, "guests_text": "20,000"}'::jsonb);
  perform pg_temp.res('03 one limit: 1..100000, missing / bad / below 1 = 20000, decimals cut, text numbers read',
    public._r324_limit_one('50000') = 50000 and public._r324_limit_one('500000') = 100000 and public._r324_limit_one('"abc"') = 20000
    and public._r324_limit_one('true') = 20000 and public._r324_limit_one('-5') = 20000 and public._r324_limit_one('0') = 20000
    and public._r324_limit_one('12345.7') = 12345 and public._r324_limit_one('"12000"') = 12000 and public._r324_limit_one(null) = 20000);
  perform pg_temp.res('04 numbers in the studio''s way: India 1,00,000 / 20,000, elsewhere 100,000',
    public._r324_count_text(100000, true) = '1,00,000' and public._r324_count_text(20000, true) = '20,000'
    and public._r324_count_text(100000, false) = '100,000' and public._r324_count_text(300, true) = '300');
end $$;

-- the studio's limits from its own pricing settings (plates never below guests, chairs never below 70% of guests)
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; j jsonb; begin
  perform pg_temp.su();
  insert into public.app_config(org_id, key, value) values (o, 'pricing', '{"maxGuests": 50000, "maxPlates": 10000, "maxChairs": 100, "taxCountry": "AE"}'::jsonb)
    on conflict (org_id, key) do update set value = excluded.value;
  j := public._studio_guest_limits(o);
  perform pg_temp.res('05 a studio''s own limits: plates >= guests, chairs >= 70% of guests, AE numbers 50,000',
    j @> '{"guests": 50000, "plates": 50000, "chairs": 35000, "guests_text": "50,000"}'::jsonb, j::text);
end $$;

do $$ declare d text; begin
  perform pg_temp.su();
  d := pg_get_functiondef('public.public_enquiry_submit__pre0276(text,jsonb)'::regprocedure);
  perform pg_temp.res('06 the enquiry form: info tells the studio limit, submit checks it (no fixed 100000 left)',
    position('_studio_guest_limits(v_org)' in pg_get_functiondef('public.public_enquiry_info(text)'::regprocedure)) > 0
    and position('not between 1 and (public._studio_guest_limits(v_org)' in d) > 0 and position('and 100000 then' in d) = 0, d);
  d := pg_get_functiondef('public.public_booklet_choose__pre0156(uuid,uuid,integer,text,text)'::regprocedure);
  perform pg_temp.res('07 the booklet: packages tell guest_limit (Max guests), the choice checks it twice (a package''s own max still wins)',
    position('''guest_limit'', (public._studio_guest_limits(q.org_id) ->> ''guests'')' in pg_get_functiondef('public.public_booklet_packages__pre0260(uuid)'::regprocedure)) > 0
    and (length(d) - length(replace(d, '_studio_guest_limits(q.org_id)', ''))) / length('_studio_guest_limits(q.org_id)') = 2
    and position('least(100000' in d) = 0 and position('coalesce(t.max_guests, 100000)' in d) > 0);
  perform pg_temp.res('08 the wrappers in front are untouched (security check, cancelled events, wrong-code cap, free-trial swap)',
    position('r26-captcha-0276' in pg_get_functiondef('public.public_enquiry_submit(text,jsonb)'::regprocedure)) > 0
    and position('r125-0334' in pg_get_functiondef('public.public_booklet_choose(uuid,uuid,integer,text,text)'::regprocedure)) > 0
    and position('r125-0334' in pg_get_functiondef('public.public_booklet_packages(uuid)'::regprocedure)) > 0
    and not has_function_privilege('anon', 'public.public_enquiry_submit__pre0276(text, jsonb)', 'execute')
    and has_function_privilege('anon', 'public.public_enquiry_submit(text, jsonb)', 'execute'));
end $$;

-- the quote safety net: a NEW count above 1,00,000 is refused; a row that already holds more keeps saving its other edits
do $$ declare e1 text; e2 text; e3 text; e4 text; q uuid := 'a0000000-0000-4000-8000-00000000da01'; begin
  perform pg_temp.su();
  e1 := pg_temp.try('update public.quotes set client = coalesce(client, ''{}''::jsonb) || ''{"guests": 150000}''::jsonb where id = ''' || q || '''');
  e2 := pg_temp.try('update public.quotes set pricing = coalesce(pricing, ''{}''::jsonb) || ''{"guests": "200000"}''::jsonb where id = ''' || q || '''');
  e3 := pg_temp.try('update public.quotes set client = coalesce(client, ''{}''::jsonb) || ''{"guests": 100000, "chairs": 70000}''::jsonb where id = ''' || q || '''');
  perform pg_temp.res('09 a NEW guest / plate count above 1,00,000 is refused (22003); 1,00,000 itself is fine',
    e1 like '22003%Guests can be at most 1,00,000.%' and e2 like '22003%Plates can be at most 1,00,000.%' and e3 = '', e1 || ' | ' || e2 || ' | ' || e3);
  -- an old row that already holds more (written before 0497): its other edits still save, and the count stays
  set local session_replication_role = replica;
  update public.quotes set client = coalesce(client, '{}'::jsonb) || '{"guests": 2000000}'::jsonb where id = q;
  set local session_replication_role = origin;
  e4 := pg_temp.try('update public.quotes set client = client || ''{"name": "Kept As Saved"}''::jsonb where id = ''' || q || '''');
  perform pg_temp.res('10 a row that already holds more saves its other edits; the count is never changed by itself',
    e4 = '' and (select client ->> 'guests' from public.quotes where id = q) = '2000000' and (select client ->> 'name' from public.quotes where id = q) = 'Kept As Saved', e4);
end $$;

-- the safety net as a signed-in studio user (the role the app saves with): a normal count saves, a NEW 150000 is refused
do $$ declare r1 text; r2 text; q uuid := 'a0000000-0000-4000-8000-00000000da01'; begin
  perform pg_temp.su();
  r1 := pg_temp.as_try('a_admin@a.test', 'update public.quotes set client = client || ''{"guests": 300}''::jsonb where id = ''' || q || '''');
  r2 := pg_temp.as_try('a_admin@a.test', 'update public.quotes set client = client || ''{"guests": 150000}''::jsonb where id = ''' || q || '''');
  perform pg_temp.res('13 signed in: a normal count saves, a NEW 1,50,000 is refused (22003), never a permission error',
    r1 = 'ok:1' and r2 like 'err:22003:%', r1 || ' | ' || r2);
end $$;

-- zero data loss: a third run of 0497 changes no quote, lead or setting (compared with the state just before it)
create temp table _md5b as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(l::text, '|' order by l.id), '')) from public.leads l) as leads,
  (select md5(coalesce(string_agg(a::text, '|' order by a.org_id, a.key), '')) from public.app_config a) as cfg;
set client_min_messages = error;
\ir ../../supabase/migrations/0497_r324_guest_limits.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('11 a third run changes no quote, lead or setting row',
    (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) = (select quotes from _md5b)
    and (select md5(coalesce(string_agg(l::text, '|' order by l.id), '')) from public.leads l) = (select leads from _md5b)
    and (select md5(coalesce(string_agg(a::text, '|' order by a.org_id, a.key), '')) from public.app_config a) = (select cfg from _md5b));
  perform pg_temp.res('12 the database rules on guest counts are unchanged (leads / packages still at most 100000)',
    position('100000' in pg_get_constraintdef((select oid from pg_constraint where conname = 'leads_guest_count_range_chk'))) > 0
    and position('100000' in pg_get_constraintdef((select oid from pg_constraint where conname = 'menu_templates_pkg_guests_chk'))) > 0);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 13 then 'R324-GUEST-LIMITS-0497: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R324-GUEST-LIMITS-0497: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
