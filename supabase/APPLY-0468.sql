-- APPLY-0468 (R284: an OPTIONAL passcode for an invitation website - OFF for every site until a studio turns it on). Run on STAGING first, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. If 0284, 0334 or 0341 is ever pasted again, paste 0468 after it.
-- After it: redeploy comms-dispatch (it adds the passcode to the "Send to client" invitation link at send time; without the redeploy the plain link is sent, as today).
-- Same content as supabase/migrations/0468_r284_invite_passcode.sql. The last result lists one row per check; every row must say true.
-- Deploy order (docs/release/RELEASE-R284-OWNER-STEPS.md): deploy email-unsubscribe (--no-verify-jwt) FIRST, before comms-dispatch or any mailer
-- that sends the new (v2) unsubscribe links, and never roll email-unsubscribe back once v2 links have gone out. On production, before
-- deploying comms-dispatch, run the read-only checks (TRIAL-DELETION-RUNBOOK step 4 and select count(*) from public.trial_retention_files_due(1000);)
-- and confirm the list: Storage files it removes cannot be restored (database backups do not contain Storage files).
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0468_r284_invite_passcode.sql - R284: an OPTIONAL passcode for an invitation website. CANONICAL forward-only, additive, safe to run twice.
-- Ported from the parked R40 work (PR 279, "0289", never applied anywhere) onto today's main, plus the follow-ups that were left open.
-- REQUIRES 0050 (rate_hit, auth_rate_hits), 0117 (_integ_vault_put / _integ_vault_get: Supabase Vault, the studio-secret store),
--          0260 (invite photo checks), 0284 (public_invite_info / _rsvp / _reveal), 0298 (_r57_client_net: the caller network),
--          0334 (the trial wrappers of the four guest doors + the kept photo-check bodies), 0341 (public_event_site limit),
--          pgcrypto in schema extensions (crypt / gen_salt / hmac).
--
-- In plain words (owner: "an OPTIONAL passcode per invitation, OFF by default - every site works exactly as today until a studio turns it on"):
--   1  OFF for every site, old and new. A site with the passcode off answers every guest call exactly as before.
--   2  The studio (Quotes edit, own studio) turns it on with a passcode of 4-20 characters (spaces at the ends dropped, capital letters do not
--      matter) through event_site_set_passcode. Helm keeps a bcrypt hash to CHECK guesses, and an ENCRYPTED copy in Supabase Vault (the same
--      store as the studio WhatsApp / Razorpay keys, 0117) so the studio can see and copy it later (event_site_passcode_reveal, Quotes view).
--      The passcode is never in a column anyone can read through the API. Without Vault the passcode still works; only "show" is unavailable.
--   3  Guests: a passcode-locked link shows only the theme and a passcode box. public_invite_unlock(slug, code) checks it and answers a short
--      server-signed proof (p1.<expiry>.<hmac-sha256>, keyed by a random per-site secret). The proof travels in header x-helm-invite-pass;
--      every guest door checks it on the server: the invitation, the link state, the RSVP, the address reveal and the photo signing.
--      A share link may carry the passcode in its #fragment (never a query string, so it is never sent to a web server); the guest page
--      reads it, unlocks, and removes it from the address bar.
--   4  Gentler limits: only WRONG tries count. 30 wrong tries from one network (on one invitation) in 15 minutes -> that network is slowed to
--      one try a minute (never locked out, never the whole invitation for everyone), and the studio gets ONE bell alert (at most every
--      15 minutes per invitation) on that event, seen in the bell like the event's other notices.
--      Across ALL networks: 250 wrong tries on one invitation in an hour (many networks guessing together) -> every caller of that
--      invitation is slowed to one try a minute (per network; still a slow-down, never a lock-out) and the same one bell fires. Guests who
--      already unlocked (a valid proof) are never affected: only the passcode box is slowed, not opening the invitation.
--   5  "Change passcode" is the kill switch: a new passcode makes a new secret, so every phone that unlocked with the old one and every share
--      link carrying the old one stops working at once. Turning it off keeps the row (and the encrypted copy); nothing is ever deleted.
--   6  Turning it on / off and changing it write one audit_log row each ('event_site.passcode', never the passcode itself).
--   7  Free-trial clean-up (0184) also empties the new table (patched in place, like 0454). The table carries the studio read-only guard.
--   The four guest RPCs are renamed ONCE to *__pre0468 and wrapped under their old names with the same arguments and answers; the two
--   invite-photo checks get one extra condition in their kept (__pre0334) bodies. If 0284 / 0334 / 0341 are ever pasted again, paste 0468
--   after them (it re-wraps the newest body). No existing row, column or table is changed or deleted. ASCII only.

