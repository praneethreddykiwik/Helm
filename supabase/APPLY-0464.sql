-- APPLY-0464 (R284: an Unsubscribe link + one-click unsubscribe for Helm's OPTIONAL e-mails, per address and topic, with a consent record and address-free links). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing (0165, 0050, 0298). Paste after 0459 (it does not depend on 0460-0463).
-- Same content as supabase/migrations/0464_r284_email_unsubscribe.sql. The last result lists one row per check: every ok must be true.
-- Deploy order (docs/release/RELEASE-R284-OWNER-STEPS.md): deploy email-unsubscribe (--no-verify-jwt) FIRST, before comms-dispatch or any mailer
-- that sends the new (v2) unsubscribe links, and never roll email-unsubscribe back once v2 links have gone out. On production, before
-- deploying comms-dispatch, run the read-only checks (TRIAL-DELETION-RUNBOOK step 4 and select count(*) from public.trial_retention_files_due(1000);)
-- and confirm the list: Storage files it removes cannot be restored (database backups do not contain Storage files).
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0464_r284_email_unsubscribe.sql - R284 (owner: "add an unsubscribe button in emails, according to the laws").
-- Builds on 0165 (email_optouts, email_unsub_secret, email_unsub_token / _status / _set, email_is_opted_out, the follow-up
-- and greeting send gates). Forward-only, additive, safe to run twice. ASCII only. See docs/ops/EMAIL-COMPLIANCE.md.
-- REQUIRES 0165 (email unsubscribe), 0050 (rate_hit), 0298 (_r57_client_net).
--
-- What existed before: one opt-out per address per sender (a studio, or Helm itself = the zero uuid) covering every
-- optional e-mail of that sender; the unsubscribe link carried the address hex-encoded ("v1.<org>.<address hex>.<hmac>"),
-- so the address could be read back from the URL; the page only worked through the email-unsubscribe edge function;
-- no history of who opted out / back in and when; a signed-in person could not see or change it.
--
-- In plain words:
--   1  Topics. An optional e-mail now belongs to one topic: Helm's own  trial (free-trial reminders + follow-ups),
--      welcome (welcome / getting-started), activity (inbox e-mail digests); a studio's  follow_up (sales follow-ups),
--      greetings (birthday / anniversary greetings). New table email_optout_topics: one row per address + sender + topic.
--      The 0165 row (email_optouts) still means "nothing optional from this sender at all" and is still honoured.
--   2  New links carry NO address: "v2.<32 hex random id>.<64 hex HMAC>". The id points at one row of the new table
--      email_unsub_links (address + sender + topic); the HMAC (0165 secret) covers id + sender + address + topic, so a
--      token cannot be guessed, forged or moved to another address or topic. Old v1 links keep working.
--   3  Anyone holding the link (no sign-in) can see what will stop (sender, topic, masked address) and press
--      Unsubscribe: public_email_prefs_get / public_email_prefs_set (anon). Rate-limited per network and per token.
--      Undo (opt back in) through the link only within 30 days of the opt-out; after that, from Account settings.
--   4  Consent record: every opt-out / opt-in (any path, also the old 0165 functions) appends a row to
--      email_consent_events (address, sender, topic, in / out, how, when). Rows are never updated or deleted.
--   5  Senders: email_unsub_link(org, address, topic) (service role) answers { opted_out, token };
--      email_topic_opted_out(org, address, topic); comms_outbox_unsub2(id) for the follow-up lane; a skipped send is
--      noted in email_optout_skips (lane, row id, topic, reason - never the address) via email_optout_note_skip.
--      Insert gates: a follow-up / greeting to an address that left that topic is stored skipped / suppressed.
--   6  Signed in: my_email_prefs() / set_my_email_pref(topic, opted_out) - the caller's own sign-in address, Helm's
--      own optional e-mails only (trial, welcome, activity, or all).
-- Must-send e-mail (sign-in, invitations, approvals, receipts, billing, security, plan activation, trial-deletion
-- warnings) is never touched by any of this.
-- Not changed: every 0165 function body, every existing row. The only change to an existing table is that
-- email_optouts.source also accepts 'settings' (its check constraint is widened; no row is touched).

do $$ begin
  if to_regclass('public.email_optouts') is null or to_regclass('public.email_unsub_secret') is null
     or to_regprocedure('public._eu165_parse(text)') is null or to_regprocedure('public._eu165_norm(text)') is null
     or to_regprocedure('public._eu165_key(uuid)') is null or to_regprocedure('public._eu165_sender(uuid)') is null
     or to_regprocedure('public.email_is_opted_out(uuid,text)') is null then
    raise exception 'STOP 0464: 0165 (email unsubscribe) is missing - apply APPLY-0165 first';
  end if;
  if to_regprocedure('public.rate_hit(text,text,integer,integer)') is null then raise exception 'STOP 0464: 0050 rate_hit is missing'; end if;
  if to_regprocedure('public._r57_client_net()') is null then raise exception 'STOP 0464: 0298 _r57_client_net is missing'; end if;
  if to_regprocedure('extensions.hmac(text,text,text)') is null or to_regprocedure('extensions.gen_random_bytes(integer)') is null then
    raise exception 'STOP 0464: pgcrypto (extensions.hmac / gen_random_bytes) is missing';
  end if;
end $$;

-- ---- 1) tables -------------------------------------------------------------------------------------------------------
create table if not exists public.email_optout_topics (
  org_key    uuid not null,
  email_lc   text not null check (char_length(email_lc) between 3 and 254 and email_lc = lower(email_lc)),
  topic      text not null check (topic in ('trial', 'welcome', 'activity', 'follow_up', 'greetings')),
  opted_out  boolean not null default true,
  source     text not null default 'link' check (source in ('link', 'one_click', 'mailto', 'admin', 'settings')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (org_key, email_lc, topic)
);
create table if not exists public.email_unsub_links (
  id         text primary key check (id ~ '^[0-9a-f]{32}$'),
  org_key    uuid not null,
  email_lc   text not null check (char_length(email_lc) between 3 and 254 and email_lc = lower(email_lc)),
  topic      text not null check (topic in ('trial', 'welcome', 'activity', 'follow_up', 'greetings')),
  created_at timestamptz not null default now(),
  unique (org_key, email_lc, topic)
);
create table if not exists public.email_consent_events (
  id         bigint generated always as identity primary key,
  org_key    uuid not null,
  email_lc   text not null check (char_length(email_lc) between 3 and 254),
  topic      text not null check (topic in ('all', 'trial', 'welcome', 'activity', 'follow_up', 'greetings')),
  opted_out  boolean not null,
  source     text not null check (char_length(source) between 1 and 20),
  created_at timestamptz not null default now()
);
create index if not exists email_consent_events_addr_idx on public.email_consent_events (org_key, email_lc, created_at);
create table if not exists public.email_optout_skips (
  id         bigint generated always as identity primary key,
  lane       text not null check (lane ~ '^[a-z_]{1,32}$'),
  row_id     uuid,
  org_key    uuid not null,
  topic      text not null check (topic in ('trial', 'welcome', 'activity', 'follow_up', 'greetings')),
  reason     text not null check (reason in ('opted_out', 'no_link')),
  created_at timestamptz not null default now()
);
create index if not exists email_optout_skips_row_idx on public.email_optout_skips (lane, row_id);

do $$
declare t text;
begin
  foreach t in array array['email_optout_topics', 'email_unsub_links', 'email_consent_events', 'email_optout_skips'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public', t);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on table public.%I from anon', t); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on table public.%I from authenticated', t); end if;
  end loop;
end $$;
-- no policies: only the SECURITY DEFINER functions below (and the service role) touch these tables

-- email_optouts.source also accepts 'settings' (a signed-in person's own choice). Widened only; no row changes.
do $$ begin
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.email_optouts'::regclass and c.contype = 'c'
                  and c.conname = 'email_optouts_source_check' and position('settings' in pg_get_constraintdef(c.oid)) > 0) then
    alter table public.email_optouts drop constraint if exists email_optouts_source_check;
    alter table public.email_optouts add constraint email_optouts_source_check
      check (source in ('link', 'one_click', 'mailto', 'admin', 'settings'));
  end if;
end $$;

-- ---- 2) consent record: every change, from every path (0165 functions too) --------------------------------------------
create or replace function public._r284_tg_consent_all()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r284-0464: email_optouts (the 0165 "everything from this sender" row)
begin
  if TG_OP = 'INSERT' or NEW.opted_out is distinct from OLD.opted_out then
    begin
      insert into public.email_consent_events (org_key, email_lc, topic, opted_out, source)
        values (NEW.org_key, NEW.email_lc, 'all', NEW.opted_out, NEW.source);
    exception when others then null;   -- the record never blocks an opt-out
    end;
  end if;
  return NEW;
