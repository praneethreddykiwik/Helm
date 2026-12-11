-- APPLY-0465 (R284: team-chat files deleted automatically - the studio opts in, Off by default). Run on STAGING first, then
-- production. Safe to run twice. It stops before changing anything if something it needs is missing (needs 0016 team chat,
-- 0045, 0183, 0184, 0266, 0285 - all already on both). Then deploy comms-dispatch (with --no-verify-jwt, as always).
-- What it does:
--   * Settings -> Data & compliance: a studio admin can choose "Automatically delete chat files older than: Off / 30 days /
--     90 days / 1 year". Every studio starts Off. Turning it on needs a confirm and waits 7 days before the first clean-up.
--     Every change is audit-logged and the studio admins get a bell notice.
--   * Only team-chat photos and voice notes (Storage bucket chat-media) of that studio; the message text is always kept and
--     the chat shows "File removed after N days (studio setting)".
--   * The files are removed by the comms-dispatch job (SQL cannot delete Storage files); every removed file is recorded.
--   * Emergency stop for all studios: insert into public.helm_env_settings(key, value) values ('chat_file_cleanup_stop',
--     'true'::jsonb) on conflict (key) do update set value = excluded.value;
-- Nothing is deleted by this file. Same content as supabase/migrations/0465_r284_chat_file_retention.sql. The last result
-- lists one row per check: every row must say true.
-- Deploy order (docs/release/RELEASE-R284-OWNER-STEPS.md): deploy email-unsubscribe (--no-verify-jwt) FIRST, before comms-dispatch or any mailer
-- that sends the new (v2) unsubscribe links, and never roll email-unsubscribe back once v2 links have gone out. On production, before
-- deploying comms-dispatch, run the read-only checks (TRIAL-DELETION-RUNBOOK step 4 and select count(*) from public.trial_retention_files_due(1000);)
-- and confirm the list: Storage files it removes cannot be restored (database backups do not contain Storage files).
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0465_r284_chat_file_retention.sql - R284 (owner decision 10 Dec 2026: "Studio opts in"). A studio admin can choose in
-- Settings -> Data & compliance: "Automatically delete chat files older than: Off (default) / 30 days / 90 days / 1 year".
-- Forward-only, additive, safe to run twice. ASCII only. No doubled quotes and no empty-string literal except the usual
-- set search_path = '' of every definer function (the owner pastes the APPLY file into the Supabase editor).
-- REQUIRES 0016 + 0017 + 0074 (team chat: chat_messages, the private chat-media bucket, <studio>/<conversation>/<file> keys),
--          0045 (studio_subscriptions), 0183 (_studio_writable), 0184 (trial retention lists + schedule), 0266 (_r23_tz),
--          0285 (_r285_name, studio_security_events, the admins-only studio_security bell), 0166 (is_sample_master),
--          0042 (helm_env_settings), Supabase Storage (storage.objects).
--
-- What existed before: team-chat photos and voice notes (Storage bucket chat-media) were kept for ever. Nothing deleted them.
--
-- In plain words:
--   1  New table chat_file_retention: one row per studio that has ever used the setting. days = 0 (Off), 30, 90 or 365.
--      No row = Off. Every studio starts Off. Closed to the app (row security on, no policy, no grants): read and changed ONLY
--      through the calls below.
--   2  chat_file_retention_set(days, confirm) - studio ADMINS only, own studio only. Turning it on (or making the period
--      shorter) needs confirm = true and starts a 7-day grace period: nothing is deleted before first_cleanup_at = now + 7 days,
--      so the admins can change their mind. Turning it off is always allowed and stops everything at once. Every change writes
--      one audit_log row (chat_retention.set: who, when, from, to), one studio_security_events row and one bell notice that
--      only the studio admins see (the 0285 studio_security kind). The Helm sample studio and sample masters are refused.
--   3  chat_file_retention_get() / chat_file_retention_preview(days) - admins only: the setting, the first clean-up date,
--      "about X files, Y MB would be removed" and what was removed so far. Numbers only - never a file name.
--   4  Two new empty columns on chat_messages: media_removed_at, media_removed_days. The chat shows "File removed after N days
--      (studio setting)" instead of the photo / voice note. The message TEXT (body, caption) is never changed. Signed-in
--      people can never set these two columns (guard trigger).
--   5  New table chat_media_removals: one row per removed object (studio, message, bucket, path, size, days, planned / removed
--      time, tries). Written BEFORE the delete (planned) and AFTER it (removed or failed). Closed to the app.
--   6  chat_file_retention_due(limit) and chat_file_retention_record(studio, stage, items) - service role only (the scheduled
--      comms-dispatch job, which holds the service key: SQL cannot delete Storage files). A file is listed ONLY when ALL hold:
--        * the Helm emergency stop helm_env_settings chat_file_cleanup_stop is not true;
--        * the studio's setting is 30 / 90 / 365 and its grace period is over (first_cleanup_at <= now);
--        * the studio is not the 00000000-0000-4000-8000-000000000001 sample studio, not a sample master, is writable
--          (_studio_writable: not suspended, not an ended trial, not waiting for its first payment), its subscription is not
--          cancelled and no free-trial deletion is held / running / done for it;
--        * the file is referenced by exactly ONE chat message of that studio, older than the cutoff (created_at < now - days),
--          not deleted, a photo or voice note, not removed already;
--        * the bucket is chat-media (nothing else, ever) and the key is exactly <studio id>/<uuid>/<name>.<ext> with the
--          FIRST folder equal to the studio id (never LIKE / prefix);
--        * the object really exists in storage.objects (or was planned before and is now gone: then it is only recorded).
--      record(... 'planned') re-checks every item against the same rules and returns ONLY the accepted ones; the job deletes
--      only those. record(... 'removed') accepts an item only when it was planned AND storage.objects no longer has it.
--   Nothing in this file deletes a file or a row.
--   7  Free-trial deletion (0184): chat_file_retention is a KEPT settings table, chat_media_removals is purged with the chat.
-- ZERO DATA LOSS: two new tables, two nullable columns, one index, one guard trigger, new functions, two exact-text edits of the
-- 0184 lists (add a name; STOP with a notice if the text is not the expected one). No drop, no truncate, no delete, no existing
-- row, policy or grant changes.
-- ROLLBACK (manual, only if ever needed): insert into public.helm_env_settings(key, value) values ('chat_file_cleanup_stop',
--   'true'::jsonb) on conflict (key) do update set value = excluded.value;  (the job then removes nothing). Or revoke execute on
--   chat_file_retention_due / chat_file_retention_record from service_role. Tables / columns can stay (unused).

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.chat_messages') is null then raise exception 'STOP 0465: 0016 (team chat) is not applied'; end if;
  if not exists (select 1 from pg_attribute a where a.attrelid = 'public.chat_messages'::regclass and a.attname = 'meta' and not a.attisdropped) then
    raise exception 'STOP 0465: 0017 (chat attachments) is not applied'; end if;
  if to_regclass('storage.objects') is null then raise exception 'STOP 0465: storage.objects is missing (Supabase Storage)'; end if;
  if to_regclass('public.studio_subscriptions') is null then raise exception 'STOP 0465: 0045 (studio_subscriptions) is not applied'; end if;
  if to_regprocedure('public._studio_writable(uuid)') is null then raise exception 'STOP 0465: 0183 (_studio_writable) is not applied'; end if;
  if to_regclass('public.trial_retention_schedule') is null or to_regprocedure('public._tr184_keep_tables()') is null
     or to_regprocedure('public._tr184_purge_tables()') is null then
    raise exception 'STOP 0465: 0184 (free-trial retention) is not applied'; end if;
  if to_regprocedure('public._r23_tz(uuid)') is null then raise exception 'STOP 0465: 0266 (_r23_tz) is not applied'; end if;
  if to_regprocedure('public._r285_name(uuid)') is null or to_regclass('public.studio_security_events') is null then
    raise exception 'STOP 0465: 0285 (studio security notices) is not applied'; end if;
  if not exists (select 1 from pg_attribute a where a.attrelid = 'public.organizations'::regclass and a.attname = 'is_sample_master' and not a.attisdropped) then
    raise exception 'STOP 0465: 0166 (organizations.is_sample_master) is not applied'; end if;
  if to_regclass('public.helm_env_settings') is null then raise exception 'STOP 0465: 0042 (helm_env_settings) is not applied'; end if;
  if to_regprocedure('public.is_admin()') is null or to_regprocedure('public.current_org_id()') is null then
    raise exception 'STOP 0465: is_admin / current_org_id are missing'; end if;
