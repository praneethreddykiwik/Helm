-- APPLY-0459 (R275: Helm HQ is told about every new studio sign-up - free trial, paid plan, Google - and every first paid plan, in HQ -> Requests -> New sign-ups + the HQ bell). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste after 0458 (or anywhere after 0383 - it does not depend on 0456-0458).
-- Same content as supabase/migrations/0459_r275_hq_signup_notices.sql. The last result lists one row per check.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0459_r275_hq_signup_notices.sql - R275 (owner, 1 Dec 2026: "in the HQ page, whenever a new free-trial or paid studio signs up,
-- it should tell everything as a notification: this studio signed up at this time with this email and the required details").
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0045 (studio_subscriptions, studio_account, helm_plans), 0186 (trial_grants), 0255 (create_direct_studio audit row
--          'studio.created_direct'), 0266 (_r23_tz), 0277 + 0332 (_hq27_require), 0279 (referrals, referral_codes),
--          0283 (_r283_owner, _r283_name), 0298 (_r57_mask_email, _r57_mask_phone, hq_reveal), 0184 (_tr184_keep_tables).
--
-- What existed before: Helm HQ had NO notice for a new studio. HQ saw new studios only as a number (Overview "New studios
-- per week", hq_metrics 0272) or by opening Studios. The HQ "security notices" (0250) and the studio sign-in notices (0383)
-- are about other things; helm_notice_outbox (0244) e-mails sales only for a "Contact sales" / plan request.
--
-- In plain words:
--   1  Every new studio (free trial, a paid plan chosen at sign-up, a Google sign-up, a studio HQ activates straight away)
--      writes ONE row in the new table hq_signup_notices (kind 'signup'), from a trigger on organizations - so it works for
--      every sign-up path (create_studio, start_self_serve_trial, create_direct_studio, Google, invitations) without
--      touching any of them. The sample master studio never makes one.
--   2  When a studio's plan becomes active for the FIRST time (a free trial or a "pay now" sign-up that pays; never a renewal
--      of a paid plan that lapsed, never a restart after a pause) a second row is written (kind 'upgraded') with the plan,
--      billing and period, from a trigger on studio_subscriptions.
--   3  The details are read LIVE when HQ opens the list (city, phone and location are often filled a minute after the studio
--      is created): studio name, how it started (free trial / paid plan + name, payment still pending), sign-up time in the
--      studio's time zone and in India time, owner name, owner e-mail and studio phone MASKED (the 0298 / 0326 rule - "Show"
--      goes through hq_reveal, which checks the HQ role and writes the hq.reveal row), country / state / city, how they
--      signed up (e-mail / Google / invitation) and the referral or partner code if any, trial end date, current status.
--   4  Read / unread per HQ person (new table hq_signup_reads; "unread" is never a delete - read_at goes back to null).
--   5  HQ calls (signed-in HQ staff with "See studios" = Owner, Admin, Sales, Security, Support; Viewer and every studio
--      person are refused by _hq27_require): hq_signup_feed, hq_signup_unread, hq_signup_mark, hq_signup_mark_all.
--      Studios can never read either table (RLS on, no policy, no grants).
--   6  The last 30 days of studios are written once as 'signup' rows (dated at the studio's creation) so the list is not
--      empty on day one. Nothing is e-mailed (no outbox row) - an HQ e-mail is an owner decision for later.
--   7  Trial retention (0184, off): hq_signup_notices is a KEPT table (HQ record, like hq_security_notices).
-- ZERO DATA LOSS: 2 new tables, 2 new triggers, new functions; one exact-text edit of _tr184_keep_tables (adds a name to the
-- list, STOPS with a notice if the text is not the expected one). No existing row, column, table or policy is changed or
-- deleted. Triggers never block a sign-up or an activation (every error becomes a WARNING).
-- ROLLBACK (manual, only if ever needed): drop trigger zz_r459_hq_signup on public.organizations;
--   drop trigger zz_r459_hq_upgrade on public.studio_subscriptions; the two tables and the functions can stay (unused).

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.organizations') is null or to_regclass('public.studio_subscriptions') is null
     or to_regclass('public.studio_account') is null or to_regclass('public.helm_plans') is null then
    raise exception 'STOP 0459: 0045 (studios, subscriptions, plans) is not applied'; end if;
  if to_regclass('public.trial_grants') is null then raise exception 'STOP 0459: 0186 (trial_grants) is not applied'; end if;
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0459: 0277 / 0332 (_hq27_require) is not applied'; end if;
  if to_regprocedure('public._r57_mask_email(text)') is null or to_regprocedure('public._r57_mask_phone(text)') is null
     or to_regprocedure('public.hq_reveal(text,text,text)') is null then
    raise exception 'STOP 0459: 0298 (HQ masking / hq_reveal) is not applied'; end if;
  if to_regprocedure('public._r283_owner(uuid)') is null or to_regprocedure('public._r283_name(uuid)') is null then
    raise exception 'STOP 0459: 0283 (studio owner helpers) is not applied'; end if;
  if to_regprocedure('public._r23_tz(uuid)') is null then raise exception 'STOP 0459: 0266 (_r23_tz) is not applied'; end if;
  if to_regclass('public.referrals') is null or to_regclass('public.referral_codes') is null then
    raise exception 'STOP 0459: 0279 (referrals) is not applied'; end if;
  if to_regprocedure('public._studio_payment_pending(uuid)') is null then raise exception 'STOP 0459: 0159 (_studio_payment_pending) is not applied'; end if;
end $$;

-- ---- 1) tables (HQ only: RLS on, no policies, no API grants) ----------------------------------------------------------------------
create table if not exists public.hq_signup_notices (
  id          uuid        primary key default gen_random_uuid(),
  kind        text        not null check (kind in ('signup', 'upgraded')),
  org_id      uuid        not null,
  created_at  timestamptz not null default now(),
  detail      jsonb       not null default '{}'::jsonb check (jsonb_typeof(detail) = 'object'),
  dedupe_key  text        not null check (char_length(dedupe_key) <= 120)
);
create unique index if not exists hq_signup_notices_dedupe on public.hq_signup_notices (dedupe_key);
create index if not exists hq_signup_notices_at on public.hq_signup_notices (created_at desc);
create index if not exists hq_signup_notices_org on public.hq_signup_notices (org_id);

