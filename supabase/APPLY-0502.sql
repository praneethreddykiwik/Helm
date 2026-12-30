-- APPLY-0502 - R326 round 2: re-open only a closed event (back to its earlier stage), no new client link for a cancelled / closed
-- event, the menu lock and the closed-event lock on the server, client / crew / worker Inbox shows only their own notices, a plain
-- "not allowed" for the event brief, checked capacity / advance settings, a plain client message when text codes cannot be sent.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0501. STAGING first, then HELM-PROD-MUMBAI.
-- No table, column or stored row is changed (five allowed stage moves are added). The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0502_r326_round2.sql - R326 round-2 test findings (28 Dec 2026): re-open rules, client links on cancelled / closed events,
-- the menu lock and the closed-event lock on the server, inbox for client / crew / worker, a plain "not allowed" for the
-- event brief, checked capacity / advance settings and a plain client message when text codes cannot be sent.
-- Forward-only, additive, safe to run twice. ASCII only. No table, column, policy or stored row is changed or removed
-- (one global stage-rule list, quote_stage_moves, gets five more allowed moves; nothing is deleted from it).
-- REQUIRES 0042 / 0049 / 0156 (close_event chain + _a156_reopen_guard), 0263 (stage machine), 0282 (_r282_event_closed),
--          0300 (_r300_pricing_clean / set_pricing_config), 0334 (generate_approval_token / booklet_share wrappers),
--          0397 / 0441 (_r397_enforce / _r441_closed_guard), 0445 (_r388_vis); 0401 (_r401_sync) if present.
--
-- In plain words:
--   CTL-01  close_event(id, false) - "Re-open" - on an event that was NEVER closed is refused ("This event is not closed.")
--           instead of jumping it to Settlement. A real re-open (admin + reason, reopen_event) puts the event back on the
--           stage it had before it was closed (read from the activity log, an early stage too), else keeps the stage it has,
--           else Settlement (the old behaviour). The five stage moves out of "closed" from Approved on are added to the stage rule
--           list; back to an early stage (Lead .. Quote) is legal only inside the admin re-open (quote_stage_allowed).
--   CTL-07 / CTL-04 (links)  a new client approval link (generate_approval_token) or a new client booklet link
--           (booklet_share) is refused for a cancelled event ("restore it first") and for a closed event ("re-open it first").
--   CTL-03  while the menu is locked, dishes (event_menu_items) and the package / menu fields of event_plan cannot be changed
--           by a direct save, and menu_locked / locked_at / locked_by change ONLY through set_plan_lock (Lock menu).
--   CTL-04  a closed event refuses changes to its dishes, venue / menu plan and checklist - the same rule
--           (_r441_closed_guard) its floor plan, run-sheet and tasks already follow. Internal jobs / the service role /
--           the sample copy (helm.r397_plan_lock off) are not affected, exactly like the existing plan lock.
--   ROLES-02 a client, crew or worker login sees in the Inbox / bell ONLY notices addressed to that person (its notify list,
--           or detail user_id / to_user / staff_id), never the studio-wide stream. Every other role: unchanged.
--   ROLES-07 crew_event_brief answers 42501 "not allowed" (HTTP 403) instead of P0002 (HTTP 500) when the person has no task
--           on that event.
--   SETTINGS-06 set_pricing_config refuses a NEW or CHANGED maxGuests / maxPlates / maxChairs (whole 1 .. 1,00,000),
--           maxHallFt (whole 20 .. 2,000) or advancePct (0 .. 100). A value already stored and sent back unchanged is never
--           refused, so a studio with an old odd value can still save every other setting. Readers are unchanged.
--   CTL-08  request_otp says "We couldn't send a text message code right now. Please use the e-mail code instead." instead
--           of naming server settings.
-- ZERO DATA LOSS: functions re-issued with CREATE OR REPLACE (or patched in place by exact text, checked first), new
-- BEFORE triggers that only refuse, five rows added to quote_stage_moves (on conflict do nothing). No row is changed.
-- ROLLBACK (manual, only if ever needed): drop the three r502 triggers; re-issue _a156_reopen_guard (0156), close_event__pre0042
-- / reopen_event / request_otp__base from a pg_get_functiondef with the r326-0502 text taken out, generate_approval_token +
-- booklet_share (0334), set_plan_lock (0144), quote_stage_allowed (0263), _r388_vis (0445, then select public._r401_sync()), crew_event_brief (0436),
-- set_pricing_config (0300).

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$
declare f text; d text;
begin
  foreach f in array array['public.close_event(uuid,boolean)', 'public.close_event(uuid,boolean,text)', 'public.close_event__pre0042(uuid,boolean)',
      'public.reopen_event(uuid,text)', 'public._a156_reopen_guard(uuid)', 'public._r282_event_closed(uuid)', 'public._a260_quote_cancelled(uuid)',
      'public.generate_approval_token__pre0334(uuid)', 'public.booklet_share__pre0334(uuid,integer,uuid[],text,text)',
      'public._r125_closed(uuid)', 'public._r125_refuse()', 'public.set_plan_lock__pre0144(uuid,boolean)', 'public._r397_enforce()',
      'public._r441_closed_guard(uuid,text)', 'public._r388_vis(uuid,uuid)', 'public._r23_area(uuid,text,text,text)',
      'public._notify_hidden_types(uuid,uuid)', 'public._a153_my_crew_ids()', 'public._r436_waits(uuid,uuid,uuid)',
      'public._r300_pricing_clean(jsonb)', 'public.set_pricing_config(jsonb)', 'public.request_otp__base(uuid,text)',
      'public.quote_stage_allowed(text,text)'] loop
    if to_regprocedure(f) is null then raise exception 'STOP 0502: % is missing (an earlier migration is not applied)', f; end if;
  end loop;
  foreach f in array array['public.event_plan', 'public.event_menu_items', 'public.event_checklist', 'public.audit_log',
      'public.quote_stage_moves'] loop
    if to_regclass(f) is null then raise exception 'STOP 0502: table % is missing', f; end if;
  end loop;
  d := pg_get_functiondef('public.close_event__pre0042(uuid,boolean)'::regprocedure);
  if position('r326-0502' in d) = 0
     and (length(d) - length(replace(d, $o$else 'settlement' end$o$, ''))) / length($o$else 'settlement' end$o$) <> 1 then
    raise exception 'STOP 0502: close_event__pre0042 is not the known shape (no single "else ''settlement'' end") - nothing changed';
  end if;
