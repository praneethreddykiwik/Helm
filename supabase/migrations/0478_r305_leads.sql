-- 0478_r305_leads.sql - R305 (review of 16 Dec 2026): leads and clients. Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0340 (sync_quote_to_lead), 0189 (client_timeline), 0139 (restore_archived_lead), 0072 (convert).
-- No table, row, index, policy or grant is changed. Four functions are replaced (same arguments, result, owner, definer, search_path):
--   1  convert_lead_to_quote  - only the lead that was converted is tied to the new quote, two clicks at once give one quote,
--                               and a role without Quotes access gets only the id, code and title of the quote
--   2  sync_quote_to_lead     - uses the converted lead, leaves an archived lead archived, and moves a lost lead back
--                               when its event is restored or it gets its first quote
--   3  restore_archived_lead  - refuses when another lead on the board already has the same quote
--   4  client_timeline        - two people with the same name but different e-mails are not shown as one client
-- The e-mail and name matching used when a quote is typed by hand is unchanged (open owner question Q-05).

CREATE OR REPLACE FUNCTION public.convert_lead_to_quote(p_lead_id uuid)
 RETURNS quotes
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- helm-0478-convert-lead (0072 body + right lead only, one click at a time, no quote details without Quotes access)
declare
  l public.leads; q public.quotes;
  v_stamp text; v_today date; v_next int; v_code text; v_title text; v_try int := 0;
  v_see boolean := coalesce(public.has_area('quotes','view'), false);
begin
  if not (public.has_area('quotes','edit') or public.has_area('leads','edit')) then raise exception 'not authorized' using errcode='42501'; end if;  -- 0011 F10
  if not public.can_create() then raise exception 'not authorized to create' using errcode='42501'; end if;
  -- 0478: the lead row is held, so a second person converting it at the same moment waits and gets the same quote
  select * into l from public.leads where id = p_lead_id and org_id = public.current_org_id() for update;
  if not found then raise exception 'lead not found'; end if;
  if l.quote_id is not null then
    select * into q from public.quotes where id = l.quote_id and org_id = public.current_org_id();
    -- 0478: a role without Quotes access gets the id, code and title only (never the price or the client link)
    if q.id is not null and not v_see then
      q := jsonb_populate_record(null::public.quotes, jsonb_build_object('id', q.id, 'code', q.code, 'title', q.title, 'org_id', q.org_id));
    end if;
    return q;
  end if;
  -- 0072: no event date -> stamp with the studios own local date (organizations.timezone,
  -- fallback Asia/Kolkata, an invalid zone name falls back too), not the UTC server date
  begin
    v_today := (now() at time zone coalesce((select o.timezone from public.organizations o where o.id = public.current_org_id()), 'Asia/Kolkata'))::date;
  exception when others then
    v_today := (now() at time zone 'Asia/Kolkata')::date;
  end;
  v_stamp := to_char(coalesce(l.event_date, v_today), 'MMDDYYYY');
  v_title := coalesce(nullif(l.name, ''), 'Untitled event')
             || case when l.event_type is not null then ' ' || chr(8212) || ' ' || l.event_type else '' end;
  -- 0478: tells sync_quote_to_lead which lead this new quote belongs to (it runs inside the insert below)
  perform set_config('helm.convert_lead', l.id::text, true);
  loop
    v_try := v_try + 1;
    perform pg_advisory_xact_lock(hashtextextended('helm:qcode:' || coalesce(public.current_org_id()::text, '') || v_stamp, 0));
    select coalesce(max((regexp_match(code, '^' || v_stamp || '-(\d+)'))[1]::int), 0) + 1
      into v_next from public.quotes where code like v_stamp || '-%' and org_id = public.current_org_id();
    v_code := v_stamp || '-' || lpad(v_next::text, 2, '0');
    begin
      insert into public.quotes (code, title, event_type, current_version, client, lifecycle_stage, event_date)
        values (v_code, v_title, l.event_type, 1,
                jsonb_strip_nulls(jsonb_build_object(
                  'name', l.name, 'phone', l.phone, 'email', l.email,
                  'guests', l.guest_count, 'budget', l.budget,
                  'eventDate', to_char(l.event_date, 'YYYY-MM-DD'), 'source', l.source)),
                'discovery', l.event_date)
        returning * into q;
      exit;
    exception when unique_violation then
      if v_try >= 25 then raise; end if;
    end;
  end loop;
  perform set_config('helm.convert_lead', '', true);
  insert into public.quote_versions (quote_id, version_no, data, object_count, created_by)
    values (q.id, 1, '{"items":[]}'::jsonb, 0, auth.uid());
  update public.leads set status = 'quoted', quote_id = q.id, updated_at = now()
    where id = p_lead_id and org_id = public.current_org_id();
  if not v_see then
    q := jsonb_populate_record(null::public.quotes, jsonb_build_object('id', q.id, 'code', q.code, 'title', q.title, 'org_id', q.org_id));
  end if;
  return q;