do $$ begin
  if to_regclass('public.event_site_rsvps') is null or to_regprocedure('public._r34_ip_hash()') is null then
    raise exception 'STOP 0468: apply 0284 (invitation RSVP + privacy) first'; end if;
  if to_regprocedure('public.invite_media_guest_read_ok__pre0334(text)') is null
     or to_regprocedure('public.public_invite_info__pre0334(text)') is null then
    raise exception 'STOP 0468: apply 0334 (trial link lockdown) first'; end if;
  if to_regprocedure('public._r341_limit(text,integer,integer)') is null then
    raise exception 'STOP 0468: apply 0341 (link lookup limits) first'; end if;
  if to_regprocedure('public.rate_hit(text,text,integer,integer)') is null or to_regclass('public.auth_rate_hits') is null then
    raise exception 'STOP 0468: 0050 (rate_hit) is not applied'; end if;
  if to_regprocedure('extensions.crypt(text,text)') is null or to_regprocedure('extensions.hmac(text,text,text)') is null
     or to_regprocedure('extensions.gen_random_bytes(integer)') is null then
    raise exception 'STOP 0468: pgcrypto (extensions.crypt / hmac / gen_random_bytes) is missing'; end if;
  if to_regprocedure('public._integ_vault_put(uuid,text,text)') is null or to_regprocedure('public._integ_vault_get(uuid)') is null then
    raise exception 'STOP 0468: apply 0117 (integration accounts, the Vault helpers) first'; end if;
  if to_regprocedure('public.event_site_live_until(uuid)') is null or to_regprocedure('public.has_area(text,text)') is null
     or to_regprocedure('public.current_org_id()') is null or to_regprocedure('public._r57_client_net()') is null then
    raise exception 'STOP 0468: event_site_live_until / has_area / current_org_id / _r57_client_net missing'; end if;
end $$;

-- ---- 1) the private passcode table (RLS on, no API privilege; one row per site; never deleted) ----------------------------------
create table if not exists public.event_site_passcodes (
  site_id     uuid primary key references public.event_sites(id) on delete cascade,
  org_id      uuid not null references public.organizations(id) on delete cascade,
  enabled     boolean not null default false,
  pass_hash   text not null check (pass_hash ~ '^\$2[abxy]?\$[0-9]{2}\$[./A-Za-z0-9]{53}$'),
  secret      text not null check (secret ~ '^[0-9a-f]{64}$'),
  vault_id    uuid,
  version     integer not null default 1 check (version >= 1),
  changed_by  uuid,
  changed_at  timestamptz not null default now(),
  created_at  timestamptz not null default now()
);
create index if not exists event_site_passcodes_org_idx on public.event_site_passcodes(org_id);
comment on table public.event_site_passcodes is
  'r284-0468: optional invitation passcode - bcrypt hash (checking), Vault id of the encrypted copy (studio can show it), per-site proof secret. Never the passcode.';
alter table public.event_site_passcodes enable row level security;
do $$ begin
  revoke all on table public.event_site_passcodes from public;
  if exists (select 1 from pg_roles where rolname = 'anon') then revoke all on table public.event_site_passcodes from anon; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then revoke all on table public.event_site_passcodes from authenticated; end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then revoke all on table public.event_site_passcodes from service_role; end if;
end $$;
do $$ begin
  if to_regprocedure('public.tg_studio_read_only()') is not null
     and not exists (select 1 from pg_trigger where tgrelid = 'public.event_site_passcodes'::regclass and tgname = 'zzz_studio_read_only') then
    create trigger zzz_studio_read_only before insert or update or delete on public.event_site_passcodes
      for each row execute function public.tg_studio_read_only('org_id');
  end if;
end $$;

-- ---- 2) helpers (no API grants) ---------------------------------------------------------------------------------------------------
-- the passcode as compared: spaces at the ends dropped, lower case (guests on phones type "Rose" or "rose")
create or replace function public._r284_norm(p text)
returns text language sql immutable set search_path = $e$$e$ as $$
  -- r284-0468
  select lower(btrim(coalesce(p, repeat('x', 0))));
$$;