end $$;

-- ---- 1) CTL-01: re-open only a closed event, back to the stage it had ------------------------------------------------------------
-- the stage before closing: the activity log row of the move to 'closed' (tg_audit stores [old, new]); when the event's stage is
-- not 'closed' (the closure row alone was set) it keeps that stage; with no record it goes to Settlement (the old behaviour).
-- Any known stage is put back as it was, an early one (Lead .. Quote) too
create or replace function public._r502_reopen_stage(p_quote uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
-- r326-0502 (CTL-01)
declare v_now text; v_was text;
        v_known text[] := array['lead', 'discovery', 'proposal', 'quote', 'confirmed', 'planning', 'resources', 'ready', 'event_day', 'settlement'];
begin
  select q.lifecycle_stage into v_now from public.quotes q where q.id = p_quote;
  if v_now is not null and v_now <> 'closed' then return v_now; end if;
  select a.changed -> 'lifecycle_stage' ->> 0 into v_was
    from public.audit_log a
   where a.quote_id = p_quote and a.entity = 'quotes' and a.action = 'update'
     and jsonb_typeof(a.changed -> 'lifecycle_stage') = 'array'
     and a.changed -> 'lifecycle_stage' ->> 1 = 'closed'
     and coalesce(a.changed -> 'lifecycle_stage' ->> 0, 'closed') <> 'closed'
   order by a.at desc, a.id desc
   limit 1;
  return case when v_was = any (v_known) then v_was else 'settlement' end;
end $$;

create or replace function public._a156_reopen_guard(p_quote_id uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
-- a156 + r326-0502 (CTL-01): an event that was never closed cannot be "re-opened" (it jumped to Settlement before)
begin
  if not exists (select 1 from public.event_closure c where c.quote_id = p_quote_id and c.closed_at is not null) then
    raise exception 'This event is not closed.' using errcode = '22023', hint = 'event_not_closed';
  end if;
  if coalesce(current_setting('helm.a156_reopen', true), '') is distinct from coalesce(p_quote_id::text, '') then
    raise exception 'Only an admin can re-open a closed event (use Re-open and give a reason).' using errcode = '42501';
  end if;
end $$;

-- the kept body sets the stage on re-open: the stage before closing instead of always 'settlement' (exact text, checked above)
do $$
declare d text := pg_get_functiondef('public.close_event__pre0042(uuid,boolean)'::regprocedure);
begin
  if position('r326-0502' in d) = 0 then
    d := replace(d, $o$else 'settlement' end$o$, $n$else public._r502_reopen_stage(p_quote_id) /* r326-0502 */ end$n$);
    execute d;
  end if;
end $$;

-- reopen_event: the activity record says which stage the event went back to (was always 'settlement')
do $$
declare d text := pg_get_functiondef('public.reopen_event(uuid,text)'::regprocedure);
        o text := $o$'to', 'settlement')$o$;
begin
  if position('r326-0502' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) = 1 then
    d := replace(d, o, $n$'to', (select q.lifecycle_stage from public.quotes q where q.id = p_quote_id) /* r326-0502 */)$n$);
    execute d;
  else
    raise notice '0502: reopen_event is not the known shape - its activity record keeps its own text';
  end if;
