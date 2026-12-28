-- APPLY-0497 - R324: the studio's Max guests on the public enquiry form and the client booklet's package choice (checked on the
-- server too), and a quote never takes a NEW guest / plate / chair count above 1,00,000.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0496. STAGING first, then HELM-PROD-MUMBAI.
-- No table, constraint or stored row is changed. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0497_r324_guest_limits.sql - R324 (24 Dec 2026): the studio's Max guests (Settings > Floor plan prices & limits) is checked by
-- the public enquiry form and the client booklet's package choice too - on the server, not only on the page - and no path can
-- save more than Helm's ceiling of 1,00,000 guests, plates or chairs on a quote.
-- Forward-only, additive, safe to run twice. ASCII only. No table, no constraint and no stored row is changed.
-- REQUIRES 0069 + 0156 + 0260 + 0269 + 0276 + 0287 + 0334 + 0479 (the enquiry form and booklet package chains).
--
-- In plain words:
--   1. public._studio_guest_limits(org) = the studio's limits from its pricing settings (app_config 'pricing': maxGuests,
--      maxPlates, maxChairs) by the SAME rule every staff screen uses (BPStore.limits in public/store-api.js): a whole number
--      from 1 to 100000 (Helm's ceiling); missing, 0, negative or not a plain number = 20000 (the default Settings shows);
--      plates are never below guests and chairs never below 70% of guests. Each number is also written the studio's way
--      (India 1,00,000 - everywhere else 100,000). Private: no app role may call it; the studio always comes from the link or
--      form being used.
--   2. Enquiry form (/<studio>/enquiry): public_enquiry_info also answers max_guests + max_guests_text for an OPEN form (a
--      closed or free-trial studio still answers {ok:false, reason:'closed'}, exactly as before), and public_enquiry_submit
--      refuses more guests than the studio's Max guests ("Guests: a number from 1 to 20,000."). Was 1 to 100000 for every studio.
--   3. Client booklet, "Choose your package": public_booklet_packages also answers guest_limit (the studio's Max guests - the
--      client is asked for "Guests") and public_booklet_choose refuses more than it. A package's own lower maximum still wins;
--      the refusal 'guests must be between % and %' (hint guests) is unchanged. Was 100000.
--   Only the four INNER bodies change, in place, on the line that held 100000 (public._a156_patch, 0156: it stops and changes
--   nothing when the live text is not exactly the repo's, and says "already" when the change is in). The wrappers in front of
--   them - the security check (0276), cancelled events (0260), the wrong-code cap (0156) and the free-trial token swap (0334) -
--   are not touched and still run first: a closed, cancelled or trial link answers exactly as before.
--   4. A safety net on quotes (ab_r324_count_ceiling): a NEW or CHANGED guest count (client.guests), chairs (client.chairs,
--      pricing.chairs) or plates (pricing.guests) above 100000 is refused with a plain message. Every screen already stops
--      at the studio's limit (at most 100000); this stops any other path (an old page, a script) too. A row that already
--      holds more keeps it and saves its other edits as before.
-- ZERO DATA LOSS: no lead, quote, package choice or setting is changed. The database rules on guest counts stay as they are
--   (leads 0149, menu packages / package choices 0069: at most 100000); a lower studio limit is checked only for NEW input.
-- Note: running APPLY-0269 (enquiry info), APPLY-0287 (the enquiry check) or APPLY-0478-0479 (the packages answer) again puts
--   the old body back - run APPLY-0497 again after any of them.

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.app_config') is null then raise exception 'STOP 0497: public.app_config is missing'; end if;
  if to_regclass('public.quotes') is null then raise exception 'STOP 0497: public.quotes is missing'; end if;
  if to_regprocedure('public._a156_patch(regprocedure,text,text)') is null then
    raise exception 'STOP 0497: public._a156_patch is missing (0156 not applied)'; end if;
  if to_regprocedure('public.public_enquiry_info(text)') is null or to_regprocedure('public.public_enquiry_submit__pre0276(text,jsonb)') is null then
    raise exception 'STOP 0497: the enquiry form functions are missing (0269 / 0276 / 0287 not applied)'; end if;
  if to_regprocedure('public.public_booklet_packages__pre0260(uuid)') is null
     or to_regprocedure('public.public_booklet_choose__pre0156(uuid,uuid,integer,text,text)') is null then
    raise exception 'STOP 0497: the booklet package functions are missing (0069 / 0156 / 0260 / 0479 not applied)'; end if;
end $$;

-- ---- 1) the studio's limits (private helpers) -------------------------------------------------------------------------------------
-- one stored limit -> 1 .. 100000; missing, not a plain number or below 1 = 20000 (store-api.js limitOne: the same rule)
create or replace function public._r324_limit_one(p jsonb)
returns integer language sql immutable set search_path = '' as $$
  -- r324-0497
  select case when x.n >= 1 then least(100000, floor(x.n))::integer else 20000 end
    from (select case when jsonb_typeof(p) = 'number' then (p #>> '{}')::numeric
                      when jsonb_typeof(p) = 'string' and (p #>> '{}') ~ '^\s*[0-9]{1,12}([.][0-9]{1,6})?\s*$' then btrim(p #>> '{}')::numeric
                 end as n) x;
$$;

-- a count written the studio's way: India groups by lakh (1,00,000), everywhere else by thousand (100,000)
create or replace function public._r324_count_text(p_n integer, p_lakh boolean)
returns text language sql immutable set search_path = '' as $$
  -- r324-0497
  select case when p_n is null then null
              when coalesce(p_lakh, true) then regexp_replace(regexp_replace(p_n::text, '(\d)(\d{3})$', '\1,\2'), '(\d)(?=(\d\d)+,)', '\1,', 'g')
              else regexp_replace(p_n::text, '(\d)(?=(\d{3})+$)', '\1,', 'g') end;
$$;

-- the studio's three limits + each written the studio's way. The studio is ALWAYS the one a link / form already resolved
create or replace function public._studio_guest_limits(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r324-0497: Settings > Floor plan prices & limits (the rule of BPStore.limits)
declare v jsonb; g integer; pl integer; ch integer; lakh boolean;
begin
  select a.value into v from public.app_config a where a.org_id = p_org and a.key = 'pricing';
  if v is null or jsonb_typeof(v) <> 'object' then v := '{}'::jsonb; end if;
  g := public._r324_limit_one(v -> 'maxGuests');
  pl := greatest(public._r324_limit_one(v -> 'maxPlates'), g);
  ch := greatest(public._r324_limit_one(v -> 'maxChairs'), ceil(g * 7 / 10.0)::integer);
  lakh := upper(coalesce(nullif(btrim(v ->> 'taxCountry'), ''), 'IN')) = 'IN';
  return jsonb_build_object('guests', g, 'plates', pl, 'chairs', ch,
    'guests_text', public._r324_count_text(g, lakh), 'plates_text', public._r324_count_text(pl, lakh), 'chairs_text', public._r324_count_text(ch, lakh));
end $$;

-- a count stored in a JSON value (number or plain-number text) -> numeric; anything else -> null (never an error)
create or replace function public._r324_count(p jsonb)
returns numeric language sql immutable set search_path = '' as $$
  -- r324-0497
  select case when jsonb_typeof(p) = 'number' then (p #>> '{}')::numeric
              when jsonb_typeof(p) = 'string' and (p #>> '{}') ~ '^\s*[0-9]{1,15}([.][0-9]{1,6})?\s*$' then btrim(p #>> '{}')::numeric
         end;
$$;

do $$ declare f text; begin
  foreach f in array array['public._r324_limit_one(jsonb)', 'public._r324_count_text(integer, boolean)', 'public._studio_guest_limits(uuid)', 'public._r324_count(jsonb)'] loop
    execute 'revoke all on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function ' || f || ' from anon'; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'revoke all on function ' || f || ' from authenticated'; end if;
  end loop;
end $$;

-- ---- 2) the enquiry form ---------------------------------------------------------------------------------------------------------
-- 2a) the page is told the studio's Max guests (an open form only: a closed / free-trial studio returned before this line)
select public._a156_patch('public.public_enquiry_info(text)'::regprocedure,
  $o$'studio', (select o.name from public.organizations o where o.id = v_org));$o$,
  $n$'studio', (select o.name from public.organizations o where o.id = v_org),
    'max_guests', (public._studio_guest_limits(v_org) ->> 'guests')::integer,
    'max_guests_text', public._studio_guest_limits(v_org) ->> 'guests_text');   -- r324-0497: the studio's Max guests$n$);
-- 2b) more guests than the studio's Max guests is refused, in the studio's number format
select public._a156_patch('public.public_enquiry_submit__pre0276(text,jsonb)'::regprocedure,
  $o$(p ->> 'guests')::integer not between 1 and 100000 then$o$,
  $n$(p ->> 'guests')::integer not between 1 and (public._studio_guest_limits(v_org) ->> 'guests')::integer then   -- r324-0497$n$);
select public._a156_patch('public.public_enquiry_submit__pre0276(text,jsonb)'::regprocedure,
  $o$'message', 'Guests: a number from 1 to 100000.')$o$,
  $n$'message', 'Guests: a number from 1 to ' || (public._studio_guest_limits(v_org) ->> 'guests_text') || '.')$n$);

