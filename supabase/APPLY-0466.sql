-- APPLY-0466 (R284: phone verification by WhatsApp code + optional two-step by WhatsApp code - BUILT BUT SWITCHED OFF). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste after 0459 (it needs 0047, 0055, 0277, 0283 only).
-- Same content as supabase/migrations/0466_r284_phone_otp.sql. The last result lists one row per check. Nothing changes for anyone until an HQ Owner turns the switch on.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0466_r284_phone_otp.sql - R284 (owner decision 10 Dec 2026): phone verification by WhatsApp code + an optional
-- two-step sign-in by WhatsApp code. BUILT BUT SWITCHED OFF: one HQ switch, default OFF.
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0047 (helm_hq_settings), 0055 (phone_verifications, phone_verify_request / _check / _status, _mp_mobile),
--          0277 (_hq_gate, _hq_wgate, _hq27_me, _hq27_event), 0283 (team_member_status).
--
-- What existed before: 0055 already lets a member verify the mobile on their profile with a 6-digit WhatsApp code
-- (send-phone-code edge function + phone_verify_request / phone_verify_check / phone_verify_status). It was dormant only
-- because the browser flag config.liveChannels.whatsappHelm is false - the DATABASE itself never refused.
--
-- In plain words:
--   1  The switch: helm_hq_settings.phone_otp_on (default OFF) + who / when it last changed. Only an HQ Owner changes it
--      (hq_set_phone_otp: aal2 + a fresh two-step code, audited) - or the service role in the SQL editor.
--   2  While the switch is OFF nothing works, server side:
--        phone_verify_request refuses (HL503) - no code is made,
--        phone_verify_check answers {ok:false, reason:off} and touches no row,
--        phone_mfa_send_gate refuses (HL503) - no WhatsApp two-step code is sent,
--        phone_verified_ids answers [] - no "Verified" tick is shown on staff records.
--      phone_verify_status also says on = false, so the pages stay exactly as they are today.
--   3  Shorter codes: a new code now lasts 5 minutes (was 10). Still 5 wrong tries, 60 s between sends, 5 per account per
--      hour, 10 per number per day, and now also 10 per account per day. Only a bcrypt hash is stored (as before).
--   4  Two-step by WhatsApp: this uses Supabase Auth's own phone two-step factor (so the session really becomes aal2 and
--      every existing rule - mfa_ok, current_org_id, the 0158 wrong-code lock - works unchanged). Supabase Auth hands the
--      code to the new wa-auth-hook edge function (Send SMS hook), which asks phone_mfa_send_gate first. The gate allows a
--      send only when: the switch is on; the account exists, is not deactivated in its studio and is NOT a Helm HQ person
--      (HQ keeps the authenticator app only); the number is one this account has verified with a 0055 code; and the
--      limits are not used up (30 s between sends, 5 per 15 minutes, 10 per day per account, 10 per day per number).
--      Every send is recorded in phone_mfa_sends (account, a SHA-256 of the number, time) - never the code.
--   5  phone_verified_ids(): admins / Users-view see which members of THEIR studio have a verified mobile (the tick).
-- ZERO DATA LOSS: 3 new columns with defaults, 1 new table, new functions; phone_verify_request / phone_verify_check /
-- phone_verify_status are re-issued with the 0055 behaviour plus the switch. No row, column, table or policy is removed.
-- Turning the switch OFF later: people whose ONLY two-step is the WhatsApp one cannot finish two-step until it is back
-- on (fail-closed by design) - HQ can reset their two-step (hq_mfa_reset, 0253).

do $$ begin
  if to_regclass('public.helm_hq_settings') is null then raise exception 'STOP 0466: 0047 (helm_hq_settings) is not applied'; end if;
  if to_regclass('public.phone_verifications') is null or to_regprocedure('public._mp_mobile(text,text)') is null then
    raise exception 'STOP 0466: 0055 (phone verification) is not applied'; end if;
  if to_regprocedure('public._hq_wgate(text,text,text,jsonb)') is null or to_regprocedure('public._hq27_me()') is null
     or to_regprocedure('public._hq27_event(text,text,jsonb)') is null then
    raise exception 'STOP 0466: 0277 (HQ staff roles) is not applied'; end if;
