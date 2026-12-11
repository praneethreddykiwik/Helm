-- APPLY-0467 (R284: the per-role user manual - watermark, no print, short trial manual, reading log + limit - HIDDEN until HQ turns it on). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste after 0459 (it does not depend on 0460-0466).
-- Same content as supabase/migrations/0467_r284_role_manual.sql. The last result lists one row per check - every ok must be true.
-- Nothing is shown to any studio by this paste: the manual switch stays OFF until HQ - Settings - User manual turns it on.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0467_r284_role_manual.sql - R284 (owner decisions 10 Dec 2026: a short, generic, plain-words manual per role - watermark, no print /
-- download, a short trial manual, log + limit - keep it hidden behind an HQ switch until I have read it).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0029/0045 (organizations, studio_subscriptions), 0166 (_is_trial_org), 0186 (trial_grants), 0266 (_r23_tz),
--          0277 + 0332 (_hq27_require), 0298 (_r57_mask_email), 0184 (_tr184_purge_tables / _tr184_keep_tables, optional).
--
-- What existed before: the old manual (0031) was ONE admin-centric HTML file in the private storage bucket helm-manual,
-- downloaded whole by the browser - per-role hiding was done in the browser only. It was never uploaded and is hidden.
--
-- In plain words:
--   1  The new manual lives in this database (table manual_chapters, Helms own text - no studio data). It is short and
--      general - each chapter says which roles may read it: areas (the Roles & access matrix - a role that can open none of
--      those pages does not get the chapter), roles (only these roles), admin (studio admin only) and in_trial (part of
--      the short free-trial manual). The studio admin reads every chapter. Only the real team roles read anything - the no-access fallback role, no role or an unknown role reads nothing.
--   2  ONE HQ switch (helm_manual_settings.enabled) - OFF by this file. While it is off nobody sees the manual, except the
--      studios HQ lists for a preview (so the owner can read it in a test studio first).
--   3  The browser asks for one chapter at a time (manual_chapter). The database checks the switch, the persons studio and
--      role, trial or paid, and the rate limit (30 openings per 10 minutes per person by default), writes ONE row in
--      manual_reads (who, studio, chapter, when, ok / limited / hidden) and answers the chapter HTML with the readers name,
--      studio, date / time and a short reference baked in between the paragraphs (the watermark is part of the text the
--      server sends - removing the pages overlay is not enough). The answer asks for no-store / no-cache.
--   4  Many chapters in a few seconds (6 in 20 seconds by default), or hitting the limit, writes ONE flag per person per hour
--      for HQ (hq_manual_flags). Normal reading is never blocked - a limited person waits a few minutes.
--   5  Free-trial studios (and ended, never-paid trials) get the short manual (in_trial chapters only) - paid studios the full one.
--   6  Who can read the log: the studios admins (their own studio only: manual_read_log + a read rule on manual_reads) and
--      HQ (hq_manual_admin, HQ settings.read). HQ turns the switch on / off and sets the preview studios (hq_manual_set,
--      settings.write, fresh code like every HQ change, one audit row).
--   7  Trial retention (0184, off): manual_reads is purged with a purged trial studios data - hq_manual_flags is an HQ record (kept).
-- ZERO DATA LOSS: 4 new tables, new functions, two exact-text list edits (0184 lists - STOP-free: an unexpected body is left alone
-- with a notice). No existing row, column, table, policy or function body is changed or deleted. Chapter text is only ever
-- replaced by a HIGHER revision of the same chapter (Helms own text).
-- ROLLBACK (manual, only if ever needed): update public.helm_manual_settings set enabled = false - (the rest can stay, unused).

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.organizations') is null or to_regclass('public.studio_subscriptions') is null or to_regclass('public.profiles') is null then
    raise exception 'STOP 0467: organizations / studio_subscriptions / profiles missing'; end if;
  if to_regclass('public.role_access') is null then raise exception 'STOP 0467: role_access (phase29 / 0049) is not applied'; end if;
  if to_regprocedure('public._is_trial_org(uuid)') is null then raise exception 'STOP 0467: 0166 (_is_trial_org) is not applied'; end if;
  if to_regclass('public.trial_grants') is null then raise exception 'STOP 0467: 0186 (trial_grants) is not applied'; end if;
  if to_regprocedure('public._r23_tz(uuid)') is null then raise exception 'STOP 0467: 0266 (_r23_tz) is not applied'; end if;
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0467: 0277 / 0332 (_hq27_require) is not applied'; end if;
  if to_regprocedure('public._r57_mask_email(text)') is null then raise exception 'STOP 0467: 0298 (_r57_mask_email) is not applied'; end if;
  if to_regprocedure('public.user_role()') is null or to_regprocedure('public.current_org_id()') is null then
    raise exception 'STOP 0467: user_role / current_org_id missing'; end if;
end $$;

-- ---- 1) tables ---------------------------------------------------------------------------------------------------------------------
-- the one HQ switch (+ limits). One row. HQ only (RLS on, no policy, no grants).
create table if not exists public.helm_manual_settings (
  id              boolean     primary key default true check (id),
  enabled         boolean     not null default false,
  preview_orgs    uuid[]      not null default array[]::uuid[],
  open_limit      integer     not null default 30 check (open_limit between 5 and 500),
  window_minutes  integer     not null default 10 check (window_minutes between 1 and 120),
  burst_chapters  integer     not null default 6 check (burst_chapters between 3 and 50),
  burst_seconds   integer     not null default 20 check (burst_seconds between 5 and 600),
  updated_at      timestamptz not null default now(),
  updated_by      uuid
);
insert into public.helm_manual_settings(id) values (true) on conflict (id) do nothing;