end $$;

-- the stage rule list: a re-open may go back to a stage before Completed (warn mode logged these as illegal, enforce refused)
insert into public.quote_stage_moves(from_stage, to_stage, note) values
  ('closed', 'event_day', 're-opened (r326-0502)'), ('closed', 'in_progress', 're-opened (r326-0502)'),
  ('closed', 'confirmed', 're-opened (r326-0502)'), ('closed', 'advance_paid', 're-opened (r326-0502)'),
  ('closed', 'approved', 're-opened (r326-0502)')
on conflict (from_stage, to_stage) do nothing;

-- an event closed straight from an early stage (Lead .. Quote) gets that stage back on re-open: Closed -> Lead / Draft / Sent /
-- Viewed / Expired / Lost is legal ONLY inside the admin re-open (reopen_event marks its own transaction, helm.a156_reopen).
-- Not added to the global list: a direct change of a closed event back to Draft stays an illegal move (warned / refused)
create or replace function public.quote_stage_allowed(p_from text, p_to text)
returns boolean language sql stable security definer set search_path = '' as $$
  -- helm-0263-stage-machine r326-0502
  select p_from is null or p_from = p_to
      or exists (select 1 from public.quote_stage_moves m where m.from_stage = p_from and m.to_stage = p_to)
      or (p_from = 'closed' and p_to in ('lead', 'draft', 'sent', 'viewed', 'expired', 'lost')
          and coalesce(current_setting('helm.a156_reopen', true), '') <> '');
$$;

