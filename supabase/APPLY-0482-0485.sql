-- APPLY-0482-0485 - R305 part 4 of 4, review fixes: stock, setup, website, chat. Paste the whole file and press Run. Safe to run twice.
-- Run the four parts in order. STAGING first, LIVE only when the release is approved.
-- It first checks that every function it replaces is the version that was tested. If not it stops and changes nothing.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
do $r305guard$
declare v_bad text; v_late text;
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public._a42_tg_crew_revoke_links()')) is distinct from 'c6c0236fd4010c9bb57a824ea1590143' then
    raise exception 'R305: run part 3 first. Nothing was changed.';
  end if;
  with v(f, ok, want, later, must) as (values
    ('_comms_queue_pay(uuid,text,text,boolean,uuid)', 'e6a74615174c414341f01ed20f6fc041 fbf9dccc8c96ae7f0ab92a837831122a', 'e6a74615174c414341f01ed20f6fc041', '', true),
    ('_demo_clear__pre0167(uuid)', '7fbf36088dbfb3e742926b38fb703792 fcb23b5c25cf72caefa9f61566c7e6cf', 'fcb23b5c25cf72caefa9f61566c7e6cf', '', true),
    ('_r24_release(uuid,uuid,uuid,boolean)', '4059c62269750d098240fc133f013c12 e3a25a327264d78b9acce0f5fe0688fc', '4059c62269750d098240fc133f013c12', '', true),
    ('_r305_link_like(text)', '34bffdb8db8da0b22e8fea5b6ee926b7', '34bffdb8db8da0b22e8fea5b6ee926b7', '', false),
    ('_r305_tg_login_email()', 'ca0d035828707ac2d0de2aaaabe3ea92', 'ca0d035828707ac2d0de2aaaabe3ea92', '', false),
    ('_r374_checkin(uuid,numeric,numeric,text,boolean,text,boolean,text,numeric)', '1c32a9e5c5391b5583021f24ddac8078 2748c14f6cd90fcf9addc67f0ee7a642', '2748c14f6cd90fcf9addc67f0ee7a642', '', true),
    ('_r482_open_line(text,uuid,numeric,numeric,numeric)', 'cf44ee05161addc4c8ec2e0344542d10', 'cf44ee05161addc4c8ec2e0344542d10', '', false),
    ('_r485_pay_moved(text,date,uuid)', 'e6d9d5dc096ecd8f69e3ab251d980e8a', 'e6d9d5dc096ecd8f69e3ab251d980e8a', '', false),
    ('_r485_strip_item(jsonb)', '92c7ae82d4b92af2077bfbd36c5335de', '92c7ae82d4b92af2077bfbd36c5335de', '', false),
    ('_r485_tg_chat_time()', 'fe194976646da643b77f0bfc3beaac69', 'fe194976646da643b77f0bfc3beaac69', '', false),
    ('_r58_strip_event_names(jsonb)', '3476e79e8c0e02eb99083717f6761f78 f8db22071e33e77fda0a10517b1e9009', 'f8db22071e33e77fda0a10517b1e9009', '', true),
    ('_resolve_tax(uuid,date,numeric)', '81ef443ae6e0bdc831118af1aa364f61 f4ba9a917468ccc252f618e3ff9d9036', 'f4ba9a917468ccc252f618e3ff9d9036', '', true),
    ('_sample_clone_into(uuid)', '1db3895931d91f913d7e344b94340c22 3dfcd2622b0d3f1d1b03051715c5f92b', '3dfcd2622b0d3f1d1b03051715c5f92b', '', true),
    ('_sub_record_payment(uuid,numeric,text,date,date,date,text,text,uuid,text,text,text,numeric)', '46aa0c1ffcae03ae5494eb48a06a64fa a0c0e26e303e7a5806b70f5b73b9854f', 'a0c0e26e303e7a5806b70f5b73b9854f', '', true),
    ('_tu185_adopt_used_samples(uuid)', 'bbb9dd0ae7a72092ec07caed548ec976 d58f6d07f3c895df59df1dc5c43e26ec', 'd58f6d07f3c895df59df1dc5c43e26ec', '', true),
    ('adjust_inventory_total(uuid,numeric)', '4abefbc3b05c7cc8ae9b5e5108a0f619 4fde6822f3dca50fa19ddb0b099df5ce', '4fde6822f3dca50fa19ddb0b099df5ce', '', true),
    ('clear_demo_data__pre0236()', '0a01a346c9d891f416a627bbcf15d56f 84080fad220f6ec454c380ef3b9d2503', '0a01a346c9d891f416a627bbcf15d56f', '', true),
    ('clear_sample_data__pre0236()', 'd2bc02052d4ca99263bf8ad6cd867c20 ef24d1badfc79b77c2f50a59b6f3e3ae', 'd2bc02052d4ca99263bf8ad6cd867c20', '', true),
    ('create_invitation(text,text)', '7b5fec015ed8a77826a0541149fa45f6 c93cce88bb3cfc7c2a79e41265e8eac5', '7b5fec015ed8a77826a0541149fa45f6', '', true),
    ('enquiry_reply_claim(integer)', '45346e5787f95a1caf63d966f9b177f1 c72c84dae8f261ee08d9d688674492ca', 'c72c84dae8f261ee08d9d688674492ca', '', true),
    ('event_site_rsvp_hide(uuid,boolean)', 'f3f9d70c831b50faad968339c564093f', 'f3f9d70c831b50faad968339c564093f', '', false),
    ('event_site_rsvp_list(uuid)', '2f16e1f56802ea249e0ac7eb900334f3 3c94b2b4df50ceeeadcb48eceae44266', '3c94b2b4df50ceeeadcb48eceae44266', '', true),
    ('get_item_rate_cards()', '586accc4bfa1a9504b7caf9fc9fd7bab 87db01260ef2a363ddab2de42af64328', '586accc4bfa1a9504b7caf9fc9fd7bab', '', true),
    ('my_studio_account()', '2e601b998c4933e497129e7d216476c0 62235fd17313c052b7865eaa99e8a059', '2e601b998c4933e497129e7d216476c0', '', true),
    ('my_subscription()', '48575231ffc18bf95ff2ee7b9c4df3cd 5db8644e91c83b37d42287b634c914a4', '5db8644e91c83b37d42287b634c914a4', '', true),
    ('open_shift_move(uuid,date,date)', '355102686bf027148f1b4a8586f0c072', '355102686bf027148f1b4a8586f0c072', '', false),
    ('photo_render_begin(uuid,integer,text,text,text,numeric)', '28c15eac465226547f029b85f85cb77e 54acd501ca213448b227343b28f906bc', '54acd501ca213448b227343b28f906bc', '', true),
    ('publish_event_site__pre0334(uuid,boolean)', '42dd7e176044ec7d41a768cee1f81c92 9d015f0342853a227838b3ad083250a0', '9d015f0342853a227838b3ad083250a0', '', true),
    ('reset_demo_data__pre0236()', '1aca093c626d2a905254bdc20feda66e 1d22bad4727f79d518462fb86efa4533', '1d22bad4727f79d518462fb86efa4533', '', true),
    ('wa_recipient_opted_out_for(text,uuid)', 'ce451dd144dbc078e89b7565c069584e', 'ce451dd144dbc078e89b7565c069584e', '', false),
    ('worker_checkin_equipment(uuid,uuid,numeric)', '30f33d5706ef751e8ac7807aafac8b21 ccc622722be51d96b2d00c2b277e7c95', 'ccc622722be51d96b2d00c2b277e7c95', '', true),
    ('worker_get_equipment(uuid)', 'a2346491ff1f62371f7da795f1d0c6e1 ff402ef6f6469ef3744401f34e9bef25', 'a2346491ff1f62371f7da795f1d0c6e1', '', true))
  select string_agg(v.f, ', ') filter (where ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is null and v.must) or ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is not null and position((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) in v.ok) = 0 and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is distinct from nullif(v.later, ''))),
         string_agg(v.f, ', ') filter (where v.later <> '' and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.later)
    into v_bad, v_late from v;
  if v_late is not null then raise exception 'R305 part 4 was already run and a later part is in place. Nothing to do, nothing was changed.'; end if;
  if v_bad is not null then raise exception 'R305 part 4 stopped, nothing was changed. These functions are not the tested version: %', v_bad; end if;
end $r305guard$;
do $$ begin
  if to_regprocedure('public._r374_win(uuid,uuid)') is null or to_regprocedure('public._r24_release(uuid,uuid,uuid,boolean)') is null then
    raise exception 'STOP 0482: apply 0268 and 0374 first (stock)'; end if;
  if to_regclass('public.open_shifts') is null then raise exception 'STOP 0482: apply 0265 first (open shifts)'; end if;
