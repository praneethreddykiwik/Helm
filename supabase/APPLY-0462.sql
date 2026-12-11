-- APPLY-0462 (R282: Helm HQ - the bell names each new studio (free trial or paid plan) and checks about once a minute while HQ is open; Overview -> Today: new sign-ups, trials ending within 3 days, free-trial deletions due within 7 days; one search box for studios by name, link, city or e-mail).
-- Safe to run twice. It stops before changing anything if something it needs is missing. Needs 0459 (HQ sign-up notices) FIRST, then 0277 / 0332 (HQ roles) and 0330. Run after APPLY-0459 and APPLY-0461.
-- It deletes nothing, changes no table and sends no e-mail: three new read-only HQ functions and one helper. Same content as supabase/migrations/0462_r282_hq_today_and_find.sql. The last result lists one row per check.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0462_r282_hq_today_and_find.sql - R282 (owner, 9 Dec 2026: "HQ should get a notification when a new studio, trial or paid, joins";
-- "everything should be visible in HQ; it should not be complex; easy to navigate; searching should be easy").
-- Forward-only, additive, safe to run twice. ASCII only. No doubled quotes and no empty-string literal except the usual
-- set search_path = '' of every definer function (the owner pastes the APPLY file into the Supabase editor, which once
-- misread doubled quotes inside a string).
-- REQUIRES 0459 (hq_signup_notices, _r459_row, _r459_unread), 0277 + 0332 (_hq27_require), 0330 (_r330_no_sub),
--          0166 (organizations.is_sample_master). 0184 (free-trial retention) is optional: without it the "deletions soon"
--          part of hq_today_panel is simply null.
--
-- What existed before: the HQ bell (0459) knew only HOW MANY sign-ups were unread, so the page could say "a new studio signed
-- up" but not which one, and it asked only while someone was clicking around. Overview "Needs attention" (hq_metrics, 0272)
-- listed requests, past due, trials ending within 7 days and quiet paying studios, but not new sign-ups or the free-trial
-- deletions that are coming up (0461 lists those on their own page). The top search (hq_studios) matched a studio by name,
-- link or e-mail, not by city or country, and did not say why a studio matched.
--
-- In plain words - three new READ-ONLY HQ calls (HQ staff with "See studios": Owner, Admin, Sales, Security, Support; Viewer,
-- studio people and anon are refused by _hq27_require, two-step included):
--   1  hq_signup_pulse(p_since)  the bell, asked about once a minute while HQ is open on screen: the unread count, the time of the
--      newest notice, and the notices that came in AFTER p_since and are unread for me (at most 5): studio name, free trial or
--      paid plan, when. Only the studio name - no e-mail, phone or place. Nothing is written (no hq.view row: it is a counter,
--      like hq_signup_unread).
--   2  hq_today_panel()  the "Today" part of Overview: new sign-ups (unread for me, last 24 hours, last 7 days, the newest 5 unread with
--      name + free trial / paid plan), free trials that end within 3 days, and free-trial deletions due within 7 days (+ how many
--      are on hold or did not finish). Studio names and dates only. One hq.view row per call, like hq_overview.
--   3  hq_find(p_q, p_limit)  the top search box: studios by name, link, city / state / country, or (3+ characters) the owner or
--      contact e-mail - says WHY each one matched, never returns the e-mail itself. One hq.view row per search, like hq_studios.
-- ZERO DATA LOSS: new functions only (create or replace). No table, column, row, policy, trigger or grant of another object
-- changes. No drop, no truncate, no delete, no update. Nothing is e-mailed.
-- ROLLBACK (manual, only if ever needed): revoke execute on hq_signup_pulse, hq_today_panel and hq_find from authenticated.

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.hq_signup_notices') is null or to_regclass('public.hq_signup_reads') is null
     or to_regprocedure('public._r459_row(public.hq_signup_notices,uuid)') is null or to_regprocedure('public._r459_unread(uuid)') is null then
    raise exception 'STOP 0462: 0459 (HQ sign-up notices) is not applied - paste APPLY-0459 first'; end if;
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0462: 0277 / 0332 (_hq27_require) is not applied'; end if;
  if to_regprocedure('public._r330_no_sub(text,text,date)') is null then raise exception 'STOP 0462: 0330 (_r330_no_sub) is not applied'; end if;
  if not exists (select 1 from pg_attribute a where a.attrelid = 'public.organizations'::regclass and a.attname = 'is_sample_master' and not a.attisdropped) then
    raise exception 'STOP 0462: 0166 (organizations.is_sample_master) is not applied'; end if;
  if to_regclass('public.audit_log') is null then raise exception 'STOP 0462: audit_log is missing'; end if;