create table if not exists public.hq_signup_reads (
  notice_id   uuid        not null references public.hq_signup_notices(id),
  user_id     uuid        not null,
  read_at     timestamptz,
  updated_at  timestamptz not null default now(),
  primary key (notice_id, user_id)
);
create index if not exists hq_signup_reads_user on public.hq_signup_reads (user_id);

do $$
declare t text; r text;
begin
  foreach t in array array['hq_signup_notices', 'hq_signup_reads'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public', t);
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on table public.%I from %I', t, r); end if;
    end loop;
  end loop;
end $$;

-- ---- 2) writers (server only) ---------------------------------------------------------------------------------------------------
-- one notice; never twice for the same key; never for the sample master studio
create or replace function public._r459_add(p_org uuid, p_kind text, p_detail jsonb, p_key text, p_at timestamptz default null)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r275-0459
declare v_id uuid;
begin
  if p_org is null or p_kind not in ('signup', 'upgraded') or p_key is null then return false; end if;
  if exists (select 1 from public.organizations o where o.id = p_org and coalesce(o.is_sample_master, false)) then return false; end if;
  insert into public.hq_signup_notices(kind, org_id, created_at, detail, dedupe_key)
    values (p_kind, p_org, coalesce(p_at, now()), coalesce(p_detail, '{}'::jsonb), p_key)
  on conflict (dedupe_key) do nothing
  returning id into v_id;
  return v_id is not null;
end $$;

-- a new studio (every sign-up path ends in an organizations insert)
create or replace function public._r459_tg_org_signup()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r275-0459: never blocks the sign-up
begin
  begin
    perform public._r459_add(new.id, 'signup', jsonb_build_object('source', 'trigger'), 'signup:' || new.id::text, now());
  exception when others then raise warning 'r275-0459: HQ sign-up notice skipped (%)', sqlstate;
  end;
  return null;