end $$;

create or replace function public._r284_tg_consent_topic()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r284-0464: email_optout_topics
begin
  if TG_OP = 'INSERT' or NEW.opted_out is distinct from OLD.opted_out then
    begin
      insert into public.email_consent_events (org_key, email_lc, topic, opted_out, source)
        values (NEW.org_key, NEW.email_lc, NEW.topic, NEW.opted_out, NEW.source);
    exception when others then null;
    end;
  end if;
  return NEW;
end $$;

do $$ begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.email_optouts'::regclass and tgname = 'zz_r284_consent') then
    execute 'create trigger zz_r284_consent after insert or update on public.email_optouts for each row execute function public._r284_tg_consent_all()';
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.email_optout_topics'::regclass and tgname = 'zz_r284_consent') then
    execute 'create trigger zz_r284_consent after insert or update on public.email_optout_topics for each row execute function public._r284_tg_consent_topic()';
  end if;
end $$;

-- the opt-outs made before 0464 get their first record once (time = their last change)
insert into public.email_consent_events (org_key, email_lc, topic, opted_out, source, created_at)
  select o.org_key, o.email_lc, 'all', o.opted_out, o.source, o.updated_at from public.email_optouts o
   where not exists (select 1 from public.email_consent_events e where e.org_key = o.org_key and e.email_lc = o.email_lc and e.topic = 'all');

