-- APPLY-0500 - E2E-1226 privacy inside a studio: PP-01 (the activity log no longer shows a non-admin the day rate or pay of a
-- team member who signs in - the values the Staff screen already hides; old log rows included; team-member rows and the
-- member-profile rows an admin's Team edit writes), TEN-01 (the item rate card is read only by an admin and roles that work with
-- prices; crew, worker and other roles get the shipped default card, no error) and DB-04 (the profile form can no longer change
-- the name / mobile / WhatsApp before the 2FA code, on a temporary password or for a deactivated member).
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0499. STAGING first, then HELM-PROD-MUMBAI.
-- No table, column or stored row is changed (old activity-log rows are only shown to fewer people). The last rows must all say true.
-- No site deploy is needed: the pages already read the log and the rate card the same way; they simply get fewer rows / the
-- default card, and the profile form already shows its "Couldn't save your profile" alert when the database refuses.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0500_e2e_privacy.sql - E2E-1226 (27 Dec 2026): privacy gaps inside one studio found by the end-to-end test round.
-- Forward-only, additive, safe to run twice. ASCII only. No table, column or constraint is added or dropped and no stored row
-- is changed (old activity-log rows are NOT rewritten - they are only shown to fewer people). REQUIRES 0041 + 0043 + 0086 +
-- 0156 + 0164 + 0282 + 0283 + 0299 + 0484.
--
-- In plain words:
--   1. PP-01 (medium) - the activity log (audit_log) keeps a copy of every change to a team member (crew_members), including the
--      day rate and the pay details in the extra fields (monthly salary and every other key the pay rule _r58_pay_key() knows).
--      The Staff screen hides those from everyone but an admin for a member who signs in to Helm (staff_pay_fields, 0299), but a
--      manager (or any role with "Control Center - Can see") could still read them in the activity log with one API call. Now
--      the activity log shows a team-member row to a non-admin only when it holds no value the Staff screen would hide from
--      that person:
--        - a row with no day rate and no extra fields: shown as before (name, phone, role, active, ...);
--        - a row with extra fields but no pay: shown only to people who may see the Staff extra fields (Staff - Can see), like
--          staff_pay_fields;
--        - a row with a day rate or a pay field: shown only when the member does NOT sign in to Helm (no login, the Staff screen
--          shows their pay to Staff viewers too) - otherwise hidden.
--      An admin still sees every row, pay included. This is a read rule (an extra RESTRICTIVE row policy "r500_audit_staff_pay"),
--      so the rows already in the log are protected too and nothing stored changes.
--      The same pay also reaches the log through the member's own profile: Control Center -> Team -> edit profile
--      (admin_update_member_profile -> _mp_apply) writes a "member_profiles" row with {"day_rate": {"new": ...}}. A member
--      profile always belongs to someone who signs in, so a non-admin now never sees a member_profiles row that holds a day
--      rate or any other pay key (_r58_pay_key) with a value (policy part 2, helper _r500_audit_member_pay_visible); its rows
--      without pay (name, phone - masked, job title, city, employment type, ...) show as before. Other areas of the log are
--      untouched: vendor payouts and referral payouts are studio / Helm money, not a team member's pay.
--   2. TEN-01 (medium) - the studio's item rate card (item_rate_cards: the sell prices of DJ, LED walls, stages, ...) could be
--      read by every studio role except client - crew, worker and sales too - through the table, get_item_rate_cards and the
--      page start (page_bootstrap). Now only people who work with prices read it: an admin, or a role that can see Quotes &
--      workspace, Budget & finance, Templates, Floor layouts, Design or Item pricing (_r500_sees_prices). Everyone else gets no
--      rows from the table (extra RESTRICTIVE policy "r500_rate_cards_price_roles") and from the function the shipped default
--      card (the same numbers every signed-in person can already read, _a86_default_rates) with canEdit false, custom [] and
--      hidden true - no error, so every crew / worker page keeps loading exactly as before. A client login is still refused.
--   3. DB-04 (low, follow-up) - 0499 closed set_my_display_name before the 2FA code, but the profile form's own functions
--      update_my_profile / complete_my_profile (0041) could still change the name, mobile and WhatsApp number at aal1 with 2FA
--      on, on an admin-given temporary password, and for a deactivated member. They now ask the same gates as
--      set_my_display_name (mfa_ok, _r282_temp_pw_pending, _r283_deactivated) and are refused with 42501 otherwise. A person
--      without 2FA, or after the 2FA code (aal2), saves exactly as before. (0155 had recorded "profile edits stay aal1" as an
--      accepted risk; the E2E round reversed that for the fields teammates see.) The other self-service functions that write
--      were checked: set_my_avatar and the my_* writers go through current_org_id(), which already applies these gates;
--      set_my_email_pref (the person's own e-mail opt-outs, also reachable from an unsubscribe link) and phone_verify_check
--      (only confirms a code sent to the mobile already saved) change nothing teammates see and are left as they are.

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.audit_log') is null or to_regclass('public.crew_members') is null or to_regclass('public.item_rate_cards') is null then
    raise exception 'STOP 0500: public.audit_log / public.crew_members / public.item_rate_cards is missing'; end if;
  if to_regprocedure('public._r58_pay_key(uuid,text)') is null then
    raise exception 'STOP 0500: public._r58_pay_key(uuid,text) is missing - run 0299 first'; end if;
  if to_regprocedure('public.get_item_rate_cards()') is null or to_regprocedure('public._a86_default_rates()') is null then
    raise exception 'STOP 0500: public.get_item_rate_cards() / _a86_default_rates() is missing - run 0086 + 0484 first'; end if;
  if to_regprocedure('public._mp_apply(uuid,jsonb,text,boolean)') is null or to_regprocedure('public._mp_pw_pending()') is null then
    raise exception 'STOP 0500: public._mp_apply / _mp_pw_pending is missing - run 0041 first'; end if;
  if to_regprocedure('public.mfa_ok()') is null or to_regprocedure('public._r282_temp_pw_pending()') is null
     or to_regprocedure('public._r283_deactivated(uuid)') is null then
    raise exception 'STOP 0500: mfa_ok / _r282_temp_pw_pending / _r283_deactivated is missing - run 0043 + 0282 + 0283 first'; end if;
  if to_regprocedure('public.has_area(text,text)') is null or to_regprocedure('public.is_admin()') is null
     or to_regprocedure('public.current_org_id()') is null or to_regprocedure('public.user_role()') is null then
    raise exception 'STOP 0500: has_area / is_admin / current_org_id / user_role is missing'; end if;
end $$;

-- ---- 1) PP-01: who may see a team member's activity-log row -----------------------------------------------------------------------
-- true when the row may be shown to the caller (a non-admin; the policy lets an admin through before asking). Only booleans out.
create or replace function public._r500_audit_crew_visible(p_org uuid, p_entity_id text, p_changed jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
-- e2e-0500: PP-01 - the same rule as staff_pay_fields (0299), for the copies of crew_members rows in audit_log
declare
  k text; v jsonb; e jsonb; kk text; vv jsonb;
  v_attr boolean := false;   -- the row holds extra-field values (staff_pay_fields needs Staff - Can see for those)
  v_pay boolean := false;    -- the row holds a day rate or a pay field (staff_pay_fields hides those for a member with a login)
begin
  if p_changed is null or jsonb_typeof(p_changed) is distinct from 'object' then return true; end if;
  if p_org is null or p_org is distinct from public.current_org_id() then return false; end if;
  for k, v in select x.key, x.value from jsonb_each(p_changed) x loop
    if k in ('_via', '_via_quote') then continue; end if;
    if k = 'attributes' then
      -- a new / deleted row holds the object, a change holds [before, after]
      for e in select y.value from jsonb_array_elements(case when jsonb_typeof(v) = 'array' then v else jsonb_build_array(v) end) y loop
        if jsonb_typeof(e) = 'object' and e <> '{}'::jsonb then
          v_attr := true;
          for kk, vv in select z.key, z.value from jsonb_each(e) z loop
            if vv is distinct from 'null'::jsonb and public._r58_pay_key(p_org, kk) then v_pay := true; end if;
          end loop;
        end if;
      end loop;
    elsif public._r58_pay_key(p_org, k) and v is distinct from 'null'::jsonb
          and not (jsonb_typeof(v) = 'array' and not exists (select 1 from jsonb_array_elements(v) y where y.value <> 'null'::jsonb)) then
      v_pay := true;
    end if;
  end loop;
  if not v_attr and not v_pay then return true; end if;
  if not coalesce(public.has_area('staff', 'view'), false) then return false; end if;
  if not v_pay then return true; end if;
  -- pay: shown only for a member without a Helm login (staff_pay_fields shows that pay to Staff viewers); a removed member: hidden
  return coalesce(p_entity_id, '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and exists (select 1 from public.crew_members c where c.id = p_entity_id::uuid and c.org_id = p_org and c.profile_id is null);
end $$;

-- true when a member_profiles row may be shown to a non-admin: it holds no pay value. A member profile always belongs to a
-- person who signs in, and staff_pay_fields hides such a person's pay from everyone but an admin. Only booleans out.
create or replace function public._r500_audit_member_pay_visible(p_org uuid, p_changed jsonb)
returns boolean language plpgsql stable security definer set search_path = '' as $$
-- e2e-0500: PP-01 - _mp_apply logs {"day_rate": {"new": 4321}} (admin_update_member_profile); hide it like staff_pay_fields
declare k text; v jsonb;
begin
  if p_changed is null or jsonb_typeof(p_changed) is distinct from 'object' then return true; end if;
  for k, v in select x.key, x.value from jsonb_each(p_changed) x loop
    if k in ('by', '_via', '_via_quote') or not public._r58_pay_key(p_org, k) then continue; end if;
    -- a value counts unless it is json null, or an array / object of nothing but nulls ({"new": null}, [null, null])
    if v is distinct from 'null'::jsonb
       and not (jsonb_typeof(v) = 'array' and not exists (select 1 from jsonb_array_elements(v) y where y.value <> 'null'::jsonb))
       and not (jsonb_typeof(v) = 'object' and not exists (select 1 from jsonb_each(v) y where y.value <> 'null'::jsonb)) then
      return false;
    end if;
  end loop;
  return true;
end $$;

do $$ begin
  drop policy if exists r500_audit_staff_pay on public.audit_log;
  create policy r500_audit_staff_pay on public.audit_log as restrictive for select to authenticated
    using ((entity is distinct from 'crew_members' or (select public.is_admin()) or public._r500_audit_crew_visible(org_id, entity_id, changed))
       and (entity is distinct from 'member_profiles' or (select public.is_admin()) or public._r500_audit_member_pay_visible(org_id, changed)));
end $$;

-- ---- 2) TEN-01: the item rate card is for the people who work with prices ---------------------------------------------------------
create or replace function public._r500_sees_prices()
returns boolean language sql stable security definer set search_path = '' as $$
  -- e2e-0500: TEN-01 - an admin, or a role that can see quotes / finance / templates / floor layouts / design / item pricing
  select auth.uid() is not null and public.current_org_id() is not null
     and coalesce(public.user_role(), '') <> 'client'
     and (coalesce(public.is_admin(), false)
          or coalesce(public.has_area('quotes', 'view'), false) or coalesce(public.has_area('finance', 'view'), false)
          or coalesce(public.has_area('templates', 'view'), false) or coalesce(public.has_area('layouts', 'view'), false)
          or coalesce(public.has_area('design', 'view'), false) or coalesce(public.has_area('item_pricing', 'view'), false));
$$;

do $$ begin
  drop policy if exists r500_rate_cards_price_roles on public.item_rate_cards;
  create policy r500_rate_cards_price_roles on public.item_rate_cards as restrictive for select to authenticated
    using ((select public._r500_sees_prices()));
end $$;

create or replace function public.get_item_rate_cards()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r305-0484: the client role can not read the rate card (the same rule as the table)
-- e2e-0500: TEN-01 - a role that does not work with prices gets the shipped default card (hidden true), never the studio's
declare v_org uuid := public.current_org_id(); v_saved jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), '') = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public._r500_sees_prices() then
    return jsonb_build_object('rates', public._a86_default_rates(), 'canEdit', false, 'custom', '[]'::jsonb, 'hidden', true);
  end if;
  select coalesce(jsonb_object_agg(c.item_type, c.rates), '{}'::jsonb) into v_saved
    from public.item_rate_cards c where c.org_id = v_org;
  return jsonb_build_object(
    'rates',   public._a86_default_rates() || v_saved,
    'canEdit', public.has_area('item_pricing', 'edit'),
    'custom',  coalesce((select jsonb_agg(c.item_type order by c.item_type) from public.item_rate_cards c
                          where c.org_id = v_org and c.updated_by is not null), '[]'::jsonb));