end $$;
create or replace function public._r24_release(p_quote uuid, p_org uuid, p_item uuid default null, p_include_today boolean default false)
returns integer language plpgsql security definer set search_path = '' as $function$
-- r24-stock-0268 + r305-0482: the last held day counts (stock dates, last event day); a part that came back never releases the rest
declare v_q record; v_today date; v_end date; v_day_come boolean; v_day_over boolean; v_n integer := 0;
begin
  select q.id, q.event_date, q.status, q.lifecycle_stage, (to_jsonb(q) ->> 'event_end_date')::date as end_date
    into v_q from public.quotes q where q.id = p_quote and q.org_id = p_org;
  if not found then return 0; end if;
  v_today := public._a198_org_today(p_org);
  v_end := greatest(v_q.event_date, v_q.end_date, (select w.teardown_to from public._r374_win(p_quote, p_org) w));   -- greatest() skips nulls
  if v_q.event_date is null then v_end := null; end if;
  v_day_come := v_q.status = 'cancelled' or v_q.lifecycle_stage = 'closed' or (v_q.event_date is not null and v_q.event_date <= v_today);
  v_day_over := v_q.status = 'cancelled' or v_q.lifecycle_stage = 'closed'
                or (v_end is not null and (v_end < v_today or (p_include_today and v_end <= v_today)));
  if not v_day_come then return 0; end if;
  with x as (
    select r.id,
           exists (select 1 from public.inventory_checkouts c where c.quote_id = r.quote_id and c.item_id = r.item_id
                     and c.org_id = p_org and c.status <> 'cancelled') as went_out,
           coalesce((select sum(c.qty_out) from public.inventory_checkouts c where c.quote_id = r.quote_id and c.item_id = r.item_id
                       and c.org_id = p_org and c.status <> 'cancelled'), 0)
             >= (select sum(r2.qty) from public.inventory_reservations r2 where r2.quote_id = r.quote_id and r2.item_id = r.item_id
                    and r2.org_id = p_org and r2.status in ('reserved', 'allocated')) as all_went
      from public.inventory_reservations r
     where r.quote_id = p_quote and r.org_id = p_org and (p_item is null or r.item_id = p_item)
       and r.status in ('reserved', 'allocated')
       and not exists (select 1 from public.inventory_checkouts c where c.quote_id = r.quote_id and c.item_id = r.item_id
                         and c.org_id = p_org and c.status = 'out')
     for update of r)
  update public.inventory_reservations r
     set status = 'returned',
         note = left(concat_ws(' | ', nullif(btrim(coalesce(r.note, '')), ''),
                  case when x.went_out then 'Back - released automatically' else 'Released - never taken out' end), 2000)
    from x
   where r.id = x.id and ((x.went_out and (x.all_went or v_day_over)) or (not x.went_out and r.status = 'reserved' and v_day_over));
  get diagnostics v_n = row_count;
  return v_n;
end $function$;
revoke all on function public._r24_release(uuid, uuid, uuid, boolean) from public, anon, authenticated;
create or replace function public._r482_open_line(p_status text, p_confirmed_by uuid, p_written_off numeric, p_damaged numeric, p_used numeric)
returns boolean language sql immutable set search_path = '' as $function$
  select coalesce(p_status = 'out' or (p_status = 'partial' and p_confirmed_by is null
     and coalesce(p_written_off, 0) = 0 and coalesce(p_damaged, 0) = 0 and coalesce(p_used, 0) = 0), false);
$function$;
revoke all on function public._r482_open_line(text, uuid, numeric, numeric, numeric) from public, anon, authenticated;
create or replace function public.worker_checkin_equipment(p_token uuid, p_id uuid, p_qty_in numeric)
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r305-0482: p_qty_in = the total back so far (a double press can not count twice). Less than everything keeps the line Given out.
-- r191-inventory-0374 (the 0073 body stays as worker_checkin_equipment__pre0374)
declare w public.work_tokens; v_row public.inventory_checkouts; v_digits text; v_qty numeric := coalesce(p_qty_in, 0);
begin
  w := public._work_token_live(p_token);
  select * into v_row from public.inventory_checkouts where id = p_id for update;
  if not found then raise exception 'checkout not found'; end if;
  if v_row.quote_id is distinct from w.quote_id then raise exception 'not your event' using errcode = '42501'; end if;
  v_digits := regexp_replace(coalesce(w.phone, ''), '[^0-9]', '', 'g');
  if not exists (select 1 from public.crew_members cm where cm.id = v_row.issued_to_id
                   and regexp_replace(coalesce(cm.phone, ''), '[^0-9]', '', 'g') = v_digits) then
    raise exception 'not your equipment' using errcode = '42501'; end if;
  if v_row.status = 'cancelled' then raise exception 'This check-out was cancelled - nothing to check in.'; end if;
  if v_qty < 0 then raise exception 'returned count cannot be negative'; end if;
  if v_qty > v_row.qty_out then raise exception 'returned count cannot exceed quantity issued'; end if;
  if v_row.status = 'returned' and v_qty = v_row.qty_out then   -- pressed twice: same answer
    return jsonb_build_object('ok', true, 'status', v_row.status, 'qty_in', v_row.qty_in, 'qty_out', v_row.qty_out); end if;
  if not public._r482_open_line(v_row.status, v_row.confirmed_by, v_row.written_off, v_row.qty_damaged, v_row.qty_used) then
    raise exception 'The office already finished this line. If more has turned up, tell the office.' using errcode = '22023'; end if;
  if v_qty < coalesce(v_row.qty_in, 0) then
    raise exception 'Already counted % back - enter the total returned (at least %).', v_row.qty_in, v_row.qty_in using errcode = '22023'; end if;
  update public.inventory_checkouts
     set qty_in = v_qty,
         returned_by = coalesce(nullif(btrim(w.name), ''), 'crew'),
         checked_in_at = case when v_qty >= qty_out then now() else checked_in_at end,
         status = case when v_qty >= qty_out then 'returned' else 'out' end
   where id = p_id
   returning * into v_row;
  return jsonb_build_object('ok', true, 'status', v_row.status, 'qty_in', v_row.qty_in, 'qty_out', v_row.qty_out);
end $function$;
revoke all on function public.worker_checkin_equipment(uuid, uuid, numeric) from public;
grant execute on function public.worker_checkin_equipment(uuid, uuid, numeric) to anon, authenticated, service_role;
create or replace function public.worker_get_equipment(p_token uuid)
returns jsonb language plpgsql security definer set search_path = 'public' as $function$
-- r305-0482
declare w public.work_tokens; items jsonb; digits text;
begin
  w := public._work_token_live(p_token);
  digits := regexp_replace(coalesce(w.phone,''),'[^0-9]','','g');
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'item', i.name, 'unit', i.unit,
           'qty_out', c.qty_out, 'qty_in', c.qty_in, 'status', c.status
         ) order by i.name), '[]'::jsonb) into items
    from public.inventory_checkouts c
    join public.inventory_items i on i.id = c.item_id
    join public.crew_members cm on cm.id = c.issued_to_id
   where c.quote_id = w.quote_id
     and public._r482_open_line(c.status, c.confirmed_by, c.written_off, c.qty_damaged, c.qty_used)
     and regexp_replace(coalesce(cm.phone,''),'[^0-9]','','g') = digits;
  return jsonb_build_object('equipment', items);
end; $function$;
revoke all on function public.worker_get_equipment(uuid) from public;
grant execute on function public.worker_get_equipment(uuid) to anon, authenticated, service_role;
do $$ declare v_def text := pg_get_functiondef('public._r374_checkin(uuid,numeric,numeric,text,boolean,text,boolean,text,numeric)'::regprocedure);
  v_new text;
  e_old1 text := 'if v_row.status <> ''out'' then raise exception ''Already marked back.''';
  e_new1 text := 'if not public._r482_open_line(v_row.status, v_row.confirmed_by, v_row.written_off, v_row.qty_damaged, v_row.qty_used) then /* r305-0482 */ raise exception ''Already marked back.''';
  e_old2 text := 'set qty_in = v_prior + v_ok + v_dmg, qty_damaged = coalesce(qty_damaged, 0) + v_dmg,
           written_off';
  e_new2 text := 'set status = ''out'', /* r305-0482: a stuck line is open again */ qty_in = v_prior + v_ok + v_dmg, qty_damaged = coalesce(qty_damaged, 0) + v_dmg,
           written_off';
begin
  if position('r305-0482' in v_def) > 0 then return; end if;
  if (length(v_def) - length(replace(v_def, e_old1, ''))) / length(e_old1) <> 1
     or (length(v_def) - length(replace(v_def, e_old2, ''))) / length(e_old2) <> 1 then
    raise exception 'STOP 0482: _r374_checkin is not the 0374 body - nothing was changed'; end if;
  v_new := replace(replace(v_def, e_old1, e_new1), e_old2, e_new2);
  execute v_new;
end $$;
create or replace function public.adjust_inventory_total(p_item_id uuid, p_delta numeric)
returns public.inventory_items language plpgsql security definer set search_path = 'public' as $function$
declare row public.inventory_items;
begin
  if not public.has_area('inventory','edit') then raise exception 'not allowed' using errcode='42501'; end if;
  update public.inventory_items
     set total_qty = greatest(0, coalesce(total_qty,0) + coalesce(p_delta,0))
   where id = p_item_id and org_id = public.current_org_id()
   returning * into row;
  if row.id is null then raise exception 'item not found'; end if;
  if not coalesce(public._r374_can_cost(public.current_org_id()), false) then row.unit_cost := null; end if;   -- r305-0482
  return row;