-- true when a site may be shown: no passcode switched on, or the request carries a valid proof for THIS site
create or replace function public._r284_pass_ok(p_site uuid)
returns boolean language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare k public.event_site_passcodes; h jsonb; v text; v_exp bigint;
begin
  if p_site is null then return true; end if;
  select * into k from public.event_site_passcodes x where x.site_id = p_site;
  if not found or not k.enabled then return true; end if;
  begin h := nullif(current_setting('request.headers', true), repeat('x', 0))::jsonb; exception when others then h := null; end;
  v := btrim(coalesce(h ->> 'x-helm-invite-pass', repeat('x', 0)));
  if v !~ '^p1\.[0-9]{9,11}\.[0-9a-f]{64}$' then return false; end if;
  v_exp := split_part(v, '.', 2)::bigint;
  if v_exp <= extract(epoch from now())::bigint then return false; end if;
  return split_part(v, '.', 3) = encode(extensions.hmac(p_site::text || '.' || v_exp::text, k.secret, 'sha256'), 'hex');
end $$;

-- the same check by link (an unknown / unpublished link is left to the wrapped function: it answers as before)
create or replace function public._r284_slug_ok(p_slug text)
returns boolean language sql stable security definer set search_path = $e$$e$ as $$
  -- r284-0468
  select coalesce((select public._r284_pass_ok(s.id) from public.event_sites s where s.slug = p_slug and s.status = 'published'), true);
$$;

-- the caller network for the wrong-try counter (IPv4 address / IPv6 /64, hashed); no readable network -> one shared 'noip' bucket
create or replace function public._r284_net()
returns text language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare v text;
begin
  begin v := public._r57_client_net(); exception when others then v := null; end;
  if v is null or v = repeat('x', 0) then return 'noip'; end if;
  return encode(pg_catalog.sha256(convert_to('helm-invite-pass:' || v, 'UTF8')), 'hex');
end $$;

-- a counter that is already full (peek, no hit)
create or replace function public._r284_full(p_bucket text, p_key text, p_window_s integer, p_max integer)
returns boolean language sql stable security definer set search_path = $e$$e$ as $$
  -- r284-0468
  select exists (select 1 from public.auth_rate_hits h
                  where h.bucket = p_bucket and h.key = p_key
                    and h.window_start > now() - make_interval(secs => p_window_s) and h.n >= p_max);
$$;

-- the policy in one place: 30 wrong tries / 15 minutes per network per invitation, then one try a minute; one bell per 15 minutes;
-- 250 wrong tries / hour on one invitation from all networks together -> every caller of that invitation slowed the same way
create or replace function public._r284_policy()
returns jsonb language sql immutable set search_path = $e$$e$ as $$
  -- r284-0468
  select jsonb_build_object('wrong_max', 30, 'window_s', 900, 'slow_s', 60, 'alert_s', 900, 'site_max', 250, 'site_window_s', 3600);
$$;

-- one bell to the studio on that event (shown like the event's other bell notices); never blocks the guest
create or replace function public._r284_alert(p_site uuid)
returns boolean language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468
declare s public.event_sites; v_title text; c jsonb := public._r284_policy(); v_wide boolean;
begin
  select * into s from public.event_sites x where x.id = p_site;
  if not found then return false; end if;
  v_title := nullif(left(regexp_replace(btrim(coalesce(s.title, repeat('x', 0))), '\s+', ' ', 'g'), 80), repeat('x', 0));
  -- which limit was reached: the one for the whole invitation (all networks) or one network
  v_wide := public._r284_full('inv_pass.wrong_site', s.id::text, (c ->> 'site_window_s')::integer, (c ->> 'site_max')::integer);
  insert into public.notifications (quote_id, channel, kind, status, detail, org_id)
  values (s.quote_id, 'in_app', 'invite_passcode_tries', 'simulated',
          jsonb_build_object('label', 'Many wrong passcode tries on the invitation' || coalesce(' "' || v_title || '"', repeat('x', 0))
                               || case when v_wide
                                    then ' - 250 in an hour from many networks. Helm is slowing every passcode try on it down; guests who already got in are not affected. '
                                    else ' - 30 in 15 minutes from one network. Helm is slowing that network down; guests with the right passcode still get in. ' end
                               || 'If you think the passcode got out, change it in the Invitation Studio.',
                             'site_id', s.id, 'wide', v_wide, 'source', '0468'), s.org_id);
  return true;
exception when others then
  raise warning 'r284-0468: passcode bell skipped (%)', sqlstate;
  return false;
end $$;

-- ---- 3) the guest: type the passcode, get a proof --------------------------------------------------------------------------------
-- -> {ok:true, token, expires_at} | {ok:true, open:true} (no passcode on this site) | {ok:false, reason: wrong | rate | closed | not_found, message}
create or replace function public.public_invite_unlock(p_slug text, p_code text)
returns jsonb language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468
declare s public.event_sites; k public.event_site_passcodes; v_code text := public._r284_norm(p_code); v_key text; v_wait integer;
  v_exp bigint; v_until timestamptz; c jsonb := public._r284_policy(); v_net_full boolean; v_site_full boolean;