-- ---- 3) helpers ------------------------------------------------------------------------------------------------------
create or replace function public._r284_zero()
returns uuid language sql immutable set search_path = '' as $$
  -- r284-0464: Helm's own mail (no studio)
  select '00000000-0000-0000-0000-000000000000'::uuid
$$;

-- Helm topics only for Helm (zero key), studio topics only for a studio
create or replace function public._r284_topic_ok(p_key uuid, p_topic text)
returns boolean language sql immutable set search_path = '' as $$
  -- r284-0464
  select case when p_key is null or p_topic is null then false
              when p_topic in ('trial', 'welcome', 'activity') then p_key = public._r284_zero()
              when p_topic in ('follow_up', 'greetings') then p_key <> public._r284_zero()
              else false end
$$;

create or replace function public._r284_label(p_topic text)
returns text language sql immutable set search_path = '' as $$
  -- r284-0464: what stops (shown on the page and in Account settings)
  select case p_topic
    when 'trial' then 'free-trial reminders and follow-ups'
    when 'welcome' then 'welcome and getting-started e-mails'
    when 'activity' then 'inbox e-mail digests'
    when 'follow_up' then 'follow-up e-mails about your enquiry'
    when 'greetings' then 'greetings (birthdays, anniversaries and similar)'
    when 'all' then 'all optional e-mails (follow-ups, greetings, trial tips)'
    else 'optional e-mails' end
$$;

create or replace function public._r284_mask(p_email_lc text)
returns text language sql immutable set search_path = '' as $$
  -- r284-0464: same hint as 0165 - first letter + *** + @domain
  select left(p_email_lc, 1) || '***' || substr(p_email_lc, position('@' in p_email_lc))
$$;

create or replace function public._r284_sig(p_id text, p_key uuid, p_email_lc text, p_topic text)
returns text language plpgsql stable security definer set search_path = '' as $$
-- r284-0464: HMAC over everything the token stands for (0165 secret, never readable over the API)
declare v_secret text;
begin
  select s.secret into v_secret from public.email_unsub_secret s where s.id = 1;
  if v_secret is null then raise exception '0464: unsubscribe secret missing'; end if;
  return encode(extensions.hmac('v2|' || p_id || '|' || p_key::text || '|' || p_email_lc || '|' || p_topic, v_secret, 'sha256'), 'hex');