-- ---- 3) the client booklet's package choice --------------------------------------------------------------------------------------
-- 3a) the page is told the studio's limit for the guest count (Max guests - the client is asked for "Guests")
select public._a156_patch('public.public_booklet_packages__pre0260(uuid)'::regprocedure,
  $o$'mode', v_mode,$o$,
  $n$'mode', v_mode, 'guest_limit', (public._studio_guest_limits(q.org_id) ->> 'guests')::integer,   -- r324-0497: the studio's Max guests$n$);
-- 3b) more than the studio's Max guests is refused (a package's own lower maximum still wins); the message and hint are unchanged
select public._a156_patch('public.public_booklet_choose__pre0156(uuid,uuid,integer,text,text)'::regprocedure,
  $o$or p_guests > least(100000, coalesce(t.max_guests, 100000)) then$o$,
  $n$or p_guests > least((public._studio_guest_limits(q.org_id) ->> 'guests')::integer, coalesce(t.max_guests, 100000)) then   -- r324-0497$n$);
select public._a156_patch('public.public_booklet_choose__pre0156(uuid,uuid,integer,text,text)'::regprocedure,
  $o$greatest(1, coalesce(t.min_guests, 1)), least(100000, coalesce(t.max_guests, 100000))$o$,
  $n$greatest(1, coalesce(t.min_guests, 1)), least((public._studio_guest_limits(q.org_id) ->> 'guests')::integer, coalesce(t.max_guests, 100000))$n$);