end $$;

-- ---- 1) the setting: one row per studio, Off by default (no row = Off) -------------------------------------------------------------
create table if not exists public.chat_file_retention (
  org_id           uuid        primary key references public.organizations(id) on delete cascade,
  days             integer     not null default 0 check (days in (0, 30, 90, 365)),
  on_since         timestamptz,
  first_cleanup_at timestamptz,
  changed_by       uuid,
  changed_at       timestamptz not null default now(),
  constraint chat_file_retention_off_chk check ((days = 0) = (first_cleanup_at is null))
);
alter table public.chat_file_retention enable row level security;
revoke all on public.chat_file_retention from public, anon, authenticated;

-- ---- 2) the record of every removed object (written before and after the delete) --------------------------------------------------
create table if not exists public.chat_media_removals (
  id          uuid        primary key default gen_random_uuid(),
  org_id      uuid        not null references public.organizations(id) on delete cascade,
  message_id  uuid        not null references public.chat_messages(id) on delete cascade,
  bucket      text        not null default 'chat-media' check (bucket = 'chat-media'),
  path        text        not null check (char_length(path) between 40 and 200),
  size_bytes  bigint,
  days        integer     not null check (days in (30, 90, 365)),
  status      text        not null default 'planned' check (status in ('planned', 'removed', 'failed')),
  tries       integer     not null default 1,
  planned_at  timestamptz not null default now(),
  removed_at  timestamptz,
  constraint chat_media_removals_path_org_chk check (split_part(path, '/', 1) = org_id::text),
  constraint chat_media_removals_object_uq unique (bucket, path)
);
create index if not exists chat_media_removals_org_r465 on public.chat_media_removals (org_id, removed_at desc);
create index if not exists chat_media_removals_msg_r465 on public.chat_media_removals (message_id);
alter table public.chat_media_removals enable row level security;
revoke all on public.chat_media_removals from public, anon, authenticated;