end $$;

-- ---- 3) privileges: the two helpers answer only for the caller; the row policies run them as the signed-in person (get_item_rate_cards
--      keeps its own grants: create or replace does not change them) --------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['public._r500_audit_crew_visible(uuid,text,jsonb)', 'public._r500_audit_member_pay_visible(uuid,jsonb)',
                           'public._r500_sees_prices()'] loop
    execute 'revoke all on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('grant execute on function %s to authenticated', f); end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $$;

-- ---- 4) DB-04: the profile form follows the same sign-in gates as set_my_display_name (0499) ---------------------------------------
-- create or replace keeps each function's grants (signed-in only, 0041).
create or replace function public.update_my_profile(p_profile jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- 0041 + e2e-0500 (DB-04): refused before the 2FA code (aal1 with 2FA on), on an admin-given temporary password and for a
-- deactivated member - the gates set_my_display_name (0499) and current_org_id() apply. A person with no studio yet is unchanged.
declare v_org uuid;
begin
  if auth.uid() is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if public._mp_pw_pending() then raise exception 'set your own password first' using errcode = '42501'; end if;
  select p.org_id into v_org from public.profiles p where p.id = auth.uid();
  if not public.mfa_ok() or public._r282_temp_pw_pending() or public._r283_deactivated(v_org) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  return public._mp_apply(auth.uid(), p_profile, 'self', false);
end $$;

create or replace function public.complete_my_profile(p_profile jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- 0041 + e2e-0500 (DB-04): the same gates as update_my_profile above
declare v_org uuid;
begin
  if auth.uid() is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if public._mp_pw_pending() then raise exception 'set your own password first' using errcode = '42501'; end if;
  select p.org_id into v_org from public.profiles p where p.id = auth.uid();
  if not public.mfa_ok() or public._r282_temp_pw_pending() or public._r283_deactivated(v_org) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  return public._mp_apply(auth.uid(), p_profile, 'self', true);
end $$;

-- ---- 5) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (500, '0500_e2e_privacy') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 audit_log: the RESTRICTIVE read policy r500_audit_staff_pay is on (team-member rows with pay / extra fields)' as check,
  exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_log' and policyname = 'r500_audit_staff_pay'
          and permissive = 'RESTRICTIVE' and cmd = 'SELECT' and position('_r500_audit_crew_visible' in qual) > 0) as ok
