-- APPLY-0505 - R332 caps: a price per chair / plate (Settings, chair / plate types, quotes) can be at most 10,00,000, a discount
-- amount can't be more than the subtotal it comes off, and Max round tables can't be more than Max guests - checked on the server.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0504. STAGING first, then HELM-PROD-MUMBAI.
-- No table, constraint or stored row is changed: only a NEW or CHANGED number is checked. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0505_r332_price_caps.sql - R332 (31 Dec 2026): a price per chair / plate, a discount and the studio's Max round tables get a
-- sensible upper limit on the server too (the full test found a plate price of 1,00,00,00,000 accepted).
-- Forward-only, additive, safe to run twice. ASCII only. No table, no constraint and no stored row is changed.
-- REQUIRES 0001 + 0026 + 0089 (helm_quote_total), 0156 (_a156_patch), 0300 + 0502 (set_pricing_config + _r502_pricing_limits),
--   0497 (_r324_count, _r324_limit_one, _r324_count_text).
--
-- In plain words:
--   1. public._r332_unit_price_max() = 1000000 - Helm's ONE ceiling on a price PER chair or PER plate (Rs 10,00,000). The same
--      number is BPStore.limits.PRICE_MAX in public/store-api.js; change both together. Why 10,00,000: far above any real catering
--      or chair-rental price (the dearest seen are a few thousand per plate) yet low enough that a typo with extra zeros is caught.
--      Menu packages keep their own stricter 1,00,000 per plate (0192); item prices and rate cards (a whole stage, an LED wall) keep
--      1,00,00,000 (0300 / 0086).
--   2. Settings (set_pricing_config): a NEW or CHANGED Price per chair / Price per plate above 10,00,000 is refused (it was
--      1,00,00,000); Max round tables, when new or changed (or when Max guests changes), must be a whole number from 1 to 1,00,000
--      and never more than Max guests - a table seats at least one guest. A value sent back unchanged is never refused.
--      Only one line of set_pricing_config changes, in place (public._a156_patch: it stops and changes nothing when the live text
--      is not exactly the repo's, and says "already" when the change is in).
--   3. Chair types and plate types (Settings > Menus & catalog): a NEW or CHANGED price above 10,00,000 is refused
--      (trigger ab_r332_type_price). A row that already holds more keeps it and saves its other edits.
--   4. Quotes (trigger ab_r332_price_caps, before the total is stamped): a NEW or CHANGED pricing.chairPrice / pricing.platePrice
--      above 10,00,000 is refused, and a NEW or CHANGED discount amount (pricing.discount) larger than the subtotal it comes off is
--      refused - "The discount can't be more than the subtotal." The total was never negative (the server caps the discount at the
--      subtotal, 0001); now the wrong number is refused instead of being quietly cut. Discount % above 100 was already refused
--      (0026). A row that already holds a bigger price or discount saves its other edits as before.
--      The discount check reads the raw-input pricing every page sends today; the older precomputed-subtotal shape (seeds, no page)
--      keeps the old rule (the discount is capped, the total is 0).
-- ZERO DATA LOSS: nothing stored is read back and changed; every check looks only at the NEW value of an insert or update, and
--   only when that value changed. Messages are plain sentences (errcode 22023), shown as-is on every page.
-- Note: running APPLY-0502 (or APPLY-0300) again puts the old set_pricing_config body back - run APPLY-0505 again after it.

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['public._a156_patch(regprocedure,text,text)', 'public.set_pricing_config(jsonb)',
                           'public._r502_pricing_limits(jsonb,jsonb)', 'public._r324_count(jsonb)', 'public._r324_limit_one(jsonb)',
                           'public._r324_count_text(integer,boolean)', 'public.helm_quote_total(jsonb)'] loop
    if to_regprocedure(f) is null then raise exception 'STOP 0505: % is missing (an earlier migration is not applied)', f; end if;
  end loop;
  if to_regclass('public.quotes') is null or to_regclass('public.app_config') is null
     or to_regclass('public.chair_types') is null or to_regclass('public.plate_types') is null then
    raise exception 'STOP 0505: quotes / app_config / chair_types / plate_types is missing'; end if;
  if position('r332-0505' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) = 0
     and position('perform public._r502_pricing_limits(v_new, v_old);   -- r326-0502' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) = 0 then
    raise exception 'STOP 0505: set_pricing_config is not the 0502 body (run APPLY-0502 first)'; end if;
end $$;

-- ---- 1) Helm's per-chair / per-plate price ceiling + how it is written ------------------------------------------------------------
create or replace function public._r332_unit_price_max()
returns numeric language sql immutable set search_path = '' as $$
  -- r332-0505: Rs 10,00,000 per chair / per plate (BPStore.limits.PRICE_MAX in public/store-api.js holds the same number)
  select 1000000::numeric;