end $$;

-- the first time a studio's plan becomes active (from a free trial / a trial that ended unpaid / a "pay now" sign-up / no row)
create or replace function public._r459_tg_sub_upgrade()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r275-0459: never blocks the activation
declare v_from text; v_plan text; v_code text;
begin
  begin
    if new.status is distinct from 'active' then return null; end if;
    if tg_op = 'UPDATE' then
      if old.status = 'active' or old.status = 'suspended' then return null; end if;   -- already paid / a restart after a pause
      if old.current_period_end is not null then return null; end if;                  -- a paid plan that lapsed and renews
    end if;
    v_from := case
      when exists (select 1 from public.trial_grants g where g.org_id = new.org_id)
           or (tg_op = 'UPDATE' and (old.trial_source is not null or old.trial_ends_at is not null)) then 'free_trial'
      when exists (select 1 from public.audit_log a where a.org_id = new.org_id and a.action = 'studio.created_direct') then 'direct_signup'
      else 'no_plan' end;
    select hp.name, hp.code into v_plan, v_code from public.helm_plans hp where hp.id = new.plan_id;
    perform public._r459_add(new.org_id, 'upgraded',
      jsonb_build_object('from', v_from, 'from_status', case when tg_op = 'UPDATE' then old.status end, 'plan', v_plan, 'plan_code', v_code,
                         'interval', new.billing_interval, 'period_start', new.current_period_start, 'period_end', new.current_period_end),
      'upgraded:' || new.org_id::text, now());
  exception when others then raise warning 'r275-0459: HQ upgrade notice skipped (%)', sqlstate;
  end;
  return null;
end $$;

drop trigger if exists zz_r459_hq_signup on public.organizations;
create trigger zz_r459_hq_signup after insert on public.organizations
  for each row execute function public._r459_tg_org_signup();
drop trigger if exists zz_r459_hq_upgrade on public.studio_subscriptions;
create trigger zz_r459_hq_upgrade after insert or update of status on public.studio_subscriptions
  for each row execute function public._r459_tg_sub_upgrade();