end $$;

-- ---- 1) one sign-up notice, short: name + free trial / paid plan + when (server only) ---------------------------------------------------
create or replace function public._r462_brief(n public.hq_signup_notices, p_uid uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r282-0462: the 0459 row cut down to what a toast / the Today list needs (no e-mail, phone or place)
declare r jsonb;
begin
  r := public._r459_row(n, p_uid);
  return jsonb_build_object('id', n.id, 'kind', n.kind, 'org_id', n.org_id, 'at', n.created_at,
    'studio', r ->> 'studio', 'studio_exists', coalesce((r ->> 'studio_exists')::boolean, false),
    'plan_type', case when n.kind = 'upgraded' then 'paid' else r ->> 'plan_type' end,
    'read', coalesce((r ->> 'read')::boolean, false));
end $$;

-- ---- 2) the bell: unread count + the unread notices newer than p_since (at most 5) ------------------------------------------------------
create or replace function public.hq_signup_pulse(p_since timestamptz default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r282-0462: asked about once a minute while HQ is on screen. p_since = the newest notice time this page already knows
-- (null on the first call = no list, only the count). Never looks back more than one day.
declare v_uid uuid := auth.uid(); v_since timestamptz; v_new int; v_rows jsonb;
begin
  perform public._hq27_require('studios.read', false);
  v_since := greatest(coalesce(p_since, now()), now() - interval '1 day');
  select count(*)::int into v_new from public.hq_signup_notices n
   where n.created_at > v_since
     and not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = v_uid and r.read_at is not null);
  select coalesce(jsonb_agg(public._r462_brief(z, v_uid) order by z.created_at desc, z.id), '[]'::jsonb) into v_rows from (
    select n.* from public.hq_signup_notices n
     where n.created_at > v_since
       and not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = v_uid and r.read_at is not null)
     order by n.created_at desc, n.id limit 5) z;
  return jsonb_build_object('unread', public._r459_unread(v_uid),
    'latest_at', (select max(n.created_at) from public.hq_signup_notices n),
    'new_count', v_new, 'recent', v_rows, 'now', now());
end $$;

-- ---- 3) Overview -> Today: new sign-ups, trials ending within 3 days, deletions due within 7 days ---------------------------------------
create or replace function public.hq_today_panel()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r282-0462: read only. Studio names and dates only.
declare v_uid uuid := auth.uid(); v_today date := (now() at time zone 'Asia/Kolkata')::date;
  v_sign jsonb; v_trials jsonb; v_del jsonb := null; v_on boolean;