begin
  if p_slug is null or char_length(p_slug) not between 1 and 200 then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', 'This invitation was not found.'); end if;
  -- the same gates as opening the invitation (published, live window, not shelved / cancelled / trial) - the kept body, so an
  -- ended invitation says so instead of asking for a passcode
  begin
    perform 1 from public.public_event_site__pre0468(p_slug);
  exception when others then
    if sqlerrm ~* 'too many requests' then
      return jsonb_build_object('ok', false, 'reason', 'rate', 'message', 'Too many tries from your network. Please wait a few minutes and try again.'); end if;
    return jsonb_build_object('ok', false, 'reason', 'closed', 'message', 'This invitation is not available.');
  end;
  select * into s from public.event_sites x where x.slug = p_slug and x.status = 'published';
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', 'This invitation was not found.'); end if;
  select * into k from public.event_site_passcodes x where x.site_id = s.id;
  if not found or not k.enabled then return jsonb_build_object('ok', true, 'open', true); end if;

  -- a network over the wrong-try limit is SLOWED (one try a minute), never locked out; nobody else is affected.
  -- When the whole invitation is over its limit (all networks together), every caller is slowed the same way (one try a minute per
  -- network) - still never a lock-out, and guests who already hold a valid proof never come here.
  v_key := s.id::text || ':' || public._r284_net();
  v_net_full := public._r284_full('inv_pass.wrong', v_key, (c ->> 'window_s')::integer, (c ->> 'wrong_max')::integer);
  v_site_full := public._r284_full('inv_pass.wrong_site', s.id::text, (c ->> 'site_window_s')::integer, (c ->> 'site_max')::integer);
  if v_net_full or v_site_full then
    v_wait := public.rate_hit('inv_pass.slow', v_key, (c ->> 'slow_s')::integer, 1);
    if v_wait > 0 then
      return jsonb_build_object('ok', false, 'reason', 'rate', 'retry_after', v_wait,
        'message', case when v_net_full then 'Too many wrong tries from your network. Please wait a minute and try again.'
                        else 'Too many wrong tries on this invitation. Please wait a minute and try again.' end); end if;
  end if;

  if char_length(v_code) between 4 and 20 and extensions.crypt(v_code, k.pass_hash) = k.pass_hash then
    v_until := public.event_site_live_until(s.id);
    v_exp := extract(epoch from least(coalesce(v_until, now() + interval '30 days'), now() + interval '400 days'))::bigint;
    if v_exp <= extract(epoch from now())::bigint then v_exp := extract(epoch from now() + interval '1 hour')::bigint; end if;
    return jsonb_build_object('ok', true,
      'token', 'p1.' || v_exp::text || '.' || encode(extensions.hmac(s.id::text || '.' || v_exp::text, k.secret, 'sha256'), 'hex'),
      'expires_at', to_timestamp(v_exp));
  end if;
  -- only a WRONG try counts (per network, and per invitation across all networks); reaching either limit tells the studio once
  perform public.rate_hit('inv_pass.wrong', v_key, (c ->> 'window_s')::integer, (c ->> 'wrong_max')::integer);
  perform public.rate_hit('inv_pass.wrong_site', s.id::text, (c ->> 'site_window_s')::integer, (c ->> 'site_max')::integer);
  if (public._r284_full('inv_pass.wrong', v_key, (c ->> 'window_s')::integer, (c ->> 'wrong_max')::integer)
      or public._r284_full('inv_pass.wrong_site', s.id::text, (c ->> 'site_window_s')::integer, (c ->> 'site_max')::integer))
     and public.rate_hit('inv_pass.alert', s.id::text, (c ->> 'alert_s')::integer, 1) = 0 then
    perform public._r284_alert(s.id);
  end if;
  return jsonb_build_object('ok', false, 'reason', 'wrong', 'message', 'That passcode did not work. Please check it and try again.');
end $$;

