-- r304-studio-gmail-0477.sql -- R304: a studio's own Gmail (0477). Proves: only a studio ADMIN with a fresh two-step code starts;
-- a free trial never; the ticket is one-use, for the same person + studio, 10 minutes, only its hash is stored; the key is in the
-- Vault and nowhere else, no API role can read the tables or the server functions; what the page gets never holds the key; an answer
-- about an old key is ignored; one notice per connection; a sending limit pauses; disconnect removes the key; another studio sees
-- nothing; audit rows; deletion lists; applied twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0477_r304_studio_gmail.sql
\ir ../../supabase/migrations/0477_r304_studio_gmail.sql
set client_min_messages = warning;
begin;
-- a stand-in for Supabase Vault (the real one exists on staging / production), as in r129-studio-whatsapp-0337.sql
create schema if not exists vault;
create table if not exists vault.secrets (id uuid primary key default gen_random_uuid(), secret text, name text, description text);
create or replace view vault.decrypted_secrets as select id, secret as decrypted_secret, name from vault.secrets;
create or replace function vault.create_secret(p_secret text, p_name text, p_desc text) returns uuid language sql as $$
  insert into vault.secrets(secret, name, description) values (p_secret, p_name, p_desc) returning id $$;
create or replace function vault.update_secret(p_id uuid, p_secret text) returns void language sql as $$ update vault.secrets set secret = p_secret where id = p_id $$;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$ begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_aal text default 'aal2', p_age int default 30) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', p_aal,
    'amr', case when p_aal = 'aal2' then jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - p_age)) else '[]'::jsonb end)::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.svc() returns void language plpgsql as $$ begin perform pg_temp.su();
  perform set_config('request.jwt.claims', '{"role":"service_role"}', false); perform set_config('role', 'service_role', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.err(p_sql text) returns text language plpgsql as $$ begin execute p_sql; return 'no error'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on all functions in schema pg_temp to anon, authenticated, service_role;

insert into _kv select 'A', org_id::text from public.profiles where email = 'a_admin@a.test';
insert into _kv select 'B', org_id::text from public.profiles where email = 'b_admin@b.test';
insert into _kv select 'ua', id::text from auth.users where email = 'a_admin@a.test';
insert into _kv select 'us', id::text from auth.users where email = 'a_staff@a.test';
insert into auth.mfa_factors(id, user_id, factor_type, status, created_at, updated_at)
  select gen_random_uuid(), id, 'totp', 'verified', now(), now() from auth.users where email in ('a_admin@a.test', 'a_staff@a.test');
-- the paid / trial answer is 0179's own (tested there): here it is switched by hand
create or replace function public._tb179_no_send(p_org uuid) returns boolean language sql stable as $$ select coalesce(current_setting('t.trial', true), '') = 'on' $$;

select pg_temp.login('a_admin@a.test', 'aal1');
select pg_temp.res('01 no two-step code = refused', pg_temp.err('select public.studio_mail_begin()') like '42501%', pg_temp.err('select public.studio_mail_begin()'));
select pg_temp.login('a_admin@a.test', 'aal2', 3600);
select pg_temp.res('02 an old code = asked again', pg_temp.err('select public.studio_mail_begin()') like '42501 R35_REAUTH%');
select pg_temp.login('a_staff@a.test');
select pg_temp.res('03 not an admin = refused (start, disconnect)', pg_temp.err('select public.studio_mail_begin()') like '42501%' and pg_temp.err('select public.studio_mail_disconnect()') like '42501%');
select set_config('t.trial', 'on', false);
select pg_temp.login('a_admin@a.test');
select pg_temp.res('04 a free trial can not connect', pg_temp.err('select public.studio_mail_begin()') like 'P0001 MAIL_TRIAL%' and (public.my_studio_mail() ->> 'trial')::boolean);
select set_config('t.trial', 'off', false);
insert into _kv select 'state', public.studio_mail_begin();
select pg_temp.res('05 the admin gets a ticket', pg_temp.get('state') ~ '^[0-9a-f]{64}$');
select pg_temp.res('06 no page can read the tables', pg_temp.err('select 1 from public.studio_mail_accounts') like '42501%' and pg_temp.err('select 1 from public.studio_mail_oauth_states') like '42501%');
select pg_temp.res('07 no page can call the server functions', pg_temp.err('select public.studio_mail_creds(gen_random_uuid())') like '42501%' and pg_temp.err('select public.studio_mail_orgs()') like '42501%'
  and pg_temp.err($q$select public.studio_mail_save(gen_random_uuid(), gen_random_uuid(), 'a@b.com', repeat('x', 40))$q$) like '42501%'
  and pg_temp.err($q$select public.studio_mail_state_take('x', gen_random_uuid(), gen_random_uuid())$q$) like '42501%');
select pg_temp.su();
select pg_temp.res('08 only the hash of the ticket is stored', not exists (select 1 from public.studio_mail_oauth_states s where s::text like '%' || pg_temp.get('state') || '%') and (select count(*) = 1 from public.studio_mail_oauth_states));
select pg_temp.svc();
select pg_temp.res('09 an unopened ticket can not be finished', public.studio_mail_state_take(pg_temp.get('state'), pg_temp.get('ua')::uuid, pg_temp.get('A')::uuid) is null);
select pg_temp.res('10 open: another person is refused, the owner once', not public.studio_mail_state_open(pg_temp.get('state'), pg_temp.get('us')::uuid, repeat('v', 64), 'https://x.test/integrations')
  and public.studio_mail_state_open(pg_temp.get('state'), pg_temp.get('ua')::uuid, repeat('v', 64), 'https://x.test/integrations')
  and not public.studio_mail_state_open(pg_temp.get('state'), pg_temp.get('ua')::uuid, repeat('w', 64), 'https://evil.test/integrations'));
select pg_temp.res('11 take: wrong person / wrong studio refused, then once', public.studio_mail_state_take(pg_temp.get('state'), pg_temp.get('us')::uuid, pg_temp.get('A')::uuid) is null
  and public.studio_mail_state_take(pg_temp.get('state'), pg_temp.get('ua')::uuid, pg_temp.get('B')::uuid) is null
  and public.studio_mail_state_take(pg_temp.get('state'), pg_temp.get('ua')::uuid, pg_temp.get('A')::uuid) ->> 'verifier' = repeat('v', 64)
  and public.studio_mail_state_take(pg_temp.get('state'), pg_temp.get('ua')::uuid, pg_temp.get('A')::uuid) is null);
select pg_temp.su();
insert into public.studio_mail_oauth_states(state_hash, org_id, user_id, verifier, expires_at) values (public._r304_hash('old'), pg_temp.get('A')::uuid, pg_temp.get('ua')::uuid, repeat('v', 64), now() - interval '1 second');
select pg_temp.svc();
select pg_temp.res('12 an expired ticket is dead', public.studio_mail_state_take('old', pg_temp.get('ua')::uuid, pg_temp.get('A')::uuid) is null);
select pg_temp.res('13 bad address / key refused', pg_temp.err(format($q$select public.studio_mail_save(%L, %L, 'not an address', repeat('x', 40))$q$, pg_temp.get('A'), pg_temp.get('ua'))) like '22023%'
  and pg_temp.err(format($q$select public.studio_mail_save(%L, %L, 'a@b.com', 'short')$q$, pg_temp.get('A'), pg_temp.get('ua'))) like '22023%');
select public.studio_mail_save(pg_temp.get('A')::uuid, pg_temp.get('ua')::uuid, 'Bookings@Studio-A.test', 'SECRET-KEY-ONE-0123456789');
select pg_temp.res('14 saved: the sender gets the key, the address and the studio name', (select c ->> 'token' = 'SECRET-KEY-ONE-0123456789' and c ->> 'email' = 'bookings@studio-a.test' and coalesce(c ->> 'name', '') <> '' from public.studio_mail_creds(pg_temp.get('A')::uuid) c)
  and public.studio_mail_orgs() = array[pg_temp.get('A')::uuid] and public.studio_mail_creds(pg_temp.get('B')::uuid) is null);
select pg_temp.su();
select pg_temp.res('15 the key is only in the Vault', not exists (select 1 from public.studio_mail_accounts a where a::text like '%SECRET-KEY%') and not exists (select 1 from public.audit_log a where a::text like '%SECRET-KEY%')
  and (select count(*) = 1 from vault.decrypted_secrets d where d.decrypted_secret = 'SECRET-KEY-ONE-0123456789'));
select pg_temp.login('a_admin@a.test', 'aal2', 3600);
select pg_temp.res('16 the page sees the address and the state, never the key', (select m ->> 'status' = 'connected' and m ->> 'email' = 'bookings@studio-a.test' and m::text not like '%SECRET%' and m::text not like '%secret%' from public.my_studio_mail() m));
select pg_temp.login('b_admin@b.test', 'aal1');
select pg_temp.res('17 another studio sees nothing', (select m ->> 'status' = 'none' and m ->> 'email' is null from public.my_studio_mail() m));
select pg_temp.su(); insert into _kv select 'c1', connected_at::text from public.studio_mail_accounts; select pg_temp.svc();
select public.studio_mail_mark(pg_temp.get('A')::uuid, pg_temp.get('c1')::timestamptz, 'wait', 'sending_limit', 60);
select pg_temp.res('18 a sending limit pauses the mailbox, the page says so', public.studio_mail_creds(pg_temp.get('A')::uuid) is null and public.studio_mail_orgs() = array[]::uuid[]);
select pg_temp.su(); update public.studio_mail_accounts set paused_until = now() - interval '1 second'; select pg_temp.svc();
select pg_temp.res('19 after the pause it is used again', public.studio_mail_creds(pg_temp.get('A')::uuid) is not null);
select pg_temp.res('20 broken: one notice to the person who connected it', (select m ->> 'notify' = 'true' and m ->> 'to' = 'a_admin@a.test' from public.studio_mail_mark(pg_temp.get('A')::uuid, pg_temp.get('c1')::timestamptz, 'broken', 'access_removed') m)
  and (select m ->> 'notify' = 'false' and m ->> 'to' is null from public.studio_mail_mark(pg_temp.get('A')::uuid, pg_temp.get('c1')::timestamptz, 'broken', 'access_removed') m));
select pg_temp.res('20b a broken mailbox is not used', public.studio_mail_creds(pg_temp.get('A')::uuid) is null);
select public.studio_mail_save(pg_temp.get('A')::uuid, pg_temp.get('ua')::uuid, 'bookings@studio-a.test', 'SECRET-KEY-TWO-0123456789');
select pg_temp.res('21 a late answer about the OLD key does not break the new connection', public.studio_mail_mark(pg_temp.get('A')::uuid, pg_temp.get('c1')::timestamptz, 'broken', 'access_removed') ->> 'result' = 'ignored'
  and public.studio_mail_creds(pg_temp.get('A')::uuid) ->> 'token' = 'SECRET-KEY-TWO-0123456789');
select pg_temp.su();
select pg_temp.res('22 reconnecting replaces the key, no old key is left', (select count(*) = 1 from vault.decrypted_secrets d where d.decrypted_secret like 'SECRET-KEY-%'));
select set_config('t.trial', 'on', false); select pg_temp.svc();
select pg_temp.res('23 a studio without a paid plan never sends from its mailbox', public.studio_mail_creds(pg_temp.get('A')::uuid) is null);
select set_config('t.trial', 'off', false);
select pg_temp.login('a_admin@a.test', 'aal2', 3600);
select pg_temp.su();
insert into public.studio_subscriptions(org_id, status) values (pg_temp.get('A')::uuid, 'suspended') on conflict (org_id) do update set status = 'suspended';
select pg_temp.login('a_admin@a.test');
select pg_temp.res('23b a suspended studio can not start connecting (read-only guard)', pg_temp.err('select public.studio_mail_begin()') like '25006%', pg_temp.err('select public.studio_mail_begin()'));
select pg_temp.login('a_admin@a.test', 'aal2', 3600);
select pg_temp.res('24 disconnect needs no code and works for a suspended studio', public.studio_mail_disconnect() ->> 'status' = 'disconnected');
select pg_temp.res('24b nothing is shown after it', public.my_studio_mail() ->> 'status' = 'none' and public.my_studio_mail() ->> 'email' is null and public.studio_mail_disconnect() ->> 'status' = 'none');
select pg_temp.su();
select pg_temp.res('25 the key is gone, the record stays', not exists (select 1 from vault.decrypted_secrets d where d.decrypted_secret like 'SECRET-KEY-%') and (select status = 'disabled' and token_secret_id is null and disconnected_at is not null from public.studio_mail_accounts));
select pg_temp.res('26 audit: connected twice, disconnected once', (select count(*) filter (where action = 'studio_mail.connect') = 2 and count(*) filter (where action = 'studio_mail.disconnect') = 1 from public.audit_log where entity = 'studio_mail_accounts'));
select pg_temp.res('27 deletion lists know both tables (once)', (select (length(d) - length(replace(d, '''studio_mail_oauth_states''', ''))) / 26 = 1 from (select pg_get_functiondef('public._tr184_purge_tables()'::regprocedure) d) x)
  and (select (length(d) - length(replace(d, '''studio_mail_accounts''', ''))) / 22 = 1 from (select pg_get_functiondef('public._tr184_keep_tables()'::regprocedure) d) x));
select pg_temp.res('28 anon can call nothing', not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'studio\_mail\_%' or p.proname in ('my_studio_mail', '_r304_hash')) and has_function_privilege('anon', p.oid, 'execute')));
select name, result from _rs where result <> 'PASS';
select case when count(*) = 31 and bool_and(result = 'PASS') then 'R304-STUDIO-GMAIL-0477: ALL PASS (31/31)' else 'R304-STUDIO-GMAIL-0477: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
