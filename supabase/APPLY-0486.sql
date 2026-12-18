-- APPLY-0486 - R307, the last open review items. Paste the whole file and press Run. Safe to run twice.
-- Run it after the four R305 parts (APPLY-0478-0479, 0480, 0481, 0482-0485). STAGING first, LIVE only when the release is approved.
-- It first checks that every function it replaces is the version that was tested. If not it stops and changes nothing.
-- The result is one row: ok must be t. To go back: UNDO-0486.sql.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
do $r307guard$
declare v_bad text;
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public._r485_pay_moved(text,date,uuid)')) is distinct from 'e6d9d5dc096ecd8f69e3ab251d980e8a' then
    raise exception 'R307: run APPLY-0482-0485 first. Nothing was changed.';
  end if;
  with v(f, ok, want, must) as (values
    ('_r21_event_money(uuid,uuid,boolean)', '65231bc204014537ed2ee3eab91a46ab 65c333291f0ee367aaf9eeb31b745af8', '65c333291f0ee367aaf9eeb31b745af8', true),
    ('_r372_cancelled_row(uuid,uuid)', '8c34ac6c3876930125454d1419d19052 c03bc64c63a2a698a5ce72d699722cf7', 'c03bc64c63a2a698a5ce72d699722cf7', true),
    ('_r387_event_pnl(uuid,uuid,jsonb)', '38a54ce3850efdba4092f320da5f0f59 31b2ed2a82752380a526a4bc3a4d1431', '31b2ed2a82752380a526a4bc3a4d1431', true),
    ('_r486_can_assign()', 'd9e33cc40cbd7a55836d4bf13ac3e28e', 'd9e33cc40cbd7a55836d4bf13ac3e28e', false),
    ('_r486_due_now(uuid)', '216c46b1d7ff4e1f59c8104f0e027c2f', '216c46b1d7ff4e1f59c8104f0e027c2f', false),
    ('_r486_export_area(text)', 'c761e8a9169090b55e061b22ad8e4a9d', 'c761e8a9169090b55e061b22ad8e4a9d', false),
    ('_r486_export_gate()', '53573577d1486da5375367b4660a7b74', '53573577d1486da5375367b4660a7b74', false),
    ('_r486_export_row(jsonb,jsonb)', '48cd2e2aae4aca5d77bdc500885c10d7', '48cd2e2aae4aca5d77bdc500885c10d7', false),
    ('_r486_export_sections()', 'bced20664bf991b62dea4c031ae4eda8', 'bced20664bf991b62dea4c031ae4eda8', false),
    ('_r486_phone_like(text,text)', 'aa52884be333a529604b9a95e6e9ae24', 'aa52884be333a529604b9a95e6e9ae24', false),
    ('_r486_private_field(text)', 'c71f03fe3ef4b864fe580153ef4f1b46', 'c71f03fe3ef4b864fe580153ef4f1b46', false),
    ('_r486_public_terms(uuid)', '79fcb904b498dafcf2a1cecaac4e3ce2', '79fcb904b498dafcf2a1cecaac4e3ce2', false),
    ('_r486_recovered(uuid,uuid)', '3611fb1fa78ad0f7e1aa7b6d91f6670d', '3611fb1fa78ad0f7e1aa7b6d91f6670d', false),
    ('_r486_studio_terms(uuid)', '4fdebe9403ffc325e204ff6bbabbca44', '4fdebe9403ffc325e204ff6bbabbca44', false),
    ('_r486_tg_person_name()', '291df3823adfccabf9a6d9c684e28f0c', '291df3823adfccabf9a6d9c684e28f0c', false),
    ('_r486_tg_studio_name()', 'bc3a546ebef8291e063667a1db4e7dd6', 'bc3a546ebef8291e063667a1db4e7dd6', false),
    ('_r486_web_address(text)', '72673e020b607767eab0d8d9a66ed1e9', '72673e020b607767eab0d8d9a66ed1e9', false),
    ('_vb_event_pnl__pre0372(uuid,uuid)', 'f7d93e72460fcb3902b13f362d15b16c bd42b0705334b2d01bb3a2884c9846d4', 'bd42b0705334b2d01bb3a2884c9846d4', true),
    ('event_money_cash(uuid)', 'f5c0905afba4e808e1d29f743f3c50f1 41aa14b8c3adb0ddea8e99e06f1f753b', '41aa14b8c3adb0ddea8e99e06f1f753b', true),
    ('event_money_header(uuid)', '8dc9826d71d0638b9c67c7e56de52940 75c8ccfd2719c251e38fc3a8922c2a45', '75c8ccfd2719c251e38fc3a8922c2a45', true),
    ('export_studio_section(uuid,text,text)', '96acfa68745e2b7627a14ad29df54bd4', '96acfa68745e2b7627a14ad29df54bd4', false),
    ('export_studio_start()', '58bf91d74bcaf633b62985b3d1b99ea2', '58bf91d74bcaf633b62985b3d1b99ea2', false),
    ('hq_payment_review_add(text,uuid,bigint,text,date,text,text)', '23b1b9327726401b963a6690a3d9b550', '23b1b9327726401b963a6690a3d9b550', false),
    ('hq_payment_review_done(uuid,text)', '1bc8d37e662e3ffc31be27bab4896d61', '1bc8d37e662e3ffc31be27bab4896d61', false),
    ('hq_today_panel()', 'a24f3f38a877510ab2fcc2943fc9c2de b60460cc0c1ba9847e86c5fcc573c019', 'b60460cc0c1ba9847e86c5fcc573c019', true),
    ('insights_event_costs(date,date)', '3df36297907df1c2386b3fbd48850128 303b7a894d6af3a3ae15a17347b73f2f', '303b7a894d6af3a3ae15a17347b73f2f', true),
    ('payment_link_begin__pre0039(uuid,integer)', '9096ea2ffb95293e68cc8bdc9f3a845a c28ff354628a3b403b1610b2c35e93e9', 'c28ff354628a3b403b1610b2c35e93e9', true),
    ('public_get_quote(uuid)', '175d82a4cf64c2200d0c6d6843dbb89a d8b844a1795c2dcccf9288dda78cc4e6', 'd8b844a1795c2dcccf9288dda78cc4e6', true),
    ('rating_averages(text)', '7904b6922d018b13c10ad41db793061f', '7904b6922d018b13c10ad41db793061f', false),
    ('razorpay_settle(uuid,text,text,bigint,text)', '91f037a384a8eb6881f656b2789157f9 fe5b35d50bd3b46f6dbe57abd83b595e', 'fe5b35d50bd3b46f6dbe57abd83b595e', true),
    ('studio_cost_breakdown(date,date)', 'caa4e8fdda3d9b006c1caae0b8aecf29 8e07920919b76484a9ddcc8d5b137e74', '8e07920919b76484a9ddcc8d5b137e74', true),
    ('studio_search(text,integer)', 'deaecbe60a3c2f533d8d0eebcc3de39d 07adbd0c530a33858cbef7cc0a5da774', '07adbd0c530a33858cbef7cc0a5da774', true),
    ('tg_consent_snapshot()', '3b1a05e767ab64e43dc620d49189e12b 5c7b309452109d022e207cf1a227d8f9', '5c7b309452109d022e207cf1a227d8f9', true))
  select string_agg(v.f, ', ') filter (where ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is null and v.must) or ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is not null and position((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) in v.ok) = 0))
    into v_bad from v;
  if v_bad is not null then raise exception 'R307 stopped, nothing was changed. These functions are not the tested version: %', v_bad; end if;
end $r307guard$;
do $$ begin
  if to_regprocedure('public._r485_pay_moved(text,date,uuid)') is null then raise exception 'STOP 0486: run 0478 to 0485 first (R305)'; end if;
end $$;
create or replace function public._r486_phone_like(p_stored text, p_typed text)
returns boolean language sql immutable set search_path = '' as $function$
  -- r307-0486: two ways of writing one number. p_typed = digits only, without leading zeros, 5 or more
  select case when p_typed is null or s.d = '' then false
              when position(p_typed in s.d) > 0 then true
              when length(s.d) >= 8 and right(p_typed, length(s.d)) = s.d then true
              else length(p_typed) >= 10 and right(s.d, 10) = right(p_typed, 10) end
    from (select ltrim(regexp_replace(coalesce(p_stored, ''), '[^0-9]', '', 'g'), '0') as d) s;