end $$;

-- ---- 1) the switch (OFF) ----------------------------------------------------------------------------------------------------
alter table public.helm_hq_settings add column if not exists phone_otp_on boolean not null default false;
alter table public.helm_hq_settings add column if not exists phone_otp_changed_at timestamptz;
alter table public.helm_hq_settings add column if not exists phone_otp_changed_by text;

create or replace function public._r284_on()
returns boolean language sql stable security definer set search_path = '' as $$
  -- r284-phone-otp-0466
  select coalesce((select s.phone_otp_on from public.helm_hq_settings s where s.id), false)
$$;

-- ---- 2) WhatsApp two-step sends (no code, a hash of the number) ------------------------------------------------------------
create table if not exists public.phone_mfa_sends (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null,
  phone_hash text not null check (phone_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now()
);
create index if not exists phone_mfa_sends_user_idx  on public.phone_mfa_sends (user_id, created_at desc);
create index if not exists phone_mfa_sends_phone_idx on public.phone_mfa_sends (phone_hash, created_at desc);
alter table public.phone_mfa_sends enable row level security;
revoke all on table public.phone_mfa_sends from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then revoke all on table public.phone_mfa_sends from anon; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then revoke all on table public.phone_mfa_sends from authenticated; end if;
end $$;

create or replace function public._r284_phone_hash(p_phone text)
returns text language sql immutable set search_path = '' as $$
  -- r284-phone-otp-0466
  select encode(pg_catalog.sha256(convert_to('helm-r284:' || coalesce(p_phone, ''), 'UTF8')), 'hex')
$$;

-- a Helm HQ person (any status) or a helm.events address: never offered the WhatsApp two-step
create or replace function public._r284_is_hq(p_user uuid)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_email text;
begin
  -- r284-phone-otp-0466
  select lower(btrim(u.email)) into v_email from auth.users u where u.id = p_user;
  if v_email is null then return false; end if;
  if split_part(rtrim(v_email, '.'), '@', 2) = 'helm.events' then return true; end if;
  return exists (select 1 from public.platform_admins pa where pa.email = v_email);
end $$;

-- ---- 3) issue a verification code (service role only): the 0055 rules + switch + 5 minutes + 10 per account per day ----
create or replace function public.phone_verify_request(p_user uuid, p_phone text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_phone text; v_code text; v_last timestamptz; v_n int; r bigint;
begin
  -- r284-phone-otp-0466 (0055 body + the HQ switch, 5-minute codes, a daily cap per account)
  if not public._r284_on() then raise exception 'phone verification is not available' using errcode = 'HL503'; end if;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'unknown user' using errcode = 'HL404'; end if;
  v_phone := public._mp_mobile(p_phone, 'Mobile number');
  if v_phone is null then raise exception 'Mobile number is required.' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtext('phone_verify:' || p_user::text));
  select max(created_at) into v_last from public.phone_verifications where user_id = p_user;
  if v_last is not null and v_last > now() - interval '60 seconds' then
    raise exception 'wait % seconds', ceil(extract(epoch from (v_last + interval '60 seconds' - now())))::int
      using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_verifications where user_id = p_user and created_at > now() - interval '1 hour';
  if v_n >= 5 then raise exception 'too many codes this hour' using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_verifications where user_id = p_user and created_at > now() - interval '1 day';
  if v_n >= 10 then raise exception 'too many codes today' using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_verifications where phone = v_phone and created_at > now() - interval '1 day';
  if v_n >= 10 then raise exception 'too many codes for this number today' using errcode = 'HL429'; end if;
  -- older open codes for this user stop working
  update public.phone_verifications set expires_at = least(expires_at, now())
   where user_id = p_user and verified_at is null and expires_at > now();
  loop
    r := ('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint;
    exit when r < 4294000000;   -- rejection sampling: no modulo bias
  end loop;
  v_code := lpad((r % 1000000)::text, 6, '0');
  insert into public.phone_verifications (user_id, phone, code_hash, expires_at)
    values (p_user, v_phone, extensions.crypt(v_code, extensions.gen_salt('bf', 8)), now() + interval '5 minutes');
  return jsonb_build_object('code', v_code, 'phone', v_phone, 'expires_in', 300, 'resend_after', 60);
end $$;

-- ---- 4) check a code (signed-in member): the 0055 rules + the switch (OFF -> nothing is read or counted) ------------------
create or replace function public.phone_verify_check(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v public.phone_verifications%rowtype; v_applied boolean := false;
begin
  -- r284-phone-otp-0466 (0055 body + the HQ switch)
  if v_uid is null then raise exception 'sign in first' using errcode = '42501'; end if;
  if not public._r284_on() then return jsonb_build_object('ok', false, 'reason', 'off', 'remaining', 0); end if;
  select * into v from public.phone_verifications where user_id = v_uid and verified_at is null
   order by created_at desc limit 1 for update;
  if not found or v.expires_at <= now() then
    return jsonb_build_object('ok', false, 'reason', 'expired', 'remaining', 0); end if;
  if v.attempts >= 5 then
    return jsonb_build_object('ok', false, 'reason', 'locked', 'remaining', 0); end if;
  if coalesce(p_code, '') !~ '^[0-9]{6}$' or extensions.crypt(p_code, v.code_hash) <> v.code_hash then
    update public.phone_verifications set attempts = attempts + 1 where id = v.id;
    return jsonb_build_object('ok', false, 'reason', case when v.attempts + 1 >= 5 then 'locked' else 'wrong' end,
      'remaining', greatest(0, 4 - v.attempts));
  end if;
  update public.phone_verifications set verified_at = now(), expires_at = least(expires_at, now()) where id = v.id;
  update public.member_profiles set phone_verified_at = now() where user_id = v_uid and phone = v.phone;
  v_applied := found;
  return jsonb_build_object('ok', true, 'phone', v.phone, 'applied', v_applied);
end $$;

-- ---- 5) status (signed-in member): + on (the switch) and two_step (may this account use the WhatsApp two-step) ----------
create or replace function public.phone_verify_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_phone text; v_at timestamptz; v_last timestamptz; v_on boolean := public._r284_on();
begin
  -- r284-phone-otp-0466 (0055 body + on / two_step)
  if v_uid is null then raise exception 'sign in first' using errcode = '42501'; end if;
  select phone, phone_verified_at into v_phone, v_at from public.member_profiles where user_id = v_uid;
  select max(created_at) into v_last from public.phone_verifications where user_id = v_uid;
  return jsonb_build_object('phone', v_phone, 'verified_at', v_at, 'on', v_on,
    'two_step', v_on and v_at is not null and not public._r284_is_hq(v_uid),
    'resend_after', greatest(0, coalesce(ceil(extract(epoch from (v_last + interval '60 seconds' - now())))::int, 0)));