-- ---- 4) the safety net on quotes: never a NEW number over Helm's ceiling ----------------------------------------------------------
create or replace function public._r324_tg_quote_counts()
returns trigger language plpgsql security definer set search_path = '' as $$
-- security definer: signed-in staff save quotes, and the parser _r324_count is not theirs to run (it only reads NEW / OLD)
-- r324-0497: Helm's ceiling (100000) on the event's guests / chairs (client) and the priced plates / chairs (pricing). Only a NEW
-- or CHANGED number is checked: a row that already holds more saves its other edits as before (zero data loss).
declare k text; n numeric; o numeric;
begin
  foreach k in array array['guests', 'cchairs', 'plates', 'pchairs'] loop
    n := case k when 'guests' then public._r324_count(new.client -> 'guests') when 'cchairs' then public._r324_count(new.client -> 'chairs')
                when 'plates' then public._r324_count(new.pricing -> 'guests') else public._r324_count(new.pricing -> 'chairs') end;
    if n is null or n <= 100000 then continue; end if;
    if tg_op = 'UPDATE' then
      o := case k when 'guests' then public._r324_count(old.client -> 'guests') when 'cchairs' then public._r324_count(old.client -> 'chairs')
                  when 'plates' then public._r324_count(old.pricing -> 'guests') else public._r324_count(old.pricing -> 'chairs') end;
      if o is not distinct from n then continue; end if;
    end if;
    raise exception '% can be at most 1,00,000.', case k when 'guests' then 'Guests' when 'plates' then 'Plates' else 'Chairs' end
      using errcode = '22003', hint = 'r324_count_ceiling';
  end loop;
  return new;