-- Helms own chapter text (no studio data). Server only.
create table if not exists public.manual_chapters (
  key         text        primary key check (key ~ '^[a-z][a-z0-9_-]{1,39}$'),
  title       text        not null check (char_length(title) between 1 and 120),
  sort        integer     not null default 500,
  areas       text[]      not null default array[]::text[],
  roles       text[]      not null default array[]::text[],
  admin_only  boolean     not null default false,
  in_trial    boolean     not null default false,
  rev         integer     not null default 1 check (rev >= 1),
  body_html   text        not null check (char_length(body_html) <= 60000),
  updated_at  timestamptz not null default now()
);

-- who opened which chapter, when (one row per opening). Studio admins read their own studios rows - HQ through hq_manual_admin.
create table if not exists public.manual_reads (
  id         uuid        primary key default gen_random_uuid(),
  org_id     uuid        not null references public.organizations(id),
  user_id    uuid        not null,
  chapter    text        not null check (char_length(chapter) <= 40),
  role       text        check (role is null or char_length(role) <= 40),
  trial      boolean     not null default false,
  outcome    text        not null check (outcome in ('ok', 'limited', 'hidden')),
  opened_at  timestamptz not null default now()
);
create index if not exists manual_reads_user_at on public.manual_reads (user_id, opened_at desc);
create index if not exists manual_reads_org_at on public.manual_reads (org_id, opened_at desc);

-- fast-reading / limit flags for HQ (one per person per hour per kind). HQ record, kept.
create table if not exists public.hq_manual_flags (
  id          uuid        primary key default gen_random_uuid(),
  org_id      uuid        not null,
  user_id     uuid        not null,
  kind        text        not null check (kind in ('burst', 'limit')),
  detail      jsonb       not null default '{}'::jsonb check (jsonb_typeof(detail) = 'object'),
  created_at  timestamptz not null default now(),
  dedupe_key  text        not null check (char_length(dedupe_key) <= 120)
);
create unique index if not exists hq_manual_flags_dedupe on public.hq_manual_flags (dedupe_key);
create index if not exists hq_manual_flags_at on public.hq_manual_flags (created_at desc);