end; $function$;

CREATE OR REPLACE FUNCTION public.sync_quote_to_lead()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- audit-via-0340 + helm-0478-lead-sync
declare
  v_name  text := nullif(btrim(NEW.client->>'name'), '');
  v_email text := nullif(btrim(NEW.client->>'email'), '');
  v_phone text := nullif(btrim(NEW.client->>'phone'), '');
  v_budget numeric := public._b199_amount(NEW.client->>'budget');
  v_guests integer := public._b199_guests(NEW.client->>'guests');
  v_bchg boolean := true;
  v_gchg boolean := true;
  v_status text;
  v_lead public.leads;
  v_conv text := nullif(current_setting('helm.convert_lead', true), '');
  v_via0 text := coalesce(current_setting('helm.audit_via', true), '');
  v_viaq0 text := coalesce(current_setting('helm.audit_via_quote', true), '');
begin
  if v_name is null then return NEW; end if;
  if TG_OP = 'UPDATE' then
    v_bchg := (OLD.client->>'budget') is distinct from (NEW.client->>'budget');
    v_gchg := (OLD.client->>'guests') is distinct from (NEW.client->>'guests');
  end if;
  v_status := case
    when NEW.status = 'cancelled'                          then 'lost'
    when NEW.approval_status = 'paid'
      or NEW.status = 'confirmed'
      or NEW.lifecycle_stage in ('planning','event','settlement','closed') then 'won'
    when NEW.lifecycle_stage = 'discovery'                 then 'discovery'
    else 'quoted' end;
  select * into v_lead from public.leads where quote_id = NEW.id and org_id = NEW.org_id limit 1;
  -- 0478: Convert on a lead names that lead - never another client with the same name or e-mail
  if v_lead.id is null and TG_OP = 'INSERT' and v_conv is not null then
    select * into v_lead from public.leads
     where id::text = v_conv and org_id = NEW.org_id and quote_id is null limit 1;
  end if;
  if v_lead.id is null then
    select * into v_lead from public.leads
     where org_id = NEW.org_id and quote_id is null
       and ( (v_email is not null and lower(coalesce(email,'')) = lower(v_email))
          or (v_email is null and lower(coalesce(name,'')) = lower(v_name)) )
     order by updated_at desc limit 1;
  end if;
  -- audit-via-0340
  perform set_config('helm.audit_via', 'quote_sync', true);
  perform set_config('helm.audit_via_quote', NEW.id::text, true);
  if v_lead.id is not null then
    update public.leads set
      name       = v_name,
      email      = coalesce(v_email, email),
      phone      = coalesce(v_phone, phone),
      event_type = coalesce(NEW.event_type, event_type),
      event_date = coalesce(NEW.event_date, event_date),
      budget      = case when v_bchg and v_budget is not null then v_budget else budget end,
      guest_count = case when v_gchg and v_guests is not null then v_guests else guest_count end,
      -- 0478: a lost lead moves back when its cancelled event is restored, or when it gets its first quote
      status     = case when status = 'lost' and v_status in ('quoted','discovery')
                          and (v_lead.quote_id is null
                               or (TG_OP = 'UPDATE' and OLD.status = 'cancelled' and NEW.status is distinct from 'cancelled'))
                        then v_status
                        when status in ('won','lost') and v_status in ('quoted','discovery')
                        then status else v_status end,
      quote_id   = NEW.id,
      updated_at = now()
     where id = v_lead.id;
  -- 0478: the lead of this quote was archived by a person - it stays archived (Restore brings it back with its notes)
  elsif not exists (select 1 from public.lead_archive a
                     where a.org_id = NEW.org_id and a.quote_id = NEW.id and a.action = 'deleted' and a.restored_at is null) then
    insert into public.leads (org_id, name, phone, email, source, event_type, event_date, budget, guest_count, status, quote_id)
      values (NEW.org_id, v_name, v_phone, v_email, 'quote', NEW.event_type, NEW.event_date, v_budget, v_guests, v_status, NEW.id);
  end if;
  perform set_config('helm.audit_via', v_via0, true);
  perform set_config('helm.audit_via_quote', v_viaq0, true);
  return NEW;
