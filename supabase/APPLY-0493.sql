-- APPLY-0493 - R313: photo renders limited by the studio plan (Starter 30, Studio 100, Enterprise 300 by default), HQ can add extra pictures. Paste the whole file and press Run.
-- Safe to run twice. Run it after APPLY-0492. STAGING first, LIVE only when the release is approved.
-- No stored row is changed: old saved studio limits are simply no longer used. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0493_r313_render_allowance.sql - R313 (18 Dec 2026): photo renders limited by the studio's Helm plan.
-- Forward-only, additive, safe to run twice. ASCII only. No stored studio row is changed. REQUIRES 0492.
--
-- In plain words:
--   1  Each Helm plan gets "photo renders included per month" (HQ - Plans). Empty = the Helm default for that plan:
--      Starter 30, Studio 100, Enterprise 300, any other plan or no plan 30.
--   2  A studio's limit this month = its plan amount (or an HQ per-studio override) + extra pictures HQ granted for
--      this month. The studio's own "Photos per month" can only make the plan amount LOWER, never higher (extra
--      pictures from HQ are always added on top). Numbers saved BEFORE 0493 are ignored (owner, 18 Dec): every studio
--      gets its plan amount until it saves its own number again. Old rows are kept as they are (new flag, default false).
--   3  The database refuses a render over the limit (the same per-studio lock as before, so two renders at once cannot
--      pass it), also for any other insert path. Helm-wide caps (0411) stay as the outer safety net.
--   4  "Get more pictures": a studio admin sends a request to Helm (the existing HQ plan-request inbox). No payment.
--   5  HQ: per studio usage, grant extra pictures for this month (with a note, in the audit log), per-studio override.
--      Only Helm staff with Billing edit rights. Studios cannot call these.
--   Free trial: renders stay locked in the trial (0173), unchanged.

-- ---- 1) storage --------------------------------------------------------------------------------------------------

alter table public.helm_plans add column if not exists photo_renders_monthly integer;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'helm_plans_r493_renders_chk') then
    alter table public.helm_plans add constraint helm_plans_r493_renders_chk
      check (photo_renders_monthly is null or (photo_renders_monthly >= 0 and photo_renders_monthly <= 100000));
  end if;
end $$;

-- r313-0493: true once the studio saved its own number after 0493 (old rows stay false = ignored; no row is updated)
alter table public.photo_render_settings add column if not exists own_limit_set boolean not null default false;

create table if not exists public.photo_render_topups (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete restrict,
  month date not null,
  images integer not null check (images >= 1 and images <= 10000),
  note text not null check (char_length(note) >= 3 and char_length(note) <= 500),
  granted_by uuid,
  granted_at timestamptz not null default now()
);
create index if not exists photo_render_topups_org_month_idx on public.photo_render_topups(org_id, month);
alter table public.photo_render_topups enable row level security;
revoke all on public.photo_render_topups from public, anon, authenticated;

create table if not exists public.photo_render_hq_limits (
  org_id uuid primary key references public.organizations(id) on delete restrict,
  monthly_override integer check (monthly_override is null or (monthly_override >= 0 and monthly_override <= 100000)),
  note text check (note is null or char_length(note) <= 500),
  updated_by uuid,
  updated_at timestamptz not null default now()
);
alter table public.photo_render_hq_limits enable row level security;
revoke all on public.photo_render_hq_limits from public, anon, authenticated;

-- ---- 2) the rule ---------------------------------------------------------------------------------------------------

-- r313-0493: a plan's renders per month (the stored number, else the Helm default for that plan code)
create or replace function public._r493_plan_renders(p_code text, p_value integer)
returns integer language sql immutable set search_path to '' as $$
  select coalesce(p_value, case lower(coalesce(p_code, '')) when 'starter' then 30 when 'studio' then 100 when 'enterprise' then 300 else 30 end);
$$;
revoke all on function public._r493_plan_renders(text, integer) from public, anon, authenticated;