$function$;
revoke all on function public._r486_phone_like(text, text) from public, anon, authenticated;
grant execute on function public._r486_phone_like(text, text) to service_role;
CREATE OR REPLACE FUNCTION public.studio_search(p_q text, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r59-0300: 0061 body + the Team branch skips deactivated members (0283)
-- r307-0486: leads also by phone (digits, however typed) and e-mail. The number itself is never in the answer
declare
  v_me uuid := auth.uid(); v_org uuid := public.current_org_id();
  v_role text; v_q text; v_like text; v_pre text; v_lim int; v_out jsonb := '{}'::jsonb; v_rows jsonb; v_tel text;
begin
  if v_me is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select p.role into v_role from public.profiles p where p.id = v_me and p.org_id = v_org;
  if not found or v_role is null or v_role = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;

  v_q := left(btrim(regexp_replace(coalesce(p_q, ''), '\s+', ' ', 'g')), 80);
  if char_length(v_q) < 2 then return v_out; end if;
  v_lim := greatest(1, least(10, coalesce(p_limit, 5)));
  if v_q ~ '^[-+()./ 0-9]+$' then v_tel := ltrim(regexp_replace(v_q, '[^0-9]', '', 'g'), '0'); end if;
  if length(v_tel) < 5 then v_tel := null; end if;
  -- literal match: escape the escape char first, then the two wildcards
  v_pre := replace(replace(replace(lower(v_q), '\', '\\'), '%', '\%'), '_', '\_');
  v_like := '%' || v_pre || '%';
  v_pre := v_pre || '%';

  if public.has_area('leads', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', l.id, 'title', l.name,
               'subtitle', concat_ws(' / ', nullif(l.status, ''), nullif(l.event_type, ''), to_char(l.event_date, 'YYYY-MM-DD')),
               'link', 'leads.html?hs=') as j,
             case when lower(l.name) like v_pre escape '\' then 0
                  when lower(l.name) like v_like escape '\' or lower(coalesce(l.event_type, '')) like v_like escape '\' then 1 else 2 end as rk, lower(l.name) as t
        from public.leads l
       where l.org_id = v_org
         and (lower(l.name) like v_like escape '\' or lower(coalesce(l.event_type, '')) like v_like escape '\'
              or (v_tel is not null and public._r486_phone_like(l.phone, v_tel))
              or lower(case when v_q ~ '[@.]' then coalesce(l.email, '') else split_part(coalesce(l.email, ''), '@', 1) end) like v_like escape '\')
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('leads', v_rows);
  end if;

  if public.has_area('quotes', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', q.id, 'title', q.title,
               'subtitle', concat_ws(' / ', q.code, nullif(q.client ->> 'name', ''), nullif(coalesce(q.lifecycle_stage, q.status), ''), to_char(q.event_date, 'YYYY-MM-DD')),
               'link', 'event.html?id=' || q.id::text) as j,
             case when lower(q.code) like v_pre escape '\' or lower(q.title) like v_pre escape '\' then 0 else 1 end as rk,
             lower(q.title) as t
        from public.quotes q
       where q.org_id = v_org
         and (lower(q.title) like v_like escape '\' or lower(q.code) like v_like escape '\'
              or lower(coalesce(q.client ->> 'name', '')) like v_like escape '\')
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('events', v_rows);
  end if;

  if public.has_area('staff', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', c.id, 'title', c.name,
               'subtitle', concat_ws(' / ', nullif(c.role, ''), nullif(c.department, '')),
               'link', 'staff.html?hs=') as j,
             case when lower(c.name) like v_pre escape '\' then 0 else 1 end as rk, lower(c.name) as t
        from public.crew_members c
       where c.org_id = v_org and c.active
         and (lower(c.name) like v_like escape '\' or lower(coalesce(c.role, '')) like v_like escape '\'
              or lower(coalesce(c.department, '')) like v_like escape '\')
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('staff', v_rows);
  end if;

  if public.has_area('users', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', p.id, 'title', p.full_name, 'subtitle', p.role, 'link', 'control.html#users') as j,
             case when lower(p.full_name) like v_pre escape '\' then 0 else 1 end as rk, lower(p.full_name) as t
        from public.profiles p
       where p.org_id = v_org and p.role is distinct from 'client'
         and not public._r283_is_off(p.id, v_org)
         and nullif(btrim(coalesce(p.full_name, '')), '') is not null
         and lower(p.full_name) like v_like escape '\'
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('team', v_rows);
  end if;

  if public.has_area('vendors', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', v.id, 'title', v.name,
               'subtitle', concat_ws(' / ', nullif(v.category, ''), nullif(v.kind, '')),
               'link', 'vendors.html?hs=') as j,
             case when lower(v.name) like v_pre escape '\' then 0 else 1 end as rk, lower(v.name) as t
        from public.vendors v
       where v.org_id = v_org and v.active
         and (lower(v.name) like v_like escape '\' or lower(coalesce(v.category, '')) like v_like escape '\')
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('vendors', v_rows);
  end if;

  if public.has_area('inventory', 'view') then
    select coalesce(jsonb_agg(x.j order by x.rk, x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', i.id, 'title', i.name,
               'subtitle', concat_ws(' / ', nullif(i.category, ''), trim(to_char(i.total_qty, 'FM999999990.##') || ' ' || coalesce(i.unit, ''))),
               'link', 'inventory.html?hs=') as j,
             case when lower(i.name) like v_pre escape '\' then 0 else 1 end as rk, lower(i.name) as t
        from public.inventory_items i
       where i.org_id = v_org and i.active
         and (lower(i.name) like v_like escape '\' or lower(coalesce(i.category, '')) like v_like escape '\')
       order by 2, 3 limit v_lim) x;
    v_out := v_out || jsonb_build_object('inventory', v_rows);
  end if;

  if public.has_area('finance', 'view') then
    select coalesce(jsonb_agg(x.j order by x.t), '[]'::jsonb) into v_rows from (
      select jsonb_build_object('id', pm.id, 'title', pm.receipt_no,
               'subtitle', concat_ws(' / ', q.code, pm.currency || ' ' || to_char(pm.amount, 'FM999999999990.00'), pm.status),
               'link', 'settlement.html?quote=' || pm.quote_id::text) as j,
             lower(pm.receipt_no) as t
        from public.quote_payments pm
        join public.quotes q on q.id = pm.quote_id and q.org_id = v_org
       where pm.org_id = v_org and pm.receipt_no is not null
         and lower(pm.receipt_no) like v_like escape '\'
       order by 2 limit v_lim) x;
    v_out := v_out || jsonb_build_object('payments', v_rows);
  end if;

  return v_out;
end $function$;
revoke all on function public.studio_search(text,integer) from public, anon, authenticated;
grant execute on function public.studio_search(text,integer) to authenticated, service_role;
create or replace function public._r486_web_address(p_text text)
returns boolean language sql immutable set search_path = '' as $function$
  -- r307-0486: only clear web or mail addresses. A name with dots is a name: Sri.Sai.Events, SS.Events, Event.Pro, Star.Co.
  -- The e-mail filters (_r305_link_like, 0484) stay stricter on purpose
  select x.t ~* 'https?:|://|(^|[^a-z0-9])www\.[a-z0-9]'
      or x.t ~* '[^\s@]@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}'
      or x.t ~* '[a-z0-9-]{2,}\.[a-z]{2,}/'
      or x.t ~* '[a-z0-9-]{2,}\.(com|net|org|co\.in|io|app|link|xyz|online|site|shop|info|biz)($|[^a-z0-9])'
      or x.t ~* '[a-z0-9-]{2,}\.(in|me)($|[^a-z0-9.]|\.($|[^a-z0-9]))'
    from (select regexp_replace(regexp_replace(normalize(coalesce(p_text, ''), NFKC), '[\u00AD\u200B-\u200F\u2060\uFEFF]', '', 'g'),
                                '(^|[^a-z0-9])(dr|mr|mrs|ms|smt|sri|shri|st|md|mohd|prof|adv|capt|col)\.', '\1 ', 'gi') as t) x;
$function$;
revoke all on function public._r486_web_address(text) from public, anon, authenticated;
grant execute on function public._r486_web_address(text) to service_role;
create or replace function public._r486_tg_studio_name()
returns trigger language plpgsql security definer set search_path = '' as $function$
-- r307-0486: only a NEW or changed name is checked, a name saved before stays and other columns still save
begin
  if tg_op = 'UPDATE' then if new.name is not distinct from old.name then return new; end if; end if;
  if public._r486_web_address(new.name) then
    raise exception 'Please use the name of your studio, not a web address (Dream Events, not dreamevents.com).' using errcode = '22023', hint = 'name_is_web_address';
  end if;
  return new;
end $function$;
revoke all on function public._r486_tg_studio_name() from public, anon, authenticated;
create or replace function public._r486_tg_person_name()
returns trigger language plpgsql security definer set search_path = '' as $function$
-- r307-0486
begin
  if tg_op = 'UPDATE' then if new.full_name is not distinct from old.full_name then return new; end if; end if;
  if public._r486_web_address(new.full_name) then
    raise exception 'Please enter the name of a person, not a web address.' using errcode = '22023', hint = 'name_is_web_address';
  end if;
  return new;
end $function$;
revoke all on function public._r486_tg_person_name() from public, anon, authenticated;
drop trigger if exists ac_r486_studio_name on public.organizations;
create trigger ac_r486_studio_name before insert or update of name on public.organizations for each row execute function public._r486_tg_studio_name();
drop trigger if exists ac_r486_person_name on public.profiles;
create trigger ac_r486_person_name before insert or update of full_name on public.profiles for each row execute function public._r486_tg_person_name();
create or replace function public._r486_export_sections()
returns table(ord integer, grp text, area text, tbl text, pk text) language sql immutable set search_path = '' as $function$
  -- r307-0486: what the download holds. Left out on purpose: link tokens, codes, sign-in records, outboxes, chat,
  -- the activity log, floor-plan versions, pictures and the billing account of the studio (tax numbers)
  select x.o::integer, x.g, x.a, x.t, x.k from (values
    (1, 'studio', 'users', 'organizations', 'id'), (2, 'studio', 'users', 'profiles', 'id'), (3, 'studio', 'users', 'invitations', 'id'),
    (10, 'events', 'quotes', 'quotes', 'id'), (11, 'events', 'quotes', 'event_attendees', 'id'), (12, 'events', 'quotes', 'quotation_versions', 'id'),
    (13, 'events', 'quotes', 'quote_consents', 'id'), (14, 'events', 'quotes', 'change_requests', 'id'), (15, 'events', 'quotes', 'event_extras', 'id'),
    (16, 'events', 'quotes', 'event_discovery', 'quote_id'), (17, 'events', 'quotes', 'event_plan', 'quote_id'),
    (18, 'events', 'quotes', 'event_menu_items', 'id'), (19, 'events', 'quotes', 'event_checklist', 'id'), (20, 'events', 'quotes', 'run_sheet_items', 'id'),
    (21, 'events', 'quotes', 'event_day', 'id'), (22, 'events', 'quotes', 'event_guests', 'id'), (23, 'events', 'quotes', 'event_issues', 'id'),
    (24, 'events', 'quotes', 'event_files', 'id'), (25, 'events', 'quotes', 'event_closure', 'quote_id'), (26, 'events', 'quotes', 'event_ratings', 'id'),
    (27, 'events', 'quotes', 'event_cancellations', 'id'), (28, 'events', 'quotes', 'event_restorations', 'id'),
    (40, 'tasks', 'staff', 'event_tasks', 'id'), (41, 'tasks', 'staff', 'delivery_commitments', 'id'),
    (50, 'payments', 'finance', 'quote_payments', 'id'), (51, 'payments', 'finance', 'payment_milestones', 'id'), (52, 'payments', 'finance', 'payment_claims', 'id'),
    (53, 'payments', 'finance', 'event_refunds', 'id'), (54, 'payments', 'finance', 'money_credits', 'id'), (55, 'payments', 'finance', 'client_tds', 'id'),
    (56, 'payments', 'finance', 'client_tds_certificates', 'id'), (57, 'payments', 'finance', 'payment_schedule_templates', 'id'),
    (60, 'costs', 'finance', 'event_costs', 'id'), (61, 'costs', 'finance', 'expense_claims', 'id'), (62, 'costs', 'finance', 'money_corrections', 'id'),
    (63, 'costs', 'admin', 'event_pnl_snapshots', 'id'),
    (70, 'leads', 'leads', 'leads', 'id'), (71, 'leads', 'leads', 'lead_archive', 'id'), (72, 'leads', 'leads', 'nurture', 'id'),
    (80, 'staff', 'admin', 'crew_members', 'id'), (81, 'staff', 'admin', 'crew_availability', 'id'), (82, 'staff', 'admin', 'crew_checkins', 'id'),
    (83, 'staff', 'admin', 'crew_wage_confirmations', 'id'), (84, 'staff', 'admin', 'open_shifts', 'id'), (85, 'staff', 'admin', 'open_shift_claims', 'id'),
    (90, 'vendors', 'vendors', 'vendors', 'id'), (91, 'vendors', 'vendors', 'event_resources', 'id'), (92, 'vendors', 'vendors', 'vendor_requests', 'id'),
    (93, 'vendors', 'vendors', 'vendor_offers', 'id'), (94, 'vendors', 'vendors', 'vendor_invoices', 'id'), (95, 'vendors', 'vendors', 'vendor_bills', 'id'),
    (96, 'vendors', 'vendors', 'vendor_payouts', 'id'), (97, 'vendors', 'vendors', 'event_vendor_charges', 'id'),
    (100, 'stock', 'inventory', 'inventory_items', 'id'), (101, 'stock', 'inventory', 'inventory_reservations', 'id'),
    (102, 'stock', 'inventory', 'inventory_checkouts', 'id'), (103, 'stock', 'inventory', 'inventory_stock_events', 'id'),
    (104, 'stock', 'inventory', 'event_stock_requests', 'id'),
    (110, 'lists', 'quotes', 'menu_templates', 'id'), (111, 'lists', 'quotes', 'dish_catalog', 'id'), (112, 'lists', 'quotes', 'item_rate_cards', 'item_type'),
    (113, 'lists', 'quotes', 'coupons', 'id'), (114, 'lists', 'quotes', 'venues', 'id')) x(o, g, a, t, k)
   where to_regclass('public.' || x.t) is not null;
$function$;
revoke all on function public._r486_export_sections() from public, anon, authenticated;
grant execute on function public._r486_export_sections() to service_role;
create or replace function public._r486_private_field(p_name text)
returns boolean language sql immutable set search_path = '' as $function$
  -- r307-0486: is this the name of an ID-number or bank-account field (aadhaarNo, UID, pan_card, Bank A/C No, account_number, IBAN)
  select coalesce(x.n ~ 'aad+h?a+r|adhaa?r|uidai|iban|(^|[^a-z])(pan|uid)(no|num|number|card)?([^a-z]|$)|(^|[^a-z])id[^a-z]*(number|no|num|card)([^a-z]|$)'
      or (x.n ~ 'acc(oun)?t?s?[^a-z]*(no|num|number)([^a-z]|$)|(^|[^a-z])a[^a-z]?c[^a-z]*(no|num|number)([^a-z]|$)|(^|[^a-z])bank[^a-z]*(account|acct?|a[^a-z]?c)([^a-z]|$)|(^|[^a-z])(account|acct|a/c|bank[^a-z]*(no|number))([^a-z]|$)'
          and x.n !~ '(^|[^a-z])(name|holder|type|manager)([^a-z]|$)'), false)
    from (select lower(regexp_replace(coalesce(p_name, ''), '([a-z])([A-Z])', '\1 \2', 'g')) as n) x;
$function$;
revoke all on function public._r486_private_field(text) from public, anon, authenticated;
grant execute on function public._r486_private_field(text) to service_role;
create or replace function public._r486_export_row(p jsonb, p_labels jsonb default null)
returns jsonb language plpgsql immutable set search_path = '' as $function$
-- r307-0486: the 0295 rule (every token, password, code and hash key goes, at any depth) + no payment links or request
-- keys. Staff and vendors (p_labels given = the studio own names of the extra fields): PAN, Aadhaar, UID and other ID numbers
-- and bank account numbers are masked as on screen (first 2, last 2), found by the key or the name of the field. GSTIN stays
declare v jsonb := public._r295_scrub(p) - array['link_url', 'client_key', 'request_key', 'idempotency_key', 'data']; a jsonb;
begin
  if p_labels is not null and jsonb_typeof(v -> 'attributes') = 'object' then
    select coalesce(jsonb_object_agg(t.key, case when jsonb_typeof(t.value) in ('string', 'number')
             and (public._r486_private_field(t.key) or public._r486_private_field(p_labels ->> t.key)
                  or (t.value #>> '{}') ~* '^\s*[a-z]{5}[0-9]{4}[a-z]\s*$' or (t.value #>> '{}') ~ '^\s*[0-9]{4}[ -][0-9]{4}[ -][0-9]{4}\s*$')
             then to_jsonb(public._r57_mask_id(t.value #>> '{}')) else t.value end), '{}'::jsonb)
      into a from jsonb_each(v -> 'attributes') t;
    v := jsonb_set(v, '{attributes}', a);
  end if;
  return v;
end $function$;
revoke all on function public._r486_export_row(jsonb, jsonb) from public, anon, authenticated;
grant execute on function public._r486_export_row(jsonb, jsonb) to service_role;
create or replace function public._r486_export_gate()
returns uuid language plpgsql stable security definer set search_path = '' as $function$
-- r307-0486: who may download = export_tenant_organization_package (0295), word for word
declare v_uid uuid := auth.uid(); v_org uuid := public.current_org_id();
begin
  if v_uid is null or v_org is null then raise exception 'no organization context' using errcode = '42501'; end if;
  if not (coalesce(public.is_admin(), false) or public._r283_owner(v_org) is not distinct from v_uid) then
    raise exception 'Only the studio owner or an admin can download studio data.' using errcode = '42501', hint = 'owner_or_admin_only';
  end if;
  perform public._tl173_guard();
  if not public.has_area('users', 'view') then raise exception 'not authorized to export organization data' using errcode = '42501'; end if;
  return v_org;
end $function$;
revoke all on function public._r486_export_gate() from public, anon, authenticated;
grant execute on function public._r486_export_gate() to service_role;
create or replace function public._r486_export_area(p_area text)
returns boolean language sql stable security definer set search_path = '' as $function$
  -- r307-0486: an admin gets every section. An owner without the admin role only gets what the role may see
  select coalesce(public.is_admin(), false)
      or (p_area <> 'admin' and public.has_area(p_area, 'view')
          and (p_area in ('users', 'quotes', 'leads', 'staff') or public.has_area('finance', 'view')));
$function$;
revoke all on function public._r486_export_area(text) from public, anon, authenticated;
grant execute on function public._r486_export_area(text) to service_role;
create or replace function public.export_studio_start()
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r307-0486: starts one download. Answers the sections with their row counts and writes the same activity-log row as
-- before (studio.data_export). export_studio_section then needs the number of this download
declare v_org uuid := public._r486_export_gate(); v_uid uuid := auth.uid(); s record; n bigint; v_list jsonb := '[]'::jsonb; v_counts jsonb := '{}'::jsonb; v_id uuid;
begin
  for s in select * from public._r486_export_sections() x order by x.ord loop
    continue when not public._r486_export_area(s.area);
    execute format('select count(*) from public.%I t where t.%I = $1', s.tbl, case when s.tbl = 'organizations' then 'id' else 'org_id' end) into n using v_org;
    v_list := v_list || jsonb_build_array(jsonb_build_object('key', s.tbl, 'group', s.grp, 'rows', n));
    v_counts := v_counts || jsonb_build_object(s.tbl, n);
  end loop;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (v_uid, (select u.email from auth.users u where u.id = v_uid), 'studio.data_export', 'organizations', v_org::text,
            jsonb_build_object('rows', v_counts, 'format', 'json', 'from', 'settings', 'full', true), v_org, now())
    returning id into v_id;
  return jsonb_build_object('export', v_id, 'org_id', v_org, 'exported_at', now(), 'sections', v_list);
end $function$;
revoke all on function public.export_studio_start() from public, anon;
grant execute on function public.export_studio_start() to authenticated, service_role;
create or replace function public.export_studio_section(p_export uuid, p_section text, p_after text default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r307-0486: the next part of one section of the own studio: at most 1000 rows or about 2 MB, then next = where to go on
declare v_org uuid := public._r486_export_gate(); s record; r record; v_rows jsonb[] := '{}'; v_size bigint := 0; v_n integer := 0; v_last text; v_more boolean := false; v_labels jsonb;
begin
  if p_export is null or not exists (select 1 from public.audit_log a where a.id = p_export and a.actor = auth.uid() and a.org_id = v_org
                                       and a.action = 'studio.data_export' and a.at > now() - interval '3 hours') then
    raise exception 'Start the download again.' using errcode = '22023', hint = 'export_expired';
  end if;
  select * into s from public._r486_export_sections() x where x.tbl = p_section;
  if not found then raise exception 'unknown section' using errcode = '22023'; end if;
  if not public._r486_export_area(s.area) then raise exception 'not authorized' using errcode = '42501'; end if;
  if s.tbl in ('crew_members', 'vendors') then
    select coalesce(jsonb_object_agg(d.key, d.label), '{}'::jsonb) into v_labels from public.custom_field_defs d
     where d.org_id = v_org and d.entity = case s.tbl when 'vendors' then 'vendors' else 'staff' end;
  end if;
  for r in execute format('select t.%1$I::text as k, to_jsonb(t) %4$s as j from public.%2$I t where t.%3$I = $1 and ($2 is null or t.%1$I > $2::%5$s) order by t.%1$I limit 1001',
                          s.pk, s.tbl, case when s.tbl = 'organizations' then 'id' else 'org_id' end,
                          case when s.tbl = 'profiles' then '- ''id''' else '' end,
                          case when s.pk = 'item_type' then 'text' else 'uuid' end) using v_org, p_after loop
    if v_n >= 1000 or (v_n > 0 and v_size > 2000000) then v_more := true; exit; end if;
    r.j := public._r486_export_row(r.j, v_labels);
    v_rows := v_rows || r.j; v_size := v_size + length(r.j::text); v_n := v_n + 1; v_last := r.k;
  end loop;
  return jsonb_build_object('section', s.tbl, 'rows', to_jsonb(v_rows), 'next', case when v_more then v_last end);
end $function$;
revoke all on function public.export_studio_section(uuid, text, text) from public, anon;
grant execute on function public.export_studio_section(uuid, text, text) to authenticated, service_role;
create or replace function public.rating_averages(p_kind text)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
-- r307-0486: read-only, own studio, only for people who can see that list. A rating holds a name, so it is matched by name
-- (capitals and spaces do not matter). Two active people or vendors with one name: no figure, it could be the other one
declare v_org uuid := public.current_org_id(); v jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), 'client') = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;
  if p_kind is null or p_kind not in ('vendor', 'staff') then raise exception 'unknown kind' using errcode = '22023'; end if;
  if not public.has_area(case p_kind when 'vendor' then 'vendors' else 'staff' end, 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  with who as (
    select v.id, lower(btrim(regexp_replace(v.name, '\s+', ' ', 'g'))) as k from public.vendors v where p_kind = 'vendor' and v.org_id = v_org and v.active
    union all
    select c.id, lower(btrim(regexp_replace(c.name, '\s+', ' ', 'g'))) from public.crew_members c where p_kind = 'staff' and c.org_id = v_org and c.active),
  one as (select min(w.id::text) as id, w.k from who w where w.k <> '' group by w.k having count(*) = 1),
  rt as (select lower(btrim(regexp_replace(r.name, '\s+', ' ', 'g'))) as k, round(avg(r.stars), 1) as a, count(*) as n
           from public.event_ratings r join public.quotes q on q.id = r.quote_id and q.org_id = v_org and q.deleted_at is null
          where r.org_id = v_org and r.kind = p_kind group by 1)
  select coalesce(jsonb_object_agg(one.id, jsonb_build_object('avg', rt.a, 'count', rt.n)), '{}'::jsonb) into v from one join rt on rt.k = one.k;
  return v;
end $function$;
revoke all on function public.rating_averages(text) from public, anon;
grant execute on function public.rating_averages(text) to authenticated, service_role;
create or replace function public._r486_recovered(p_quote uuid, p_org uuid)
returns numeric language plpgsql stable security definer set search_path = '' as $function$
-- r307-0486: recoveries the client has paid (processed, not voided), the full amount: Helm bills a recovery without GST.
-- null = this event keeps the figures it had: closed before the cost ledger, or frozen at closing before 0486
declare v numeric; v_closed timestamptz; s public.event_pnl_snapshots;
begin
  select coalesce(sum(r.amount), 0) into v from public.event_refunds r
   where r.quote_id = p_quote and r.org_id = p_org and r.kind = 'recovery' and r.status = 'processed' and r.voided_at is null and r.amount > 0
     -- charged from a stock line (0374): the cost ledger already takes it off the cost (line Charged to client), so not a second time.
     -- A cancelled event has no cost lines, there it counts here
     and not (exists (select 1 from public.inventory_stock_events e
                        join public.inventory_checkouts ch on ch.id = e.checkout_id and ch.quote_id = p_quote and ch.org_id = p_org and ch.written_off > 0 and ch.status <> 'cancelled'
                        join public.inventory_items i on i.id = ch.item_id and i.org_id = p_org
                       where e.refund_id = r.id and e.kind = 'charge_client')
              and not exists (select 1 from public.quotes q where q.id = p_quote and q.status = 'cancelled'));
  if v <= 0 then return 0; end if;
  select c.closed_at into v_closed from public.event_closure c where c.quote_id = p_quote and c.org_id = p_org;
  if v_closed is not null then
    if v_closed < (select r.effective_at from public.helm_money_rules r where r.rule = 'r21-ledger') then return null; end if;
    s := public._r372_current_snapshot(p_quote);
    if s.id is not null and s.money <> '{}'::jsonb and not (s.money ? 'recovered_client') then return null; end if;
  end if;
  return v;
end $function$;
revoke all on function public._r486_recovered(uuid, uuid) from public, anon, authenticated;
grant execute on function public._r486_recovered(uuid, uuid) to service_role;
CREATE OR REPLACE FUNCTION public._r21_event_money(p_quote uuid, p_org uuid, p_lines boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: wraps _r21_event_money__pre0372 (r21-money-0246 / 0287 body) + corrections in cost_other, big-gap flags,
-- Unplanned totals, attendance confirmed counts, client TDS (not profit)
declare m jsonb; v_lines jsonb; v_cfg jsonb; v_cats jsonb; v_corr numeric; v_unp numeric; n_unp int; n_crew int; n_conf int; n_over int;
  v_tds numeric; v_cert numeric; v_warn jsonb; v_ev date; v_rec numeric; v_nr numeric;
begin
  m := public._r21_event_money__pre0372(p_quote, p_org, true);
  if m is null then return null; end if;
  v_cfg := public._r372_cfg(p_org);
  v_lines := coalesce(m -> 'lines', '[]'::jsonb);
  select coalesce(sum((l ->> 'c_fc')::numeric) filter (where l ->> 'source' = 'correction'), 0),
         coalesce(sum((l ->> 'c_fc')::numeric) filter (where coalesce((l ->> 'unplanned')::boolean, false)), 0),
         count(*) filter (where coalesce((l ->> 'unplanned')::boolean, false)),
         count(*) filter (where l ->> 'source' = 'crew'),
         count(*) filter (where l ->> 'source' = 'crew' and coalesce((l ->> 'confirmed')::boolean, false))
    into v_corr, v_unp, n_unp, n_crew, n_conf
    from jsonb_array_elements(v_lines) l;
  select coalesce(jsonb_agg(c || jsonb_build_object('flag', case when c ->> 'key' = 'contingency' then ''
            else public._r372_flag((c ->> 'estimated')::numeric, (c ->> 'variance')::numeric, v_cfg) end,
            'unplanned', coalesce((select sum((l ->> 'c_fc')::numeric) from jsonb_array_elements(v_lines) l
                                    where l ->> 'category' = c ->> 'key' and coalesce((l ->> 'unplanned')::boolean, false)), 0))), '[]'::jsonb)
    into v_cats from jsonb_array_elements(coalesce(m -> 'by_category', '[]'::jsonb)) c;
  n_over := (select count(*) from jsonb_array_elements(v_cats) c where c ->> 'flag' = 'over');
  select coalesce(sum(t.amount), 0) into v_tds from public.client_tds t where t.quote_id = p_quote and t.org_id = p_org;
  select coalesce(sum(t.amount), 0) into v_cert from public.client_tds t
   where t.quote_id = p_quote and t.org_id = p_org and t.amount > 0
     and exists (select 1 from public.client_tds_certificates x where x.tds_id = t.id)
     and not exists (select 1 from public.client_tds r where r.corrects_id = t.id);
  v_warn := coalesce(m -> 'warnings', '[]'::jsonb);
  if n_over > 0 then v_warn := v_warn || jsonb_build_array(jsonb_build_object('code', 'big_gap', 'count', n_over,
    'text', n_over || ' cost categor' || case when n_over = 1 then 'y is' else 'ies are' end || ' well over the plan (more than '
            || trim(to_char((v_cfg ->> 'gap_pct')::numeric, 'FM9990.#')) || '% or more than ' || trim(to_char((v_cfg ->> 'gap_abs')::numeric, 'FM999999999990'))
            || '). Add a note on why, or a correction if a number is wrong.')); end if;
  if n_unp > 0 then v_warn := v_warn || jsonb_build_array(jsonb_build_object('code', 'unplanned', 'count', n_unp, 'amount', v_unp,
    'text', n_unp || ' cost line(s) were added on or after the event day with no estimate (Unplanned).')); end if;
  select q.event_date into v_ev from public.quotes q where q.id = p_quote;
  if n_crew > n_conf and v_ev is not null and v_ev < public.studio_today(p_org) then
    v_warn := v_warn || jsonb_build_array(jsonb_build_object('code', 'attendance_unconfirmed', 'count', n_crew - n_conf,
      'text', (n_crew - n_conf) || ' crew member(s) have no confirmed attendance yet. Tap "Confirm attendance" so wages are final.')); end if;
  m := m || jsonb_build_object(
    'cost_other', coalesce((m ->> 'cost_other')::numeric, 0) + v_corr,
    'cost_corrections', v_corr, 'by_category', v_cats, 'warnings', v_warn,
    'unplanned_amount', v_unp, 'unplanned_lines', n_unp, 'gap_flags', n_over,
    'crew_people', n_crew, 'crew_confirmed', n_conf,
    'client_tds', v_tds, 'client_tds_certified', v_cert, 'client_tds_pending', greatest(v_tds - v_cert, 0),
    'money_rules', jsonb_build_object('gap_pct', v_cfg -> 'gap_pct', 'gap_abs', v_cfg -> 'gap_abs', 'ot_enabled', v_cfg -> 'ot_enabled',
      'half_day', v_cfg -> 'half_day', 'allowance_enabled', v_cfg -> 'allowance_enabled', 'unplanned_tag', v_cfg -> 'unplanned_tag'));
  if coalesce(m ->> 'rules', '') <> 'legacy' and exists (select 1 from public.quotes q where q.id = p_quote and q.status = 'cancelled') then
    m := public._r480_cancelled_money(m, p_quote, p_org);   -- r305-0480
  end if;
  -- r307-0486: damage money the client paid is income of its own (no GST on it), the costs and the revenue stay as they are
  v_rec := public._r486_recovered(p_quote, p_org);
  if v_rec is not null and coalesce(m ->> 'rules', '') <> 'legacy' then
    m := m || jsonb_build_object('recovered_client', v_rec);
    if v_rec > 0 then
      v_nr := coalesce((m ->> 'net_revenue')::numeric, 0);
      m := m || jsonb_build_object(
        'margin_expected', (m ->> 'margin_expected')::numeric + v_rec, 'margin_actual', (m ->> 'margin_actual')::numeric + v_rec,
        'gross_margin', (m ->> 'gross_margin')::numeric + v_rec, 'net_margin', (m ->> 'net_margin')::numeric + v_rec);
      if v_nr <> 0 then
        m := m || jsonb_build_object('margin_expected_pct', round((m ->> 'margin_expected')::numeric / v_nr * 100),
          'margin_actual_pct', round((m ->> 'margin_actual')::numeric / v_nr * 100), 'net_margin_pct', round((m ->> 'net_margin')::numeric / v_nr * 100));
      end if;
    end if;
  end if;
  if not p_lines then m := m - 'lines'; end if;
  return m;
end $function$;
revoke all on function public._r21_event_money(uuid,uuid,boolean) from public, anon, authenticated;
grant execute on function public._r21_event_money(uuid,uuid,boolean) to service_role;
CREATE OR REPLACE FUNCTION public._r387_event_pnl(p_quote uuid, p_org uuid, p_money jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r212-0387: _vb_event_pnl (r189-money-0372 over r21-money-0246) composed from the callers ledger, not worked out again
declare v_old jsonb; m jsonb; v_cats jsonb; v jsonb; s public.event_pnl_snapshots;
begin
  -- the r21-money-0246 step (_vb_event_pnl__pre0372), legacy events keep the 0146 numbers
  v_old := public._vb_event_pnl__pre0246(p_quote, p_org);
  if v_old is null then return null; end if;
  m := p_money - 'lines';
  if m is null then
    v := v_old;
  else
    select coalesce(jsonb_object_agg(c ->> 'key', (c ->> 'expected')::numeric), '{}'::jsonb) into v_cats
      from jsonb_array_elements(m -> 'by_category') c;
    if m ->> 'rules' = 'legacy' then
      v := v_old || jsonb_build_object('rules', 'legacy', 'closed_at', m -> 'closed_at',
        'r21', jsonb_build_object('net_profit', m -> 'margin_expected', 'margin_pct', m -> 'margin_expected_pct',
          'cost_estimated', m -> 'cost_estimated', 'cost_actual', m -> 'cost_actual', 'cost_expected', m -> 'cost_expected',
          'accuracy_pct', m -> 'accuracy_pct', 'wages', m -> 'cost_wages'));
    else
      v := v_old || jsonb_build_object(
        'rules', 'r21',
        'vendors', m -> 'cost_vendors', 'other', m -> 'cost_other',
        'staff', ((m ->> 'cost_wages')::numeric + (m ->> 'cost_claims')::numeric),
        'wages', m -> 'cost_wages', 'expenses', m -> 'cost_claims',
        'refunds', m -> 'refunds_ex_tax', 'refunds_tax', m -> 'refunds_tax',
        'net_profit', m -> 'margin_expected',
        'margin_pct', case when (m ->> 'revenue')::numeric <> 0 then round((m ->> 'margin_expected')::numeric / (m ->> 'revenue')::numeric * 100) end,
        'net_revenue', m -> 'net_revenue',
        'cost_estimated', m -> 'cost_estimated', 'cost_committed', m -> 'cost_committed',
        'cost_expected', m -> 'cost_expected', 'cost_actual', m -> 'cost_actual',
        'margin_estimated', m -> 'margin_estimated', 'margin_expected', m -> 'margin_expected', 'margin_actual', m -> 'margin_actual',
        'gross_margin', m -> 'gross_margin', 'net_margin', m -> 'net_margin', 'net_margin_pct', m -> 'net_margin_pct',
        'accuracy_pct', m -> 'accuracy_pct', 'input_tax', m -> 'input_tax', 'blocked_gst', m -> 'blocked_gst',
        'by_category', v_cats,
        'legacy_net_profit', v_old -> 'net_profit')
      || case when coalesce((m ->> 'cancelled')::boolean, false)   /* r305-0480 */
              then jsonb_build_object('cancelled', true, 'kept', m -> 'kept', 'revenue', m -> 'revenue', 'tax', m -> 'tax') else '{}'::jsonb end
      || case when m ? 'recovered_client' then jsonb_build_object('recovered_client', m -> 'recovered_client') else '{}'::jsonb end;   /* r307-0486 */
    end if;
  end if;
  -- the r189-money-0372 step (_vb_event_pnl): a closed + frozen event answers its frozen figure
  if not coalesce((public._r372_cfg(p_org) ->> 'freeze_closed')::boolean, true) then return v; end if;
  s := public._r372_current_snapshot(p_quote);
  if s.id is null or s.org_id <> p_org then return v; end if;
  return s.pnl || jsonb_build_object('bills_paid', v -> 'bills_paid', 'bills_due', v -> 'bills_due',
    'frozen', jsonb_build_object('version', s.version, 'at', s.created_at, 'reason', s.reason, 'by', s.signed_email),
    'live_net_profit', v -> 'net_profit');
end $function$;
revoke all on function public._r387_event_pnl(uuid,uuid,jsonb) from public, anon, authenticated;
grant execute on function public._r387_event_pnl(uuid,uuid,jsonb) to service_role;
CREATE OR REPLACE FUNCTION public._vb_event_pnl__pre0372(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r21-money-0246: wraps the 0146 body (_vb_event_pnl__pre0246), legacy events keep its numbers
declare v_old jsonb; m jsonb; v_cats jsonb;
begin
  v_old := public._vb_event_pnl__pre0246(p_quote, p_org);
  if v_old is null then return null; end if;
  m := public._r21_event_money(p_quote, p_org, false);
  if m is null then return v_old; end if;
  select coalesce(jsonb_object_agg(c ->> 'key', (c ->> 'expected')::numeric), '{}'::jsonb) into v_cats
    from jsonb_array_elements(m -> 'by_category') c;
  if m ->> 'rules' = 'legacy' then
    return v_old || jsonb_build_object('rules', 'legacy', 'closed_at', m -> 'closed_at',
      'r21', jsonb_build_object('net_profit', m -> 'margin_expected', 'margin_pct', m -> 'margin_expected_pct',
        'cost_estimated', m -> 'cost_estimated', 'cost_actual', m -> 'cost_actual', 'cost_expected', m -> 'cost_expected',
        'accuracy_pct', m -> 'accuracy_pct', 'wages', m -> 'cost_wages'));
  end if;
  return v_old || jsonb_build_object(
    'rules', 'r21',
    'vendors', m -> 'cost_vendors', 'other', m -> 'cost_other',
    'staff', ((m ->> 'cost_wages')::numeric + (m ->> 'cost_claims')::numeric),
    'wages', m -> 'cost_wages', 'expenses', m -> 'cost_claims',
    'refunds', m -> 'refunds_ex_tax', 'refunds_tax', m -> 'refunds_tax',
    'net_profit', m -> 'margin_expected',
    'margin_pct', case when (m ->> 'revenue')::numeric <> 0 then round((m ->> 'margin_expected')::numeric / (m ->> 'revenue')::numeric * 100) end,
    'net_revenue', m -> 'net_revenue',
    'cost_estimated', m -> 'cost_estimated', 'cost_committed', m -> 'cost_committed',
    'cost_expected', m -> 'cost_expected', 'cost_actual', m -> 'cost_actual',
    'margin_estimated', m -> 'margin_estimated', 'margin_expected', m -> 'margin_expected', 'margin_actual', m -> 'margin_actual',
    'gross_margin', m -> 'gross_margin', 'net_margin', m -> 'net_margin', 'net_margin_pct', m -> 'net_margin_pct',
    'accuracy_pct', m -> 'accuracy_pct', 'input_tax', m -> 'input_tax', 'blocked_gst', m -> 'blocked_gst',
    'by_category', v_cats,
    'legacy_net_profit', v_old -> 'net_profit')
      || case when coalesce((m ->> 'cancelled')::boolean, false)   /* r305-0480 */
              then jsonb_build_object('cancelled', true, 'kept', m -> 'kept', 'revenue', m -> 'revenue', 'tax', m -> 'tax') else '{}'::jsonb end
      || case when m ? 'recovered_client' then jsonb_build_object('recovered_client', m -> 'recovered_client') else '{}'::jsonb end;   /* r307-0486 */
end $function$;
revoke all on function public._vb_event_pnl__pre0372(uuid,uuid) from public, anon, authenticated;
grant execute on function public._vb_event_pnl__pre0372(uuid,uuid) to service_role;
CREATE OR REPLACE FUNCTION public._r372_cancelled_row(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: money kept (payments - processed refunds) without its GST - money already paid out
declare o jsonb; v_paid numeric; v_ref numeric; v_kept numeric; v_ex numeric; v_rev numeric; v_tax numeric; v_cost numeric;
  v_rec numeric := coalesce(public._r486_recovered(p_quote, p_org), 0);   -- r307-0486
begin
  o := public._vb_event_pnl__pre0246(p_quote, p_org);
  if o is null then return null; end if;
  v_rev := coalesce((o ->> 'revenue')::numeric, 0); v_tax := coalesce((o ->> 'tax')::numeric, 0);
  select coalesce(sum(qp.amount), 0) into v_paid from public.quote_payments qp where qp.quote_id = p_quote and qp.status = 'paid';
  select coalesce(sum(r.amount), 0) into v_ref from public.event_refunds r where r.quote_id = p_quote and r.org_id = p_org and r.kind = 'refund' and r.status = 'processed';
  v_kept := greatest(v_paid - v_ref, 0);
  v_ex := case when v_rev + v_tax > 0 and v_tax > 0 then round(v_kept * v_rev / (v_rev + v_tax), 2) else v_kept end;
  v_cost := coalesce((select sum(p.amount) from public.vendor_payouts p join public.vendor_bills b on b.id = p.bill_id
                       where b.quote_id = p_quote and b.org_id = p_org), 0)
          + coalesce((select sum(r.advance) from public.event_resources r where r.quote_id = p_quote and r.org_id = p_org and coalesce(r.advance, 0) > 0
                         /* r305-0480: an advance already moved onto a bill is in the payouts above */
                         and not exists (select 1 from public.vendor_payouts p join public.vendor_bills b on b.id = p.bill_id where b.booking_id = r.id and p.source = 'advance')), 0)
          + coalesce((select sum(e.amount) from public.expense_claims e where e.quote_id = p_quote and e.org_id = p_org and e.status in ('approved', 'paid')), 0)
          + coalesce((select sum(c.amount) from public.money_corrections c where c.quote_id = p_quote and c.org_id = p_org), 0);
  return jsonb_build_object('quote_id', o -> 'quote_id', 'code', o -> 'code', 'title', o -> 'title', 'date', o -> 'date', 'currency', o -> 'currency',
    'cancelled', true, 'rules', 'cancelled', 'revenue', v_ex, 'tax', v_kept - v_ex, 'kept', v_kept, 'refunds', v_ref,
    'vendors', v_cost, 'other', 0, 'staff', 0, 'recovered_client', v_rec, 'net_profit', v_ex - v_cost + v_rec,
    'margin_pct', case when v_ex <> 0 then round((v_ex - v_cost + v_rec) / v_ex * 100) end);
end $function$;
revoke all on function public._r372_cancelled_row(uuid,uuid) from public, anon, authenticated;
grant execute on function public._r372_cancelled_row(uuid,uuid) to service_role;
CREATE OR REPLACE FUNCTION public.event_money_header(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r212-0387: same answer as the r197-0376 body (kept as event_money_header__pre0387), the ledger is worked out once, not twice.
-- r197-0376: read-only. Finance view, own studio, null for an event that is not in the callers studio (or deleted).
-- Composes _vb_event_pnl (frozen figure when closed + frozen, 0372), the frozen snapshot or the live ledger (_r21_event_money),
-- the vendor bills (0373) and the client payments. Every number is worked out here, the page only shows it.
declare
  v_org uuid := public.current_org_id(); v_admin boolean; q record; v_pnl jsonb; v_money jsonb; s public.event_pnl_snapshots;
  v_cfg jsonb; v_band numeric; v_target numeric; v_target_set boolean; v_today date; v_closed timestamptz; v_frozen jsonb;
  v_rev numeric; v_profit numeric; v_margin numeric; v_plan_profit numeric; v_plan_margin numeric; v_light text; v_rules text;
  v_quoted numeric; v_paid numeric; v_tds numeric; v_bal numeric; v_cats jsonb; v_reasons jsonb; v_cost numeric; v_plan numeric;
  v_items jsonb := '[]'::jsonb; v_attn jsonb; v_live numeric; v_drift boolean := false; rb record; rm record; n_open integer; v_open numeric;
  n_over integer; v_top jsonb; v_unp numeric; v_dmg numeric; v_warn jsonb; v_live_m jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), '') = 'client' or not public.has_area('finance', 'view') then
    raise exception 'not authorized' using errcode = '42501'; end if;
  select x.id, x.code, x.title, x.event_date, x.status, coalesce(nullif(upper(btrim(x.currency)), ''), 'INR') as cur,
         case when (x.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (x.pricing ->> 'total')::numeric else 0 end as base
    into q from public.quotes x where x.id = p_quote and x.org_id = v_org and x.deleted_at is null;
  if not found then return null; end if;
  v_admin := public.is_admin();
  v_cfg := public._r372_cfg(v_org);
  select coalesce(ms.margin_band, 5) into v_band from (select 1) one left join public.money_settings ms on ms.org_id = v_org;
  v_target := public._r376_target(v_org); v_target_set := v_target is not null; v_target := coalesce(v_target, 25);
  v_today := public.studio_today(v_org);
  select c.closed_at into v_closed from public.event_closure c where c.quote_id = p_quote;

  -- profit: the frozen figure for a closed + frozen event, else live (0372 _vb_event_pnl decides)
  -- r212-0387: the live ledger is worked out ONCE (with its lines), the profit is composed from it by _r387_event_pnl, which
  -- answers exactly what _vb_event_pnl answers (0372 frozen figure for a closed + frozen event, else live). Was: twice per call.
  v_live_m := public._r21_event_money(p_quote, v_org, true);
  v_pnl := public._r387_event_pnl(p_quote, v_org, v_live_m);
  if v_pnl is null then return null; end if;
  if jsonb_typeof(v_pnl -> 'frozen') = 'object' then
    v_frozen := v_pnl -> 'frozen';
    s := public._r372_current_snapshot(p_quote);
    if s.id is not null and s.org_id = v_org and s.money <> '{}'::jsonb then v_money := s.money; end if;
    v_live := (v_pnl ->> 'live_net_profit')::numeric;
  end if;
  if v_money is null then v_money := coalesce(v_live_m, '{}'::jsonb); end if;
  v_rules := coalesce(v_pnl ->> 'rules', v_money ->> 'rules', 'r21');
  v_rev := coalesce((v_pnl ->> 'revenue')::numeric, 0);
  v_profit := coalesce((v_pnl ->> 'net_profit')::numeric, 0);
  v_plan := coalesce((v_money ->> 'cost_estimated')::numeric, 0);
  v_cost := case when v_rules = 'legacy' then v_rev - v_profit else coalesce((v_money ->> 'cost_expected')::numeric, 0) end;
  v_drift := v_frozen is not null and v_live is not null and abs(v_live - v_profit) > 0.5;
  v_margin := case when v_rev > 0 then round(v_profit / v_rev * 100, 1) end;
  v_plan_profit := coalesce((v_money ->> 'margin_estimated')::numeric, v_rev - v_plan);
  v_plan_margin := case when v_rev > 0 then round(v_plan_profit / v_rev * 100, 1) end;
  v_light := case when v_rev <= 0 then 'none' when v_profit < 0 then 'bad' when v_margin >= v_target then 'good'
                  when v_margin >= v_target - v_band then 'warn' else 'bad' end;

  -- cash: the client bill (quote + approved changes), what came in, client TDS (counts as settled, 0372)
  v_quoted := case when q.base > 0 then coalesce(public.helm_invoice_total(p_quote), 0) else 0 end;
  v_paid := coalesce(public._r480_paid_net(p_quote), 0);   -- r305-0480
  v_tds := coalesce(public._r372_tds(p_quote), 0);
  v_bal := case when q.status = 'cancelled' then 0 else greatest(v_quoted - v_paid - v_tds, 0) end /* r305-0480 */ + public._r457_recovery_due(p_quote) /* r274-0457: approved recoveries */; if v_bal <= 0.5 then v_bal := 0; end if;

  -- plan vs expected / actual per category (the studios big-gap flag, a frozen snapshot keeps the flag it had)
  select coalesce(jsonb_agg(jsonb_build_object('key', c ->> 'key', 'label', coalesce(c ->> 'label', c ->> 'key'),
           'plan', coalesce((c ->> 'estimated')::numeric, 0), 'expected', coalesce((c ->> 'expected')::numeric, 0),
           'actual', coalesce((c ->> 'actual')::numeric, 0),
           'diff', coalesce((c ->> 'expected')::numeric, 0) - coalesce((c ->> 'estimated')::numeric, 0),
           'diff_pct', case when coalesce((c ->> 'estimated')::numeric, 0) > 0
                            then round((coalesce((c ->> 'expected')::numeric, 0) - (c ->> 'estimated')::numeric) / (c ->> 'estimated')::numeric * 100) end,
           'flag', case when c ->> 'key' = 'contingency' then ''
                        else coalesce(c ->> 'flag', public._r372_flag((c ->> 'estimated')::numeric,
                               coalesce((c ->> 'expected')::numeric, 0) - coalesce((c ->> 'estimated')::numeric, 0), v_cfg)) end,
           'unplanned', coalesce((c ->> 'unplanned')::numeric, 0), 'lines', coalesce((c ->> 'lines')::integer, 0),
           'plan_only', c ->> 'key' = 'contingency')), '[]'::jsonb)
    into v_cats from jsonb_array_elements(coalesce(v_money -> 'by_category', '[]'::jsonb)) c;
  -- the two categories that cost the most over the plan (the sentence under the header)
  select coalesce(jsonb_agg(t.x order by (t.x ->> 'amount')::numeric desc), '[]'::jsonb) into v_reasons
    from (select jsonb_build_object('key', c ->> 'key', 'label', c ->> 'label', 'amount', (c ->> 'diff')::numeric,
                                    'unplanned', (c ->> 'plan')::numeric <= 0) as x
            from jsonb_array_elements(v_cats) c
           where (c ->> 'diff')::numeric > 0.5 and not (c ->> 'plan_only')::boolean
           order by (c ->> 'diff')::numeric desc limit 2) t;

  -- ---- needs attention (at most 3: red first, then amber, then information) ----
  -- 1 vendor bills still to pay on this event (0373: open part after payouts)
  select count(*), coalesce(sum(o.open), 0) into n_open, v_open
    from public.vendor_bills b cross join lateral (select public._r373_open(b.id) as open) o
   where b.quote_id = p_quote and b.org_id = v_org and b.status = 'open' and o.open > 0.005;
  if n_open > 0 then
    select b.due_date, o.open, coalesce(nullif(btrim(vv.name), ''), nullif(btrim(er.label), ''), nullif(btrim(b.description), ''), 'Vendor') as who
      into rb
      from public.vendor_bills b
      left join public.vendors vv on vv.id = b.vendor_id and vv.org_id = v_org
      left join public.event_resources er on er.id = b.booking_id and er.org_id = v_org
      cross join lateral (select public._r373_open(b.id) as open) o
     where b.quote_id = p_quote and b.org_id = v_org and b.status = 'open' and o.open > 0.005
     order by b.due_date nulls last, b.bill_date nulls last, b.created_at limit 1;
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'bill_due', 'rank', 1,
      'level', case when rb.due_date is not null and rb.due_date <= v_today + 1 then 'bad'
                    when rb.due_date is not null and rb.due_date <= v_today + 3 then 'warn' else 'info' end,
      'who', rb.who, 'amount', rb.open, 'date', rb.due_date, 'days', rb.due_date - v_today, 'count', n_open, 'total', v_open));
  end if;
  -- 2 money to collect from the client (the next payment of the schedule, 0264)
  if v_bal > 0 then
    select pm.label, pm.amount, pm.due_date into rm from public.payment_milestones pm
     where q.status is distinct from 'cancelled' and pm.quote_id = p_quote and pm.org_id = v_org and pm.status in ('due', 'invoiced') and coalesce(pm.amount, 0) > 0
     order by pm.due_date nulls last, pm.seq limit 1;
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'collect', 'rank', 2,
      'level', case when (rm.due_date is not null and rm.due_date < v_today and not public._r435_held(p_quote) /* r252-0435 */) or (q.event_date is not null and q.event_date < v_today) then 'bad'
                    when (rm.due_date is not null and rm.due_date <= v_today + 3 and not public._r435_held(p_quote)) or (q.event_date is not null and q.event_date <= v_today + 3) then 'warn'
                    else 'info' end,
      'amount', v_bal, 'next_amount', case when rm.amount is not null then least(rm.amount, v_bal) end, 'label', rm.label,
      'date', rm.due_date, 'days', rm.due_date - v_today));
  end if;
  -- 3 margin below the target
  if v_light in ('warn', 'bad') then
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'margin', 'rank', 3, 'level', v_light,
      'margin', v_margin, 'target', v_target, 'gap', round(v_target - v_margin, 1), 'loss', v_profit < 0));
  end if;
  -- 4 categories well over the plan (the 0372 big-gap rule)
  select count(*) into n_over from jsonb_array_elements(v_cats) c where c ->> 'flag' = 'over';
  if n_over > 0 then
    select jsonb_build_object('key', c ->> 'key', 'label', c ->> 'label', 'amount', (c ->> 'diff')::numeric) into v_top
      from jsonb_array_elements(v_cats) c where c ->> 'flag' = 'over' order by (c ->> 'diff')::numeric desc limit 1;
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'over_plan', 'rank', 4, 'level', 'warn', 'count', n_over, 'top', v_top,
      'total', (select coalesce(sum((c ->> 'diff')::numeric), 0) from jsonb_array_elements(v_cats) c where c ->> 'flag' = 'over')));
  end if;
  -- 6 unplanned spends (no estimate, added on or after the event day)
  v_unp := coalesce((v_money ->> 'unplanned_amount')::numeric, 0);
  if v_unp > 0.5 then
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'unplanned', 'rank', 6, 'level', 'info', 'amount', v_unp,
      'count', coalesce((v_money ->> 'unplanned_lines')::integer, 0)));
  end if;
  -- 7 damage & loss counted as a cost
  select coalesce(sum((c ->> 'expected')::numeric), 0) into v_dmg from jsonb_array_elements(v_cats) c where c ->> 'key' = 'damages';
  if v_dmg > 0.5 then
    v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'damage', 'rank', 7, 'level', 'info', 'amount', v_dmg));
  end if;
  -- 8 crew attendance not confirmed yet (0372 warning, live numbers only)
  if v_frozen is null then
    select w into v_warn from jsonb_array_elements(coalesce(v_money -> 'warnings', '[]'::jsonb)) w where w ->> 'code' = 'attendance_unconfirmed' limit 1;
    if v_warn is not null then
      v_items := v_items || jsonb_build_array(jsonb_build_object('kind', 'attendance', 'rank', 8, 'level', 'info',
        'count', coalesce((v_warn ->> 'count')::integer, 0)));
    end if;
  end if;
  select coalesce(jsonb_agg(t.a order by t.o, t.r), '[]'::jsonb) into v_attn
    from (select a, case a ->> 'level' when 'bad' then 0 when 'warn' then 1 else 2 end as o, (a ->> 'rank')::integer as r
            from jsonb_array_elements(v_items) a order by 2, 3 limit 3) t;

  return jsonb_build_object(
    'quote_id', q.id, 'code', q.code, 'title', q.title, 'event_date', q.event_date, 'status', q.status, 'currency', q.cur,
    'today', v_today, 'days_to_event', q.event_date - v_today, 'closed', v_closed is not null, 'closed_at', v_closed, 'rules', v_rules,
    'frozen', v_frozen, 'live_profit', case when v_frozen is not null then v_live end, 'live_differs', v_drift,
    'quoted', v_quoted, 'revenue', v_rev, 'tax', coalesce((v_pnl ->> 'tax')::numeric, 0),
    'refunds', case when v_rules = 'legacy' then 0 else coalesce((v_money ->> 'refunds_ex_tax')::numeric, 0) end,
    'recovered', coalesce((v_pnl ->> 'recovered_client')::numeric, 0) /* r307-0486 */,
    'received', v_paid, 'client_tds', v_tds, 'balance', v_bal, 'recovery_due', public._r457_recovery_due(p_quote),
    'received_pct', case when v_quoted > 0 then least(100, floor((v_paid + v_tds) / v_quoted * 100)) end,
    'kept', case when coalesce((v_pnl ->> 'cancelled')::boolean, false) then v_pnl -> 'kept' end,
    'cost_word', case when v_closed is not null then 'actual' else 'expected' end,
    'costs', v_cost, 'costs_plan', v_plan, 'costs_diff', v_cost - v_plan, 'costs_actual', coalesce((v_money ->> 'cost_actual')::numeric, 0),
    'accuracy_pct', v_money -> 'accuracy_pct',
    'profit', v_profit, 'margin_pct', v_margin, 'plan_profit', v_plan_profit, 'plan_margin_pct', v_plan_margin,
    'target_pct', v_target, 'target_set', v_target_set, 'band', v_band, 'light', v_light,
    'gap_points', case when v_margin is not null then round(v_target - v_margin, 1) end,
    'reasons', v_reasons, 'categories', v_cats, 'lines', public._r376_lines(v_money -> 'lines', v_admin),
    'gap_rule', jsonb_build_object('pct', v_cfg -> 'gap_pct', 'abs', v_cfg -> 'gap_abs'),
    'attention', v_attn, 'pay_private', not v_admin);
end $function$;
revoke all on function public.event_money_header(uuid) from public, anon, authenticated;
grant execute on function public.event_money_header(uuid) to authenticated, service_role;
CREATE OR REPLACE FUNCTION public.event_money_cash(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r212-0387: same answer as the r198-0377 body (kept as event_money_cash__pre0387), the ledger is worked out once, not twice.
-- r198-0377: read-only. Finance view, own studio, null for an event that is not in the callers studio (or deleted / unknown).
-- Every number is worked out here, the page only shows it. Per-person crew pay only for the studio admin.
declare
  v_org uuid := public.current_org_id(); v_admin boolean; q record; v_tz text; v_today date; v_closed timestamptz;
  v_pnl jsonb; v_money jsonb; s public.event_pnl_snapshots; v_frozen boolean := false; v_studio text;
  v_quoted numeric; v_paid numeric; v_tds numeric; v_bal numeric; v_left numeric; v_amt numeric; v_d date;
  v_e jsonb := '[]'::jsonb; r record; n int := 0;
  v_in numeric := 0; v_out numeric := 0; v_tin numeric := 0; v_tout numeric := 0;
  v_crew numeric := 0; v_crew_n int := 0; v_people jsonb := '[]'::jsonb;
  v_bills jsonb := '[]'::jsonb; v_bills_total numeric := 0; v_claims jsonb := '[]'::jsonb; v_cl_ok numeric := 0; v_cl_wait numeric := 0;
  v_refs jsonb := '[]'::jsonb; v_ref_due numeric := 0; v_vtds numeric := 0;
  v_next jsonb; v_overdue numeric := 0; v_late boolean := false;
  v_tax numeric; v_rtax numeric; v_itc numeric; v_blocked numeric; v_gst_net numeric; v_lost numeric; v_profit numeric;
  v_cash_left numeric; v_other numeric; v_creds jsonb := '[]'::jsonb; v_cred numeric := 0; v_points jsonb; v_event_d date; v_live_m jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), '') = 'client' or not public.has_area('finance', 'view') then
    raise exception 'not authorized' using errcode = '42501'; end if;
  select x.id, x.code, x.title, x.event_date, x.status, coalesce(nullif(upper(btrim(x.currency)), ''), 'INR') as cur,
         case when (x.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (x.pricing ->> 'total')::numeric else 0 end as base,
         nullif(left(btrim(coalesce(x.client ->> 'name', '')), 120), '') as client_name
    into q from public.quotes x where x.id = p_quote and x.org_id = v_org and x.deleted_at is null;
  if not found then return null; end if;
  v_admin := public.is_admin();
  v_tz := public._r372_tz(v_org);
  v_today := public.studio_today(v_org);
  v_event_d := coalesce(q.event_date, v_today);
  select c.closed_at into v_closed from public.event_closure c where c.quote_id = p_quote;
  select nullif(left(btrim(coalesce(o.name, '')), 120), '') into v_studio from public.organizations o where o.id = v_org;

  -- profit + GST: the frozen figure for a closed + frozen event, else live (0372 _vb_event_pnl decides, same as 0376)
  -- r212-0387: the live ledger is worked out ONCE (with its lines), the profit is composed from it by _r387_event_pnl, which
  -- answers exactly what _vb_event_pnl answers (0372 frozen figure for a closed + frozen event, else live). Was: twice per call.
  v_live_m := public._r21_event_money(p_quote, v_org, true);
  v_pnl := public._r387_event_pnl(p_quote, v_org, v_live_m);
  if v_pnl is null then return null; end if;
  if jsonb_typeof(v_pnl -> 'frozen') = 'object' then
    v_frozen := true;
    s := public._r372_current_snapshot(p_quote);
    if s.id is not null and s.org_id = v_org and s.money <> '{}'::jsonb then v_money := s.money; end if;
  end if;
  if v_money is null then v_money := coalesce(v_live_m, '{}'::jsonb); end if;
  v_profit := coalesce((v_pnl ->> 'net_profit')::numeric, 0);

  -- the client bill (as 0376): quote + approved changes, what came in, client TDS (counts as settled)
  v_quoted := case when q.base > 0 then coalesce(public.helm_invoice_total(p_quote), 0) else 0 end;
  v_paid := coalesce(public._r480_paid_net(p_quote), 0);   -- r305-0480
  v_tds := coalesce(public._r372_tds(p_quote), 0);
  v_bal := case when q.status = 'cancelled' then 0 else greatest(v_quoted - v_paid - v_tds, 0) end; if v_bal <= 0.5 then v_bal := 0; end if;

  -- ---- money IN ----
  -- client payments received (the same rows helm_total_paid adds up)
  for r in select p.id, p.amount, public._r377_d(coalesce(p.paid_at, p.created_at), v_tz) as d,
                  coalesce(nullif(btrim(p.method), ''), nullif(btrim(p.provider), ''), '') as how, nullif(btrim(coalesce(p.receipt_no, '')), '') as rno
             from public.quote_payments p
            where p.quote_id = p_quote and p.status = 'paid' and coalesce(p.amount, 0) <> 0
            order by 3, p.created_at limit 300 loop
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'payment', 'dir', 'in', 'cash', true, 'done', true, 'date', r.d,
      'who', 'Payment from ' || coalesce(q.client_name, 'the client'), 'how', r.how, 'ref', r.rno, 'amount', r.amount, 'act', 'payments'));
    v_in := v_in + r.amount;
  end loop;
  -- client TDS: settled, but not cash (the client paid it to the tax office for you)
  if abs(v_tds) > 0.005 then
    select public._r377_d(max(t.created_at), v_tz) into v_d from public.client_tds t where t.quote_id = p_quote;
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'client_tds', 'dir', 'in', 'cash', false, 'done', true, 'date', v_d,
      'who', 'TDS kept by the client', 'how', 'Not cash: claim it in your tax return (Form 16A)', 'amount', v_tds, 'act', 'tds'));
  end if;
  -- instalments still to come: the open payment plan, never more than the balance, the rest of the balance on the event day
  v_left := v_bal;
  for r in select pm.id, pm.label, pm.amount, pm.due_date, pm.status from public.payment_milestones pm
            where pm.quote_id = p_quote and pm.org_id = v_org and pm.status in ('due', 'invoiced') and coalesce(pm.amount, 0) > 0
            order by pm.due_date nulls last, pm.seq, pm.created_at limit 100 loop
    exit when v_left <= 0.5;
    v_amt := least(r.amount, v_left); v_left := v_left - v_amt;
    v_d := coalesce(r.due_date, v_event_d);
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'instalment', 'dir', 'in', 'cash', true, 'done', false, 'date', v_d,
      'who', coalesce(nullif(left(btrim(r.label), 120), ''), 'Instalment'), 'how', case when r.status = 'invoiced' then 'Invoiced' else 'Payment plan' end,
      'amount', v_amt, 'late', v_d < v_today and not public._r435_held(p_quote) /* r252-0435 */, 'no_date', r.due_date is null, 'act', 'payments'));
    v_tin := v_tin + v_amt;
    if v_next is null then
      v_next := jsonb_build_object('label', coalesce(nullif(left(btrim(r.label), 120), ''), 'Instalment'), 'amount', v_amt, 'date', r.due_date,
                                   'days', r.due_date - v_today, 'late', r.due_date is not null and r.due_date < v_today and not public._r435_held(p_quote));
    end if;
    if v_d < v_today and not public._r435_held(p_quote) then v_overdue := v_overdue + v_amt; end if;
  end loop;
  if v_left > 0.5 then
    v_d := greatest(v_event_d, v_today);
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'balance', 'dir', 'in', 'cash', true, 'done', false, 'date', v_d,
      'who', 'Balance from ' || coalesce(q.client_name, 'the client'), 'how', 'Not in the payment plan', 'amount', v_left,
      'late', q.event_date is not null and q.event_date < v_today, 'no_date', true, 'act', 'payments'));
    v_tin := v_tin + v_left;
    if v_next is null then
      v_next := jsonb_build_object('label', 'Balance', 'amount', v_left, 'date', q.event_date, 'days', q.event_date - v_today,
                                   'late', q.event_date is not null and q.event_date < v_today);
    end if;
    if q.event_date is not null and q.event_date < v_today then v_overdue := v_overdue + v_left; end if;
  end if;
  v_late := v_overdue > 0.5;

  -- refunds to the client (out) and recoveries from the client (in), deductions from a deposit move no cash
  for r in select f.id, f.kind, f.amount, f.status, nullif(left(btrim(coalesce(f.reason, '')), 120), '') as reason,
                  public._r377_d(f.created_at, v_tz) as d
             from public.event_refunds f
            where f.quote_id = p_quote and f.org_id = v_org and f.kind in ('refund', 'recovery') and f.status <> 'rejected'
              and coalesce(f.amount, 0) > 0
            order by f.created_at limit 100 loop
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', r.kind, 'dir', case when r.kind = 'refund' then 'out' else 'in' end,
      'cash', true, 'done', r.status = 'processed', 'date', case when r.status = 'processed' then r.d else v_today end,
      'who', case when r.kind = 'refund' then 'Refund to ' else 'Recovery from ' end || coalesce(q.client_name, 'the client'),
      'how', coalesce(r.reason, '') || case when r.status = 'processed' then '' when r.status = 'approved' then ' (approved)' else ' (waiting approval)' end,
      'amount', r.amount, 'act', 'refunds'));
    if r.kind = 'refund' then
      if r.status = 'processed' then v_out := v_out + r.amount;
      else v_tout := v_tout + r.amount; v_ref_due := v_ref_due + r.amount;
        v_refs := v_refs || jsonb_build_array(jsonb_build_object('id', r.id, 'reason', r.reason, 'amount', r.amount, 'status', r.status)); end if;
    else
      if r.status = 'processed' then v_in := v_in + r.amount; else v_tin := v_tin + r.amount; end if;
    end if;
  end loop;

  -- r305-0480: money the client paid over the balance, held as a credit on account. Cash in on the day it came, given back =
  -- cash out, still held = you owe it. A credit used on the balance is already a payment above.
  for r in select c.id, c.amount, c.status, c.method, public._r377_d(c.created_at, v_tz) as d, public._r377_d(c.closed_at, v_tz) as d2
             from public.money_credits c where c.quote_id = p_quote and c.org_id = v_org and c.status in ('open', 'refunded')
            order by c.created_at, c.id limit 100 loop
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'credit', 'dir', 'in', 'cash', true, 'done', true, 'date', r.d,
      'who', 'Paid extra by ' || coalesce(q.client_name, 'the client'), 'how', 'Credit on account', 'amount', r.amount, 'act', 'payments'));
    v_in := v_in + r.amount;
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'credit', 'dir', 'out', 'cash', true, 'done', r.status = 'refunded',
      'date', case when r.status = 'refunded' then coalesce(r.d2, v_today) else v_today end,
      'who', 'Credit of ' || coalesce(q.client_name, 'the client'),
      'how', case when r.status = 'refunded' then 'Given back' else 'Held for the client' end, 'amount', r.amount, 'act', 'payments'));
    if r.status = 'refunded' then v_out := v_out + r.amount;
    else
      v_tout := v_tout + r.amount; v_cred := v_cred + r.amount;
      v_creds := v_creds || jsonb_build_array(jsonb_build_object('id', r.id, 'amount', r.amount, 'date', r.d));
    end if;
  end loop;

  -- ---- money OUT ----
  -- r305-0480: an advance typed on a vendor booking that has no bill yet is money already out (with a bill it is a payout row below)
  for r in select b.id, b.status, b.advance - public._r373_converted(b.id) as amount, public._r377_d(b.created_at, v_tz) as d,
                  coalesce(nullif(btrim(vv.name), ''), nullif(btrim(b.label), ''), 'Vendor') as who
             from public.event_resources b left join public.vendors vv on vv.id = b.vendor_id and vv.org_id = v_org
            where b.quote_id = p_quote and b.org_id = v_org and coalesce(b.advance, 0) - public._r373_converted(b.id) > 0.005
              and not exists (select 1 from public.vendor_bills vb where vb.booking_id = b.id and vb.status <> 'void')
            order by b.created_at, b.id limit 200 loop
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'advance', 'dir', 'out', 'cash', true, 'done', true, 'date', r.d,
      'who', left(r.who, 120), 'how', case when r.status = 'cancelled' then 'Advance - booking cancelled' else 'Advance - no bill yet' end,
      'amount', r.amount, 'act', 'bills'));
    v_out := v_out + r.amount;
  end loop;
  -- vendor payouts made (a TDS row is tax you deducted: not paid to the vendor, you owe it to the government)
  for r in select vp.id, vp.amount, vp.paid_on, vp.method, coalesce(vp.source, '') as src, b.bill_no,
                  coalesce(nullif(btrim(vv.name), ''), nullif(btrim(er.label), ''), nullif(btrim(b.description), ''), 'Vendor') as who
             from public.vendor_payouts vp
             join public.vendor_bills b on b.id = vp.bill_id and b.org_id = v_org and b.quote_id = p_quote
             left join public.vendors vv on vv.id = b.vendor_id and vv.org_id = v_org
             left join public.event_resources er on er.id = b.booking_id and er.org_id = v_org
            where vp.org_id = v_org and coalesce(vp.amount, 0) <> 0
            order by vp.paid_on nulls last, vp.created_at limit 500 loop
    if r.src = 'tds' then v_vtds := v_vtds + r.amount; continue; end if;
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'payout', 'dir', 'out', 'cash', true, 'done', true,
      'date', coalesce(r.paid_on, v_today), 'who', left(r.who, 120),
      'how', case when r.src = 'advance' then 'Advance' else coalesce(nullif(btrim(r.method), ''), 'Paid') end
             || case when r.bill_no is not null and btrim(r.bill_no) <> '' then ' - bill ' || left(btrim(r.bill_no), 40) else '' end,
      'amount', r.amount, 'act', 'bills'));
    v_out := v_out + r.amount;
  end loop;
  -- vendor bills still open (0373: what is left after payouts), due date first
  for r in select b.id, b.bill_no, b.amount, b.due_date, b.gst_amount, b.gst_claimable, o.open,
                  coalesce(nullif(btrim(vv.name), ''), nullif(btrim(er.label), ''), nullif(btrim(b.description), ''), 'Vendor') as who,
                  nullif(left(btrim(coalesce(b.description, '')), 120), '') as what
             from public.vendor_bills b
             left join public.vendors vv on vv.id = b.vendor_id and vv.org_id = v_org
             left join public.event_resources er on er.id = b.booking_id and er.org_id = v_org
             cross join lateral (select public._r373_open(b.id) as open) o
            where b.quote_id = p_quote and b.org_id = v_org and b.status = 'open' and o.open > 0.005
            order by b.due_date nulls last, b.bill_date nulls last, b.created_at limit 200 loop
    v_d := coalesce(r.due_date, v_today);
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'bill', 'dir', 'out', 'cash', true, 'done', false, 'date', v_d,
      'who', left(r.who, 120), 'how', case when r.due_date is null then 'Bill, no due date' else 'Bill due' end
             || case when r.bill_no is not null and btrim(r.bill_no) <> '' then ' - ' || left(btrim(r.bill_no), 40) else '' end,
      'amount', r.open, 'late', r.due_date is not null and r.due_date < v_today, 'no_date', r.due_date is null, 'act', 'bills'));
    v_tout := v_tout + r.open; v_bills_total := v_bills_total + r.open;
    v_bills := v_bills || jsonb_build_array(jsonb_build_object('id', r.id, 'who', left(r.who, 120), 'what', r.what,
      'bill_no', nullif(left(btrim(coalesce(r.bill_no, '')), 40), ''), 'amount', r.amount, 'paid', r.amount - r.open, 'open', r.open,
      'part', r.amount - r.open > 0.005, 'due_date', r.due_date, 'days', r.due_date - v_today,
      'late', r.due_date is not null and r.due_date < v_today,
      'gst', case when coalesce(r.gst_amount, 0) > 0 then case when coalesce(r.gst_claimable, false) then 'claimable' else 'not_claimable' end else 'none' end));
  end loop;
  -- crew wages: the ledgers own crew lines (frozen lines once closed + frozen), Helm records no wage payments
  select coalesce(sum(coalesce((l ->> 'c_fc')::numeric, 0)), 0), count(*) filter (where coalesce((l ->> 'c_fc')::numeric, 0) > 0.005)
    into v_crew, v_crew_n
    from jsonb_array_elements(coalesce(v_money -> 'lines', '[]'::jsonb)) l where l ->> 'source' = 'crew';
  if v_admin then
    select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(nullif(left(btrim(l ->> 'label'), 120), ''), 'Crew'),
             'amount', coalesce((l ->> 'c_fc')::numeric, 0),
             'stage', case when l ->> 'actual' is not null then 'actual' else 'expected' end,
             'note', nullif(left(btrim(coalesce(l ->> 'note', '')), 160), ''))
             order by coalesce((l ->> 'c_fc')::numeric, 0) desc, l ->> 'label'), '[]'::jsonb)
      into v_people from jsonb_array_elements(coalesce(v_money -> 'lines', '[]'::jsonb)) l
     where l ->> 'source' = 'crew' and coalesce((l ->> 'c_fc')::numeric, 0) > 0.005;
  end if;
  if v_crew > 0.005 then
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'wages', 'dir', 'out', 'cash', true, 'done', false, 'date', v_event_d,
      'who', 'Crew wages (' || v_crew_n || case when v_crew_n = 1 then ' person)' else ' people)' end,
      'how', 'On the event day - Helm does not record wage payments', 'amount', v_crew, 'late', false, 'act', 'crew'));
    v_tout := v_tout + v_crew;
  end if;
  -- staff expense claims: paid = out (on the day it was added), approved = to pay back, pending = waiting approval
  for r in select x.id, x.amount, x.status, nullif(left(btrim(coalesce(x.who, '')), 120), '') as who,
                  nullif(left(btrim(coalesce(x.description, '')), 160), '') as what, public._r377_d(x.created_at, v_tz) as d
             from public.expense_claims x
            where x.quote_id = p_quote and x.org_id = v_org and x.status in ('pending', 'approved', 'paid') and coalesce(x.amount, 0) > 0
            order by x.created_at limit 300 loop
    v_e := v_e || jsonb_build_array(jsonb_build_object('kind', 'claim', 'dir', 'out', 'cash', true, 'done', r.status = 'paid',
      'date', case when r.status = 'paid' then r.d else v_today end,
      'who', 'Pay-back: ' || coalesce(r.who, 'staff'), 'how', coalesce(r.what, 'Expense claim')
             || case r.status when 'paid' then '' when 'approved' then ' - approved' else ' - waiting approval' end,
      'amount', r.amount, 'act', 'claims'));
    if r.status = 'paid' then v_out := v_out + r.amount;
    else
      v_tout := v_tout + r.amount;
      if r.status = 'approved' then v_cl_ok := v_cl_ok + r.amount; else v_cl_wait := v_cl_wait + r.amount; end if;
      v_claims := v_claims || jsonb_build_array(jsonb_build_object('id', r.id, 'who', coalesce(r.who, 'Staff'), 'what', r.what,
        'amount', r.amount, 'status', r.status, 'date', r.d));
    end if;
  end loop;

  -- ---- running cash left per date (cash rows only, a TDS row is not cash) ----
  select coalesce(jsonb_agg(jsonb_build_object('date', t.d, 'in', t.i, 'out', t.o, 'in_due', t.i_due, 'out_due', t.o_due,
           'done', t.i_due = 0 and t.o_due = 0, 'run', t.run) order by t.d), '[]'::jsonb)
    into v_points
    from (select g.d, g.i, g.o, g.i_due, g.o_due, sum(g.i - g.o) over (order by g.d) as run
            from (select (e ->> 'date')::date as d,
                         coalesce(sum((e ->> 'amount')::numeric) filter (where e ->> 'dir' = 'in'), 0) as i,
                         coalesce(sum((e ->> 'amount')::numeric) filter (where e ->> 'dir' = 'out'), 0) as o,
                         coalesce(sum((e ->> 'amount')::numeric) filter (where e ->> 'dir' = 'in' and not (e ->> 'done')::boolean), 0) as i_due,
                         coalesce(sum((e ->> 'amount')::numeric) filter (where e ->> 'dir' = 'out' and not (e ->> 'done')::boolean), 0) as o_due
                    from jsonb_array_elements(v_e) e where (e ->> 'cash')::boolean group by 1) g) t;

  -- ---- why cash left is not the profit (exact: the parts add up to the cash left) ----
  v_tax := coalesce((v_pnl ->> 'tax')::numeric, 0); v_rtax := coalesce((v_pnl ->> 'refunds_tax')::numeric, 0);
  v_itc := coalesce((v_pnl ->> 'input_tax')::numeric, (v_money ->> 'input_tax')::numeric, 0);
  v_blocked := coalesce((v_pnl ->> 'blocked_gst')::numeric, (v_money ->> 'blocked_gst')::numeric, 0);
  v_gst_net := v_tax - v_rtax - v_itc;
  select coalesce(sum(coalesce((c ->> 'expected')::numeric, 0)), 0) into v_lost
    from jsonb_array_elements(coalesce(v_money -> 'by_category', '[]'::jsonb)) c where c ->> 'key' = 'damages';
  v_cash_left := v_in + v_tin - v_out - v_tout;
  v_other := v_cash_left - v_profit - v_gst_net - v_lost + v_tds - v_vtds;

  select coalesce(jsonb_agg(e order by (e ->> 'date')::date, case e ->> 'dir' when 'in' then 0 else 1 end), '[]'::jsonb) into v_e
    from jsonb_array_elements(v_e) e;

  return jsonb_build_object(
    'quote_id', q.id, 'code', q.code, 'title', q.title, 'event_date', q.event_date, 'status', q.status, 'currency', q.cur,
    'today', v_today, 'days_to_event', q.event_date - v_today, 'closed', v_closed is not null, 'frozen', v_frozen,
    'entries', v_e, 'points', v_points,
    'totals', jsonb_build_object('came_in', v_in, 'went_out', v_out, 'to_come', v_tin, 'to_pay', v_tout,
                                 'cash_now', v_in - v_out, 'cash_left', v_cash_left),
    'explain', jsonb_build_object('cash_left', v_cash_left, 'profit', v_profit, 'recovered', coalesce((v_pnl ->> 'recovered_client')::numeric, 0) /* r307-0486: already in the profit */,
      'gst_collected', v_tax - v_rtax, 'gst_claimable', v_itc, 'gst_to_pay', v_gst_net, 'gst_blocked', v_blocked,
      'client_tds', v_tds, 'vendor_tds', v_vtds, 'stock_lost', v_lost, 'other', v_other,
      'advance', case when v_closed is null and (q.event_date is null or q.event_date >= v_today) then v_in else 0 end),
    'owes', jsonb_build_object(
      'client', jsonb_build_object('name', q.client_name, 'quoted', v_quoted, 'received', v_paid, 'tds', v_tds, 'balance', case when v_bal + public._r457_recovery_due(p_quote) <= 0.5 then 0 else v_bal + public._r457_recovery_due(p_quote) end /* r274-0457: approved recoveries (already in Still to come in) */, 'recovery_due', public._r457_recovery_due(p_quote),
        'next', v_next, 'overdue', v_late, 'overdue_amount', v_overdue, 'event_title', q.title, 'event_date', q.event_date,
        'studio', v_studio),
      'vendors', jsonb_build_object('total', v_bills_total, 'count', jsonb_array_length(v_bills), 'bills', v_bills),
      'crew', jsonb_build_object('total', v_crew, 'people', v_crew_n, 'private', not v_admin,
        'per_person', case when v_admin then v_people end, 'date', q.event_date, 'paid_tracked', false),
      'claims', jsonb_build_object('approved', v_cl_ok, 'waiting', v_cl_wait, 'items', v_claims),
      'refunds', jsonb_build_object('total', v_ref_due, 'items', v_refs),
      'credits', jsonb_build_object('total', v_cred, 'items', v_creds),
      'gst', jsonb_build_object('collected', v_tax - v_rtax, 'claimable', v_itc, 'to_pay', greatest(v_gst_net, 0),
        'credit', greatest(-v_gst_net, 0), 'blocked', v_blocked, 'vendor_tds', v_vtds),
      'you_owe', v_bills_total + v_crew + v_cl_ok + v_cl_wait + v_ref_due + v_cred),
    'pay_private', not v_admin);