end $$;

-- ---- 6) the WhatsApp two-step send gate (service role only: the wa-auth-hook edge function) ---------------------------------
create or replace function public.phone_mfa_send_gate(p_user uuid, p_phone text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_phone text; v_hash text; v_last timestamptz; v_n int; v_org uuid;
begin
  -- r284-phone-otp-0466
  if not public._r284_on() then raise exception 'WhatsApp two-step is not available' using errcode = 'HL503'; end if;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  begin v_phone := public._mp_mobile(p_phone, 'Mobile number');
  exception when others then raise exception 'not allowed' using errcode = '42501'; end;
  if v_phone is null then raise exception 'not allowed' using errcode = '42501'; end if;
  -- Helm HQ keeps the authenticator app only
  if public._r284_is_hq(p_user) then raise exception 'not allowed' using errcode = '42501'; end if;
  -- a member deactivated by their studio gets no code
  select p.org_id into v_org from public.profiles p where p.id = p_user;
  if v_org is not null and to_regclass('public.team_member_status') is not null and exists (
       select 1 from public.team_member_status s where s.user_id = p_user and s.org_id = v_org and s.status = 'deactivated') then
    raise exception 'not allowed' using errcode = '42501'; end if;
  -- only a number THIS account proved it owns with a verification code
  if not exists (select 1 from public.phone_verifications v where v.user_id = p_user and v.phone = v_phone and v.verified_at is not null) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  v_hash := public._r284_phone_hash(v_phone);
  perform pg_advisory_xact_lock(hashtext('phone_mfa:' || p_user::text));
  select max(created_at) into v_last from public.phone_mfa_sends where user_id = p_user;
  if v_last is not null and v_last > now() - interval '30 seconds' then
    raise exception 'wait % seconds', ceil(extract(epoch from (v_last + interval '30 seconds' - now())))::int using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_mfa_sends where user_id = p_user and created_at > now() - interval '15 minutes';
  if v_n >= 5 then raise exception 'too many codes' using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_mfa_sends where user_id = p_user and created_at > now() - interval '1 day';
  if v_n >= 10 then raise exception 'too many codes today' using errcode = 'HL429'; end if;
  select count(*) into v_n from public.phone_mfa_sends where phone_hash = v_hash and created_at > now() - interval '1 day';
  if v_n >= 10 then raise exception 'too many codes for this number today' using errcode = 'HL429'; end if;
  insert into public.phone_mfa_sends (user_id, phone_hash) values (p_user, v_hash);
  return jsonb_build_object('ok', true, 'phone', v_phone);
end $$;

-- ---- 7) the "Verified" tick on staff records (admins / Users view, own studio only) ----------------------------------------
create or replace function public.phone_verified_ids()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_org uuid := public.current_org_id();
begin
  -- r284-phone-otp-0466
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public._r284_on() then return '[]'::jsonb; end if;
  if not (public.is_admin() or public.has_area('users', 'view')) then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(m.user_id order by m.user_id) from public.member_profiles m
                     join public.profiles p on p.id = m.user_id
                    where p.org_id = v_org and m.phone is not null and m.phone_verified_at is not null), '[]'::jsonb);