-- r313-0493: everything about one studio's render allowance this month (month as _photo_render_used counts it)
create or replace function public._r493_allowance(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_code text; v_name text; v_plan int; v_ovr int; v_top int; v_own int; v_ceiling int; v_month date := date_trunc('month', now())::date;
begin
  select hp.code, hp.name, public._r493_plan_renders(hp.code, hp.photo_renders_monthly) into v_code, v_name, v_plan
    from public.studio_subscriptions s join public.helm_plans hp on hp.id = s.plan_id where s.org_id = p_org;
  v_plan := coalesce(v_plan, public._r493_plan_renders(null, null));
  select l.monthly_override into v_ovr from public.photo_render_hq_limits l where l.org_id = p_org;
  select coalesce(sum(t.images), 0)::int into v_top from public.photo_render_topups t where t.org_id = p_org and t.month = v_month;
  select s.monthly_quota into v_own from public.photo_render_settings s where s.org_id = p_org and s.own_limit_set;
  v_ceiling := coalesce(v_ovr, v_plan) + v_top;
  return jsonb_build_object('plan_code', v_code, 'plan_name', v_name, 'plan_allowance', v_plan, 'hq_override', v_ovr,
    'topup_this_month', v_top, 'ceiling', v_ceiling, 'own_limit', v_own,
    -- the studio's own number counts only when it is below the plan amount; extra pictures from HQ are always added
    'limit', greatest(0, case when v_own < coalesce(v_ovr, v_plan) then v_own else coalesce(v_ovr, v_plan) end + v_top), 'month', v_month);
end $$;
revoke all on function public._r493_allowance(uuid) from public, anon, authenticated;
grant execute on function public._r493_allowance(uuid) to service_role;

-- r313-0493: latest body (0095) + monthly_quota is now the studio's real limit (plan / override + top-up, own number only lowers)
CREATE OR REPLACE FUNCTION public._photo_render_cfg(p_org uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- r313-0493: monthly_quota = the limit that counts (_r493_allowance); the plan parts are returned beside it
  select jsonb_build_object(
    'enabled', coalesce((select s.enabled from public.photo_render_settings s where s.org_id = p_org), true),
    'monthly_quota', (a ->> 'limit')::int,
    'hourly_limit', coalesce((select s.hourly_limit from public.photo_render_settings s where s.org_id = p_org), 20),
    'plan_allowance', (a ->> 'plan_allowance')::int, 'plan_name', a ->> 'plan_name', 'hq_override', a -> 'hq_override',
    'topup_this_month', (a ->> 'topup_this_month')::int, 'max_monthly_quota', (a ->> 'ceiling')::int, 'own_limit', a -> 'own_limit')
  from (select public._r493_allowance(p_org) as a) x;
$function$;

-- r313-0493: latest outer layer (0173 trial guard) + the studio may only set a number up to its plan limit
CREATE OR REPLACE FUNCTION public.photo_render_settings_set(p_enabled boolean, p_monthly_quota integer, p_hourly_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- trial-lockdown-0173: free trial check, then the original
-- r313-0493: the studio's own number can only lower the plan limit (plan / HQ override + this month's extra pictures);
-- a save by the studio marks its number as its own (own_limit_set), so numbers saved before 0493 are ignored
declare v_max int; v_res jsonb;
begin
  perform public._tl173_guard();
  if auth.uid() is not null and public.current_org_id() is not null and p_monthly_quota is not null
     and public.has_area('controls', 'edit') then
    v_max := (public._r493_allowance(public.current_org_id()) ->> 'ceiling')::int;
    if p_monthly_quota > v_max then
      raise exception 'Your plan includes % pictures this month. You can set a lower number, not a higher one. To get more, use Get more pictures.', v_max
        using errcode = '22023', hint = 'render_above_plan';
    end if;
  end if;
  v_res := public.photo_render_settings_set__pre0173($1, $2, $3);
  if auth.uid() is not null and public.current_org_id() is not null then
    update public.photo_render_settings set own_limit_set = true where org_id = public.current_org_id() and not own_limit_set;
    if found then v_res := public.photo_render_settings_get(); end if;
  end if;
  return v_res;
end $function$;

-- r313-0493: the database refuses a NEW render over the studio's limit on every insert path (same lock as photo_render_begin,
-- so concurrent renders queue; fires before the 0411 Helm-wide trigger so the lock order is always studio then Helm)
create or replace function public._r493_tg_render_allowance()
returns trigger language plpgsql security definer set search_path to '' as $$
declare v_lim int; v_used int;
begin
  if coalesce(current_setting('helm.render_cap', true), '') = 'off' then return NEW; end if;
  if NEW.status is distinct from 'pending' then return NEW; end if;
  perform pg_advisory_xact_lock(hashtextextended('photo_render:' || NEW.org_id::text, 0));
  v_lim := (public._r493_allowance(NEW.org_id) ->> 'limit')::int;
  v_used := public._photo_render_used(NEW.org_id);
  if v_used + coalesce(NEW.n, 1) > v_lim then
    raise exception 'Your studio has used its % photo renders for this month. Ask Helm for more pictures in Settings - Photo renders.', v_lim
      using errcode = 'P0001', hint = 'render_quota';
  end if;
  return NEW;
end $$;
revoke all on function public._r493_tg_render_allowance() from public, anon, authenticated;
drop trigger if exists zz_r0_r493_render_allowance on public.photo_render_usage;
create trigger zz_r0_r493_render_allowance before insert on public.photo_render_usage
  for each row execute function public._r493_tg_render_allowance();

-- ---- 3) Get more pictures (studio admin -> Helm HQ plan-request inbox; no payment) -----------------------------------