$$;

-- the ceiling written the studio's way (India 10,00,000 - everywhere else 1,000,000); a studio unknown = India
create or replace function public._r332_price_max_text(p_org uuid)
returns text language sql stable security definer set search_path = '' as $$
  -- r332-0505
  select public._r324_count_text(public._r332_unit_price_max()::integer,
    upper(coalesce((select nullif(btrim(a.value ->> 'taxCountry'), '') from public.app_config a
                     where a.org_id = p_org and a.key = 'pricing' and jsonb_typeof(a.value) = 'object'), 'IN')) = 'IN');
$$;

-- ---- 2) Settings: chair / plate price and Max round tables, checked when new or changed -------------------------------------------
create or replace function public._r332_pricing_caps(p_new jsonb, p_old jsonb, p_org uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
-- r332-0505: a stored value sent back unchanged is never refused (zero data loss)
declare k text; x jsonb; n numeric; g integer; old_ok boolean := p_old is not null and jsonb_typeof(p_old) = 'object';
begin
  if p_new is null or jsonb_typeof(p_new) <> 'object' then return; end if;
  foreach k in array array['chairPrice', 'platePrice'] loop
    n := public._r324_count(p_new -> k);
    continue when n is null or n <= public._r332_unit_price_max();
    continue when old_ok and public._r324_count(p_old -> k) is not distinct from n;
    raise exception '% can be at most %.', case k when 'chairPrice' then 'Price per chair' else 'Price per plate' end,
      public._r332_price_max_text(p_org) using errcode = '22023', hint = 'r332_price_cap';
  end loop;
  x := p_new -> 'maxRoundTables';
  if x is null or x = 'null'::jsonb or (jsonb_typeof(x) = 'string' and btrim(x #>> '{}') = '') then return; end if;
  if old_ok and (p_old -> 'maxRoundTables') is not distinct from x and (p_old -> 'maxGuests') is not distinct from (p_new -> 'maxGuests') then return; end if;
  n := public._r324_count(x);
  if n is null or n <> trunc(n) or n < 1 or n > 100000 then
    raise exception 'Max round tables can be 1 to 1,00,000 (a whole number).' using errcode = '22023', hint = 'r332_tables_cap'; end if;
  g := public._r324_limit_one(p_new -> 'maxGuests');
  if n > g then
    raise exception 'Max round tables can''t be more than Max guests (%) - every table seats at least one guest.',
      public._r324_count_text(g, upper(coalesce(nullif(btrim(p_new ->> 'taxCountry'), ''), 'IN')) = 'IN')
      using errcode = '22023', hint = 'r332_tables_cap';
  end if;
end $$;

select public._a156_patch('public.set_pricing_config(jsonb)'::regprocedure,
  $o$perform public._r502_pricing_limits(v_new, v_old);   -- r326-0502$o$,
  $n$perform public._r502_pricing_limits(v_new, v_old);   -- r326-0502
  perform public._r332_pricing_caps(v_new, v_old, v_org);   -- r332-0505: price per chair / plate, Max round tables$n$);

-- ---- 3) chair types / plate types: a NEW or CHANGED price over the ceiling is refused ---------------------------------------------
create or replace function public._r332_tg_type_price()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r332-0505 (security definer: staff add types, the helpers are not theirs to run; it only reads NEW / OLD)
begin
  if new.price is null or new.price <= public._r332_unit_price_max() then return new; end if;
  if tg_op = 'UPDATE' and old.price is not distinct from new.price then return new; end if;
  raise exception '% can be at most %.', case tg_table_name when 'chair_types' then 'Price per chair' else 'Price per plate' end,
    public._r332_price_max_text(new.org_id) using errcode = '22023', hint = 'r332_price_cap';
end $$;
drop trigger if exists ab_r332_type_price on public.chair_types;
create trigger ab_r332_type_price before insert or update of price on public.chair_types
  for each row execute function public._r332_tg_type_price();
drop trigger if exists ab_r332_type_price on public.plate_types;
create trigger ab_r332_type_price before insert or update of price on public.plate_types
  for each row execute function public._r332_tg_type_price();

-- ---- 4) quotes: price per chair / plate and the discount amount -------------------------------------------------------------------
create or replace function public._r332_tg_quote_prices()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r332-0505: only a NEW or CHANGED number is checked; a row that already holds more saves its other edits as before
declare k text; n numeric; d numeric; sub numeric; p jsonb := new.pricing; po jsonb;
begin
  if p is null or jsonb_typeof(p) <> 'object' then return new; end if;
  po := case when tg_op = 'UPDATE' and old.pricing is not null and jsonb_typeof(old.pricing) = 'object' then old.pricing end;
  foreach k in array array['chairPrice', 'platePrice'] loop
    n := public._r324_count(p -> k);
    continue when n is null or n <= public._r332_unit_price_max();
    continue when po is not null and public._r324_count(po -> k) is not distinct from n;
    raise exception '% can be at most %.', case k when 'chairPrice' then 'Price per chair' else 'Price per plate' end,
      public._r332_price_max_text(new.org_id) using errcode = '22023', hint = 'r332_price_cap';
  end loop;
  -- the discount amount: never more than the subtotal it comes off (the server total already caps it - now it is refused)
  d := public._r324_count(p -> 'discount');
  if d is not null and d > 0 and (po is null or public._r324_count(po -> 'discount') is distinct from d)
     and p ? 'gstPct' and p ?| array['chairs', 'guests', 'other', 'catering', 'platePrice'] then
    -- only the shape every page sends today (the raw inputs); the older precomputed-subtotal shape keeps the server cap (total 0)
    begin
      -- the subtotal = the server's own total of the same pricing with no discount, no coupon and no tax
      sub := public.helm_quote_total((p - 'discount' - 'discountPct' - 'coupon' - 'total' - 'computed') || jsonb_build_object('gstPct', 0));
    exception when others then sub := null;   -- a pricing the total refuses is refused by the total's own trigger, as before
    end;
    if sub is not null and d > sub + 1 then
      raise exception 'The discount can''t be more than the subtotal. Lower the discount, or use a discount %% instead.'
        using errcode = '22023', hint = 'r332_discount_over';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists ab_r332_price_caps on public.quotes;
create trigger ab_r332_price_caps before insert or update of pricing on public.quotes
  for each row execute function public._r332_tg_quote_prices();

-- ---- 5) grants: every new helper / trigger function is server only ----------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['public._r332_unit_price_max()', 'public._r332_price_max_text(uuid)', 'public._r332_pricing_caps(jsonb,jsonb,uuid)',
                           'public._r332_tg_type_price()', 'public._r332_tg_quote_prices()'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
end $$;

-- ---- 6) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (505, '0505_r332_price_caps') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 the per-chair / per-plate ceiling is 10,00,000 and the new helpers are server only' as check,
  public._r332_unit_price_max() = 1000000
  and not has_function_privilege('anon', 'public._r332_unit_price_max()', 'execute')
  and not has_function_privilege('authenticated', 'public._r332_pricing_caps(jsonb,jsonb,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public._r332_price_max_text(uuid)', 'execute') as ok