do $$
declare t text; r text;
begin
  foreach t in array array['helm_manual_settings', 'manual_chapters', 'manual_reads', 'hq_manual_flags'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public', t);
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on table public.%I from %I', t, r); end if;
    end loop;
  end loop;
  -- studio admins: read (only) their own studios reading log
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant select on table public.manual_reads to authenticated';
  end if;
end $$;
drop policy if exists manual_reads_admin_read on public.manual_reads;
create policy manual_reads_admin_read on public.manual_reads for select to authenticated
  using (org_id = (select public.current_org_id()) and (select public.user_role()) = 'admin');

-- ---- 2) helpers (server only) ------------------------------------------------------------------------------------------------------
create or replace function public._r467_esc(p text)
returns text language sql immutable set search_path = '' as $$
  -- r284-0467: text -> safe HTML text
  select replace(replace(replace(replace(replace(replace(coalesce(p, repeat('x', 0)), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'),
                 chr(39), '&#39;'), chr(92), '&#92;');
$$;

-- a chapter of Helms own text: written once, replaced only by a higher revision
create or replace function public._r467_chapter_put(p_key text, p_title text, p_sort integer, p_areas text[], p_roles text[],
                                            p_admin boolean, p_trial boolean, p_rev integer, p_body text)
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r284-0467
begin
  insert into public.manual_chapters(key, title, sort, areas, roles, admin_only, in_trial, rev, body_html, updated_at)
    values (p_key, p_title, p_sort, coalesce(p_areas, array[]::text[]), coalesce(p_roles, array[]::text[]), coalesce(p_admin, false),
            coalesce(p_trial, false), p_rev, p_body, now())
  on conflict (key) do update
    set title = excluded.title, sort = excluded.sort, areas = excluded.areas, roles = excluded.roles, admin_only = excluded.admin_only,
        in_trial = excluded.in_trial, rev = excluded.rev, body_html = excluded.body_html, updated_at = now()
    where public.manual_chapters.rev < excluded.rev;
  return p_key;
end $$;

-- the short (free-trial) manual: a studio in its free trial, or a trial that ended without ever paying
create or replace function public._r467_trial(p_org uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r284-0467
  select p_org is not null
     and not coalesce((select o.is_sample_master from public.organizations o where o.id = p_org), false)
     and (public._is_trial_org(p_org)
          or (exists (select 1 from public.trial_grants g where g.org_id = p_org)
              and not exists (select 1 from public.studio_subscriptions s where s.org_id = p_org and s.status = 'active')));
$$;

-- is the manual on for this studio? (the HQ switch, or the studio is on the HQ preview list)
create or replace function public._r467_on(p_org uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r284-0467
  select coalesce((select s.enabled or (p_org is not null and p_org = any (s.preview_orgs)) from public.helm_manual_settings s where s.id), false);
$$;

-- may this role (in this studio, trial or paid) read this chapter?
create or replace function public._r467_visible(p_key text, p_org uuid, p_role text, p_trial boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
-- r284-0467: admin = every chapter - only the team roles below read anything (the no-access fallback role, no role or an
-- unknown role = none) - then roles / admin_only / areas (any can_view) / trial
declare c public.manual_chapters; v_role text := case when p_role = 'worker' then 'crew' else p_role end;
begin
  select * into c from public.manual_chapters x where x.key = p_key;
  if c.key is null or p_org is null or v_role is null
     or not (v_role = any (array['admin', 'manager', 'planner', 'sales', 'supervisor', 'quality', 'operations', 'crew']::text[])) then
    return false; end if;
  if coalesce(p_trial, false) and not c.in_trial then return false; end if;
  if v_role = 'admin' then return true; end if;
  if c.admin_only then return false; end if;
  if cardinality(c.roles) > 0 and not (v_role = any (c.roles)) then return false; end if;
  if cardinality(c.areas) > 0 then
    return exists (select 1 from public.role_access ra
                    where ra.org_id = p_org and ra.role = v_role and ra.area = any (c.areas) and ra.can_view);
  end if;
  return true;
end $$;

-- the signed-in studio person: org, role, trial (raises 42501 for anyone else)
create or replace function public._r467_me()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0467
declare v_uid uuid := auth.uid(); v_org uuid; v_role text;
begin
  if v_uid is null then raise exception 'not authorized' using errcode = '42501'; end if;
  v_org := public.current_org_id(); v_role := public.user_role();
  -- the no-access fallback role (client) has no manual
  if v_org is null or v_role is null or v_role = 'client' then
    raise exception 'The manual is for signed-in studio staff' using errcode = '42501', hint = 'manual_no_studio'; end if;
  return jsonb_build_object('uid', v_uid, 'org', v_org, 'role', v_role, 'trial', public._r467_trial(v_org));
end $$;

create or replace function public._r467_name(p_uid uuid)
returns text language sql stable security definer set search_path = '' as $$
  -- r284-0467: profile name, else the e-mails first part
  select coalesce((select coalesce(nullif(btrim(p.full_name), repeat('x', 0)), nullif(split_part(coalesce(p.email, repeat('x', 0)), '@', 1), repeat('x', 0)))
                     from public.profiles p where p.id = p_uid), 'Helm user');
$$;

-- ---- 3) studio calls ---------------------------------------------------------------------------------------------------------------
-- the contents list for me (no chapter text, not logged). Off = { enabled: false } only.
create or replace function public.manual_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0467
declare me jsonb; v_org uuid; v_role text; v_trial boolean; v_list jsonb; s public.helm_manual_settings;
begin
  me := public._r467_me();
  v_org := (me ->> 'org')::uuid; v_role := me ->> 'role'; v_trial := (me ->> 'trial')::boolean;
  if not public._r467_on(v_org) then return jsonb_build_object('enabled', false, 'marker', 'r284-0467'); end if;
  select * into s from public.helm_manual_settings x where x.id;
  select coalesce(jsonb_agg(jsonb_build_object('key', c.key, 'title', c.title) order by c.sort, c.key), '[]'::jsonb) into v_list
    from public.manual_chapters c where public._r467_visible(c.key, v_org, v_role, v_trial);
  return jsonb_build_object('enabled', true, 'marker', 'r284-0467', 'role', v_role, 'trial', v_trial,
    'preview', not s.enabled, 'is_admin', v_role = 'admin', 'chapters', v_list,
    'full_count', (select count(*) from public.manual_chapters c where public._r467_visible(c.key, v_org, v_role, false)),
    'limit', jsonb_build_object('opens', s.open_limit, 'minutes', s.window_minutes));
end $$;

-- one chapter, watermarked, logged, rate limited. Never raises for a limit / hidden chapter (so the log row is kept).
create or replace function public.manual_chapter(p_key text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0467
declare me jsonb; v_uid uuid; v_org uuid; v_role text; v_trial boolean; s public.helm_manual_settings; c public.manual_chapters;
  v_key text := lower(btrim(coalesce(p_key, repeat('x', 0)))); v_n int; v_first timestamptz; v_wait int; v_id uuid := gen_random_uuid();
  v_tz text; v_label text; v_mark text; v_name text; v_studio text; v_burst int;
begin
  me := public._r467_me();
  v_uid := (me ->> 'uid')::uuid; v_org := (me ->> 'org')::uuid; v_role := me ->> 'role'; v_trial := (me ->> 'trial')::boolean;
  if not public._r467_on(v_org) then
    raise exception 'The manual is not available yet' using errcode = 'P0001', hint = 'manual_off'; end if;
  if v_key !~ '^[a-z][a-z0-9_-]{1,39}$' then raise exception 'unknown chapter' using errcode = '22023'; end if;
  begin perform set_config('response.headers', '[{"Cache-Control":"no-store, no-cache, max-age=0, private"},{"Pragma":"no-cache"}]', true);
  exception when others then null; end;
  select * into s from public.helm_manual_settings x where x.id;
  -- rate limit: openings (ok + hidden) in the window
  select count(*), min(r.opened_at) into v_n, v_first from public.manual_reads r
   where r.user_id = v_uid and r.opened_at > now() - make_interval(mins => s.window_minutes) and r.outcome <> 'limited';
  if v_n >= s.open_limit then
    v_wait := greatest(1, ceil(extract(epoch from (v_first + make_interval(mins => s.window_minutes) - now())))::int);
    if not exists (select 1 from public.manual_reads r where r.user_id = v_uid and r.outcome = 'limited' and r.opened_at > now() - interval '1 minute') then
      insert into public.manual_reads(id, org_id, user_id, chapter, role, trial, outcome) values (v_id, v_org, v_uid, v_key, v_role, v_trial, 'limited');
    end if;
    insert into public.hq_manual_flags(org_id, user_id, kind, detail, dedupe_key)
      values (v_org, v_uid, 'limit', jsonb_build_object('opens', v_n, 'minutes', s.window_minutes, 'role', v_role),
              'limit:' || v_uid::text || ':' || to_char(now() at time zone 'UTC', 'YYYYMMDDHH24'))
    on conflict (dedupe_key) do nothing;
    return jsonb_build_object('ok', false, 'reason', 'rate_limited', 'retry_after', v_wait,
      'message', 'You have opened many chapters in a short time. Please wait a few minutes, then carry on reading.');
  end if;
  select * into c from public.manual_chapters x where x.key = v_key;
  if c.key is null or not public._r467_visible(v_key, v_org, v_role, v_trial) then
    insert into public.manual_reads(id, org_id, user_id, chapter, role, trial, outcome) values (v_id, v_org, v_uid, v_key, v_role, v_trial, 'hidden');
    return jsonb_build_object('ok', false, 'reason', 'not_for_you',
      'message', case when c.key is not null and v_trial and not c.in_trial then 'This chapter is part of the full manual. It opens once your studio chooses a plan.'
                      else 'This chapter is not part of the manual for your role.' end);
  end if;
  insert into public.manual_reads(id, org_id, user_id, chapter, role, trial, outcome) values (v_id, v_org, v_uid, v_key, v_role, v_trial, 'ok');
  -- too fast to be reading: many different chapters in a few seconds -> one HQ flag per person per hour (never blocks)
  select count(distinct r.chapter) into v_burst from public.manual_reads r
   where r.user_id = v_uid and r.outcome = 'ok' and r.opened_at > now() - make_interval(secs => s.burst_seconds);
  if v_burst >= s.burst_chapters then
    insert into public.hq_manual_flags(org_id, user_id, kind, detail, dedupe_key)
      values (v_org, v_uid, 'burst', jsonb_build_object('chapters', v_burst, 'seconds', s.burst_seconds, 'role', v_role),
              'burst:' || v_uid::text || ':' || to_char(now() at time zone 'UTC', 'YYYYMMDDHH24'))
    on conflict (dedupe_key) do nothing;
  end if;
  -- the watermark, baked into the text: name | studio | studio-time | ref (the first 8 characters of this log row)
  v_tz := public._r23_tz(v_org);
  v_name := public._r467_name(v_uid);
  select o.name into v_studio from public.organizations o where o.id = v_org;
  v_label := public._r467_esc(left(v_name, 60)) || ' | ' || public._r467_esc(left(coalesce(v_studio, repeat('x', 0)), 60)) || ' | '
          || to_char(now() at time zone v_tz, 'DD Mon YYYY HH24:MI') || ' | ref ' || left(v_id::text, 8);
  v_mark := '<span class="mwm" aria-hidden="true">' || v_label || '</span>';
  return jsonb_build_object('ok', true, 'key', c.key, 'title', c.title, 'trial', v_trial,
    'html', '<div class="mw-body" data-wm="' || v_label || '">' || v_mark
            || regexp_replace(c.body_html, '(</(p|ul|ol|table|h3|h4)>)', '\1' || v_mark, 'gi') || '</div>',
    'viewer', jsonb_build_object('name', v_name, 'studio', v_studio, 'at', to_char(now() at time zone v_tz, 'DD Mon YYYY HH24:MI'),
                                 'tz', v_tz, 'ref', left(v_id::text, 8)));
end $$;

-- the studio admin: who opened which chapter (own studio only, newest first)
create or replace function public.manual_read_log(p_limit integer default 100, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0467
declare me jsonb; v_org uuid; v_lim int := greatest(1, least(coalesce(p_limit, 100), 500)); v_off int := greatest(0, least(coalesce(p_offset, 0), 100000));
begin
  me := public._r467_me();
  if me ->> 'role' <> 'admin' then raise exception 'Only the studio admin can see the reading log' using errcode = '42501'; end if;
  v_org := (me ->> 'org')::uuid;
  return jsonb_build_object('total', (select count(*) from public.manual_reads r where r.org_id = v_org),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('at', z.opened_at, 'person', public._r467_name(z.user_id), 'role', z.role,
                                                          'chapter', z.chapter, 'title', z.title, 'outcome', z.outcome, 'ref', left(z.id::text, 8))
                                       order by z.opened_at desc, z.id)
                      from (select r.*, c.title from public.manual_reads r left join public.manual_chapters c on c.key = r.chapter
                             where r.org_id = v_org order by r.opened_at desc, r.id limit v_lim offset v_off) z), '[]'::jsonb));
end $$;

-- ---- 4) HQ calls -------------------------------------------------------------------------------------------------------------------
create or replace function public._r467_hq_state()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0467: what HQ sees (no chapter text - e-mails masked)
declare s public.helm_manual_settings;
begin
  select * into s from public.helm_manual_settings x where x.id;
  return jsonb_build_object(
    'enabled', s.enabled, 'open_limit', s.open_limit, 'window_minutes', s.window_minutes,
    'burst_chapters', s.burst_chapters, 'burst_seconds', s.burst_seconds, 'updated_at', s.updated_at,
    'preview', coalesce((select jsonb_agg(jsonb_build_object('org_id', o.id, 'slug', o.slug, 'name', o.name) order by o.name)
                           from public.organizations o where o.id = any (s.preview_orgs)), '[]'::jsonb),
    'chapters', (select count(*) from public.manual_chapters),
    'trial_chapters', (select count(*) from public.manual_chapters c where c.in_trial),
    'week', jsonb_build_object(
      'opens', (select count(*) from public.manual_reads r where r.outcome = 'ok' and r.opened_at > now() - interval '7 days'),
      'people', (select count(distinct r.user_id) from public.manual_reads r where r.opened_at > now() - interval '7 days'),
      'studios', (select count(distinct r.org_id) from public.manual_reads r where r.opened_at > now() - interval '7 days'),
      'limited', (select count(*) from public.manual_reads r where r.outcome = 'limited' and r.opened_at > now() - interval '7 days')),
    'flags', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'at', f.created_at, 'org_id', f.org_id,
                                         'studio', o.name, 'slug', o.slug, 'person', public._r467_name(f.user_id),
                                         'email', public._r57_mask_email(p.email), 'detail', f.detail) order by f.created_at desc)
                         from (select * from public.hq_manual_flags x order by x.created_at desc limit 50) f
                         left join public.organizations o on o.id = f.org_id left join public.profiles p on p.id = f.user_id), '[]'::jsonb),
    'recent', coalesce((select jsonb_agg(jsonb_build_object('at', r.opened_at, 'studio', o.name, 'person', public._r467_name(r.user_id),
                                          'role', r.role, 'chapter', r.chapter, 'outcome', r.outcome, 'trial', r.trial) order by r.opened_at desc)
                          from (select * from public.manual_reads x order by x.opened_at desc limit 50) r
                          left join public.organizations o on o.id = r.org_id), '[]'::jsonb),
    'marker', 'r284-0467');