union all select '02 item_rate_cards: the RESTRICTIVE read policy r500_rate_cards_price_roles is on (price roles only)',
  exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'item_rate_cards' and policyname = 'r500_rate_cards_price_roles'
          and permissive = 'RESTRICTIVE' and cmd = 'SELECT' and position('_r500_sees_prices' in qual) > 0)
union all select '03 the two helpers run as their owner; signed-in people may run them, signed-out people may not',
  (select bool_and(prosecdef) from pg_proc where oid in ('public._r500_audit_crew_visible(uuid,text,jsonb)'::regprocedure, 'public._r500_sees_prices()'::regprocedure))
  and has_function_privilege('authenticated', 'public._r500_audit_crew_visible(uuid,text,jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public._r500_sees_prices()', 'execute')
  and not has_function_privilege('anon', 'public._r500_audit_crew_visible(uuid,text,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public._r500_sees_prices()', 'execute')
union all select '04 get_item_rate_cards answers the hidden default card to non-price roles; still signed-in only',
  position('e2e-0500' in (select prosrc from pg_proc where oid = 'public.get_item_rate_cards()'::regprocedure)) > 0
  and position('_r500_sees_prices' in (select prosrc from pg_proc where oid = 'public.get_item_rate_cards()'::regprocedure)) > 0
  and has_function_privilege('authenticated', 'public.get_item_rate_cards()', 'execute')
  and not has_function_privilege('anon', 'public.get_item_rate_cards()', 'execute')
