-- 0482_r305_stock.sql - R305 (16 Dec 2026): five stock problems found in the review of the live site.
-- Forward-only, additive, safe to run twice. ASCII only. No table, column or stored row is changed by running this file.
-- REQUIRES 0265 (open shifts), 0268 + 0374 (stock). event_end_date (0424) may or may not be there.
--
-- In plain words:
-- 1. Reserved stock is held until the LAST day: the stock dates (teardown until) or the last event day, not only the event date.
-- 2. When only a part of a reservation went out and came back on the event day, the rest stays held for the evening.
-- 3. A crew member who returns equipment in two trips gives the total so far. Until everything is back the line stays Given out,
--    so the office can finish it. A line the office already finished can not be changed from the crew link any more.
--    The office can finish lines that were stuck by the old rule.
-- 4. The plus and minus buttons on an item no longer send its cost to people who may not see costs.
-- 5. New: an open shift can be moved to another day with the event (asked first on the page).

do $$ begin
  if to_regprocedure('public._r374_win(uuid,uuid)') is null or to_regprocedure('public._r24_release(uuid,uuid,uuid,boolean)') is null then
    raise exception 'STOP 0482: apply 0268 and 0374 first (stock)'; end if;
  if to_regclass('public.open_shifts') is null then raise exception 'STOP 0482: apply 0265 first (open shifts)'; end if;
end $$;

-- ---- 1 + 2: release of reservations that are done ------------------------------------------------------------------------------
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

-- ---- 3: returns from the crew link ---------------------------------------------------------------------------------------------
-- a line nobody in the office has finished: Given out, or the old crew-link state (partial, not confirmed, nothing written off)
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

-- the crew link lists only lines that are still open (a line the office finished can not be changed there)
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

-- the office may finish a line the old crew link left as partial: exact text edits of the 0374 body (everything else stays)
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

-- ---- 4: plus / minus on an item never sends the cost to a person who may not see costs -----------------------------------------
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

-- ---- 5: move one open shift with the event -------------------------------------------------------------------------------------
-- p_from = the day the person saw; a shift somebody already moved is left alone. Claims and their tasks are never touched here.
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