-- ---- 4) rename the four guest RPCs ONCE to *__pre0468 and wrap them ----------------------------------------------------------------
-- A wrapper is recognised by its marker. If a later re-paste of 0284 / 0334 / 0341 put another body back under the public name, that
-- newer body becomes the inner function (the older *__pre0468 copy is dropped - a function, never data) and the wrapper goes on top.
do $$
declare r record; v_pub regprocedure; v_pre regprocedure;
begin
  for r in select * from (values
      ('public_event_site', 'text'),
      ('public_invite_info', 'text'),
      ('public_invite_rsvp', 'text,jsonb'),
      ('public_invite_reveal', 'text,text')) x(fn, args) loop
    v_pub := to_regprocedure('public.' || r.fn || '(' || r.args || ')');
    v_pre := to_regprocedure('public.' || r.fn || '__pre0468(' || r.args || ')');
    if v_pub is not null and position('r284-0468' in coalesce((select prosrc from pg_proc where oid = v_pub), repeat('x', 0))) = 0 then
      if v_pre is not null then execute 'drop function ' || v_pre::text; end if;
      execute format('alter function public.%I(%s) rename to %I', r.fn, r.args, r.fn || '__pre0468');
    end if;
    if to_regprocedure('public.' || r.fn || '__pre0468(' || r.args || ')') is null then
      raise exception 'STOP 0468: %__pre0468 missing (apply 0284 + 0334 + 0341 first)', r.fn; end if;
  end loop;
end $$;

-- opening the invitation: the kept body first (limits, not found / ended / cancelled answer as before), then the passcode
create or replace function public.public_event_site(p_slug text)
returns table(event_type text, template text, title text, data jsonb) language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468: while the site's passcode is on, nothing is returned without a valid proof (header x-helm-invite-pass)
declare r record;
begin
  for r in select * from public.public_event_site__pre0468(p_slug) loop
    if not public._r284_slug_ok(p_slug) then
      raise exception 'This invitation needs a passcode' using errcode = 'P0001', hint = 'passcode';
    end if;
    event_type := r.event_type; template := r.template; title := r.title; data := r.data;
    return next;
  end loop;
end $$;

-- what the guest page should say about a link; a locked live link says only that (+ its theme for the cover)
create or replace function public.public_invite_info(p_slug text)
returns jsonb language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare r jsonb := public.public_invite_info__pre0468(p_slug); v_tpl text;
begin
  if (r ->> 'state') = 'live' and not public._r284_slug_ok(p_slug) then
    select s.template into v_tpl from public.event_sites s where s.slug = p_slug and s.status = 'published';
    return jsonb_strip_nulls(jsonb_build_object('state', 'live', 'locked', true, 'template', v_tpl));
  end if;
  return r;
end $$;

create or replace function public.public_invite_rsvp(p_slug text, p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468: the passcode proof first (nothing stored without it), then the kept body (*__pre0468)
begin
  if not public._r284_slug_ok(p_slug) then
    return jsonb_build_object('ok', false, 'reason', 'passcode', 'message', 'Please enter the passcode first.'); end if;
  return public.public_invite_rsvp__pre0468(p_slug, p);
end $$;

create or replace function public.public_invite_reveal(p_slug text, p_token text)
returns jsonb language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468: the passcode proof first (no address without it), then the kept body (*__pre0468)
begin
  if not public._r284_slug_ok(p_slug) then return jsonb_build_object('ok', false, 'reason', 'passcode'); end if;
  return public.public_invite_reveal__pre0468(p_slug, p_token);
end $$;

-- ---- 5) invitation photos: one extra condition in the kept (__pre0334) bodies the storage checks call ----------------------------
do $$ declare v_def text; f text; v_anchor constant text := 'and not public._a260_quote_cancelled(s.quote_id)'; n integer;
begin
  foreach f in array array['public.invite_media_guest_read_ok__pre0334(text)', 'public.invite_media_on_published_site__pre0334(text)'] loop
    v_def := pg_get_functiondef(f::regprocedure);
    if position('r284-0468' in v_def) > 0 then continue; end if;
    n := (length(v_def) - length(replace(v_def, v_anchor, repeat('x', 0)))) / length(v_anchor);
    if n <> 1 then raise exception 'STOP 0468: % has an unexpected body (re-apply 0260 + 0334 first)', f; end if;
    execute replace(v_def, v_anchor, v_anchor || chr(10) || '       and public._r284_pass_ok(s.id) /* r284-0468 */');
  end loop;
end $$;

