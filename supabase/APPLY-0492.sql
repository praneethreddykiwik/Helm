-- APPLY-0492 - R312: security, billing and digest e-mails go to the person's CURRENT sign-in address. Paste the whole file and press Run.
-- Safe to run twice. Run it after APPLY-0491. STAGING first, LIVE only when the release is approved.
-- Five function bodies only. No row is changed and nothing is sent by this file. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0492_r312_last_open.sql - R312 (18 Dec 2026): the last open rows of the review of 16 Dec.
-- Forward-only, additive, safe to run twice. ASCII only. No stored row is changed. REQUIRES 0491.
--
-- In plain words:
--   1  Security, admin, plan and inbox e-mails go to the address the person signs in with today. People who changed
--      their sign-in e-mail before 0484 still had the old address in the team list copy, and these e-mails used it.
--      Now they read the sign-in address first (the stored copy only when there is none). Nothing stored is changed.
--   (Assign and send tasks: nothing to add. 0486 closed the tasks table and a signed-in person has no write right on
--    the work links table at all. tests/db/r312-last-open.sql proves both.)

-- ---- 1) e-mails follow the current sign-in address -----------------------------------------------------------------------------

-- r312-0492: latest body, profiles replaced by profiles with the sign-in e-mail (1 places)
CREATE OR REPLACE FUNCTION public._r285_mail(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r312-0492: recipients read the current sign-in e-mail (auth.users), the profiles copy only when there is none
-- r35-0285
declare e public.studio_security_events; v_to jsonb; v_extra uuid; v_skip uuid[] := '{}';
begin
  select * into e from public.studio_security_events x where x.id = p_id;
  if e.id is null or exists (select 1 from public.organizations o where o.id = e.org_id and coalesce(o.is_sample_master, false)) then return null; end if;
  v_extra := case when e.kind in ('admin_removed', 'admin_added', 'sessions_ended', 'flag_cleared') then e.target_user end;
  -- an admin removed through Control Center -> Team (0283): the owner, that admin and the asker already get the r33
  -- e-mail - this one goes to the other admins only (one e-mail per person)
  if coalesce((e.detail ->> 'via_r33')::boolean, false) then
    v_skip := array_remove(array[public._r283_owner(e.org_id), e.target_user, nullif(e.detail ->> 'r33_asker', '')::uuid], null);
    v_extra := null;
  end if;
  select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to
    from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
   where p.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
     and (p.id in (select a from public._r285_admins(e.org_id) a) or (v_extra is not null and p.id = v_extra))
     and not (p.id = any (v_skip));
  return jsonb_build_object('to', v_to, 'data', (e.detail - 'target_id' - 'effective_at' - 'via_r33' - 'r33_asker') || jsonb_build_object('event', e.kind,
    'by', coalesce(e.detail ->> 'by', e.actor_name), 'target', e.detail ->> 'target'));
end $function$;

-- r312-0492: latest body, profiles replaced by profiles with the sign-in e-mail (2 places)
CREATE OR REPLACE FUNCTION public._r283_mail(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r312-0492: recipients read the current sign-in e-mail (auth.users), the profiles copy only when there is none
-- r33-0283: recipients resolved here (never from the row). Admin changes -> the owner + the admin it is about + the asker;
-- ownership changes -> every active admin. Never to an unsubscribed address (0165); never for the sample studio.
declare e public.team_safety_events; v_to jsonb; v_owner uuid; v_tz text; v_eff text; v_studio text;
begin
  select * into e from public.team_safety_events x where x.id = p_id;
  if e.id is null or exists (select 1 from public.organizations o where o.id = e.org_id and coalesce(o.is_sample_master, false)) then return null; end if;
  v_owner := public._r283_owner(e.org_id);
  select o.name into v_studio from public.organizations o where o.id = e.org_id;
  v_tz := public._r23_tz(e.org_id);
  if e.detail ? 'effective_at' then
    v_eff := to_char((e.detail ->> 'effective_at')::timestamptz at time zone v_tz, 'DD Mon YYYY, HH24:MI') || ' (' || v_tz || ')';
  end if;
  if e.event like 'admin\_%' then
    select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to
      from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
     where p.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
       and p.id in (v_owner, e.target_user, nullif(e.detail ->> 'requested_by', '')::uuid)
       and (p.org_id = e.org_id or p.id = e.target_user)
       and (p.id = e.target_user or not public._r283_is_off(p.id, e.org_id))   -- only the person it is about, if deactivated
       and not public.email_is_opted_out(null, p.email);
  elsif e.event like 'owner\_%' then
    select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to
      from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
     where p.org_id = e.org_id and p.role = 'admin' and not public._r283_is_off(p.id, e.org_id)
       and p.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and not public.email_is_opted_out(null, p.email);
  else
    return null;
  end if;
  return jsonb_build_object('to', v_to, 'data', jsonb_build_object(
    'event', e.event, 'studio', v_studio, 'kind', e.detail ->> 'kind', 'target', e.detail ->> 'target', 'by', e.detail ->> 'by',
    'role_label', e.detail ->> 'role_label', 'from', e.detail ->> 'from', 'to', e.detail ->> 'to', 'when', v_eff));
end $function$;

-- r312-0492: latest body, profiles replaced by profiles with the sign-in e-mail (1 places)
CREATE OR REPLACE FUNCTION public._r120_plan_mail(p_org uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r312-0492: recipients read the current sign-in e-mail (auth.users), the profiles copy only when there is none
-- r120-0328
declare o public.organizations; v_to jsonb; v_choice text; v_sample boolean := false; d jsonb := coalesce(p_payload, '{}'::jsonb);
begin
  select * into o from public.organizations x where x.id = p_org;
  if o.id is null or coalesce(o.is_sample_master, false) then return null; end if;
  select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to
    from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
   where p.id in (select a from public._r285_admins(p_org) a)
     and p.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and not public.email_is_opted_out(null, p.email);
  v_choice := to_jsonb(o) ->> 'upgrade_choice';
  begin
    execute 'select exists (select 1 from public.quotes q where q.org_id = $1 and q.is_demo)' into v_sample using p_org;
  exception when others then v_sample := false;
  end;
  return jsonb_build_object('to', v_to, 'data', jsonb_build_object(
    'studio', o.name, 'plan', d ->> 'plan', 'interval', d ->> 'interval', 'period_start', d ->> 'period_start',
    'period_end', d ->> 'period_end', 'renews_on', d ->> 'renews_on',
    'was_trial', coalesce((d ->> 'was_trial')::boolean, false), 'choice', v_choice, 'has_sample', coalesce(v_sample, false)));
end $function$;

-- r312-0492: latest body, profiles replaced by profiles with the sign-in e-mail (1 places)
CREATE OR REPLACE FUNCTION public._r23_digest_mail(p_org uuid, p_user uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r312-0492: recipients read the current sign-in e-mail (auth.users), the profiles copy only when there is none
-- r23-inbox-0266
-- r33-0283 B1: never for a deactivated member
declare v_mode text; v_email text; v_name text; v_ids uuid[]; v_items jsonb; v_more integer; v_tz text := public._r23_tz(p_org);
begin
  if p_org is null or p_user is null then return null; end if;
  if public._r283_is_off(p_user, p_org) then return null; end if;
  v_mode := public._r23_mode(p_org, p_user);
  if v_mode = 'off' then return null; end if;
  if to_regprocedure('public._tb179_no_send(uuid)') is not null and public._tb179_no_send(p_org) then return null; end if;
  select lower(btrim(p.email)), nullif(btrim(split_part(coalesce(p.full_name, ''), ' ', 1)), '') into v_email, v_name
    from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p where p.id = p_user and p.org_id = p_org;
  if v_email is null or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return null; end if;
  if to_regprocedure('public.email_is_opted_out(uuid,text)') is not null and public.email_is_opted_out(null, v_email) then return null; end if;
  begin
    select array_agg(x::uuid) into v_ids from jsonb_array_elements_text(coalesce(p_payload -> 'ids', '[]'::jsonb)) x;
  exception when others then return null;
  end;
  if v_ids is null then return null; end if;
  with r as materialized (select * from public._r23_rows(p_org, p_user))
  select coalesce((select jsonb_agg(jsonb_build_object(
             'title', public._r23_label(r.kind, r.detail),
             'event', left(q.title, 120), 'code', left(q.code, 40),
             'at', to_char(r.sort_at at time zone v_tz, 'DD/MM/YYYY HH12:MI am')) order by r.sort_at desc)
           from r left join public.quotes q on q.id = r.quote_id and q.org_id = p_org
          where r.is_unread and r.id = any (v_ids)), '[]'::jsonb),
         (select count(*) from r where r.is_unread and not (r.id = any (v_ids)))
    into v_items, v_more;
  if jsonb_array_length(v_items) = 0 then return null; end if;
  return jsonb_build_object('to', jsonb_build_array(v_email), 'data', jsonb_build_object(
    'studio', (select o.name from public.organizations o where o.id = p_org),
    'name', v_name, 'mode', coalesce(p_payload ->> 'mode', v_mode),
    'items', v_items, 'count', jsonb_array_length(v_items), 'more', v_more));
end $function$;

-- r312-0492: latest body, profiles replaced by profiles with the sign-in e-mail (2 places)
CREATE OR REPLACE FUNCTION public.helm_notice_outbox_claim(p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r312-0492: recipients read the current sign-in e-mail (auth.users), the profiles copy only when there is none
-- r21-trial-paid-0244: each row is handed out once (claim + mark); recipients resolved here, never from the row
declare r record; v_out jsonb := '[]'::jsonb; v_to jsonb; v_data jsonb; q public.sales_requests;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then raise exception 'not authorized' using errcode = '42501'; end if;
  update public.helm_notice_outbox set status = 'failed', sent_at = now() where sent_at is null and attempts >= public._r342_max_attempts();
  for r in
    select o.* from public.helm_notice_outbox o
     where o.sent_at is null and (o.claimed_at is null or o.claimed_at < now() - interval '10 minutes')
     order by o.created_at
     limit greatest(1, least(coalesce(p_limit, 25), 100))
     for update skip locked
  loop
    v_to := '[]'::jsonb; v_data := null;
    if r.kind = 'sales_request' then
      select * into q from public.sales_requests where id = r.ref_id;
      if found then
        v_to := jsonb_build_array(public._helm_sales_email());
        v_data := jsonb_build_object('studio', q.studio_name, 'account', (select o.name from public.organizations o where o.id = q.org_id),
          'plan', coalesce(q.plan_name, q.plan_code), 'interval', q.billing_interval, 'name', q.contact_name, 'email', q.contact_email,
          'phone', q.contact_phone, 'message', q.message, 'source', q.source, 'created_at', q.created_at,
          'subscription_status', (select s.status from public.studio_subscriptions s where s.org_id = q.org_id));
      end if;
    elsif r.kind = 'upgrade_ask' and r.org_id is not null then
      select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to
        from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
       where p.org_id = r.org_id and p.role = 'admin' and p.email is not null
         and not public.email_is_opted_out(null, p.email);   -- Helm-level unsubscribe (0165) is respected
      v_data := jsonb_build_object('who', r.payload ->> 'who', 'studio', (select o.name from public.organizations o where o.id = r.org_id));
    elsif r.kind in ('close_request', 'close_decision') and r.org_id is not null and r.ref_id is not null then
      -- r22-closure-0254: close request / decision e-mails (recipients resolved here)
      v_data := public._r22_close_mail(r.org_id, r.ref_id, r.kind);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind = 'studio_identity' and r.org_id is not null then
      -- r23-studio-name-0257: Helm HQ changed the studio name / link -> the studio's admins
      select coalesce(jsonb_agg(distinct lower(p.email)), '[]'::jsonb) into v_to from (select p0.id, p0.org_id, p0.role, p0.full_name, coalesce(nullif(btrim(u0.email), ''), p0.email) as email from public.profiles p0 left join auth.users u0 on u0.id = p0.id) p
       where p.org_id = r.org_id and p.role = 'admin' and p.email is not null and not public.email_is_opted_out(null, p.email);
      v_data := jsonb_build_object('name_from', r.payload ->> 'name_from', 'name_to', r.payload ->> 'name_to',
        'link_from', r.payload ->> 'link_from', 'link_to', r.payload ->> 'link_to');
    elsif r.kind = 'inbox_digest' and r.org_id is not null and r.ref_id is not null then
      -- r23-inbox-0266: inbox e-mail digest (still-unread items re-checked here)
      v_data := public._r23_digest_mail(r.org_id, r.ref_id, r.payload);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind in ('sales_enquiry', 'sales_enquiry_ack', 'suggestion') and r.ref_id is not null then
      -- r24-contact-0271: Contact sales / a suggestion -> the HQ address, the thank-you to the sender (re-checked here)
      v_data := public._r24s_mail(r.kind, r.ref_id);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind = 'hq_staff' and r.ref_id is not null then
      -- r27-hq-staff-0277: HQ staff change -> the person + every Owner (resolved in _hq27_staff_mail)
      v_data := public._hq27_staff_mail(r.ref_id);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind = 'team_safety' and r.ref_id is not null then
      -- r33-team-0283: admin / owner change -> recipients resolved in _r283_mail
      v_data := public._r283_mail(r.ref_id);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind = 'studio_security' and r.ref_id is not null then
      -- r35-paysafe-0285: payment details / sensitive settings -> every admin (resolved in _r285_mail)
      v_data := public._r285_mail(r.ref_id);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    elsif r.kind = 'plan_active' and r.org_id is not null then
      -- r120-plan-0328: HQ activated a plan -> the owner + every admin (resolved in _r120_plan_mail)
      v_data := public._r120_plan_mail(r.org_id, r.payload);
      v_to := coalesce(v_data -> 'to', '[]'::jsonb); v_data := v_data -> 'data';
    end if;
    -- r33-team-0283: never to a deactivated member of the studio (a team_safety notice about that person still reaches them)
    if r.org_id is not null and r.kind <> 'team_safety' then v_to := public._r283_drop_off(r.org_id, v_to); end if;
    if v_data is null or jsonb_array_length(v_to) = 0 then
      update public.helm_notice_outbox set status = 'skipped', sent_at = now() where id = r.id;
      continue;
    end if;
    update public.helm_notice_outbox set claimed_at = now(), attempts = attempts + 1 where id = r.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', r.id, 'kind', r.kind, 'to', v_to, 'data', v_data));
  end loop;
  return v_out;
end $function$;



do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (492, '0492_r312_last_open') on conflict (num) do nothing;
  end if;
end $$;


-- checks (read only): every row must say true
select 'current sign-in e-mail used for security alerts' as check_name, position('auth.users' in pg_get_functiondef('public._r285_mail(uuid)'::regprocedure)) > 0 as ok
union all select 'current sign-in e-mail used for admin changes', position('auth.users' in pg_get_functiondef('public._r283_mail(uuid)'::regprocedure)) > 0
union all select 'current sign-in e-mail used for plan notices', position('auth.users' in pg_get_functiondef('public._r120_plan_mail(uuid,jsonb)'::regprocedure)) > 0
union all select 'current sign-in e-mail used for the digest', position('auth.users' in pg_get_functiondef('public._r23_digest_mail(uuid,uuid,jsonb)'::regprocedure)) > 0
union all select 'outsiders still cannot call the mail helpers', not has_function_privilege('anon', 'public._r285_mail(uuid)', 'execute');

commit;