-- ---- 3) one row as HQ sees it (masked; details read live) -------------------------------------------------------------------------
create or replace function public._r459_row(n public.hq_signup_notices, p_uid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r275-0459
declare o public.organizations; s public.studio_subscriptions; a public.studio_account; v_owner uuid; v_tz text;
  v_email text; v_type text; v_plan text; v_plan_code text; v_iv text; v_dir jsonb; v_method text; v_ref jsonb; v_trial date;
  v_read timestamptz; v_status text; v_pending boolean := false;
begin
  select * into o from public.organizations x where x.id = n.org_id;
  select r.read_at into v_read from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = p_uid;
  if o.id is null then
    return jsonb_build_object('id', n.id, 'kind', n.kind, 'at', n.created_at, 'org_id', n.org_id, 'studio_exists', false,
                              'read', v_read is not null, 'detail', n.detail);
  end if;
  select * into s from public.studio_subscriptions x where x.org_id = o.id;
  select * into a from public.studio_account x where x.org_id = o.id;
  v_owner := coalesce(public._r283_owner(o.id), o.created_by);
  v_tz := public._r23_tz(o.id);
  select coalesce(u.email::text, p.email) into v_email
    from public.profiles p full join auth.users u on u.id = p.id where coalesce(p.id, u.id) = v_owner limit 1;
  -- how the studio started
  select x.changed into v_dir from public.audit_log x where x.org_id = o.id and x.action = 'studio.created_direct' order by x.at limit 1;
  if exists (select 1 from public.trial_grants g where g.org_id = o.id) then v_type := 'free_trial';
  elsif v_dir is not null then v_type := 'paid'; v_plan_code := nullif(v_dir ->> 'plan', ''); v_iv := v_dir ->> 'interval';
  elsif s.status = 'trial' then v_type := 'free_trial';
  elsif s.status = 'active' then v_type := 'paid';
  else v_type := 'not_chosen'; end if;
  if v_type = 'paid' and v_plan_code is null then
    select hp.code, hp.name into v_plan_code, v_plan from public.helm_plans hp where hp.id = s.plan_id; v_iv := coalesce(v_iv, s.billing_interval);
  elsif v_plan_code is not null then
    select hp.name into v_plan from public.helm_plans hp where hp.code = v_plan_code limit 1;
  end if;
  begin v_pending := coalesce(public._studio_payment_pending(o.id), false); exception when others then v_pending := false; end;
  v_status := case when s.org_id is null then 'none' else coalesce(s.status, 'none') end;
  -- trial end: the studio's own calendar day
  if v_type = 'free_trial' or s.status = 'trial' then
    v_trial := coalesce((o.trial_ends_at at time zone v_tz)::date, s.trial_ends_at);
  end if;
  -- e-mail / Google / invitation
  v_method := case
    when exists (select 1 from auth.identities i where i.user_id = v_owner and i.provider = 'google') then 'google'
    when exists (select 1 from public.invitations i where i.accepted_by = v_owner) then 'invite'
    else 'email' end;
  select jsonb_build_object('code', r.code, 'via', r.via, 'kind', c.kind, 'partner', c.partner_name) into v_ref
    from public.referrals r left join public.referral_codes c on c.code = r.code
   where r.referred_org = o.id order by r.created_at limit 1;
  -- (studio_account.referral_code is the studio's OWN code to share; referred_by = who sent them)
  if v_ref is null and nullif(btrim(coalesce(a.referred_by, '')), '') is not null then
    v_ref := jsonb_build_object('code', left(btrim(a.referred_by), 60), 'via', 'typed');
  end if;
  return jsonb_build_object(
    'id', n.id, 'kind', n.kind, 'at', n.created_at, 'read', v_read is not null, 'org_id', o.id, 'studio_exists', true,
    'studio', o.name, 'slug', o.slug,
    'signup_at', o.created_at, 'tz', v_tz,
    'signup_local', to_char(o.created_at at time zone v_tz, 'YYYY-MM-DD HH24:MI'),
    'signup_ist', to_char(o.created_at at time zone 'Asia/Kolkata', 'YYYY-MM-DD HH24:MI'),
    'plan_type', v_type, 'plan_code', v_plan_code, 'plan_name', coalesce(v_plan, v_plan_code), 'interval', v_iv,
    'payment_pending', v_pending, 'status', v_status, 'trial_ends_on', v_trial,
    'owner_user_id', v_owner, 'owner_name', case when v_owner is null then null else public._r283_name(v_owner) end,
    'owner_email', public._r57_mask_email(v_email),
    'phone', public._r57_mask_phone(nullif(btrim(coalesce(a.primary_contact_phone, '')), '')),
    'country', coalesce(nullif(a.country, ''), nullif(o.country, '')), 'state', nullif(a.state, ''),
    'city', coalesce(nullif(a.city, ''), nullif(o.brand -> 'billing' ->> 'city', '')),
    'method', v_method, 'referral', v_ref,
    'detail', n.detail, 'masked', true);
end $$;

-- ---- 4) HQ calls (signed-in HQ staff with "See studios"; the role is checked first) -----------------------------------------------
create or replace function public._r459_unread(p_uid uuid)
returns integer language sql stable security definer set search_path = '' as $$
  -- r275-0459: the last 90 days, not marked read by this HQ person
  select count(*)::int from public.hq_signup_notices n
   where n.created_at > now() - interval '90 days'
     and not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = p_uid and r.read_at is not null);
$$;