-- ---- 6) studio side -----------------------------------------------------------------------------------------------------------------
-- is the passcode on for one of my studio's sites? (Quotes view) - never the passcode itself
create or replace function public.event_site_passcode_state(p_site uuid)
returns jsonb language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare v_org uuid := public.current_org_id(); k public.event_site_passcodes;
begin
  if v_org is null then raise exception 'no organization in context' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'view') then raise exception 'not permitted' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_sites s where s.id = p_site and s.org_id = v_org) then
    raise exception 'invitation site not found' using errcode = 'P0002'; end if;
  select * into k from public.event_site_passcodes x where x.site_id = p_site and x.org_id = v_org;
  if not found then return jsonb_build_object('on', false, 'set', false, 'can_show', false); end if;
  return jsonb_build_object('on', k.enabled, 'set', true, 'can_show', k.vault_id is not null, 'version', k.version, 'changed_at', k.changed_at);
end $$;

-- show the passcode to the studio (Quotes view, own studio): decrypted from Vault; null when it cannot be shown
create or replace function public.event_site_passcode_reveal(p_site uuid)
returns jsonb language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare v_org uuid := public.current_org_id(); k public.event_site_passcodes; v text;
begin
  if v_org is null then raise exception 'no organization in context' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'view') then raise exception 'not permitted' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_sites s where s.id = p_site and s.org_id = v_org) then
    raise exception 'invitation site not found' using errcode = 'P0002'; end if;
  select * into k from public.event_site_passcodes x where x.site_id = p_site and x.org_id = v_org;
  if not found then return jsonb_build_object('on', false, 'passcode', null); end if;
  begin v := public._integ_vault_get(k.vault_id); exception when others then v := null; end;
  -- a copy that does not match the hash (should never happen) is never shown
  if v is not null and extensions.crypt(public._r284_norm(v), k.pass_hash) <> k.pass_hash then v := null; end if;
  return jsonb_build_object('on', k.enabled, 'passcode', v, 'version', k.version);
end $$;

-- switch the passcode on (with a new passcode, or the one saved before) / off (Quotes edit, own studio)
create or replace function public.event_site_set_passcode(p_site uuid, p_on boolean, p_code text default null)
returns jsonb language plpgsql volatile security definer set search_path = $e$$e$ as $$
-- r284-0468
declare v_org uuid := public.current_org_id(); s public.event_sites; k public.event_site_passcodes; v_code text; v_typed text;
  v_new boolean; v_vid uuid; v_was boolean; v_what text;
begin
  if v_org is null then raise exception 'no organization in context' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'edit') then raise exception 'not permitted' using errcode = '42501'; end if;
  select * into s from public.event_sites x where x.id = p_site and x.org_id = v_org for update;
  if not found then raise exception 'invitation site not found' using errcode = 'P0002'; end if;
  select * into k from public.event_site_passcodes x where x.site_id = s.id for update;
  v_was := coalesce(k.enabled, false);
  v_new := p_code is not null and btrim(p_code) <> repeat('x', 0);
  if v_new then
    v_typed := btrim(p_code); v_code := public._r284_norm(p_code);
    if char_length(v_code) not between 4 and 20 or v_code ~ '[[:cntrl:]]' then
      raise exception 'The passcode must be 4 to 20 characters.' using errcode = '22023'; end if;
    -- the encrypted copy the studio can show later (Vault); without Vault the passcode still works, it just cannot be shown
    begin v_vid := public._integ_vault_put(k.vault_id, v_typed, 'invite_pass:' || s.id::text);
    exception when others then v_vid := null; end;
  end if;
  if coalesce(p_on, false) then
    if not v_new and k.site_id is null then
      raise exception 'Type a passcode (4 to 20 characters).' using errcode = '22023'; end if;
    if k.site_id is null then
      insert into public.event_site_passcodes(site_id, org_id, enabled, pass_hash, secret, vault_id, changed_by, changed_at)
        values (s.id, s.org_id, true, extensions.crypt(v_code, extensions.gen_salt('bf', 8)),
                encode(extensions.gen_random_bytes(32), 'hex'), v_vid, auth.uid(), now());
      v_what := 'turned_on';
    elsif v_new then
      -- a new passcode = a new secret: every phone and every share link with the old one stops working at once (the kill switch)
      update public.event_site_passcodes set enabled = true, pass_hash = extensions.crypt(v_code, extensions.gen_salt('bf', 8)),
             secret = encode(extensions.gen_random_bytes(32), 'hex'), vault_id = v_vid, version = version + 1,
             changed_by = auth.uid(), changed_at = now()
       where site_id = s.id;
      v_what := case when v_was then 'changed' else 'turned_on_changed' end;
    elsif not v_was then
      update public.event_site_passcodes set enabled = true, changed_by = auth.uid(), changed_at = now() where site_id = s.id;
      v_what := 'turned_on';
    end if;
  elsif k.site_id is not null and v_was then
    -- off: the row (hash, secret, encrypted copy) is kept, never deleted
    update public.event_site_passcodes set enabled = false, changed_by = auth.uid(), changed_at = now() where site_id = s.id;
    v_what := 'turned_off';
  end if;
  if v_what is not null then
    insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
      values (auth.uid(), 'event_site.passcode', 'event_sites', s.id::text, s.quote_id,
              jsonb_build_object('what', v_what, 'on', coalesce(p_on, false), 'was_on', v_was, 'new_passcode', v_new), v_org);
  end if;
  return public.event_site_passcode_state(s.id);
