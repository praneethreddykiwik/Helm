-- APPLY-0498 - E2E-1226 AUTH-01 (HIGH): a password (and the sign-up notes) set BEFORE an e-mail was proven never survives the
-- confirm link. Stops the "sign up first with someone else's e-mail" takeover.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0497. STAGING first, then HELM-PROD-MUMBAI.
-- No table, column or stored row is changed (only confirm links opened AFTER this runs are affected). The last rows must all say true.
-- Deploy the site (login.html "Create your password", store-api.js) together with this file: the page asks for the password
-- right after the confirm link.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0498_e2e_preaccount_takeover.sql - CANONICAL forward-only. E2E-1226 AUTH-01 (HIGH): pre-account takeover.
-- REQUIRES 0205 (my_needs_password - the "Set your password" check the sign-in page already uses).
--
-- In plain words (the problem, proven on the local lab):
--   1. A stranger signs up FIRST with someone else's e-mail and a password P1. The account stays unconfirmed.
--   2. The real owner of that e-mail later signs up with their own password P2. Supabase Auth keeps P1 (it ignores P2 on
--      an address that is still waiting for its confirm link) and e-mails a new confirm link.
--   3. The owner opens the link: the e-mail is now confirmed - with the STRANGER's password P1 and the stranger's sign-up
--      notes (name, referral code, trial / paid choice, "I agree" ticks). The stranger can sign in to the owner's studio at
--      any time; the owner's P2 never works.
--   The same works on an address HQ pre-listed in platform_admins (it passes the reserved-domain guard on purpose).
--
-- The fix (one trigger on auth.users, nothing else changes):
--   At the moment an e-mail is PROVEN for a self sign-up - email_confirmed_at goes from empty to set on a login that
--   (a) signed up with e-mail + password (raw_app_meta_data.provider = 'email'), (b) was sent a confirm e-mail before
--   (confirmation_sent_at is set - a self sign-up waiting for proof), and (c) keeps the same e-mail (not an e-mail change) -
--   everything written BEFORE the proof is dropped:
--     * the password becomes '' (no password: nobody can sign in with it - not the stranger, not anybody). The sign-in page
--       sees this through my_needs_password() (0205) right after the confirm link and shows "Create your password";
--     * the sign-up notes are removed. A self sign-up keeps only Supabase's own keys (sub, email, email_verified,
--       phone_verified); a login that came from an invitation keeps the invitation's keys and loses only full_name, name and
--       every helm_* key. The person gives them again after the proof (same browser: the page puts them back; another
--       browser: the studio step asks for the Terms / age ticks again, exactly as for a Google sign-up).
--   Supabase Auth writes the notes it still holds in memory back a moment later in the same transaction (the
--   "email_verified" update): a second trigger (a498_unproven_meta_again) strips them again, only for that one login and
--   only inside that transaction (a set_config(..., true) mark that ends at commit). Later edits of the notes (the person's
--   own "Create your password" step, Settings) are never touched.
--   One audit row is written (auth.unproven_signup_reset). A failure to write it never blocks the confirm.
--   NOT touched (on purpose):
--     * Google / other sign-ins (provider is not 'email'), new Google users (their row is made already proven);
--     * logins made by Helm or HQ with a password (invite-signup createUser email_confirm, admin_create_user_temp, the
--       dashboard "create user"): no confirm e-mail was ever sent to them, so confirmation_sent_at is empty;
--     * an e-mail change (the e-mail itself changes in the same update) and logins that were already confirmed;
--     * every existing row: only a confirm that happens AFTER this file runs is affected. No row is changed now.
--
-- ROLLBACK (manual, only if ever needed): drop trigger if exists a498_unproven_signup_reset on auth.users;
--   drop trigger if exists a498_unproven_meta_again on auth.users;
-- ZERO DATA LOSS: additive + idempotent. 3 functions + 2 triggers. No table, column or existing row is changed. Safe to run twice.
-- ASCII only.