create or replace function public.photo_render_request_more(p_images integer default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
-- r313-0493: one open request per studio per day; reuses sales_requests + the sales_request HQ notice
declare v_org uuid := public.current_org_id(); v_uid uuid := auth.uid(); v_id uuid; v_studio text; v_name text; v_email text;
  v_cfg jsonb; v_used int; v_n int; v_msg text;
begin
  if v_uid is null or v_org is null or not public.has_area('controls', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  perform public._tl173_guard();
  v_n := coalesce(p_images, 50);
  if v_n < 1 or v_n > 10000 then raise exception 'Ask for 1 to 10000 pictures' using errcode = '22023'; end if;
  perform pg_advisory_xact_lock(hashtext('helm_render_more:' || v_org::text));
  select r.id into v_id from public.sales_requests r
   where r.org_id = v_org and r.plan_code = 'photo-renders' and r.status = 'new' and r.created_at > now() - interval '1 day'
   order by r.created_at desc limit 1;
  if v_id is not null then return jsonb_build_object('id', v_id, 'status', 'received', 'duplicate', true); end if;
  select left(coalesce(nullif(btrim(o.name), ''), 'Studio'), 160) into v_studio from public.organizations o where o.id = v_org;
  select left(coalesce(nullif(btrim(p.full_name), ''), split_part(coalesce(u.email, p.email, ''), '@', 1), 'Studio admin'), 80), lower(coalesce(u.email, p.email))
    into v_name, v_email from public.profiles p left join auth.users u on u.id = p.id where p.id = v_uid;
  if v_email is null or char_length(v_email) < 3 then raise exception 'Your account has no e-mail address' using errcode = '22023'; end if;
  v_cfg := public._photo_render_cfg(v_org); v_used := public._photo_render_used(v_org);
  v_msg := left('[Photo renders] Asks for ' || v_n || ' more pictures this month. Used ' || v_used || ' of ' || (v_cfg ->> 'monthly_quota')
    || ' (plan includes ' || (v_cfg ->> 'plan_allowance') || '). '
    || coalesce(nullif(btrim(regexp_replace(replace(coalesce(p_note, ''), E'\r', ''), '[\x01-\x09\x0b-\x1f\x7f]', ' ', 'g')), ''), ''), 1000);
  insert into public.sales_requests(org_id, created_by, source, plan_code, plan_name, billing_interval, studio_name, contact_name, contact_email, message)
    values (v_org, v_uid, 'checkout', 'photo-renders', 'Extra photo renders', 'monthly', v_studio, v_name, left(v_email, 200), v_msg)
    returning id into v_id;
  insert into public.helm_notice_outbox(kind, org_id, ref_id, payload, dedupe_key)
    values ('sales_request', v_org, v_id, jsonb_build_object('request_id', v_id), 'sales_request:' || v_id::text)
  on conflict (dedupe_key) do nothing;
  begin
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
      values (v_uid, v_email, 'sales.request', 'sales_requests', v_id::text, jsonb_build_object('source', 'photo_renders', 'images', v_n), v_org, now());
  exception when others then raise warning 'r313-0493: audit row skipped (%)', sqlstate;
  end;
  return jsonb_build_object('id', v_id, 'status', 'received', 'duplicate', false);
end $$;
revoke all on function public.photo_render_request_more(integer, text) from public, anon;
grant execute on function public.photo_render_request_more(integer, text) to authenticated, service_role;

-- ---- 4) HQ ---------------------------------------------------------------------------------------------------------

-- r313-0493: HQ write gate for render changes (Billing edit, the 0277 checks) + one audit row naming the studio
-- (callers also call _hq27_require themselves first, so every hq_ function shows its gate)
create or replace function public._r493_hq_write(p_action text, p_org uuid, p_changed jsonb)
returns void language plpgsql security definer set search_path to '' as $$
begin
  perform public._hq27_require('billing.write', true);
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    select auth.uid(), u.email, p_action, 'organizations', p_org::text, p_changed, null, now() from auth.users u where u.id = auth.uid();
end $$;
revoke all on function public._r493_hq_write(text, uuid, jsonb) from public, anon, authenticated;

create or replace function public.hq_render_studio(p_org uuid)
returns jsonb language plpgsql security definer set search_path to '' as $$
-- r313-0493: one studio's photo renders this month (numbers only)
declare a jsonb; v_month date := date_trunc('month', now())::date;
begin
  perform public._hq_gate('hq_studio_usage', p_org::text);
  if p_org is null or not exists (select 1 from public.organizations o where o.id = p_org) then return null; end if;
  a := public._r493_allowance(p_org);
  return a || jsonb_build_object('used_this_month', public._photo_render_used(p_org),
    'cost_this_month_usd', coalesce((select sum(u.cost_usd) from public.photo_render_usage u where u.org_id = p_org and u.status = 'ok'
                                      and u.created_at >= date_trunc('month', now())), 0),
    'override_note', (select l.note from public.photo_render_hq_limits l where l.org_id = p_org),
    'topups', coalesce((select jsonb_agg(jsonb_build_object('images', t.images, 'note', t.note, 'granted_at', t.granted_at,
                 'granted_by', (select u.email from auth.users u where u.id = t.granted_by)) order by t.granted_at desc)
               from public.photo_render_topups t where t.org_id = p_org and t.month = v_month), '[]'::jsonb));
end $$;
revoke all on function public.hq_render_studio(uuid) from public, anon;
grant execute on function public.hq_render_studio(uuid) to authenticated, service_role;

create or replace function public.hq_render_topup(p_org uuid, p_images integer, p_note text)
returns jsonb language plpgsql security definer set search_path to '' as $$
-- r313-0493: extra pictures for THIS month only
declare v_note text := nullif(left(btrim(regexp_replace(coalesce(p_note, ''), '[\x00-\x1f\x7f]', ' ', 'g')), 500), '');
begin
  perform public._hq27_require('billing.write', true);
  perform public._r493_hq_write('hq.render.topup', p_org, jsonb_build_object('images', p_images, 'note', v_note));
  if p_org is null or not exists (select 1 from public.organizations o where o.id = p_org) then raise exception 'studio not found' using errcode = '22023'; end if;
  if p_images is null or p_images < 1 or p_images > 10000 then raise exception 'Extra pictures: 1 to 10000' using errcode = '22023'; end if;
  if v_note is null or char_length(v_note) < 3 then raise exception 'Add a note (who asked, paid or free)' using errcode = '22023'; end if;
  insert into public.photo_render_topups(org_id, month, images, note, granted_by)
    values (p_org, date_trunc('month', now())::date, p_images, v_note, auth.uid());
  return public._r493_allowance(p_org);
end $$;
revoke all on function public.hq_render_topup(uuid, integer, text) from public, anon;
grant execute on function public.hq_render_topup(uuid, integer, text) to authenticated, service_role;

create or replace function public.hq_render_override_set(p_org uuid, p_monthly integer, p_note text)
returns jsonb language plpgsql security definer set search_path to '' as $$
-- r313-0493: per-studio pictures per month in place of the plan amount; null = back to the plan
declare v_note text := nullif(left(btrim(regexp_replace(coalesce(p_note, ''), '[\x00-\x1f\x7f]', ' ', 'g')), 500), '');
begin
  perform public._hq27_require('billing.write', true);
  perform public._r493_hq_write('hq.render.override', p_org, jsonb_build_object('monthly', p_monthly, 'note', v_note));
  if p_org is null or not exists (select 1 from public.organizations o where o.id = p_org) then raise exception 'studio not found' using errcode = '22023'; end if;
  if p_monthly is not null and (p_monthly < 0 or p_monthly > 100000) then raise exception 'Pictures per month: 0 to 100000' using errcode = '22023'; end if;
  if v_note is null or char_length(v_note) < 3 then raise exception 'Add a note (why)' using errcode = '22023'; end if;
  insert into public.photo_render_hq_limits(org_id, monthly_override, note, updated_by, updated_at)
    values (p_org, p_monthly, v_note, auth.uid(), now())
  on conflict (org_id) do update set monthly_override = excluded.monthly_override, note = excluded.note,
    updated_by = excluded.updated_by, updated_at = now();
  return public._r493_allowance(p_org);
end $$;
revoke all on function public.hq_render_override_set(uuid, integer, text) from public, anon;
grant execute on function public.hq_render_override_set(uuid, integer, text) to authenticated, service_role;

create or replace function public.hq_set_plan_renders(p_code text, p_images integer)
returns jsonb language plpgsql security definer set search_path to '' as $$
-- r313-0493: photo renders included per month in a plan (null = the Helm default for that plan)
declare v_code text := lower(btrim(coalesce(p_code, ''))); n int;
begin
  perform public._hq_wgate('hq.plan.upsert', 'helm_plans', v_code, jsonb_build_object('photo_renders_monthly', p_images));
  if p_images is not null and (p_images < 0 or p_images > 100000) then raise exception 'Photo renders per month: 0 to 100000' using errcode = '22023'; end if;
  update public.helm_plans set photo_renders_monthly = p_images, updated_at = now() where code = v_code;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'plan not found' using errcode = '22023'; end if;
  return jsonb_build_object('code', v_code, 'photo_renders_monthly', public._r493_plan_renders(v_code, p_images), 'stored', p_images);
end $$;
revoke all on function public.hq_set_plan_renders(text, integer) from public, anon;
grant execute on function public.hq_set_plan_renders(text, integer) to authenticated, service_role;

-- r313-0493: latest body + the plan's photo renders per month
CREATE OR REPLACE FUNCTION public.hq_plans()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r313-0493: + photo_renders_monthly (stored or Helm default) and photo_renders_stored
begin
  perform public._hq_gate('hq_plans');
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'code', p.code, 'name', p.name, 'price_monthly', p.price_monthly,
           'currency', p.currency, 'active', p.active, 'studios', (select count(*) from public.studio_subscriptions s where s.plan_id = p.id),
           'photo_renders_monthly', public._r493_plan_renders(p.code, p.photo_renders_monthly), 'photo_renders_stored', p.photo_renders_monthly)
           order by p.active desc, p.price_monthly, p.code) from public.helm_plans p), '[]'::jsonb);
end $function$;

-- checks (read only): every row must say true
select 'plan column for photo renders' as check_name, exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'helm_plans' and column_name = 'photo_renders_monthly') as ok
union all select 'own limit flag (old saved limits ignored)', exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'photo_render_settings' and column_name = 'own_limit_set')
union all select 'limit is checked when a render starts', exists (select 1 from pg_trigger where tgname = 'zz_r0_r493_render_allowance' and not tgisinternal)
union all select 'studios cannot add extra pictures themselves', not has_function_privilege('anon', 'public.hq_render_topup(uuid,integer,text)', 'execute')
union all select 'extra-picture tables closed to studios', not has_table_privilege('authenticated', 'public.photo_render_topups', 'insert');

commit;
