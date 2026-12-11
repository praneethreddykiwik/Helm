-- APPLY-0460 (R280: the day before an event, the confirmed vendors and the crew get an event tomorrow reminder by e-mail, and by WhatsApp from the studio own number. OFF until switched on in Settings - Automations). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste after 0459 (needs 0447 + 0361 + 0363 + 0338 + 0337).
-- Same content as supabase/migrations/0460_r280_eve_reminders.sql. The last result lists one row per check. Choose Run without RLS if the editor asks.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0460_r280_eve_reminders.sql - R280 (owner, 2 Dec 2026: vendors and crew should be told automatically the day before an event -
-- your event is tomorrow, check your tasks again). Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0129 (event reminders), 0241 (_dl241_when), 0256 + 0447 (vendor requests, links, confirmed lines), 0265 (_r23_tz, _r23_notify),
--          0274 + 0361 + 0447 (automation_overview / automation_switch chain), 0337 (_r337_wa_ready), 0338 (_r338_event / _r338_time / _r338_link),
--          0361 (_r361_live, _r361_person, _r361_email), 0363 (_r363_link), 0179 + 0187 (trial gates), 0184 (trial retention lists).
--
-- What existed before: the TEAM got Event tomorrow in the bell and the event chat (0129). Vendors and crew got nothing the day before -
-- only per-task reminders 10 and 5 minutes before a task (0338 / 0361) and per-delivery reminders when someone scheduled one (0241, off
-- by default). Nobody outside the studio was told the event is tomorrow.
--
-- In plain words:
--   1  Studio setting eve_reminder_settings: on / off (OFF until switched on in Settings - Automations, like every message that leaves
--      Helm), the hour it goes out the day before (default 10, studio time zone, 6 to 21), vendors yes / no, crew yes / no, WhatsApp to
--      crew (default yes, only from the studio own connected number), WhatsApp to vendors (default no - the vendor WhatsApp messages
--      still wait for the boss answer, Q3). Read: Settings view or Staff view. Change: Settings edit (has_area controls edit).
--   2  eve_reminders_tick (pg_cron, every hour at minute 5): for each CONFIRMED live event whose date is TOMORROW in the studio time
--      zone, once the studio hour has come (and before 22:00), queues ONE message per person per channel:
--        vendors = every ACCEPTED vendor request of the event (not replaced, booking not cancelled), one message per contact
--        crew    = every person with an open task on the event (given or accepted - not cancelled, refused, started or done), in-house
--      Same event + same person + same channel + same event date = never twice (unique key). A moved date reminds again.
--   3  Nothing is queued for a free-trial studio, an ended trial, the sample studio, a sample (demo) event, a deleted / cancelled /
--      closed event, or a deactivated team member. comms-dispatch claims the rows (eve_reminder_claim) and every row is checked AGAIN
--      at send time: event still tomorrow and live, studio still allowed, the vendor still confirmed, the person still has open tasks.
--      What is sent is built at send time, so it lists what is true then.
--   4  Vendor message: the products and quantities they confirmed (no prices), delivery time and place when set, the event type (never
--      the client title, the 0300 rule), date, start time, venue, and a fresh link to their vendor page. Crew message: their tasks with
--      times, which ones still wait for their Accept, their permanent task link. WhatsApp uses the existing helm_event_reminder template
--      (one free-text field, already created in every connected studio account) - no new Meta template.
--   5  Each row is the log (status, reason, attempts, sent time). The team sees ONE bell notice + ONE event chat line when the
--      reminders for an event start going out - eve_reminder_status(event) feeds the Day before checklist line.
--
-- ZERO DATA LOSS: 3 new tables (RLS on, no app grants), new functions, two wrapped automation functions (old bodies kept once as
-- __pre0460), one widened check constraint on ops_send_ledger (a new lane name added, every existing row stays valid), the trial
-- retention lists patched in place once (exact-text edit, as 0338 / 0458). No stored row is changed or deleted. Safe to run twice.
-- SWITCH OFF everywhere, one line:  update public.eve_reminder_settings set enabled = false where enabled
-- r280-0460

-- ---- 0) preflight ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['public._r361_live(uuid,uuid)', 'public._r361_person(uuid,uuid,text)', 'public._r361_email(text)', 'public._r363_link(uuid,uuid)',
      'public._r338_event(uuid)', 'public._r338_time(timestamp with time zone,uuid)', 'public._r338_day(timestamp with time zone,uuid)', 'public._r338_link(uuid,uuid,text)',
      'public._r337_wa_ready(uuid)', 'public._assign132_phone(text)', 'public._r23_tz(uuid)', 'public._vr256_block(public.vendor_requests,text)',
      'public._vr256_issue(public.vendor_requests,text)', 'public._r447_lines(public.vendor_requests,boolean,boolean)', 'public._r447_confirmed(public.vendor_requests)',
      'public._r300_event_label(text)', 'public._sample_outbound_blocked(uuid,text)', 'public.automation_overview()', 'public.automation_switch(text,boolean)',
      'public.has_area(text,text)', 'public.current_org_id()', 'public._trial_locked(uuid)', 'public._r283_is_off(uuid,uuid)', 'public._r283_off_phone(uuid,text)',
      'public._r283_off_email(uuid,text)'] loop
    if to_regprocedure(f) is null then raise exception 'STOP 0460: % is missing - an earlier update is not on this database, nothing was changed', f; end if;
  end loop;
  if to_regclass('public.vendor_requests') is null or to_regclass('public.event_tasks') is null or to_regclass('public.crew_members') is null
     or to_regclass('public.automation_settings') is null or to_regclass('public.comms_settings') is null or to_regclass('public.whatsapp_opt_outs') is null then
    raise exception 'STOP 0460: base tables missing - nothing was changed'; end if;
end $$;