end $$;

-- comms-dispatch (service role): the passcode for a queued "Send to client" invitation row, read at send time so a changed passcode is
-- the one sent; null when the passcode is off or cannot be read. The passcode is never stored in the outbox.
create or replace function public.invite_site_send_passcode(p_outbox uuid)
returns text language plpgsql stable security definer set search_path = $e$$e$ as $$
-- r284-0468
declare v_site uuid; k public.event_site_passcodes; v text;
begin
  select (c.payload ->> 'site_id')::uuid into v_site from public.comms_outbox c
   where c.id = p_outbox and c.purpose = 'invite_site' and (c.payload ->> 'site_id') ~* '^[0-9a-f-]{36}$';
  if v_site is null then return null; end if;
  select * into k from public.event_site_passcodes x
   where x.site_id = v_site and x.org_id = (select c.org_id from public.comms_outbox c where c.id = p_outbox);
  if not found or not k.enabled or k.vault_id is null then return null; end if;
  begin v := public._integ_vault_get(k.vault_id); exception when others then v := null; end;
  if v is null or extensions.crypt(public._r284_norm(v), k.pass_hash) <> k.pass_hash then return null; end if;
  return v;
end $$;

-- ---- 7) free-trial clean-up (0184) knows the new table (patched in place once, before event_sites; skipped without 0184) -------------
do $$ declare v_def text; q constant text := chr(39); begin
  if to_regprocedure('public._tr184_purge_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
    if position(q || 'event_site_passcodes' || q in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, q || 'event_sites' || q, repeat('x', 0)))) / length(q || 'event_sites' || q) <> 1 then
        raise notice '0468: _tr184_purge_tables has an unexpected body - left unchanged';
      else
        execute replace(v_def, q || 'event_sites' || q, q || 'event_site_passcodes' || q || ', ' || q || 'event_sites' || q);
      end if;
    end if;
  end if;
end $$;