-- ---- 2) CTL-07 / CTL-04: no new client link for a cancelled or closed event -------------------------------------------------------
create or replace function public._r502_link_guard(p_quote uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
-- r326-0502 (CTL-07 / CTL-04)
begin
  if p_quote is null then return; end if;
  if public._a260_quote_cancelled(p_quote) then
    raise exception 'This event is cancelled - restore it first.' using errcode = '22023', hint = 'event_cancelled';
  end if;
  if public._r282_event_closed(p_quote) then
    raise exception 'This event is closed - re-open it first (an admin can re-open it from its Closure page).'
      using errcode = '22023', hint = 'event_closed';
  end if;
end $$;

create or replace function public.generate_approval_token(p_quote_id uuid)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
-- r125-0334 r326-0502
begin
  if public._r125_closed(public.current_org_id()) then perform public._r125_refuse(); end if;
  if exists (select 1 from public.quotes q where q.id = p_quote_id and q.org_id = public.current_org_id()) then
    perform public._r502_link_guard(p_quote_id);
  end if;
  return public.generate_approval_token__pre0334(p_quote_id);
end $$;

create or replace function public.booklet_share(p_quote_id uuid, p_days integer default 30, p_version_ids uuid[] default null::uuid[],
                                                p_terms text default null::text, p_note text default null::text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r125-0334 (the six-argument form calls this one) r326-0502
begin
  if public._r125_closed(public.current_org_id()) then perform public._r125_refuse(); end if;
  if exists (select 1 from public.quotes q where q.id = p_quote_id and q.org_id = public.current_org_id()) then
    perform public._r502_link_guard(p_quote_id);
  end if;
  return public.booklet_share__pre0334(p_quote_id, p_days, p_version_ids, p_terms, p_note);
end $$;

-- ---- 3) CTL-03 / CTL-04: the menu lock and the closed-event lock on the tables -----------------------------------------------------
-- set_plan_lock (Lock menu, Venue & menu rights) is the one path that changes menu_locked: it marks its own transaction
create or replace function public.set_plan_lock(p_quote_id uuid, p_locked boolean)
returns public.event_plan language plpgsql volatile security definer set search_path = '' as $$
-- r326-0502: marks the one allowed menu-lock change for the r502 trigger
declare r public.event_plan;
begin
  if not public.has_area('plan', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  perform set_config('helm.r502_menu_lock', coalesce(p_quote_id::text, ''), true);
  r := public.set_plan_lock__pre0144(p_quote_id, p_locked);
  perform set_config('helm.r502_menu_lock', '', true);
  return r;
end $$;

create or replace function public._r502_menu_locked(p_quote uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  -- r326-0502
  select p_quote is not null and coalesce((select p.menu_locked from public.event_plan p where p.quote_id = p_quote), false);
$$;

create or replace function public._r502_tg_plan()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r326-0502 (CTL-03 / CTL-04) on event_plan: closed events refuse every change; a locked menu refuses package / menu changes;
-- menu_locked / locked_at / locked_by change only through set_plan_lock. Same "who" as the plan lock (_r397_enforce: a
-- signed-in person, switch not off): internal jobs, the service role and the sample copy pass.
declare v_menu boolean; v_lock boolean; v_q uuid := case when tg_op = 'DELETE' then old.quote_id else new.quote_id end;
begin
  if not public._r397_enforce() then return case when tg_op = 'DELETE' then old else new end; end if;
  perform public._r441_closed_guard(v_q, 'venue and menu plan');
  if tg_op = 'UPDATE' and old.quote_id is distinct from new.quote_id then perform public._r441_closed_guard(old.quote_id, 'venue and menu plan'); end if;
  if coalesce(current_setting('helm.r502_menu_lock', true), '') <> '' and current_setting('helm.r502_menu_lock', true) = coalesce(v_q::text, '') then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  if tg_op = 'INSERT' then
    if new.menu_locked then
      raise exception 'The menu can only be locked with the Lock menu button.' using errcode = '42501', hint = 'menu_lock'; end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.menu_locked and exists (select 1 from public.quotes q where q.id = old.quote_id) then
      raise exception 'The menu is locked - unlock it to change the package or menu.' using errcode = '42501', hint = 'menu_locked'; end if;
    return old;
  end if;
  v_lock := new.menu_locked is distinct from old.menu_locked or new.locked_at is distinct from old.locked_at
            or new.locked_by is distinct from old.locked_by;
  if v_lock then
    raise exception 'The menu can only be locked or unlocked with the Lock menu button.' using errcode = '42501', hint = 'menu_lock'; end if;
  -- package / menu text that differs only in spaces (or blank vs empty) is the same menu: a page that sends the stored value
  -- back with a trailing space or '' for null is not refused
  v_menu := nullif(btrim(regexp_replace(coalesce(new.package, ''), '\s+', ' ', 'g')), '')
              is distinct from nullif(btrim(regexp_replace(coalesce(old.package, ''), '\s+', ' ', 'g')), '')
            or nullif(btrim(regexp_replace(coalesce(new.menu, ''), '\s+', ' ', 'g')), '')
              is distinct from nullif(btrim(regexp_replace(coalesce(old.menu, ''), '\s+', ' ', 'g')), '')
            or new.menu_template is distinct from old.menu_template or new.menu_plate_price is distinct from old.menu_plate_price
            or new.quote_id is distinct from old.quote_id;
  if old.menu_locked and v_menu then
    raise exception 'The menu is locked - unlock it to change the package or menu.' using errcode = '42501', hint = 'menu_locked'; end if;
  return new;
end $$;

create or replace function public._r502_tg_menu_items()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r326-0502 (CTL-03 / CTL-04) on event_menu_items: closed events and locked menus refuse dish changes
declare v_q uuid := case when tg_op = 'DELETE' then old.quote_id else new.quote_id end;
begin
  if not public._r397_enforce() then return case when tg_op = 'DELETE' then old else new end; end if;
  perform public._r441_closed_guard(v_q, 'menu');
  if tg_op = 'UPDATE' and old.quote_id is distinct from new.quote_id then perform public._r441_closed_guard(old.quote_id, 'menu'); end if;
  if (exists (select 1 from public.quotes q where q.id = v_q) and public._r502_menu_locked(v_q))
     or (tg_op = 'UPDATE' and old.quote_id is distinct from new.quote_id and public._r502_menu_locked(old.quote_id)) then
    raise exception 'The menu is locked - unlock it to change dishes.' using errcode = '42501', hint = 'menu_locked';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

create or replace function public._r502_tg_closed()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r326-0502 (CTL-04) on event_checklist: a closed event refuses changes (the 0441 rule). Photos (event_media) are NOT locked:
-- delivering photos after the event is closed is normal
declare v_what text := 'checklist';
begin
  if not public._r397_enforce() then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then perform public._r441_closed_guard(old.quote_id, v_what); return old; end if;
  perform public._r441_closed_guard(new.quote_id, v_what);
  if tg_op = 'UPDATE' and old.quote_id is distinct from new.quote_id then perform public._r441_closed_guard(old.quote_id, v_what); end if;
  return new;
end $$;

do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'zz_r502_plan_lock' and tgrelid = 'public.event_plan'::regclass) then
    create trigger zz_r502_plan_lock before insert or update or delete on public.event_plan
      for each row execute function public._r502_tg_plan();
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'zz_r502_menu_lock' and tgrelid = 'public.event_menu_items'::regclass) then
    create trigger zz_r502_menu_lock before insert or update or delete on public.event_menu_items
      for each row execute function public._r502_tg_menu_items();
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'zz_r502_closed' and tgrelid = 'public.event_checklist'::regclass) then
    create trigger zz_r502_closed before insert or update or delete on public.event_checklist
      for each row execute function public._r502_tg_closed();
  end if;