create or replace function public.hq_signup_feed(p_show text default 'all', p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r275-0459: HQ -> Requests -> New sign-ups (newest first). p_show: all | unread | signup | upgraded
declare v_uid uuid := auth.uid(); v_show text := lower(btrim(coalesce(p_show, 'all')));
  v_lim int := greatest(1, least(coalesce(p_limit, 50), 200)); v_off int := greatest(0, least(coalesce(p_offset, 0), 100000)); v_total int; v_rows jsonb;
begin
  perform public._hq27_require('studios.read', false);
  if v_show not in ('all', 'unread', 'signup', 'upgraded') then raise exception 'show must be all, unread, signup or upgraded' using errcode = '22023'; end if;
  select count(*) into v_total from public.hq_signup_notices n
   where (v_show in ('all', 'unread') or n.kind = v_show)
     and (v_show <> 'unread' or not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = v_uid and r.read_at is not null));
  select coalesce(jsonb_agg(public._r459_row(z, v_uid) order by z.created_at desc, z.id), '[]'::jsonb) into v_rows from (
    select n.* from public.hq_signup_notices n
     where (v_show in ('all', 'unread') or n.kind = v_show)
       and (v_show <> 'unread' or not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = v_uid and r.read_at is not null))
     order by n.created_at desc, n.id limit v_lim offset v_off) z;
  if v_off = 0 then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
      select v_uid, u.email, 'hq.view', 'hq_signups', v_show, null, now() from auth.users u where u.id = v_uid;
  end if;
  return jsonb_build_object('unread', public._r459_unread(v_uid), 'total', v_total, 'limit', v_lim, 'offset', v_off, 'rows', v_rows);
end $$;

create or replace function public.hq_signup_unread()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r275-0459: the HQ bell count (the page asks only while someone is using it)
declare v_uid uuid := auth.uid();
begin
  perform public._hq27_require('studios.read', false);
  return jsonb_build_object('unread', public._r459_unread(v_uid),
    'latest_at', (select max(n.created_at) from public.hq_signup_notices n));
end $$;

create or replace function public.hq_signup_mark(p_ids uuid[], p_read boolean default true)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r275-0459: read / unread for ME only (never deletes anything: unread = read_at back to null)
declare v_uid uuid := auth.uid(); n int;
begin
  perform public._hq27_require('studios.read', false);
  if p_ids is null or cardinality(p_ids) = 0 then return jsonb_build_object('changed', 0, 'unread', public._r459_unread(v_uid)); end if;
  if cardinality(p_ids) > 200 then raise exception 'at most 200 at a time' using errcode = '22023'; end if;
  insert into public.hq_signup_reads(notice_id, user_id, read_at, updated_at)
    select distinct n.id, v_uid, case when coalesce(p_read, true) then now() end, now()
      from public.hq_signup_notices n where n.id = any (p_ids)
  on conflict (notice_id, user_id) do update
    set read_at = case when coalesce(p_read, true) then coalesce(public.hq_signup_reads.read_at, now()) end, updated_at = now();
  get diagnostics n = row_count;
  return jsonb_build_object('changed', n, 'unread', public._r459_unread(v_uid));
end $$;

create or replace function public.hq_signup_mark_all()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r275-0459: every unread sign-up notice of the last 90 days -> read (for ME only)
declare v_uid uuid := auth.uid(); n int;
begin
  perform public._hq27_require('studios.read', false);
  insert into public.hq_signup_reads(notice_id, user_id, read_at, updated_at)
    select x.id, v_uid, now(), now() from public.hq_signup_notices x
     where x.created_at > now() - interval '90 days'
       and not exists (select 1 from public.hq_signup_reads r where r.notice_id = x.id and r.user_id = v_uid and r.read_at is not null)
  on conflict (notice_id, user_id) do update set read_at = now(), updated_at = now() where public.hq_signup_reads.read_at is null;
  get diagnostics n = row_count;
  return jsonb_build_object('changed', n, 'unread', public._r459_unread(v_uid));
end $$;

-- ---- 5) trial retention (0184): the HQ record is KEPT, never purged with a trial studio's data (exact-text edit) ---------------------
do $$ declare v_def text; begin
  if to_regprocedure('public._tr184_keep_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
    if position('''hq_signup_notices''' in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, '''hq_security_notices''', ''))) / length('''hq_security_notices''') <> 1 then
        raise notice '0459: _tr184_keep_tables has an unexpected body - left unchanged';
      else execute replace(v_def, '''hq_security_notices''', '''hq_security_notices'', ''hq_signup_notices'''); end if;
    end if;
  end if;
end $$;