do $$
begin
  if to_regclass('auth.users') is null then raise exception 'STOP 0498: auth.users missing'; end if;
  if to_regprocedure('public.my_needs_password()') is null then
    raise exception 'STOP 0498: my_needs_password missing - run 0205 first'; end if;
end $$;

-- the sign-up notes a just-proven login keeps: a self sign-up only Supabase's own keys; an invited login loses full_name,
-- name and every helm_* key (the invitation's own keys stay)
create or replace function public._r498_strip_meta(p_meta jsonb, p_invited boolean)
returns jsonb language sql immutable set search_path = '' as $$
  -- e2e1226-0498
  select case when p_invited
    then (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(m) e
           where e.key not in ('full_name', 'name') and e.key not like 'helm\_%')
    else (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(m) e
           where e.key in ('sub', 'email', 'email_verified', 'phone_verified')) end
    from (select case when jsonb_typeof(p_meta) = 'object' then p_meta else '{}'::jsonb end as m) x
$$;

-- BEFORE UPDATE OF email_confirmed_at on auth.users: the e-mail was just proven -> drop what was set before the proof
create or replace function public._r498_tg_unproven_signup_reset()
returns trigger language plpgsql security definer set search_path = '' as $$
-- e2e1226-0498 AUTH-01
declare v_meta jsonb; v_keep jsonb;
begin
  if old.email_confirmed_at is not null or new.email_confirmed_at is null then return new; end if;   -- not "just proven"
  if new.email is distinct from old.email then return new; end if;                                   -- an e-mail change
  if coalesce(old.raw_app_meta_data ->> 'provider', 'email') <> 'email' then return new; end if;     -- Google / other sign-in
  if old.confirmation_sent_at is null then return new; end if;                                       -- made by Helm / HQ, never waited for proof
  -- 1) no password: whatever was typed before the proof (maybe by a stranger) can never sign in
  new.encrypted_password := '';
  -- 2) the sign-up notes written before the proof
  v_meta := case when jsonb_typeof(old.raw_user_meta_data) = 'object' then old.raw_user_meta_data else '{}'::jsonb end;
  v_keep := public._r498_strip_meta(v_meta, old.invited_at is not null);
  new.raw_user_meta_data := v_keep;
  -- Supabase Auth writes the notes it still holds in memory back a moment later, in the SAME transaction (seen on the lab:
  -- the "email_verified" update right after the confirm). This mark (this transaction only) lets the second trigger
  -- strip them again; it is gone at commit / rollback.
  perform set_config('helm.r498_reset', new.id::text || case when old.invited_at is not null then ':i' else ':s' end, true);
  begin
    if to_regclass('public.audit_log') is not null then
      insert into public.audit_log (actor, actor_email, action, entity, entity_id, changed, org_id, at)
        values (new.id, null, 'auth.unproven_signup_reset', 'auth.users', new.id::text,
                jsonb_build_object('reason', 'email_confirmed', 'had_password', coalesce(old.encrypted_password, '') <> '',
                                   'removed_keys', (select coalesce(jsonb_agg(x order by x), '[]'::jsonb)
                                                      from jsonb_object_keys(v_meta) x where not (v_keep ? x))),
                null, now());
    end if;
  exception when others then null;   -- the audit row never blocks a confirm link
  end;
  return new;
end $$;

-- BEFORE UPDATE OF raw_user_meta_data: in the transaction that just proved this login's e-mail, the old notes never come back
create or replace function public._r498_tg_unproven_meta_again()
returns trigger language plpgsql security definer set search_path = '' as $$
-- e2e1226-0498 AUTH-01
declare v_mark text := coalesce(current_setting('helm.r498_reset', true), '');
begin
  if v_mark = '' or split_part(v_mark, ':', 1) <> new.id::text then return new; end if;
  new.raw_user_meta_data := public._r498_strip_meta(new.raw_user_meta_data, split_part(v_mark, ':', 2) = 'i');
  return new;