end $function$;
revoke all on function public.event_money_cash(uuid) from public, anon, authenticated;
grant execute on function public.event_money_cash(uuid) to authenticated, service_role;
CREATE OR REPLACE FUNCTION public.studio_cost_breakdown(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r21-money-0246: read-only
declare v_org uuid := public.current_org_id(); v_from date := coalesce(p_from, public.studio_today(public.current_org_id()) - 365);
        v_to date := coalesce(p_to, public.studio_today(public.current_org_id()) + 365); v_rows jsonb := '[]'::jsonb; x record; m jsonb; v_tot jsonb;
begin
  if auth.uid() is null or v_org is null or not public.has_area('finance', 'view')
     or not (public.has_area('business', 'view') or public.has_area('insights', 'view')) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if v_to < v_from then raise exception 'the end date is before the start date' using errcode = '22023'; end if;
  if v_to - v_from > 1100 then raise exception 'range too long (max 3 years)' using errcode = '22023'; end if;
  for x in select q.id from public.quotes q
            where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
              and coalesce(q.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
              and q.event_date between v_from and v_to
            order by q.event_date, q.id limit 2000 loop
    m := public._r21_event_money(x.id, v_org, false);
    if m is not null then
      v_rows := v_rows || jsonb_build_array(jsonb_build_object(
        'quote_id', m -> 'quote_id', 'code', m -> 'code', 'title', m -> 'title', 'date', m -> 'date', 'currency', m -> 'currency',
        'rules', m -> 'rules', 'revenue', m -> 'revenue', 'net_revenue', m -> 'net_revenue',
        'cost_estimated', m -> 'cost_estimated', 'cost_committed', m -> 'cost_committed', 'cost_expected', m -> 'cost_expected',
        'cost_actual', m -> 'cost_actual', 'margin_estimated', m -> 'margin_estimated', 'margin_expected', m -> 'margin_expected',
        'margin_actual', m -> 'margin_actual', 'margin_expected_pct', m -> 'margin_expected_pct', 'accuracy_pct', m -> 'accuracy_pct',
        'recovered_client', coalesce((m ->> 'recovered_client')::numeric, 0) /* r307-0486 */,
        'recorded_net_profit', case when m ->> 'rules' = 'legacy' then m -> 'legacy' -> 'net_profit' else m -> 'margin_expected' end,
        'by_category', (select coalesce(jsonb_object_agg(c ->> 'key', jsonb_build_object('estimated', c -> 'estimated',
                          'committed', c -> 'committed', 'actual', c -> 'actual', 'expected', c -> 'expected')), '{}'::jsonb)
                          from jsonb_array_elements(m -> 'by_category') c)));
    end if;
  end loop;
  with ev as (select e from jsonb_array_elements(v_rows) e),
  cur as (select e ->> 'currency' as c, count(*) as n, sum((e ->> 'revenue')::numeric) as rev, sum((e ->> 'net_revenue')::numeric) as nrev,
                 sum((e ->> 'cost_estimated')::numeric) as est, sum((e ->> 'cost_expected')::numeric) as fc,
                 sum((e ->> 'cost_actual')::numeric) as act, sum((e ->> 'margin_expected')::numeric) as mar, sum((e ->> 'recovered_client')::numeric) as rec
            from ev group by 1),
  cat as (select e ->> 'currency' as c, ce.key as k, sum((ce.value ->> 'estimated')::numeric) as est,
                 sum((ce.value ->> 'actual')::numeric) as act, sum((ce.value ->> 'expected')::numeric) as fc
            from ev cross join lateral jsonb_each(e -> 'by_category') ce group by 1, 2),
  catj as (select c, jsonb_object_agg(k, jsonb_build_object('estimated', est, 'actual', act, 'expected', fc)) as j from cat group by c)
  select coalesce(jsonb_object_agg(cur.c, jsonb_build_object('events', cur.n, 'revenue', cur.rev, 'net_revenue', cur.nrev,
           'cost_estimated', cur.est, 'cost_expected', cur.fc, 'cost_actual', cur.act, 'margin_expected', cur.mar, 'recovered_client', cur.rec,
           'by_category', coalesce(catj.j, '{}'::jsonb))), '{}'::jsonb)
    into v_tot from cur left join catj on catj.c = cur.c;
  return jsonb_build_object('from', v_from, 'to', v_to, 'events', v_rows, 'totals', v_tot,
    'categories', (select jsonb_agg(jsonb_build_object('key', o.k, 'label', public._r21_category_label(o.k)) order by o.ord)
                     from (values ('venue', 1), ('food', 2), ('decor', 3), ('rentals', 4), ('vendors', 5), ('staff', 6), ('misc', 7),
                                  ('logistics', 8), ('damages', 9), ('changes', 10), ('contingency', 11)) o(k, ord)));
end $function$;
revoke all on function public.studio_cost_breakdown(date,date) from public, anon, authenticated;
grant execute on function public.studio_cost_breakdown(date,date) to authenticated, service_role;
CREATE OR REPLACE FUNCTION public.insights_event_costs(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- insights-event-costs-0240 (r21-money-0246: parts from the event cost ledger, crew wages counted)
declare
  v_org uuid := public.current_org_id();
  v_tz text;
  v_from date := coalesce(p_from, date '2000-01-01');
  v_to date := coalesce(p_to, date '2100-12-31');
  q record; p jsonb; m jsonb; c jsonb; v_rows jsonb := '[]'::jsonb; v_col numeric; v_rev numeric; v_tax numeric;
  v_parts jsonb; v_total numeric; v_net numeric;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('insights', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  if v_to < v_from then raise exception 'the end date is before the start date' using errcode = '22023'; end if;
  if not public.has_area('finance', 'view') then
    return jsonb_build_object('from', v_from, 'to', v_to, 'finance', false, 'events', '[]'::jsonb);
  end if;
  select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata') into v_tz from public.organizations o where o.id = v_org;
  begin perform now() at time zone v_tz; exception when others then v_tz := 'Asia/Kolkata'; end;

  for q in
    select x.id, x.code, x.title, coalesce(x.lifecycle_stage, 'quote') as stage,
           coalesce(x.event_date, (x.created_at at time zone v_tz)::date) as d,
           nullif(btrim(coalesce(x.event_type, '')), '') as etype,
           case when coalesce(x.pricing ->> 'guests', '') ~ '^\s*[0-9]{1,6}\s*$' and (x.pricing ->> 'guests')::int > 0 then (x.pricing ->> 'guests')::int
                when coalesce(x.client ->> 'guests', '') ~ '^\s*[0-9]{1,6}\s*$' and (x.client ->> 'guests')::int > 0 then (x.client ->> 'guests')::int end as guests
      from public.quotes x
     where x.org_id = v_org and x.deleted_at is null and x.status = 'confirmed'
       and coalesce(x.event_date, (x.created_at at time zone v_tz)::date) between v_from and v_to
       and coalesce(x.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
     order by 5, 2 limit 500
  loop
    p := public._vb_event_pnl(q.id, v_org);
    continue when p is null;
    m := public._r21_event_money(q.id, v_org, false);
    v_rev := coalesce((p ->> 'revenue')::numeric, 0); v_tax := coalesce((p ->> 'tax')::numeric, 0);
    if m is not null and m ->> 'rules' = 'r21' then
      select coalesce(jsonb_object_agg(x ->> 'key', (x ->> 'expected')::numeric), '{}'::jsonb) into c from jsonb_array_elements(m -> 'by_category') x;
      v_parts := jsonb_build_object(
        'vendors', coalesce((c ->> 'venue')::numeric, 0) + coalesce((c ->> 'food')::numeric, 0) + coalesce((c ->> 'decor')::numeric, 0) + coalesce((c ->> 'vendors')::numeric, 0),
        'crew', coalesce((c ->> 'staff')::numeric, 0),
        'logistics', coalesce((c ->> 'logistics')::numeric, 0),
        'rentals', coalesce((c ->> 'rentals')::numeric, 0),
        'change_orders', coalesce((c ->> 'changes')::numeric, 0),
        'other_costs', coalesce((c ->> 'misc')::numeric, 0) - coalesce((m ->> 'cost_claims')::numeric, 0)
                       + coalesce((c ->> 'damages')::numeric, 0) + coalesce((c ->> 'contingency')::numeric, 0),
        'expense_claims', coalesce((m ->> 'cost_claims')::numeric, 0),
        'refunds', coalesce((m ->> 'refunds_ex_tax')::numeric, 0),
        'wages', coalesce((m ->> 'cost_wages')::numeric, 0), 'damages', coalesce((c ->> 'damages')::numeric, 0));
      v_total := coalesce((m ->> 'cost_expected')::numeric, 0) + coalesce((m ->> 'refunds_ex_tax')::numeric, 0);
    else
      -- legacy: the recorded (0146) split, unchanged
      v_parts := jsonb_build_object('vendors', coalesce((p ->> 'vendors')::numeric, 0), 'crew', 0, 'logistics', 0, 'rentals', 0,
        'change_orders', 0, 'other_costs', coalesce((p ->> 'other')::numeric, 0), 'expense_claims', coalesce((p ->> 'staff')::numeric, 0),
        'refunds', coalesce((p ->> 'refunds')::numeric, 0), 'wages', 0, 'damages', 0);
      v_total := coalesce((p ->> 'vendors')::numeric, 0) + coalesce((p ->> 'other')::numeric, 0) + coalesce((p ->> 'staff')::numeric, 0) + coalesce((p ->> 'refunds')::numeric, 0);
    end if;
    v_net := coalesce((p ->> 'net_profit')::numeric, v_rev - v_total);
    v_col := case
      when exists (select 1 from public.quote_payments pm where pm.quote_id = q.id and pm.org_id = v_org)
        then coalesce((select sum(pm.amount) from public.quote_payments pm where pm.quote_id = q.id and pm.org_id = v_org and pm.status = 'paid'), 0)
      else coalesce((select sum(mi.amount) from public.payment_milestones mi where mi.quote_id = q.id and mi.org_id = v_org and mi.status = 'paid'), 0) end;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object(
      'id', q.id, 'code', q.code, 'title', q.title, 'date', q.d, 'stage', q.stage, 'event_type', q.etype, 'guests', q.guests,
      'currency', coalesce(p ->> 'currency', 'INR'), 'rules', coalesce(p ->> 'rules', 'r21'),
      'revenue', round(v_rev, 2), 'tax', round(v_tax, 2),
      'vendors', round((v_parts ->> 'vendors')::numeric, 2), 'crew', round((v_parts ->> 'crew')::numeric, 2),
      'logistics', round((v_parts ->> 'logistics')::numeric, 2), 'rentals', round((v_parts ->> 'rentals')::numeric, 2),
      'change_orders', round((v_parts ->> 'change_orders')::numeric, 2), 'other_costs', round((v_parts ->> 'other_costs')::numeric, 2),
      'expense_claims', round((v_parts ->> 'expense_claims')::numeric, 2), 'refunds', round((v_parts ->> 'refunds')::numeric, 2),
      'wages', round((v_parts ->> 'wages')::numeric, 2), 'damages', round((v_parts ->> 'damages')::numeric, 2),
      'cost_total', round(v_total, 2), 'recovered', round(coalesce((p ->> 'recovered_client')::numeric, 0), 2) /* r307-0486 */,
      'cost_estimated', m -> 'cost_estimated', 'cost_actual', m -> 'cost_actual', 'accuracy_pct', m -> 'accuracy_pct',
      'profit', round(v_net, 2), 'margin_pct', case when v_rev <> 0 then round(v_net / v_rev * 100) end,
      'collected', round(v_col, 2), 'outstanding', case when v_rev + v_tax - v_col - public._r372_tds(q.id) + public._r480_settled(q.id) > 0.5   /* r305-0480 */
                          then round(v_rev + v_tax - v_col - public._r372_tds(q.id) + public._r480_settled(q.id), 2) else 0 end));
  end loop;
  return jsonb_build_object('from', v_from, 'to', v_to, 'finance', true, 'events', v_rows);
end $function$;
revoke all on function public.insights_event_costs(date,date) from public, anon, authenticated;
grant execute on function public.insights_event_costs(date,date) to authenticated, service_role;
alter table public.quote_consents add column if not exists studio_terms text;
alter table public.quote_consents add column if not exists studio_terms_sha256 text;
create or replace function public._r486_studio_terms(p_quote uuid)
returns text language plpgsql stable security definer set search_path = '' as $function$
-- r307-0486: the terms in the live booklet of this event, else the terms text of the quote, else the one in the studio price
-- settings. The sample text of a trial is never shown as the terms of a studio
declare v_org uuid; t text;
begin
  for t in
    select x.t from (
      select 1 as o, b.terms as t from public.client_booklets b
       where b.quote_id = p_quote and b.revoked_at is null and b.expires_at > now() and coalesce(b.sections ->> 'terms', 'true') <> 'false'
      union all select 2, q.pricing ->> 'termsText' from public.quotes q where q.id = p_quote
      union all select 3, c.value ->> 'termsText' from public.quotes q join public.app_config c on c.org_id = q.org_id and c.key = 'pricing' where q.id = p_quote) x
     where nullif(btrim(coalesce(x.t, '')), '') is not null order by x.o loop
    if t ~* '^\s*sample terms' then return null; end if;
    return left(btrim(replace(t, E'\r', '')), 8000);
  end loop;
  return null;
end $function$;
revoke all on function public._r486_studio_terms(uuid) from public, anon, authenticated;
grant execute on function public._r486_studio_terms(uuid) to service_role;
create or replace function public._r486_public_terms(p_token uuid)
returns jsonb language sql stable security definer set search_path = '' as $function$
  -- r307-0486: the text + a short mark of it. The page sends the mark back, so the server knows which text was on the screen
  select coalesce((select jsonb_build_object('studio_terms', x.t, 'studio_terms_mark', left(encode(sha256(convert_to(x.t, 'UTF8')), 'hex'), 12))
                     from (select public._r486_studio_terms(q.id) as t from public.quotes q where q.approval_token = p_token and q.approval_token_revoked_at is null) x where x.t is not null), '{}'::jsonb);
$function$;
revoke all on function public._r486_public_terms(uuid) from public, anon, authenticated;
grant execute on function public._r486_public_terms(uuid) to service_role;
CREATE OR REPLACE FUNCTION public.public_get_quote(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r341-0341 approval link, 240 per 10 minutes per network, then the kept body
begin
  perform public._r341_limit('quote_get', 600, 240);
  if exists (select 1 from public.quotes q where q.approval_token = p_token and q.approval_token_revoked_at is not null) then raise exception 'invalid link'; end if;   -- r307-0486
  return public.public_get_quote__pre0341(p_token) || public._r437_public_dates(p_token) /* r254-0437 */ || public._r435_public_approval(p_token) /* r252-0435 */ || public._r486_public_terms(p_token) /* r307-0486 */;
end $function$;
grant execute on function public.public_get_quote(uuid) to anon, authenticated, service_role;
CREATE OR REPLACE FUNCTION public.tg_consent_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r31-client-ip-0281 (was 0026: first x-forwarded-for hop)
declare q public.quotes; v_ip text; v_mark text; v_terms text;   -- r307-0486
begin
  select * into q from public.quotes where id = new.quote_id;
  new.quote_total      := public.helm_pricing_num(q.pricing -> 'total');
  new.quote_version    := q.current_version;
  new.pricing_snapshot := q.pricing;
  new.consent_text_sha256 := case when new.consent_text is null then null
                                  else encode(sha256(convert_to(new.consent_text, 'UTF8')), 'hex') end;
  -- r307-0486: the page showed the terms of the studio (the mark behind the version): save that exact text. Changed since the
  -- page was opened = the client reads them again, nothing is approved. Never taken from the caller
  new.studio_terms := null; new.studio_terms_sha256 := null;
  v_mark := substring(new.terms_version from '\+st-([0-9a-f]{12})$');
  if v_mark is not null then
    v_terms := public._r486_studio_terms(new.quote_id);
    new.studio_terms_sha256 := encode(sha256(convert_to(v_terms, 'UTF8')), 'hex');
    if v_terms is null or left(new.studio_terms_sha256, 12) <> v_mark then
      raise exception 'The studio changed its terms while this page was open. Reload the page, read them again and then approve.' using errcode = '22023', hint = 'terms_changed';
    end if;
    new.studio_terms := v_terms;
  end if;
  new.phone_matches_client := case
    when nullif(regexp_replace(coalesce(q.client ->> 'phone', ''), '[^0-9]', '', 'g'), '') is null
      or nullif(regexp_replace(coalesce(new.phone, ''), '[^0-9]', '', 'g'), '') is null then null
    else right(regexp_replace(q.client ->> 'phone', '[^0-9]', '', 'g'), 10)
       = right(regexp_replace(new.phone, '[^0-9]', '', 'g'), 10) end;
  begin
    v_ip := public._r31_client_ip();
  exception when others then v_ip := null;
  end;
  new.request_ip := left(nullif(v_ip, ''), 64);
  new.user_agent := left(new.user_agent, 1000);   -- browsers send < 1000; bound the stored copy
  return new;
end $function$;
revoke all on function public.tg_consent_snapshot() from public, anon, authenticated;
grant execute on function public.tg_consent_snapshot() to service_role;
create or replace function public._r486_due_now(p_quote uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $function$
-- r307-0486: the next unpaid instalment (same order and same cover rule as payment_schedule_for_quote), else the balance.
-- Never more than the balance every money screen shows (invoice total + approved changes - payments - client TDS)
declare v_bal numeric := coalesce((public._a49_close_blockers(p_quote) ->> 'balance_owed')::numeric, 0); v_left numeric; v_rem numeric; m record;
begin
  if v_bal <= 0 then return jsonb_build_object('amount', 0, 'balance', 0); end if;
  v_left := greatest(public._r480_sched_paid(p_quote) + public._r372_tds(p_quote)
                     - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = p_quote and pm.status = 'paid'), 0), 0);
  for m in select pm.id, pm.label, pm.amount from public.payment_milestones pm
            where pm.quote_id = p_quote and pm.status in ('due', 'invoiced') and pm.voided_at is null and coalesce(pm.amount, 0) > 0
            order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id loop
    v_rem := round(m.amount - least(m.amount, v_left), 2); v_left := greatest(v_left - m.amount, 0);
    if v_rem > 0.5 then return jsonb_build_object('amount', round(least(v_rem, v_bal), 2), 'balance', round(v_bal, 2), 'milestone', m.id, 'label', m.label); end if;
  end loop;
  return jsonb_build_object('amount', round(v_bal, 2), 'balance', round(v_bal, 2));
end $function$;
revoke all on function public._r486_due_now(uuid) from public, anon, authenticated;
grant execute on function public._r486_due_now(uuid) to service_role;
CREATE OR REPLACE FUNCTION public.payment_link_begin__pre0039(p_token uuid, p_ttl_minutes integer DEFAULT 4320)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  q public.quotes; open_row public.quote_payments; v_total numeric; v_super jsonb;
  v_id uuid; v_exp timestamptz; v_due jsonb;
begin
  select * into q from public.quotes where approval_token = p_token;
  if q.id is null or q.approval_token_revoked_at is not null
     or (q.approval_token_expires_at is not null and q.approval_token_expires_at <= now()) then
    return jsonb_build_object('action', 'invalid');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || q.id::text, 0));
  select * into q from public.quotes where id = q.id for update;
  -- r307-0486: paid = an advance was received. The link is for what is due now, only a settled quote answers paid
  if q.approval_status is null or q.approval_status not in ('approved', 'paid') then return jsonb_build_object('action', 'not_approved'); end if;
  begin v_total := round((q.pricing ->> 'total')::numeric, 2); exception when others then v_total := null; end;
  if v_total is null or v_total = 'NaN'::numeric or v_total <= 0 or v_total > 100000000 then
    return jsonb_build_object('action', 'nothing_due');
  end if;
  v_due := public._r486_due_now(q.id); v_total := (v_due ->> 'amount')::numeric;
  if v_total < 1 then return jsonb_build_object('action', case when q.approval_status = 'paid' then 'paid' else 'nothing_due' end); end if;

  select * into open_row from public.quote_payments
   where quote_id = q.id and provider = 'razorpay' and status = 'created' and simulated = false
   order by created_at desc limit 1;
  if open_row.id is not null then
    if open_row.provider_ref is null and open_row.created_at > now() - interval '2 minutes' then
      return jsonb_build_object('action', 'busy');          -- another request is creating it right now
    end if;
    if open_row.amount = v_total
       and coalesce(open_row.provider_ref, '') ~ '^plink_[A-Za-z0-9]+$'
       and coalesce(open_row.link_url, '') ~ '^https://rzp\.io/[A-Za-z0-9/_-]+$'
       and (open_row.link_expires_at is null or open_row.link_expires_at > now() + interval '15 minutes') then
      return jsonb_build_object('action', 'reuse', 'link_url', open_row.link_url, 'amount', v_total);
    end if;
  end if;

  -- supersede every other open link of this quote (stale amount / expired / stuck)
  with c as (
    update public.quote_payments set status = 'cancelled'
     where quote_id = q.id and status = 'created'
    returning provider, provider_ref
  )
  select coalesce(jsonb_agg(provider_ref) filter (where provider = 'razorpay'
                  and coalesce(provider_ref, '') ~ '^plink_[A-Za-z0-9]+$'), '[]'::jsonb)
    into v_super from c;

  v_exp := now() + make_interval(mins => greatest(20, least(coalesce(p_ttl_minutes, 4320), 43200)));
  if q.approval_token_expires_at is not null and q.approval_token_expires_at < v_exp then
    v_exp := greatest(q.approval_token_expires_at, now() + interval '20 minutes');
  end if;
  insert into public.quote_payments(quote_id, org_id, provider, amount, status, simulated, link_expires_at)
    values (q.id, q.org_id, 'razorpay', v_total, 'created', false, v_exp)
    returning id into v_id;
  return jsonb_build_object('action', 'create', 'payment_id', v_id, 'quote_id', q.id, 'org_id', q.org_id,
    'code', q.code, 'amount', v_total, 'balance', v_due -> 'balance', 'label', v_due ->> 'label', 'expire_by', floor(extract(epoch from v_exp))::bigint,
    'client', coalesce(q.client, '{}'::jsonb), 'supersede', v_super);
end $function$;
revoke all on function public.payment_link_begin__pre0039(uuid,integer) from public, anon, authenticated;
grant execute on function public.payment_link_begin__pre0039(uuid,integer) to service_role;
CREATE OR REPLACE FUNCTION public.razorpay_settle(p_quote uuid, p_link_ref text, p_payment_ref text, p_paid_paise bigint, p_event text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  q public.quotes; v_quote uuid := p_quote; v_map public.quote_payments; v_row uuid;
  v_exp bigint; v_reason text; v_due jsonb; v_amt numeric; v_n integer := 0; v_closed boolean;   -- r307-0486
  v_pay text := nullif(btrim(coalesce(p_payment_ref, '')), '');
  v_link text := nullif(btrim(coalesce(p_link_ref, '')), '');
begin
  if v_link is not null then
    select * into v_map from public.quote_payments
     where provider = 'razorpay' and provider_ref = v_link and link_url is not null /* a156 */ order by created_at desc limit 1;
    if v_map.id is not null then v_quote := v_map.quote_id; end if;
  end if;
  if v_quote is null then return jsonb_build_object('result', 'unmatched'); end if;

  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || v_quote::text, 0));
  select * into q from public.quotes where id = v_quote for update;
  if q.id is null then return jsonb_build_object('result', 'unmatched'); end if;
  if v_map.id is not null then select * into v_map from public.quote_payments where id = v_map.id; end if;   -- r307-0486: as it is now, under the lock

  -- at-least-once delivery: the same payment id is applied exactly once
  if v_pay is not null and (
       exists (select 1 from public.quote_payments where provider = 'razorpay' and provider_payment_ref = v_pay)
    or exists (select 1 from public.payment_reconciliation where provider = 'razorpay' and provider_payment_ref = v_pay)) then
    return jsonb_build_object('result', 'replay', 'quote_id', q.id, 'org_id', q.org_id);
  end if;

  -- r307-0486: the payment must match ITS link (an instalment or the balance), not the whole quote
  v_due := public._r486_due_now(q.id);
  if v_map.id is not null then v_row := v_map.id; v_amt := v_map.amount;
  else
    select id, amount into v_row, v_amt from public.quote_payments
     where quote_id = q.id and provider = 'razorpay' and status = 'created' and simulated = false
     order by created_at desc limit 1;
    if v_row is null then
      v_amt := case when p_paid_paise = round((v_due ->> 'balance')::numeric * 100) then (v_due ->> 'balance')::numeric else (v_due ->> 'amount')::numeric end;
    end if;
  end if;
  v_exp := round(v_amt * 100);
  if q.approval_status = 'paid' and (v_due ->> 'balance')::numeric <= 0 then v_reason := 'already_paid';
  -- without its own link row only the exact amount is booked: more would leave the rest out of the books
  elsif v_map.id is null and p_paid_paise is distinct from v_exp then v_reason := 'amount_mismatch';
  elsif v_map.id is not null and v_map.status is distinct from 'created' then v_reason := 'superseded_link';
  elsif p_paid_paise is null or v_exp is null or v_exp <= 0 or p_paid_paise < v_exp then v_reason := 'amount_mismatch';
  end if;

  if v_reason is null then
    begin
      if v_row is not null then
        update public.quote_payments set status = 'paid', paid_at = now(), provider_payment_ref = v_pay where id = v_row;
      else
        insert into public.quote_payments(quote_id, org_id, provider, amount, status, simulated, paid_at, provider_payment_ref)
          values (q.id, q.org_id, 'razorpay', round(v_exp / 100.0, 2), 'paid', false, now(), v_pay);
      end if;
    exception when check_violation then
      v_reason := 'overpayment';            -- 23514 from the 0003 overpayment guard
    end;
  end if;

  if v_reason is not null then
    insert into public.payment_reconciliation(org_id, quote_id, provider, provider_event, provider_link_ref,
                                              provider_payment_ref, amount_paise, expected_paise, reason)
      values (q.org_id, q.id, 'razorpay', left(p_event, 60), v_link, v_pay, p_paid_paise, v_exp, v_reason)
      on conflict do nothing;
    return jsonb_build_object('result', 'reconcile', 'reason', v_reason, 'quote_id', q.id, 'org_id', q.org_id);
  end if;

  -- the paid link wins; every other open link of the quote is cancelled
  update public.quote_payments set status = 'cancelled' where quote_id = q.id and status = 'created';
  update public.quotes set approval_status = 'paid', updated_at = now() where id = q.id;
  -- r307-0486: every instalment the money now covers is paid, the same step as a payment typed by the studio (record_payment)
  v_closed := public._r282_event_closed(q.id);
  if v_closed then perform set_config('helm.r282_pay', q.id::text, true); end if;
  begin v_n := public._pst_allocate(q.id);
  exception when others then v_n := 0; raise warning 'r307-0486: instalment cover skipped (%)', sqlstate;
  end;
  perform public._r435_paid(q.id);
  if v_closed then perform set_config('helm.r282_pay', '', true); end if;
  return jsonb_build_object('result', 'settled', 'quote_id', q.id, 'org_id', q.org_id, 'amount', v_amt, 'milestones_covered', v_n,
    'invoice_total', round(public.helm_invoice_total(q.id), 2), 'balance', coalesce((public._a49_close_blockers(q.id) ->> 'balance_owed')::numeric, 0));
end $function$;
revoke all on function public.razorpay_settle(uuid,text,text,bigint,text) from public, anon, authenticated;
grant execute on function public.razorpay_settle(uuid,text,text,bigint,text) to service_role;
create table if not exists public.hq_payment_reviews (
  id uuid primary key default gen_random_uuid(),
  provider text not null default 'razorpay',
  provider_payment_id text not null check (char_length(provider_payment_id) between 1 and 100),
  provider_subscription_id text check (char_length(provider_subscription_id) <= 100),
  studio_id uuid,
  studio_name text,
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  paid_on date,
  reason text not null default 'currency' check (char_length(reason) <= 60),
  status text not null default 'open' check (status in ('open', 'done')),
  created_at timestamptz not null default now(),
  done_at timestamptz, done_by uuid, done_note text check (char_length(done_note) <= 500)
);
create unique index if not exists hq_payment_reviews_payment_uq on public.hq_payment_reviews (provider, provider_payment_id);
create index if not exists hq_payment_reviews_open_idx on public.hq_payment_reviews (created_at) where status = 'open';
alter table public.hq_payment_reviews enable row level security;   -- no policy: only through the functions below
revoke all on table public.hq_payment_reviews from public, anon, authenticated;
grant select, insert, update on table public.hq_payment_reviews to service_role;
create or replace function public.hq_payment_review_add(p_provider_payment_id text, p_studio uuid, p_amount_minor bigint, p_currency text,
  p_paid_on date default null, p_provider_subscription_id text default null, p_reason text default 'currency')
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r307-0486: service role only (the subscription webhook). The same payment twice = one row. Nothing is booked or activated
declare v_id uuid; v_name text;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then raise exception 'not authorized' using errcode = '42501'; end if;
  select o.name into v_name from public.organizations o where o.id = p_studio;
  insert into public.hq_payment_reviews(provider_payment_id, provider_subscription_id, studio_id, studio_name, amount_minor, currency, paid_on, reason)
    values (btrim(p_provider_payment_id), nullif(btrim(coalesce(p_provider_subscription_id, '')), ''), p_studio, left(v_name, 200), p_amount_minor,
            upper(btrim(p_currency)), p_paid_on, left(coalesce(nullif(btrim(p_reason), ''), 'currency'), 60))
    on conflict (provider, provider_payment_id) do nothing returning id into v_id;
  if v_id is null then return jsonb_build_object('result', 'replay'); end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (null, null, 'hq.payment.needs_review', 'hq_payment_reviews', v_id::text,
            jsonb_build_object('studio', p_studio, 'provider_payment_id', btrim(p_provider_payment_id), 'amount_minor', p_amount_minor, 'currency', upper(btrim(p_currency))), null, now());
  return jsonb_build_object('result', 'recorded', 'id', v_id);
end $function$;
revoke all on function public.hq_payment_review_add(text, uuid, bigint, text, date, text, text) from public, anon, authenticated;
grant execute on function public.hq_payment_review_add(text, uuid, bigint, text, date, text, text) to service_role;
create or replace function public.hq_payment_review_done(p_id uuid, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r307-0486: HQ people with billing rights tick it off. The row stays
declare n integer; v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
begin
  perform public._hq27_require('billing.write', true);
  update public.hq_payment_reviews set status = 'done', done_at = now(), done_by = auth.uid(), done_note = v_note where id = p_id and status = 'open';
  get diagnostics n = row_count;
  if n = 0 then raise exception 'This payment is already handled.' using errcode = '22023'; end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'hq.payment.review_done', 'hq_payment_reviews', p_id::text,
            jsonb_build_object('note', v_note), null, now());
  return jsonb_build_object('result', 'done');
end $function$;
revoke all on function public.hq_payment_review_done(uuid, text) from public, anon;
grant execute on function public.hq_payment_review_done(uuid, text) to authenticated, service_role;
CREATE OR REPLACE FUNCTION public.hq_today_panel()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- r307-0486: subscription payments Helm could not book by itself (not in rupees)
  return jsonb_build_object('signups', v_sign, 'trials_3d', v_trials, 'deletions', v_del, 'today', v_today,
    'payment_reviews', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'org_id', x.studio_id, 'studio', x.studio_name, 'amount', x.amount_minor / 100.0,
        'currency', x.currency, 'paid_on', x.paid_on, 'ref', x.provider_payment_id) order by x.created_at), '[]'::jsonb)
      from (select r.* from public.hq_payment_reviews r where r.status = 'open' order by r.created_at limit 20) x));