end $$;

-- token -> (sender key, address, topic); v1 tokens (0165) answer topic 'all'. Malformed / forged / unknown -> nulls.
create or replace function public._r284_parse(p_token text, out org_key uuid, out email_lc text, out topic text)
language plpgsql stable security definer set search_path = '' as $$
-- r284-0464
declare l record; v1 record; v_parts text[];
begin
  if p_token is null or char_length(p_token) > 640 then return; end if;
  if p_token ~ '^v2\.[0-9a-f]{32}\.[0-9a-f]{64}$' then
    v_parts := string_to_array(p_token, '.');
    select k.org_key, k.email_lc, k.topic into l from public.email_unsub_links k where k.id = v_parts[2];
    if l.org_key is null then return; end if;
    if public._r284_sig(v_parts[2], l.org_key, l.email_lc, l.topic) <> v_parts[3] then return; end if;
    org_key := l.org_key; email_lc := l.email_lc; topic := l.topic;
    return;
  end if;
  if p_token ~ '^v1\.' then
    select * into v1 from public._eu165_parse(p_token);
    if v1.org_key is null then return; end if;
    org_key := v1.org_key; email_lc := v1.email_lc; topic := 'all';
  end if;
end $$;

-- the "opted out of everything from this sender" row, or this topic's row
create or replace function public.email_topic_opted_out(p_org uuid, p_email text, p_topic text)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r284-0464 (service role): the senders' check right before sending
  select public.email_is_opted_out(p_org, p_email)
      or exists (select 1 from public.email_optout_topics t
                  where t.org_key = public._eu165_key(p_org) and t.email_lc = public._eu165_norm(p_email)
                    and t.topic = p_topic and t.opted_out)
$$;