-- ---- 1) keep helper: an existing body is kept once as <name>__pre0460 (server only) ---------------------------------------------
create or replace function public._r460_keep(p_fn text)
returns void language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460
declare v_oid oid := to_regprocedure(p_fn); v_name text; v_types text; v_def text; v_pre text; r text;
begin
  if v_oid is null then return; end if;
  select p.proname, oidvectortypes(p.proargtypes) into v_name, v_types from pg_proc p where p.oid = v_oid;
  if v_name like '%\_\_pre0460' then return; end if;
  v_pre := format('public.%I(%s)', v_name || '__pre0460', v_types);
  if to_regprocedure(v_pre) is null then
    v_def := pg_get_functiondef(v_oid);
    if position('r280-0460' in v_def) > 0 then raise exception 'r280-0460: % is already the new body but its kept body is missing', p_fn; end if;
    v_def := regexp_replace(v_def, '^CREATE OR REPLACE FUNCTION public\.' || v_name || '\(', 'CREATE OR REPLACE FUNCTION public.' || v_name || '__pre0460(');
    if position(v_name || '__pre0460(' in v_def) = 0 then raise exception 'r280-0460: could not keep %', p_fn; end if;
    execute v_def;
  end if;
  execute format('revoke all on function %s from public', v_pre);
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', v_pre, r); end if;
  end loop;
end $$;
revoke all on function public._r460_keep(text) from public;

-- ---- 2) tables ------------------------------------------------------------------------------------------------------------------
create table if not exists public.eve_reminder_settings (
  org_id      uuid primary key references public.organizations(id) on delete cascade,
  enabled     boolean not null default false,
  send_hour   integer not null default 10,
  to_vendors  boolean not null default true,
  to_crew     boolean not null default true,
  wa_crew     boolean not null default true,
  wa_vendors  boolean not null default false,
  updated_at  timestamptz not null default now(),
  updated_by  uuid,
  constraint eve_reminder_settings_hour_chk460 check (send_hour between 6 and 21)
);

create table if not exists public.eve_reminder_outbox (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.organizations(id) on delete cascade,
  quote_id    uuid not null references public.quotes(id) on delete cascade,
  event_date  date not null,
  audience    text not null,
  channel     text not null,
  person_key  text not null,
  crew_id     uuid references public.crew_members(id) on delete set null,
  phone       text,
  recipient   text not null,
  name        text,
  dedupe_key  text not null,
  status      text not null default 'pending',
  reason      text,
  wamid       text,
  attempts    integer not null default 0,
  claimed_at  timestamptz,
  sent_at     timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint eve_reminder_outbox_audience_chk460 check (audience in ('vendor', 'crew')),
  constraint eve_reminder_outbox_channel_chk460 check (channel in ('email', 'whatsapp')),
  constraint eve_reminder_outbox_status_chk460 check (status in ('pending', 'sent', 'skipped', 'failed')),
  constraint eve_reminder_outbox_phone_chk460 check (phone is null or phone ~ '^[0-9]{8,15}$'),
  constraint eve_reminder_outbox_rcpt_chk460 check (char_length(recipient) between 6 and 320
    and ((channel = 'email' and recipient ~ '^[^[:space:]@<>",;:]{1,64}@[A-Za-z0-9.-]{1,190}[.][A-Za-z]{2,24}$') or (channel = 'whatsapp' and recipient ~ '^[0-9]{8,15}$'))),
  constraint eve_reminder_outbox_text_chk460 check (char_length(coalesce(name, '')) <= 120 and char_length(coalesce(reason, '')) <= 80
    and char_length(dedupe_key) <= 500 and char_length(person_key) <= 340 and (wamid is null or wamid ~ '^[A-Za-z0-9_.:=+/-]{1,160}$'))
);
create unique index if not exists eve_reminder_outbox_dedupe460 on public.eve_reminder_outbox (dedupe_key);
create index if not exists eve_reminder_outbox_pending460 on public.eve_reminder_outbox (created_at) where sent_at is null;
create index if not exists eve_reminder_outbox_quote460 on public.eve_reminder_outbox (quote_id, event_date);
create index if not exists eve_reminder_outbox_org_id_idx on public.eve_reminder_outbox (org_id);
create index if not exists eve_reminder_outbox_crew_id_idx on public.eve_reminder_outbox (crew_id);
create index if not exists eve_reminder_outbox_wamid460 on public.eve_reminder_outbox (wamid) where wamid is not null;

-- one row per event + event date: when the reminders started going out (the team notice is written once, from here)
create table if not exists public.eve_reminder_events (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.organizations(id) on delete cascade,
  quote_id    uuid not null references public.quotes(id) on delete cascade,
  event_date  date not null,
  vendors     integer not null default 0,
  crew        integer not null default 0,
  bell_posted boolean not null default false,
  chat_posted boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint eve_reminder_events_counts_chk460 check (vendors >= 0 and crew >= 0)
);
create unique index if not exists eve_reminder_events_uk460 on public.eve_reminder_events (quote_id, event_date);
create index if not exists eve_reminder_events_org_id_idx on public.eve_reminder_events (org_id);

-- RLS on, closed to the app (only the functions below and the server touch them), same guards as every studio table
do $$ declare t text; begin
  foreach t in array array['eve_reminder_settings', 'eve_reminder_outbox', 'eve_reminder_events'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public', t);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on table public.%I from anon', t); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on table public.%I from authenticated', t); end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant select on table public.%I to service_role', t); end if;
    if to_regprocedure('public.tg_studio_read_only()') is not null
       and not exists (select 1 from pg_trigger where tgrelid = ('public.' || t)::regclass and tgname = 'zzz_studio_read_only') then
      execute format('create trigger zzz_studio_read_only before insert or update or delete on public.%I for each row execute function public.tg_studio_read_only(''org_id'')', t);
    end if;
  end loop;
  foreach t in array array['eve_reminder_outbox', 'eve_reminder_events'] loop
    if to_regprocedure('public.tg_quote_org_match()') is not null
       and not exists (select 1 from pg_trigger where tgrelid = ('public.' || t)::regclass and tgname = 'zz_quote_org_match') then
      execute format('create trigger zz_quote_org_match before insert or update on public.%I for each row execute function public.tg_quote_org_match()', t);
    end if;
  end loop;
end $$;