end $function$;
revoke all on function public.hq_today_panel() from public, anon, authenticated;
grant execute on function public.hq_today_panel() to authenticated, service_role;
create or replace function public._r486_can_assign()
returns boolean language sql stable security definer set search_path = '' as $function$
  -- r307-0486: the same answer as the task functions use (_r385_can_assign). Callable, because a row rule runs it as the caller
  select public._r385_can_assign();
$function$;
revoke all on function public._r486_can_assign() from public, anon;
grant execute on function public._r486_can_assign() to authenticated, service_role;
drop policy if exists r486_tasks_ins on public.event_tasks;
create policy r486_tasks_ins on public.event_tasks as restrictive for insert to authenticated with check ((select public._r486_can_assign()));
drop policy if exists r486_tasks_upd on public.event_tasks;
create policy r486_tasks_upd on public.event_tasks as restrictive for update to authenticated
  using (true) with check ((select public._r486_can_assign()));   -- check only: the caller gets a clear refusal, not a silent nothing
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (486, '0486_r307_finish') on conflict (num) do nothing;
  end if;
end $$;
select 'R307: every function, trigger and rule is in place' as item, count(*) as functions,
       bool_and(coalesce((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.want, false)) and to_regclass('public.hq_payment_reviews') is not null
         and (select count(*) = 2 from pg_attribute c where c.attrelid = 'public.quote_consents'::regclass and c.attname in ('studio_terms', 'studio_terms_sha256') and not c.attisdropped)
         and (select count(*) = 2 from pg_trigger t where t.tgname in ('ac_r486_studio_name', 'ac_r486_person_name') and not t.tgisinternal)
         and (select count(*) = 2 from pg_policy o where o.polrelid = 'public.event_tasks'::regclass and o.polname in ('r486_tasks_ins', 'r486_tasks_upd')) as ok
  from (values
    ('_r21_event_money(uuid,uuid,boolean)', '65231bc204014537ed2ee3eab91a46ab 65c333291f0ee367aaf9eeb31b745af8', '65c333291f0ee367aaf9eeb31b745af8', true),
    ('_r372_cancelled_row(uuid,uuid)', '8c34ac6c3876930125454d1419d19052 c03bc64c63a2a698a5ce72d699722cf7', 'c03bc64c63a2a698a5ce72d699722cf7', true),
    ('_r387_event_pnl(uuid,uuid,jsonb)', '38a54ce3850efdba4092f320da5f0f59 31b2ed2a82752380a526a4bc3a4d1431', '31b2ed2a82752380a526a4bc3a4d1431', true),
    ('_r486_can_assign()', 'd9e33cc40cbd7a55836d4bf13ac3e28e', 'd9e33cc40cbd7a55836d4bf13ac3e28e', false),
    ('_r486_due_now(uuid)', '216c46b1d7ff4e1f59c8104f0e027c2f', '216c46b1d7ff4e1f59c8104f0e027c2f', false),
    ('_r486_export_area(text)', 'c761e8a9169090b55e061b22ad8e4a9d', 'c761e8a9169090b55e061b22ad8e4a9d', false),
    ('_r486_export_gate()', '53573577d1486da5375367b4660a7b74', '53573577d1486da5375367b4660a7b74', false),
    ('_r486_export_row(jsonb,jsonb)', '48cd2e2aae4aca5d77bdc500885c10d7', '48cd2e2aae4aca5d77bdc500885c10d7', false),
    ('_r486_export_sections()', 'bced20664bf991b62dea4c031ae4eda8', 'bced20664bf991b62dea4c031ae4eda8', false),
    ('_r486_phone_like(text,text)', 'aa52884be333a529604b9a95e6e9ae24', 'aa52884be333a529604b9a95e6e9ae24', false),
    ('_r486_private_field(text)', 'c71f03fe3ef4b864fe580153ef4f1b46', 'c71f03fe3ef4b864fe580153ef4f1b46', false),
    ('_r486_public_terms(uuid)', '79fcb904b498dafcf2a1cecaac4e3ce2', '79fcb904b498dafcf2a1cecaac4e3ce2', false),
    ('_r486_recovered(uuid,uuid)', '3611fb1fa78ad0f7e1aa7b6d91f6670d', '3611fb1fa78ad0f7e1aa7b6d91f6670d', false),
    ('_r486_studio_terms(uuid)', '4fdebe9403ffc325e204ff6bbabbca44', '4fdebe9403ffc325e204ff6bbabbca44', false),
    ('_r486_tg_person_name()', '291df3823adfccabf9a6d9c684e28f0c', '291df3823adfccabf9a6d9c684e28f0c', false),
    ('_r486_tg_studio_name()', 'bc3a546ebef8291e063667a1db4e7dd6', 'bc3a546ebef8291e063667a1db4e7dd6', false),
    ('_r486_web_address(text)', '72673e020b607767eab0d8d9a66ed1e9', '72673e020b607767eab0d8d9a66ed1e9', false),
    ('_vb_event_pnl__pre0372(uuid,uuid)', 'f7d93e72460fcb3902b13f362d15b16c bd42b0705334b2d01bb3a2884c9846d4', 'bd42b0705334b2d01bb3a2884c9846d4', true),
    ('event_money_cash(uuid)', 'f5c0905afba4e808e1d29f743f3c50f1 41aa14b8c3adb0ddea8e99e06f1f753b', '41aa14b8c3adb0ddea8e99e06f1f753b', true),
    ('event_money_header(uuid)', '8dc9826d71d0638b9c67c7e56de52940 75c8ccfd2719c251e38fc3a8922c2a45', '75c8ccfd2719c251e38fc3a8922c2a45', true),
    ('export_studio_section(uuid,text,text)', '96acfa68745e2b7627a14ad29df54bd4', '96acfa68745e2b7627a14ad29df54bd4', false),
    ('export_studio_start()', '58bf91d74bcaf633b62985b3d1b99ea2', '58bf91d74bcaf633b62985b3d1b99ea2', false),
    ('hq_payment_review_add(text,uuid,bigint,text,date,text,text)', '23b1b9327726401b963a6690a3d9b550', '23b1b9327726401b963a6690a3d9b550', false),
    ('hq_payment_review_done(uuid,text)', '1bc8d37e662e3ffc31be27bab4896d61', '1bc8d37e662e3ffc31be27bab4896d61', false),
    ('hq_today_panel()', 'a24f3f38a877510ab2fcc2943fc9c2de b60460cc0c1ba9847e86c5fcc573c019', 'b60460cc0c1ba9847e86c5fcc573c019', true),
    ('insights_event_costs(date,date)', '3df36297907df1c2386b3fbd48850128 303b7a894d6af3a3ae15a17347b73f2f', '303b7a894d6af3a3ae15a17347b73f2f', true),
    ('payment_link_begin__pre0039(uuid,integer)', '9096ea2ffb95293e68cc8bdc9f3a845a c28ff354628a3b403b1610b2c35e93e9', 'c28ff354628a3b403b1610b2c35e93e9', true),
    ('public_get_quote(uuid)', '175d82a4cf64c2200d0c6d6843dbb89a d8b844a1795c2dcccf9288dda78cc4e6', 'd8b844a1795c2dcccf9288dda78cc4e6', true),
    ('rating_averages(text)', '7904b6922d018b13c10ad41db793061f', '7904b6922d018b13c10ad41db793061f', false),
    ('razorpay_settle(uuid,text,text,bigint,text)', '91f037a384a8eb6881f656b2789157f9 fe5b35d50bd3b46f6dbe57abd83b595e', 'fe5b35d50bd3b46f6dbe57abd83b595e', true),
    ('studio_cost_breakdown(date,date)', 'caa4e8fdda3d9b006c1caae0b8aecf29 8e07920919b76484a9ddcc8d5b137e74', '8e07920919b76484a9ddcc8d5b137e74', true),
    ('studio_search(text,integer)', 'deaecbe60a3c2f533d8d0eebcc3de39d 07adbd0c530a33858cbef7cc0a5da774', '07adbd0c530a33858cbef7cc0a5da774', true),
    ('tg_consent_snapshot()', '3b1a05e767ab64e43dc620d49189e12b 5c7b309452109d022e207cf1a227d8f9', '5c7b309452109d022e207cf1a227d8f9', true)) v(f, ok, want, must);
commit;