end; $function$;

CREATE OR REPLACE FUNCTION public.restore_archived_lead(p_archive_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- helm-0478-restore-one-lead
declare
  v_org  uuid := public.current_org_id();
  v_arc  public.lead_archive;
  v_lead public.leads;
begin
  if auth.uid() is null or v_org is null then
    raise exception 'Sign in to a studio first.' using errcode = '42501';
  end if;
  if not public.has_area('leads', 'edit') then
    raise exception 'You do not have permission to restore leads.' using errcode = '42501';
  end if;

  -- lock the archive row so two clicks cannot restore it twice
  select * into v_arc from public.lead_archive a
   where a.id = p_archive_id and a.org_id = v_org
   for update;
  if not found then
    raise exception 'Archive record not found.' using errcode = 'P0002';
  end if;
  if v_arc.action <> 'deleted' then
    raise exception 'Only deleted leads can be restored.' using errcode = '22023';
  end if;
  if v_arc.restored_at is not null then
    raise exception 'This lead was already restored.' using errcode = '23505';
  end if;
  if v_arc.lead_id is null or v_arc.snapshot is null then
    raise exception 'This archive record has no saved lead to restore.' using errcode = '22023';
  end if;
  if exists (select 1 from public.leads l where l.id = v_arc.lead_id) then
    raise exception 'A live lead with this id already exists - nothing was changed.' using errcode = '23505';
  end if;

  -- rebuild the row from the snapshot (keeps every saved column, including ones added later)
  v_lead := jsonb_populate_record(null::public.leads, v_arc.snapshot);
  v_lead.id         := v_arc.lead_id;
  v_lead.org_id     := v_org;                               -- always the caller's studio
  v_lead.name       := coalesce(nullif(btrim(v_lead.name), ''), v_arc.name, 'Restored lead');
  v_lead.status     := coalesce(v_lead.status, v_arc.status, 'new');
  v_lead.created_at := coalesce(v_lead.created_at, now());
  v_lead.updated_at := now();
  if v_lead.quote_id is not null and not exists
       (select 1 from public.quotes q where q.id = v_lead.quote_id and q.org_id = v_org) then
    v_lead.quote_id := null;
  end if;
  -- 0478: never two leads for one quote
  if v_lead.quote_id is not null and exists
       (select 1 from public.leads l where l.quote_id = v_lead.quote_id and l.org_id = v_org) then
    raise exception 'Another lead on the board already has this quote. Archive that lead first, then restore this one.' using errcode = '22023';
  end if;
  if v_lead.owner is not null and not exists (select 1 from auth.users u where u.id = v_lead.owner) then
    v_lead.owner := null;
  end if;

  insert into public.leads select (v_lead).*;

  update public.lead_archive
     set restored_at = now(), restored_by = auth.uid()
   where id = v_arc.id;

  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
  select auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'lead.restored',
         'leads', v_arc.lead_id::text,
         jsonb_build_object('archive_id', v_arc.id, 'name', v_lead.name), v_org, now();

  return jsonb_build_object('result', 'restored', 'lead_id', v_arc.lead_id);
end $function$;

CREATE OR REPLACE FUNCTION public.client_timeline(p_ref uuid, p_limit integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- helm-0478-same-name (0189 body + two people with the same name and different e-mails stay apart)
declare
  v_me uuid := auth.uid(); v_org uuid := public.current_org_id(); v_role text;
  v_leads boolean; v_quotes boolean; v_fin boolean; v_media boolean; v_staff boolean;
  v_name text; v_phone text; v_email text; v_digits text; v_lname text;
  v_lead_ids uuid[] := '{}'; v_quote_ids uuid[] := '{}'; v_lim int;
  v_items jsonb := '[]'::jsonb; v_rows jsonb; v_status text; v_found boolean := false;
  v_quoted numeric; v_paid numeric; v_totals jsonb := null; v_sections text[] := '{}';
  v_bycur jsonb; v_due numeric := 0;
begin
  if v_me is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select p.role into v_role from public.profiles p where p.id = v_me and p.org_id = v_org;
  if not found or v_role is null or v_role = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;
  if p_ref is null then raise exception 'not found' using errcode = 'P0002'; end if;

  v_leads := public.has_area('leads', 'view');
  v_quotes := public.has_area('quotes', 'view');
  v_fin := public.has_area('finance', 'view');
  v_media := public.has_area('media', 'view');
  v_staff := public.has_area('staff', 'view');
  v_lim := greatest(1, least(500, coalesce(p_limit, 300)));

  -- 1. the anchor: a lead (leads area) or an event (quotes area) of this studio
  if v_leads then
    select l.name, l.phone, l.email into v_name, v_phone, v_email
      from public.leads l where l.id = p_ref and l.org_id = v_org;
    v_found := found;
  end if;
  if not v_found and v_quotes then
    select q.client ->> 'name', q.client ->> 'phone', q.client ->> 'email' into v_name, v_phone, v_email
      from public.quotes q where q.id = p_ref and q.org_id = v_org and q.deleted_at is null;
    v_found := found;
  end if;
  if not v_found then raise exception 'not found' using errcode = 'P0002'; end if;

  v_name := nullif(btrim(coalesce(v_name, '')), '');
  v_lname := lower(v_name);
  v_digits := nullif(right(regexp_replace(coalesce(v_phone, ''), '\D', '', 'g'), 10), '');
  if char_length(coalesce(v_digits, '')) < 7 then v_digits := null; end if;
  v_email := nullif(lower(btrim(coalesce(v_email, ''))), '');

  -- 2. the same persons leads and events (own studio only)
  select coalesce(array_agg(l.id), '{}') into v_lead_ids from public.leads l
   where l.org_id = v_org and (l.id = p_ref
      or (v_digits is not null and right(regexp_replace(coalesce(l.phone, ''), '\D', '', 'g'), 10) = v_digits)
      or (v_email is not null and lower(btrim(coalesce(l.email, ''))) = v_email)
      or (v_lname is not null and lower(btrim(coalesce(l.name, ''))) = v_lname
          and (v_email is null or btrim(coalesce(l.email, '')) = '')
          and (v_digits is null or char_length(regexp_replace(coalesce(l.phone, ''), '\D', '', 'g')) < 7)));
  select coalesce(array_agg(q.id), '{}') into v_quote_ids from public.quotes q
   where q.org_id = v_org and q.deleted_at is null and (q.id = p_ref
      or q.id in (select l.quote_id from public.leads l where l.org_id = v_org and l.id = any(v_lead_ids))
      or (v_digits is not null and right(regexp_replace(coalesce(q.client ->> 'phone', ''), '\D', '', 'g'), 10) = v_digits)
      or (v_email is not null and lower(btrim(coalesce(q.client ->> 'email', ''))) = v_email)
      or (v_lname is not null and lower(btrim(coalesce(q.client ->> 'name', ''))) = v_lname
          and (v_email is null or btrim(coalesce(q.client ->> 'email', '')) = '')
          and (v_digits is null or char_length(regexp_replace(coalesce(q.client ->> 'phone', ''), '\D', '', 'g')) < 7)));
  -- events linked from a matched lead pull that lead in too
  select coalesce(array_agg(distinct x), '{}') into v_lead_ids from (
    select unnest(v_lead_ids) x union
    select l.id from public.leads l where l.org_id = v_org and l.quote_id = any(v_quote_ids)) s;

  -- 3. timeline parts, each gated by the access matrix
  if v_leads then
    v_sections := v_sections || 'leads'::text;
    select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('kind', 'leads', 'at', l.created_at, 'id', l.id,
               'title', 'Lead added: ' || coalesce(nullif(l.name, ''), 'lead'),
               'subtitle', concat_ws(' / ', nullif(l.status, ''), nullif(l.event_type, ''), nullif(l.source, ''), to_char(l.event_date, 'YYYY-MM-DD')),
               'link', 'leads.html?hs=' ) as j
        from public.leads l where l.org_id = v_org and l.id = any(v_lead_ids)
      union all
      select jsonb_build_object('kind', 'leads', 'at', l.updated_at, 'id', l.id,
               'title', 'Lead status: ' || l.status, 'subtitle', coalesce(nullif(l.name, ''), ''),
               'link', 'leads.html?hs=')
        from public.leads l where l.org_id = v_org and l.id = any(v_lead_ids)
         and l.updated_at is not null and l.updated_at > l.created_at + interval '1 minute' and nullif(l.status, '') is not null) s;
    v_items := v_items || v_rows;
    select l.status into v_status from public.leads l where l.org_id = v_org and l.id = any(v_lead_ids)
     order by l.updated_at desc nulls last limit 1;
  end if;

  if v_quotes then
    v_sections := v_sections || 'events'::text;
    select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('kind', 'events', 'at', q.created_at, 'id', q.id,
               'title', 'Event created: ' || coalesce(nullif(q.title, ''), q.code),
               'subtitle', concat_ws(' / ', q.code, nullif(q.event_type, ''), to_char(q.event_date, 'YYYY-MM-DD')),
               'link', 'event.html?id=' || q.id::text) as j
        from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids)
      union all
      select jsonb_build_object('kind', 'events', 'at', q.confirmed_at, 'id', q.id,
               'title', 'Event confirmed: ' || coalesce(nullif(q.title, ''), q.code),
               'subtitle', concat_ws(' / ', q.code, nullif(q.approval_status, '')),
               'link', 'event.html?id=' || q.id::text)
        from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids) and q.confirmed_at is not null
      union all
      select jsonb_build_object('kind', 'events', 'at', q.updated_at, 'id', q.id,
               'title', 'Status now: ' || public.helm_quote_status_label(q.status, q.lifecycle_stage, q.approval_status),
               'subtitle', concat_ws(' / ', q.code, nullif(q.approval_status, '')),
               'link', 'event.html?id=' || q.id::text)
        from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids)
         and q.updated_at > q.created_at + interval '1 minute'
      union all
      select jsonb_build_object('kind', 'events', 'at', v.created_at, 'id', v.id,
               'title', 'Quote version ' || v.version_no || coalesce(': ' || nullif(v.label, ''), ''),
               'subtitle', q.code, 'link', 'event.html?id=' || q.id::text)
        from public.quote_versions v join public.quotes q on q.id = v.quote_id and q.org_id = v_org
       where v.org_id = v_org and v.quote_id = any(v_quote_ids)) s;
    v_items := v_items || v_rows;
    if cardinality(v_quote_ids) > 0 then   -- the latest event's stage wins over a lead status
      select public.helm_quote_status_label(q.status, q.lifecycle_stage, q.approval_status) into v_status from public.quotes q
       where q.org_id = v_org and q.id = any(v_quote_ids) order by q.updated_at desc nulls last limit 1;
    end if;
    -- 0068: same fallback as the app (store-api mapQuoteSummary / budget.summary):
    -- pricing.total, then an older top-level total column if this database has one.
    select coalesce(sum(coalesce(
             case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric end,
             case when (to_jsonb(q) ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (to_jsonb(q) ->> 'total')::numeric end,
             0)), 0) into v_quoted
      from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids);
    v_totals := jsonb_build_object('quoted', round(v_quoted, 2), 'events', cardinality(v_quote_ids));
  end if;

  if v_fin then
    v_sections := v_sections || 'payments'::text;
    select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('kind', 'payments', 'at', coalesce(pm.paid_at, pm.created_at), 'id', pm.id,
               'title', case when pm.status = 'paid' then 'Payment received' else 'Payment ' || pm.status end
                        || coalesce(' (' || pm.receipt_no || ')', ''),
               'subtitle', concat_ws(' / ', q.code, pm.currency || ' ' || to_char(pm.amount, 'FM999999999990.00'), nullif(pm.method, '')),
               'link', 'settlement.html?quote=' || q.id::text) as j
        from public.quote_payments pm join public.quotes q on q.id = pm.quote_id and q.org_id = v_org
       where pm.org_id = v_org and pm.quote_id = any(v_quote_ids)
      union all
      select jsonb_build_object('kind', 'payments', 'at', coalesce(m.paid_at, m.created_at), 'id', m.id,
               'title', 'Milestone: ' || coalesce(nullif(m.label, ''), 'payment') || ' (' || m.status || ')',
               'subtitle', concat_ws(' / ', q.code, to_char(m.amount, 'FM999999999990.00'), 'due ' || to_char(m.due_date, 'YYYY-MM-DD')),
               'link', 'settlement.html?quote=' || q.id::text)
        from public.payment_milestones m join public.quotes q on q.id = m.quote_id and q.org_id = v_org
       where m.org_id = v_org and m.quote_id = any(v_quote_ids)) s;
    v_items := v_items || v_rows;
    -- 0068: same rule as the settlement page (store-api settlement.summary), per event:
    -- the quote_payments LEDGER when that event has any ledger row, otherwise its paid milestones.
    -- 0160: paid stays the 0068 rule (ledger when the event has any ledger row, else paid milestones),
    -- DUE = per CONFIRMED event, max(invoice total - paid, 0), invoice total = quote total + APPROVED
    -- change orders (the same balance the settlement page shows). Unconfirmed quotes owe nothing yet.
    select coalesce(sum(pd), 0), coalesce(sum(case when st = 'confirmed' then greatest(inv - pd, 0) else 0 end), 0)
      into v_paid, v_due
      from (select q.status as st, coalesce(
             case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric end,
             case when (to_jsonb(q) ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (to_jsonb(q) ->> 'total')::numeric end,
             0)
                   + coalesce((select sum(c.price_delta) from public.change_requests c
                                where c.org_id = v_org and c.quote_id = q.id and c.status = 'approved'), 0) as inv,
                   case when exists (select 1 from public.quote_payments x where x.org_id = v_org and x.quote_id = q.id)
                     then (select coalesce(sum(pm.amount), 0) from public.quote_payments pm
                            where pm.org_id = v_org and pm.quote_id = q.id and pm.status = 'paid')
                     else (select coalesce(sum(m.amount), 0) from public.payment_milestones m
                            where m.org_id = v_org and m.quote_id = q.id and m.status = 'paid') end as pd
              from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids)) s;
    v_totals := coalesce(v_totals, '{}'::jsonb) || jsonb_build_object('paid', round(v_paid, 2));
    if v_quotes then
      v_totals := v_totals || jsonb_build_object('due', round(v_due, 2));
    end if;
  end if;

  -- per-currency-0094: the same quoted / paid / due, one row per quote currency
  if v_totals is not null and cardinality(v_quote_ids) > 0 then
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('currency', cur, 'events', n,
             'quoted', case when v_quotes then round(qd, 2) end,
             'paid', case when v_fin then round(pd, 2) end,
             'due', case when v_quotes and v_fin then round(dd, 2) end)) order by cur), '[]'::jsonb) into v_bycur
      from (select cur, count(*) as n, sum(base) as qd, sum(pd) as pd,
                   sum(case when st = 'confirmed' then greatest(base + chg - pd, 0) else 0 end) as dd
              from (select coalesce(nullif(upper(btrim(q.currency)), ''), 'INR') as cur, q.status as st,
                           coalesce(
             case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric end,
             case when (to_jsonb(q) ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (to_jsonb(q) ->> 'total')::numeric end,
             0) as base,
                           coalesce((select sum(c.price_delta) from public.change_requests c
                                      where c.org_id = v_org and c.quote_id = q.id and c.status = 'approved'), 0) as chg,
                           case when exists (select 1 from public.quote_payments x where x.org_id = v_org and x.quote_id = q.id)
                             then (select coalesce(sum(pm.amount), 0) from public.quote_payments pm
                                    where pm.org_id = v_org and pm.quote_id = q.id and pm.status = 'paid')
                             else (select coalesce(sum(m.amount), 0) from public.payment_milestones m
                                    where m.org_id = v_org and m.quote_id = q.id and m.status = 'paid') end as pd
                      from public.quotes q where q.org_id = v_org and q.id = any(v_quote_ids)) e
             group by cur) s;
    v_totals := v_totals || jsonb_build_object('by_currency', v_bycur);
  end if;

  if v_quotes or v_media then
    v_sections := v_sections || 'files'::text;
    select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('kind', 'files', 'at', f.created_at, 'id', f.id,
               'title', 'File uploaded: ' || coalesce(nullif(f.filename, ''), 'file'),
               'subtitle', q.code, 'link', 'event.html?id=' || q.id::text) as j
        from public.event_files f join public.quotes q on q.id = f.quote_id and q.org_id = v_org
       where f.org_id = v_org and f.quote_id = any(v_quote_ids)) s;
    v_items := v_items || v_rows;
  end if;

  if v_staff then
    v_sections := v_sections || 'tasks'::text;
    select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('kind', 'tasks', 'at', coalesce(t.completed_at, t.created_at), 'id', t.id,
               'title', 'Task: ' || coalesce(nullif(t.title, ''), 'task'),
               'subtitle', concat_ws(' / ', q.code, nullif(t.status, ''), nullif(t.assignee_name, '')),
               'link', 'ops.html?quote=' || q.id::text) as j
        from public.event_tasks t join public.quotes q on q.id = t.quote_id and q.org_id = v_org
       where t.org_id = v_org and t.quote_id = any(v_quote_ids)) s;
    v_items := v_items || v_rows;
  end if;

  -- messages: only event chats the caller can already see (membership / broadcast)
  v_sections := v_sections || 'messages'::text;
  select coalesce(jsonb_agg(j), '[]'::jsonb) into v_rows from (
    select jsonb_build_object('kind', 'messages', 'at', m.created_at, 'id', m.id,
             'title', 'Message in ' || coalesce(nullif(c.title, ''), 'event chat'),
             'subtitle', left(case when m.kind = 'text' then coalesce(m.body, '') else '[' || coalesce(m.kind, 'media') || ']' end, 140),
             'link', 'chat.html?c=' || c.id::text) as j
      from public.chat_messages m join public.chat_conversations c on c.id = m.conversation_id and c.org_id = v_org
     where m.org_id = v_org and not coalesce(m.deleted, false) and c.quote_id = any(v_quote_ids)
       and public.chat_can_see(c.id)
     order by m.created_at desc limit 100) s;
  v_items := v_items || v_rows;

  select coalesce(jsonb_agg(e order by (e ->> 'at')::timestamptz desc nulls last), '[]'::jsonb) into v_items
    from (select e from jsonb_array_elements(v_items) e order by (e ->> 'at')::timestamptz desc nulls last limit v_lim) s;

  return jsonb_build_object(
    'client', jsonb_build_object('name', coalesce(v_name, 'Client'), 'phone', v_phone, 'email', v_email, 'status', v_status),
    'totals', v_totals, 'sections', to_jsonb(v_sections),
    'counts', jsonb_strip_nulls(jsonb_build_object('leads', case when v_leads then cardinality(v_lead_ids) end,
                                                   'events', case when v_quotes then cardinality(v_quote_ids) end)),
    'items', v_items);
end $function$;

-- same grants as before (create or replace keeps them, stated again for a fresh database)
revoke all on function public.convert_lead_to_quote(uuid) from public, anon;
grant execute on function public.convert_lead_to_quote(uuid) to authenticated, service_role;
revoke all on function public.sync_quote_to_lead() from public, anon, authenticated;
revoke all on function public.restore_archived_lead(uuid) from public, anon;
grant execute on function public.restore_archived_lead(uuid) to authenticated, service_role;
revoke all on function public.client_timeline(uuid, integer) from public, anon;
grant execute on function public.client_timeline(uuid, integer) to authenticated, service_role;

-- one row per check (all should be true)
select 'r305 leads: ' || p.proname as check_name, p.prosrc like '%' || v.mark || '%' as ok
  from (values ('convert_lead_to_quote', 'helm-0478-convert-lead'), ('sync_quote_to_lead', 'helm-0478-lead-sync'),
               ('restore_archived_lead', 'helm-0478-restore-one-lead'), ('client_timeline', 'helm-0478-same-name')) v(fn, mark)
  join pg_proc p on p.proname = v.fn and p.pronamespace = 'public'::regnamespace
 order by 1;