end $$;

-- ---- 8) HQ: read + change the switch (Owner only, fresh code, audited) ------------------------------------------------------
create or replace function public.hq_phone_otp()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare s public.helm_hq_settings;
begin
  -- r284-phone-otp-0466
  perform public._hq_gate('hq_phone_otp');   -- unknown read -> Owner only (0277)
  select * into s from public.helm_hq_settings x where x.id;
  return jsonb_build_object('on', coalesce(s.phone_otp_on, false), 'changed_at', s.phone_otp_changed_at, 'changed_by', s.phone_otp_changed_by,
    'verified_members', (select count(distinct v.user_id) from public.phone_verifications v where v.verified_at is not null),
    'sends_today', (select count(*) from public.phone_mfa_sends x where x.created_at > now() - interval '1 day'));
end $$;

create or replace function public.hq_set_phone_otp(p_on boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare me public.platform_admins; v_before boolean := public._r284_on();
begin
  -- r284-phone-otp-0466
  if p_on is null then raise exception 'Choose on or off.' using errcode = '22023'; end if;
  perform public._hq_wgate('hq.phone_otp.set', 'helm_hq_settings', 'phone_otp_on', jsonb_build_object('before', v_before, 'after', p_on));
  select * into me from public._hq27_me();
  if me.email is null or me.role <> 'owner' then
    raise exception 'not authorized: HQ_ROLE only an HQ Owner can change WhatsApp codes' using errcode = '42501'; end if;
  update public.helm_hq_settings set phone_otp_on = p_on, phone_otp_changed_at = now(), phone_otp_changed_by = me.email
   where id and phone_otp_on is distinct from p_on;
  if v_before is distinct from p_on then
    perform public._hq27_event('settings', me.email, jsonb_build_object('phone_otp_on', jsonb_build_object('before', v_before, 'after', p_on)));
  end if;
  return jsonb_build_object('on', public._r284_on());
end $$;

-- ---- 9) grants ----------------------------------------------------------------------------------------------------------------
do $$
declare f text;
begin
  -- internal helpers: no API access
  foreach f in array array['public._r284_on()', 'public._r284_phone_hash(text)', 'public._r284_is_hq(uuid)'] loop
    execute 'revoke all on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function ' || f || ' from anon'; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'revoke all on function ' || f || ' from authenticated'; end if;
  end loop;
  -- service role only (edge functions)
  foreach f in array array['public.phone_verify_request(uuid,text)', 'public.phone_mfa_send_gate(uuid,text)'] loop
    execute 'revoke all on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function ' || f || ' from anon'; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'revoke all on function ' || f || ' from authenticated'; end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute 'grant execute on function ' || f || ' to service_role'; end if;
  end loop;
  -- signed-in (checks inside)
  foreach f in array array['public.phone_verify_check(text)', 'public.phone_verify_status()', 'public.phone_verified_ids()',
                           'public.hq_phone_otp()', 'public.hq_set_phone_otp(boolean)'] loop
    execute 'revoke all on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function ' || f || ' from anon'; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'grant execute on function ' || f || ' to authenticated'; end if;
  end loop;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (466, '0466_r284_phone_otp') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the switch exists and is OFF by default', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'helm_hq_settings'
      and column_name = 'phone_otp_on' and column_default = 'false')),
  ('02 the two-step send log is private (RLS on, no app grants)', (select c2.relrowsecurity from pg_class c2 where c2.oid = 'public.phone_mfa_sends'::regclass)
      and not has_table_privilege('authenticated', 'public.phone_mfa_sends', 'select') and not has_table_privilege('anon', 'public.phone_mfa_sends', 'select')),
  ('03 code makers are server only', not has_function_privilege('authenticated', 'public.phone_verify_request(uuid,text)', 'execute')
      and not has_function_privilege('anon', 'public.phone_verify_request(uuid,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.phone_mfa_send_gate(uuid,text)', 'execute')
      and not has_function_privilege('anon', 'public.phone_mfa_send_gate(uuid,text)', 'execute')),
  ('04 every path checks the switch', position('_r284_on()' in pg_get_functiondef('public.phone_verify_request(uuid,text)'::regprocedure)) > 0
      and position('_r284_on()' in pg_get_functiondef('public.phone_verify_check(text)'::regprocedure)) > 0
      and position('_r284_on()' in pg_get_functiondef('public.phone_mfa_send_gate(uuid,text)'::regprocedure)) > 0
      and position('_r284_on()' in pg_get_functiondef('public.phone_verified_ids()'::regprocedure)) > 0),
  ('05 codes last 5 minutes', position('5 minutes' in pg_get_functiondef('public.phone_verify_request(uuid,text)'::regprocedure)) > 0),
  ('06 signed-in calls: signed-in yes, anon no', has_function_privilege('authenticated', 'public.phone_verify_status()', 'execute')
      and has_function_privilege('authenticated', 'public.phone_verified_ids()', 'execute') and has_function_privilege('authenticated', 'public.hq_set_phone_otp(boolean)', 'execute')
      and not has_function_privilege('anon', 'public.phone_verified_ids()', 'execute') and not has_function_privilege('anon', 'public.hq_set_phone_otp(boolean)', 'execute')),
  ('07 helpers internal', not has_function_privilege('authenticated', 'public._r284_on()', 'execute') and not has_function_privilege('authenticated', 'public._r284_is_hq(uuid)', 'execute')),
  ('08 HQ switch is Owner only with a fresh code', position('_hq_wgate' in pg_get_functiondef('public.hq_set_phone_otp(boolean)'::regprocedure)) > 0
      and public._hq27_write_perm('hq.phone_otp.set') = 'owner.only')
) c("check", ok);
commit;
