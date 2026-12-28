-- e2e-preaccount-0498.sql - E2E-1226 AUTH-01 (HIGH): pre-account takeover. Proves: 0498 applied twice; when a self sign-up's
-- e-mail is confirmed (email_confirmed_at NULL -> set by an UPDATE, the way Supabase Auth's confirm link does it) the password
-- set before the proof becomes '' (no password; my_needs_password says true for that person) and the sign-up notes are
-- stripped - also when Supabase Auth writes its in-memory copy back in the same transaction; a later edit of the notes is
-- kept. NOT touched: Google logins, logins made by Helm / HQ with a password (admin createUser email_confirm, never sent a
-- confirm e-mail), e-mail changes, logins already confirmed; an invited login keeps its invitation keys. A pre-listed HQ
-- (platform_admins) address signed up by a stranger loses the stranger's password too. One audit row per reset. A third run
-- changes no auth.users row. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0498_e2e_preaccount_takeover.sql
\ir ../../supabase/migrations/0498_e2e_preaccount_takeover.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
-- a login the way Supabase Auth makes it (no Helm guard is skipped: on_auth_user_created, e-mail guards all run)
create or replace function pg_temp.mk(p_email text, p_pw text, p_provider text, p_confirmed boolean, p_sent boolean,
                                      p_meta jsonb, p_invited boolean default false) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, invited_at, confirmation_token,
                          confirmation_sent_at, recovery_token, email_change, email_change_token_new,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values (v, 'authenticated', 'authenticated', p_email,
          case when p_pw = '' then '' else extensions.crypt(p_pw, extensions.gen_salt('bf')) end,
          case when p_confirmed then now() end, case when p_invited then now() end, case when p_sent then 'tok' else '' end,
          case when p_sent then now() - interval '2 minutes' end, '', '', '',
          jsonb_build_object('provider', p_provider, 'providers', jsonb_build_array(p_provider)), p_meta, now(), now());
  insert into auth.identities (user_id, identity_data, provider, provider_id)
    values (v, jsonb_build_object('sub', v::text, 'email', p_email), p_provider, v::text);
  return v;
end $$;
-- Supabase Auth's confirm: one UPDATE of the confirm columns, then (same transaction) its in-memory notes + email_verified
create or replace function pg_temp.confirm(p_id uuid, p_mem jsonb default null) returns void language plpgsql as $$
begin
  update auth.users set confirmation_token = '', email_confirmed_at = now() where id = p_id;
  if p_mem is not null then update auth.users set raw_user_meta_data = p_mem || '{"email_verified": true}'::jsonb where id = p_id; end if;
end $$;
create or replace function pg_temp.pw_ok(p_id uuid, p_pw text) returns boolean language sql as $$
  select coalesce(u.encrypted_password, '') <> '' and u.encrypted_password = extensions.crypt(p_pw, u.encrypted_password)
    from auth.users u where u.id = p_id
$$;
create or replace function pg_temp.keys(p_id uuid) returns text language sql as $$
  select coalesce((select string_agg(k, ',' order by k) from jsonb_object_keys(u.raw_user_meta_data) k), '') from auth.users u where u.id = p_id
$$;

do $$
declare
  atk jsonb := '{"sub":"s","email":"victim0498@lab.test","email_verified":false,"phone_verified":false,"full_name":"ATTACKER NAME",
                 "helm_signup_ref":{"code":"EVIL1","via":"typed"},"helm_signup_intent":"trial","helm_terms_agreed_at":"2026-12-27T00:00:00Z",
                 "helm_adult_confirmed_at":"2026-12-27T00:00:00Z"}';
  v uuid; g uuid; a uuid; a2 uuid; c uuid; e uuid; i uuid; h uuid; n0 bigint; nr text; np boolean;
