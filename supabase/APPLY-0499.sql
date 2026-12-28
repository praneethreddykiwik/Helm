-- APPLY-0499 - E2E-1226 data integrity: LINKS-01 (quote counts / prices must be plain numbers - "1e9", "+5", "0x.." no longer pass
-- the 1,00,000 ceiling), LINKS-06 (vendor bookings follow the closed-event freeze and the money freeze), DB-03 (a revoked client
-- link answers like an unknown one), DB-04 (set_my_display_name needs the 2FA step, an own password and an active member).
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0498. STAGING first, then HELM-PROD-MUMBAI.
-- No table, column or stored row is changed (a quote that already holds an odd number keeps it). The last rows must all say true.
-- No site deploy is needed: every screen already sends plain numbers, and the refusals use the texts the app already shows.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0499_e2e_data_integrity.sql - E2E-1226 (27 Dec 2026): four data-integrity gaps found by the end-to-end test round.
-- Forward-only, additive, safe to run twice. ASCII only. No table, column or constraint is added or dropped and no stored row
-- is changed. REQUIRES 0034 + 0282 + 0283 + 0334 + 0336 + 0404 + 0497.
--
-- In plain words:
--   1. LINKS-01 (medium) - the 1,00,000 guest / plate / chair ceiling (0497) could be passed with a number written in an odd way:
--      "+200000", "2e5", "1e9", "0x30D40". The ceiling only read plain digits and skipped anything else, but the price code reads
--      the same text with ::numeric (and the browser with Number()), so "1e9" plates became a 1,000,000,000-plate quote. Now a
--      NEW or CHANGED guest / chair count (client.guests, client.chairs) or priced plates / chairs / plate price / chair price /
--      other charges (pricing.guests, chairs, platePrice, chairPrice, other) must be a plain number: a JSON number, or text with
--      digits only (an optional decimal part; spaces around it are fine). Anything else is refused with one plain sentence
--      (22023, hint r499_plain_number). Empty text and a missing value still save as before. A row that already holds an odd
--      value keeps it and saves its other edits (only a NEW or CHANGED value is checked) - zero data loss. Every screen already
--      sends JSON numbers, so no screen changes. (The plate / chair / other PRICES had no ceiling skip - the 0..1e12 range check
--      reads them the same way as the price - but "0x1F4" style text is refused for them too, so no reader can see a different
--      number.)
--   2. LINKS-06 (medium) - vendor bookings (event_resources: the agreed cost, advance, status, settled marks) were not covered by
--      the closed-event freeze (0282) or the money freeze (0404): on a CLOSED event a signed-in user could still change a vendor's
--      cost, add a new booking or delete one, which moves the closed event's profit. Now, through the app (anon / authenticated),
--      on a closed event: a new booking, a deleted booking or a change to any money column is refused with exactly the text and
--      hint expense_claims gets ("This event is closed - re-open it first ...", 42501, hint event_closed). While an admin has
--      FROZEN the event's money (Settlement page), the same changes are refused with the money-freeze text (hint money_frozen);
--      marking a vendor settled / not settled stays allowed then (like paying a bill). Not frozen (any time): the label, the note,
--      the contract tick and the linked need. Re-opening the event unlocks it again. Open events work exactly as before
--      (vendor_request_save, vendor offers, bookings on the Vendors tab). Server-side jobs (no API role) are not touched.
--   3. DB-03 (low) - a client link whose approval_token_revoked_at is set but whose event is not cancelled still opened the portal,
--      its extras, a new payment and the OTP request (public_get_quote already said "invalid link"). The shared helper every one of
--      them runs first (_r125_uuid('quote', token)) now treats such a token like one that does not exist, and the shown-total
--      check (approval_check_shown) answers for it like for an unknown link. Today no path leaves such a row (Revoke clears the
--      token; cancelling sets status cancelled): this is defence in depth.
--   4. DB-04 (low) - set_my_display_name (the name teammates see in chat) worked before the 2FA code was entered (aal1 with 2FA
--      on), for a deactivated member and on an admin-given temporary password. It now refuses those three cases (42501), like
--      every other studio function (current_org_id). Signed-in people with 2FA done, or without 2FA, are unchanged.
-- Not in this file: SYS-05 (open shift with an end time before its start) - the server already reads such a shift as one that
--   ends the next day (0481), so refusing it is an owner decision.

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.quotes') is null or to_regclass('public.event_resources') is null then
    raise exception 'STOP 0499: public.quotes / public.event_resources is missing'; end if;
  if to_regprocedure('public._r324_count(jsonb)') is null then raise exception 'STOP 0499: 0497 (_r324_count) is not applied'; end if;
  if to_regprocedure('public._r282_event_closed(uuid)') is null or to_regprocedure('public._r282_api_caller()') is null
     or to_regprocedure('public._r282_temp_pw_pending()') is null then
    raise exception 'STOP 0499: 0282 (closed-event freeze) is not applied'; end if;
  if to_regprocedure('public._r404_frozen(uuid)') is null or to_regclass('public.event_money_freezes') is null then
    raise exception 'STOP 0499: 0404 (money freeze) is not applied'; end if;
  if to_regprocedure('public._r283_deactivated(uuid)') is null or to_regprocedure('public.mfa_ok()') is null then
    raise exception 'STOP 0499: 0283 / 0043 (deactivated members, 2FA) is not applied'; end if;
  if to_regprocedure('public._r125_uuid(text,uuid)') is null or to_regprocedure('public._r125_ref_closed(text,text)') is null then
    raise exception 'STOP 0499: 0334 (_r125_uuid) is not applied'; end if;
  if to_regprocedure('public.approval_check_shown(uuid,numeric)') is null then raise exception 'STOP 0499: 0336 (approval_check_shown) is not applied'; end if;
  if to_regprocedure('public.set_my_display_name(text)') is null or to_regprocedure('public._clean_display_name(text)') is null then
    raise exception 'STOP 0499: 0034 (set_my_display_name) is not applied'; end if;