-- ---- 3) two empty columns on chat_messages + an index on the media key -----------------------------------------------------------
alter table public.chat_messages add column if not exists media_removed_at timestamptz;
alter table public.chat_messages add column if not exists media_removed_days integer;
create index if not exists chat_msg_media_path_r465 on public.chat_messages (media_path) where media_path is not null;

-- signed-in people (and anon) can never write the two columns: only the service job, through chat_file_retention_record
create or replace function public._r465_tg_removed_guard()
returns trigger language plpgsql set search_path = '' as $$
-- r284-0465
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      if new.media_removed_at is not null or new.media_removed_days is not null then
        raise exception 'a message cannot be marked as removed' using errcode = '42501'; end if;
    elsif (new.media_removed_at, new.media_removed_days) is distinct from (old.media_removed_at, old.media_removed_days) then
      raise exception 'a message cannot be marked as removed' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
revoke all on function public._r465_tg_removed_guard() from public, anon, authenticated;
drop trigger if exists chat_messages_r465_removed_guard on public.chat_messages;
create trigger chat_messages_r465_removed_guard before insert or update of media_removed_at, media_removed_days on public.chat_messages
  for each row execute function public._r465_tg_removed_guard();

-- ---- 4) helpers (server only) -----------------------------------------------------------------------------------------------------
-- why a studio is held (null = may be cleaned). Fail closed: an unknown studio is held.
create or replace function public._r465_hold(p_org uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
-- r284-0465
declare o record;
begin
  if p_org is null then return 'missing'; end if;
  if p_org = '00000000-0000-4000-8000-000000000001'::uuid then return 'sample'; end if;
  select x.id, coalesce(x.is_sample_master, false) as sm into o from public.organizations x where x.id = p_org;
  if o.id is null then return 'missing'; end if;
  if o.sm then return 'sample'; end if;
  if exists (select 1 from public.studio_subscriptions s where s.org_id = p_org and s.status in ('suspended', 'cancelled')) then
    return 'suspended'; end if;
  if not coalesce(public._studio_writable(p_org), false) then return 'read_only'; end if;
  if exists (select 1 from public.trial_retention_schedule t where t.org_id = p_org and t.status in ('held', 'purging', 'deleted', 'failed')) then
    return 'trial_deletion'; end if;
  return null;
end $$;

-- the Helm emergency stop (helm_env_settings chat_file_cleanup_stop = true)
create or replace function public._r465_stopped()
returns boolean language sql stable security definer set search_path = '' as $$
  -- r284-0465
  select coalesce((select e.value = 'true'::jsonb from public.helm_env_settings e where e.key = 'chat_file_cleanup_stop'), false);
$$;

-- the chat files of ONE studio older than p_cutoff that may go: a photo / voice note of a non-deleted message of that studio,
-- not removed yet, a key of the exact chat shape under the studio folder, referenced by no other message.
create or replace function public._r465_candidates(p_org uuid, p_cutoff timestamptz)
returns table(message_id uuid, name text, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  -- r284-0465
  select m.id, m.media_path, m.created_at
    from public.chat_messages m
   where p_org is not null and p_cutoff is not null
     and m.org_id = p_org
     and m.media_path is not null and m.media_removed_at is null and not coalesce(m.deleted, false)
     and m.kind in ('image', 'voice')
     and m.created_at < p_cutoff
     and split_part(m.media_path, '/', 1) = p_org::text
     and m.media_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-fA-F-]{36}/[A-Za-z0-9-]{1,64}[.][a-z0-9]{2,5}$'
     and not exists (select 1 from public.chat_messages m2 where m2.media_path = m.media_path and m2.id <> m.id);
$$;

-- files + bytes of the candidates that really are in Storage (numbers only)
create or replace function public._r465_stats(p_org uuid, p_cutoff timestamptz)
returns jsonb language sql stable security definer set search_path = '' as $$
  -- r284-0465
  select jsonb_build_object('files', count(so.id),
           'bytes', coalesce(sum(case when coalesce(so.metadata ->> 'size', '0') ~ '^[0-9]{1,15}$' then (so.metadata ->> 'size')::bigint else 0 end), 0))
    from public._r465_candidates(p_org, p_cutoff) c
    join storage.objects so on so.bucket_id = 'chat-media' and so.name = c.name;
$$;

-- the studio of a signed-in studio admin, else refused
create or replace function public._r465_admin()
returns uuid language plpgsql stable security definer set search_path = '' as $$
-- r284-0465
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not coalesce(public.is_admin(), false) then
    raise exception 'Only a studio admin can change how long chat files are kept.' using errcode = '42501';
  end if;
  return v_org;
end $$;

-- the admin view of the setting (numbers only)
create or replace function public._r465_view(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0465
declare r public.chat_file_retention; v_days int; v_first timestamptz; v_tz text := public._r23_tz(p_org); v_stats jsonb;
        v_done record;
begin
  select * into r from public.chat_file_retention t where t.org_id = p_org;
  v_days := coalesce(r.days, 0);
  v_first := r.first_cleanup_at;
  if v_days > 0 then
    v_stats := public._r465_stats(p_org, greatest(now(), coalesce(v_first, now())) - make_interval(days => v_days));
  end if;
  select count(*) as n, coalesce(sum(coalesce(x.size_bytes, 0)), 0) as b, max(x.removed_at) as last_at into v_done
    from public.chat_media_removals x where x.org_id = p_org and x.status = 'removed';
  return jsonb_build_object(
    'days', v_days, 'on', v_days > 0,
    'on_since', r.on_since, 'first_cleanup_at', v_first,
    'first_cleanup_date', case when v_first is not null then to_char(v_first at time zone v_tz, 'FMDD Mon YYYY') end,
    'grace', v_first is not null and v_first > now(),
    'changed_at', case when r.org_id is not null then r.changed_at end,
    'changed_by', case when r.changed_by is not null then public._r285_name(r.changed_by) end,
    'held', public._r465_hold(p_org),
    'stopped', public._r465_stopped(),
    'preview_files', coalesce((v_stats ->> 'files')::bigint, 0), 'preview_bytes', coalesce((v_stats ->> 'bytes')::bigint, 0),
    'removed_files', v_done.n, 'removed_bytes', v_done.b, 'last_removed_at', v_done.last_at,
    'grace_days', 7, 'choices', jsonb_build_array(0, 30, 90, 365));
end $$;

-- ---- 5) the admin calls ------------------------------------------------------------------------------------------------------------
create or replace function public.chat_file_retention_get()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0465: admins only, own studio, numbers only
declare v_org uuid := public._r465_admin();
begin
  return public._r465_view(v_org);
end $$;

-- "about X files, Y MB would be removed" for a choice, counted at the first clean-up (now + 7 days, or the current date)
create or replace function public.chat_file_retention_preview(p_days integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0465
declare v_org uuid := public._r465_admin(); r public.chat_file_retention; v_at timestamptz; v_stats jsonb; v_tz text;
begin
  if p_days is null or p_days not in (30, 90, 365) then raise exception 'Choose 30 days, 90 days or 1 year.' using errcode = '22023'; end if;
  select * into r from public.chat_file_retention t where t.org_id = v_org;
  -- the same rule as chat_file_retention_set: a new or shorter period waits 7 days, a longer one keeps the current date
  if coalesce(r.days, 0) = 0 or p_days < r.days then v_at := greatest(now() + interval '7 days', coalesce(r.first_cleanup_at, now()));
  else v_at := greatest(now(), r.first_cleanup_at); end if;
  v_stats := public._r465_stats(v_org, v_at - make_interval(days => p_days));
  v_tz := public._r23_tz(v_org);
  return jsonb_build_object('days', p_days, 'first_cleanup_at', v_at, 'first_cleanup_date', to_char(v_at at time zone v_tz, 'FMDD Mon YYYY'),
                            'files', coalesce((v_stats ->> 'files')::bigint, 0), 'bytes', coalesce((v_stats ->> 'bytes')::bigint, 0));
end $$;

create or replace function public.chat_file_retention_set(p_days integer, p_confirm boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0465: Off / 30 / 90 / 365. On or shorter = confirm + a new 7-day grace period. Audit row + admins-only bell.
declare v_org uuid := public._r465_admin(); v_me uuid := auth.uid(); r public.chat_file_retention; v_old int; v_new int;
        v_first timestamptz; v_since timestamptz; v_by text; v_tz text; v_label text; v_date text; v_ev uuid; v_word text;
begin
  v_new := coalesce(p_days, 0);
  if v_new not in (0, 30, 90, 365) then raise exception 'Choose Off, 30 days, 90 days or 1 year.' using errcode = '22023'; end if;
  if public._r465_hold(v_org) = 'sample' then raise exception 'Not available for the Helm sample studio.' using errcode = '42501'; end if;
  select * into r from public.chat_file_retention t where t.org_id = v_org for update;
  v_old := coalesce(r.days, 0);
  if v_new = v_old then return public._r465_view(v_org); end if;   -- nothing changes: no audit row, no bell
  if v_new > 0 and (v_old = 0 or v_new < v_old) and not coalesce(p_confirm, false) then
    raise exception 'Please confirm: files older than % days in team chat will be permanently deleted.', v_new using errcode = '22023', hint = 'confirm';
  end if;
  if v_new = 0 then v_first := null; v_since := null;
  elsif v_old = 0 then v_first := now() + interval '7 days'; v_since := now();
  elsif v_new < v_old then v_first := greatest(now() + interval '7 days', r.first_cleanup_at); v_since := coalesce(r.on_since, now());
  else v_first := r.first_cleanup_at; v_since := coalesce(r.on_since, now());
  end if;
  insert into public.chat_file_retention as t (org_id, days, on_since, first_cleanup_at, changed_by, changed_at)
    values (v_org, v_new, v_since, v_first, v_me, now())
  on conflict (org_id) do update set days = excluded.days, on_since = excluded.on_since, first_cleanup_at = excluded.first_cleanup_at,
                                     changed_by = excluded.changed_by, changed_at = excluded.changed_at;
  v_by := public._r285_name(v_me);
  v_tz := public._r23_tz(v_org);
  v_date := case when v_first is not null then to_char(v_first at time zone v_tz, 'FMDD Mon YYYY') end;
  v_word := case v_new when 365 then '1 year' else v_new::text || ' days' end;
  v_label := left(case
    when v_new = 0 then v_by || ' turned off automatic deletion of team chat files. Nothing more will be deleted.'
    when v_old = 0 then v_by || ' turned on automatic deletion of team chat files older than ' || v_word || '. First clean-up on ' || v_date || '.'
    else v_by || ' changed automatic deletion of team chat files to older than ' || v_word || '. Next clean-up from ' || v_date || '.'
  end, 300);
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (v_me, (select u.email from auth.users u where u.id = v_me), 'chat_retention.set', 'chat_file_retention', v_org::text,
            jsonb_build_object('from_days', v_old, 'to_days', v_new, 'first_cleanup_at', v_first), v_org, now());
  insert into public.studio_security_events(org_id, kind, actor, actor_name, detail)
    values (v_org, 'chat_file_retention', v_me, v_by, jsonb_build_object('from_days', v_old, 'to_days', v_new, 'first_cleanup_at', v_first))
    returning id into v_ev;
  begin
    insert into public.notifications(quote_id, channel, kind, status, detail, org_id)
      values (null, 'in_app', 'studio_security', 'simulated',
              jsonb_build_object('label', v_label, 'event', 'chat_file_retention', 'source', 'r284', 'event_id', v_ev,
                                 'from_days', v_old, 'to_days', v_new), v_org);
  exception when others then raise warning 'r284-0465: bell row skipped (%)', sqlstate;
  end;
  return public._r465_view(v_org);
end $$;

-- ---- 6) the scheduled job (service role only) --------------------------------------------------------------------------------------
create or replace function public.chat_file_retention_due(p_limit integer default 200)
returns table(org_id uuid, message_id uuid, bucket text, name text, size_bytes bigint, days integer, planned boolean, in_storage boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
-- r284-0465: ONLY chat-media files of studios that opted in, after the grace period, older than their cutoff, own folder
declare v_lim int := greatest(1, least(coalesce(p_limit, 200), 500)); s record; v_left int; v_n int;
begin
  if public._r465_stopped() then return; end if;
  v_left := v_lim;
  for s in select t.org_id, t.days from public.chat_file_retention t
            where t.days in (30, 90, 365) and t.first_cleanup_at is not null and t.first_cleanup_at <= now()
              and t.org_id <> '00000000-0000-4000-8000-000000000001'::uuid
            order by t.org_id loop
    exit when v_left <= 0;
    if public._r465_hold(s.org_id) is not null then continue; end if;
    return query
      select s.org_id, c.message_id, 'chat-media'::text, c.name,
             case when coalesce(so.metadata ->> 'size', '0') ~ '^[0-9]{1,15}$' then (so.metadata ->> 'size')::bigint end,
             s.days, rm.id is not null, so.id is not null
        from public._r465_candidates(s.org_id, now() - make_interval(days => s.days)) c
        left join storage.objects so on so.bucket_id = 'chat-media' and so.name = c.name
        left join public.chat_media_removals rm on rm.bucket = 'chat-media' and rm.path = c.name and rm.message_id = c.message_id
                                              and rm.org_id = s.org_id and rm.status in ('planned', 'failed')
       where so.id is not null or rm.id is not null
       order by c.created_at, c.message_id
       limit v_left;
    get diagnostics v_n = row_count;
    v_left := v_left - v_n;
  end loop;
end $$;

-- p_stage 'planned' (BEFORE the delete: re-checks every item, returns only the accepted ones - the job deletes only those),
-- 'removed' (AFTER: only a planned item that storage.objects no longer has; the message shows "File removed after N days"),
-- 'failed' (the delete did not happen: tries + 1, listed again next run). p_items = [{"message_id": "...", "name": "..."}].
create or replace function public.chat_file_retention_record(p_org uuid, p_stage text, p_items jsonb)
returns table(message_id uuid, name text)
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
-- r284-0465
declare it jsonb; v_mid uuid; v_name text; t public.chat_file_retention; v_cut timestamptz; v_size bigint; v_rm public.chat_media_removals;
begin
  if p_org is null or p_stage is null or p_stage not in ('planned', 'removed', 'failed') then return; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then return; end if;
  if jsonb_array_length(p_items) > 500 then raise exception 'at most 500 items per call' using errcode = '22023'; end if;
  if p_stage = 'planned' then
    if public._r465_stopped() or public._r465_hold(p_org) is not null then return; end if;
    select * into t from public.chat_file_retention x where x.org_id = p_org;
    if t.org_id is null or t.days not in (30, 90, 365) or t.first_cleanup_at is null or t.first_cleanup_at > now() then return; end if;
    v_cut := now() - make_interval(days => t.days);
  end if;
  for it in select e from jsonb_array_elements(p_items) e loop
    if jsonb_typeof(it) <> 'object' or coalesce(it ->> 'message_id', 'x') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then continue; end if;
    v_mid := (it ->> 'message_id')::uuid; v_name := it ->> 'name';
    if v_name is null or split_part(v_name, '/', 1) <> p_org::text then continue; end if;
    if p_stage = 'planned' then
      if not exists (select 1 from public._r465_candidates(p_org, v_cut) c where c.message_id = v_mid and c.name = v_name) then continue; end if;
      select case when coalesce(so.metadata ->> 'size', '0') ~ '^[0-9]{1,15}$' then (so.metadata ->> 'size')::bigint end into v_size
        from storage.objects so where so.bucket_id = 'chat-media' and so.name = v_name;
      if not found then continue; end if;
      insert into public.chat_media_removals as x (org_id, message_id, bucket, path, size_bytes, days, status, tries, planned_at)
        values (p_org, v_mid, 'chat-media', v_name, v_size, t.days, 'planned', 1, now())
      on conflict (bucket, path) do update set status = 'planned', tries = x.tries + 1, planned_at = now(), size_bytes = coalesce(excluded.size_bytes, x.size_bytes)
        where x.status <> 'removed' and x.org_id = excluded.org_id and x.message_id = excluded.message_id;
      if not found then continue; end if;
    else
      select * into v_rm from public.chat_media_removals x
       where x.bucket = 'chat-media' and x.path = v_name and x.org_id = p_org and x.message_id = v_mid and x.status in ('planned', 'failed');
      if v_rm.id is null then continue; end if;
      if p_stage = 'removed' then
        if exists (select 1 from storage.objects so where so.bucket_id = 'chat-media' and so.name = v_name) then continue; end if;
        update public.chat_media_removals x set status = 'removed', removed_at = now() where x.id = v_rm.id;
        update public.chat_messages m set media_removed_at = now(), media_removed_days = v_rm.days
         where m.id = v_mid and m.org_id = p_org and m.media_path = v_name and m.media_removed_at is null;
      else
        update public.chat_media_removals x set status = 'failed' where x.id = v_rm.id and x.status = 'planned';
      end if;
    end if;
    message_id := v_mid; name := v_name; return next;
  end loop;
end $$;

-- ---- 7) free-trial deletion (0184): the setting is KEPT (settings), the removal record is purged with the chat ------------------
do $$ declare v_def text; q text := chr(39); begin
  v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
  if position(q || 'chat_file_retention' || q in v_def) = 0 then
    if position(q || 'comms_settings' || q || ', ' in v_def) = 0 then
      raise notice '0465: _tr184_keep_tables has an unexpected body - left unchanged';
    else
      execute replace(v_def, q || 'comms_settings' || q || ', ', q || 'comms_settings' || q || ', ' || q || 'chat_file_retention' || q || ', ');
    end if;
  end if;
  v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
  if position(q || 'chat_media_removals' || q in v_def) = 0 then
    if position(q || 'chat_reactions' || q || ', ' || q || 'chat_messages' || q in v_def) = 0 then
      raise notice '0465: _tr184_purge_tables has an unexpected body - left unchanged';
    else
      execute replace(v_def, q || 'chat_reactions' || q || ', ' || q || 'chat_messages' || q,
                      q || 'chat_media_removals' || q || ', ' || q || 'chat_reactions' || q || ', ' || q || 'chat_messages' || q);
    end if;
  end if;
end $$;

-- ---- 8) grants: the three admin calls for signed-in people (admin checked inside); the job calls for the service role only -------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r465_tg_removed_guard()', 'public._r465_hold(uuid)', 'public._r465_stopped()',
                           'public._r465_candidates(uuid,timestamp with time zone)', 'public._r465_stats(uuid,timestamp with time zone)',
                           'public._r465_admin()', 'public._r465_view(uuid)',
                           'public.chat_file_retention_get()', 'public.chat_file_retention_preview(integer)',
                           'public.chat_file_retention_set(integer,boolean)',
                           'public.chat_file_retention_due(integer)', 'public.chat_file_retention_record(uuid,text,jsonb)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant execute on function public.chat_file_retention_get() to authenticated';
    execute 'grant execute on function public.chat_file_retention_preview(integer) to authenticated';
    execute 'grant execute on function public.chat_file_retention_set(integer,boolean) to authenticated';
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.chat_file_retention_due(integer) to service_role';
    execute 'grant execute on function public.chat_file_retention_record(uuid,text,jsonb) to service_role';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (465, '0465_r284_chat_file_retention') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select item, ok from (values
  ('01 the two new tables: row security on, closed to the app',
     (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.chat_file_retention'::regclass, 'public.chat_media_removals'::regclass))
     and not has_table_privilege('authenticated', 'public.chat_file_retention', 'select,insert,update,delete')
     and not has_table_privilege('anon', 'public.chat_file_retention', 'select,insert,update,delete')
     and not has_table_privilege('authenticated', 'public.chat_media_removals', 'select,insert,update,delete')
     and not has_table_privilege('anon', 'public.chat_media_removals', 'select,insert,update,delete')),
  ('02 the admin calls: signed-in yes (admin checked inside), anon no',
     has_function_privilege('authenticated', 'public.chat_file_retention_get()', 'execute')
     and has_function_privilege('authenticated', 'public.chat_file_retention_preview(integer)', 'execute')
     and has_function_privilege('authenticated', 'public.chat_file_retention_set(integer,boolean)', 'execute')
     and not has_function_privilege('anon', 'public.chat_file_retention_set(integer,boolean)', 'execute')
     and position('_r465_admin()' in pg_get_functiondef('public.chat_file_retention_set(integer,boolean)'::regprocedure)) > 0),
  ('03 the job calls: service role only',
     has_function_privilege('service_role', 'public.chat_file_retention_due(integer)', 'execute')
     and has_function_privilege('service_role', 'public.chat_file_retention_record(uuid,text,jsonb)', 'execute')
     and not has_function_privilege('authenticated', 'public.chat_file_retention_due(integer)', 'execute')
     and not has_function_privilege('anon', 'public.chat_file_retention_due(integer)', 'execute')
     and not has_function_privilege('authenticated', 'public.chat_file_retention_record(uuid,text,jsonb)', 'execute')
     and not has_function_privilege('anon', 'public.chat_file_retention_record(uuid,text,jsonb)', 'execute')),
  ('04 the two message columns exist and signed-in people cannot write them',
     (select count(*) from pg_attribute a where a.attrelid = 'public.chat_messages'::regclass and a.attname in ('media_removed_at', 'media_removed_days') and not a.attisdropped) = 2
     and exists (select 1 from pg_trigger where tgname = 'chat_messages_r465_removed_guard' and tgrelid = 'public.chat_messages'::regclass)),
  ('05 every studio is Off unless an admin turned it on (no studio is due before its 7-day wait)',
     not exists (select 1 from public.chat_file_retention t where t.days > 0 and t.first_cleanup_at < t.changed_at + interval '7 days' - interval '1 minute')),
  ('06 only chat-media files of the own studio folder are ever listed',
     not exists (select 1 from public.chat_file_retention_due(500) d where d.bucket <> 'chat-media' or split_part(d.name, '/', 1) <> d.org_id::text)),
  ('07 free-trial deletion: the setting is kept, the removal record goes with the chat',
     'chat_file_retention' = any (public._tr184_keep_tables()) and 'chat_media_removals' = any (public._tr184_purge_tables())),
  ('08 schema marker 465 recorded (or no marker table)',
     to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 465))
) v(item, ok) order by item;
commit;