end $$;

-- ---- 4) ROLES-02: client / crew / worker see only notices addressed to them --------------------------------------------------------
create or replace function public._r388_vis(p_org uuid, p_uid uuid)
returns table(id uuid, kind text, channel text, status text, created_at timestamp with time zone, quote_id uuid, ntype text)
language sql stable security definer set search_path = '' as $function$
  -- r213-0388: the inbox rule in one pass (kept wrapper chain: _r23_visible__pre0388)
  with me as materialized (
    select public._r23_area(p_org, p.role, 'quotes', 'view') as qv,
           public._r23_area(p_org, p.role, 'quotes', 'edit') as qe,
           (coalesce(p.role, '') in ('admin', 'manager') or public._r23_area(p_org, p.role, 'closure', 'view')) as cl,
           (coalesce(p.role, '') = 'admin') as adm,
           (coalesce(p.role, '') in ('client', 'crew', 'worker')) as own_only /* r326-0502 */,
           coalesce(public._notify_hidden_types(p_org, p_uid), '{}'::text[]) as hid,
           coalesce((select array_agg(m.type) from public.notification_mutes m where m.user_id = p_uid and m.org_id = p_org), '{}'::text[]) as mut
      from public.profiles p
     where p.id = p_uid and p.org_id = p_org and p_org is not null
  ), crew as materialized (        -- r326-0502: a client / crew / worker login's own crew rows (the _a153_my_crew_ids rule, for p_uid)
    select cm.id, right(regexp_replace(coalesce(cm.phone, ''), '[^0-9]', '', 'g'), 10) as ph
      from me
      join public.crew_members cm on cm.org_id = p_org
     where me.own_only
       and (cm.profile_id = p_uid
            or (cm.email is not null and btrim(cm.email) <> ''
                and lower(cm.email) = (select lower(p2.email) from public.profiles p2 where p2.id = p_uid)))
  ), pairs as materialized (       -- materialized: the type is never pushed down to every row
    select distinct n.kind, n.channel from public.notifications n where n.org_id = p_org
  ), ty as materialized (          -- the (kind, channel) pairs this person may see, with their type
    select k.kind, k.channel, (k.kind is null) as kn, (k.channel is null) as cn, x.ty
      from pairs k
      cross join me
      cross join lateral (select public.notification_type_of(k.kind, k.channel) as ty) x
     where coalesce(k.kind, '') <> 'security_alert'
       and not (x.ty = any (me.hid))
       and not (x.ty = any (me.mut))
       and (me.qe or coalesce(k.kind, '') <> 'price_change')
       and (me.qv or coalesce(k.kind, '') !~ '(price|reapproval|payment|refund|invoice|bill|settle|pkg_pay|quote_|discount|budget)')
       and (me.cl or coalesce(k.kind, '') not in ('event_close_request', 'event_close_decision'))
  )
  select n.id, n.kind, n.channel, n.status, n.created_at, n.quote_id, t.ty
    from me
    join public.notifications n on n.org_id = p_org
    join ty t on coalesce(t.kind, '') = coalesce(n.kind, '') and t.kn = (n.kind is null)
             and coalesce(t.channel, '') = coalesce(n.channel, '') and t.cn = (n.channel is null)
   where (me.adm
          or coalesce(n.kind, '') not in ('client_link_viewed', 'client_view_followup')
          or (me.qv
              and not (n.kind = 'client_view_followup'
                       and jsonb_typeof(n.detail -> 'notify') = 'array'
                       and jsonb_array_length(n.detail -> 'notify') > 0
                       and not ((n.detail -> 'notify') ? p_uid::text))))
     -- r186-0369 task_escalated, r190-0373 vendor_bill_due, r205-0383 team_signin: only for the people in its notify list
     and (coalesce(n.kind, '') not in ('task_escalated', 'vendor_bill_due', 'team_signin', 'payment_followup', 'payment_claimed' /* r258-0445 */)
          or (jsonb_typeof(n.detail -> 'notify') = 'array' and (n.detail -> 'notify') ? p_uid::text))
     -- r326-0502 (ROLES-02): a client / crew / worker login sees only the notices addressed to that person
     and (not me.own_only
          or (jsonb_typeof(n.detail -> 'notify') = 'array' and (n.detail -> 'notify') ? p_uid::text)
          or coalesce(n.detail ->> 'user_id', '') = p_uid::text
          or coalesce(n.detail ->> 'to_user', '') = p_uid::text
          or coalesce(n.detail ->> 'staff_id', '') = p_uid::text
          -- task notices (task_assigned / task_reminder / task_due ...) are addressed by phone and carry the task id
          or (length(regexp_replace(coalesce(n.recipient, ''), '[^0-9]', '', 'g')) >= 10
              and exists (select 1 from crew c where length(c.ph) = 10
                             and c.ph = right(regexp_replace(n.recipient, '[^0-9]', '', 'g'), 10)))
          or (coalesce(n.detail ->> 'task_id', '') <> ''
              and exists (select 1 from crew c join public.event_tasks t on t.crew_id = c.id
                           where t.org_id = p_org and t.id::text = n.detail ->> 'task_id')));