end $$;

-- ---- 1) LINKS-01: counts and prices on a quote are plain numbers ------------------------------------------------------------------
-- a value is "plain" when the ceiling (0497 _r324_count) reads it exactly as the price code does: missing, JSON null, a JSON number,
-- empty text, or digits with an optional decimal part (spaces around are fine). "+5", "5e2", "0x1F4", "Infinity", "1,000", true,
-- [] and {} are not.
create or replace function public._r499_plain_number_ok(p jsonb)
returns boolean language sql immutable set search_path = '' as $$
  -- e2e-0499
  select p is null or jsonb_typeof(p) in ('null', 'number')
      or (jsonb_typeof(p) = 'string' and ((p #>> '{}') ~ '^\s*$' or (p #>> '{}') ~ '^\s*[0-9]{1,15}([.][0-9]{1,6})?\s*$'));
$$;

create or replace function public._r499_tg_quote_plain_numbers()
returns trigger language plpgsql security definer set search_path = '' as $$
-- e2e-0499 LINKS-01: only a NEW or CHANGED value is checked; a row that already holds an odd value keeps it (zero data loss).
-- security definer: signed-in staff save quotes, and the helper is not theirs to run (it only reads NEW / OLD).
declare k text; f text; v jsonb; o jsonb;
begin
  foreach k in array array['c:guests', 'c:chairs', 'p:guests', 'p:chairs', 'p:platePrice', 'p:chairPrice', 'p:other'] loop
    f := substr(k, 3);
    v := case when left(k, 1) = 'c' then case when jsonb_typeof(new.client) = 'object' then new.client -> f end
              else case when jsonb_typeof(new.pricing) = 'object' then new.pricing -> f end end;
    if public._r499_plain_number_ok(v) then continue; end if;
    if tg_op = 'UPDATE' then
      o := case when left(k, 1) = 'c' then case when jsonb_typeof(old.client) = 'object' then old.client -> f end
                else case when jsonb_typeof(old.pricing) = 'object' then old.pricing -> f end end;
      if o is not distinct from v then continue; end if;
    end if;
    raise exception '% must be a plain number (digits only, for example 250).',
      case k when 'c:guests' then 'Guests' when 'c:chairs' then 'Chairs' when 'p:guests' then 'Plates' when 'p:chairs' then 'Chairs'
             when 'p:platePrice' then 'Price per plate' when 'p:chairPrice' then 'Price per chair' else 'Other charges' end
      using errcode = '22023', hint = 'r499_plain_number';
  end loop;
  return new;
end $$;
-- fires before the range check (ab_quote_pricing_bounds) and the 1,00,000 ceiling (ab_r324_count_ceiling): the plainer message wins
drop trigger if exists ab_quote_numbers_plain on public.quotes;
create trigger ab_quote_numbers_plain before insert or update of client, pricing on public.quotes
  for each row execute function public._r499_tg_quote_plain_numbers();

-- ---- 2) LINKS-06: vendor bookings follow the closed-event freeze and the money freeze ----------------------------------------------
create or replace function public._r499_tg_resources_freeze()
returns trigger language plpgsql security definer set search_path = '' as $$
-- e2e-0499 LINKS-06: the same rule, text and hint as _r282_tg_closed_freeze (closed) and _r404_tg_money_freeze (frozen) give
-- expense_claims. Free at any time: label, note, contract, need_id (no money in them). While frozen (not closed), the settled
-- marks may still change (settling a vendor is like paying a bill, which 0404 allows).
declare v_q uuid; v_q2 uuid; v_reason text; v_settle_only boolean := false;
begin
  if not public._r282_api_caller() then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' then
    if (to_jsonb(new) - array['label', 'note', 'contract', 'need_id', 'updated_at'])
       = (to_jsonb(old) - array['label', 'note', 'contract', 'need_id', 'updated_at']) then return new; end if;
    v_settle_only := (to_jsonb(new) - array['label', 'note', 'contract', 'need_id', 'updated_at', 'settled', 'settled_at', 'settled_reason'])
                   = (to_jsonb(old) - array['label', 'note', 'contract', 'need_id', 'updated_at', 'settled', 'settled_at', 'settled_reason']);
    v_q := new.quote_id; v_q2 := old.quote_id;
  elsif tg_op = 'DELETE' then v_q := old.quote_id;
  else v_q := new.quote_id;
  end if;
  if public._r282_event_closed(v_q) or (v_q2 is distinct from v_q and public._r282_event_closed(v_q2)) then
    raise exception 'This event is closed - re-open it first (an admin can re-open it from its Closure page).'
      using errcode = '42501', hint = 'event_closed';
  end if;
  if not v_settle_only and exists (select 1 from public.event_money_freezes f where f.frozen)
     and (public._r404_frozen(v_q) or (v_q2 is distinct from v_q and public._r404_frozen(v_q2))) then
    select f.reason into v_reason from public.event_money_freezes f where f.quote_id in (v_q, v_q2) and f.frozen limit 1;
    raise exception 'The money on this event is frozen (%). An admin can unfreeze it on the Settlement page.', coalesce(v_reason, 'no reason')
      using errcode = '42501', hint = 'money_frozen';
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists aa_r499_resources_freeze on public.event_resources;
create trigger aa_r499_resources_freeze before insert or update or delete on public.event_resources
  for each row execute function public._r499_tg_resources_freeze();

-- ---- 3) DB-03: a revoked client link answers like a link that does not exist -------------------------------------------------------
-- the token the kept body gets: the real one, or (closed studio, or a revoked client link) one that cannot exist, so the answer is
-- the random-token answer. Same signature, language and privileges as 0334 (no app role may call it).
create or replace function public._r125_uuid(p_kind text, p_ref uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  -- r125-0334 + e2e-0499 (DB-03: a revoked client link)
  select case when p_ref is not null
               and (public._r125_ref_closed(p_kind, p_ref::text)
                    or (p_kind = 'quote' and exists (select 1 from public.quotes q
                                                      where q.approval_token = p_ref and q.approval_token_revoked_at is not null)))
              then '00000000-0000-0000-0000-000000000000'::uuid else p_ref end;
$$;

create or replace function public.approval_check_shown(p_token uuid, p_total numeric)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r128-0336: reads one number for the holder of the link, writes nothing. A link that does not exist says ok: the approval
-- itself refuses it, so this cannot be used to test whether a link exists.
-- e2e-0499 (DB-03): a revoked link answers like a link that does not exist (it no longer tells whether a guessed total is right)
declare v_total numeric;
begin
  if p_token is null or p_total is null then return jsonb_build_object('ok', true); end if;
  select public.helm_pricing_num(q.pricing -> 'total') into v_total from public.quotes q
   where q.approval_token = p_token and q.approval_token_revoked_at is null;
  if v_total is null or abs(v_total - p_total) < 0.005 then return jsonb_build_object('ok', true); end if;
  return jsonb_build_object('ok', false, 'error', 'price_changed',
    'message', 'The price on this quote was updated after you opened it. Please reload the page to see the new total, then approve.');
end $$;

-- ---- 4) DB-04: naming yourself follows the same sign-in gates as every studio function ----------------------------------------
create or replace function public.set_my_display_name(p_name text)
returns text language plpgsql volatile security definer set search_path = '' as $$
-- 0034 + e2e-0499 (DB-04): refused before the 2FA code (aal1 with 2FA on), on an admin-given temporary password and for a
-- deactivated member - the gates current_org_id() applies (0043 / 0282 / 0283). A person with no studio yet is unchanged.
declare v_me uuid := auth.uid(); v_old text; v_org uuid; v_email text; v_name text;
begin
  if v_me is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select p.full_name, p.org_id, p.email into v_old, v_org, v_email
    from public.profiles p where p.id = v_me for update;
  if not found then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.mfa_ok() or public._r282_temp_pw_pending() or public._r283_deactivated(v_org) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  v_name := public._clean_display_name(p_name);
  if v_old is distinct from v_name then
    update public.profiles set full_name = v_name where id = v_me;
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, changed)
      values (v_me, v_email, 'profile.display_name', 'profiles', v_me::text, v_org,
              jsonb_build_object('full_name', jsonb_build_object('old', v_old, 'new', v_name), 'by', 'self'));
  end if;
  return v_name;