-- ---- 8) grants ----------------------------------------------------------------------------------------------------------------------
do $$ declare f text; r text; begin
  foreach f in array array['public._r284_norm(text)', 'public._r284_pass_ok(uuid)', 'public._r284_slug_ok(text)', 'public._r284_net()',
      'public._r284_full(text,text,integer,integer)', 'public._r284_policy()', 'public._r284_alert(uuid)',
      'public.public_invite_unlock(text,text)', 'public.invite_site_send_passcode(uuid)',
      'public.public_event_site__pre0468(text)', 'public.public_invite_info__pre0468(text)',
      'public.public_invite_rsvp__pre0468(text,jsonb)', 'public.public_invite_reveal__pre0468(text,text)',
      'public.public_event_site(text)', 'public.public_invite_info(text)', 'public.public_invite_rsvp(text,jsonb)',
      'public.public_invite_reveal(text,text)', 'public.event_site_passcode_state(uuid)', 'public.event_site_passcode_reveal(uuid)',
      'public.event_site_set_passcode(uuid,boolean,text)'] loop
    execute format('revoke all on function %s from public', f);
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  -- the guest page (anyone with the link; each checks everything itself) - the same doors as before + the unlock
  foreach f in array array['public.public_event_site(text)', 'public.public_invite_info(text)', 'public.public_invite_rsvp(text,jsonb)',
      'public.public_invite_reveal(text,text)', 'public.public_invite_unlock(text,text)'] loop
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('grant execute on function %s to %I', f, r); end if;
    end loop;
  end loop;
  -- the Invitation Studio (each checks the Quotes area + the caller's own studio inside)
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    grant execute on function public.event_site_passcode_state(uuid) to authenticated;
    grant execute on function public.event_site_passcode_reveal(uuid) to authenticated;
    grant execute on function public.event_site_set_passcode(uuid, boolean, text) to authenticated;
  end if;
  -- the sender only
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.invite_site_send_passcode(uuid) to service_role;
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (468, '0468_r284_invite_passcode') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the passcode table is there, closed to the app, read-only guard', to_regclass('public.event_site_passcodes') is not null
      and (select c2.relrowsecurity from pg_class c2 where c2.oid = 'public.event_site_passcodes'::regclass)
      and not has_table_privilege('anon', 'public.event_site_passcodes', 'select')
      and not has_table_privilege('authenticated', 'public.event_site_passcodes', 'select')
      and exists (select 1 from pg_trigger where tgrelid = 'public.event_site_passcodes'::regclass and tgname = 'zzz_studio_read_only')),
  ('02 OFF for every site: no site has a passcode switched on by this paste', not exists (select 1 from public.event_site_passcodes p
      where p.enabled and p.changed_by is null)),
  ('03 the four guest doors are wrapped once, kept bodies closed to the app',
      (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
         and p.proname in ('public_event_site', 'public_invite_info', 'public_invite_rsvp', 'public_invite_reveal') and position('r284-0468' in p.prosrc) > 0) = 4
      and not has_function_privilege('anon', 'public.public_event_site__pre0468(text)', 'execute')
      and not has_function_privilege('anon', 'public.public_invite_info__pre0468(text)', 'execute')
      and not has_function_privilege('anon', 'public.public_invite_rsvp__pre0468(text,jsonb)', 'execute')
      and not has_function_privilege('anon', 'public.public_invite_reveal__pre0468(text,text)', 'execute')),
  ('04 guests may open, reply and unlock as before', has_function_privilege('anon', 'public.public_event_site(text)', 'execute')
      and has_function_privilege('anon', 'public.public_invite_info(text)', 'execute')
      and has_function_privilege('anon', 'public.public_invite_rsvp(text,jsonb)', 'execute')
      and has_function_privilege('anon', 'public.public_invite_reveal(text,text)', 'execute')
      and has_function_privilege('anon', 'public.public_invite_unlock(text,text)', 'execute')),
  ('05 invitation photos check the passcode too', position('r284-0468' in pg_get_functiondef('public.invite_media_guest_read_ok__pre0334(text)'::regprocedure)) > 0
      and position('r284-0468' in pg_get_functiondef('public.invite_media_on_published_site__pre0334(text)'::regprocedure)) > 0),
  ('06 studio switches: signed-in only, audited', has_function_privilege('authenticated', 'public.event_site_set_passcode(uuid,boolean,text)', 'execute')
      and has_function_privilege('authenticated', 'public.event_site_passcode_state(uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.event_site_passcode_reveal(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.event_site_set_passcode(uuid,boolean,text)', 'execute')
      and not has_function_privilege('anon', 'public.event_site_passcode_reveal(uuid)', 'execute')
      and position('event_site.passcode' in pg_get_functiondef('public.event_site_set_passcode(uuid,boolean,text)'::regprocedure)) > 0),
  ('07 the sender helper is for the sender only', has_function_privilege('service_role', 'public.invite_site_send_passcode(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.invite_site_send_passcode(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.invite_site_send_passcode(uuid)', 'execute')),
  ('08 helpers server only, search_path pinned', not has_function_privilege('anon', 'public._r284_pass_ok(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public._r284_alert(uuid)', 'execute')
      and (select bool_and(p.proconfig @> array['search_path=""']) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and (p.proname like '\_r284\_%' or p.proname in ('public_invite_unlock', 'event_site_set_passcode',
              'event_site_passcode_state', 'event_site_passcode_reveal', 'invite_site_send_passcode')))),
  ('09 free-trial clean-up knows the new table', to_regprocedure('public._tr184_purge_tables()') is null
      or (select count(*) from unnest(public._tr184_purge_tables()) x where x = 'event_site_passcodes') = 1),
  ('10 wrong tries also counted per invitation across all networks (slow-down, never a lock-out)',
      position('inv_pass.wrong_site' in pg_get_functiondef('public.public_invite_unlock(text,text)'::regprocedure)) > 0
      and (public._r284_policy() ->> 'site_max')::integer = 250 and (public._r284_policy() ->> 'site_window_s')::integer = 3600
      and position('inv_pass.wrong_site' in pg_get_functiondef('public._r284_pass_ok(uuid)'::regprocedure)) = 0)
) c("check", ok);
commit;