end; $function$;
revoke all on function public.adjust_inventory_total(uuid, numeric) from public, anon;
grant execute on function public.adjust_inventory_total(uuid, numeric) to authenticated, service_role;
create or replace function public.open_shift_move(p_shift uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $function$
-- r305-0482
declare v_org uuid := public.current_org_id(); s public.open_shifts; v_today date;
begin
  if auth.uid() is null or v_org is null or not public.has_area('staff', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  select * into s from public.open_shifts where id = p_shift and org_id = v_org for update;
  if s.id is null then raise exception 'shift not found' using errcode = 'P0002'; end if;
  if s.status not in ('open', 'filled') then raise exception 'Only an open or full shift can be moved.' using errcode = '22023'; end if;
  if s.shift_date is distinct from p_from then
    return jsonb_build_object('ok', false, 'code', 'changed', 'date', s.shift_date); end if;
  v_today := public._a198_org_today(v_org);
  if p_to is null or p_to < v_today or p_to > v_today + 365 then raise exception 'Pick a shift date from today up to a year ahead.' using errcode = '22023'; end if;
  update public.open_shifts set shift_date = p_to, updated_at = now() where id = s.id;
  return jsonb_build_object('ok', true, 'date', p_to);
end $function$;
revoke all on function public.open_shift_move(uuid, date, date) from public, anon;
grant execute on function public.open_shift_move(uuid, date, date) to authenticated, service_role;
CREATE OR REPLACE FUNCTION public._sample_clone_into(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- trial-data-0168 (wraps trial-sample-0167 / trial-sandbox-0166): clone, then the studio settings
declare r jsonb; m public.helm_trial_seed_manifest; s jsonb; v_terms jsonb; n integer := 0;
  v_lock text := coalesce(current_setting('helm.r397_plan_lock', true), '');
begin
  -- r305-0483: the sample holds one closed event, and a closed event refuses its floor plan - the lock rests only while the copy runs
  perform set_config('helm.r397_plan_lock', 'off', true);
  r := public._sample_clone_into__pre0168(p_org);
  perform set_config('helm.r397_plan_lock', v_lock, true);
  if coalesce((r ->> 'cloned')::boolean, false) is not true then return r; end if;
  select * into m from public.helm_trial_seed_manifest x where x.is_current;
  -- the published settings, a manifest without them (v1) uses the sample masters live settings
  s := coalesce(m.payload -> 'studio', public._sample_studio_settings(m.source_org), '{}'::jsonb);
  if p_org = m.source_org or exists (select 1 from public.organizations o where o.id = p_org and o.is_sample_master) then return r; end if;

  update public.organizations o
     set currency = coalesce(nullif(s ->> 'currency', ''), o.currency),
         timezone = coalesce(nullif(s ->> 'timezone', ''), o.timezone),
         country  = coalesce(nullif(s ->> 'country', ''), o.country)
   where o.id = p_org;

  v_terms := coalesce(s -> 'pricing', '{}'::jsonb);
  if jsonb_typeof(v_terms) = 'object' and v_terms <> '{}'::jsonb then
    insert into public.app_config(org_id, key, value) values (p_org, 'pricing', v_terms)
    on conflict (org_id, key) do update set value = public.app_config.value || excluded.value, updated_at = now();
  end if;

  -- every builder item type at the masters rates (the studio trigger already seeded the defaults)
  if to_regclass('public.item_rate_cards') is not null then
    insert into public.item_rate_cards(org_id, item_type, rates)
    select p_org, e.j ->> 'item_type', e.j -> 'rates'
      from jsonb_array_elements(coalesce(m.payload #> '{tables,item_rate_cards}', '[]'::jsonb)) e(j)
     where coalesce(e.j ->> 'item_type', '') <> '' and jsonb_typeof(e.j -> 'rates') = 'object'
    on conflict (org_id, item_type) do update set rates = excluded.rates;
    get diagnostics n = row_count;
  end if;

  return r || jsonb_build_object('studio_settings', jsonb_build_object(
    'currency', s ->> 'currency', 'timezone', s ->> 'timezone', 'payment_terms', v_terms <> '{}'::jsonb, 'rate_cards', n));
end $function$;
CREATE OR REPLACE FUNCTION public._tu185_adopt_used_samples(p_org uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- trial-upgrade-0185: own payments / a real OTP approval / refunds / uploads keep the event
-- r305-0483: + own vendor bills, vendor invoices, staff expense claims, attendance, confirmed wages, client payment claims, TDS, credits
-- and costs typed by a person (the sample has none of these)
declare n integer := 0;
begin
  if p_org is null then return 0; end if;
  update public.quotes q set is_demo = false
   where q.org_id = p_org and q.is_demo
     and (exists (select 1 from public.quote_payments p where p.quote_id = q.id and p.org_id = p_org
                   and not p.is_demo and p.status in ('paid', 'refunded'))
       or exists (select 1 from public.payment_milestones m where m.quote_id = q.id and m.org_id = p_org
                   and not m.is_demo and m.status = 'paid')
       or exists (select 1 from public.quote_consents c where c.quote_id = q.id and c.verified_via_otp)
       or exists (select 1 from public.event_refunds r where r.quote_id = q.id)
       or exists (select 1 from public.event_files f where f.quote_id = q.id)
       or exists (select 1 from public.event_media md where md.quote_id = q.id)
       or exists (select 1 from public.vendor_bills vb where vb.quote_id = q.id)
       or exists (select 1 from public.vendor_invoices vi where vi.quote_id = q.id)
       or exists (select 1 from public.expense_claims ec where ec.quote_id = q.id)
       or exists (select 1 from public.crew_wage_confirmations cw where cw.quote_id = q.id)
       or exists (select 1 from public.crew_checkins ck where ck.quote_id = q.id)
       or exists (select 1 from public.payment_claims pc where pc.quote_id = q.id)
       or exists (select 1 from public.client_tds td where td.quote_id = q.id)
       or exists (select 1 from public.money_credits mc where mc.quote_id = q.id)
       or exists (select 1 from public.event_costs co where co.quote_id = q.id and co.created_by is not null));   -- sample costs have no author
  get diagnostics n = row_count;
  return n;
end $function$;
CREATE OR REPLACE FUNCTION public.clear_demo_data__pre0236()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id(); r jsonb; v_adopt integer := 0;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.is_admin(), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if not public._is_trial_org(v_org) then v_adopt := public._tu185_adopt_used_samples(v_org); end if;   -- r305-0483: as delete_all_sample_data
  r := public._demo_clear(v_org);
  update public.organizations set trial_mode = 'own' where id = v_org;
  return r || jsonb_build_object('events_kept', v_adopt);
end $function$;
CREATE OR REPLACE FUNCTION public.clear_sample_data__pre0236()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- trial-sandbox-0166: removes ONLY this studios is_demo rows (0097 _demo_clear), own data is never touched
declare v_org uuid := public.current_org_id(); o public.organizations; r jsonb; v_adopt integer := 0;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.is_admin(), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  select * into o from public.organizations x where x.id = v_org for update;
  if o.id is null or o.is_sample_master then raise exception 'not authorized' using errcode = '42501'; end if;
  if o.trial_ends_at is null then
    raise exception 'only a trial studio (or one that started as a trial) has sample data to clear' using errcode = '22023'; end if;
  if not public._is_trial_org(v_org) then v_adopt := public._tu185_adopt_used_samples(v_org); end if;   -- r305-0483: as delete_all_sample_data
  r := public._demo_clear(v_org);
  update public.organizations set trial_mode = 'own' where id = v_org and trial_mode is distinct from 'own';
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    select auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'trial.sample_cleared',
           'organizations', v_org::text, jsonb_build_object('cleared', r, 'adopted', v_adopt), v_org, now();
  return jsonb_build_object('result', 'ok', 'cleared', r, 'kept_in_use', v_adopt);
end $function$;
CREATE OR REPLACE FUNCTION public.reset_demo_data__pre0236()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id(); c jsonb; s jsonb; v_adopt integer := 0;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.is_admin(), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if not public._is_trial_org(v_org) then v_adopt := public._tu185_adopt_used_samples(v_org); end if;   -- r305-0483: as delete_all_sample_data
  c := public._demo_clear(v_org);
  s := public._demo_seed_for(v_org);
  return jsonb_build_object('cleared', c, 'seeded', s, 'kept_in_use', v_adopt);
end $function$;
CREATE OR REPLACE FUNCTION public._demo_clear__pre0167(p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_q uuid[]; n_q int := 0; n_l int := 0; n_c int := 0; n_v int := 0; n_i int := 0; n_d int := 0; n_m int := 0;
  n_lay int := 0; n_ven int := 0; n_kept int := 0; k int;
begin
  if p_org is null then raise exception 'no studio' using errcode = '42501'; end if;
  select coalesce(array_agg(id), '{}') into v_q from public.quotes where org_id = p_org and is_demo;

  -- demo events: their own child rows go with them (they are part of the demo event).
  -- Money rows first (as the definer) so the 0029 delete guard sees no payments left.
  delete from public.quote_payments where org_id = p_org and quote_id = any(v_q);
  delete from public.payment_milestones where org_id = p_org and quote_id = any(v_q);
  delete from public.event_refunds where quote_id = any(v_q);
  delete from public.quote_consents where quote_id = any(v_q);
  -- a REAL lead linked to a demo event keeps its row, only the link is released
  update public.leads set quote_id = null where org_id = p_org and not is_demo and quote_id = any(v_q);
  delete from public.quotes where org_id = p_org and is_demo and id = any(v_q);
  get diagnostics n_q = row_count;
  delete from public.leads where org_id = p_org and is_demo and quote_id is null;   -- r305-0483: still linked = belongs to an event that stays
  get diagnostics n_l = row_count;
  -- r305-0483: the enquiry of an event that stays is the studios own too, else it would be shown as demo data for ever
  update public.leads set is_demo = false where org_id = p_org and is_demo and quote_id is not null;
  delete from public.layouts where org_id = p_org and is_demo;
  get diagnostics n_lay = row_count;

  -- demo master rows: delete only when NO remaining (real) row points at them, otherwise
  -- keep + deactivate so nothing real is cascaded away or loses its link
  delete from public.crew_members c where c.org_id = p_org and c.is_demo
     and not exists (select 1 from public.event_tasks t where t.crew_id = c.id)
     and not exists (select 1 from public.inventory_checkouts x where x.issued_to_id = c.id)
     -- r305-0483: attendance, wages, availability, shifts, run sheet, deliveries and task history (their sample-event rows are gone by now)
     and not exists (select 1 from public.crew_checkins k1 where k1.crew_id = c.id)
     and not exists (select 1 from public.crew_wage_confirmations k2 where k2.crew_id = c.id)
     and not exists (select 1 from public.crew_availability k3 where k3.crew_id = c.id)
     and not exists (select 1 from public.open_shift_claims k4 where k4.crew_id = c.id)
     and not exists (select 1 from public.run_sheet_items k5 where k5.owner_crew_id = c.id)
     and not exists (select 1 from public.delivery_commitments k6 where k6.crew_id = c.id)
     and not exists (select 1 from public.event_task_log k7 where k7.crew_id = c.id);
  get diagnostics n_c = row_count;
  update public.crew_members set active = false where org_id = p_org and is_demo and active;
  get diagnostics k = row_count; n_kept := n_kept + k;

  delete from public.vendors v where v.org_id = p_org and v.is_demo
     and not exists (select 1 from public.event_resources r where r.vendor_id = v.id)
     and not exists (select 1 from public.event_tasks t where t.vendor_id = v.id)
     -- r305-0483: bills, costs, invoices, requests, charges, deliveries and the run sheet
     and not exists (select 1 from public.vendor_bills k1 where k1.vendor_id = v.id)
     and not exists (select 1 from public.event_costs k2 where k2.vendor_id = v.id)
     and not exists (select 1 from public.vendor_invoices k3 where k3.vendor_id = v.id)
     and not exists (select 1 from public.vendor_requests k4 where k4.vendor_id = v.id)
     and not exists (select 1 from public.event_stock_requests k5 where k5.vendor_id = v.id)
     and not exists (select 1 from public.event_vendor_charges k6 where k6.vendor_id = v.id)
     and not exists (select 1 from public.delivery_commitments k7 where k7.vendor_id = v.id)
     and not exists (select 1 from public.run_sheet_items k8 where k8.owner_vendor_id = v.id);
  get diagnostics n_v = row_count;
  update public.vendors set active = false where org_id = p_org and is_demo and active;
  get diagnostics k = row_count; n_kept := n_kept + k;

  delete from public.inventory_items i where i.org_id = p_org and i.is_demo
     and not exists (select 1 from public.inventory_reservations r where r.item_id = i.id)
     and not exists (select 1 from public.inventory_checkouts x where x.item_id = i.id)
     and not exists (select 1 from public.inv_shortage_alerts a where a.item_id = i.id)
     and not exists (select 1 from public.event_resource_needs e where e.item_id = i.id)
     and not exists (select 1 from public.event_stock_requests s where s.item_id = i.id)
     and not exists (select 1 from public.inventory_layout_links l where l.item_id = i.id and l.removed_at is null);   -- r305-0483
  get diagnostics n_i = row_count;
  update public.inventory_items set active = false where org_id = p_org and is_demo and active;
  get diagnostics k = row_count; n_kept := n_kept + k;

  delete from public.menu_templates m where m.org_id = p_org and m.is_demo
     and not exists (select 1 from public.package_selections s where s.package_id = m.id);
  get diagnostics n_m = row_count;
  update public.menu_templates set active = false where org_id = p_org and is_demo and active;
  get diagnostics k = row_count; n_kept := n_kept + k;

  delete from public.dish_catalog x where x.org_id = p_org and x.is_demo
     and not exists (select 1 from public.event_menu_items e where e.dish_id = x.id);
  get diagnostics n_d = row_count;
  update public.dish_catalog set active = false where org_id = p_org and is_demo and active;
  get diagnostics k = row_count; n_kept := n_kept + k;

  -- venues are never deleted (0085): demo venues are switched off
  update public.venues set active = false where org_id = p_org and is_demo and active;
  get diagnostics n_ven = row_count;

  return jsonb_build_object('cleared', true, 'quotes', n_q, 'leads', n_l, 'staff', n_c, 'vendors', n_v, 'inventory', n_i,
    'packages', n_m, 'dishes', n_d, 'layouts', n_lay, 'venues_deactivated', n_ven, 'kept_in_use', n_kept);
end $function$;
CREATE OR REPLACE FUNCTION public.my_studio_account()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r59-0300 (0045 body + the money / contact fields only for the people who edit or pay)
declare v_org uuid := public.current_org_id(); r jsonb; v_edit boolean; v_money boolean;
begin
  if v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  begin perform public._studio_account_prefill(v_org); exception when others then null; end;   -- empty fields only
  select to_jsonb(a) into r from public.studio_account a where a.org_id = v_org;
  r := coalesce(r, jsonb_build_object('org_id', v_org));
  v_edit := coalesce(public.is_admin(), false) or coalesce(public.has_area('users', 'edit'), false);
  v_money := v_edit or coalesce(public.has_area('finance', 'view'), false);
  if not v_edit then
    r := r - 'primary_contact_phone' - 'secondary_contact_phone' - 'updated_by';
  end if;
  if not v_money then
    r := r - 'billing_address' - 'gstin' - 'legal_business_name' - 'primary_contact_email' - 'secondary_contact_email' - 'billing_contact_email'
           - 'pan' - 'tax_id' - 'tax_id_type' - 'payment_mandate_ref' - 'referred_by' - 'primary_contact_name' - 'secondary_contact_name';   -- r305-0483
  end if;
  return r || jsonb_build_object('can_edit', v_edit);
end $function$;
CREATE OR REPLACE FUNCTION public._resolve_tax(p_org uuid, p_paid_on date, p_amount numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.studio_account; b public.helm_billing_settings; v_country text; v_seller text; v_rate numeric;
  r record; o record; v_regime text; v_note text; v_comp jsonb := '[]'::jsonb; v_refund boolean := false; v_rc boolean := false;
  v_lut boolean; v_net numeric; v_tax numeric; v_half numeric; d date := coalesce(p_paid_on, public.studio_today(p_org));
begin
  select * into a from public.studio_account where org_id = p_org;
  select * into b from public.helm_billing_settings where id;
  v_seller := coalesce(b.seller_country, 'IN');
  -- r305-0483: an empty billing country means the studios own country, and outside India its tax region
  select g.country, g.tax_region into o from public.organizations g where g.id = p_org;
  v_country := coalesce(a.country, o.country, v_seller);
  if v_country <> 'IN' then a.state := coalesce(nullif(btrim(a.state), ''), o.tax_region); end if;
  select t.rate into v_rate from public.tax_rules t
   where t.country = 'IN' and t.regime in ('IN_GST_INTER','IN_GST_INTRA') and t.active and t.region is null
     and t.effective_from <= d and (t.effective_to is null or t.effective_to >= d)
   order by (t.regime = 'IN_GST_INTER') desc, t.effective_from desc limit 1;
  v_rate := coalesce(v_rate, 18);
  if v_country = v_seller then
    if lower(btrim(coalesce(a.state, ''))) <> '' and lower(btrim(coalesce(a.state, ''))) = lower(btrim(coalesce(b.seller_state, ''))) then
      select coalesce((select t.rate from public.tax_rules t where t.country = 'IN' and t.regime = 'IN_GST_INTRA' and t.active and t.region is null
         and t.effective_from <= d and (t.effective_to is null or t.effective_to >= d) order by t.effective_from desc limit 1), v_rate) into v_rate;
      v_regime := 'IN_GST_INTRA';
      v_comp := jsonb_build_array(jsonb_build_object('name', 'CGST', 'rate', round(v_rate / 2, 2)), jsonb_build_object('name', 'SGST', 'rate', round(v_rate / 2, 2)));
    else
      v_regime := 'IN_GST_INTER';
      v_comp := jsonb_build_array(jsonb_build_object('name', 'IGST', 'rate', v_rate));
    end if;
  else
    select t.* into r from public.tax_rules t
     where t.country = v_country and t.regime in ('NO_TAX','LOCAL_REGISTERED') and t.active
       and (t.region is null or lower(t.region) = lower(coalesce(a.state, '')))
       and t.effective_from <= d and (t.effective_to is null or t.effective_to >= d)
     order by (t.region is not null) desc, (t.regime = 'NO_TAX') desc, t.effective_from desc limit 1;
    v_rc := coalesce(a.is_business, true) and a.tax_id is not null;
    if found and r.regime = 'NO_TAX' then
      v_regime := 'NO_TAX'; v_rate := 0; v_note := r.invoice_note;
    elsif found then
      v_regime := 'LOCAL_REGISTERED'; v_rate := r.rate; v_note := r.invoice_note; v_rc := false;
      v_comp := jsonb_build_array(jsonb_build_object('name', 'Tax (' || v_country || ')', 'rate', r.rate));
    else
      v_lut := b.lut_number is not null and (b.lut_valid_from is null or b.lut_valid_from <= d)
               and (b.lut_valid_to is null or b.lut_valid_to >= d);
      if v_lut then
        v_regime := case when v_rc then 'REVERSE_CHARGE' else 'EXPORT_LUT_ZERO' end; v_rate := 0;
        v_note := E'Supply meant for export under LUT without payment of IGST \u2014 LUT ' || b.lut_number;
      else
        v_regime := 'EXPORT_IGST_PAID'; v_refund := true;
        v_note := 'Export of services with payment of IGST (refund claimable)';
        v_comp := jsonb_build_array(jsonb_build_object('name', 'IGST', 'rate', v_rate));
      end if;
    end if;
    if v_rc then
      v_note := concat_ws('. ', v_note, E'Reverse charge \u2014 VAT to be accounted for by the recipient');
    end if;
  end if;
  if p_amount is not null then
    v_net := round(p_amount / (1 + v_rate / 100), 2); v_tax := round(p_amount, 2) - v_net;
    if v_regime = 'IN_GST_INTRA' then
      v_half := round(v_tax / 2, 2);
      v_comp := jsonb_build_array(jsonb_build_object('name', 'CGST', 'rate', round(v_rate / 2, 2), 'amount', v_half),
                                  jsonb_build_object('name', 'SGST', 'rate', round(v_rate / 2, 2), 'amount', v_tax - v_half));
    elsif jsonb_array_length(v_comp) = 1 then
      v_comp := jsonb_build_array(v_comp -> 0 || jsonb_build_object('amount', v_tax));
    end if;
  end if;
  return jsonb_build_object('regime', v_regime, 'rate', v_rate, 'components', v_comp, 'note', v_note,
    'refundable', v_refund, 'reverse_charge', v_rc, 'net', v_net, 'tax', v_tax,
    'place_of_supply', case when v_country = 'IN' then coalesce(nullif(btrim(a.state), ''), 'IN') else v_country end,
    'lut_number', case when v_regime in ('EXPORT_LUT_ZERO','REVERSE_CHARGE') then b.lut_number end);
end $function$;
CREATE OR REPLACE FUNCTION public._sub_record_payment(p_org uuid, p_amount numeric, p_currency text, p_paid_on date, p_period_start date, p_period_end date, p_method text, p_reference text, p_actor uuid, p_provider text, p_provider_payment_id text, p_provider_subscription_id text, p_fx_rate_to_inr numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid; v_seq bigint; b record; a public.studio_account; o public.organizations; v_plan text; tx jsonb;
  v_cur text := upper(coalesce(nullif(btrim(p_currency), ''), 'INR')); v_fx numeric; v_bc text; v_org_tax text;
begin
  select * into o from public.organizations where id = p_org;
  if not found then raise exception 'unknown studio' using errcode = '22023'; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 100000000 then raise exception 'amount must be more than 0' using errcode = '22023'; end if;
  if p_paid_on is null or p_paid_on > public.studio_today(p_org) + 1 or p_paid_on < date '2020-01-01' then
    raise exception 'paid on date is not valid' using errcode = '22023'; end if;
  if coalesce(p_method, '') not in ('upi','bank','cash','card','other') then raise exception 'method must be upi, bank, cash, card or other' using errcode = '22023'; end if;
  if p_period_start is not null and p_period_end is not null and p_period_end < p_period_start then
    raise exception 'period end is before period start' using errcode = '22023'; end if;
  if v_cur !~ '^[A-Z]{3}$' then raise exception 'currency must be a 3-letter ISO code' using errcode = '22023'; end if;
  if v_cur = 'INR' then v_fx := 1;
  elsif p_fx_rate_to_inr is null or p_fx_rate_to_inr <= 0 or p_fx_rate_to_inr > 100000 then
    raise exception 'an exchange rate to INR is required for % payments', v_cur using errcode = '22023';
  else v_fx := p_fx_rate_to_inr; end if;
  select * into b from public.helm_billing_settings where id;
  select * into a from public.studio_account where org_id = p_org;
  select p.code into v_plan from public.studio_subscriptions s join public.helm_plans p on p.id = s.plan_id where s.org_id = p_org;
  -- r305-0483: buyer country as in _resolve_tax. organizations.gst_number holds any kind of tax number (GSTIN, TRN, EIN)
  v_bc := coalesce(a.country, o.country, b.seller_country, 'IN');
  v_org_tax := nullif(btrim(coalesce(o.gst_number, '')), '');
  tx := public._resolve_tax(p_org, p_paid_on, p_amount);
  v_seq := nextval('public.helm_invoice_seq');
  insert into public.subscription_payments(org_id, amount, currency, paid_on, period_start, period_end, method, reference,
      recorded_by, invoice_seq, invoice_no, gst_rate, net_amount, gst_amount, seller, plan_code,
      provider, provider_payment_id, provider_subscription_id,
      tax_regime, tax_components, tax_note, tax_refundable, buyer, place_of_supply, fx_rate_to_inr, inr_equivalent)
    values (p_org, round(p_amount, 2), v_cur, p_paid_on, p_period_start, p_period_end,
      p_method, nullif(left(btrim(coalesce(p_reference, '')), 120), ''), p_actor, v_seq,
      coalesce(b.invoice_prefix, 'HELM-') || lpad(v_seq::text, 6, '0'), (tx ->> 'rate')::numeric, (tx ->> 'net')::numeric, (tx ->> 'tax')::numeric,
      jsonb_build_object('legal_name', b.legal_name, 'gstin', b.gstin, 'address', b.address, 'state', b.seller_state,
                         'country', coalesce(b.seller_country, 'IN'), 'lut_number', tx ->> 'lut_number'),
      v_plan, p_provider, p_provider_payment_id, p_provider_subscription_id,
      tx ->> 'regime', tx -> 'components', tx ->> 'note', coalesce((tx ->> 'refundable')::boolean, false),
      jsonb_build_object('org_id', o.id, 'legal_name', coalesce(a.legal_business_name, o.name), 'name', o.name,
        'country', v_bc, 'state', case when v_bc = 'IN' then a.state else coalesce(nullif(btrim(a.state), ''), o.tax_region) end,
        'tax_id_type', coalesce(a.tax_id_type, case
          when a.tax_id is null and coalesce(case when v_bc = 'IN' then a.gstin end, v_org_tax) is not null then
            case v_bc when 'IN' then 'IN_GSTIN' when 'AE' then 'AE_TRN' when 'US' then 'US_EIN' else 'OTHER' end end),
        'tax_id', coalesce(a.tax_id, case when v_bc = 'IN' then a.gstin end, v_org_tax),
        'gstin', case when v_bc = 'IN' then coalesce(a.gstin, v_org_tax) end,
        'is_business', coalesce(a.is_business, true), 'address', coalesce(a.billing_address, o.location),
        'email', coalesce(a.billing_contact_email, o.business_email), 'reverse_charge', coalesce((tx ->> 'reverse_charge')::boolean, false)),
      tx ->> 'place_of_supply', v_fx, round(round(p_amount, 2) * v_fx, 2))
    returning id into v_id;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.my_subscription()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id(); s public.studio_subscriptions; r jsonb; v_price jsonb;
begin
  if v_org is null then return null; end if;
  select * into s from public.studio_subscriptions where org_id = v_org;
  r := jsonb_build_object('status', s.status, 'read_only', coalesce(s.status = 'suspended', false));
  if coalesce(public.user_role(), '') <> 'admin' then return r; end if;
  -- r305-0483: the price in the currency Helm bills this studio in, as on the checkout page (none set = the plan list price)
  select public._checkout_plan_price(hp.code, public._checkout_currency(v_org)) into v_price from public.helm_plans hp where hp.id = s.plan_id;
  if v_price ->> 'monthly' is null then v_price := null; end if;
  return r || jsonb_build_object(
    'plan', (select jsonb_build_object('code', hp.code, 'name', hp.name, 
                 'price_monthly', coalesce((v_price ->> 'monthly')::numeric, hp.price_monthly), 'currency', coalesce(v_price ->> 'currency', hp.currency))
               from public.helm_plans hp where hp.id = s.plan_id),
    'trial_ends_at', s.trial_ends_at, 'current_period_start', s.current_period_start, 'current_period_end', s.current_period_end,
    'payments', coalesce((select jsonb_agg(jsonb_build_object('id', sp.id, 'invoice_no', sp.invoice_no, 'paid_on', sp.paid_on,
          'amount', sp.amount, 'currency', sp.currency, 'period_start', sp.period_start, 'period_end', sp.period_end,
          'method', sp.method, 'voided', sp.voided_at is not null) order by sp.paid_on desc, sp.recorded_at desc)
        from public.subscription_payments sp where sp.org_id = v_org), '[]'::jsonb));
end $function$;
revoke all on function public._sample_clone_into(uuid) from public, anon, authenticated;
grant execute on function public._sample_clone_into(uuid) to service_role;
revoke all on function public._tu185_adopt_used_samples(uuid) from public, anon, authenticated;
grant execute on function public._tu185_adopt_used_samples(uuid) to service_role;
revoke all on function public.clear_demo_data__pre0236() from public, anon, authenticated;
grant execute on function public.clear_demo_data__pre0236() to service_role;
revoke all on function public.clear_sample_data__pre0236() from public, anon, authenticated;
grant execute on function public.clear_sample_data__pre0236() to service_role;
revoke all on function public.reset_demo_data__pre0236() from public, anon, authenticated;
grant execute on function public.reset_demo_data__pre0236() to service_role;
revoke all on function public._demo_clear__pre0167(uuid) from public, anon, authenticated;
grant execute on function public._demo_clear__pre0167(uuid) to service_role;
revoke all on function public.my_studio_account() from public, anon;
grant execute on function public.my_studio_account() to authenticated, service_role;
revoke all on function public._resolve_tax(uuid, date, numeric) from public, anon, authenticated;
grant execute on function public._resolve_tax(uuid, date, numeric) to service_role;
revoke all on function public._sub_record_payment(uuid, numeric, text, date, date, date, text, text, uuid, text, text, text, numeric) from public, anon, authenticated;
grant execute on function public._sub_record_payment(uuid, numeric, text, date, date, date, text, text, uuid, text, text, text, numeric) to service_role;
revoke all on function public.my_subscription() from public, anon;
grant execute on function public.my_subscription() to authenticated, service_role;
create or replace function public._r305_tg_login_email()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r305-0484: a failure here never blocks the e-mail change itself
begin
  if new.email is not null and btrim(new.email) <> '' and new.email is distinct from old.email then
    begin
      update public.profiles set email = new.email where id = new.id and email is distinct from new.email;
    exception when others then
      raise warning 'r305: profiles.email not updated (%)', sqlstate;
    end;
  end if;
  return null;
end $$;
do $$ declare r text; begin
  execute 'revoke all on function public._r305_tg_login_email() from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public._r305_tg_login_email() from %I', r);
    end if;
  end loop;
  execute 'create or replace trigger zz_r305_login_email after update of email on auth.users for each row execute function public._r305_tg_login_email()';
end $$;
create or replace function public.publish_event_site__pre0334(p_id uuid, p_publish boolean default true)
returns public.event_sites language plpgsql security definer set search_path = 'public' as $$
-- r305-0484: the name-based link is made on the FIRST publish only
declare v_org uuid := current_org_id(); v_row public.event_sites; v_base text; v_slug text; v_try int := 0;
begin
  if v_org is null then raise exception 'no organization in context'; end if;
  if not has_area('quotes','edit') then raise exception 'not permitted'; end if;
  select * into v_row from public.event_sites where id = p_id and org_id = v_org;
  if not found then raise exception 'invitation site not found'; end if;
  if not p_publish then
    update public.event_sites set status='unpublished', updated_at=now()
     where id=p_id and org_id=v_org returning * into v_row; return v_row;
  end if;
  v_base := lower(coalesce(nullif(trim(v_row.title),''), v_row.data->>'names', 'invitation'));
  v_base := trim(both '-' from regexp_replace(v_base, '[^a-z0-9]+', '-', 'g'));
  v_base := left(v_base, 40);
  if coalesce(v_base,'') = '' then v_base := 'invitation'; end if;
  if v_row.slug is null or (v_row.published_at is null and v_row.slug not like v_base || '-%') then
    loop
      v_slug := v_base || '-' || substr(replace(gen_random_uuid()::text,'-',''), 1, 16);
      exit when not exists (select 1 from public.event_sites where slug=v_slug and id<>p_id);
      v_try := v_try + 1; exit when v_try > 6;
    end loop;
  else v_slug := v_row.slug; end if;
  update public.event_sites
     set slug=v_slug, status='published', published_at=coalesce(published_at,now()), updated_at=now()
   where id=p_id and org_id=v_org returning * into v_row;
  return v_row;
end $$;
alter table public.event_site_rsvps add column if not exists hidden_at timestamptz;
alter table public.event_site_rsvps add column if not exists hidden_by uuid;
comment on column public.event_site_rsvps.hidden_at is 'r305-0484: set = the studio left this reply out of the count (the reply is kept)';
create or replace function public.event_site_rsvp_hide(p_id uuid, p_hidden boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- r305-0484: own studio, quotes edit - the same rule as editing the invitation. Never deletes a reply.
declare v_org uuid := public.current_org_id(); v_id uuid;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'edit') then raise exception 'not permitted' using errcode = '42501'; end if;
  update public.event_site_rsvps x
     set hidden_at = case when coalesce(p_hidden, true) then coalesce(x.hidden_at, now()) end,
         hidden_by = case when coalesce(p_hidden, true) then coalesce(x.hidden_by, auth.uid()) end
   where x.id = p_id and x.org_id = v_org returning x.id into v_id;
  if v_id is null then raise exception 'reply not found' using errcode = 'P0002'; end if;
  return jsonb_build_object('id', v_id, 'hidden', coalesce(p_hidden, true));
end $$;
do $$ declare r text; begin
  execute 'revoke all on function public.event_site_rsvp_hide(uuid, boolean) from public';
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke all on function public.event_site_rsvp_hide(uuid, boolean) from anon';
  end if;
  foreach r in array array['authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('grant execute on function public.event_site_rsvp_hide(uuid, boolean) to %I', r);
    end if;
  end loop;
end $$;
create or replace function public.event_site_rsvp_list(p_site uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r34-invite-0284
-- r305-0484: + hidden per row and hidden_count; hidden replies are left out of every total
declare v_org uuid := public.current_org_id();
begin
  if v_org is null then raise exception 'no organization in context' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'view') then raise exception 'not permitted' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_sites s where s.id = p_site and s.org_id = v_org) then
    raise exception 'invitation site not found' using errcode = 'P0002'; end if;
  return (select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.guest_name, 'attending', r.attending,
               'guests', r.party_size, 'message', r.message, 'created_at', r.created_at, 'updated_at', r.updated_at,
               'hidden', r.hidden_at is not null)
             order by r.created_at desc)
        from (select * from public.event_site_rsvps y where y.site_id = p_site and y.org_id = v_org order by y.created_at desc limit 3000) r), '[]'::jsonb),
    'replies', count(*) filter (where x.hidden_at is null),
    'yes', count(*) filter (where x.hidden_at is null and x.attending = 'yes'),
    'maybe', count(*) filter (where x.hidden_at is null and x.attending = 'maybe'),
    'no', count(*) filter (where x.hidden_at is null and x.attending = 'no'),
    'guests_yes', coalesce(sum(x.party_size) filter (where x.hidden_at is null and x.attending = 'yes'), 0),
    'guests_maybe', coalesce(sum(x.party_size) filter (where x.hidden_at is null and x.attending = 'maybe'), 0),
    'hidden_count', count(*) filter (where x.hidden_at is not null))
    from public.event_site_rsvps x where x.site_id = p_site and x.org_id = v_org);
end $$;
create or replace function public.photo_render_begin(p_quote_id uuid, p_n integer, p_quality text, p_size text, p_model text, p_cost numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- trial-lockdown-0173: free trial check, then the original
-- r305-0484: p_cost from the caller is ignored (one studio could use up the Helm-wide limit). Same estimates as the
-- render-photo function, which still writes the real cost itself when the picture is ready
begin
  perform public._tl173_guard();
  return public.photo_render_begin__pre0173($1, $2, $3, $4, $5,
    case p_quality when 'low' then 0.02 when 'medium' then 0.07 else 0.25 end * greatest(coalesce(p_n, 1), 1));
end $$;
create or replace function public._r305_link_like(p_text text)
returns boolean language sql immutable set search_path = '' as $$
  -- r305-0484
  select coalesce(p_text, '') ~* '://|www\.|@|[^[:space:].]\.(com|net|org|info|biz|xyz|online|site|store|shop|app|dev|live|link|click|top|pro|club|vip|co|io|in|me|uk|us|ae|sg|ru|cn|tk|ml|ga|cf|gq|ly|cc|tv)($|[^a-z0-9])'
      or regexp_replace(coalesce(p_text, ''), '(^|[^a-z0-9])(dr|mr|mrs|ms|miss|smt|sri|shri|prof|md|mohd|er|adv|capt|col|maj|st)\.', '\1 ', 'gi') ~* '[^[:space:].]{2,}\.[a-z]{2,}'
$$;
do $$ declare r text; begin
  execute 'revoke all on function public._r305_link_like(text) from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public._r305_link_like(text) from %I', r);
    end if;
  end loop;
end $$;
do $$
declare v_def text; a text; b text; n int := 0; k int;
  v_pairs text[] := array[
    $a$replace(v_text, '{name}', coalesce(nullif(btrim(r.reply_name), ''), 'there'))$a$,
    $a$replace(v_text, '{name}', case when public._r305_link_like(r.reply_name) then 'there' else coalesce(nullif(btrim(r.reply_name), ''), 'there') end /* r305-0484 */)$a$,
    $a$'{event}', coalesce(nullif(btrim(r.event_type), ''), 'your event'))$a$,
    $a$'{event}', case when public._r305_link_like(r.event_type) then 'your event' else coalesce(nullif(btrim(r.event_type), ''), 'your event') end)$a$];
begin
  v_def := pg_get_functiondef('public.enquiry_reply_claim(integer)'::regprocedure);
  if position('r305-0484' in v_def) > 0 then return; end if;
  for k in 1..2 loop
    a := v_pairs[k * 2 - 1]; b := v_pairs[k * 2];
    if (length(v_def) - length(replace(v_def, a, ''))) = length(a) then v_def := replace(v_def, a, b); n := n + 1; end if;
  end loop;
  if n = 2 then execute v_def;
  else raise notice '0484: enquiry_reply_claim has an unexpected body - left unchanged (the sender itself also checks the name)'; end if;
end $$;
create or replace function public.create_invitation(p_email text, p_role text)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- audit-p2-0156: authorize before any address check (admin_first). The caps are 0155's (one set).
-- r305-0484: clients get no Helm login (owner, 10 Dec 2026). A trial keeps its own sentence (0329)
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not public.is_admin() then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if public._a42_is_operator_email(p_email) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if lower(btrim(coalesce(p_role, ''))) = 'client' and not (public._tl173_trial_locked(v_org) or public._trial_locked(v_org)) then
    raise exception 'Clients do not need a Helm login. Share the proposal or the client page link instead.' using errcode = '22023', hint = 'client_invite_off';
  end if;
  return public.create_invitation__pre0156(p_email, p_role);
end $$;
create or replace function public.get_item_rate_cards()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r305-0484: the client role can not read the rate card (the same rule as the table)
declare v_org uuid := public.current_org_id(); v_saved jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), '') = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(c.item_type, c.rates), '{}'::jsonb) into v_saved
    from public.item_rate_cards c where c.org_id = v_org;
  return jsonb_build_object(
    'rates',   public._a86_default_rates() || v_saved,
    'canEdit', public.has_area('item_pricing', 'edit'),
    'custom',  coalesce((select jsonb_agg(c.item_type order by c.item_type) from public.item_rate_cards c
                          where c.org_id = v_org and c.updated_by is not null), '[]'::jsonb));
