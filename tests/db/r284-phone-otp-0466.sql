-- r284-phone-otp-0466.sql -- R284: WhatsApp phone verification + optional WhatsApp two-step, behind ONE HQ switch (OFF).
-- Proves: the switch is OFF by default and while OFF nothing works server side (no code made, no code checked or counted,
-- no two-step send, no "Verified" ticks, status says off); only an HQ Owner may turn it on (Sales / a studio admin / anon
-- refused) and the change is audited; when ON: 5-minute codes, wrong tries counted, lock after 5, expired refused, the
-- per-account daily cap; cross-account isolation (another account cannot use or burn my code; another studio does not see
-- my tick); the two-step send gate: only a number this account verified, HQ people / helm.events addresses / deactivated
-- members refused, 30 s cooldown, 5 per 15 minutes, 10 per day per account, 10 per day per number, only a hash of the
-- number stored; the code makers are server only; applied twice (the switch value survives a re-run).
-- Re-applies 0466 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0466_r284_phone_otp.sql
\ir ../../supabase/migrations/0466_r284_phone_otp.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_aal text default 'aal1') returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', p_aal)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin perform pg_temp.su(); insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate; end $$;
create or replace function pg_temp.val(p_sql text) returns text language plpgsql as $$
declare v text; begin execute p_sql into v; return v; exception when others then return 'ERR:'||sqlstate; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
grant execute on function pg_temp.val(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql security definer as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- the edge function (service role) asks for a verification code -> the code or ERR:<sqlstate>
create or replace function pg_temp.issue(p_email text, p_phone text) returns text language plpgsql as $$
declare j jsonb; begin
  perform pg_temp.su(); execute 'set role service_role';
  j := public.phone_verify_request(pg_temp.uid(p_email), p_phone);
  execute 'reset role'; return j ->> 'code';
exception when others then execute 'reset role'; return 'ERR:' || sqlstate;
end $$;
-- the Send SMS hook (service role) asks the two-step gate -> 'ok' or ERR:<sqlstate>
create or replace function pg_temp.gate(p_email text, p_phone text) returns text language plpgsql as $$
declare j jsonb; begin
  perform pg_temp.su(); execute 'set role service_role';
  j := public.phone_mfa_send_gate(pg_temp.uid(p_email), p_phone);
  execute 'reset role'; return case when j ->> 'ok' = 'true' then 'ok' else 'no' end;
exception when others then execute 'reset role'; return 'ERR:' || sqlstate;
end $$;
create or replace function pg_temp.check_as(p_email text, p_code text) returns jsonb language plpgsql as $$
declare j jsonb; begin perform pg_temp.login(p_email); j := public.phone_verify_check(p_code); perform pg_temp.su(); return j; end $$;
create or replace function pg_temp.age(p_email text, p_secs int) returns void language sql security definer as $$
  update public.phone_verifications set created_at = created_at - make_interval(secs => p_secs) where user_id = pg_temp.uid(p_email);
  update public.phone_mfa_sends set created_at = created_at - make_interval(secs => p_secs) where user_id = pg_temp.uid(p_email) $$;
create or replace function pg_temp.on_() returns boolean language sql security definer as $$ select phone_otp_on from public.helm_hq_settings where id $$;
grant execute on function pg_temp.on_() to anon, authenticated, service_role;

do $$ begin perform pg_temp.su();
  delete from public.phone_verifications;   -- disposable test DB, rolled back
  delete from public.phone_mfa_sends;
  insert into public.member_profiles (user_id) select id from public.profiles where email in ('a_staff@a.test','b_staff@b.test','a_admin@a.test','b_admin@b.test')
    on conflict (user_id) do nothing;
  update public.member_profiles set phone = '+919876500001' where user_id = pg_temp.uid('a_staff@a.test');
  update public.member_profiles set phone = '+919876500002' where user_id = pg_temp.uid('b_staff@b.test');
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r284sales@helm.events', 'test', 'sales') on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email = 'r284sales@helm.events';
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r284sales@helm.events']) e;
end $$;

-- ---- A. switch OFF (the default): nothing works --------------------------------------------------------------------------
do $$ declare j jsonb; c text; s text; begin
  perform pg_temp.res('01 the switch is OFF by default', not (select phone_otp_on from public.helm_hq_settings where id)
    and (select column_default from information_schema.columns where table_schema = 'public' and table_name = 'helm_hq_settings' and column_name = 'phone_otp_on') = 'false');
  c := pg_temp.issue('a_staff@a.test', '+919876500001');
  perform pg_temp.res('02 OFF: no verification code is made (HL503), no row written', c = 'ERR:HL503'
    and not exists (select 1 from public.phone_verifications), c);
  -- a code row from before the switch went off: OFF must not read or count it
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at)
    values (pg_temp.uid('a_staff@a.test'), '+919876500001', extensions.crypt('111111', extensions.gen_salt('bf', 4)), now() + interval '5 minutes');
  j := pg_temp.check_as('a_staff@a.test', '222222');
  perform pg_temp.res('03 OFF: a code check answers reason off and counts nothing', j ->> 'ok' = 'false' and j ->> 'reason' = 'off'
    and (select attempts from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')) = 0, j::text);
  j := pg_temp.check_as('a_staff@a.test', '111111');
  perform pg_temp.res('04 OFF: even the right code does not verify', j ->> 'ok' = 'false'
    and (select verified_at from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')) is null, j::text);
  delete from public.phone_verifications;
  -- even a number verified earlier gets no two-step code while OFF
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at, verified_at)
    values (pg_temp.uid('a_staff@a.test'), '+919876500001', 'x', now(), now() - interval '1 day');
  perform pg_temp.res('05 OFF: no WhatsApp two-step code is sent (HL503), nothing logged', pg_temp.gate('a_staff@a.test', '+919876500001') = 'ERR:HL503'
    and not exists (select 1 from public.phone_mfa_sends));
  update public.member_profiles set phone_verified_at = now() where user_id = pg_temp.uid('a_staff@a.test');
  perform pg_temp.login('a_admin@a.test'); j := public.phone_verified_ids(); perform pg_temp.su();
  perform pg_temp.res('06 OFF: no Verified ticks on staff records', j = '[]'::jsonb, j::text);
  perform pg_temp.login('a_staff@a.test'); j := public.phone_verify_status(); perform pg_temp.su();
  perform pg_temp.res('07 OFF: status says off, no two-step offer', j ->> 'on' = 'false' and j ->> 'two_step' = 'false', j::text);
  perform pg_temp.su();
  update public.member_profiles set phone_verified_at = null where user_id = pg_temp.uid('a_staff@a.test');
  delete from public.phone_verifications;
end $$;

-- ---- B. who may turn it on ----------------------------------------------------------------------------------------------
do $$ declare s text; n_before bigint; begin
  perform pg_temp.res('08 anon cannot call the HQ switch or the tick list', not has_function_privilege('anon', 'public.hq_set_phone_otp(boolean)', 'execute')
    and not has_function_privilege('anon', 'public.phone_verified_ids()', 'execute') and not has_function_privilege('anon', 'public.phone_verify_check(text)', 'execute'));
  perform pg_temp.login('a_admin@a.test', 'aal2');
  s := pg_temp.try('select public.hq_set_phone_otp(true)'); perform pg_temp.su();
  perform pg_temp.res('09 a studio admin cannot turn it on', s = '42501' and not pg_temp.on_(), s);
  perform pg_temp.login('r284sales@helm.events', 'aal2');
  s := pg_temp.try('select public.hq_set_phone_otp(true)'); perform pg_temp.su();
  perform pg_temp.res('10 HQ Sales cannot turn it on', s = '42501' and not pg_temp.on_(), s);
  perform pg_temp.login('admin@helm.events', 'aal1');
  s := pg_temp.try('select public.hq_set_phone_otp(true)'); perform pg_temp.su();
  perform pg_temp.res('11 an HQ Owner without two-step (aal1) cannot turn it on', s = '42501' and not pg_temp.on_(), s);
  select count(*) into n_before from public.audit_log where action = 'hq.phone_otp.set';
  perform pg_temp.login('admin@helm.events', 'aal2');
  s := pg_temp.try('select public.hq_set_phone_otp(true)'); perform pg_temp.su();
  perform pg_temp.res('12 an HQ Owner (aal2) turns it on, audited', s = '' and pg_temp.on_()
    and (select count(*) from public.audit_log where action = 'hq.phone_otp.set') = n_before + 1
    and (select phone_otp_changed_by from public.helm_hq_settings where id) = 'admin@helm.events', s);
  perform pg_temp.login('admin@helm.events', 'aal2');
  perform pg_temp.res('13 HQ Owner reads the switch', (public.hq_phone_otp() ->> 'on') = 'true');
end $$;

-- ---- C. switch ON: verification codes -----------------------------------------------------------------------------------
do $$ declare j jsonb; c text; c2 text; i int; begin
  c := pg_temp.issue('a_staff@a.test', '+919876500001');
  perform pg_temp.res('14 ON: a 6-digit code is made, only its hash stored', c ~ '^[0-9]{6}$'
    and (select code_hash <> c and code_hash like '$2%' from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')), c);
  perform pg_temp.res('15 ON: the code lasts 5 minutes', (select expires_at between now() + interval '4 minutes' and now() + interval '6 minutes'
    from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')));
  perform pg_temp.res('16 ON: a resend inside 60 s is refused', pg_temp.issue('a_staff@a.test', '+919876500001') = 'ERR:HL429');
  -- cross-account: b cannot use a's code and b's tries never touch a's row
  j := pg_temp.check_as('b_staff@b.test', c);
  perform pg_temp.res('17 another account cannot use my code or burn my tries', j ->> 'ok' = 'false'
    and (select attempts from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')) = 0, j::text);
  c2 := case when c = '000000' then '000001' else '000000' end;
  j := pg_temp.check_as('a_staff@a.test', c2);
  perform pg_temp.res('18 a wrong code is counted (4 left)', j ->> 'reason' = 'wrong' and (j ->> 'remaining')::int = 4
    and (select attempts from public.phone_verifications where user_id = pg_temp.uid('a_staff@a.test')) = 1, j::text);
  for i in 1..4 loop j := pg_temp.check_as('a_staff@a.test', c2); end loop;
  perform pg_temp.res('19 the fifth wrong try locks the code', j ->> 'reason' = 'locked', j::text);
  j := pg_temp.check_as('a_staff@a.test', c);
  perform pg_temp.res('20 the right code after the lock is refused', j ->> 'ok' = 'false' and j ->> 'reason' = 'locked', j::text);
  -- expiry
  perform pg_temp.age('a_staff@a.test', 61);
  c := pg_temp.issue('a_staff@a.test', '+919876500001');
  update public.phone_verifications set expires_at = now() - interval '1 second' where user_id = pg_temp.uid('a_staff@a.test') and verified_at is null;
  j := pg_temp.check_as('a_staff@a.test', c);
  perform pg_temp.res('21 an expired code is refused', j ->> 'ok' = 'false' and j ->> 'reason' = 'expired', j::text);
  -- the right code verifies + sets the profile tick
  perform pg_temp.age('a_staff@a.test', 61);
  c := pg_temp.issue('a_staff@a.test', '+919876500001');
  j := pg_temp.check_as('a_staff@a.test', c);
  perform pg_temp.res('22 the right code verifies the profile mobile', j ->> 'ok' = 'true' and j ->> 'applied' = 'true'
    and (select phone_verified_at from public.member_profiles where user_id = pg_temp.uid('a_staff@a.test')) is not null, j::text);
  perform pg_temp.login('a_admin@a.test'); j := public.phone_verified_ids(); perform pg_temp.su();
  perform pg_temp.res('23 my studio admin sees my Verified tick', j @> to_jsonb(array[pg_temp.uid('a_staff@a.test')::text]), j::text);
  perform pg_temp.login('b_admin@b.test'); j := public.phone_verified_ids(); perform pg_temp.su();
  perform pg_temp.res('24 another studio does not see it', not (j @> to_jsonb(array[pg_temp.uid('a_staff@a.test')::text])), j::text);
  perform pg_temp.login('a_staff@a.test'); j := public.phone_verify_status(); perform pg_temp.su();
  perform pg_temp.res('25 status: on, verified, two-step offered', j ->> 'on' = 'true' and j ->> 'verified_at' is not null and j ->> 'two_step' = 'true', j::text);
  perform pg_temp.su();
  -- per-account daily cap (10): age the codes past the hour, keep them inside the day
  update public.phone_verifications set created_at = now() - interval '2 hours' where user_id = pg_temp.uid('b_staff@b.test');
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at, created_at)
    select pg_temp.uid('b_staff@b.test'), '+9198765' || lpad(g::text, 5, '0'), 'x', now(), now() - interval '3 hours' from generate_series(10, 19) g;
  perform pg_temp.res('26 the 11th code of the day for one account is refused', pg_temp.issue('b_staff@b.test', '+919876500002') = 'ERR:HL429');
  perform pg_temp.res('27 the code makers are server only', not has_function_privilege('authenticated', 'public.phone_verify_request(uuid,text)', 'execute')
    and not has_function_privilege('authenticated', 'public.phone_mfa_send_gate(uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.phone_mfa_send_gate(uuid,text)', 'execute')
    and not has_table_privilege('authenticated', 'public.phone_mfa_sends', 'select'));
end $$;

-- ---- D. switch ON: the WhatsApp two-step send gate ------------------------------------------------------------------------
do $$ declare s text; i int; begin
  perform pg_temp.res('28 a number this account never verified is refused', pg_temp.gate('a_staff@a.test', '+919876500099') = 'ERR:42501');
  perform pg_temp.res('29 b cannot get codes to a''s verified number', pg_temp.gate('b_staff@b.test', '+919876500001') = 'ERR:42501');
  s := pg_temp.gate('a_staff@a.test', '+91 98765 00001');
  perform pg_temp.res('30 my verified number: allowed, logged as a hash only', s = 'ok'
    and (select count(*) from public.phone_mfa_sends where user_id = pg_temp.uid('a_staff@a.test')) = 1
    and (select phone_hash from public.phone_mfa_sends where user_id = pg_temp.uid('a_staff@a.test')) = public._r284_phone_hash('+919876500001')
    and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'phone_mfa_sends' and column_name in ('phone', 'code', 'otp')), s);
  perform pg_temp.res('31 a second code inside 30 s is refused', pg_temp.gate('a_staff@a.test', '+919876500001') = 'ERR:HL429');
  for i in 1..4 loop perform pg_temp.age('a_staff@a.test', 31); s := pg_temp.gate('a_staff@a.test', '+919876500001'); end loop;
  perform pg_temp.age('a_staff@a.test', 31);
  perform pg_temp.res('32 the 6th code in 15 minutes is refused', s = 'ok' and pg_temp.gate('a_staff@a.test', '+919876500001') = 'ERR:HL429', s);
  -- 10 per day per account
  perform pg_temp.age('a_staff@a.test', 1000);
  for i in 1..4 loop perform pg_temp.age('a_staff@a.test', 31); s := pg_temp.gate('a_staff@a.test', '+919876500001'); end loop;
  perform pg_temp.age('a_staff@a.test', 1000);
  s := pg_temp.gate('a_staff@a.test', '+919876500001');
  perform pg_temp.age('a_staff@a.test', 1000);
  perform pg_temp.res('33 the 11th code of the day for one account is refused', s = 'ok' and (select count(*) from public.phone_mfa_sends where user_id = pg_temp.uid('a_staff@a.test')) = 10
    and pg_temp.gate('a_staff@a.test', '+919876500001') = 'ERR:HL429', s);
  -- 10 per day per number (any account)
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at, verified_at)
    values (pg_temp.uid('b_staff@b.test'), '+919876500002', 'x', now(), now());
  insert into public.phone_mfa_sends (user_id, phone_hash, created_at)
    select gen_random_uuid(), public._r284_phone_hash('+919876500002'), now() - interval '2 hours' from generate_series(1, 10);
  perform pg_temp.res('34 the 11th code of the day to one number is refused', pg_temp.gate('b_staff@b.test', '+919876500002') = 'ERR:HL429');
  delete from public.phone_mfa_sends where user_id <> pg_temp.uid('a_staff@a.test') and user_id <> pg_temp.uid('b_staff@b.test');
  perform pg_temp.res('35 b gets a code to b''s own verified number', pg_temp.gate('b_staff@b.test', '+919876500002') = 'ok');
  -- HQ people keep the authenticator app only
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at, verified_at)
    values (pg_temp.uid('admin@helm.events'), '+919876500003', 'x', now(), now());
  perform pg_temp.res('36 an HQ person is refused even with a verified number', pg_temp.gate('admin@helm.events', '+919876500003') = 'ERR:42501');
  perform pg_temp.login('admin@helm.events', 'aal2');
  perform pg_temp.res('37 HQ status never offers the WhatsApp two-step', (public.phone_verify_status() ->> 'two_step') = 'false');
  perform pg_temp.su();
  -- a member deactivated by their studio gets no code
  insert into public.team_member_status (user_id, org_id, status)
    select p.id, p.org_id, 'deactivated' from public.profiles p where p.id = pg_temp.uid('b_staff@b.test')
    on conflict (user_id, org_id) do update set status = 'deactivated';
  perform pg_temp.age('b_staff@b.test', 31);
  perform pg_temp.res('38 a deactivated member is refused', pg_temp.gate('b_staff@b.test', '+919876500002') = 'ERR:42501');
  perform pg_temp.res('39 an unknown account is refused', pg_temp.val($q$select public.phone_mfa_send_gate('00000000-0000-0000-0000-000000000000'::uuid, '+919876500001')$q$) like 'ERR:%');
end $$;

-- ---- E. re-run safe + back OFF ------------------------------------------------------------------------------------------------
set client_min_messages = error;
\ir ../../supabase/migrations/0466_r284_phone_otp.sql
set client_min_messages = warning;
do $$ declare s text; j jsonb; begin
  perform pg_temp.su();
  perform pg_temp.res('40 applying 0466 again keeps the switch value and every row', pg_temp.on_()
    and (select count(*) from public.phone_mfa_sends where user_id = pg_temp.uid('a_staff@a.test')) = 10
    and (select phone_verified_at from public.member_profiles where user_id = pg_temp.uid('a_staff@a.test')) is not null);
  perform pg_temp.login('admin@helm.events', 'aal2');
  s := pg_temp.try('select public.hq_set_phone_otp(false)'); perform pg_temp.su();
  perform pg_temp.age('b_staff@b.test', 100000);
  perform pg_temp.su(); update public.team_member_status set status = 'active' where user_id = pg_temp.uid('b_staff@b.test');
  perform pg_temp.res('41 back OFF: the gate and the code maker refuse again', s = '' and not pg_temp.on_()
    and pg_temp.gate('b_staff@b.test', '+919876500002') = 'ERR:HL503' and pg_temp.issue('b_staff@b.test', '+919876500002') = 'ERR:HL503', s);
  perform pg_temp.login('a_admin@a.test'); j := public.phone_verified_ids(); perform pg_temp.su();
  perform pg_temp.res('42 back OFF: the ticks disappear (the stored verified time is kept)', j = '[]'::jsonb
    and (select phone_verified_at from public.member_profiles where user_id = pg_temp.uid('a_staff@a.test')) is not null, j::text);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result like 'FAIL%') = 0 and count(*) = 42 then 'R284-PHONE-OTP-0466: ALL PASS (42/42)'
            else 'R284-PHONE-OTP-0466: '||count(*) filter (where result like 'FAIL%')||' FAILED, '||count(*)||'/42 ran' end from _rs;
rollback;