end $$;

-- ---- 5) privileges: the new helpers and trigger functions are closed to every app role --------------------------------------------
do $$ declare f text; r text; begin
  foreach f in array array['public._r499_plain_number_ok(jsonb)', 'public._r499_tg_quote_plain_numbers()', 'public._r499_tg_resources_freeze()'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
end $$;

-- ---- 6) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (499, '0499_e2e_data_integrity') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 quotes: the plain-number trigger is on (BEFORE INSERT OR UPDATE OF client, pricing)' as check,
  exists (select 1 from pg_trigger where tgname = 'ab_quote_numbers_plain' and tgrelid = 'public.quotes'::regclass and not tgisinternal
          and position('BEFORE INSERT OR UPDATE OF client, pricing' in pg_get_triggerdef(oid)) > 0) as ok
union all select '02 event_resources: the closed / frozen money trigger is on (BEFORE INSERT OR DELETE OR UPDATE)',
  exists (select 1 from pg_trigger where tgname = 'aa_r499_resources_freeze' and tgrelid = 'public.event_resources'::regclass and not tgisinternal
          and position('BEFORE INSERT OR DELETE OR UPDATE' in pg_get_triggerdef(oid)) > 0)
union all select '03 the new helper and trigger functions run as their owner and no app role may call them',
  (select bool_and(prosecdef) from pg_proc where oid in ('public._r499_tg_quote_plain_numbers()'::regprocedure, 'public._r499_tg_resources_freeze()'::regprocedure))
  and not has_function_privilege('anon', 'public._r499_plain_number_ok(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public._r499_plain_number_ok(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public._r499_tg_quote_plain_numbers()', 'execute')
  and not has_function_privilege('authenticated', 'public._r499_tg_resources_freeze()', 'execute')