end $$;
revoke all on function public._r498_strip_meta(jsonb, boolean) from public;
revoke all on function public._r498_tg_unproven_signup_reset() from public;
revoke all on function public._r498_tg_unproven_meta_again() from public;
do $$ declare r text; begin
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public._r498_strip_meta(jsonb, boolean) from %I', r);
      execute format('revoke all on function public._r498_tg_unproven_signup_reset() from %I', r);
      execute format('revoke all on function public._r498_tg_unproven_meta_again() from %I', r);
    end if;
  end loop;
end $$;

-- attach. On a project that refuses triggers on auth.users the file still finishes; check row 01 of APPLY-0498 then shows false.
do $$
begin
  drop trigger if exists a498_unproven_signup_reset on auth.users;
  create trigger a498_unproven_signup_reset before update of email_confirmed_at on auth.users
    for each row execute function public._r498_tg_unproven_signup_reset();
  drop trigger if exists a498_unproven_meta_again on auth.users;
  create trigger a498_unproven_meta_again before update of raw_user_meta_data on auth.users
    for each row execute function public._r498_tg_unproven_meta_again();
exception when insufficient_privilege then
  raise notice '0498: could not add the trigger on auth.users (%). AUTH-01 stays open - ask the owner.', sqlerrm;
end $$;

do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (498, '0498_e2e_preaccount_takeover') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 the confirm trigger is on auth.users (BEFORE UPDATE OF email_confirmed_at)' as check,
  exists (select 1 from pg_trigger where tgname = 'a498_unproven_signup_reset' and tgrelid = 'auth.users'::regclass and not tgisinternal
          and position('BEFORE UPDATE OF email_confirmed_at' in pg_get_triggerdef(oid)) > 0) as ok
union all select '02 the same-transaction notes trigger is on auth.users (BEFORE UPDATE OF raw_user_meta_data)',
  exists (select 1 from pg_trigger where tgname = 'a498_unproven_meta_again' and tgrelid = 'auth.users'::regclass and not tgisinternal
          and position('BEFORE UPDATE OF raw_user_meta_data' in pg_get_triggerdef(oid)) > 0)
union all select '03 the three functions exist and no app role may call them',
  to_regprocedure('public._r498_tg_unproven_signup_reset()') is not null and to_regprocedure('public._r498_tg_unproven_meta_again()') is not null
  and to_regprocedure('public._r498_strip_meta(jsonb,boolean)') is not null
  and not has_function_privilege('anon', 'public._r498_strip_meta(jsonb,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public._r498_strip_meta(jsonb,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public._r498_tg_unproven_signup_reset()', 'execute')
  and not has_function_privilege('anon', 'public._r498_tg_unproven_meta_again()', 'execute')
union all select '04 a self sign-up keeps only Supabase''s own keys (sub, email, email_verified, phone_verified)',
  public._r498_strip_meta('{"sub":"x","email":"a@b.test","email_verified":true,"phone_verified":false,"full_name":"X","helm_signup_ref":{"code":"EVIL1"},"helm_terms_agreed_at":"2026-12-27"}'::jsonb, false)
    = '{"sub":"x","email":"a@b.test","email_verified":true,"phone_verified":false}'::jsonb
union all select '05 an invited login keeps the invitation keys, loses full_name / name / helm_*',
  public._r498_strip_meta('{"studio":"S","role":"planner","invited_by":"A","full_name":"X","name":"Y","helm_signup_intent":"trial"}'::jsonb, true)
    = '{"studio":"S","role":"planner","invited_by":"A"}'::jsonb
union all select '06 the triggers run as their owner (security definer) and the "Set your password" check (0205) is there',
  (select prosecdef from pg_proc where oid = 'public._r498_tg_unproven_signup_reset()'::regprocedure)
  and (select prosecdef from pg_proc where oid = 'public._r498_tg_unproven_meta_again()'::regprocedure)
  and to_regprocedure('public.my_needs_password()') is not null;