end $$;

create or replace function public.hq_manual_admin()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0467: HQ -> Settings -> User manual (switch, preview studios, flags, recent openings)
declare v_uid uuid := auth.uid();
begin
  perform public._hq27_require('settings.read', false);
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at)
    select v_uid, u.email, 'hq.view', 'hq_manual', 'admin', null, now() from auth.users u where u.id = v_uid;
  return public._r467_hq_state();
end $$;

-- the switch + preview studios (by studio link name). p_preview_slugs null = keep the list.
create or replace function public.hq_manual_set(p_enabled boolean, p_preview_slugs text[] default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0467
declare v_uid uuid := auth.uid(); s public.helm_manual_settings; v_orgs uuid[]; v_unknown text[];
begin
  perform public._hq27_require('settings.write', true);
  if p_enabled is null then raise exception 'say on or off' using errcode = '22023'; end if;
  if p_preview_slugs is not null and cardinality(p_preview_slugs) > 20 then raise exception 'at most 20 preview studios' using errcode = '22023'; end if;
  select * into s from public.helm_manual_settings x where x.id for update;
  v_orgs := s.preview_orgs;
  if p_preview_slugs is not null then
    select coalesce(array_agg(distinct o.id), array[]::uuid[]) into v_orgs
      from public.organizations o where lower(o.slug) = any (select lower(btrim(x)) from unnest(p_preview_slugs) x);
    select coalesce(array_agg(x), array[]::text[]) into v_unknown from unnest(p_preview_slugs) x
     where char_length(btrim(coalesce(x, repeat('x', 0)))) > 0 and not exists (select 1 from public.organizations o where lower(o.slug) = lower(btrim(x)));
  end if;
  update public.helm_manual_settings x set enabled = p_enabled, preview_orgs = v_orgs, updated_at = now(), updated_by = v_uid where x.id;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, org_id, at, changed)
    select v_uid, u.email, 'hq.manual.switch', 'helm_manual_settings', 'manual', null, now(),
           jsonb_build_object('enabled', jsonb_build_array(s.enabled, p_enabled), 'preview_orgs', jsonb_build_array(to_jsonb(s.preview_orgs), to_jsonb(v_orgs)))
      from auth.users u where u.id = v_uid;
  return public._r467_hq_state() || jsonb_build_object('unknown_slugs', to_jsonb(coalesce(v_unknown, array[]::text[])));