union all select '05 the pay rule the log follows is the Staff screen''s own (_r58_pay_key: day rate, salary; not a name)',
  public._r58_pay_key(null, 'day_rate') and public._r58_pay_key(null, 'monthly_salary') and not public._r58_pay_key(null, 'name')
union all select '06 this update is recorded (helm_schema_markers 500)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 500)
union all select '07 audit_log: the same policy also hides member-profile rows with pay (_r500_audit_member_pay_visible, owner-run, signed-in only)',
  exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_log' and policyname = 'r500_audit_staff_pay'
          and position('member_profiles' in qual) > 0 and position('_r500_audit_member_pay_visible' in qual) > 0)
  and (select prosecdef from pg_proc where oid = 'public._r500_audit_member_pay_visible(uuid,jsonb)'::regprocedure)
  and has_function_privilege('authenticated', 'public._r500_audit_member_pay_visible(uuid,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public._r500_audit_member_pay_visible(uuid,jsonb)', 'execute')
  and not public._r500_audit_member_pay_visible(null, '{"day_rate": {"new": 4321}}'::jsonb)
  and public._r500_audit_member_pay_visible(null, '{"day_rate": {"new": null}, "city": {"old": "a", "new": "b"}}'::jsonb)
union all select '08 update_my_profile + complete_my_profile ask the 2FA / temporary-password / deactivated gates; still signed-in only',
  (select bool_and(position('e2e-0500' in prosrc) > 0 and position('public.mfa_ok()' in prosrc) > 0
                   and position('public._r282_temp_pw_pending()' in prosrc) > 0 and position('public._r283_deactivated(v_org)' in prosrc) > 0)
     from pg_proc where oid in ('public.update_my_profile(jsonb)'::regprocedure, 'public.complete_my_profile(jsonb)'::regprocedure))
  and has_function_privilege('authenticated', 'public.update_my_profile(jsonb)', 'execute')
  and has_function_privilege('authenticated', 'public.complete_my_profile(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.update_my_profile(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.complete_my_profile(jsonb)', 'execute');
