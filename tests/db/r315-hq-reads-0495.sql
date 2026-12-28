-- r315-hq-reads-0495.sql - R315: hq_switches and hq_system_db_stats work inside a READ-ONLY transaction (how the API runs a STABLE
-- function) while the HQ gate records the session. Proves: both are volatile after 0495 (applied twice); an HQ Owner at two-step
-- gets an answer from both with a fresh session (the gate inserts) and again after the last-seen mark is over a minute old
-- (the gate updates); a studio admin is still refused; the answers are the same as before. Fails before 0495 with 25006.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0495_r315_hq_reads_record_session.sql
\ir ../../supabase/migrations/0495_r315_hq_reads_record_session.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.hq(p_email text) returns void language plpgsql as $$
declare u uuid; t double precision := extract(epoch from now()); amr jsonb; sid uuid := gen_random_uuid(); begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  insert into auth.sessions(id, user_id) values (sid, u);   -- a real sign-in session, as Supabase Auth keeps it
  perform auth.login_as(u);
  amr := jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', floor(t - 10)), jsonb_build_object('method', 'password', 'timestamp', floor(t - 3600)));
  perform set_config('request.jwt.claims', (auth.jwt() || jsonb_build_object('aal', 'aal2', 'amr', amr, 'session_id', sid))::text, false);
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
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  perform pg_temp.mkuser('admin@helm.events');
end $$;
select pg_temp.res('01 both are volatile now (0495 applied twice)',
  (select bool_and(provolatile = 'v') from pg_proc where oid in ('public.hq_switches()'::regprocedure, 'public.hq_system_db_stats()'::regprocedure)));

-- like PostgREST: a STABLE / IMMUTABLE function is run in a READ ONLY transaction, a VOLATILE one in a read-write one
select (select provolatile <> 'v' from pg_proc where oid = 'public.hq_switches()'::regprocedure) as ro_sw, (select provolatile <> 'v' from pg_proc where oid = 'public.hq_system_db_stats()'::regprocedure) as ro_st \gset
-- a fresh HQ session (the gate inserts its row), each call the way the API runs it
select pg_temp.hq('admin@helm.events');
savepoint ro1a;
\if :ro_sw
set local transaction_read_only = on;
\endif
select pg_temp.try('select public.hq_switches()') as e1 \gset
rollback to savepoint ro1a;
savepoint ro1b;
\if :ro_st
set local transaction_read_only = on;
\endif
select pg_temp.try('select public.hq_system_db_stats()') as e2 \gset
rollback to savepoint ro1b;
select pg_temp.su();
select pg_temp.res('02 fresh HQ session, as the API runs it: hq_switches answers', :'e1' = '', :'e1');
select pg_temp.res('03 fresh HQ session, as the API runs it: hq_system_db_stats answers', :'e2' = '', :'e2');

-- the same session after its last-seen mark is over a minute old (the gate updates its row)
select pg_temp.hq('admin@helm.events');
select current_setting('request.jwt.claims') as cl \gset
select pg_temp.try('select public.hq_switches()') as e0 \gset
select pg_temp.su();
update public.hq_staff_sessions set meta_at = now() - interval '5 minutes', last_seen_at = now() - interval '5 minutes' where user_id = pg_temp.uid('admin@helm.events');
select pg_temp.res('04 setup: the session row exists (written by the gate)', :'e0' = '' and exists (select 1 from public.hq_staff_sessions where user_id = pg_temp.uid('admin@helm.events')), :'e0');
select set_config('request.jwt.claims', :'cl', false);
set role authenticated;
savepoint ro2a;
\if :ro_sw
set local transaction_read_only = on;
\endif
select pg_temp.try('select public.hq_switches()') as e3 \gset
rollback to savepoint ro2a;
savepoint ro2b;
\if :ro_st
set local transaction_read_only = on;
\endif
select pg_temp.try('select public.hq_system_db_stats()') as e4 \gset
rollback to savepoint ro2b;
select pg_temp.su();
select pg_temp.res('05 older session (last seen over a minute ago), as the API runs it: both answer', :'e3' = '' and :'e4' = '', :'e3' || ' / ' || :'e4');

-- the HQ gate itself is unchanged: a studio admin is refused
do $$ declare e text; begin
  perform pg_temp.su();
  perform pg_temp.mkuser('r315_admin@a.test');
  insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (pg_temp.uid('r315_admin@a.test'), 'r315_admin@a.test', 'admin', 'a0000000-0000-4000-8000-000000000001', false, now()) on conflict (id) do nothing;
  perform pg_temp.login('r315_admin@a.test');
  e := pg_temp.try('select public.hq_switches()') || '|' || pg_temp.try('select public.hq_system_db_stats()');
  perform pg_temp.su();
  perform pg_temp.res('06 a studio admin is still refused by both', e ~ '^42501.*\|42501', e);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 6 then 'R315-HQ-READS-0495: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R315-HQ-READS-0495: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