end $$;
do $$ declare t text; begin
  foreach t in array array['event_files', 'design_stages'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
      execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on public.%I to service_role', t);
    end if;
  end loop;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (484, '0484_r305_public') on conflict (num) do nothing;
  end if;
end $$;
notify pgrst, 'reload schema';
create or replace function public._r485_pay_moved(p_key text, p_due date, p_org uuid)
 returns boolean
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
-- r305-0485
declare o public.comms_outbox; v_day date; v_stage text; v_txt text; v_n integer; v_seen boolean := false;
begin
  if p_due is null then return false; end if;
  select * into o from public.comms_outbox x where x.dedupe_key = p_key;
  if o.id is null then return false; end if;
  if o.payload ? 'due_date' then return (o.payload ->> 'due_date') is distinct from p_due::text; end if;
  -- a row from before 0485 has no due date. The message normally names it: the same date there = already reminded
  v_txt := coalesce(o.payload ->> 'text', '');
  if position(public._comms_date(p_due, p_org) in v_txt) > 0 then return false; end if;
  -- else work it out from the day it was queued
  begin
    select (o.created_at at time zone coalesce(g.timezone, 'Asia/Kolkata'))::date into v_day from public.organizations g where g.id = p_org;
  exception when others then v_day := o.created_at::date;
  end;
  v_day := coalesce(v_day, o.created_at::date);
  v_stage := coalesce(o.payload ->> 'stage', '');
  if v_stage = 'due' then return abs(p_due - v_day) > 1; end if;
  if v_stage ~ '^od[0-9]+$' then return p_due >= v_day + 1; end if;
  if v_stage = 'pre' then
    -- every "due in N days" counts: the payment name or the event name can hold one too
    for v_n in select (x.m)[1]::integer from regexp_matches(v_txt, 'due in ([0-9]{1,3}) day', 'g') x(m) loop
      v_seen := true;
      if abs(p_due - (v_day + v_n)) <= 1 then return false; end if;
    end loop;
    return v_seen or p_due > v_day + 31;
  end if;
  return false;
end $function$;
revoke all on function public._r485_pay_moved(text, date, uuid) from public, anon, authenticated;
grant execute on function public._r485_pay_moved(text, date, uuid) to service_role;
do $do$
declare d text; n text;
  a1 text := $q$else 'pay:' || m.id || ':' || p_stage || ':' || ch end;$q$;
  a2 text := $q$'stage', p_stage, 'manual', p_manual, 'studio', v_studio,$q$;
begin
  select pg_get_functiondef('public._comms_queue_pay(uuid,text,text,boolean,uuid)'::regprocedure) into d;
  if position('r305-0485' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a1, ''))) / length(a1) <> 1 or (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1 then
    raise exception '0485: _comms_queue_pay is not the expected version - nothing changed'; end if;
  n := replace(d, a1, a1 || $q$
    /* r305-0485: the due date was moved after this reminder went out - the new date gets its own */
    if not coalesce(p_manual, false) and public._r485_pay_moved(v_key, m.due_date, q.org_id) then
      v_key := v_key || ':' || to_char(m.due_date, 'YYYYMMDD'); end if;$q$);
  n := replace(n, a2, a2 || $q$ 'due_date', m.due_date::text,$q$);
  execute n;
end $do$;
create or replace function public.wa_recipient_opted_out_for(p_phone text, p_org uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  -- r305-0485: the same rule as the queue checks (no studio given = any STOP counts)
  select public._wa_opted_out(p_phone, p_org);
$function$;
revoke all on function public.wa_recipient_opted_out_for(text, uuid) from public, anon, authenticated;
grant execute on function public.wa_recipient_opted_out_for(text, uuid) to service_role;
create or replace function public._r485_tg_chat_time()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
-- r305-0485: chat_send and the server jobs (definer / service role) are not touched
begin
  if current_user in ('anon', 'authenticated') then
    new.created_at := now(); new.edited_at := null; new.reactions_changed_at := null;
  end if;
  return new;
end $function$;
revoke all on function public._r485_tg_chat_time() from public, anon, authenticated;
do $do$
begin
  if not exists (select 1 from pg_trigger t where t.tgrelid = 'public.chat_messages'::regclass and t.tgname = 'chat_messages_r485_time_bi') then
    create trigger chat_messages_r485_time_bi before insert on public.chat_messages for each row execute function public._r485_tg_chat_time();
  end if;
end $do$;
create or replace function public._r485_strip_item(e jsonb)
 returns jsonb
 language plpgsql
 stable
 set search_path to ''
as $function$
-- r305-0485
declare d jsonb := e -> 'detail'; k text := coalesce(e ->> 'kind', ''); v_day text; v_txt text;
begin
  e := e - 'event_code' - 'event_title';
  if jsonb_typeof(d) is distinct from 'object' then return e; end if;
  d := d - 'event_code' - 'event_title';
  if k like 'pkg%' then d := d - 'code'; end if;                       -- there it is the event code
  if k = 'invite_passcode_tries' and d ? 'label' then                  -- the invitation title names the couple
    d := jsonb_set(d, '{label}', to_jsonb(coalesce(regexp_replace(d ->> 'label', ' ".*"', ''), ''))); end if;
  if k in ('event_reminder', 'event_restored', 'client_links_resumed') and d ? 'label'
     and not (jsonb_typeof(d -> 'notify') is not distinct from 'array' and coalesce((d -> 'notify') ? (auth.uid())::text, false)) then
    begin v_day := to_char((d ->> 'event_date')::date, 'DD Mon YYYY'); exception when others then v_day := null; end;
    v_txt := case when k = 'event_restored' then 'A cancelled event was restored.'
                    when k = 'client_links_resumed' then 'The links of an event work again.'
                    when v_day is not null then 'An event is coming up on ' || v_day || '.'
                    else 'There is an update on an event.' end;   -- vendor requests, deliveries and run sheets are event_reminder rows too
    d := jsonb_set(d, '{label}', to_jsonb(v_txt));
  end if;
  return jsonb_set(e, '{detail}', d);
end $function$;
revoke all on function public._r485_strip_item(jsonb) from public, anon, authenticated;
grant execute on function public._r485_strip_item(jsonb) to service_role;
create or replace function public._r58_strip_event_names(p jsonb)
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  -- r58-inbox-names-0299, r305-0485 (also inside detail)
  select case when p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p -> 'items') is distinct from 'array' then p
    else jsonb_set(p, '{items}', coalesce((select jsonb_agg(case when jsonb_typeof(x.e) = 'object' then public._r485_strip_item(x.e) else x.e end order by x.o)
                                             from jsonb_array_elements(p -> 'items') with ordinality x(e, o)), '[]'::jsonb)) end;
$function$;
revoke all on function public._r58_strip_event_names(jsonb) from public, anon, authenticated;
grant execute on function public._r58_strip_event_names(jsonb) to service_role;
select 'R305 part 4 of 4: every function is in place' as item, count(*) as functions, bool_and(coalesce((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.want, false)) as ok
  from (values
    ('_comms_queue_pay(uuid,text,text,boolean,uuid)', 'e6a74615174c414341f01ed20f6fc041 fbf9dccc8c96ae7f0ab92a837831122a', 'e6a74615174c414341f01ed20f6fc041', '', true),
    ('_demo_clear__pre0167(uuid)', '7fbf36088dbfb3e742926b38fb703792 fcb23b5c25cf72caefa9f61566c7e6cf', 'fcb23b5c25cf72caefa9f61566c7e6cf', '', true),
    ('_r24_release(uuid,uuid,uuid,boolean)', '4059c62269750d098240fc133f013c12 e3a25a327264d78b9acce0f5fe0688fc', '4059c62269750d098240fc133f013c12', '', true),
    ('_r305_link_like(text)', '34bffdb8db8da0b22e8fea5b6ee926b7', '34bffdb8db8da0b22e8fea5b6ee926b7', '', false),
    ('_r305_tg_login_email()', 'ca0d035828707ac2d0de2aaaabe3ea92', 'ca0d035828707ac2d0de2aaaabe3ea92', '', false),
    ('_r374_checkin(uuid,numeric,numeric,text,boolean,text,boolean,text,numeric)', '1c32a9e5c5391b5583021f24ddac8078 2748c14f6cd90fcf9addc67f0ee7a642', '2748c14f6cd90fcf9addc67f0ee7a642', '', true),
    ('_r482_open_line(text,uuid,numeric,numeric,numeric)', 'cf44ee05161addc4c8ec2e0344542d10', 'cf44ee05161addc4c8ec2e0344542d10', '', false),
    ('_r485_pay_moved(text,date,uuid)', 'e6d9d5dc096ecd8f69e3ab251d980e8a', 'e6d9d5dc096ecd8f69e3ab251d980e8a', '', false),
    ('_r485_strip_item(jsonb)', '92c7ae82d4b92af2077bfbd36c5335de', '92c7ae82d4b92af2077bfbd36c5335de', '', false),
    ('_r485_tg_chat_time()', 'fe194976646da643b77f0bfc3beaac69', 'fe194976646da643b77f0bfc3beaac69', '', false),
    ('_r58_strip_event_names(jsonb)', '3476e79e8c0e02eb99083717f6761f78 f8db22071e33e77fda0a10517b1e9009', 'f8db22071e33e77fda0a10517b1e9009', '', true),
    ('_resolve_tax(uuid,date,numeric)', '81ef443ae6e0bdc831118af1aa364f61 f4ba9a917468ccc252f618e3ff9d9036', 'f4ba9a917468ccc252f618e3ff9d9036', '', true),
    ('_sample_clone_into(uuid)', '1db3895931d91f913d7e344b94340c22 3dfcd2622b0d3f1d1b03051715c5f92b', '3dfcd2622b0d3f1d1b03051715c5f92b', '', true),
    ('_sub_record_payment(uuid,numeric,text,date,date,date,text,text,uuid,text,text,text,numeric)', '46aa0c1ffcae03ae5494eb48a06a64fa a0c0e26e303e7a5806b70f5b73b9854f', 'a0c0e26e303e7a5806b70f5b73b9854f', '', true),
    ('_tu185_adopt_used_samples(uuid)', 'bbb9dd0ae7a72092ec07caed548ec976 d58f6d07f3c895df59df1dc5c43e26ec', 'd58f6d07f3c895df59df1dc5c43e26ec', '', true),
    ('adjust_inventory_total(uuid,numeric)', '4abefbc3b05c7cc8ae9b5e5108a0f619 4fde6822f3dca50fa19ddb0b099df5ce', '4fde6822f3dca50fa19ddb0b099df5ce', '', true),
    ('clear_demo_data__pre0236()', '0a01a346c9d891f416a627bbcf15d56f 84080fad220f6ec454c380ef3b9d2503', '0a01a346c9d891f416a627bbcf15d56f', '', true),
    ('clear_sample_data__pre0236()', 'd2bc02052d4ca99263bf8ad6cd867c20 ef24d1badfc79b77c2f50a59b6f3e3ae', 'd2bc02052d4ca99263bf8ad6cd867c20', '', true),
    ('create_invitation(text,text)', '7b5fec015ed8a77826a0541149fa45f6 c93cce88bb3cfc7c2a79e41265e8eac5', '7b5fec015ed8a77826a0541149fa45f6', '', true),
    ('enquiry_reply_claim(integer)', '45346e5787f95a1caf63d966f9b177f1 c72c84dae8f261ee08d9d688674492ca', 'c72c84dae8f261ee08d9d688674492ca', '', true),
    ('event_site_rsvp_hide(uuid,boolean)', 'f3f9d70c831b50faad968339c564093f', 'f3f9d70c831b50faad968339c564093f', '', false),
    ('event_site_rsvp_list(uuid)', '2f16e1f56802ea249e0ac7eb900334f3 3c94b2b4df50ceeeadcb48eceae44266', '3c94b2b4df50ceeeadcb48eceae44266', '', true),
    ('get_item_rate_cards()', '586accc4bfa1a9504b7caf9fc9fd7bab 87db01260ef2a363ddab2de42af64328', '586accc4bfa1a9504b7caf9fc9fd7bab', '', true),
    ('my_studio_account()', '2e601b998c4933e497129e7d216476c0 62235fd17313c052b7865eaa99e8a059', '2e601b998c4933e497129e7d216476c0', '', true),
    ('my_subscription()', '48575231ffc18bf95ff2ee7b9c4df3cd 5db8644e91c83b37d42287b634c914a4', '5db8644e91c83b37d42287b634c914a4', '', true),
    ('open_shift_move(uuid,date,date)', '355102686bf027148f1b4a8586f0c072', '355102686bf027148f1b4a8586f0c072', '', false),
    ('photo_render_begin(uuid,integer,text,text,text,numeric)', '28c15eac465226547f029b85f85cb77e 54acd501ca213448b227343b28f906bc', '54acd501ca213448b227343b28f906bc', '', true),
    ('publish_event_site__pre0334(uuid,boolean)', '42dd7e176044ec7d41a768cee1f81c92 9d015f0342853a227838b3ad083250a0', '9d015f0342853a227838b3ad083250a0', '', true),
    ('reset_demo_data__pre0236()', '1aca093c626d2a905254bdc20feda66e 1d22bad4727f79d518462fb86efa4533', '1d22bad4727f79d518462fb86efa4533', '', true),
    ('wa_recipient_opted_out_for(text,uuid)', 'ce451dd144dbc078e89b7565c069584e', 'ce451dd144dbc078e89b7565c069584e', '', false),
    ('worker_checkin_equipment(uuid,uuid,numeric)', '30f33d5706ef751e8ac7807aafac8b21 ccc622722be51d96b2d00c2b277e7c95', 'ccc622722be51d96b2d00c2b277e7c95', '', true),
    ('worker_get_equipment(uuid)', 'a2346491ff1f62371f7da795f1d0c6e1 ff402ef6f6469ef3744401f34e9bef25', 'a2346491ff1f62371f7da795f1d0c6e1', '', true)) v(f, ok, want, later, must);
commit;