end $$;
revoke all on function public._r324_tg_quote_counts() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function public._r324_tg_quote_counts() from anon'; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'revoke all on function public._r324_tg_quote_counts() from authenticated'; end if;
end $$;
drop trigger if exists ab_r324_count_ceiling on public.quotes;
create trigger ab_r324_count_ceiling before insert or update of client, pricing on public.quotes
  for each row execute function public._r324_tg_quote_counts();

-- ---- 5) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (497, '0497_r324_guest_limits') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 the studio-limit helpers exist and no app role may call them' as check,
  to_regprocedure('public._studio_guest_limits(uuid)') is not null and to_regprocedure('public._r324_limit_one(jsonb)') is not null
  and to_regprocedure('public._r324_count_text(integer,boolean)') is not null and to_regprocedure('public._r324_count(jsonb)') is not null
  and not has_function_privilege('anon', 'public._studio_guest_limits(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public._studio_guest_limits(uuid)', 'execute') as ok
union all select '02 a studio that never saved limits gets 20000 / 20000 / 20000',
  public._studio_guest_limits('00000000-0000-4000-8000-000000000000') @> '{"guests": 20000, "plates": 20000, "chairs": 20000, "guests_text": "20,000"}'::jsonb
union all select '03 the enquiry form is told the studio limit', position('_studio_guest_limits(v_org)' in pg_get_functiondef('public.public_enquiry_info(text)'::regprocedure)) > 0
union all select '04 the enquiry check uses the studio limit (no fixed 100000 left)',
  position('not between 1 and (public._studio_guest_limits(v_org)' in d) > 0 and position('1 to 100000' in d) = 0 and position('and 100000 then' in d) = 0
  from (select pg_get_functiondef('public.public_enquiry_submit__pre0276(text,jsonb)'::regprocedure) d) x
union all select '05 the booklet packages answer carries guest_limit', position('''guest_limit''' in pg_get_functiondef('public.public_booklet_packages__pre0260(uuid)'::regprocedure)) > 0
union all select '06 the package choice uses the studio limit twice (no least(100000, ...) left)',
  (length(d) - length(replace(d, '_studio_guest_limits(q.org_id)', ''))) / length('_studio_guest_limits(q.org_id)') = 2 and position('least(100000' in d) = 0
  from (select pg_get_functiondef('public.public_booklet_choose__pre0156(uuid,uuid,integer,text,text)'::regprocedure) d) x
union all select '07 the wrappers in front are untouched (security check, free-trial swap)',
  position('r26-captcha-0276' in pg_get_functiondef('public.public_enquiry_submit(text,jsonb)'::regprocedure)) > 0
  and position('r125-0334' in pg_get_functiondef('public.public_booklet_choose(uuid,uuid,integer,text,text)'::regprocedure)) > 0
  and position('r125-0334' in pg_get_functiondef('public.public_booklet_packages(uuid)'::regprocedure)) > 0
union all select '08 the inner bodies stay closed to visitors, the public functions stay open',
  not has_function_privilege('anon', 'public.public_enquiry_submit__pre0276(text, jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.public_booklet_choose__pre0156(uuid, uuid, integer, text, text)', 'execute')
  and not has_function_privilege('anon', 'public.public_booklet_packages__pre0260(uuid)', 'execute')
  and has_function_privilege('anon', 'public.public_enquiry_info(text)', 'execute') and has_function_privilege('anon', 'public.public_enquiry_submit(text, jsonb)', 'execute')
  and has_function_privilege('anon', 'public.public_booklet_choose(uuid, uuid, integer, text, text)', 'execute') and has_function_privilege('anon', 'public.public_booklet_packages(uuid)', 'execute')
union all select '09 the database rules on guest counts are unchanged',
  exists (select 1 from pg_constraint where conname = 'leads_guest_count_range_chk') and exists (select 1 from pg_constraint where conname = 'menu_templates_pkg_guests_chk')
union all select '10 quotes refuse a NEW count above 1,00,000 (trigger ab_r324_count_ceiling)',
  exists (select 1 from pg_trigger where tgname = 'ab_r324_count_ceiling' and tgrelid = 'public.quotes'::regclass and not tgisinternal)
union all select '11 the safety net runs for signed-in staff (no permission error on save)',
  (select prosecdef from pg_proc where oid = 'public._r324_tg_quote_counts()'::regprocedure);