-- ---- 6) the last 30 days once (dated at the studio's creation; never twice - same key as the trigger) -----------------------------
do $$ begin
  insert into public.hq_signup_notices(kind, org_id, created_at, detail, dedupe_key)
    select 'signup', o.id, o.created_at, jsonb_build_object('source', 'backfill_0459'), 'signup:' || o.id::text
      from public.organizations o
     where o.created_at > now() - interval '30 days' and not coalesce(o.is_sample_master, false)
  on conflict (dedupe_key) do nothing;
end $$;

-- ---- 7) grants: the four HQ calls for signed-in people (the HQ role is checked inside); everything else server only -----------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r459_add(uuid,text,jsonb,text,timestamp with time zone)', 'public._r459_tg_org_signup()',
                           'public._r459_tg_sub_upgrade()', 'public._r459_row(public.hq_signup_notices,uuid)', 'public._r459_unread(uuid)',
                           'public.hq_signup_feed(text,integer,integer)', 'public.hq_signup_unread()', 'public.hq_signup_mark(uuid[],boolean)',
                           'public.hq_signup_mark_all()'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    foreach f in array array['public.hq_signup_feed(text,integer,integer)', 'public.hq_signup_unread()', 'public.hq_signup_mark(uuid[],boolean)',
                             'public.hq_signup_mark_all()'] loop
      execute 'grant execute on function ' || f || ' to authenticated';
    end loop;
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (459, '0459_r275_hq_signup_notices') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the two HQ tables exist, RLS on, closed to the app', to_regclass('public.hq_signup_notices') is not null and to_regclass('public.hq_signup_reads') is not null
      and (select bool_and(c2.relrowsecurity) from pg_class c2 where c2.oid in ('public.hq_signup_notices'::regclass, 'public.hq_signup_reads'::regclass))
      and not has_table_privilege('authenticated', 'public.hq_signup_notices', 'select') and not has_table_privilege('anon', 'public.hq_signup_notices', 'select')
      and not has_table_privilege('authenticated', 'public.hq_signup_reads', 'select')),
  ('02 a new studio writes a sign-up notice', exists (select 1 from pg_trigger where tgname = 'zz_r459_hq_signup' and tgrelid = 'public.organizations'::regclass and not tgisinternal)),
  ('03 a first paid plan writes an upgraded notice', exists (select 1 from pg_trigger where tgname = 'zz_r459_hq_upgrade' and tgrelid = 'public.studio_subscriptions'::regclass and not tgisinternal)),
  ('04 the four HQ calls: signed-in yes (HQ role checked inside), anon no', has_function_privilege('authenticated', 'public.hq_signup_feed(text,integer,integer)', 'execute')
      and has_function_privilege('authenticated', 'public.hq_signup_unread()', 'execute') and has_function_privilege('authenticated', 'public.hq_signup_mark(uuid[],boolean)', 'execute')
      and has_function_privilege('authenticated', 'public.hq_signup_mark_all()', 'execute')
      and not has_function_privilege('anon', 'public.hq_signup_feed(text,integer,integer)', 'execute') and not has_function_privilege('anon', 'public.hq_signup_unread()', 'execute')),
  ('05 helpers server only', not has_function_privilege('authenticated', 'public._r459_row(public.hq_signup_notices,uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public._r459_add(uuid,text,jsonb,text,timestamp with time zone)', 'execute')
      and not has_function_privilege('anon', 'public._r459_unread(uuid)', 'execute')),
  ('06 the feed checks the HQ role (See studios) and masks e-mail + phone', position('_hq27_require(''studios.read''' in pg_get_functiondef('public.hq_signup_feed(text,integer,integer)'::regprocedure)) > 0
      and position('_r57_mask_email' in pg_get_functiondef('public._r459_row(public.hq_signup_notices,uuid)'::regprocedure)) > 0
      and position('_r57_mask_phone' in pg_get_functiondef('public._r459_row(public.hq_signup_notices,uuid)'::regprocedure)) > 0),
  ('07 trial retention keeps the HQ record', 'hq_signup_notices' = any (public._tr184_keep_tables())),
  ('08 one notice per studio (no duplicates)', not exists (select 1 from public.hq_signup_notices group by dedupe_key having count(*) > 1))
) c("check", ok);
commit;