begin
  -- (a) the attack: a stranger's sign-up (password P1, notes), then the real owner opens the confirm link
  v := pg_temp.mk('victim0498@lab.test', 'Attacker!Pass-111', 'email', false, true, atk);
  select count(*) into n0 from public.audit_log where action = 'auth.unproven_signup_reset';
  perform pg_temp.confirm(v, atk);
  perform pg_temp.res('01 confirm: the password set before the proof is gone (P1 no longer matches, the login has no password)',
    not pg_temp.pw_ok(v, 'Attacker!Pass-111') and (select encrypted_password from auth.users where id = v) = ''
    and (select email_confirmed_at is not null from auth.users where id = v));
  perform pg_temp.res('02 confirm: the sign-up notes are stripped, also after Supabase writes its in-memory copy back (same transaction)',
    pg_temp.keys(v) = 'email,email_verified,phone_verified,sub'
    and (select (raw_user_meta_data ->> 'email_verified')::boolean from auth.users where id = v), pg_temp.keys(v));
  perform auth.login_as(v);
  np := public.my_needs_password();
  perform auth.logout(); execute 'reset role';
  perform pg_temp.res('03 the person is asked to create a password (my_needs_password = true for them)', np is true, coalesce(np::text, 'null'));
  perform pg_temp.res('04 one audit row (auth.unproven_signup_reset) names what was removed',
    (select count(*) from public.audit_log where action = 'auth.unproven_signup_reset') = n0 + 1
    and exists (select 1 from public.audit_log where action = 'auth.unproven_signup_reset' and entity_id = v::text
                and (changed ->> 'had_password')::boolean and changed -> 'removed_keys' ? 'helm_signup_ref'));
  -- later (a new transaction - the mark is gone): the person's own "Create your password" step saves a password + notes
  perform set_config('helm.r498_reset', '', true);
  update auth.users set encrypted_password = extensions.crypt('Victim!Own-333', extensions.gen_salt('bf')),
                        raw_user_meta_data = raw_user_meta_data || '{"full_name":"Victim Real","helm_signup_intent":"trial"}'::jsonb where id = v;
  perform pg_temp.res('05 afterwards the person''s own password and notes are kept (P3 works, P1 never)',
    pg_temp.pw_ok(v, 'Victim!Own-333') and not pg_temp.pw_ok(v, 'Attacker!Pass-111')
    and (select raw_user_meta_data ->> 'full_name' from auth.users where id = v) = 'Victim Real');

  -- (b) untouched: a Google login (made already proven; also an odd one confirmed later)
  g := pg_temp.mk('google0498@lab.test', '', 'google', false, false, '{"full_name":"G User","avatar_url":"https://x.test/a.png","email_verified":true}');
  perform pg_temp.confirm(g, null);
  perform pg_temp.res('06 a Google login keeps its name and picture (provider google)',
    (select raw_user_meta_data ->> 'full_name' = 'G User' and raw_user_meta_data ? 'avatar_url' from auth.users where id = g));
  -- (b) untouched: Helm / HQ made the login with a password and confirmed it (invite-signup createUser email_confirm, HQ add user):
  -- Supabase inserts it and then confirms it - no confirm e-mail was ever sent
  a := pg_temp.mk('admin0498@lab.test', 'Chosen!Pass-444', 'email', false, false, '{"full_name":"Made By Admin"}');
  perform pg_temp.confirm(a, '{"full_name":"Made By Admin"}');
  a2 := pg_temp.mk('admin0498b@lab.test', 'Chosen!Pass-555', 'email', true, false, '{"full_name":"Made Confirmed"}');
  perform pg_temp.res('07 a login made by Helm / HQ keeps its password and name (confirmed in the same step or made confirmed)',
    pg_temp.pw_ok(a, 'Chosen!Pass-444') and (select raw_user_meta_data ->> 'full_name' from auth.users where id = a) = 'Made By Admin'
    and pg_temp.pw_ok(a2, 'Chosen!Pass-555'));
  -- (b) untouched: a login already confirmed (a later confirm time) and an e-mail change
  c := pg_temp.mk('confirmed0498@lab.test', 'Own!Pass-666', 'email', true, true, '{"full_name":"Already In","helm_signup_intent":"trial"}');
  update auth.users set email_confirmed_at = now() + interval '1 minute' where id = c;
  update auth.users set raw_user_meta_data = raw_user_meta_data || '{"x":1}'::jsonb where id = c;
  e := pg_temp.mk('change0498@lab.test', 'Own!Pass-777', 'email', false, true, '{"full_name":"Changer"}');
  update auth.users set email = 'changed0498@lab.test', email_confirmed_at = now() where id = e;
  perform pg_temp.res('08 an already confirmed login and an e-mail change keep password and notes',
    pg_temp.pw_ok(c, 'Own!Pass-666') and pg_temp.keys(c) = 'full_name,helm_signup_intent,x'
    and pg_temp.pw_ok(e, 'Own!Pass-777') and (select raw_user_meta_data ->> 'full_name' from auth.users where id = e) = 'Changer');
  -- an invited login (Supabase "Invite user"): the invitation's keys stay, the sign-up keys go, no password either way
  i := pg_temp.mk('invited0498@lab.test', '', 'email', false, true, '{"studio":"Aurora","role":"planner","invited_by":"Asha","full_name":"Typed","helm_signup_intent":"trial"}', true);
  perform pg_temp.confirm(i, '{"studio":"Aurora","role":"planner","invited_by":"Asha","full_name":"Typed","helm_signup_intent":"trial"}');
  perform pg_temp.res('09 an invited login keeps studio / role / invited_by, loses full_name and helm_* (no password before, none after)',
    pg_temp.keys(i) = 'email_verified,invited_by,role,studio' and (select encrypted_password from auth.users where id = i) = '', pg_temp.keys(i));
  -- (3) the HQ variant: a pre-listed platform_admins address, signed up first by a stranger
  insert into public.platform_admins (email, added_by) values ('hq-pre0498@helm.events', 'test 0498') on conflict do nothing;
  h := pg_temp.mk('hq-pre0498@helm.events', 'Attacker!Pass-888', 'email', false, true, '{"full_name":"Not Staff"}');
  perform pg_temp.confirm(h, '{"full_name":"Not Staff"}');
  perform pg_temp.res('10 a pre-listed HQ address: the stranger''s password is gone when the staff member confirms',
    not pg_temp.pw_ok(h, 'Attacker!Pass-888') and (select encrypted_password from auth.users where id = h) = ''
    and not ((select raw_user_meta_data from auth.users where id = h) ? 'full_name'));
  -- the triggers are closed to app roles
  perform pg_temp.res('11 the functions are closed to anon / authenticated / service_role',
    not has_function_privilege('anon', 'public._r498_strip_meta(jsonb,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r498_tg_unproven_signup_reset()', 'execute')
    and not has_function_privilege('service_role', 'public._r498_tg_unproven_meta_again()', 'execute'));
end $$;

-- (c) zero data loss + idempotent: a third run of 0498 changes no login
create temp table _md5b as select (select md5(coalesce(string_agg(u::text, '|' order by u.id), '')) from auth.users u) as users;
set client_min_messages = error;
\ir ../../supabase/migrations/0498_e2e_preaccount_takeover.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.res('12 a third run changes no auth.users row and leaves exactly one of each trigger',
    (select md5(coalesce(string_agg(u::text, '|' order by u.id), '')) from auth.users u) = (select users from _md5b)
    and (select count(*) from pg_trigger where tgrelid = 'auth.users'::regclass and tgname in ('a498_unproven_signup_reset', 'a498_unproven_meta_again')) = 2);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 12 then 'E2E-PREACCOUNT-0498: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'E2E-PREACCOUNT-0498: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