-- trial retention (0184): the queue + the event rows go with the studio events, the settings are kept like the other settings.
-- Exact-text edit, once, only when the anchor is found exactly once (else left unchanged with a notice).
do $$ declare v_def text; begin
  if to_regprocedure('public._tr184_purge_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
    if position('''eve_reminder_outbox''' in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, '''vendor_offers'', ', ''))) / length('''vendor_offers'', ') <> 1 then
        raise notice '0460: _tr184_purge_tables has an unexpected body - left unchanged';
      else execute replace(v_def, '''vendor_offers'', ', '''eve_reminder_outbox'', ''eve_reminder_events'', ''vendor_offers'', '); end if;
    end if;
  end if;
  if to_regprocedure('public._tr184_keep_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
    if position('''eve_reminder_settings''' in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, '''task_reminder_settings'', ', ''))) / length('''task_reminder_settings'', ') <> 1 then
        raise notice '0460: _tr184_keep_tables has an unexpected body - left unchanged';
      else execute replace(v_def, '''task_reminder_settings'', ', '''task_reminder_settings'', ''eve_reminder_settings'', '); end if;
    end if;
  end if;
end $$;

-- R236 (0402) send ledger: a sent row whose mark failed is never sent twice - the new lane is added (constraint widened, old rows stay valid)
do $$ declare v_def text; begin
  if to_regclass('public.ops_send_ledger') is not null and to_regprocedure('public._ops402_lane(text)') is not null then
    select pg_get_constraintdef(c.oid) into v_def from pg_constraint c where c.conrelid = 'public.ops_send_ledger'::regclass and c.conname = 'ops_send_ledger_lane_chk410';
    if v_def is not null and position('eve_reminder' in v_def) = 0 then
      alter table public.ops_send_ledger drop constraint ops_send_ledger_lane_chk410;
      alter table public.ops_send_ledger add constraint ops_send_ledger_lane_chk410 check (lane in ('comms', 'trial_reminder', 'trial_retention', 'assign', 'task_wa',
        'delivery', 'vendor_request', 'vendor_bill', 'runsheet', 'staff_email', 'staff_update', 'cantwork', 'enquiry', 'helm_notice', 'welcome', 'invite', 'security',
        'pkg', 'billing', 'eve_reminder'));
    end if;
    perform public._r460_keep('public._ops402_lane(text)');
    -- the kept body is called by the new one: the same callers keep working
    if exists (select 1 from pg_roles where rolname = 'service_role') and has_function_privilege('service_role', 'public._ops402_lane(text)', 'execute') then
      grant execute on function public._ops402_lane__pre0460(text) to service_role;
    end if;
  end if;
end $$;
do $$ begin
  if to_regprocedure('public._ops402_lane__pre0460(text)') is not null then
    execute $f$
create or replace function public._ops402_lane(p_lane text)
returns text[] language sql immutable set search_path = '' as $b$
  -- r280-0460: + eve_reminder (the day-before reminders queue), every other lane as before
  select case when p_lane = 'eve_reminder' then array['eve_reminder_outbox', 'sent_at'] else public._ops402_lane__pre0460(p_lane) end;
$b$ $f$;
  end if;
end $$;

-- ---- 3) helpers -------------------------------------------------------------------------------------------------------------------
-- the studio settings (defaults when it never saved any)
create or replace function public._r460_cfg(p_org uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  -- r280-0460
  select coalesce((select jsonb_build_object('enabled', s.enabled, 'send_hour', s.send_hour, 'to_vendors', s.to_vendors, 'to_crew', s.to_crew,
                     'wa_crew', s.wa_crew, 'wa_vendors', s.wa_vendors, 'saved', true) from public.eve_reminder_settings s where s.org_id = p_org),
                  jsonb_build_object('enabled', false, 'send_hour', 10, 'to_vendors', true, 'to_crew', true, 'wa_crew', true, 'wa_vendors', false, 'saved', false));
$$;

-- the studio may send for this event right now (live event, paid studio, not the sample studio)
create or replace function public._r460_may_send(p_org uuid, p_quote uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r280-0460
  select p_org is not null and coalesce(public._r361_live(p_org, p_quote), false) and not coalesce(public._sample_outbound_blocked(p_org, null), false)
     and exists (select 1 from public.quotes q where q.id = p_quote and q.org_id = p_org and q.status = 'confirmed' and coalesce(q.lifecycle_stage, '') <> 'closed');
$$;

-- a vendor request that counts: accepted, not replaced, its booking (when there is one) not cancelled
create or replace function public._r460_vendor_ok(p_r public.vendor_requests)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r280-0460
  select p_r.status = 'accepted' and p_r.replaced_by is null
     and (p_r.booking_id is null or exists (select 1 from public.event_resources b where b.id = p_r.booking_id and b.status <> 'cancelled'));
$$;

-- a crew member who must get nothing: staff record switched off, or a deactivated team member (by login or by phone)
create or replace function public._r460_crew_off(p_org uuid, p_crew uuid, p_phone text)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r280-0460
  select coalesce((select not cm.active or public._r283_is_off(cm.profile_id, p_org) from public.crew_members cm where cm.id = p_crew and cm.org_id = p_org), false)
      or (p_phone is not null and coalesce(public._r283_off_phone(p_org, p_phone), false));
$$;

-- queue one row (once per person + channel + event date, and once per dedupe key) - true when this call queued it
create or replace function public._r460_queue(p_org uuid, p_quote uuid, p_date date, p_aud text, p_channel text, p_rcpt text, p_person text,
  p_crew uuid, p_phone text, p_name text)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460
declare v uuid;
begin
  -- one message per person and channel: a second address / phone of the same person (another request of the same vendor) is not used
  if exists (select 1 from public.eve_reminder_outbox o where o.quote_id = p_quote and o.event_date = p_date and o.audience = p_aud
               and o.channel = p_channel and o.person_key = left(p_person, 340)) then return false; end if;
  insert into public.eve_reminder_outbox (org_id, quote_id, event_date, audience, channel, person_key, crew_id, phone, recipient, name, dedupe_key)
  values (p_org, p_quote, p_date, p_aud, p_channel, left(p_person, 340), p_crew, p_phone, p_rcpt, left(nullif(btrim(coalesce(p_name, '')), ''), 120),
          'evr460:' || p_quote::text || ':' || to_char(p_date, 'YYYY-MM-DD') || ':' || p_aud || ':' || p_channel || ':' || lower(p_rcpt))
  on conflict (dedupe_key) do nothing returning id into v;
  return v is not null;
end $$;

-- the open tasks of one person on one event (given or accepted, in-house), by staff id or phone
create or replace function public._r460_tasks(p_org uuid, p_quote uuid, p_crew uuid, p_phone text)
returns jsonb language sql stable security definer set search_path = '' as $$
  -- r280-0460: [{ title, time, day, pending }] at most 30, in start order - never a phone number or an address
  select coalesce(jsonb_agg(jsonb_build_object('title', public._r338_f(x.title, 100), 'time', public._r338_time(x.planned_start, p_org),
           'day', public._r338_day(x.planned_start, p_org), 'pending', x.status = 'assigned') order by x.planned_start nulls last, x.seq nulls last, x.title), '[]'::jsonb)
    from (select t.title, t.planned_start, t.seq, t.status from public.event_tasks t
           where t.quote_id = p_quote and t.org_id = p_org and t.status in ('assigned', 'accepted') and coalesce(t.assignee_kind, 'in_house') = 'in_house'
             and ((p_crew is not null and t.crew_id = p_crew) or (p_phone is not null and public._assign132_phone(t.assignee_phone) = p_phone))
           order by t.planned_start nulls last, t.seq nulls last limit 30) x;
$$;

-- ---- 4) THE hourly job ------------------------------------------------------------------------------------------------------------
create or replace function public.eve_reminders_tick(p_now timestamptz default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460: pg_cron every hour. Queues only - comms-dispatch sends. p_now: tests only (server-only function).
-- Only studios that switched it on are read at all (inner join on the settings).
declare v_now timestamptz := coalesce(p_now, now()); r record; vr public.vendor_requests; t record; v_local timestamp; v_wa boolean;
        v_email text; v_phone text; v_p jsonb; v_hit boolean; n_v integer; n_c integer; v_rows integer := 0; v_events integer := 0;
        v_ev jsonb; v_txt text; v_new boolean; v_conv uuid; v_eid uuid;
begin
  for r in
    select q.id as quote_id, q.org_id, q.event_date, s.send_hour, s.to_vendors, s.to_crew, s.wa_crew, s.wa_vendors
      from public.eve_reminder_settings s
      join public.quotes q on q.org_id = s.org_id
     where s.enabled and q.status = 'confirmed' and q.deleted_at is null and not coalesce(q.is_demo, false)
       and coalesce(q.lifecycle_stage, '') <> 'closed' and q.event_date is not null
       and q.event_date between (v_now at time zone 'UTC')::date and (v_now at time zone 'UTC')::date + 2
  loop
    begin
      v_local := v_now at time zone coalesce(nullif(public._r23_tz(r.org_id), ''), 'Asia/Kolkata');
      if r.event_date <> v_local::date + 1 then continue; end if;                                   -- tomorrow in the studio zone
      if extract(hour from v_local) < r.send_hour or extract(hour from v_local) >= 22 then continue; end if;   -- from the studio hour, never late at night
      if not public._r460_may_send(r.org_id, r.quote_id) then continue; end if;                      -- free trial / sample / closed: nothing
      v_wa := coalesce(public._r337_wa_ready(r.org_id), false);
      n_v := 0; n_c := 0;
      -- vendors: one message per contact, all their confirmed requests of this event together (built at send time)
      if r.to_vendors then
        for vr in select x.* from public.vendor_requests x where x.quote_id = r.quote_id and x.org_id = r.org_id order by x.when_at nulls last, x.created_at loop
          if not public._r460_vendor_ok(vr) then continue; end if;
          v_hit := false;
          v_email := public._r361_email(vr.contact_email);
          if v_email is not null and public._vr256_block(vr, v_email) is null then
            v_hit := public._r460_queue(r.org_id, r.quote_id, r.event_date, 'vendor', 'email', v_email, coalesce(vr.vendor_id::text, lower(v_email)), null, null, vr.vendor_name) or v_hit;
          end if;
          v_phone := public._assign132_phone(vr.contact_phone);
          if v_wa and r.wa_vendors and v_phone is not null and public._vr256_block(vr, v_phone) is null then
            v_hit := public._r460_queue(r.org_id, r.quote_id, r.event_date, 'vendor', 'whatsapp', v_phone, coalesce(vr.vendor_id::text, lower(v_email), v_phone), null, v_phone, vr.vendor_name) or v_hit;
          end if;
          if v_hit then n_v := n_v + 1; end if;
        end loop;
      end if;
      -- crew: one message per person with an open task on this event
      if r.to_crew then
        for t in
          select distinct on (coalesce(et.crew_id::text, public._assign132_phone(et.assignee_phone)))
                 et.crew_id, et.assignee_name, public._assign132_phone(coalesce(et.assignee_phone, cm.phone)) as phone, cm.active as active
            from public.event_tasks et
            left join public.crew_members cm on cm.id = et.crew_id and cm.org_id = et.org_id
           where et.quote_id = r.quote_id and et.org_id = r.org_id and et.status in ('assigned', 'accepted')
             and coalesce(et.assignee_kind, 'in_house') = 'in_house'
             and (et.crew_id is not null or public._assign132_phone(et.assignee_phone) is not null)
           order by coalesce(et.crew_id::text, public._assign132_phone(et.assignee_phone)), et.planned_start nulls last
        loop
          if t.crew_id is not null and not coalesce(t.active, false) then continue; end if;   -- deactivated staff record: nothing
          if public._r460_crew_off(r.org_id, t.crew_id, t.phone) then continue; end if;          -- deactivated team member (login): nothing
          v_hit := false;
          v_p := public._r361_person(r.org_id, t.crew_id, t.phone);                             -- null for a deactivated login / no address
          if v_p is not null and v_p ->> 'email' is not null then
            v_hit := public._r460_queue(r.org_id, r.quote_id, r.event_date, 'crew', 'email', v_p ->> 'email', coalesce((v_p ->> 'crew_id'), t.crew_id::text, t.phone),
              coalesce((v_p ->> 'crew_id')::uuid, t.crew_id), t.phone, coalesce(v_p ->> 'name', t.assignee_name)) or v_hit;
          end if;
          if v_wa and r.wa_crew and t.phone is not null then
            v_hit := public._r460_queue(r.org_id, r.quote_id, r.event_date, 'crew', 'whatsapp', t.phone, coalesce((v_p ->> 'crew_id'), t.crew_id::text, t.phone),
              coalesce((v_p ->> 'crew_id')::uuid, t.crew_id), t.phone, coalesce(v_p ->> 'name', t.assignee_name)) or v_hit;
          end if;
          if v_hit then n_c := n_c + 1; end if;
        end loop;
      end if;
      if n_v + n_c = 0 then continue; end if;
      v_rows := v_rows + n_v + n_c;
      -- the team is told once per event + date (later additions only raise the counts)
      v_eid := null;
      insert into public.eve_reminder_events (org_id, quote_id, event_date, vendors, crew) values (r.org_id, r.quote_id, r.event_date, n_v, n_c)
        on conflict (quote_id, event_date) do nothing returning id into v_eid;
      v_new := v_eid is not null;
      if not v_new then
        update public.eve_reminder_events set vendors = vendors + n_v, crew = crew + n_c, updated_at = now() where quote_id = r.quote_id and event_date = r.event_date;
        continue;
      end if;
      v_events := v_events + 1;
      v_ev := public._r338_event(r.quote_id);
      v_txt := left('Day-before reminders are going out for ' || coalesce(v_ev ->> 'event', 'tomorrow''s event') || ': '
        || case when n_v > 0 then n_v || ' vendor' || case when n_v = 1 then '' else 's' end else '' end
        || case when n_v > 0 and n_c > 0 then ' and ' else '' end
        || case when n_c > 0 then n_c || ' crew' else '' end
        || ' (e-mail' || case when v_wa and ((n_v > 0 and r.wa_vendors) or (n_c > 0 and r.wa_crew)) then ' / WhatsApp' else '' end || '). See who got one on the Day before checklist.', 400);
      begin   -- the bell row never blocks the queue
        insert into public.notifications (quote_id, channel, kind, status, detail, org_id)
          values (r.quote_id, 'in_app', 'event_reminder', 'simulated',
                  jsonb_build_object('label', v_txt, 'milestone', 'eve_sent', 'event_date', r.event_date, 'vendors', n_v, 'crew', n_c, 'via', 'comms', 'source', '0460'), r.org_id);
        update public.eve_reminder_events set bell_posted = true where id = v_eid;
      exception when others then raise warning 'r280-0460: bell row skipped (%)', sqlstate;
      end;
      begin   -- and in the event team chat group, when there is one (never the broadcast channel)
        select c.id into v_conv from public.chat_conversations c where c.quote_id = r.quote_id and c.org_id = r.org_id and c.kind = 'group' limit 1;
        if v_conv is not null then
          insert into public.chat_messages (conversation_id, org_id, sender_id, kind, body) values (v_conv, r.org_id, null, 'system', v_txt);
          update public.eve_reminder_events set chat_posted = true where id = v_eid;
          begin update public.chat_conversations set last_message_at = now() where id = v_conv; exception when others then null; end;
        end if;
      exception when others then raise warning 'r280-0460: chat post skipped (%)', sqlstate;
      end;
    exception when others then
      raise warning 'r280-0460: event % skipped (%)', r.quote_id, sqlstate;
    end;
  end loop;
  return jsonb_build_object('queued', v_rows, 'events', v_events);
end $$;

-- ---- 5) the sender side (service role): claim + mark ----------------------------------------------------------------------------------
-- every row is checked again here - what is sent is built here (the facts of now). Links are minted here, never stored in the row.
create or replace function public.eve_reminder_claim(p_limit integer default 25, p_channel text default 'email')
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460
declare o record; q record; v_out jsonb := '[]'::jsonb; v_ok boolean; v_cfg jsonb; v_ev jsonb; v_items jsonb; v_tasks jsonb; v_link text; v_tok text;
        vr public.vendor_requests; v_conf jsonb; v_ident jsonb; v_local date; v_reason text;
begin
  if p_channel not in ('email', 'whatsapp') then raise exception 'bad channel' using errcode = '22023'; end if;
  update public.eve_reminder_outbox set status = 'failed', reason = 'too_many_attempts', sent_at = now(), updated_at = now()
   where sent_at is null and status = 'pending' and channel = p_channel and attempts >= 5;
  update public.eve_reminder_outbox set status = 'skipped', reason = 'too_old', sent_at = now(), updated_at = now()
   where sent_at is null and status = 'pending' and channel = p_channel and (created_at < now() - interval '20 hours' or event_date < (now() at time zone 'UTC')::date);
  for o in select x.* from public.eve_reminder_outbox x
            where x.sent_at is null and x.status = 'pending' and x.channel = p_channel
              and (x.claimed_at is null or x.claimed_at < now() - interval '10 minutes')
            order by x.created_at limit greatest(1, least(coalesce(p_limit, 25), 100)) for update of x skip locked
  loop
    v_reason := null;
    select qq.id, qq.event_date, qq.event_time, qq.event_type into q from public.quotes qq where qq.id = o.quote_id and qq.org_id = o.org_id;
    v_cfg := public._r460_cfg(o.org_id);
    v_local := (now() at time zone coalesce(nullif(public._r23_tz(o.org_id), ''), 'Asia/Kolkata'))::date;
    if q.id is null or not public._r460_may_send(o.org_id, o.quote_id) then v_reason := 'event_or_studio';
    elsif q.event_date is distinct from o.event_date or o.event_date <> v_local + 1 then v_reason := 'not_tomorrow';
    elsif not coalesce((v_cfg ->> 'enabled')::boolean, false) or not coalesce((v_cfg ->> case when o.audience = 'vendor' then 'to_vendors' else 'to_crew' end)::boolean, false)
          or (o.channel = 'whatsapp' and not coalesce((v_cfg ->> case when o.audience = 'vendor' then 'wa_vendors' else 'wa_crew' end)::boolean, false)) then v_reason := 'switched_off';
    elsif o.channel = 'whatsapp' and exists (select 1 from public.whatsapp_opt_outs x where x.phone = o.recipient and x.opted_out and (x.org_id is null or x.org_id = o.org_id)) then v_reason := 'opted_out';
    end if;
    v_ev := public._r338_event(o.quote_id);
    v_items := '[]'::jsonb; v_tasks := '[]'::jsonb; v_link := null;
    if v_reason is null and o.audience = 'vendor' then
      for vr in select x.* from public.vendor_requests x where x.quote_id = o.quote_id and x.org_id = o.org_id
                  and (coalesce(x.vendor_id::text, lower(public._r361_email(x.contact_email)), public._assign132_phone(x.contact_phone)) = o.person_key
                       or case when o.channel = 'email' then lower(public._r361_email(x.contact_email)) = lower(o.recipient) else public._assign132_phone(x.contact_phone) = o.recipient end)
                order by x.when_at nulls last, x.created_at limit 10 loop
        if not public._r460_vendor_ok(vr) or public._vr256_block(vr, o.recipient) is not null then continue; end if;
        v_conf := public._r447_confirmed(vr);
        v_tok := public._vr256_issue(vr, o.channel) ->> 'token';
        v_items := v_items || jsonb_build_array(jsonb_build_object(
          'what', public._r338_f(vr.what, 200),
          'lines', (select coalesce(jsonb_agg(jsonb_build_object('name', public._r338_f(l ->> 'name', 120), 'qty', l -> 'qty', 'unit', l -> 'unit')), '[]'::jsonb)
                      from jsonb_array_elements(coalesce(v_conf -> 'lines', public._r447_lines(vr, false, false), '[]'::jsonb)) l),
          'when_day', public._r338_day(vr.when_at, o.org_id), 'when_time', public._r338_time(vr.when_at, o.org_id),
          'where', nullif(public._r338_f(vr.where_text, 200), '-'), 'token', case when v_tok ~ '^[0-9a-f]{64}$' then v_tok end));
      end loop;
      if jsonb_array_length(v_items) = 0 then v_reason := 'vendor_not_confirmed'; end if;
    elsif v_reason is null then
      v_tasks := public._r460_tasks(o.org_id, o.quote_id, o.crew_id, o.phone);
      if public._r460_crew_off(o.org_id, o.crew_id, o.phone) or (o.channel = 'email' and coalesce(public._r283_off_email(o.org_id, o.recipient), false)) then v_reason := 'deactivated';
      elsif jsonb_array_length(v_tasks) = 0 then v_reason := 'no_open_tasks';
      else
        v_link := case when o.crew_id is not null then public._r363_link(o.org_id, o.crew_id) end;
        if v_link is not null then v_link := v_link || '&event=' || o.quote_id::text;
        else v_link := public._r338_link(o.quote_id, o.org_id, o.phone); end if;
      end if;
    end if;
    if v_reason is not null then
      update public.eve_reminder_outbox set status = 'skipped', reason = v_reason, sent_at = now(), updated_at = now() where id = o.id;
      continue;
    end if;
    select jsonb_build_object('from_name', cs.email_from_name, 'reply_to', cs.email_reply_to) into v_ident from public.comms_settings cs where cs.org_id = o.org_id;
    update public.eve_reminder_outbox set claimed_at = now(), attempts = attempts + 1, updated_at = now() where id = o.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', o.id, 'org_id', o.org_id, 'channel', o.channel, 'audience', o.audience, 'to', o.recipient,
      'name', public._r338_f(split_part(btrim(coalesce(o.name, '')), ' ', 1), 60),
      'studio', (select g.name from public.organizations g where g.id = o.org_id),
      'event', case when o.audience = 'vendor' then coalesce(public._r300_event_label(q.event_type), 'Event') else v_ev ->> 'event' end,
      'date', to_char(q.event_date, 'FMDD Mon YYYY'), 'time', nullif(btrim(coalesce(q.event_time, '')), ''), 'venue', v_ev ->> 'venue',
      'items', v_items, 'tasks', v_tasks, 'link_path', v_link, 'identity', coalesce(v_ident, '{}'::jsonb)));
  end loop;
  return v_out;
end $$;

create or replace function public.eve_reminder_mark(p_id uuid, p_status text, p_wamid text default null, p_reason text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460: sent / skipped / failed / retry (back to the queue). Only a row not marked yet changes, so a repeat is harmless.
begin
  if p_status = 'retry' then
    update public.eve_reminder_outbox set claimed_at = null, reason = left(p_reason, 80), updated_at = now() where id = p_id and status = 'pending' and sent_at is null;
    return; end if;
  if p_status not in ('sent', 'skipped', 'failed') then raise exception 'invalid_status' using errcode = '22023'; end if;
  update public.eve_reminder_outbox set status = p_status, wamid = case when p_wamid ~ '^[A-Za-z0-9_.:=+/-]{1,160}$' then p_wamid end,
         reason = left(p_reason, 80), sent_at = now(), updated_at = now()
   where id = p_id and sent_at is null;
end $$;

-- ---- 6) Settings + the Day before line (signed-in members, own studio only) -----------------------------------------------------------
create or replace function public.eve_reminder_settings_get()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r280-0460: Settings view or Staff view
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not (coalesce(public.has_area('controls', 'view'), false) or coalesce(public.has_area('staff', 'view'), false)) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  return public._r460_cfg(v_org) || jsonb_build_object('can_edit', coalesce(public.has_area('controls', 'edit'), false), 'wa_ready', coalesce(public._r337_wa_ready(v_org), false),
    'trial_no_send', coalesce(public._sample_outbound_blocked(v_org, null), false) or coalesce(public._tb179_no_send(v_org), false));
end $$;

-- everything but on / off (that is Settings - Automations, automation_switch)
create or replace function public.eve_reminder_settings_set(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460: Settings edit only - validated here (the table checks again)
declare v_org uuid := public.current_org_id(); c jsonb; v_hour integer;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_area('controls', 'edit'), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if coalesce(public._trial_locked(v_org), false) then raise exception 'This studio is read-only' using errcode = '25006'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'invalid_settings' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_object_keys(p) k where k not in ('send_hour', 'to_vendors', 'to_crew', 'wa_crew', 'wa_vendors')) then
    raise exception 'invalid_settings' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_each(p) e where e.key <> 'send_hour' and jsonb_typeof(e.value) <> 'boolean') then raise exception 'invalid_settings' using errcode = '22023'; end if;
  c := public._r460_cfg(v_org);
  if p ? 'send_hour' then
    if jsonb_typeof(p -> 'send_hour') <> 'number' or (p ->> 'send_hour') !~ '^[0-9]{1,2}$' or (p ->> 'send_hour')::integer not between 6 and 21 then
      raise exception 'invalid_hour' using errcode = '22023'; end if;
    v_hour := (p ->> 'send_hour')::integer;
  else v_hour := (c ->> 'send_hour')::integer; end if;
  insert into public.eve_reminder_settings as s (org_id, enabled, send_hour, to_vendors, to_crew, wa_crew, wa_vendors, updated_at, updated_by)
  values (v_org, (c ->> 'enabled')::boolean, v_hour,
          coalesce((p ->> 'to_vendors')::boolean, (c ->> 'to_vendors')::boolean), coalesce((p ->> 'to_crew')::boolean, (c ->> 'to_crew')::boolean),
          coalesce((p ->> 'wa_crew')::boolean, (c ->> 'wa_crew')::boolean), coalesce((p ->> 'wa_vendors')::boolean, (c ->> 'wa_vendors')::boolean), now(), auth.uid())
  on conflict (org_id) do update set send_hour = excluded.send_hour, to_vendors = excluded.to_vendors, to_crew = excluded.to_crew,
    wa_crew = excluded.wa_crew, wa_vendors = excluded.wa_vendors, updated_at = now(), updated_by = auth.uid();
  begin
    insert into public.audit_log (actor, action, entity, entity_id, changed, org_id)
      values (auth.uid(), 'eve_reminders.settings', 'automation', 'eve_reminders', jsonb_build_object('from', c - 'saved', 'to', public._r460_cfg(v_org) - 'saved'), v_org);
  exception when others then raise warning 'r280-0460: audit skipped (%)', sqlstate;
  end;
  return public.eve_reminder_settings_get();
end $$;

-- the Day before checklist line: who was reminded for this event (counts and times only - never an address or a phone number)
create or replace function public.eve_reminder_status(p_quote uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r280-0460: Staff, Vendors or Event-day command view - own studio only
declare v_org uuid := public.current_org_id(); q record; v_cfg jsonb; v_pp jsonb; v_first timestamptz; v_tz text;
begin
  if auth.uid() is null or v_org is null or not (coalesce(public.has_area('staff', 'view'), false) or coalesce(public.has_area('vendors', 'view'), false)
     or coalesce(public.has_area('command', 'view'), false)) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  select x.id, x.event_date into q from public.quotes x where x.id = p_quote and x.org_id = v_org;
  if q.id is null then return null; end if;
  v_cfg := public._r460_cfg(v_org);
  v_tz := coalesce(nullif(public._r23_tz(v_org), ''), 'Asia/Kolkata');
  -- one state per person: sent beats waiting beats failed beats not sent
  select coalesce(jsonb_object_agg(a.audience, jsonb_build_object('people', a.people, 'sent', a.sent, 'waiting', a.waiting, 'failed', a.failed, 'not_sent', a.not_sent)), '{}'::jsonb),
         min(a.first_sent)
    into v_pp, v_first
    from (select p.audience, count(*)::integer as people, count(*) filter (where p.best = 4)::integer as sent, count(*) filter (where p.best = 3)::integer as waiting,
                 count(*) filter (where p.best = 2)::integer as failed, count(*) filter (where p.best = 1)::integer as not_sent, min(p.first_sent) as first_sent
            from (select o.audience, o.person_key, max(case o.status when 'sent' then 4 when 'pending' then 3 when 'failed' then 2 else 1 end) as best,
                         min(o.sent_at) filter (where o.status = 'sent') as first_sent
                    from public.eve_reminder_outbox o where o.quote_id = q.id and o.org_id = v_org and o.event_date = q.event_date
                   group by o.audience, o.person_key) p
           group by p.audience) a;
  return jsonb_build_object('enabled', v_cfg -> 'enabled', 'send_hour', v_cfg -> 'send_hour', 'to_vendors', v_cfg -> 'to_vendors', 'to_crew', v_cfg -> 'to_crew',
    'event_date', q.event_date, 'vendor', coalesce(v_pp -> 'vendor', '{}'::jsonb), 'crew', coalesce(v_pp -> 'crew', '{}'::jsonb),
    'first_sent_text', case when v_first is null then null else to_char(v_first at time zone v_tz, 'FMHH12:MI AM, FMDD Mon') end,
    'trial_no_send', coalesce(public._sample_outbound_blocked(v_org, null), false) or coalesce(public._tb179_no_send(v_org), false));
end $$;

-- ---- 7) Settings - Automations: the on / off switch (eve_reminders) -------------------------------------------------------------------
do $$ begin
  perform public._r460_keep('public.automation_overview()');
  perform public._r460_keep('public.automation_switch(text,boolean)');
end $$;

create or replace function public.automation_overview()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r280-0460: the r259-0447 overview + day-before reminders to vendors and crew (eve_reminders) and their hour
declare v jsonb := public.automation_overview__pre0460(); c jsonb := public._r460_cfg(public.current_org_id());
begin
  if v is null or jsonb_typeof(v) <> 'object' then return v; end if;
  v := jsonb_set(v, '{on,eve_reminders}', to_jsonb(coalesce((c ->> 'enabled')::boolean, false)), true);
  if jsonb_typeof(v -> 'details') = 'object' then v := jsonb_set(v, '{details,eve_hour}', c -> 'send_hour', true); end if;
  return v;
end $$;

create or replace function public.automation_switch(p_key text, p_on boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r280-0460: eve_reminders is written here, every other key goes to the r259-0447 body unchanged
declare v_org uuid := public.current_org_id(); v_me uuid := auth.uid(); v_old boolean;
begin
  if p_key is distinct from 'eve_reminders' then return public.automation_switch__pre0460(p_key, p_on); end if;
  if v_me is null or v_org is null or coalesce(public.user_role(), '') = 'client' or not public.has_area('controls', 'edit') then
    raise exception 'Only a studio admin (or someone allowed to edit Settings) can switch automations on or off.' using errcode = '42501'; end if;
  if coalesce(public._trial_locked(v_org), false) then raise exception 'This studio is read-only' using errcode = '25006'; end if;
  if p_on is null then raise exception 'Choose on or off.' using errcode = '22023'; end if;
  v_old := coalesce((public._r460_cfg(v_org) ->> 'enabled')::boolean, false);
  insert into public.eve_reminder_settings as s (org_id, enabled, updated_at, updated_by) values (v_org, p_on, now(), v_me)
  on conflict (org_id) do update set enabled = excluded.enabled, updated_at = now(), updated_by = v_me;
  begin
    insert into public.audit_log (actor, action, entity, entity_id, changed, org_id)
      values (v_me, 'automation.switch', 'automation', p_key, jsonb_build_object('key', p_key, 'from', v_old, 'to', p_on), v_org);
  exception when others then raise warning 'r280-0460: audit skipped (%)', sqlstate;
  end;
  return public.automation_overview();
end $$;

-- ---- 8) privileges ------------------------------------------------------------------------------------------------------------------
do $$ declare f text; r text; begin
  foreach f in array array['public._r460_cfg(uuid)', 'public._r460_may_send(uuid,uuid)', 'public._r460_vendor_ok(public.vendor_requests)',
      'public._r460_queue(uuid,uuid,date,text,text,text,text,uuid,text,text)', 'public._r460_tasks(uuid,uuid,uuid,text)', 'public._r460_keep(text)', 'public._r460_crew_off(uuid,uuid,text)',
      'public.eve_reminders_tick(timestamp with time zone)', 'public.eve_reminder_claim(integer,text)', 'public.eve_reminder_mark(uuid,text,text,text)',
      'public.eve_reminder_settings_get()', 'public.eve_reminder_settings_set(jsonb)', 'public.eve_reminder_status(uuid)'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    foreach f in array array['public.eve_reminder_settings_get()', 'public.eve_reminder_settings_set(jsonb)', 'public.eve_reminder_status(uuid)',
                             'public.automation_overview()', 'public.automation_switch(text,boolean)'] loop
      execute 'grant execute on function ' || f || ' to authenticated';
    end loop;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    foreach f in array array['public.eve_reminders_tick(timestamp with time zone)', 'public.eve_reminder_claim(integer,text)', 'public.eve_reminder_mark(uuid,text,text,text)'] loop
      execute 'grant execute on function ' || f || ' to service_role';
    end loop;
  end if;
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke all on function public.automation_overview() from anon';
    execute 'revoke all on function public.automation_switch(text,boolean) from anon';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers (num, name) values (460, '0460_r280_eve_reminders') on conflict (num) do nothing;
  end if;
end $$;

-- ---- 9) the hourly job (only where pg_cron exists, re-run keeps one job) -----------------------------------------------------------------
-- what the CHECK shows about the job (text, never fails)
create or replace function public._r460_job()
returns text language plpgsql stable security definer set search_path = '' as $$
-- r280-0460
declare v text;
begin
  if to_regclass('cron.job') is null then return 'no pg_cron here - run select public.eve_reminders_tick() every hour'; end if;
  begin
    execute 'select string_agg(j.schedule, '' / '' order by j.jobid) from cron.job j where j.jobname = ''helm-eve-reminders''' into v;
  exception when others then v := null;
  end;
  return coalesce('helm-eve-reminders at ' || v, 'job MISSING');
end $$;
revoke all on function public._r460_job() from public;
do $$ declare r text; begin
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function public._r460_job() from %I', r); end if;
  end loop;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null and to_regprocedure('cron.schedule(text,text,text)') is not null then
    if not exists (select 1 from cron.job where jobname = 'helm-eve-reminders') then
      perform cron.schedule('helm-eve-reminders', '5 * * * *', 'select public.eve_reminders_tick()');
    end if;
  else
    raise notice '0460: pg_cron not available - schedule select public.eve_reminders_tick() every hour yourself';
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true ----------------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 the three tables exist, RLS on, closed to the app', to_regclass('public.eve_reminder_settings') is not null and to_regclass('public.eve_reminder_outbox') is not null
      and to_regclass('public.eve_reminder_events') is not null
      and (select bool_and(c2.relrowsecurity) from pg_class c2 where c2.oid in ('public.eve_reminder_settings'::regclass, 'public.eve_reminder_outbox'::regclass, 'public.eve_reminder_events'::regclass))
      and not has_table_privilege('authenticated', 'public.eve_reminder_outbox', 'select') and not has_table_privilege('anon', 'public.eve_reminder_outbox', 'select')
      and not has_table_privilege('authenticated', 'public.eve_reminder_settings', 'select') and not has_table_privilege('authenticated', 'public.eve_reminder_events', 'select')),
  ('02 OFF by default (no studio is switched on by this file)', (select column_default from information_schema.columns where table_schema = 'public'
      and table_name = 'eve_reminder_settings' and column_name = 'enabled') = 'false'),
  ('03 one message per event, person, channel and date', exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'eve_reminder_outbox_dedupe460')
      and not exists (select 1 from public.eve_reminder_outbox group by dedupe_key having count(*) > 1)),
  ('04 tenant + read-only guards on the queue', (to_regprocedure('public.tg_quote_org_match()') is null or exists (select 1 from pg_trigger where tgrelid = 'public.eve_reminder_outbox'::regclass and tgname = 'zz_quote_org_match'))
      and (to_regprocedure('public.tg_studio_read_only()') is null or exists (select 1 from pg_trigger where tgrelid = 'public.eve_reminder_outbox'::regclass and tgname = 'zzz_studio_read_only'))),
  ('05 the job, claim and mark: server only', not has_function_privilege('authenticated', 'public.eve_reminders_tick(timestamp with time zone)', 'execute')
      and not has_function_privilege('authenticated', 'public.eve_reminder_claim(integer,text)', 'execute') and not has_function_privilege('anon', 'public.eve_reminder_mark(uuid,text,text,text)', 'execute')
      and (not exists (select 1 from pg_roles where rolname = 'service_role') or has_function_privilege('service_role', 'public.eve_reminder_claim(integer,text)', 'execute'))),
  ('06 settings + status for signed-in members (rights checked inside), not anon', has_function_privilege('authenticated', 'public.eve_reminder_settings_get()', 'execute')
      and has_function_privilege('authenticated', 'public.eve_reminder_status(uuid)', 'execute') and not has_function_privilege('anon', 'public.eve_reminder_settings_set(jsonb)', 'execute')),
  ('07 trial studios, samples and closed events never queue', position('_r460_may_send' in pg_get_functiondef('public.eve_reminders_tick(timestamp with time zone)'::regprocedure)) > 0
      and position('_sample_outbound_blocked' in pg_get_functiondef('public._r460_may_send(uuid,uuid)'::regprocedure)) > 0
      and position('_r361_live' in pg_get_functiondef('public._r460_may_send(uuid,uuid)'::regprocedure)) > 0),
  ('08 Automations switch wrapped once (old bodies kept)', to_regprocedure('public.automation_overview__pre0460()') is not null
      and to_regprocedure('public.automation_switch__pre0460(text,boolean)') is not null
      and position('r280-0460' in pg_get_functiondef('public.automation_switch(text,boolean)'::regprocedure)) > 0),
  ('09 the free-trial clean-up knows the tables', to_regprocedure('public._tr184_purge_tables()') is null
      or ('eve_reminder_outbox' = any (public._tr184_purge_tables()) and 'eve_reminder_events' = any (public._tr184_purge_tables()) and 'eve_reminder_settings' = any (public._tr184_keep_tables()))),
  ('10 INFO hourly job: ' || public._r460_job(), true)
) c("check", ok);
commit;