begin
  perform public._hq27_require('studios.read', false);
  -- new sign-ups (0459)
  select jsonb_build_object(
      'unread', public._r459_unread(v_uid),
      'day', (select count(*) from public.hq_signup_notices n where n.kind = 'signup' and n.created_at > now() - interval '24 hours'),
      'week', (select count(*) from public.hq_signup_notices n where n.kind = 'signup' and n.created_at > now() - interval '7 days'),
      'paid_week', (select count(*) from public.hq_signup_notices n where n.kind = 'upgraded' and n.created_at > now() - interval '7 days'),
      'recent', (select coalesce(jsonb_agg(public._r462_brief(z, v_uid) order by z.created_at desc, z.id), '[]'::jsonb) from (
                   select n.* from public.hq_signup_notices n
                    where n.created_at > now() - interval '7 days'
                      and not exists (select 1 from public.hq_signup_reads r where r.notice_id = n.id and r.user_id = v_uid and r.read_at is not null)
                    order by n.created_at desc, n.id limit 5) z))
    into v_sign;
  -- free trials that end within 3 days (still on the trial)
  select jsonb_build_object('count', count(*),
      'rows', coalesce(jsonb_agg(jsonb_build_object('org_id', x.id, 'studio', x.name, 'ends_at', x.trial_ends_at, 'timezone', x.timezone)
                                 order by x.trial_ends_at, x.name) filter (where x.rn <= 10), '[]'::jsonb))
    into v_trials
    from (select o.id, o.name, o.trial_ends_at, o.timezone, row_number() over (order by o.trial_ends_at, o.name) as rn
            from public.organizations o join public.studio_subscriptions s on s.org_id = o.id
           where s.status = 'trial' and not o.is_sample_master
             and o.trial_ends_at > now() and o.trial_ends_at <= now() + interval '3 days') x;
  -- free-trial deletions due within 7 days (0184; optional)
  if to_regclass('public.trial_retention_schedule') is not null and to_regclass('public.helm_trial_retention') is not null then
    select h.delete_enabled into v_on from public.helm_trial_retention h limit 1;
    select jsonb_build_object('enabled', coalesce(v_on, false),
        'soon_count', count(*) filter (where t.status = 'scheduled' and t.delete_on <= v_today + 7),
        'held', count(*) filter (where t.status = 'held'),
        'failed', count(*) filter (where t.status = 'failed'),
        'soon', coalesce((select jsonb_agg(jsonb_build_object('org_id', y.org_id, 'studio', y.name, 'delete_on', y.delete_on,
                                                              'days_left', y.delete_on - v_today) order by y.delete_on, y.name)
                            from (select t2.org_id, o2.name, t2.delete_on from public.trial_retention_schedule t2
                                    left join public.organizations o2 on o2.id = t2.org_id
                                   where t2.status = 'scheduled' and t2.delete_on <= v_today + 7
                                   order by t2.delete_on, o2.name limit 10) y), '[]'::jsonb))
      into v_del from public.trial_retention_schedule t;
  end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
    select v_uid, u.email, 'hq.view', 'hq_today_panel', null, null, now() from auth.users u where u.id = v_uid;
  return jsonb_build_object('signups', v_sign, 'trials_3d', v_trials, 'deletions', v_del, 'today', v_today);
end $$;

-- ---- 4) the top search: name, link, place, e-mail (3+ characters) - says why it matched, never returns an e-mail --------------------
create or replace function public.hq_find(p_q text, p_limit integer default 8)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r282-0462: read only
declare v_uid uuid := auth.uid(); v_q text := lower(btrim(coalesce(p_q, chr(32))));
  v_lim int := greatest(1, least(coalesce(p_limit, 8), 20)); v_total int; v_rows jsonb;