-- what the page / Account settings show for one address + sender + topic
create or replace function public._r284_state(p_key uuid, p_email_lc text, p_topic text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0464
declare v_all boolean; v_all_at timestamptz; v_t boolean; v_t_at timestamptz; v_out boolean; v_undo boolean;
begin
  select o.opted_out, o.updated_at into v_all, v_all_at from public.email_optouts o where o.org_key = p_key and o.email_lc = p_email_lc;
  if p_topic = 'all' then
    v_out := coalesce(v_all, false);
    v_undo := v_out and v_all_at > now() - interval '30 days';
  else
    select t.opted_out, t.updated_at into v_t, v_t_at from public.email_optout_topics t
     where t.org_key = p_key and t.email_lc = p_email_lc and t.topic = p_topic;
    v_out := coalesce(v_all, false) or coalesce(v_t, false);
    v_undo := coalesce(v_t, false) and not coalesce(v_all, false) and v_t_at > now() - interval '30 days';
  end if;
  return jsonb_build_object('ok', true, 'sender', public._eu165_sender(p_key), 'email', public._r284_mask(p_email_lc),
    'topic', p_topic, 'topic_label', public._r284_label(p_topic), 'opted_out', v_out, 'can_undo', coalesce(v_undo, false));
end $$;

-- opt out (always allowed) or undo (only within 30 days of this opt-out through a link; any time from settings)
create or replace function public._r284_apply(p_key uuid, p_email_lc text, p_topic text, p_opt_out boolean, p_source text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464: never deletes; one row per address + sender (+ topic), flipped in place
declare v_src text := case when p_source in ('link', 'one_click', 'mailto', 'admin', 'settings') then p_source else 'link' end;
        s jsonb;
begin
  if p_key is null or p_email_lc is null or p_opt_out is null then return jsonb_build_object('ok', false); end if;
  if p_topic <> 'all' and not public._r284_topic_ok(p_key, p_topic) then return jsonb_build_object('ok', false); end if;
  if not p_opt_out and v_src <> 'settings' then
    s := public._r284_state(p_key, p_email_lc, p_topic);
    if not (s ->> 'opted_out')::boolean then return s; end if;
    if not (s ->> 'can_undo')::boolean then return s || jsonb_build_object('reason', 'undo_closed'); end if;
  end if;
  if p_topic = 'all' then
    insert into public.email_optouts (org_key, email_lc, opted_out, source) values (p_key, p_email_lc, p_opt_out, v_src)
      on conflict (org_key, email_lc) do update set opted_out = excluded.opted_out, source = excluded.source, updated_at = now()
      where public.email_optouts.opted_out is distinct from excluded.opted_out;
  else
    insert into public.email_optout_topics (org_key, email_lc, topic, opted_out, source) values (p_key, p_email_lc, p_topic, p_opt_out, v_src)
      on conflict (org_key, email_lc, topic) do update set opted_out = excluded.opted_out, source = excluded.source, updated_at = now()
      where public.email_optout_topics.opted_out is distinct from excluded.opted_out;
  end if;
  return public._r284_state(p_key, p_email_lc, p_topic);
end $$;

-- ---- 4) senders (service role) ---------------------------------------------------------------------------------------
-- { ok, opted_out, token } for one address + sender + topic; the link row is made once and reused
create or replace function public.email_unsub_link(p_org uuid, p_email text, p_topic text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464
declare v_key uuid := public._eu165_key(p_org); v_email text := public._eu165_norm(p_email); v_id text;
begin
  if v_email is null or not public._r284_topic_ok(v_key, p_topic) then return jsonb_build_object('ok', false); end if;
  insert into public.email_unsub_links (id, org_key, email_lc, topic)
    values (encode(extensions.gen_random_bytes(16), 'hex'), v_key, v_email, p_topic)
    on conflict do nothing;
  select k.id into v_id from public.email_unsub_links k where k.org_key = v_key and k.email_lc = v_email and k.topic = p_topic;
  if v_id is null then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true, 'opted_out', public.email_topic_opted_out(v_key, v_email, p_topic),
                            'token', 'v2.' || v_id || '.' || public._r284_sig(v_id, v_key, v_email, p_topic));
end $$;

-- the follow-up lane's view of one comms_outbox row (the claim output carries no org id)
create or replace function public.comms_outbox_unsub2(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464
declare v_org uuid; v_to text;
begin
  select c.org_id, c.recipient into v_org, v_to from public.comms_outbox c where c.id = p_id;
  if v_org is null then return jsonb_build_object('ok', false); end if;
  return public.email_unsub_link(v_org, v_to, 'follow_up');
end $$;

-- a send that was skipped because of an opt-out (or no link could be made): lane + row + topic + reason, no address
create or replace function public.email_optout_note_skip(p_lane text, p_row uuid, p_org uuid, p_topic text, p_reason text)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464
begin
  if coalesce(p_lane, repeat('x', 0)) !~ '^[a-z_]{1,32}$' or p_topic not in ('trial', 'welcome', 'activity', 'follow_up', 'greetings')
     or p_reason not in ('opted_out', 'no_link') then return false; end if;
  if p_row is not null and exists (select 1 from public.email_optout_skips s where s.lane = p_lane and s.row_id = p_row) then return true; end if;
  insert into public.email_optout_skips (lane, row_id, org_key, topic, reason) values (p_lane, p_row, public._eu165_key(p_org), p_topic, p_reason);
  return true;
end $$;

-- the email-unsubscribe edge function (v2 links; one-click POST + its JSON API). No rate limit here: the function has one.
create or replace function public.email_unsub2_status(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0464
declare t record;
begin
  select * into t from public._r284_parse(p_token);
  if t.org_key is null then return jsonb_build_object('ok', false); end if;
  return public._r284_state(t.org_key, t.email_lc, t.topic);
end $$;

create or replace function public.email_unsub2_set(p_token text, p_opt_out boolean, p_source text default 'link')
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464
declare t record;
begin
  select * into t from public._r284_parse(p_token);
  if t.org_key is null or p_opt_out is null then return jsonb_build_object('ok', false); end if;
  return public._r284_apply(t.org_key, t.email_lc, t.topic, p_opt_out, case when p_source = 'one_click' then 'one_click' else 'link' end);
end $$;

-- ---- 5) the public /unsubscribe page (anon, the token is the only key) ----------------------------------------------
-- true = may answer. One counter per caller network, one per token. A counter that cannot be written = false.
create or replace function public._r284_allow(p_kind text, p_token text)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464
declare v_net text;
begin
  begin v_net := public._r57_client_net(); exception when others then v_net := null; end;
  begin
    if public.rate_hit('r284_' || p_kind || '.ip', encode(pg_catalog.sha256(convert_to('helm-r284-ip:' || coalesce(v_net, 'noip'), 'UTF8')), 'hex'), 600, 60) > 0 then
      return false;
    end if;
    if public.rate_hit('r284_' || p_kind || '.tok', encode(pg_catalog.sha256(convert_to('helm-r284-tok:' || coalesce(p_token, repeat('x', 0)), 'UTF8')), 'hex'), 600, 20) > 0 then
      return false;
    end if;
  exception when others then
    return false;
  end;
  return true;
end $$;

create or replace function public.public_email_prefs_get(p_token text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464: what this link would stop (sender, topic, masked address, in / out, undo still open). Nothing else.
declare t record;
begin
  if p_token is null or char_length(p_token) not between 90 and 640 or p_token !~ '^v[12]\.[0-9a-f.]+$' then return jsonb_build_object('ok', false); end if;
  if not public._r284_allow('get', p_token) then return jsonb_build_object('ok', false, 'reason', 'rate'); end if;
  select * into t from public._r284_parse(p_token);
  if t.org_key is null then return jsonb_build_object('ok', false); end if;
  return public._r284_state(t.org_key, t.email_lc, t.topic);
end $$;

create or replace function public.public_email_prefs_set(p_token text, p_unsubscribe boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464: true = unsubscribe (always allowed); false = undo (within 30 days of the opt-out)
declare t record;
begin
  if p_token is null or char_length(p_token) not between 90 and 640 or p_token !~ '^v[12]\.[0-9a-f.]+$' or p_unsubscribe is null then return jsonb_build_object('ok', false); end if;
  if not public._r284_allow('set', p_token) then return jsonb_build_object('ok', false, 'reason', 'rate'); end if;
  select * into t from public._r284_parse(p_token);
  if t.org_key is null then return jsonb_build_object('ok', false); end if;
  return public._r284_apply(t.org_key, t.email_lc, t.topic, p_unsubscribe, 'link');
end $$;

-- ---- 6) signed in: my own address, Helm's own optional e-mails --------------------------------------------------------
create or replace function public._r284_my_email()
returns text language plpgsql stable security definer set search_path = '' as $$
-- r284-0464: the caller's sign-in address (normalised), or an error
declare v_uid uuid := auth.uid(); v text;
begin
  if v_uid is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select public._eu165_norm(u.email) into v from auth.users u where u.id = v_uid;
  if v is null then raise exception 'no e-mail address on this account' using errcode = '22023'; end if;
  return v;
end $$;

create or replace function public.my_email_prefs()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r284-0464
declare v_email text := public._r284_my_email(); z uuid := public._r284_zero(); a jsonb; k text; topics jsonb := '[]'::jsonb;
begin
  a := public._r284_state(z, v_email, 'all');
  foreach k in array array['trial', 'welcome', 'activity'] loop
    topics := topics || jsonb_build_array(jsonb_build_object('topic', k, 'label', public._r284_label(k),
      'opted_out', coalesce((select t.opted_out from public.email_optout_topics t where t.org_key = z and t.email_lc = v_email and t.topic = k), false)));
  end loop;
  return jsonb_build_object('ok', true, 'email', v_email, 'all_opted_out', (a ->> 'opted_out')::boolean, 'topics', topics);
end $$;

create or replace function public.set_my_email_pref(p_topic text, p_opt_out boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r284-0464: 'all' = every optional e-mail from Helm; or one topic. Recorded as source 'settings'.
declare v_email text := public._r284_my_email();
begin
  if p_topic is null or p_topic not in ('all', 'trial', 'welcome', 'activity') or p_opt_out is null then
    raise exception 'unknown e-mail topic' using errcode = '22023';
  end if;
  if public.rate_hit('r284_settings', auth.uid()::text, 3600, 60) > 0 then
    raise exception 'Too many changes - try again later' using errcode = '54000';
  end if;
  perform public._r284_apply(public._r284_zero(), v_email, p_topic, p_opt_out, 'settings');
  return public.my_email_prefs();
end $$;

-- ---- 7) send-path gates (insert time; the senders re-check right before sending) ---------------------------------------
create or replace function public._r284_tg_comms()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r284-0464: a sales follow-up e-mail to an address that left this studio's follow-ups
begin
  -- 'skipped' too: the 0165 trigger (fires first) already skipped an address that left everything; noted here
  if NEW.purpose = 'follow_up' and NEW.channel = 'email' and NEW.status in ('pending', 'skipped')
     and public.email_topic_opted_out(NEW.org_id, NEW.recipient, 'follow_up') then
    NEW.status := 'skipped'; NEW.sent_at := coalesce(NEW.sent_at, now());
    begin perform public.email_optout_note_skip('comms', NEW.id, NEW.org_id, 'follow_up', 'opted_out'); exception when others then null; end;
  end if;
  return NEW;
end $$;

create or replace function public._r284_tg_notification()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r284-0464: a greeting e-mail to an address that left this studio's greetings
begin
  if NEW.channel = 'email' and coalesce(NEW.kind, repeat('x', 0)) like 'nurture\_%' and coalesce(NEW.status, repeat('x', 0)) <> 'suppressed'
     and public.email_topic_opted_out(NEW.org_id, NEW.recipient, 'greetings') then
    NEW.status := 'suppressed';
  end if;
  return NEW;
end $$;

do $$ begin
  if to_regclass('public.comms_outbox') is not null
     and not exists (select 1 from pg_trigger where tgrelid = 'public.comms_outbox'::regclass and tgname = 'zzzz_r284_optout') then
    execute 'create trigger zzzz_r284_optout before insert on public.comms_outbox for each row execute function public._r284_tg_comms()';
  end if;
  if to_regclass('public.notifications') is not null
     and not exists (select 1 from pg_trigger where tgrelid = 'public.notifications'::regclass and tgname = 'zzzz_r284_optout') then
    execute 'create trigger zzzz_r284_optout before insert on public.notifications for each row execute function public._r284_tg_notification()';
  end if;
end $$;

-- ---- 8) privileges ---------------------------------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public._r284_tg_consent_all()', 'public._r284_tg_consent_topic()', 'public._r284_zero()', 'public._r284_topic_ok(uuid, text)',
    'public._r284_label(text)', 'public._r284_mask(text)', 'public._r284_sig(text, uuid, text, text)', 'public._r284_parse(text)',
    'public.email_topic_opted_out(uuid, text, text)', 'public._r284_state(uuid, text, text)', 'public._r284_apply(uuid, text, text, boolean, text)',
    'public.email_unsub_link(uuid, text, text)', 'public.comms_outbox_unsub2(uuid)', 'public.email_optout_note_skip(text, uuid, uuid, text, text)',
    'public.email_unsub2_status(text)', 'public.email_unsub2_set(text, boolean, text)', 'public._r284_allow(text, text)',
    'public.public_email_prefs_get(text)', 'public.public_email_prefs_set(text, boolean)', 'public._r284_my_email()',
    'public.my_email_prefs()', 'public.set_my_email_pref(text, boolean)', 'public._r284_tg_comms()', 'public._r284_tg_notification()'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    foreach f in array array['public.email_topic_opted_out(uuid, text, text)', 'public.email_unsub_link(uuid, text, text)', 'public.comms_outbox_unsub2(uuid)',
                             'public.email_optout_note_skip(text, uuid, uuid, text, text)', 'public.email_unsub2_status(text)',
                             'public.email_unsub2_set(text, boolean, text)'] loop
      execute format('grant execute on function %s to service_role', f);
    end loop;
  end if;
  foreach f in array array['public.public_email_prefs_get(text)', 'public.public_email_prefs_set(text, boolean)'] loop
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('grant execute on function %s to anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant execute on function public.my_email_prefs() to authenticated';
    execute 'grant execute on function public.set_my_email_pref(text, boolean) to authenticated';
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the four new tables exist, row security on, closed to the app', to_regclass('public.email_optout_topics') is not null
      and to_regclass('public.email_unsub_links') is not null and to_regclass('public.email_consent_events') is not null and to_regclass('public.email_optout_skips') is not null
      and (select bool_and(c2.relrowsecurity) from pg_class c2 where c2.oid in ('public.email_optout_topics'::regclass, 'public.email_unsub_links'::regclass,
           'public.email_consent_events'::regclass, 'public.email_optout_skips'::regclass))
      and not has_table_privilege('anon', 'public.email_optout_topics', 'select') and not has_table_privilege('authenticated', 'public.email_optout_topics', 'select')
      and not has_table_privilege('anon', 'public.email_unsub_links', 'select') and not has_table_privilege('authenticated', 'public.email_consent_events', 'select')),
  ('02 every opt-out change is recorded (consent record triggers)', exists (select 1 from pg_trigger where tgname = 'zz_r284_consent' and tgrelid = 'public.email_optouts'::regclass)
      and exists (select 1 from pg_trigger where tgname = 'zz_r284_consent' and tgrelid = 'public.email_optout_topics'::regclass)),
  ('03 follow-ups and greetings to an opted-out address are held back', exists (select 1 from pg_trigger where tgname = 'zzzz_r284_optout' and tgrelid = 'public.comms_outbox'::regclass)
      and exists (select 1 from pg_trigger where tgname = 'zzzz_r284_optout' and tgrelid = 'public.notifications'::regclass)),
  ('04 the unsubscribe page works signed out (token only)', has_function_privilege('anon', 'public.public_email_prefs_get(text)', 'execute')
      and has_function_privilege('anon', 'public.public_email_prefs_set(text,boolean)', 'execute')),
  ('05 sender calls: server only', has_function_privilege('service_role', 'public.email_unsub_link(uuid,text,text)', 'execute')
      and has_function_privilege('service_role', 'public.comms_outbox_unsub2(uuid)', 'execute') and has_function_privilege('service_role', 'public.email_unsub2_set(text,boolean,text)', 'execute')
      and not has_function_privilege('anon', 'public.email_unsub_link(uuid,text,text)', 'execute') and not has_function_privilege('authenticated', 'public.email_unsub_link(uuid,text,text)', 'execute')
      and not has_function_privilege('anon', 'public.email_topic_opted_out(uuid,text,text)', 'execute') and not has_function_privilege('authenticated', 'public.email_unsub2_set(text,boolean,text)', 'execute')),
  ('06 Account settings: signed in yes, signed out no', has_function_privilege('authenticated', 'public.my_email_prefs()', 'execute')
      and has_function_privilege('authenticated', 'public.set_my_email_pref(text,boolean)', 'execute')
      and not has_function_privilege('anon', 'public.my_email_prefs()', 'execute') and not has_function_privilege('anon', 'public.set_my_email_pref(text,boolean)', 'execute')),
  ('07 helpers server only', not has_function_privilege('anon', 'public._r284_parse(text)', 'execute') and not has_function_privilege('authenticated', 'public._r284_apply(uuid,text,text,boolean,text)', 'execute')
      and not has_function_privilege('anon', 'public._r284_sig(text,uuid,text,text)', 'execute')),
  ('08 a signed-in choice can be stored (source settings)', exists (select 1 from pg_constraint c3 where c3.conrelid = 'public.email_optouts'::regclass
      and c3.conname = 'email_optouts_source_check' and position('settings' in pg_get_constraintdef(c3.oid)) > 0)),
  ('09 every opt-out made before today has its first consent record', not exists (select 1 from public.email_optouts o where not exists
      (select 1 from public.email_consent_events e where e.org_key = o.org_key and e.email_lc = o.email_lc and e.topic = 'all'))
      and exists (select 1 from public.email_unsub_secret s where s.id = 1))
) c(item, ok);
commit;