union all select '04 the rule: 250, "250" and " 12.5 " are plain; "1e9", "+200000", "0x30D40" and "Infinity" are not',
  public._r499_plain_number_ok('250') and public._r499_plain_number_ok('"250"') and public._r499_plain_number_ok('" 12.5 "')
  and not public._r499_plain_number_ok('"1e9"') and not public._r499_plain_number_ok('"+200000"')
  and not public._r499_plain_number_ok('"0x30D40"') and not public._r499_plain_number_ok('"Infinity"')
union all select '05 a revoked client link answers like an unknown one (_r125_uuid + approval_check_shown), still closed to app roles',
  position('approval_token_revoked_at is not null' in (select prosrc from pg_proc where oid = 'public._r125_uuid(text,uuid)'::regprocedure)) > 0
  and position('approval_token_revoked_at is null' in (select prosrc from pg_proc where oid = 'public.approval_check_shown(uuid,numeric)'::regprocedure)) > 0
  and not has_function_privilege('anon', 'public._r125_uuid(text,uuid)', 'execute')
  and has_function_privilege('anon', 'public.approval_check_shown(uuid,numeric)', 'execute')
union all select '06 set_my_display_name checks 2FA, the temporary password and deactivation; signed-in people may still call it',
  position('public._r283_deactivated(v_org)' in (select prosrc from pg_proc where oid = 'public.set_my_display_name(text)'::regprocedure)) > 0
  and position('public.mfa_ok()' in (select prosrc from pg_proc where oid = 'public.set_my_display_name(text)'::regprocedure)) > 0
  and has_function_privilege('authenticated', 'public.set_my_display_name(text)', 'execute')
  and not has_function_privilege('anon', 'public.set_my_display_name(text)', 'execute')
union all select '07 this update is recorded (helm_schema_markers 499)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 499);