end $$;

-- ---- 5) trial retention (0184): a purged trial studio reading log goes with its data, the HQ flags are kept (exact-text edits) ----
do $$ declare v_def text; q text := chr(39);
begin
  if to_regprocedure('public._tr184_purge_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
    if position(q || 'manual_reads' || q in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, q || 'notifications' || q, repeat('x', 0)))) / length(q || 'notifications' || q) <> 1 then
        raise notice '0467: _tr184_purge_tables has an unexpected body - left unchanged';
      else execute replace(v_def, q || 'notifications' || q, q || 'notifications' || q || ', ' || q || 'manual_reads' || q); end if;
    end if;
  end if;
  if to_regprocedure('public._tr184_keep_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
    if position(q || 'hq_manual_flags' || q in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, q || 'hq_security_notices' || q, repeat('x', 0)))) / length(q || 'hq_security_notices' || q) <> 1 then
        raise notice '0467: _tr184_keep_tables has an unexpected body - left unchanged';
      else execute replace(v_def, q || 'hq_security_notices' || q, q || 'hq_security_notices' || q || ', ' || q || 'hq_manual_flags' || q); end if;
    end if;
  end if;
end $$;

-- ---- 6) the chapters (generated from docs/manual/roles/*.md by scripts/build-role-manual.mjs - do not edit by hand) ----------------
-- @gen:r284-chapters
select count(*) as chapters_checked from (values
(public._r467_chapter_put('start', $$Getting started$$, 10, array[]::text[], array[]::text[], false, true, 1,
$$<p>Welcome to Helm. This short manual shows only the parts of Helm your role can open. Helm changes often, so this manual stays general: for the exact buttons on any page, press <b>Tour this page</b> (in the sidebar, or the <b>?</b> menu at the top). The tour walks you through that page as it is today.</p>
<h3>Signing in</h3>
<ul><li>Sign in with the e-mail your studio invited, or with <b>Continue with Google</b> if your studio uses Google.</li><li>If your studio has two-step verification turned on, Helm asks for a 6-digit code from your authenticator app after your password.</li><li>Forgot your password? Use <b>Forgot password?</b> on the sign-in page. Your studio admin can also help.</li></ul>
<h3>What you see</h3>
<ul><li><b>The sidebar</b> (left) lists the pages your role can open. If a page is missing, your role does not have it. Ask your studio admin if you need it.</li><li><b>Home</b> (the dashboard) shows what needs you today.</li><li><b>The bell</b> (top) shows things waiting for you: tasks, approvals, reminders.</li><li><b>Your profile menu</b> (your picture or initials, top right) has your profile, account settings, this manual and Sign out.</li></ul>
<h3>Getting help</h3>
<ol class="steps"><li>Open the page you need help with.</li><li>Press <b>Tour this page</b>. It points at each part of the page and says what it does.</li><li>Still stuck? Ask your studio admin, or use <b>Send a suggestion</b> in your profile menu to reach the Helm team.</li></ol>$$)),
(public._r467_chapter_put('daily', $$Your day in Helm$$, 20, array[]::text[], array[]::text[], false, true, 1,
$$<p>A good daily routine takes a few minutes and keeps nothing waiting.</p>
<h3>Every morning</h3>
<ol class="steps"><li>Open <b>Home</b>. It lists today&#39;s events, what is due and anything late.</li><li>Open <b>the bell</b>. Deal with each item or open it to see more. Items you have handled leave the list.</li><li>Check <b>Chat</b> for messages from your team.</li></ol>
<h3>During the day</h3>
<ul><li>Work from the record itself: open the lead, quote or event and do the next step there. Helm keeps everyone up to date.</li><li>When you finish a task given to you, mark it done so the person who gave it can see it.</li><li>If something is blocked, say why in a comment or in Chat. Do not leave it silent.</li></ul>
<h3>Before you finish</h3>
<ul><li>Look at <b>Home</b> again for anything due tomorrow.</li><li>Make sure nothing you started is left half-saved. Helm saves as you go, and tells you if a save did not go through.</li></ul>
<div class="note">Tip: press <b>Tour this page</b> on Home the first time. It shows every box on the page.</div>$$)),
(public._r467_chapter_put('where', $$Where things are$$, 30, array[]::text[], array[]::text[], false, true, 1,
$$<p>The sidebar groups pages by the kind of work. You only see the groups and pages your role can open.</p>
<div class="tbl"><table><tr><th>Group</th><th>What lives there</th></tr><tr><td>Home</td><td>Today&#39;s work, the bell, what is due</td></tr><tr><td>Pipeline</td><td>Leads, enquiries and past clients</td></tr><tr><td>Workspace</td><td>Quotes and events, floor layouts</td></tr><tr><td>Resources</td><td>Staff, stock, vendors, venues, the calendar</td></tr><tr><td>Planning</td><td>Run-sheets, venue and menu, logistics, readiness</td></tr><tr><td>Event day</td><td>The live event-day page, issues, photos</td></tr><tr><td>Money</td><td>Payments, settlement, closing an event</td></tr><tr><td>Settings</td><td>Studio settings, team and access (admins)</td></tr></table></div>
<h3>Finding anything fast</h3>
<ul><li>Use <b>Search</b> at the top. Type a client name, an event, a page or a setting.</li><li>Recently opened records come up first.</li></ul>
<h3>Why can&#39;t I see a page?</h3>
<p>Each studio decides what each role can open (Settings, Roles and access). If you need a page you can&#39;t see, ask your studio admin. This manual follows the same rules: chapters for pages you can&#39;t open are not shown to you.</p>$$)),
(public._r467_chapter_put('leads', $$Leads and clients$$, 40, array['leads', 'crm']::text[], array[]::text[], false, true, 1,
$$<p>A lead is a person or company who may book an event. Helm keeps every lead in one list so nobody is forgotten.</p>
<h3>The usual flow</h3>
<ol class="steps"><li><b>Add the lead</b> &#8212; name, phone or e-mail, the kind of event and a rough date. Enquiries from your website form arrive by themselves.</li><li><b>Follow up</b> &#8212; call or message, and write what was said in the lead&#39;s notes. Set the next follow-up date.</li><li><b>Move it along</b> &#8212; when the client is ready for a price, start a quote from the lead. The client&#39;s details are copied in.</li><li><b>Close it</b> &#8212; a lead that books becomes an event. A lead that says no can be closed with a reason, and it moves to the archive.</li></ol>
<h3>Good habits</h3>
<ul><li>One lead per client and event. Search before you add, so you don&#39;t add the same person twice.</li><li>Always set a next follow-up date. Helm reminds you on that day.</li><li>Write short notes after every call. Your team can then pick up where you left off.</li></ul>
<div class="note">For the exact buttons, open <b>Leads</b> and press <b>Tour this page</b>.</div>$$)),
(public._r467_chapter_put('quotes', $$Quotes and events$$, 50, array['quotes', 'proposal']::text[], array[]::text[], false, true, 1,
$$<p>In Helm a quote and its event are the same record. It starts as a draft quote and, once the client approves and pays the advance, it becomes a confirmed event.</p>
<h3>Making a quote</h3>
<ol class="steps"><li>Start a new quote (or start one from a lead).</li><li>Fill in the steps in order: client and event, venue, the layout, items and menu, then the price.</li><li>Check the summary, then send it to the client for approval. The client gets a link to view and approve it.</li></ol>
<h3>After the client says yes</h3>
<ul><li>The event shows as confirmed once the advance is recorded.</li><li>Changes after approval are made as a change request, so the client and the price stay in step.</li><li>Everything for the event &#8212; planning, staff, stock, the event day and closing &#8212; is reached from the event itself.</li></ul>
<h3>Good habits</h3>
<ul><li>Keep one quote per event. Use versions for different options instead of new quotes.</li><li>Check the date and venue before you send. They drive the calendar and stock.</li></ul>
<div class="note">For the exact steps, open <b>Quotes</b> or a quote and press <b>Tour this page</b>.</div>$$)),
(public._r467_chapter_put('planning', $$Planning an event$$, 60, array['layouts', 'runsheet', 'plan', 'logistics', 'resources', 'ready']::text[], array[]::text[], false, false, 1,
$$<p>Planning happens inside the event. Each part has its own tab or card.</p>
<ul><li><b>Floor layout</b> &#8212; where tables, stage and decor go. The layout also counts the items you will need.</li><li><b>Run-sheet</b> &#8212; the timeline of the day, minute by minute, with who does what.</li><li><b>Venue and menu</b> &#8212; venue details, timings and the menu.</li><li><b>Logistics</b> &#8212; what goes where, and when it leaves and comes back.</li><li><b>Readiness</b> &#8212; a checklist that shows what is still missing before the day.</li></ul>
<h3>Good habits</h3>
<ul><li>Finish the layout first. Stock, staff and logistics follow from it.</li><li>Keep the run-sheet up to date. Your team uses it on the day.</li><li>Clear the readiness list the day before the event.</li></ul>
<div class="note">Open any of these parts and press <b>Tour this page</b> for the details.</div>$$)),
(public._r467_chapter_put('resources', $$Staff, stock and vendors$$, 70, array['staff', 'inventory', 'vendors', 'calendar', 'venues', 'templates']::text[], array[]::text[], false, false, 1,
$$<p>These pages hold what your studio uses on every event.</p>
<ul><li><b>Staff</b> &#8212; your team and crew, their roles, day rates and who is free on which day. Tasks are given to people from the event.</li><li><b>Inventory (stock)</b> &#8212; your items and how many you have. Helm warns you when an event needs more than you have free on that day.</li><li><b>Vendors</b> &#8212; the outside suppliers you work with. Requests to a vendor, their bills and what you have paid them are kept with the event.</li><li><b>Calendar</b> &#8212; which event is on when, and who is working when.</li></ul>
<h3>Good habits</h3>
<ul><li>Keep counts and day rates correct. Prices, shortages and costs are worked out from them.</li><li>When stock comes back after an event, mark it back in so it is free for the next one.</li></ul>
<div class="note">For the details, open the page and press <b>Tour this page</b>.</div>$$)),
(public._r467_chapter_put('eventday', $$On the event day$$, 80, array['command', 'issues', 'media']::text[], array[]::text[], false, false, 1,
$$<p>On the day, the event-day page is the one place to run the event.</p>
<ul><li><b>Who has arrived</b> &#8212; crew check in, or you mark them arrived.</li><li><b>The run-sheet</b> &#8212; what is happening now and what is next.</li><li><b>Issues</b> &#8212; anything that goes wrong: write it down, give it to someone and close it when it is fixed.</li><li><b>Photos</b> &#8212; pictures from the venue for the record and for the client.</li></ul>
<h3>Good habits</h3>
<ul><li>Open the event-day page before you leave for the venue and keep it open.</li><li>Write issues down when they happen, not later. It helps when closing the event.</li></ul>
<div class="note">On the event-day page, press <b>Tour this page</b> for every part of it.</div>$$)),
(public._r467_chapter_put('money', $$Payments and closing an event$$, 90, array['finance', 'settlement', 'closure']::text[], array[]::text[], false, false, 1,
$$<p>Money in Helm is kept with each event.</p>
<ul><li><b>Payments from the client</b> &#8212; record the advance and every later payment. The balance the client still owes updates by itself.</li><li><b>Costs</b> &#8212; vendor bills, crew wages and other costs of the event.</li><li><b>Settlement</b> &#8212; after the event, settle what is owed both ways: the client&#39;s balance, deposits, any damage or loss.</li><li><b>Closing</b> &#8212; a checklist makes sure nothing is left open (payments, stock back, crew attendance). Then the event is closed and its profit is shown.</li></ul>
<h3>Good habits</h3>
<ul><li>Record a payment on the day it arrives, with the right date and method.</li><li>Close events soon after they finish, while everyone still remembers the details.</li></ul>
<div class="note">Open an event&#39;s money pages and press <b>Tour this page</b> for the details.</div>$$)),
(public._r467_chapter_put('crew', $$For crew and supervisors$$, 100, array[]::text[], array['crew', 'supervisor']::text[], false, false, 1,
$$<p>Your studio gives you work in Helm. You see your own tasks and events, not the whole studio.</p>
<h3>Your work</h3>
<ol class="steps"><li>Open your tasks (from Home, the bell, or the link your studio sent you).</li><li>Accept or turn down each task. If you can&#39;t work on a day, say so.</li><li>On the day, check in when you arrive and check out when you leave.</li><li>Mark a task done when it is finished.</li></ol>
<h3>Good habits</h3>
<ul><li>Answer new tasks quickly, so your studio knows who is coming.</li><li>Report problems on the day through the event-day page or Chat.</li></ul>$$)),
(public._r467_chapter_put('settings', $$Studio settings$$, 110, array['controls']::text[], array[]::text[], false, false, 1,
$$<p><b>Settings</b> holds how your studio works in Helm: your studio details, prices and item rate cards, venues, templates, automations (reminders and messages Helm sends for you) and more.</p>
<ul><li>Change a setting only when you are sure. Most settings affect the whole studio straight away.</li><li>Automations are off until someone turns them on. Read what each one sends before turning it on.</li></ul>
<div class="note">Open <b>Settings</b> and press <b>Tour this page</b> to see every section.</div>$$)),
(public._r467_chapter_put('admin', $$Running your studio (admins)$$, 120, array[]::text[], array[]::text[], true, false, 1,
$$<p>As the studio admin you decide who works in Helm and what each person can open.</p>
<h3>Your team</h3>
<ul><li><b>Add people</b> from Settings, Users. Each person gets an invite and signs in with their own account. Never share one login between people.</li><li><b>Roles and access</b> &#8212; each role has a set of pages it can see and change. Change a role once and everyone with that role follows.</li><li>When someone leaves, <b>deactivate</b> them. Their past work stays in Helm.</li></ul>
<h3>Your plan</h3>
<ul><li>Your plan, billing and invoices are in Settings. A free trial shows how many days are left.</li></ul>
<h3>The manual itself</h3>
<ul><li>Each person sees only the chapters for their role.</li><li>Every opening of a chapter is recorded. Admins can see who opened what in <b>Reading log</b> on this page.</li></ul>$$)),
(public._r467_chapter_put('faq', $$Questions people ask$$, 200, array[]::text[], array[]::text[], false, true, 1,
$$<p><b>I can&#39;t see a page my colleague uses.</b> Your role does not have it. Ask your studio admin to check Roles and access.</p>
<p><b>Did my change save?</b> Helm saves as you go. If a save fails, Helm says so on screen. Check your connection and try again.</p>
<p><b>Where is the button this manual talks about?</b> Pages change from time to time. Press <b>Tour this page</b> on that page &#8212; the tour always matches the page as it is now.</p>
<p><b>Can I print or download this manual?</b> No. The manual is only for reading inside Helm. Each page shows your name, your studio and the time.</p>
<p><b>Why does the manual say &quot;Slow down&quot;?</b> Opening many chapters very quickly is paused for a few minutes. Normal reading is never stopped.</p>
<p><b>I am on a free trial and see only a few chapters.</b> The free trial shows the short manual. The full manual opens once your studio chooses a plan.</p>$$))
) v(k);
-- /@gen:r284-chapters

-- ---- 7) grants: four studio / HQ calls for signed-in people (role checked inside) - everything else server only ----------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r467_esc(text)', 'public._r467_chapter_put(text,text,integer,text[],text[],boolean,boolean,integer,text)',
                           'public._r467_trial(uuid)', 'public._r467_on(uuid)', 'public._r467_visible(text,uuid,text,boolean)', 'public._r467_me()',
                           'public._r467_name(uuid)', 'public._r467_hq_state()',
                           'public.manual_status()', 'public.manual_chapter(text)', 'public.manual_read_log(integer,integer)',
                           'public.hq_manual_admin()', 'public.hq_manual_set(boolean,text[])'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    foreach f in array array['public.manual_status()', 'public.manual_chapter(text)', 'public.manual_read_log(integer,integer)',
                             'public.hq_manual_admin()', 'public.hq_manual_set(boolean,text[])'] loop
      execute 'grant execute on function ' || f || ' to authenticated';
    end loop;
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (467, '0467_r284_role_manual') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 four tables exist, RLS on', to_regclass('public.helm_manual_settings') is not null and to_regclass('public.manual_chapters') is not null
      and to_regclass('public.manual_reads') is not null and to_regclass('public.hq_manual_flags') is not null
      and (select bool_and(c2.relrowsecurity) from pg_class c2 where c2.oid in ('public.helm_manual_settings'::regclass, 'public.manual_chapters'::regclass,
           'public.manual_reads'::regclass, 'public.hq_manual_flags'::regclass))),
  ('02 the one switch row exists', (select count(*) from public.helm_manual_settings) = 1),
  ('03 the chapters are loaded', (select count(*) from public.manual_chapters) >= 13
      and (select count(*) from public.manual_chapters where in_trial) >= 1),
  ('04 studio calls for signed-in people only', has_function_privilege('authenticated', 'public.manual_chapter(text)', 'execute')
      and has_function_privilege('authenticated', 'public.manual_status()', 'execute') and has_function_privilege('authenticated', 'public.manual_read_log(integer,integer)', 'execute')
      and not has_function_privilege('anon', 'public.manual_chapter(text)', 'execute') and not has_function_privilege('anon', 'public.manual_status()', 'execute')),
  ('05 HQ calls check the HQ role, helpers server only', has_function_privilege('authenticated', 'public.hq_manual_set(boolean,text[])', 'execute')
      and position('settings.write' in pg_get_functiondef('public.hq_manual_set(boolean,text[])'::regprocedure)) > 0
      and not has_function_privilege('authenticated', 'public._r467_visible(text,uuid,text,boolean)', 'execute')
      and not has_function_privilege('authenticated', 'public._r467_hq_state()', 'execute')),
  ('06 chapter text and HQ flags closed to the app, reading log read by studio admins only', not has_table_privilege('authenticated', 'public.manual_chapters', 'select')
      and not has_table_privilege('anon', 'public.manual_chapters', 'select') and not has_table_privilege('authenticated', 'public.hq_manual_flags', 'select')
      and not has_table_privilege('anon', 'public.manual_reads', 'select') and not has_table_privilege('authenticated', 'public.manual_reads', 'insert')
      and exists (select 1 from pg_policies where tablename = 'manual_reads' and policyname = 'manual_reads_admin_read')),
  ('07 trial retention: reading log purged with a trial, HQ flags kept', to_regprocedure('public._tr184_purge_tables()') is null
      or ('manual_reads' = any (public._tr184_purge_tables()) and 'hq_manual_flags' = any (public._tr184_keep_tables()))),
  ('08 no chapter holds a script or handler', not exists (select 1 from public.manual_chapters where body_html ~* '<script|<iframe|javascript:|\son[a-z]+='))
) c(item, ok);
commit;