$function$;

-- the bell window copy (_r401_vis / _r401_rows) is made from the live _r388_vis text: make it again (when 0401 is pasted later,
-- it makes the copy from this body by itself)
do $$ declare s text; begin
  if to_regprocedure('public._r401_sync()') is null then return; end if;
  s := public._r401_sync();
  if s is distinct from 'synced' then raise exception 'STOP 0502: the bell window copy was not made again (_r401_sync: %)', s; end if;
end $$;

-- ---- 5) ROLES-07: the event brief answers "not allowed" (403), not a server error -------------------------------------------------
create or replace function public.crew_event_brief(p_quote uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- crew-1020-0153: no client / money fields, ever. r326-0502 (ROLES-07): no task on this event = 42501 "not allowed"
declare v_org uuid := public.current_org_id(); q record; v_tasks jsonb;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select x.id, x.code, x.title, x.event_date, to_jsonb(x) ->> 'event_time' as event_time
    into q from public.quotes x where x.id = p_quote and x.org_id = v_org;
  if q.id is null or not exists (select 1 from public.event_tasks t where t.quote_id = p_quote
        and t.crew_id in (select public._a153_my_crew_ids())) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'title', t.title, 'category', t.category,
           'status', t.status, 'planned_start', t.planned_start, 'planned_end', t.planned_end, 'note', t.note, 'waits_for', public._r436_waits(t.depends_on, t.org_id, t.quote_id) /* r253-0436 */)
           order by t.category, t.seq), '[]'::jsonb)
    into v_tasks from public.event_tasks t
   where t.quote_id = p_quote and t.crew_id in (select public._a153_my_crew_ids());
  return jsonb_build_object('id', q.id, 'code', q.code, 'title', q.title, 'event_date', q.event_date,
                            'event_time', q.event_time, 'tasks', v_tasks);
end $$;