begin
  perform public._hq27_require('studios.read', false);
  if char_length(v_q) > 80 then v_q := left(v_q, 80); end if;
  if char_length(v_q) < 2 then return jsonb_build_object('total', 0, 'rows', '[]'::jsonb); end if;
  with m as (
    select o.id, o.name, o.slug, o.created_at,
           coalesce(a.city, o.brand -> 'billing' ->> 'city') as city, a.state, coalesce(a.country, o.country) as country,
           case when s.org_id is null or public._r330_no_sub(s.status, s.prev_status, s.current_period_end) then 'none'
                else coalesce(s.status, 'none') end as status,
           case when lower(coalesce(o.name, chr(32))) = v_q or lower(coalesce(o.slug, chr(32))) = v_q then 0
                when strpos(lower(coalesce(o.name, chr(32))), v_q) = 1 or strpos(lower(coalesce(o.slug, chr(32))), v_q) = 1 then 1
                else 2 end as rk,
           case when strpos(lower(coalesce(o.name, chr(32))), v_q) > 0 then 'name'
                when strpos(lower(coalesce(o.slug, chr(32))), v_q) > 0 then 'link'
                when strpos(lower(concat_ws(chr(32), a.city, a.state, a.country, o.country, o.brand -> 'billing' ->> 'city')), v_q) > 0 then 'place'
                when char_length(v_q) >= 3 and (strpos(lower(coalesce(cu.email::text, chr(32))), v_q) > 0
                                                or strpos(lower(coalesce(a.primary_contact_email, chr(32))), v_q) > 0) then 'email'
           end as why
      from public.organizations o
      left join public.studio_account a on a.org_id = o.id
      left join public.studio_subscriptions s on s.org_id = o.id
      left join auth.users cu on cu.id = o.created_by
     where not o.is_sample_master)
  select count(*)::int,
         coalesce(jsonb_agg(jsonb_build_object('org_id', m.id, 'name', m.name, 'slug', m.slug, 'status', m.status, 'city', m.city,
                                               'state', m.state, 'country', m.country, 'why', m.why, 'created_at', m.created_at)
                            order by m.rk, m.created_at desc, m.id) filter (where m.n <= v_lim), '[]'::jsonb)
    into v_total, v_rows
    from (select m.*, row_number() over (order by m.rk, m.created_at desc, m.id) as n from m where m.why is not null) m;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
    select v_uid, u.email, 'hq.view', 'hq_find', left(v_q, 80), null, now() from auth.users u where u.id = v_uid;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end $$;

-- ---- 5) grants: the three HQ calls for signed-in people (the HQ role is checked inside); the helper server only ---------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r462_brief(public.hq_signup_notices,uuid)', 'public.hq_signup_pulse(timestamp with time zone)',
                           'public.hq_today_panel()', 'public.hq_find(text,integer)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    foreach f in array array['public.hq_signup_pulse(timestamp with time zone)', 'public.hq_today_panel()', 'public.hq_find(text,integer)'] loop
      execute 'grant execute on function ' || f || ' to authenticated';
    end loop;
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (462, '0462_r282_hq_today_and_find') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the three HQ calls exist: signed-in yes (HQ role checked inside), anon no',
      has_function_privilege('authenticated', 'public.hq_signup_pulse(timestamp with time zone)', 'execute')
      and has_function_privilege('authenticated', 'public.hq_today_panel()', 'execute')
      and has_function_privilege('authenticated', 'public.hq_find(text,integer)', 'execute')
      and not has_function_privilege('anon', 'public.hq_signup_pulse(timestamp with time zone)', 'execute')
      and not has_function_privilege('anon', 'public.hq_today_panel()', 'execute')
      and not has_function_privilege('anon', 'public.hq_find(text,integer)', 'execute')),
  ('02 the helper is server only', not has_function_privilege('authenticated', 'public._r462_brief(public.hq_signup_notices,uuid)', 'execute')
      and not has_function_privilege('anon', 'public._r462_brief(public.hq_signup_notices,uuid)', 'execute')),
  ('03 each call checks the HQ role (See studios) first', (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname in ('hq_signup_pulse', 'hq_today_panel', 'hq_find') and p.prosecdef
        and position('perform public._hq27_require(' in p.prosrc) > 0 and position('studios.read' in p.prosrc) > 0) = 3),
  ('04 no delete, truncate or update in the new functions', not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.proname in ('hq_signup_pulse', 'hq_today_panel', 'hq_find', '_r462_brief')
        and p.prosrc ~* '\mdelete\s+from\M|\mtruncate\M|\mupdate\s+public[.]')),
  ('05 the sign-up tables stay closed to the app', not exists (select 1 from unnest(array['public.hq_signup_notices', 'public.hq_signup_reads']) t
      where has_table_privilege('authenticated', t, 'select,insert,update,delete') or has_table_privilege('anon', t, 'select,insert,update,delete'))),
  ('06 the 0459 bell calls are still there (older pages keep working)', has_function_privilege('authenticated', 'public.hq_signup_unread()', 'execute')
      and has_function_privilege('authenticated', 'public.hq_signup_feed(text,integer,integer)', 'execute'))
) c("check", ok);
commit;
