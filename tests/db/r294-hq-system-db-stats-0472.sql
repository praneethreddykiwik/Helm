-- r294-hq-system-db-stats-0472.sql -- R294: HQ Overview - Database and server (hq_system_db_stats).
-- Proves: grants (signed-in only, anon refused, definer, empty search path); the HQ Owner (two-step) gets the database size,
-- open connections / max_connections and the 10 biggest tables (name, bytes, rows) as numbers only; HQ at one step (aal1),
-- a studio admin and anon refused; nothing written; applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0472_r294_hq_system_db_stats.sql
\ir ../../supabase/migrations/0472_r294_hq_system_db_stats.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.hq(p_email text) returns void language plpgsql as $$
declare u uuid; t double precision := extract(epoch from now()); amr jsonb; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email; perform auth.login_as(u);
  amr := jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', floor(t - 10)), jsonb_build_object('method', 'password', 'timestamp', floor(t - 3600)));
  perform set_config('request.jwt.claims', (auth.jwt() || jsonb_build_object('aal', 'aal2', 'amr', amr))::text, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- ---- setup: HQ Owner ------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  perform pg_temp.mkuser('admin@helm.events');
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 signed-in people may call it (HQ role checked inside), anon may not; definer with an empty search path',
    has_function_privilege('authenticated', 'public.hq_system_db_stats()', 'execute')
    and not has_function_privilege('anon', 'public.hq_system_db_stats()', 'execute')
    and (select p.prosecdef and 'search_path=""' = any (p.proconfig) from pg_proc p where p.oid = 'public.hq_system_db_stats()'::regprocedure));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare r jsonb; n0 bigint; begin
  perform pg_temp.su(); n0 := (select count(*) from public.audit_log);
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_system_db_stats();
  perform pg_temp.su();
  perform pg_temp.res('02 HQ Owner: database size, connections, max connections as numbers',
    (r ->> 'db_bytes')::bigint > 0 and (r ->> 'connections')::int >= 1 and (r ->> 'max_connections')::int > 0
    and (r ->> 'marker') = 'r294-0472', left(r::text, 300));
  perform pg_temp.res('03 the biggest tables: at most 10, biggest first, name + bytes + rows only',
    jsonb_array_length(r -> 'tables') between 1 and 10
    and (r -> 'tables' -> 0 ->> 'bytes')::bigint >= (r -> 'tables' -> (jsonb_array_length(r -> 'tables') - 1) ->> 'bytes')::bigint
    and (select bool_and(x ?& array['name', 'bytes', 'rows'] and (select count(*) from jsonb_object_keys(x)) = 3) from jsonb_array_elements(r -> 'tables') x)
    and not exists (select 1 from jsonb_array_elements(r -> 'tables') x where x ->> 'name' like 'pg_catalog.%' or x ->> 'name' like 'information_schema.%'),
    left(r::text, 300));
  perform pg_temp.res('04 nothing written', (select count(*) from public.audit_log) = n0);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare e text; begin
  perform pg_temp.login('admin@helm.events');
  e := pg_temp.try($q$ select public.hq_system_db_stats() $q$);
  perform pg_temp.su();
  perform pg_temp.res('05 HQ Owner without the two-step code (aal1) refused', e like '42501%' or e like 'P0001%', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try($q$ select public.hq_system_db_stats() $q$);
  perform pg_temp.su();
  perform pg_temp.res('06 a studio admin refused', e like '42501%', e);
  perform pg_temp.as_anon();
  e := pg_temp.try($q$ select public.hq_system_db_stats() $q$);
  perform pg_temp.su();
  perform pg_temp.res('07 anon refused', e like '42501%', e);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('08 applied twice: one function, marker 472',
    (select count(*) from pg_proc where proname = 'hq_system_db_stats' and pronamespace = 'public'::regnamespace) = 1
    and exists (select 1 from public.helm_schema_markers where num = 472));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R294-HQ-SYSTEM-DB-STATS-0472: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R294-HQ-SYSTEM-DB-STATS-0472: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