-- ---- 6) SETTINGS-06: capacity limits + advance % checked when they are new or changed ---------------------------------------------
create or replace function public._r502_pricing_limits(p_new jsonb, p_old jsonb)
returns void language plpgsql immutable set search_path = '' as $$
-- r326-0502 (SETTINGS-06): the Settings rules on the server; a stored value sent back unchanged is never refused
declare k text; x jsonb; n numeric; lbl text;
begin
  if p_new is null or jsonb_typeof(p_new) <> 'object' then return; end if;
  foreach k in array array['maxGuests', 'maxPlates', 'maxChairs', 'maxHallFt', 'advancePct'] loop
    x := p_new -> k;
    continue when x is null or x = 'null'::jsonb;
    continue when jsonb_typeof(x) = 'string' and btrim(x #>> '{}') = '';
    continue when p_old is not null and jsonb_typeof(p_old) = 'object' and (p_old -> k) is not distinct from x;
    lbl := case k when 'maxGuests' then 'Max guests' when 'maxPlates' then 'Max plates' when 'maxChairs' then 'Max chairs'
                  when 'maxHallFt' then 'Max hall length / breadth' else 'Advance %' end;
    n := null;
    if jsonb_typeof(x) = 'number' then n := (x #>> '{}')::numeric;
    elsif jsonb_typeof(x) = 'string' and btrim(x #>> '{}') ~ '^[0-9]{1,12}(\.[0-9]{1,6})?$' then n := btrim(x #>> '{}')::numeric;
    end if;
    if n is null then raise exception '% must be a number.', lbl using errcode = '22023'; end if;
    if k = 'advancePct' then
      if n < 0 or n > 100 then raise exception 'Advance %% can be 0 to 100.' using errcode = '22023'; end if;
    elsif k = 'maxHallFt' then
      if n <> trunc(n) or n < 20 or n > 2000 then
        raise exception 'Max hall length / breadth can be 20 to 2,000 ft (a whole number).' using errcode = '22023'; end if;
    elsif n <> trunc(n) or n < 1 or n > 100000 then
      raise exception '% can be 1 to 1,00,000 (a whole number).', lbl using errcode = '22023';
    end if;
  end loop;
end $$;

create or replace function public.set_pricing_config(p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r59-0300: checked numbers + admin / "Approve discounts" + audit (old -> new per changed field)
-- r326-0502 (SETTINGS-06): capacity limits / advance % checked when new or changed (_r502_pricing_limits)
declare v_org uuid := public.current_org_id(); v_new jsonb; v_old jsonb; v_changed jsonb := '{}'::jsonb; k text;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_area('controls', 'edit'), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if not (coalesce(public.is_admin(), false) or coalesce(public.has_area('discount_approve', 'edit'), false)) then
    raise exception 'Only a studio admin, or someone allowed to "Approve discounts", can change pricing.'
      using errcode = '42501', hint = 'pricing_right'; end if;
  v_new := public._r300_pricing_clean(p);
  select c.value into v_old from public.app_config c where c.org_id = v_org and c.key = 'pricing' for update;
  perform public._r502_pricing_limits(v_new, v_old);   -- r326-0502
  insert into public.app_config(org_id, key, value, updated_at) values (v_org, 'pricing', v_new, now())
    on conflict (org_id, key) do update set value = excluded.value, updated_at = now();
  for k in select x from (select jsonb_object_keys(coalesce(v_old, '{}'::jsonb)) x union select jsonb_object_keys(v_new)) s loop
    continue when (coalesce(v_old, '{}'::jsonb) -> k) is not distinct from (v_new -> k);
    if k = 'assetPrices' then
      v_changed := v_changed || jsonb_build_object(k, jsonb_build_object('changed_items',
        (select count(*) from (select e.key from jsonb_each(coalesce(v_old -> k, '{}'::jsonb)) e
                                union select e.key from jsonb_each(coalesce(v_new -> k, '{}'::jsonb)) e) z
          where (coalesce(v_old -> k, '{}'::jsonb) -> z.key) is distinct from (coalesce(v_new -> k, '{}'::jsonb) -> z.key))));
    else
      v_changed := v_changed || jsonb_build_object(k, jsonb_build_object('old', coalesce(v_old, '{}'::jsonb) -> k, 'new', v_new -> k));
    end if;
  end loop;
  if v_changed <> '{}'::jsonb then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id)
      select auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'pricing.update', 'app_config', 'pricing', v_changed, v_org;
  end if;
  return v_new;
end $$;

-- ---- 7) CTL-08: a plain client message when text codes cannot be sent --------------------------------------------------------------
do $$
declare d text := pg_get_functiondef('public.request_otp__base(uuid,text)'::regprocedure);
        o text := $o$'OTP delivery is not configured. Enable a live SMS provider (sms_live=true) or, for local development only, set channels.otp_dev_echo=true in app_config.'$o$;
begin
  if position('r326-0502' in d) > 0 then return; end if;
  if position(o in d) > 0 then
    d := replace(d, o, $n$'We couldn''t send a text message code right now. Please use the e-mail code instead.' /* r326-0502 */$n$);
    execute d;
  else
    raise notice '0502: request_otp__base is not the known shape - its message is left as it is';
  end if;
end $$;

-- ---- 8) grants: every new helper / trigger function is server only; the changed RPCs keep their grants -----------------------------
do $$
declare f text;
begin
  foreach f in array array['public._r502_reopen_stage(uuid)', 'public._r502_link_guard(uuid)', 'public._r502_menu_locked(uuid)',
      'public._r502_tg_plan()', 'public._r502_tg_menu_items()', 'public._r502_tg_closed()', 'public._r502_pricing_limits(jsonb,jsonb)',
      'public._a156_reopen_guard(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
end $$;

-- ---- 9) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (502, '0502_r326_round2') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 the three r502 triggers are on (event_plan, event_menu_items, event_checklist; photos stay open)' as check,
  (select count(*) from pg_trigger where not tgisinternal and ((tgname = 'zz_r502_plan_lock' and tgrelid = 'public.event_plan'::regclass)
     or (tgname = 'zz_r502_menu_lock' and tgrelid = 'public.event_menu_items'::regclass)
     or (tgname = 'zz_r502_closed' and tgrelid = 'public.event_checklist'::regclass))) = 3
  and not exists (select 1 from pg_trigger where tgname = 'zz_r502_closed' and tgrelid = 'public.event_media'::regclass) as ok
union all select '02 re-open: only a closed event, back to the stage before closing (guard + kept close body + reopen record)',
  position('event_not_closed' in pg_get_functiondef('public._a156_reopen_guard(uuid)'::regprocedure)) > 0
  and position('_r502_reopen_stage' in pg_get_functiondef('public.close_event__pre0042(uuid,boolean)'::regprocedure)) > 0
  and position('r326-0502' in pg_get_functiondef('public.reopen_event(uuid,text)'::regprocedure)) > 0
  and (select count(*) from public.quote_stage_moves where from_stage = 'closed' and note = 're-opened (r326-0502)') = 5
  and position('helm.a156_reopen' in pg_get_functiondef('public.quote_stage_allowed(text,text)'::regprocedure)) > 0
union all select '03 no new client link for a cancelled / closed event (approval link + booklet link)',
  position('_r502_link_guard' in pg_get_functiondef('public.generate_approval_token(uuid)'::regprocedure)) > 0
  and position('_r502_link_guard' in pg_get_functiondef('public.booklet_share(uuid,integer,uuid[],text,text)'::regprocedure)) > 0
union all select '04 Lock menu marks its own change; the Inbox rule + its bell copy show client / crew / worker only their own notices (task notices by phone / task too)',
  position('helm.r502_menu_lock' in pg_get_functiondef('public.set_plan_lock(uuid,boolean)'::regprocedure)) > 0
  and position('own_only' in pg_get_functiondef('public._r388_vis(uuid,uuid)'::regprocedure)) > 0
  and position('own_only' in pg_get_functiondef('public._r401_vis(uuid,uuid)'::regprocedure)) > 0
  and position('crew as materialized' in pg_get_functiondef('public._r401_vis(uuid,uuid)'::regprocedure)) > 0
  and position('''coordinator''' in pg_get_functiondef('public._r388_vis(uuid,uuid)'::regprocedure)) = 0
union all select '05 event brief says not allowed; pricing limits checked; the client OTP message names no setting',
  position('not allowed' in pg_get_functiondef('public.crew_event_brief(uuid)'::regprocedure)) > 0
  and position('_r502_pricing_limits' in pg_get_functiondef('public.set_pricing_config(jsonb)'::regprocedure)) > 0
  and position('otp_dev_echo=true in app_config' in pg_get_functiondef('public.request_otp__base(uuid,text)'::regprocedure)) = 0
union all select '06 the new helpers are closed to every app role; the changed screens still open to signed-in people',
  not has_function_privilege('anon', 'public._r502_reopen_stage(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public._r502_reopen_stage(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public._r502_link_guard(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public._r502_pricing_limits(jsonb,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public._a156_reopen_guard(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.set_plan_lock(uuid,boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.crew_event_brief(uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.set_pricing_config(jsonb)', 'execute')
union all select '07 this update is recorded (helm_schema_markers 502)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 502);