union all select '02 Settings checks chair / plate prices and Max round tables (set_pricing_config, once)',
  (length(pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure))
     - length(replace(pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure), 'perform public._r332_pricing_caps(v_new, v_old, v_org);', '')))
   = length('perform public._r332_pricing_caps(v_new, v_old, v_org);')
union all select '03 the Settings checks of 0502 are still there',
  position('perform public._r502_pricing_limits(v_new, v_old);' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) > 0
union all select '04 chair types and plate types refuse a NEW price over the ceiling (trigger ab_r332_type_price)',
  exists (select 1 from pg_trigger where tgname = 'ab_r332_type_price' and tgrelid = 'public.chair_types'::regclass and not tgisinternal)
  and exists (select 1 from pg_trigger where tgname = 'ab_r332_type_price' and tgrelid = 'public.plate_types'::regclass and not tgisinternal)
union all select '05 quotes refuse a NEW price over the ceiling or a discount over the subtotal (trigger ab_r332_price_caps)',
  exists (select 1 from pg_trigger where tgname = 'ab_r332_price_caps' and tgrelid = 'public.quotes'::regclass and not tgisinternal)
union all select '06 the checks run for signed-in staff (no permission error on save)',
  (select prosecdef from pg_proc where oid = 'public._r332_tg_quote_prices()'::regprocedure)
  and (select prosecdef from pg_proc where oid = 'public._r332_tg_type_price()'::regprocedure)
union all select '07 the guest-count safety net of 0497 is still there (trigger ab_r324_count_ceiling)',
  exists (select 1 from pg_trigger where tgname = 'ab_r324_count_ceiling' and tgrelid = 'public.quotes'::regclass and not tgisinternal)
union all select '08 this update is recorded (helm_schema_markers 505)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 505);
