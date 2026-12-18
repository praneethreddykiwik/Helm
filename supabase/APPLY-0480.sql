-- APPLY-0480 - R305 part 2 of 4, review fixes: money. Paste the whole file and press Run. Safe to run twice.
-- Run the four parts in order. STAGING first, LIVE only when the release is approved.
-- It first checks that every function it replaces is the version that was tested. If not it stops and changes nothing.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
do $r305guard$
declare v_bad text; v_late text;
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public._a198_stage_blockers(uuid,text)')) is distinct from '163fec79387fba41717ab8b94b70c3bb' then
    raise exception 'R305: run part 1 first. Nothing was changed.';
  end if;
  with v(f, ok, want, later, must) as (values
    ('_a46_tg_money_freeze()', '299072a8c623dd45b968787c3eeda716 c5694157f37bce81de853fd91766a60b', '299072a8c623dd45b968787c3eeda716', '', true),
    ('_a49_close_blockers(uuid)', '102f17ef776be5628bc989de65626bb2 f8b7386c7890884d78308e6b223db568', '102f17ef776be5628bc989de65626bb2', '', true),
    ('_a49_close_blockers__pre0372(uuid)', '0c69d28c68f418f38dd547922b10d254 b5456cf7b418b440df36d28c5c0470bc', 'b5456cf7b418b440df36d28c5c0470bc', '', true),
    ('_pkg_paid(uuid)', 'd95dd57191dcc0ea672c4cd18fc76d43 e18620ac5e14104adc088035143359db', 'd95dd57191dcc0ea672c4cd18fc76d43', '', true),
    ('_pst_allocate(uuid)', '0e9fbec64b066869102653f1593fdada 6090a85bf50121e28821f145d7455786', '6090a85bf50121e28821f145d7455786', '', true),
    ('_pst_allocate__pre0372(uuid)', '00540be14654026d12e4d0d760f84671 5efed5f4a9430d45d2842dbdd5b67dcf', '5efed5f4a9430d45d2842dbdd5b67dcf', '', true),
    ('_r21_cost_lines(uuid,uuid)', 'c0bd938043d3ad1f7613e6f970fdd7ee f9be824245baf2a787f60cab2c332aa2', 'c0bd938043d3ad1f7613e6f970fdd7ee', '', true),
    ('_r21_event_money(uuid,uuid,boolean)', '5b7c12f90384896799e825153a266f8d 65231bc204014537ed2ee3eab91a46ab', '65231bc204014537ed2ee3eab91a46ab', '', true),
    ('_r22_close_checks(uuid,uuid)', '922470d7aaafb74454a417aff0bb8ab0 ca5f6ca8326d7760fa335353f47a5515', 'ca5f6ca8326d7760fa335353f47a5515', '', true),
    ('_r282_tg_cr_approval()', 'd55678cd65c76c6d670d816d772a51ee e163b6c83f5216953d27a3f2113f8138', 'd55678cd65c76c6d670d816d772a51ee', '', true),
    ('_r372_cancelled_row(uuid,uuid)', '608bbb6f3986f2170daa0e85f68a047b 8c34ac6c3876930125454d1419d19052', '8c34ac6c3876930125454d1419d19052', '', true),
    ('_r372_cfg(uuid)', '9e6aed13cb1b56475439e6577a982d47 a43a3594a94877a697f5dc001e23d601 a6bcc928846d01f1e99f82774fe47dc2', 'a43a3594a94877a697f5dc001e23d601', '', true),
    ('_r387_event_pnl(uuid,uuid,jsonb)', '38a54ce3850efdba4092f320da5f0f59 40a8f34f9951a0f0db601e8a379dc658', '38a54ce3850efdba4092f320da5f0f59', '', true),
    ('_r404_reverse(uuid,text,text,uuid)', 'c01c7040f7d86eb3938803cd6beab387 d25c8d434983c51da0b1ffd15349ca61', 'c01c7040f7d86eb3938803cd6beab387', '', true),
    ('_r404_room(uuid)', '326307b67b7cae1a505a952be4cf0b4e 7423e2b28ca8c32b9fbdf7b5dc0d10b2', '7423e2b28ca8c32b9fbdf7b5dc0d10b2', '', true),
    ('_r443_left(uuid)', '90772731cb61fbdeb29fcfc37521a326 e97c7435c34162d6d9a9c58a0f8248ef', 'e97c7435c34162d6d9a9c58a0f8248ef', '', true),
    ('_r480_cancelled_money(jsonb,uuid,uuid)', '9ddda1c97a1de0fdd7833d3da7f4ed56', '9ddda1c97a1de0fdd7833d3da7f4ed56', '', false),
    ('_r480_keep(uuid)', 'cc5639feb7f75fe16ca93ea7a2eede33', 'cc5639feb7f75fe16ca93ea7a2eede33', '', false),
    ('_r480_lost_advances(jsonb,uuid,uuid)', '3dd719d146e2778f8b9a580ebd055394', '3dd719d146e2778f8b9a580ebd055394', '', false),
    ('_r480_paid_net(uuid)', 'a426a564d3c31630696d525ff52fc0a7', 'a426a564d3c31630696d525ff52fc0a7', '', false),
    ('_r480_sched_paid(uuid)', '2484974248ca181e20c9fff836ed2019', '2484974248ca181e20c9fff836ed2019', '', false),
    ('_r480_settled(uuid)', '8dcda8488889ee75d69a3280d282401b', '8dcda8488889ee75d69a3280d282401b', '', false),
    ('_r480_tg_keep()', '5ef1cf75ce756ecd2460506d5ad12266', '5ef1cf75ce756ecd2460506d5ad12266', '', false),
    ('_r480_tg_refund_col()', '33ea7733345d27ef154cb198d1531c7c', '33ea7733345d27ef154cb198d1531c7c', '', false),
    ('_vb_event_pnl__pre0246(uuid,uuid)', '38ff7f132f016c1dc1a2a39b63a4d70a b2664a62c2923148e7e35c32a10b2cbc', 'b2664a62c2923148e7e35c32a10b2cbc', '', true),
    ('_vb_event_pnl__pre0372(uuid,uuid)', '97d0b034dbe8a2359368cd289a2c41bb f7d93e72460fcb3902b13f362d15b16c', 'f7d93e72460fcb3902b13f362d15b16c', '', true),
    ('_vr256_row__pre0447(vendor_requests)', '41c911d1bf4a96a072cf24c9a52adcd7 a878de2ad5a75fc54c90a13fa8e4774a', '41c911d1bf4a96a072cf24c9a52adcd7', '', true),
    ('dashboard_due_today()', '9f01d49fd3267460b3fb5f8e96b039a1 ffbc4c105c1ea88d4540c711281f195d', 'ffbc4c105c1ea88d4540c711281f195d', '', true),
    ('dashboard_money_for(integer,text)', '36e246711d0b2794ddf29520d68f9f8b 8fd1253a8e5b32ea8a9d538d42acd35b', '8fd1253a8e5b32ea8a9d538d42acd35b', '', true),
    ('enforce_no_overpayment()', '1182539830f1cb2523e17c480949ebeb 981ac6568223c76574f21e9b9dc91392', '981ac6568223c76574f21e9b9dc91392', '', true),
    ('enforce_no_overpayment_ms()', '8fd0a471952dbded1e3d77c4e69577a3 ffc5e111349422aec8b6876a79994fc7', '8fd0a471952dbded1e3d77c4e69577a3', '', true),
    ('event_money_cash(uuid)', '6f3a5bb35688f575f6a063add8e099c7 f5c0905afba4e808e1d29f743f3c50f1', 'f5c0905afba4e808e1d29f743f3c50f1', '', true),
    ('event_money_header(uuid)', '8dc9826d71d0638b9c67c7e56de52940 eb4afaf24ac70b9eb76df9c227322c65', '8dc9826d71d0638b9c67c7e56de52940', '', true),
    ('insights_event_costs(date,date)', '3df36297907df1c2386b3fbd48850128 6592b45edf29c0de3437b88e242b170a', '3df36297907df1c2386b3fbd48850128', '', true),
    ('insights_events(date,date)', '4f5c5957a285e4ad0d8b1b6bd2b01a27 5060c6ff9a9b5218ab2ff51b9ae7ffb9', '4f5c5957a285e4ad0d8b1b6bd2b01a27', '', true),
    ('insights_overview(date,date,text)', '1de66f9cdd31f9161394bb04bed57b13 c54625d79fa137e2af20558ea409ee8e', 'c54625d79fa137e2af20558ea409ee8e', '', true),
    ('milestone_undo_paid(uuid,text,text)', '6f1d563a8d43c82fdf38708511a038f1 f4a3d36c0a20f618b5ad928e7b8d910f', '6f1d563a8d43c82fdf38708511a038f1', '', true),
    ('payment_schedule_for_quote(uuid)', '3cd30c3ae2a2cf65f714423a7b9aa3b3 5f4c2badd25f5babdf6d4e9b57bdb72f', '5f4c2badd25f5babdf6d4e9b57bdb72f', '', true),
    ('public_payment_schedule(uuid)', '0b5ac9a991ed223d7a6e6c35ba717a77 0b722938ecdf30ef7b56134cc0d42eb1', '0b5ac9a991ed223d7a6e6c35ba717a77', '', true),
    ('public_quote_paid_status__pre0260(uuid)', 'afd2af2b9bb0ec72854fd55ee5522500 d3593d70b45534c34732a98d5cf33988', 'd3593d70b45534c34732a98d5cf33988', '', true),
    ('settle_milestone__pre0282(uuid,text,text)', '2ba8493881f9e147e06b493543549a81 ee5d7fe555bbcf485111ca8ed805af9d', '2ba8493881f9e147e06b493543549a81', '', true),
    ('vendor_bill_pay(uuid,numeric,numeric,text,date,text,text,text)', '326d8e020d3c784a722751d4e34433a0 b4823c38ffed6821193c62988439f441', 'b4823c38ffed6821193c62988439f441', '', true),
    ('vendor_invoice_review(uuid,text,text,jsonb)', '1a0cb640942156933707c0a778924c2d b1f2522161405c1e4acfada00af88338', 'b1f2522161405c1e4acfada00af88338', '', true))
  select string_agg(v.f, ', ') filter (where ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is null and v.must) or ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is not null and position((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) in v.ok) = 0 and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is distinct from nullif(v.later, ''))),
         string_agg(v.f, ', ') filter (where v.later <> '' and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.later)
    into v_bad, v_late from v;
  if v_late is not null then raise exception 'R305 part 2 was already run and a later part is in place. Nothing to do, nothing was changed.'; end if;
  if v_bad is not null then raise exception 'R305 part 2 stopped, nothing was changed. These functions are not the tested version: %', v_bad; end if;
end $r305guard$;
do $$ begin
  if to_regprocedure('public._r457_recovery_due(uuid)') is null or to_regclass('public.money_credits') is null
     or to_regprocedure('public._r387_event_pnl(uuid,uuid,jsonb)') is null or to_regprocedure('public._r373_converted(uuid)') is null
     or to_regprocedure('public._r447_gst(uuid)') is null then
    raise exception 'STOP 0480: apply the migrations up to 0457 first - nothing was changed'; end if;
end $$;
alter table public.event_refunds add column if not exists settles_overpaid numeric not null default 0;
comment on column public.event_refunds.settles_overpaid is 'R305: part of this refund that gave back money paid over the (lowered) price. Set by Helm only.';
create or replace function public._r480_settled(p_quote uuid)
returns numeric language plpgsql stable security definer set search_path = '' as $fn$
-- r305-0480
declare v_ref numeric; v_noted numeric; v_over numeric;
begin
  select coalesce(sum(r.amount), 0), coalesce(sum(r.settles_overpaid), 0) into v_ref, v_noted from public.event_refunds r
   where r.quote_id = p_quote and coalesce(r.kind, 'refund') = 'refund' and r.status = 'processed' and r.voided_at is null;
  if v_ref <= 0 then return 0; end if;
  v_over := public.helm_total_paid(p_quote, null, null) + coalesce(public._r372_tds(p_quote), 0) - public.helm_invoice_total(p_quote);
  if v_over <= 0.5 then v_over := 0; end if;
  return round(least(v_ref, greatest(v_noted, v_over)), 2);
end $fn$;
revoke all on function public._r480_settled(uuid) from public, anon, authenticated;
create or replace function public._r480_paid_net(p_quote uuid)
returns numeric language sql stable security definer set search_path = '' as $fn$
  -- r305-0480
  select public.helm_total_paid(p_quote, null, null) - public._r480_settled(p_quote);
$fn$;
revoke all on function public._r480_paid_net(uuid) from public, anon, authenticated;
create or replace function public._r480_sched_paid(p_quote uuid)
returns numeric language plpgsql stable security definer set search_path = '' as $fn$
-- r305-0480
declare v_net numeric := public._r480_paid_net(p_quote); v_set numeric := public._r480_settled(p_quote); v_plan numeric;
begin
  if v_set <= 0.005 then return v_net; end if;
  select coalesce(sum(pm.amount), 0) into v_plan from public.payment_milestones pm
   where pm.quote_id = p_quote and pm.status <> 'waived' and pm.voided_at is null;
  return v_net + least(v_set, greatest(v_plan - public.helm_invoice_total(p_quote), 0));
end $fn$;
revoke all on function public._r480_sched_paid(uuid) from public, anon, authenticated;
create or replace function public._r480_keep(p_quote uuid)
returns void language plpgsql security definer set search_path = '' as $fn$
-- r305-0480
declare v_need numeric; r record; v_take numeric;
begin
  if not exists (select 1 from public.event_refunds x where x.quote_id = p_quote and x.kind = 'refund' and x.status = 'processed') then return; end if;
  if public._r282_event_closed(p_quote) or public._r404_frozen(p_quote) then return; end if;
  v_need := public._r480_settled(p_quote) - coalesce((select sum(x.settles_overpaid) from public.event_refunds x
              where x.quote_id = p_quote and x.kind = 'refund' and x.status = 'processed' and x.voided_at is null), 0);
  if v_need <= 0.005 then return; end if;
  for r in select x.id, x.amount - x.settles_overpaid as spare from public.event_refunds x
            where x.quote_id = p_quote and x.kind = 'refund' and x.status = 'processed' and x.voided_at is null and x.amount > x.settles_overpaid
            order by x.created_at, x.id loop
    exit when v_need <= 0.005;
    v_take := least(r.spare, v_need); v_need := v_need - v_take;
    update public.event_refunds set settles_overpaid = settles_overpaid + v_take where id = r.id;
  end loop;
end $fn$;
revoke all on function public._r480_keep(uuid) from public, anon, authenticated;
create or replace function public._r480_tg_keep()
returns trigger language plpgsql security definer set search_path = '' as $fn$
-- r305-0480: the bill changed (before and after) or a refund was paid out
begin
  if tg_table_name = 'quotes' then perform public._r480_keep(new.id); else perform public._r480_keep(new.quote_id); end if;
  return new;
end $fn$;
revoke all on function public._r480_tg_keep() from public, anon, authenticated;
create or replace function public._r480_tg_refund_col()
returns trigger language plpgsql set search_path = '' as $fn$
-- r305-0480
begin
  if current_user::text in ('anon', 'authenticated') then
    new.settles_overpaid := case when tg_op = 'UPDATE' then old.settles_overpaid else 0 end;
  end if;
  return new;
end $fn$;
revoke all on function public._r480_tg_refund_col() from public, anon, authenticated;
drop trigger if exists ac_r480_refund_col on public.event_refunds;
create trigger ac_r480_refund_col before insert or update on public.event_refunds for each row execute function public._r480_tg_refund_col();
drop trigger if exists zzzz_r480_keep on public.event_refunds;
create trigger zzzz_r480_keep after update of status on public.event_refunds for each row
  when (new.status = 'processed' and old.status is distinct from new.status and new.kind = 'refund') execute function public._r480_tg_keep();
drop trigger if exists zzzz_r480_keep_before on public.change_requests;
create trigger zzzz_r480_keep_before before update of status on public.change_requests for each row
  when (new.status = 'approved' and old.status is distinct from new.status) execute function public._r480_tg_keep();
drop trigger if exists zzzz_r480_keep_after on public.change_requests;
create trigger zzzz_r480_keep_after after update of status on public.change_requests for each row
  when (new.status = 'approved' and old.status is distinct from new.status) execute function public._r480_tg_keep();
drop trigger if exists zzzz_r480_keep_before on public.quotes;
create trigger zzzz_r480_keep_before before update of pricing on public.quotes for each row
  when (new.pricing is distinct from old.pricing) execute function public._r480_tg_keep();
drop trigger if exists zzzz_r480_keep_after on public.quotes;
create trigger zzzz_r480_keep_after after update of pricing on public.quotes for each row
  when (new.pricing is distinct from old.pricing) execute function public._r480_tg_keep();
create or replace function public._vb_event_pnl__pre0246(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- vendor-bills-0124 (0142: change-order tax split, 0146 aud1017: loose vendor spend counted once + refunds)
declare
  q record; v_base numeric; v_chg_rev numeric; v_chg_cost numeric; v_tax numeric; v_rev numeric;
  v_vendor numeric; v_other numeric; v_staff numeric; v_net numeric; v_billed numeric; v_bill_paid numeric;
  v_loose_bills numeric; v_loose_lines numeric; v_refunds numeric;
begin
  select x.id, x.code, x.title, x.event_date, x.pricing, coalesce(nullif(upper(btrim(x.currency)), ''), 'INR') as cur
    into q from public.quotes x where x.id = p_quote and x.org_id = p_org;
  if not found then return null; end if;
  v_base := case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric else 0 end;
  select coalesce(sum(c.price_delta), 0), coalesce(sum(c.cost_delta), 0) into v_chg_rev, v_chg_cost
    from public.change_requests c where c.quote_id = p_quote and c.org_id = p_org and c.status = 'approved';
  v_tax := coalesce(public._r101_quote_tax(q.pricing, v_base), 0);
  -- 0142: an approved change orders price_delta is what the client pays (incl. tax, as the
  -- overpay cap / booklet / Settlement use it). Split its tax at the quotes own rate so profit
  -- is on ex-tax revenue and the tax collected is complete.
  if v_tax > 0 and v_base - v_tax > 0 and v_chg_rev <> 0 then
    v_tax := v_tax + round(v_chg_rev * (v_tax / (v_base - v_tax)) / (1 + v_tax / (v_base - v_tax)), 2);
  end if;
  v_rev := v_base + v_chg_rev - v_tax;
  -- vendors: one source per active booking (its bills if any, else its cost line, else its cost)
  select coalesce(sum(case
           when exists (select 1 from public.vendor_bills vb where vb.booking_id = b.id and vb.org_id = p_org and vb.status <> 'void')
             then (select sum(vb.amount) from public.vendor_bills vb where vb.booking_id = b.id and vb.org_id = p_org and vb.status <> 'void')
           when exists (select 1 from public.event_costs k where k.booking_id = b.id and k.org_id = p_org and k.quote_id = p_quote)
             then (select sum(coalesce(k.actual, k.estimated)) from public.event_costs k where k.booking_id = b.id and k.org_id = p_org and k.quote_id = p_quote)
           else coalesce(b.cost, 0) end), 0)
    into v_vendor
    from public.event_resources b where b.quote_id = p_quote and b.org_id = p_org and b.status <> 'cancelled';
  -- 0146: spend not tied to an active booking has ONE source - the larger of the loose bills and
  -- the loose vendor cost lines (they usually record the same spend twice), never both.
  v_loose_bills := coalesce((select sum(vb.amount) from public.vendor_bills vb
     where vb.quote_id = p_quote and vb.org_id = p_org and vb.status <> 'void'
       and not exists (select 1 from public.event_resources b where b.id = vb.booking_id and b.status <> 'cancelled')), 0);
  v_loose_lines := coalesce((select sum(coalesce(k.actual, k.estimated)) from public.event_costs k
     where k.quote_id = p_quote and k.org_id = p_org and k.kind = 'vendor'
       and not exists (select 1 from public.event_resources b where b.id = k.booking_id and b.status <> 'cancelled')), 0);
  v_vendor := v_vendor + greatest(v_loose_bills, v_loose_lines);
  -- logistics / other: non-vendor cost lines (not tied to a booking) + approved change cost
  v_other := coalesce((select sum(coalesce(k.actual, k.estimated)) from public.event_costs k
     where k.quote_id = p_quote and k.org_id = p_org and k.kind <> 'vendor'
       and not exists (select 1 from public.event_resources b where b.id = k.booking_id and b.status <> 'cancelled')), 0) + v_chg_cost;
  v_staff := coalesce((select sum(x.amount) from public.expense_claims x where x.quote_id = p_quote and x.org_id = p_org and x.status = 'paid'), 0);
  -- 0146: processed refunds to the client are money given back
  v_refunds := coalesce((select sum(r.amount) from public.event_refunds r
     where r.quote_id = p_quote and r.org_id = p_org and coalesce(r.kind, 'refund') = 'refund' and r.status = 'processed'), 0)
               - public._r480_settled(p_quote);   -- r305-0480: the part that only gave back an overpayment is already in the lower price
  v_net := v_rev - v_vendor - v_other - v_staff - v_refunds;
  select coalesce(sum(vb.amount), 0) into v_billed from public.vendor_bills vb where vb.quote_id = p_quote and vb.org_id = p_org and vb.status <> 'void';
  select coalesce(sum(p.amount), 0) into v_bill_paid from public.vendor_payouts p join public.vendor_bills vb on vb.id = p.bill_id
    where vb.quote_id = p_quote and vb.org_id = p_org and vb.status <> 'void';
  return jsonb_build_object('quote_id', q.id, 'code', q.code, 'title', q.title, 'date', q.event_date, 'currency', q.cur,
    'revenue', v_rev, 'tax', v_tax, 'vendors', v_vendor, 'other', v_other, 'staff', v_staff, 'refunds', v_refunds, 'net_profit', v_net,
    'margin_pct', case when v_rev <> 0 then round(v_net / v_rev * 100) end,
    'bills_total', v_billed, 'bills_paid', v_bill_paid, 'bills_due', v_billed - v_bill_paid);
end $function$;
create or replace function public._r404_room(p_quote uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- r239-money-0404 + r305-0480
  select round(public.helm_invoice_total(p_quote) - public._r480_paid_net(p_quote) - coalesce(public._r372_tds(p_quote), 0), 2);
$function$;
create or replace function public.enforce_no_overpayment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_base numeric; v_total numeric; v_paid numeric;
begin
  if new.status is distinct from 'paid' then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || new.quote_id::text, 0));
  perform 1 from public.quotes where id = new.quote_id for update;
  select coalesce((pricing->>'total')::numeric, 0) into v_base from public.quotes where id = new.quote_id;
  if v_base is null or v_base <= 0 then return new; end if;     -- unpriced quote: unchanged behaviour
  v_total := public.helm_invoice_total(new.quote_id);             -- quote + approved changes
  v_paid := public.helm_total_paid(new.quote_id, new.id, null) - public._r480_settled(new.quote_id);   -- r305-0480
  if (v_paid + new.amount) > v_total + 0.5 then
    raise exception 'payment of % exceeds the outstanding balance (already paid %, invoice total %)',
      new.amount, v_paid, v_total using errcode = '23514';
  end if;
  return new;
end $function$;
create or replace function public.enforce_no_overpayment_ms()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- helm-0125-ms-no-double-count
-- BEFORE (0110): already_paid = whole ledger (which already holds the receipt of this milestone
--   when record_payment wrote it first) + new.amount  -> the same money counted twice.
-- AFTER: already_paid = other PAID milestones of this quote, excluding this row (NEW.id,
--   and OLD.id on UPDATE), outstanding = invoice total - already_paid, this milestone must
--   fit in it. The ledger guard on quote_payments still caps the real money.
declare v_base numeric; v_total numeric; v_paid numeric; v_old uuid;
begin
  if new.status is distinct from 'paid' then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || new.quote_id::text, 0));
  perform 1 from public.quotes where id = new.quote_id for update;
  select coalesce((pricing->>'total')::numeric, 0) into v_base from public.quotes where id = new.quote_id;
  if v_base is null or v_base <= 0 then return new; end if;
  v_total := public.helm_invoice_total(new.quote_id) + public._r480_settled(new.quote_id);   -- r305-0480
  if tg_op = 'UPDATE' then v_old := old.id; end if;
  select coalesce(sum(coalesce(pm.amount, 0)), 0) into v_paid
    from public.payment_milestones pm
   where pm.quote_id = new.quote_id and pm.status = 'paid'
     and pm.id is distinct from new.id
     and pm.id is distinct from v_old;
  if (v_paid + coalesce(new.amount, 0)) > v_total + 0.5 then
    raise exception 'this payment of % exceeds the outstanding balance (already paid %, invoice total %)',
      coalesce(new.amount, 0), v_paid, v_total using errcode = '23514';
  end if;
  return new;
end $function$;
create or replace function public._a49_close_blockers__pre0372(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- 0110 body + manager-1019-0152: not_booked blocker + helm-0198-stages: event day over
declare v_total numeric; v_paid numeric; v_owed numeric; v_items jsonb; v_n int; v_status text; v_nb text;
        v_date date; v_org uuid; v_today date; v_early boolean := false; v_nodate boolean := false;
begin
  select coalesce(nullif(q.pricing ->> 'total', '')::numeric, 0), q.status, q.event_date, q.org_id
    into v_total, v_status, v_date, v_org
    from public.quotes q where q.id = p_quote;
  if coalesce(v_total, 0) > 0 then v_total := public.helm_invoice_total(p_quote); end if;
  v_paid := coalesce(public._r480_paid_net(p_quote), 0);   -- r305-0480
  v_owed := greatest(coalesce(v_total, 0) - v_paid, 0);
  if v_owed <= 0.5 then v_owed := 0; end if;
  select count(*), coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'item', coalesce(i.name, 'item'), 'qty', c.qty_out, 'issued_to', c.issued_to)
           order by c.checked_out_at), '[]'::jsonb)
    into v_n, v_items
    from public.inventory_checkouts c left join public.inventory_items i on i.id = c.item_id
   where c.quote_id = p_quote and c.status = 'out';
  -- 0152: a cancelled event may still be closed, anything else must be confirmed AND priced
  if coalesce(v_status, '') <> 'cancelled' then
    if coalesce(v_status, '') <> 'confirmed' then v_nb := 'unconfirmed';
    elsif coalesce(v_total, 0) <= 0 then v_nb := 'unpriced'; end if;
  end if;
  -- 0198: the event day must be over (a cancelled event is closed whenever it is settled)
  v_today := public._a198_org_today(v_org);
  if coalesce(v_status, '') <> 'cancelled' then
    if v_date is null then v_nodate := true;
    elsif v_date >= v_today then v_early := true; end if;
  end if;
  return jsonb_build_object('total', coalesce(v_total, 0), 'paid', v_paid, 'balance_owed', v_owed,
                            'open_checkouts', v_n, 'checkouts', v_items, 'not_booked', v_nb,
                            'event_date', v_date, 'studio_today', v_today,
                            'too_early', v_early, 'no_event_date', v_nodate,
                            'close_after', case when v_date is not null then public._a198_day(v_date) end,
                            'blocked', (v_owed > 0 or v_n > 0 or v_nb is not null or v_early or v_nodate));
end $function$;
create or replace function public._r404_reverse(p_payment uuid, p_reason text, p_key text, p_prefer_ms uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r239-money-0404: a NEW minus receipt linked to the original (never an edit of it) + the milestones it covered back to Due
declare v_org uuid := public.current_org_id(); v_reason text := btrim(coalesce(p_reason, '')); v_key text := public._r404_key(p_key);
  p public.quote_payments; q public.quotes; ex public.quote_payments; v_rno text; v_closed boolean; v_paid_after numeric; v_ref numeric;
  v_gap numeric; v_cover numeric; v_ms_paid numeric; v_mid uuid; v_n integer := 0; v_tries integer := 0; v_out jsonb;
begin
  if char_length(v_reason) < 5 or char_length(v_reason) > 500 then raise exception 'Give a reason of 5 to 500 characters.' using errcode = '22023'; end if;
  select * into p from public.quote_payments x where x.id = p_payment and x.org_id = v_org;
  if p.id is null then raise exception 'payment not found' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || p.quote_id::text, 0));
  select * into q from public.quotes x where x.id = p.quote_id and x.org_id = v_org for update;
  if v_key is not null then
    select * into ex from public.quote_payments x where x.quote_id = p.quote_id and x.idempotency_key = v_key limit 1;
    if ex.id is not null then
      return jsonb_build_object('reversed', true, 'receipt_no', ex.receipt_no, 'amount', ex.amount, 'payment', ex.reverses_payment_id, 'duplicate', true); end if;
  end if;
  select * into p from public.quote_payments x where x.id = p_payment for update;
  if p.reverses_payment_id is not null then raise exception 'A reversal can''t be reversed - record the payment again instead.' using errcode = '22023'; end if;
  if p.status is distinct from 'paid' or not (coalesce(p.amount, 0) > 0) then raise exception 'Only a paid receipt can be reversed.' using errcode = '22023'; end if;
  if p.method = 'credit' and p.provider = 'credit' then
    raise exception 'This receipt was paid from a credit on account - it can''t be reversed.' using errcode = '22023'; end if;
  if exists (select 1 from public.quote_payments x where x.reverses_payment_id = p.id) then
    raise exception 'This payment was already reversed.' using errcode = '22023'; end if;
  v_closed := public._r282_event_closed(p.quote_id);
  if (v_closed or public._r404_frozen(p.quote_id)) and not public.is_admin() then
    raise exception 'This event is closed or its money is frozen - only an admin can reverse a payment on it.' using errcode = '42501'; end if;
  -- money given back can never be more than money received (the 0152 / 0156 refund rule)
  v_paid_after := public.helm_total_paid(p.quote_id, null, null) - p.amount;
  select coalesce(sum(r.amount), 0) into v_ref from public.event_refunds r
   where r.quote_id = p.quote_id and coalesce(r.kind, 'refund') = 'refund' and r.status in ('pending', 'approved', 'processed');
  if v_ref > v_paid_after + 0.5 then
    raise exception 'Refunds on this event (%) would be more than what is left paid (%) - reject or void a refund first.',
      to_char(v_ref, 'FM999999999990.00'), to_char(v_paid_after, 'FM999999999990.00') using errcode = '23514', hint = 'refund_over_paid'; end if;
  -- milestones already marked paid beyond the money before this reversal (old data) stay as they are
  select coalesce(sum(m.amount), 0) into v_ms_paid from public.payment_milestones m where m.quote_id = p.quote_id and m.status = 'paid' and m.voided_at is null;
  v_gap := greatest(v_ms_paid - (public._r480_paid_net(p.quote_id) + coalesce(public._r372_tds(p.quote_id), 0)), 0);

  loop
    v_tries := v_tries + 1;
    v_rno := left('REV-' || coalesce(nullif(btrim(p.receipt_no), ''), substr(p.id::text, 1, 8)), 60) || case when v_tries > 1 then '-' || v_tries::text else '' end;
    begin
      insert into public.quote_payments(quote_id, org_id, provider, amount, currency, status, provider_ref, receipt_no, method, simulated,
                                        paid_at, note, idempotency_key, is_demo, reverses_payment_id, reversal_reason, reversed_by)
        values (p.quote_id, p.org_id, 'reversal', -p.amount, p.currency, 'paid', v_rno, v_rno, p.method, coalesce(p.simulated, false),
                now(), left('Reversal of ' || coalesce(p.receipt_no, 'a payment') || ': ' || v_reason, 200), v_key, coalesce(p.is_demo, false),
                p.id, v_reason, auth.uid());
      exit;
    exception when unique_violation then
      if exists (select 1 from public.quote_payments x where x.reverses_payment_id = p.id) then
        raise exception 'This payment was already reversed.' using errcode = '22023'; end if;
      if v_tries >= 5 then raise; end if;
    end;
  end loop;

  -- the milestones that money had covered go back to Due (the one asked for first, then the newest paid)
  v_cover := public._r480_paid_net(p.quote_id) + coalesce(public._r372_tds(p.quote_id), 0) + v_gap;
  if v_closed then perform set_config('helm.r282_pay', p.quote_id::text, true); end if;
  loop
    select coalesce(sum(m.amount), 0) into v_ms_paid from public.payment_milestones m where m.quote_id = p.quote_id and m.status = 'paid' and m.voided_at is null;
    exit when v_ms_paid <= v_cover + 0.5 or v_n >= 200;
    select m.id into v_mid from public.payment_milestones m
     where m.quote_id = p.quote_id and m.status = 'paid' and m.voided_at is null
     order by (m.id = p_prefer_ms) desc, m.paid_at desc nulls last, m.due_date desc nulls last, m.seq desc nulls last, m.created_at desc limit 1;
    exit when v_mid is null;
    update public.payment_milestones set status = 'due', paid_at = null where id = v_mid;
    v_n := v_n + 1;
  end loop;
  if v_closed then perform set_config('helm.r282_pay', '', true); end if;
  update public.quotes set updated_at = now() where id = p.quote_id;
  v_out := jsonb_build_object('reversed', true, 'receipt_no', v_rno, 'amount', -p.amount, 'payment', p.id, 'milestones_reopened', v_n);
  perform public._r404_audit(v_org, p.quote_id, 'payment_reversed', 'quote_payments', p.id::text,
    jsonb_build_object('reason', v_reason, 'amount', p.amount, 'receipt_no', p.receipt_no, 'reversal_receipt', v_rno, 'milestones_reopened', v_n,
                       'after_close', v_closed));
  return v_out;
end $function$;
create or replace function public._pst_allocate(p_quote uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: wraps _pst_allocate__pre0372 (pay-schedule-0264): TDS the client deducted covers payments too
declare v_tds numeric := public._r372_tds(p_quote); v_credit numeric; m record; v_n integer := 0;
begin
  if v_tds <= 0.005 then return public._pst_allocate__pre0372(p_quote); end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || p_quote::text, 0));
  v_credit := public._r480_sched_paid(p_quote);   -- r305-0480
  v_credit := v_credit + v_tds - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = p_quote and pm.status = 'paid'), 0);
  if v_credit <= 0.005 then return 0; end if;
  for m in select pm.id, pm.amount from public.payment_milestones pm
            where pm.quote_id = p_quote and pm.status in ('due', 'invoiced') and coalesce(pm.amount, 0) > 0
            order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id loop
    exit when v_credit + 0.5 < m.amount;
    update public.payment_milestones set status = 'paid', paid_at = now() where id = m.id;
    v_credit := v_credit - m.amount; v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;
create or replace function public._pst_allocate__pre0372(p_quote uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_credit numeric; m record; v_n integer := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || p_quote::text, 0));
  v_credit := public._r480_sched_paid(p_quote);   -- r305-0480
  v_credit := v_credit - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = p_quote and pm.status = 'paid'), 0);
  if v_credit <= 0.005 then return 0; end if;
  for m in select pm.id, pm.amount from public.payment_milestones pm
            where pm.quote_id = p_quote and pm.status in ('due', 'invoiced') and coalesce(pm.amount, 0) > 0
            order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id
  loop
    exit when v_credit + 0.005 < m.amount;          -- in order: the first one not fully covered stays open (part paid)
    update public.payment_milestones set status = 'paid', paid_at = now() where id = m.id;
    v_credit := v_credit - m.amount; v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;
create or replace function public._r443_left(p_milestone uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r257-0443
declare m public.payment_milestones; x record; v_left numeric; v_take numeric;
begin
  select * into m from public.payment_milestones pm where pm.id = p_milestone;
  if m.id is null or m.status in ('paid', 'waived') then return 0; end if;
  v_left := public._r480_sched_paid(m.quote_id) + public._r372_tds(m.quote_id);   -- r305-0480: refunds that gave back an overpayment, client TDS
  v_left := greatest(v_left - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = m.quote_id and pm.status = 'paid'), 0), 0);
  for x in select pm.id, greatest(coalesce(pm.amount, 0), 0) as amt from public.payment_milestones pm
            where pm.quote_id = m.quote_id and pm.status not in ('paid', 'waived') order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id loop
    v_take := least(x.amt, v_left); v_left := v_left - v_take;
    if x.id = m.id then return round(x.amt - v_take, 2); end if;
  end loop;
  return 0;
end $function$;
create or replace function public.payment_schedule_for_quote(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r112-0321: 0264 body, outstanding = close_event_blockers balance_owed (invoice total - payments), the one figure
-- every money screen shows, + mismatch (schedule rows no longer add up to the invoice total) + can_resync
declare v_org uuid := public.current_org_id(); q public.quotes; v_today date; v_paid numeric; v_left numeric; v_total numeric;
  m record; v_rows jsonb := '[]'::jsonb; v_take numeric; v_rem numeric; v_state text; pr public.payment_schedule_quote_prefs;
  v_cfg jsonb; v_next jsonb; v_sched numeric := 0; v_owed numeric; v_n integer := 0;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select * into q from public.quotes x where x.id = p_quote and x.org_id = v_org;
  if q.id is null then raise exception 'event not found' using errcode = '42501'; end if;
  if not public.has_area('finance', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  v_today := public._pst_today(v_org);
  v_total := public.helm_invoice_total(q.id);
  v_paid := public._r480_paid_net(q.id);   -- r305-0480
  v_left := greatest(public._r480_sched_paid(q.id) + public._r372_tds(q.id) - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = q.id and pm.status = 'paid'), 0), 0);
  for m in select pm.* from public.payment_milestones pm where pm.quote_id = q.id
            order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id loop
    v_n := v_n + 1;
    if m.status <> 'waived' then v_sched := v_sched + coalesce(m.amount, 0); end if;
    if m.status = 'paid' then v_take := coalesce(m.amount, 0); v_rem := 0; v_state := 'paid';
    elsif m.status = 'waived' then v_take := 0; v_rem := 0; v_state := 'waived';
    else
      v_take := least(greatest(coalesce(m.amount, 0), 0), v_left); v_left := v_left - v_take;
      v_rem := round(greatest(coalesce(m.amount, 0), 0) - v_take, 2);
      v_state := case when coalesce(m.amount, 0) > 0 and v_rem <= 0.005 then 'paid'
                      when m.due_date is not null and m.due_date < v_today and not public._r435_held(q.id) /* r252-0435 */ and q.status is distinct from 'cancelled' /* r305-0480 */ then 'overdue'
                      when v_take > 0.005 then 'part_paid'
                      else m.status end;
    end if;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object('id', m.id, 'seq', m.seq, 'label', m.label, 'due_date', m.due_date,
      'amount', m.amount, 'status', m.status, 'state', v_state, 'paid', round(v_take, 2), 'remaining', v_rem,
      'days', case when m.due_date is not null then m.due_date - v_today end, 'paid_at', m.paid_at, 'rule', public._r435_rule(q.id, m.id)));
    if v_next is null and q.status is distinct from 'cancelled' and v_state in ('due', 'invoiced', 'overdue', 'part_paid') then
      v_next := jsonb_build_object('id', m.id, 'label', m.label, 'due_date', m.due_date, 'remaining', v_rem, 'state', v_state);
    end if;
  end loop;
  -- the closure balance, word for word (invoice total - payments, under half a rupee = 0)
  v_owed := coalesce((public._a49_close_blockers(q.id) ->> 'balance_owed')::numeric, greatest(v_total - v_paid, 0));
  select * into pr from public.payment_schedule_quote_prefs x where x.quote_id = q.id;
  v_cfg := public._comms_cfg(v_org);
  return jsonb_build_object(
    'held', public._r435_held(q.id), 'approval', public._r435_approval(q.id), 'advance', public._r435_advance(q.id, true),
    'quote_id', q.id, 'code', q.code, 'currency', coalesce(public._comms_quote_cur(q.id), 'INR'),
    'event_date', q.event_date, 'today', v_today,
    'total', round(v_total, 2), 'paid', round(v_paid, 2), 'scheduled', round(v_sched, 2),
    'outstanding', round(v_owed, 2),
    'mismatch', (v_n > 0 and v_total > 0 and abs(v_sched - v_total) > 0.5 and pr.applied_at is not null),
    'can_resync', public.has_area('finance', 'edit') and not public._r282_event_closed(q.id),
    'rows', v_rows, 'next', v_next,
    'receipts', coalesce((select jsonb_agg(jsonb_build_object('receipt_no', qp.receipt_no, 'amount', qp.amount, 'method', qp.method,
                                                              'paid_at', coalesce(qp.paid_at, qp.created_at)) order by coalesce(qp.paid_at, qp.created_at))
                            from public.quote_payments qp where qp.quote_id = q.id and qp.status = 'paid'), '[]'::jsonb),
    'paused', coalesce(pr.reminders_paused, false), 'paused_at', pr.paused_at,
    'applied', case when pr.applied_at is not null then jsonb_build_object('at', pr.applied_at, 'source', pr.applied_source, 'template', pr.applied_template) end,
    'reminders', jsonb_build_object('enabled', (v_cfg ->> 'pay_enabled')::boolean,
      'before_days', (v_cfg ->> 'pay_before_days')::integer, 'on_due', (v_cfg ->> 'pay_on_due')::boolean,
      'every_days', (v_cfg ->> 'pay_every_days')::integer, 'max_overdue', (v_cfg ->> 'pay_max_overdue')::integer,
      'client_reachable', exists (select 1 from unnest(public._comms_channels(v_cfg, 'pay_channels')) c
                                   where public._comms_client_to(q.client, c, v_org) is not null)),
    'can_edit', public.has_area('finance', 'edit'),
    'can_pause', public.has_area('finance', 'edit') or public.has_area('quotes', 'edit'),
    'default_template', (public._pst_resolve(v_org, null)) ->> 'key',
    'templates', (select coalesce(jsonb_agg(jsonb_build_object('key', b ->> 'key', 'name', b ->> 'name')), '[]'::jsonb)
                    from jsonb_array_elements(public._pst_builtins()) b)
                 || coalesce((select jsonb_agg(jsonb_build_object('key', t.id::text, 'name', t.name) order by lower(t.name))
                                from public.payment_schedule_templates t where t.org_id = v_org and t.archived_at is null), '[]'::jsonb));
end $function$;
create or replace function public._pkg_paid(p_quote uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select round(coalesce(case when exists (select 1 from public.quote_payments pm where pm.quote_id = p_quote)
    then (select sum(pm.amount) from public.quote_payments pm where pm.quote_id = p_quote and pm.status = 'paid')
    else (select sum(m.amount) from public.payment_milestones m where m.quote_id = p_quote and m.status = 'paid') end, 0) - public._r480_settled(p_quote), 2);   -- r305-0480: money already given back for a lower price is not a credit
$function$;
do $patch$
declare d text; n text;
begin
  d := pg_get_functiondef('public.public_payment_schedule(uuid)'::regprocedure);
  if position('_r480_' in d) = 0 then
    n := replace(d, $a$select coalesce(sum(qp.amount), 0) into v_paid from public.quote_payments qp where qp.quote_id = q.id and qp.status = 'paid';$a$,
                    $a$v_paid := public._r480_paid_net(q.id);   -- r305-0480$a$);
    n := replace(n, 'v_left := greatest(v_paid - coalesce(', 'v_left := greatest(public._r480_sched_paid(q.id) + public._r372_tds(q.id) - coalesce(');
    if n <> d and position('_r480_' in n) > 0 then execute n; else raise warning '0480: public_payment_schedule has another body - left as it is'; end if;
  end if;
  d := pg_get_functiondef('public.public_quote_paid_status__pre0260(uuid)'::regprocedure);
  if position('_r480_' in d) = 0 then
    n := replace(d, $a$'paid', v_paid, 'payments', v_n,$a$, $a$'paid', v_paid - public._r480_settled(q.id) /* r305-0480 */, 'payments', v_n,$a$);
    if n <> d then execute n; else raise warning '0480: public_quote_paid_status has another body - left as it is'; end if;
  end if;
end $patch$;
create or replace function public.settle_milestone__pre0282(p_milestone uuid, p_method text DEFAULT 'cash'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  m public.payment_milestones; q public.quotes; existing public.quote_payments;
  v_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_method text := lower(coalesce(nullif(btrim(coalesce(p_method, '')), ''), 'cash'));
  rno text; seqn int; tries int := 0; v_amt numeric;
begin
  if not public.has_area('finance', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  select * into m from public.payment_milestones where id = p_milestone and org_id = public.current_org_id();
  if m.id is null then raise exception 'no such milestone' using errcode = '42501'; end if;
  perform public.assert_quote_org(m.quote_id);
  if v_method !~ '^[a-z_]{2,20}$' then raise exception 'unknown payment method' using errcode = '22023'; end if;

  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || m.quote_id::text, 0));
  select * into q from public.quotes where id = m.quote_id and org_id = public.current_org_id() for update;
  select * into m from public.payment_milestones where id = p_milestone for update;   -- re-read under the lock

  if v_key is not null then
    select * into existing from public.quote_payments where quote_id = m.quote_id and idempotency_key = v_key limit 1;
    if existing.id is not null then
      return jsonb_build_object('receipt_no', existing.receipt_no, 'amount', existing.amount,
        'method', existing.method, 'milestone', m.id, 'idempotent_replay', true);
    end if;
  end if;
  if m.status = 'paid'   then raise exception 'this milestone is already paid' using errcode = '23514'; end if;
  if m.status = 'waived' then raise exception 'this milestone was waived - change it back to due first' using errcode = '23514'; end if;
  if not (coalesce(m.amount, 0) > 0) then raise exception 'amount must be greater than zero' using errcode = '23514'; end if;

  v_amt := public._r443_left(m.id);   -- r305-0480: earlier payments and client TDS already cover a part of it
  if v_amt = m.amount then v_amt := m.amount; end if;
  if v_amt <= 0.005 then              -- covered on paper, but the bill still has room (money that came in before the plan was made): new money
    v_amt := least(m.amount, greatest(public._r404_room(m.quote_id), 0));
  end if;
  update public.payment_milestones set status = 'paid', paid_at = now() where id = m.id;
  if v_amt <= 0.005 then              -- fully covered already: marked paid, no money is added
    update public.quotes set updated_at = now() where id = m.quote_id and org_id = public.current_org_id();
    return jsonb_build_object('receipt_no', null, 'amount', 0, 'method', v_method, 'milestone', m.id);
  end if;

  loop
    tries := tries + 1;
    select count(*) + 1 into seqn from public.quote_payments where quote_id = m.quote_id and status = 'paid';
    rno := 'RCP-' || q.code || '-' || lpad(seqn::text, 2, '0') || case when tries > 1 then '-' || tries::text else '' end;
    begin
      insert into public.quote_payments(quote_id, org_id, provider, amount, status, provider_ref, receipt_no, method,
                                        simulated, paid_at, note, idempotency_key)
        values (m.quote_id, q.org_id, v_method, v_amt, 'paid', rno, rno, v_method,
                (v_method <> 'cash'), now(), left('Milestone: ' || coalesce(m.label, ''), 200), v_key);
      exit;
    exception when unique_violation then
      if tries >= 5 then raise; end if;
    end;
  end loop;
  update public.quotes set updated_at = now() where id = m.quote_id and org_id = public.current_org_id();

  return jsonb_build_object('receipt_no', rno, 'amount', v_amt, 'method', v_method, 'milestone', m.id);
end $function$;
create or replace function public.milestone_undo_paid(p_milestone uuid, p_reason text, p_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r239-money-0404
declare v_org uuid := public.current_org_id(); m public.payment_milestones; v_pay uuid; v_rep jsonb; v_key text := public._r404_key(p_key);
begin
  if auth.uid() is null or v_org is null or not public.has_area('finance', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  select * into m from public.payment_milestones x where x.id = p_milestone and x.org_id = v_org;
  if m.id is null then raise exception 'no such milestone' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || m.quote_id::text, 0));
  if v_key is not null and exists (select 1 from public.quote_payments x where x.quote_id = m.quote_id and x.idempotency_key = v_key) then
    return public._r404_reverse((select x.reverses_payment_id from public.quote_payments x where x.quote_id = m.quote_id and x.idempotency_key = v_key limit 1),
                                coalesce(nullif(btrim(p_reason), ''), 'repeat request'), v_key, m.id);
  end if;
  select * into m from public.payment_milestones x where x.id = p_milestone for update;
  if m.status is distinct from 'paid' then raise exception 'This milestone is not paid.' using errcode = '22023'; end if;
  select x.id into v_pay from public.quote_payments x
   where x.quote_id = m.quote_id and x.status = 'paid' and x.amount > 0 and x.reverses_payment_id is null
     and x.note = left('Milestone: ' || coalesce(m.label, ''), 200)
     and (x.amount = m.amount   -- r305-0480: or the rest of a part-paid instalment (only when no other instalment has the same name)
          or (x.amount < m.amount and not exists (select 1 from public.payment_milestones o where o.quote_id = m.quote_id and o.id <> m.id
                                                     and left(coalesce(o.label, ''), 189) = left(coalesce(m.label, ''), 189))))
     and not exists (select 1 from public.quote_payments y where y.reverses_payment_id = x.id)
   order by (x.amount = m.amount) desc, x.paid_at desc nulls last, x.created_at desc limit 1;
  if v_pay is null then
    raise exception 'This milestone was covered by a payment recorded for the whole event. To undo it, reverse that payment under Settlement -> Receipts.'
      using errcode = '22023', hint = 'r404_reverse_receipt'; end if;
  return public._r404_reverse(v_pay, p_reason, v_key, m.id);
end $function$;
create or replace function public._a49_close_blockers(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r261-0451: wraps _a49_close_blockers__pre0451 (r189-money-0372 body): marked complete on the event day = the day is over
declare b jsonb; v_st text;
begin
  b := public._a49_close_blockers__pre0451(p_quote);
  -- r305-0480: a cancelled event owes nothing more (worked out live: a restored event owes its balance again)
  select q.status into v_st from public.quotes q where q.id = p_quote;
  if b is not null and v_st = 'cancelled' then
    return b || jsonb_build_object('balance_owed', 0, 'cancelled', true, 'blocked', coalesce((b ->> 'open_checkouts')::int, 0) > 0);
  end if;
  if b is null or not coalesce((b ->> 'too_early')::boolean, false) or not public._r451_done_today(p_quote) then return b; end if;
  return b || jsonb_build_object('too_early', false, 'done_today', true,
    'blocked', (coalesce((b ->> 'balance_owed')::numeric, 0) > 0 or coalesce((b ->> 'open_checkouts')::int, 0) > 0
                or (b ->> 'not_booked') is not null or coalesce((b ->> 'no_event_date')::boolean, false)));
end $function$;
create or replace function public._r372_cancelled_row(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: money kept (payments - processed refunds) without its GST - money already paid out
declare o jsonb; v_paid numeric; v_ref numeric; v_kept numeric; v_ex numeric; v_rev numeric; v_tax numeric; v_cost numeric;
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
    'vendors', v_cost, 'other', 0, 'staff', 0, 'net_profit', v_ex - v_cost,
    'margin_pct', case when v_ex <> 0 then round((v_ex - v_cost) / v_ex * 100) end);
end $function$;
create or replace function public._r480_cancelled_money(p_money jsonb, p_quote uuid, p_org uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
-- r305-0480
declare c jsonb; v_rev numeric; v_cost numeric; v_net numeric; v_pct numeric;
begin
  c := public._r372_cancelled_row(p_quote, p_org);
  if p_money is null or c is null then return p_money; end if;
  v_rev := (c ->> 'revenue')::numeric; v_cost := (c ->> 'vendors')::numeric; v_net := v_rev - v_cost;
  v_pct := case when v_rev <> 0 then round(v_net / v_rev * 100) end;
  return p_money || jsonb_build_object('cancelled', true, 'kept', c -> 'kept', 'revenue', v_rev, 'tax', c -> 'tax',
    'refunds', 0, 'refunds_ex_tax', 0, 'refunds_tax', 0, 'net_revenue', v_rev,
    'cost_estimated', v_cost, 'cost_committed', v_cost, 'cost_expected', v_cost, 'cost_actual', v_cost,
    'cost_vendors', v_cost, 'cost_other', 0, 'cost_wages', 0, 'cost_claims', 0, 'cost_corrections', 0,
    'margin_estimated', v_net, 'margin_expected', v_net, 'margin_actual', v_net,
    'margin_estimated_pct', v_pct, 'margin_expected_pct', v_pct, 'margin_actual_pct', v_pct,
    'gross_margin', v_net, 'net_margin', v_net, 'net_margin_pct', v_pct, 'accuracy_pct', 100,
    'input_tax', 0, 'blocked_gst', 0, 'gst_payable_estimate', c -> 'tax',
    'by_category', '[]'::jsonb, 'lines', '[]'::jsonb, 'warnings', '[]'::jsonb,
    'unplanned_amount', 0, 'unplanned_lines', 0, 'gap_flags', 0, 'crew_people', 0, 'crew_confirmed', 0);
end $fn$;
revoke all on function public._r480_cancelled_money(jsonb, uuid, uuid) from public, anon, authenticated;
create or replace function public._r21_event_money(p_quote uuid, p_org uuid, p_lines boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: wraps _r21_event_money__pre0372 (r21-money-0246 / 0287 body) + corrections in cost_other, big-gap flags,
-- Unplanned totals, attendance confirmed counts, client TDS (not profit)
declare m jsonb; v_lines jsonb; v_cfg jsonb; v_cats jsonb; v_corr numeric; v_unp numeric; n_unp int; n_crew int; n_conf int; n_over int;
  v_tds numeric; v_cert numeric; v_warn jsonb; v_ev date;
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
  if not p_lines then m := m - 'lines'; end if;
  return m;
end $function$;
create or replace function public._vb_event_pnl__pre0372(p_quote uuid, p_org uuid)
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
              then jsonb_build_object('cancelled', true, 'kept', m -> 'kept', 'revenue', m -> 'revenue', 'tax', m -> 'tax') else '{}'::jsonb end;
end $function$;
create or replace function public._r387_event_pnl(p_quote uuid, p_org uuid, p_money jsonb)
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
              then jsonb_build_object('cancelled', true, 'kept', m -> 'kept', 'revenue', m -> 'revenue', 'tax', m -> 'tax') else '{}'::jsonb end;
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
create or replace function public.event_money_header(p_quote uuid)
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
create or replace function public.event_money_cash(p_quote uuid)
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
    'explain', jsonb_build_object('cash_left', v_cash_left, 'profit', v_profit,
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
create or replace function public._r22_close_checks(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r22-closure-0254 body in _r22_close_checks__pre0282, r32-0282 R32b: a FAILED balance check is labelled as the problem
declare r jsonb; v_cred numeric; n_cred int;
begin
  r := public._r22_close_checks__pre0282(p_quote, p_org);
  if r is null then return null; end if;
  -- r305-0480: money held for the client (credit on account) is shown as a warning, it never blocks closing
  select count(*), coalesce(sum(c.amount), 0) into n_cred, v_cred from public.money_credits c
   where c.quote_id = p_quote and c.org_id = p_org and c.status = 'open';
  if n_cred > 0 then
    r := r || jsonb_build_object('checks', (select coalesce(jsonb_agg(case when c ->> 'key' = 'refunds' and c ->> 'status' = 'ok'
        then public._r22_check('refunds', 'No refunds waiting', 'warn', null,
               'The client still has a credit on account - use it or give it back in Settlement.', 'settlement', n_cred, v_cred) else c end order by o), '[]'::jsonb)
      from jsonb_array_elements(coalesce(r -> 'checks', '[]'::jsonb)) with ordinality e(c, o)));
  end if;
  return r || jsonb_build_object(
    'checks', (select coalesce(jsonb_agg(case when c ->> 'key' = 'balance' and c ->> 'status' = 'fail'
                                              then c || jsonb_build_object('label', 'Client balance still due') else c end order by o), '[]'::jsonb)
                 from jsonb_array_elements(coalesce(r -> 'checks', '[]'::jsonb)) with ordinality e(c, o)),
    'failed', (select coalesce(jsonb_agg(case when c ->> 'key' = 'balance'
                                              then c || jsonb_build_object('label', 'Client balance still due') else c end order by o), '[]'::jsonb)
                 from jsonb_array_elements(coalesce(r -> 'failed', '[]'::jsonb)) with ordinality e(c, o)));
end $function$;
create or replace function public._r480_lost_advances(p_lines jsonb, p_quote uuid, p_org uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
-- r305-0480
declare v_part jsonb;
begin
  if p_lines is null or jsonb_typeof(p_lines) <> 'array'
     or not exists (select 1 from public.event_resources b where b.quote_id = p_quote and b.org_id = p_org and b.status = 'cancelled' and b.advance > 0) then
    return p_lines; end if;
  select coalesce(jsonb_agg(jsonb_build_object('key', 'advance:' || x.id, 'source', 'booking', 'source_id', x.id, 'category', x.cat,
           'label', left('Advance paid: ' || x.label, 200), 'estimated', null, 'committed', null, 'actual', x.amt,
           'c_est', 0, 'c_com', 0, 'c_fc', x.amt, 'c_act', x.amt, 'paid', x.amt, 'input_tax', 0, 'blocked_gst', 0, 'bills', 0,
           'note', 'booking cancelled - the advance stays a cost until it is returned') order by x.label, x.id), '[]'::jsonb)
    into v_part
    from (select b.id, b.advance - public._r373_converted(b.id) as amt, coalesce(nullif(btrim(b.label), ''), nullif(btrim(v.name), ''), 'Vendor') as label,
                 public._r21_category(coalesce(b.kind, '') || ' ' || coalesce(b.label, '') || ' ' || coalesce(v.category, ''), 'vendors') as cat
            from public.event_resources b left join public.vendors v on v.id = b.vendor_id and v.org_id = p_org
           where b.quote_id = p_quote and b.org_id = p_org and b.status = 'cancelled' and b.advance > 0
             and not exists (select 1 from public.vendor_bills vb where vb.booking_id = b.id and vb.status <> 'void')
             and not exists (select 1 from public.event_costs k where k.booking_id = b.id and k.quote_id = p_quote)) x
   where x.amt > 0.005;
  return p_lines || v_part;
end $fn$;
revoke all on function public._r480_lost_advances(jsonb, uuid, uuid) from public, anon, authenticated;
create or replace function public._r21_cost_lines(p_quote uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r261-0450: wraps the kept ledger (_r21_cost_lines__pre0450 = the r191-inventory-0374 wrapper (and the multi-day one of 0424 where it is) over r190-0373 / r189-money-0372 and the
-- r21-money-0246 / r22-money-0252 / r23-crew-0265 body, crew settings through public._r25_crew_cfg( since 0371), unchanged, + what vendors charge for
-- missing / broken items, each once. An event without such a charge = the kept answer byte for byte.
declare v jsonb := public._r480_lost_advances(public._r21_cost_lines__pre0450(p_quote, p_org), p_quote, p_org);   -- r305-0480
  v_part jsonb; v_ev date; v_tz text;
begin
  if v is null or jsonb_typeof(v) <> 'array' or not exists (select 1 from public.event_vendor_charges c where c.quote_id = p_quote and c.org_id = p_org and c.state in ('asked', 'agreed')) then return v; end if;
  if coalesce((public._r372_cfg(p_org) ->> 'unplanned_tag')::boolean, true) then select q.event_date into v_ev from public.quotes q where q.id = p_quote; end if;
  v_tz := public._r372_tz(p_org);
  select coalesce(jsonb_agg(x.j || case when v_ev is not null and (x.at at time zone v_tz)::date >= v_ev then jsonb_build_object('unplanned', true, 'added_on', (x.at at time zone v_tz)::date) else '{}'::jsonb end order by x.seq), '[]'::jsonb) into v_part from (
    select c.seq, c.created_at as at, jsonb_build_object('key', 'bill:' || vb.id, 'source', 'bill', 'source_id', vb.id, 'category', 'damages', 'label', left('Vendor damage: ' || c.label || ' (' || c.vendor_name || ')', 200),
        'estimated', null, 'committed', null, 'actual', y.cost, 'c_est', 0, 'c_com', 0, 'c_fc', y.cost, 'c_act', y.cost,
        'paid', (select coalesce(sum(p.amount), 0) from public.vendor_payouts p where p.bill_id = vb.id), 'input_tax', y.itc, 'blocked_gst', 0, 'bills', 1, 'vendor_charge', true,
        'note', 'charged by the vendor for missing or broken items') as j
      from public.event_vendor_charges c join public.vendor_bills vb on vb.id = c.bill_id and vb.org_id = p_org and vb.quote_id = p_quote and vb.status <> 'void'
      cross join lateral (select case when vb.gst_amount is not null and coalesce(vb.gst_claimable, false) then vb.gst_amount else 0 end as itc) g0
      cross join lateral (select vb.amount - g0.itc as cost, g0.itc as itc) y
     where c.quote_id = p_quote and c.org_id = p_org and c.state = 'agreed'
    union all
    select c.seq, c.created_at, jsonb_build_object('key', 'charge:' || c.id, 'source', 'vendor_line', 'source_id', c.id, 'category', 'damages', 'label', left('Vendor damage: ' || c.label || ' (' || c.vendor_name || ')', 200),
        'estimated', null, 'committed', c.amount, 'actual', null, 'c_est', 0, 'c_com', c.amount, 'c_fc', c.amount, 'c_act', 0, 'paid', null, 'crew_covered', false, 'staff_like', false, 'vendor_charge', true,
        'note', 'asked by the vendor for missing or broken items - not agreed yet') as j
      from public.event_vendor_charges c where c.quote_id = p_quote and c.org_id = p_org and c.state = 'asked') x;
  return v || v_part;
end $function$;
create or replace function public.dashboard_money_for(p_months integer DEFAULT 12, p_currency text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- dashboard-money-0108 final-1022-0154 (0142: dominant quote currency fallback, 0145: stamped quotes only)
declare
  v_org uuid := public.current_org_id();
  v_q boolean; v_fin boolean; v_leads boolean;
  v_tz text; v_cur text; v_today date; v_start date;
  v_n integer := least(greatest(coalesce(p_months, 12), 1), 24);
  v_months jsonb; v_totals jsonb; v_other jsonb; v_overdue jsonb; v_pipe jsonb; v_leadc jsonb; v_up jsonb;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  v_q := public.has_area('quotes', 'view');
  v_fin := public.has_area('finance', 'view');
  if not (v_q or v_fin) then raise exception 'not authorized' using errcode = '42501'; end if;
  v_leads := public.has_area('leads', 'view');

  select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata'),
         case when upper(coalesce(o.currency, '')) ~ '^[A-Z]{3}$' then upper(o.currency) else 'INR' end
    into v_tz, v_cur from public.organizations o where o.id = v_org;
  v_tz := coalesce(v_tz, 'Asia/Kolkata'); v_cur := coalesce(v_cur, 'INR');
  -- 0142: organizations.currency can be a stale default (e.g. USD) while every quote is priced in
  -- INR - then every total came back 0 and the real money sat in other_currencies. When the studio
  -- has NO live quote in its stored currency, use the currency most of its quotes are priced in.
  -- final-1022-0154: the page asks for the studios own currency (studio tax setting), when it
  -- names a valid ISO code, report in that currency and skip the guessing below.
  if upper(btrim(coalesce(p_currency, ''))) ~ '^[A-Z]{3}$' then
    v_cur := upper(btrim(p_currency));
  elsif not exists (select 1 from public.quotes q where q.org_id = v_org and q.deleted_at is null
                   and upper(btrim(coalesce(q.currency, ''))) = v_cur) then  -- 0145: stamped currency only
    select x.c into v_cur from (
      select upper(q.currency) as c, count(*) as n from public.quotes q
       where q.org_id = v_org and q.deleted_at is null and upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$'
       group by 1 order by 2 desc, 1 limit 1) x;
    v_cur := coalesce(v_cur, 'INR');
  end if;
  begin perform now() at time zone v_tz; exception when others then v_tz := 'Asia/Kolkata'; end;
  v_today := (now() at time zone v_tz)::date;
  v_start := (date_trunc('month', v_today::timestamp) - make_interval(months => v_n - 1))::date;

  -- one pass over the studios quotes (quotes_org_idx), ledger + change requests pre-aggregated per quote
  with q as (
    select q.id, q.code, q.title, q.client, q.status, coalesce(q.lifecycle_stage, 'quote') as stage,
           coalesce(q.approval_status, 'none') as appr, q.confirmed_at, q.event_date,
           case when upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$' then upper(q.currency) else v_cur end as cur,
           case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric else 0 end as base
      from public.quotes q
     where q.org_id = v_org and q.deleted_at is null
  ), cr as (
    select c.quote_id, sum(c.price_delta) as d from public.change_requests c
     where c.org_id = v_org and c.status = 'approved' group by c.quote_id
  ), led as (
    select p.quote_id, sum(p.amount) filter (where p.status = 'paid') as paid from public.quote_payments p
     where p.org_id = v_org group by p.quote_id
  ), msp as (
    select m.quote_id, sum(m.amount) filter (where m.status = 'paid') as paid from public.payment_milestones m
     where m.org_id = v_org group by m.quote_id
  ), set480 as (   -- r305-0480: client TDS settles a bill, a refund that gave back an overpayment does not count as paid
    select x.quote_id, sum(x.amt) as amt, sum(x.ex) as ex from (
      select t.quote_id, t.amount as amt, 0 as ex from public.client_tds t where t.org_id = v_org
      union all
      select f.quote_id, -public._r480_settled(f.quote_id), public._r480_sched_paid(f.quote_id) - public._r480_paid_net(f.quote_id) from (select distinct r.quote_id from public.event_refunds r
        where r.org_id = v_org and r.kind = 'refund' and r.status = 'processed') f) x group by x.quote_id
  ), ev as (
    select q.*, q.base + coalesce(cr.d, 0) as value,
           case when led.quote_id is not null then coalesce(led.paid, 0) else coalesce(msp.paid, 0) end as paid,
           led.quote_id is not null as has_led, coalesce(msp.paid, 0) as ms_paid, coalesce(set480.amt, 0) as adj, coalesce(set480.ex, 0) as ex480
      from q left join cr on cr.quote_id = q.id left join led on led.quote_id = q.id left join msp on msp.quote_id = q.id left join set480 on set480.quote_id = q.id
  )
  select
    case when v_q then jsonb_build_object(
      'currency', v_cur,
      'open',      jsonb_build_object('count', count(*) filter (where status = 'quote' and appr <> 'sent'),
                                      'value', coalesce(sum(value) filter (where status = 'quote' and appr <> 'sent' and cur = v_cur), 0)),
      'sent',      jsonb_build_object('count', count(*) filter (where status = 'quote' and appr = 'sent'),
                                      'value', coalesce(sum(value) filter (where status = 'quote' and appr = 'sent' and cur = v_cur), 0)),
      'confirmed', jsonb_build_object('count', count(*) filter (where status = 'confirmed' and stage <> 'closed'),
                                      'value', coalesce(sum(value) filter (where status = 'confirmed' and stage <> 'closed' and cur = v_cur), 0)),
      'closed',    jsonb_build_object('count', count(*) filter (where status = 'confirmed' and stage = 'closed'),
                                      'value', coalesce(sum(value) filter (where status = 'confirmed' and stage = 'closed' and cur = v_cur), 0)),
      'cancelled', jsonb_build_object('count', count(*) filter (where status = 'cancelled')),
      'total', count(*)) end,
    jsonb_build_object(
      'booked_all', case when v_q or v_fin then coalesce(sum(value) filter (where status = 'confirmed' and cur = v_cur), 0) end,
      'collected_all', case when v_fin then coalesce(sum(paid) filter (where cur = v_cur), 0) end,
      'outstanding', case when v_fin then coalesce(sum(case when value - paid - adj > 0.5 then value - paid - adj else 0 end) filter (where status = 'confirmed' and cur = v_cur), 0) end),
    case when v_fin then (
      select coalesce(jsonb_agg(jsonb_build_object('currency', x.cur, 'booked_all', x.b, 'collected_all', x.c, 'outstanding', x.o) order by x.cur), '[]'::jsonb)
        from (select e2.cur, coalesce(sum(e2.value) filter (where e2.status = 'confirmed'), 0) as b, coalesce(sum(e2.paid), 0) as c,
                     coalesce(sum(case when e2.value - e2.paid - e2.adj > 0.5 then e2.value - e2.paid - e2.adj else 0 end) filter (where e2.status = 'confirmed'), 0) as o
                from ev e2 where e2.cur <> v_cur group by e2.cur) x) end,
    case when v_fin then (
      select coalesce(jsonb_agg(o order by (o ->> 'due_date'), (o ->> 'code')), '[]'::jsonb) from (
        select jsonb_build_object('quote_id', z.quote_id, 'milestone_id', z.id, 'code', z.code, 'title', z.title,
                 'client', nullif(btrim(coalesce(z.client ->> 'name', '')), ''), 'label', z.label, 'due_date', z.due_date,
                 'amount', z.amount, 'paid', z.mpaid, 'balance', z.amount - z.mpaid, 'currency', z.cur) as o
          from (
            select y.*, case when y.mstatus = 'paid' then y.amount when y.mstatus = 'waived' then 0
                             else least(greatest(y.pool - y.prior_amt, 0), y.amount) end as mpaid
              from (
                select m.id, m.quote_id, m.label, m.due_date, m.amount, m.status as mstatus, e.code, e.title, e.client, e.cur,
                       greatest(e.paid + e.adj + e.ex480 - e.ms_paid, 0) as pool,
                       coalesce(sum(case when m.status in ('paid', 'waived') then 0 else greatest(m.amount, 0) end)   -- r305-0480: open rows only, oldest due first
                              over (partition by m.quote_id order by m.due_date nulls last, m.seq, m.created_at, m.id
                                    rows between unbounded preceding and 1 preceding), 0) as prior_amt
                  from public.payment_milestones m
                  join ev e on e.id = m.quote_id and e.status = 'confirmed'
                 where m.org_id = v_org
              ) y
          ) z
         where z.due_date is not null and z.due_date < v_today and z.mstatus not in ('waived', 'paid') and z.amount - z.mpaid > 0.005
         order by z.due_date, z.code
         limit 10) s) end,
    case when v_fin then (
      select coalesce(jsonb_agg(jsonb_build_object('quote_id', u.id, 'value', u.value, 'paid', u.paid + u.adj, 'currency', u.cur) order by u.event_date, u.code), '[]'::jsonb)
        from (select e3.id, e3.code, e3.event_date, e3.value, e3.paid, e3.adj, e3.cur from ev e3
               where e3.status = 'confirmed' and e3.event_date between v_today and v_today + 30
               order by e3.event_date, e3.code limit 50) u) end
    into v_pipe, v_totals, v_other, v_overdue, v_up
    from ev;

  -- months: booked by confirmation month (studio currency), collected by ledger paid month
  select coalesce(jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'),
           'booked', case when v_q or v_fin then coalesce(b.v, 0) end,
           'collected', case when v_fin then coalesce(c.v, 0) end) order by g.m), '[]'::jsonb)
    into v_months
    from generate_series(v_start::timestamp, date_trunc('month', v_today::timestamp), interval '1 month') g(m)
    left join (
      select date_trunc('month', (q.confirmed_at at time zone v_tz))::date as m,
             sum(case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric else 0 end
                 + coalesce((select sum(c.price_delta) from public.change_requests c
                              where c.quote_id = q.id and c.org_id = v_org and c.status = 'approved'), 0)) as v
        from public.quotes q
       where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed' and q.confirmed_at is not null
         and q.confirmed_at >= (v_start::timestamp at time zone v_tz)
         and (case when upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$' then upper(q.currency) else v_cur end) = v_cur
       group by 1) b on b.m = g.m::date
    left join (
      select date_trunc('month', (p.paid_at at time zone v_tz))::date as m, sum(p.amount) as v
        from public.quote_payments p
        join public.quotes q on q.id = p.quote_id and q.org_id = v_org and q.deleted_at is null
       where p.org_id = v_org and p.status = 'paid' and p.paid_at is not null
         and p.paid_at >= (v_start::timestamp at time zone v_tz)
         and (case when upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$' then upper(q.currency) else v_cur end) = v_cur
       group by 1) c on c.m = g.m::date;

  if v_leads then
    select coalesce(jsonb_object_agg(s.st, s.n), '{}'::jsonb) into v_leadc from (
      select coalesce(nullif(btrim(l.status), ''), 'new') as st, count(*) as n
        from public.leads l where l.org_id = v_org group by 1) s;
  end if;

  return jsonb_build_object('currency', v_cur, 'today', v_today, 'months_n', v_n,
    'finance', v_fin, 'months', v_months, 'totals', v_totals, 'other_currencies', v_other,
    'overdue', v_overdue, 'upcoming', v_up, 'pipeline', v_pipe, 'leads', v_leadc);
end $function$;
create or replace function public.insights_overview(p_from date, p_to date, p_currency text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r240-insights-0405: read-only Insights overview (funnel, sources, months, upcoming, packages, cancellations, payments)
declare
  v_org uuid := public.current_org_id();
  v_fin boolean; v_leads boolean; v_quotes boolean;
  v_tz text; v_cur text; v_today date; v_prev date[];
  v_t0 timestamptz; v_t1 timestamptz;
  v_cur_f jsonb; v_prev_f jsonb; v_sources jsonb; v_months jsonb; v_up jsonb; v_pk jsonb; v_pk_none bigint;
  v_cx jsonb; v_cx_none bigint; v_pay jsonb;
  v_od_n bigint; v_od_cur jsonb; v_od_age jsonb; v_od_list jsonb;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('insights', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  if p_from is null or p_to is null then raise exception 'pick a start and an end date' using errcode = '22023'; end if;
  if p_to < p_from then raise exception 'the end date is before the start date' using errcode = '22023'; end if;
  if p_to - p_from > 1100 then raise exception 'pick a period of three years or less' using errcode = '22023'; end if;
  v_fin := public.has_area('finance', 'view');
  v_leads := public.has_area('leads', 'view');
  v_quotes := public.has_area('quotes', 'view');

  -- time zone + reporting currency: the same rules as dashboard_money_for (0108 / 0142 / 0145 / 0154)
  select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata'),
         case when upper(coalesce(o.currency, '')) ~ '^[A-Z]{3}$' then upper(o.currency) else 'INR' end
    into v_tz, v_cur from public.organizations o where o.id = v_org;
  v_tz := coalesce(v_tz, 'Asia/Kolkata'); v_cur := coalesce(v_cur, 'INR');
  if upper(btrim(coalesce(p_currency, ''))) ~ '^[A-Z]{3}$' then
    v_cur := upper(btrim(p_currency));
  elsif not exists (select 1 from public.quotes q where q.org_id = v_org and q.deleted_at is null
                   and upper(btrim(coalesce(q.currency, ''))) = v_cur) then
    select x.c into v_cur from (
      select upper(q.currency) as c, count(*) as n from public.quotes q
       where q.org_id = v_org and q.deleted_at is null and upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$'
       group by 1 order by 2 desc, 1 limit 1) x;
    v_cur := coalesce(v_cur, 'INR');
  end if;
  begin perform now() at time zone v_tz; exception when others then v_tz := 'Asia/Kolkata'; end;
  v_today := (now() at time zone v_tz)::date;
  v_prev := public._r405_prev_range(p_from, p_to);
  v_t0 := (p_from::timestamp at time zone v_tz); v_t1 := ((p_to + 1)::timestamp at time zone v_tz);

  -- 1) funnel: this period + the one before
  v_cur_f := public._r405_funnel(v_org, v_tz, p_from, p_to, v_leads);
  v_prev_f := public._r405_funnel(v_org, v_tz, v_prev[1], v_prev[2], v_leads);

  -- 2) enquiries per lead source (Leads area)
  if v_leads then
    select coalesce(jsonb_agg(jsonb_build_object('source', s.src, 'enquiries', s.n, 'won', s.w, 'lost', s.lo) order by s.n desc, s.src), '[]'::jsonb)
      into v_sources
      from (
        select left(coalesce(nullif(lower(btrim(l.source)), ''), 'none'), 40) as src, count(*) as n,
               count(*) filter (where coalesce(l.status = 'won', false) or coalesce(q.status = 'confirmed', false)) as w,
               count(*) filter (where not (coalesce(l.status = 'won', false) or coalesce(q.status = 'confirmed', false))
                                  and (coalesce(l.status = 'lost', false) or coalesce(q.status = 'cancelled', false))) as lo
          from public.leads l
          left join public.quotes q on q.id = l.quote_id and q.org_id = v_org and q.deleted_at is null
         where l.org_id = v_org and l.clean_archived_at is null and l.created_at >= v_t0 and l.created_at < v_t1
         group by 1 order by 2 desc, 1 limit 12) s;
  end if;

  -- 3) month by month (the last 24 months of the period at most)
  select coalesce(jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'),
           'enquiries', case when v_leads then coalesce(le.n, 0) end,
           'quotes_made', coalesce(qm.n, 0), 'bookings', coalesce(bk.n, 0)) order by g.m), '[]'::jsonb)
    into v_months
    from generate_series(greatest(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp) - interval '23 months'),
                         date_trunc('month', p_to::timestamp), interval '1 month') g(m)
    left join (select date_trunc('month', (l.created_at at time zone v_tz)) as m, count(*) as n
                 from public.leads l
                where v_leads and l.org_id = v_org and l.clean_archived_at is null and l.created_at >= v_t0 and l.created_at < v_t1
                group by 1) le on le.m = g.m
    left join (select date_trunc('month', (q.created_at at time zone v_tz)) as m, count(*) as n
                 from public.quotes q
                where q.org_id = v_org and q.deleted_at is null and q.created_at >= v_t0 and q.created_at < v_t1
                  and coalesce(q.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
                group by 1) qm on qm.m = g.m
    left join (select date_trunc('month', (q.confirmed_at at time zone v_tz)) as m, count(*) as n
                 from public.quotes q
                where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
                  and q.confirmed_at >= v_t0 and q.confirmed_at < v_t1
                group by 1) bk on bk.m = g.m;

  -- 4) coming up: confirmed events in the next 30 days (studio calendar), with their task load
  with u as (
    select q.id, q.code, q.title, q.event_date as d, coalesce(q.lifecycle_stage, 'quote') as stage,
           nullif(btrim(coalesce(q.event_type, '')), '') as etype,
           case when coalesce(q.pricing ->> 'guests', '') ~ '^\s*[0-9]{1,6}\s*$' and (q.pricing ->> 'guests')::int > 0 then (q.pricing ->> 'guests')::int
                when coalesce(q.client ->> 'guests', '') ~ '^\s*[0-9]{1,6}\s*$' and (q.client ->> 'guests')::int > 0 then (q.client ->> 'guests')::int end as guests
      from public.quotes q
     where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
       and q.event_date between v_today and v_today + 30
  ), t as (
    select t.quote_id,
           count(*) filter (where t.status <> 'cancelled') as total,
           count(*) filter (where t.status not in ('completed', 'cancelled')) as open,
           count(*) filter (where t.status not in ('completed', 'cancelled')
                              and (t.status = 'unassigned' or (t.crew_id is null and t.vendor_id is null
                                   and nullif(btrim(coalesce(t.assignee_name, '')), '') is null))) as unassigned,
           count(distinct coalesce(t.crew_id::text, nullif(lower(btrim(coalesce(t.assignee_name, ''))), '')))
             filter (where t.status <> 'cancelled' and coalesce(t.assignee_kind, 'in_house') <> 'outsourced') as crew
      from public.event_tasks t join u on u.id = t.quote_id
     where t.org_id = v_org
     group by t.quote_id
  )
  select jsonb_build_object('from', v_today, 'to', v_today + 30, 'total', (select count(*) from u),
    'weeks', (select coalesce(jsonb_agg(jsonb_build_object('from', v_today + w * 7, 'to', least(v_today + w * 7 + 6, v_today + 30),
                 'events', (select count(*) from u where u.d between v_today + w * 7 and least(v_today + w * 7 + 6, v_today + 30)))
                 order by w), '[]'::jsonb) from generate_series(0, 4) w),
    'tasks_open', (select coalesce(sum(t.open), 0) from t), 'tasks_unassigned', (select coalesce(sum(t.unassigned), 0) from t),
    'events', (select coalesce(jsonb_agg(x order by x ->> 'date', x ->> 'code'), '[]'::jsonb) from (
       select jsonb_build_object('id', u.id, 'code', u.code, 'title', u.title, 'date', u.d, 'stage', u.stage, 'event_type', u.etype,
                'guests', u.guests, 'tasks', coalesce(t.total, 0), 'tasks_open', coalesce(t.open, 0),
                'tasks_unassigned', coalesce(t.unassigned, 0), 'crew', coalesce(t.crew, 0)) as x
         from u left join t on t.quote_id = u.id
        order by u.d, u.code limit 30) s))
    into v_up;

  -- 5) packages of the periods confirmed events (same events as insights_event_costs: event day in range, past discovery)
  with e as (
    select q.id, nullif(btrim(coalesce(q.pricing ->> '_packageName', '')), '') as pk
      from public.quotes q
     where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
       and coalesce(q.event_date, (q.created_at at time zone v_tz)::date) between p_from and p_to
       and coalesce(q.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
  )
  select (select coalesce(jsonb_agg(jsonb_build_object('name', s.nm, 'events', s.n, 'ids', s.ids) order by s.n desc, s.nm), '[]'::jsonb) from (
            select left(min(e.pk), 80) as nm, count(*) as n, to_jsonb((array_agg(e.id order by e.id))[1:500]) as ids
              from e where e.pk is not null group by lower(e.pk) order by 2 desc, 1 limit 8) s),
         (select count(*) from e where e.pk is null)
    into v_pk, v_pk_none;

  -- 6) cancellation reasons (Quotes area)
  if v_quotes then
    select coalesce(jsonb_agg(jsonb_build_object('reason', s.r, 'count', s.n) order by s.n desc, s.r), '[]'::jsonb),
           (select count(distinct c.quote_id) from public.event_cancellations c
             where c.org_id = v_org and c.created_at >= v_t0 and c.created_at < v_t1 and nullif(btrim(coalesce(c.reason, '')), '') is null)
      into v_cx, v_cx_none
      from (select left(min(btrim(c.reason)), 120) as r, count(*) as n
              from public.event_cancellations c
             where c.org_id = v_org and c.created_at >= v_t0 and c.created_at < v_t1 and nullif(btrim(coalesce(c.reason, '')), '') is not null
             group by lower(btrim(c.reason)) order by 2 desc, 1 limit 5) s;
  end if;

  -- 7) payments (Finance area): overdue today = the dashboard_money_for rule, every row (not only the first 10)
  if v_fin then
    with q as (
      select q.id, q.code, q.title, q.client, q.status,
             case when upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$' then upper(q.currency) else v_cur end as cur
        from public.quotes q
       where q.org_id = v_org and q.deleted_at is null
    ), led as (
      select p.quote_id, sum(p.amount) filter (where p.status = 'paid') as paid from public.quote_payments p
       where p.org_id = v_org group by p.quote_id
    ), msp as (
      select m.quote_id, sum(m.amount) filter (where m.status = 'paid') as paid from public.payment_milestones m
       where m.org_id = v_org group by m.quote_id
    ), set480 as (   -- r305-0480: client TDS settles a bill, a refund that gave back an overpayment does not count as paid
      select x.quote_id, sum(x.amt) as amt, sum(x.ex) as ex from (
        select t.quote_id, t.amount as amt, 0 as ex from public.client_tds t where t.org_id = v_org
        union all
        select f.quote_id, -public._r480_settled(f.quote_id), public._r480_sched_paid(f.quote_id) - public._r480_paid_net(f.quote_id) from (select distinct r.quote_id from public.event_refunds r
          where r.org_id = v_org and r.kind = 'refund' and r.status = 'processed') f) x group by x.quote_id
    ), ev as (
      select q.*, case when led.quote_id is not null then coalesce(led.paid, 0) else coalesce(msp.paid, 0) end as paid,
             led.quote_id is not null as has_led, coalesce(msp.paid, 0) as ms_paid, coalesce(set480.amt, 0) as adj, coalesce(set480.ex, 0) as ex480
        from q left join led on led.quote_id = q.id left join msp on msp.quote_id = q.id left join set480 on set480.quote_id = q.id
    ), y as (
      select m.id, m.quote_id, m.label, m.due_date, m.amount, m.status as mstatus, e.code, e.title, e.client, e.cur,
             greatest(e.paid + e.adj + e.ex480 - e.ms_paid, 0) as pool,
             coalesce(sum(case when m.status in ('paid', 'waived') then 0 else greatest(m.amount, 0) end)   -- r305-0480: open rows only, oldest due first
                              over (partition by m.quote_id order by m.due_date nulls last, m.seq, m.created_at, m.id
                                    rows between unbounded preceding and 1 preceding), 0) as prior_amt
        from public.payment_milestones m
        join ev e on e.id = m.quote_id and e.status = 'confirmed'
       where m.org_id = v_org
    ), z as (
      select y.*, case when y.mstatus = 'paid' then y.amount when y.mstatus = 'waived' then 0
                       else least(greatest(y.pool - y.prior_amt, 0), y.amount) end as mpaid
        from y
    ), od as (
      select z.*, (v_today - z.due_date) as late,
             case when v_today - z.due_date <= 7 then '1-7' when v_today - z.due_date <= 30 then '8-30'
                  when v_today - z.due_date <= 60 then '31-60' else '60+' end as bucket
        from z
       where z.due_date is not null and z.due_date < v_today and z.mstatus not in ('waived', 'paid') and z.amount - z.mpaid > 0.005
    )
    select (select count(*) from od),
           (select coalesce(jsonb_agg(jsonb_build_object('currency', s.cur, 'count', s.n, 'balance', s.b, 'oldest_days', s.o) order by s.cur), '[]'::jsonb)
              from (select od.cur, count(*) as n, sum(od.amount - od.mpaid) as b, max(od.late) as o from od group by od.cur) s),
           (select coalesce(jsonb_agg(jsonb_build_object('bucket', s.bucket, 'currency', s.cur, 'count', s.n, 'balance', s.b)
                     order by s.cur, s.k), '[]'::jsonb)
              from (select od.bucket, od.cur, count(*) as n, sum(od.amount - od.mpaid) as b,
                           case od.bucket when '1-7' then 1 when '8-30' then 2 when '31-60' then 3 else 4 end as k
                      from od group by od.bucket, od.cur) s),
           (select coalesce(jsonb_agg(o order by (o ->> 'due_date'), (o ->> 'code')), '[]'::jsonb) from (
              select jsonb_build_object('quote_id', od.quote_id, 'milestone_id', od.id, 'code', od.code, 'title', od.title,
                       'client', nullif(btrim(coalesce(od.client ->> 'name', '')), ''), 'label', od.label, 'due_date', od.due_date,
                       'amount', od.amount, 'paid', od.mpaid, 'balance', od.amount - od.mpaid, 'currency', od.cur,
                       'days_late', od.late) as o
                from od order by od.due_date, od.code limit 10) s)
      into v_od_n, v_od_cur, v_od_age, v_od_list;
    v_pay := jsonb_build_object(
      'overdue', jsonb_build_object('count', v_od_n, 'by_currency', v_od_cur, 'ageing', v_od_age, 'list', v_od_list),
      'timing', public._r405_timing(v_org, v_tz, p_from, p_to),
      'timing_prev', public._r405_timing(v_org, v_tz, v_prev[1], v_prev[2]));
  end if;

  return jsonb_build_object(
    'from', p_from, 'to', p_to, 'prev_from', v_prev[1], 'prev_to', v_prev[2], 'today', v_today, 'currency', v_cur,
    'finance', v_fin, 'leads', v_leads, 'quotes', v_quotes,
    'funnel', jsonb_build_object('cur', v_cur_f, 'prev', v_prev_f),
    'sources', v_sources, 'months', v_months, 'upcoming', v_up,
    'packages', jsonb_build_object('list', v_pk, 'without', v_pk_none),
    'cancellations', jsonb_build_object('reasons', v_cx, 'no_reason', v_cx_none),
    'payments', v_pay);
end $function$;
create or replace function public.dashboard_due_today()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- dashboard-due-today-0121
declare
  v_org uuid := public.current_org_id();
  v_tz text; v_cur text; v_today date; v_out jsonb;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('finance', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata'),
         case when upper(coalesce(o.currency, '')) ~ '^[A-Z]{3}$' then upper(o.currency) else 'INR' end
    into v_tz, v_cur from public.organizations o where o.id = v_org;
  v_tz := coalesce(v_tz, 'Asia/Kolkata'); v_cur := coalesce(v_cur, 'INR');
  begin perform now() at time zone v_tz; exception when others then v_tz := 'Asia/Kolkata'; end;
  v_today := (now() at time zone v_tz)::date;

  with q as (
    select q.id, q.code, q.title, q.client, q.status,
           case when upper(coalesce(q.currency, '')) ~ '^[A-Z]{3}$' then upper(q.currency) else v_cur end as cur
      from public.quotes q
     where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
  ), led as (
    select p.quote_id, sum(p.amount) filter (where p.status = 'paid') as paid from public.quote_payments p
     where p.org_id = v_org group by p.quote_id
  ), msp as (
    select m.quote_id, sum(m.amount) as paid from public.payment_milestones m
     where m.org_id = v_org and m.status = 'paid' group by m.quote_id
  ), set480 as (   -- r305-0480: client TDS settles a bill, a refund that gave back an overpayment does not count as paid
    select x.quote_id, sum(x.amt) as amt, sum(x.ex) as ex from (
      select t.quote_id, t.amount as amt, 0 as ex from public.client_tds t where t.org_id = v_org
      union all
      select f.quote_id, -public._r480_settled(f.quote_id), public._r480_sched_paid(f.quote_id) - public._r480_paid_net(f.quote_id) from (select distinct r.quote_id from public.event_refunds r
        where r.org_id = v_org and r.kind = 'refund' and r.status = 'processed') f) x group by x.quote_id
  ), y as (
    select m.id, m.quote_id, m.label, m.due_date, m.amount, m.status as mstatus, q.code, q.title, q.client, q.cur,
           greatest(case when led.quote_id is not null then coalesce(led.paid, 0) else coalesce(msp.paid, 0) end + coalesce(set480.amt, 0) + coalesce(set480.ex, 0) - coalesce(msp.paid, 0), 0) as pool,
           coalesce(sum(case when m.status in ('paid', 'waived') then 0 else greatest(m.amount, 0) end)   -- r305-0480: open rows only, oldest due first
                              over (partition by m.quote_id order by m.due_date nulls last, m.seq, m.created_at, m.id
                                    rows between unbounded preceding and 1 preceding), 0) as prior_amt
      from public.payment_milestones m
      join q on q.id = m.quote_id
      left join led on led.quote_id = m.quote_id left join msp on msp.quote_id = m.quote_id left join set480 on set480.quote_id = m.quote_id
     where m.org_id = v_org
  ), z as (
    select y.*, case when y.mstatus = 'paid' then y.amount when y.mstatus = 'waived' then 0
                     else least(greatest(y.pool - y.prior_amt, 0), y.amount) end as mpaid
      from y
  )
  select coalesce(jsonb_agg(jsonb_build_object('quote_id', s.quote_id, 'milestone_id', s.id, 'code', s.code, 'title', s.title,
           'client', nullif(btrim(coalesce(s.client ->> 'name', '')), ''), 'label', s.label, 'due_date', s.due_date,
           'amount', s.amount, 'paid', s.mpaid, 'balance', s.amount - s.mpaid, 'currency', s.cur) order by s.code), '[]'::jsonb)
    into v_out
    from (select * from z
           where z.due_date = v_today and z.mstatus not in ('waived', 'paid') and z.amount - z.mpaid > 0.005
           order by z.code limit 20) s;
  return jsonb_build_object('today', v_today, 'currency', v_cur, 'due_today', v_out);
end $function$;
create or replace function public.insights_events(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_org uuid := public.current_org_id();
  v_fin boolean;
  v_tz text;
  v_from date := coalesce(p_from, date '2000-01-01');
  v_to date := coalesce(p_to, date '2100-12-31');
  v_rows jsonb;
begin
  -- insights-events-0077 + r4-0082: soft-deleted events excluded + per-currency-0094
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('insights', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  if v_to < v_from then raise exception 'the end date is before the start date' using errcode = '22023'; end if;
  v_fin := public.has_area('finance', 'view');
  select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata') into v_tz from public.organizations o where o.id = v_org;
  begin perform now() at time zone v_tz; exception when others then v_tz := 'Asia/Kolkata'; end;

  with ev0 as (
    select q.id, q.code, q.title, coalesce(q.lifecycle_stage, 'quote') as stage,
           coalesce(q.event_date, (q.created_at at time zone v_tz)::date) as d,
           coalesce(nullif(upper(btrim(q.currency)), ''), 'INR') as cur,
           case when (q.pricing ->> 'total') ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then (q.pricing ->> 'total')::numeric else 0 end as base
      from public.quotes q
     where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
       and coalesce(q.event_date, (q.created_at at time zone v_tz)::date) between v_from and v_to
       and coalesce(q.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
  ), ev as (
    select e.*,
      e.base + coalesce((select sum(c.price_delta) from public.change_requests c
                          where c.quote_id = e.id and c.org_id = v_org and c.status = 'approved'), 0) as revenue,
      coalesce((select sum(coalesce(k.actual, k.estimated)) from public.event_costs k where k.quote_id = e.id and k.org_id = v_org), 0)
        + coalesce((select sum(c.cost_delta) from public.change_requests c
                     where c.quote_id = e.id and c.org_id = v_org and c.status = 'approved'), 0)
        + coalesce((select sum(b.cost) from public.event_resources b
                     where b.quote_id = e.id and b.org_id = v_org and b.status <> 'cancelled' and b.cost is not null
                       and not exists (select 1 from public.event_costs k2 where k2.quote_id = e.id and k2.booking_id = b.id)), 0)
        + coalesce((select sum(x.amount) from public.expense_claims x
                     where x.quote_id = e.id and x.org_id = v_org and x.status = 'paid'), 0) as cost,
      case
        when exists (select 1 from public.quote_payments p where p.quote_id = e.id and p.org_id = v_org)
          then coalesce((select sum(p.amount) from public.quote_payments p where p.quote_id = e.id and p.org_id = v_org and p.status = 'paid'), 0)
        else coalesce((select sum(m.amount) from public.payment_milestones m where m.quote_id = e.id and m.org_id = v_org and m.status = 'paid'), 0)
      end as collected
    from ev0 e
  ), ev1 as (   -- r305-0480: client TDS settles a bill, money given back for a lower price does not
    select ev.*, ev.collected + public._r372_tds(ev.id) - public._r480_settled(ev.id) as settled from ev
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'code', code, 'title', title, 'date', d, 'stage', stage, 'currency', cur,
           'revenue', case when v_fin then revenue end,
           'cost', case when v_fin then cost end,
           'profit', case when v_fin then revenue - cost end,
           'margin_pct', case when v_fin and revenue <> 0 then round((revenue - cost) / revenue * 100) end,
           'collected', case when v_fin then collected end,
           'outstanding', case when v_fin then case when revenue - settled > 0.5 then revenue - settled else 0 end end)
         order by d, code), '[]'::jsonb)
    into v_rows
    from (select * from ev1 order by d, code limit 1000) s;

  return jsonb_build_object('from', v_from, 'to', v_to, 'finance', v_fin, 'events', v_rows);
end $function$;
create or replace function public.insights_event_costs(p_from date, p_to date)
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
      'cost_total', round(v_total, 2),
      'cost_estimated', m -> 'cost_estimated', 'cost_actual', m -> 'cost_actual', 'accuracy_pct', m -> 'accuracy_pct',
      'profit', round(v_net, 2), 'margin_pct', case when v_rev <> 0 then round(v_net / v_rev * 100) end,
      'collected', round(v_col, 2), 'outstanding', case when v_rev + v_tax - v_col - public._r372_tds(q.id) + public._r480_settled(q.id) > 0.5   /* r305-0480 */
                          then round(v_rev + v_tax - v_col - public._r372_tds(q.id) + public._r480_settled(q.id), 2) else 0 end));
  end loop;
  return jsonb_build_object('from', v_from, 'to', v_to, 'finance', true, 'events', v_rows);
end $function$;
create or replace function public._a46_tg_money_freeze()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tbl  text := tg_table_name;
  n      jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  o      jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_os   text  := o ->> 'status';
  v_ns   text  := n ->> 'status';
  v_me   uuid  := auth.uid();
  v_frozen boolean;
  v_closed boolean;
  v_lock text;
begin
  -- security definer: current_user is the owner here, so read the caller from the JWT role
  if coalesce(auth.jwt() ->> 'role', '') not in ('anon', 'authenticated') then
    return coalesce(new, old);
  end if;

  -- ---------------------------------------------------------------- expense_claims
  if v_tbl = 'expense_claims' then
    if tg_op = 'INSERT' then
      if coalesce(v_ns, 'pending') <> 'pending' then
        raise exception 'A new expense claim starts as pending - approve it as a separate step.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
      if n ? 'created_by' then new := jsonb_populate_record(new, jsonb_build_object('created_by', v_me)); end if;
      return new;
    end if;
    v_frozen := v_os in ('approved', 'paid', 'rejected');
    if tg_op = 'DELETE' then
      if v_frozen then
        raise exception 'An approved, paid or rejected expense claim can''t be deleted - add a correcting claim instead.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
      return old;
    end if;
    if (n -> 'created_by') is distinct from (o -> 'created_by') then
      raise exception 'Who entered an expense claim can''t be changed.' using errcode = '42501', hint = 'money_frozen';
    end if;
    if v_frozen and public._a46_changed(n, o, array['who', 'description', 'amount', 'quote_id', 'org_id']) then
      raise exception 'This expense claim is % and locked - its amount and details can''t be changed. Add a correcting claim instead.', v_os
        using errcode = '42501', hint = 'money_frozen';
    end if;
    if v_ns is distinct from v_os then
      if not ((v_os = 'pending'  and v_ns in ('approved', 'paid', 'rejected'))
           or (v_os = 'approved' and v_ns in ('paid', 'rejected'))) then
        raise exception 'An expense claim that is % can''t be moved to %.', coalesce(v_os, 'unset'), coalesce(v_ns, 'unset')
          using errcode = '42501', hint = 'money_frozen';
      end if;
      if not public.has_area('finance', 'edit') then
        raise exception 'not authorized' using errcode = '42501';
      end if;
      if v_ns in ('approved', 'paid') and (o ->> 'created_by') is not null
         and (o ->> 'created_by') = v_me::text and coalesce(public.user_role(), '') <> 'admin' then
        raise exception 'Someone else must approve or pay an expense claim you entered.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
    end if;
    return new;
  end if;

  -- ---------------------------------------------------------------- change_requests
  if v_tbl = 'change_requests' then
    if tg_op = 'INSERT' then
      if coalesce(v_ns, 'requested') <> 'requested' then
        raise exception 'A new change request starts as requested - approve it as a separate step.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
      if n ? 'created_by' then new := jsonb_populate_record(new, jsonb_build_object('created_by', v_me)); end if;
      return new;
    end if;
    v_frozen := v_os in ('approved', 'rejected');
    if tg_op = 'DELETE' then
      if v_frozen then
        raise exception 'A decided change request can''t be deleted - add a new change request instead.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
      return old;
    end if;
    if (n -> 'created_by') is distinct from (o -> 'created_by') then
      raise exception 'Who entered a change request can''t be changed.' using errcode = '42501', hint = 'money_frozen';
    end if;
    if v_frozen and (v_ns is distinct from v_os
         or public._a46_changed(n, o, array['title', 'detail', 'price_delta', 'cost_delta', 'quote_id', 'org_id', 'decided_at'])) then
      raise exception 'This change request is % and locked - add a new change request instead.', v_os
        using errcode = '42501', hint = 'money_frozen';
    end if;
    if v_ns is distinct from v_os then
      if not (v_os = 'requested' and v_ns in ('approved', 'rejected')) then
        raise exception 'A change request that is % can''t be moved to %.', coalesce(v_os, 'unset'), coalesce(v_ns, 'unset')
          using errcode = '42501', hint = 'money_frozen';
      end if;
      if not public.has_area('finance', 'edit') then
        raise exception 'not authorized' using errcode = '42501';
      end if;
    end if;
    return new;
  end if;

  -- ---------------------------------------------------------------- event_costs
  if v_tbl = 'event_costs' then
    -- r305-0480: wait for a close that is running (it holds the events money lock), then look again
    for v_lock in select distinct x::text from unnest(array[(n ->> 'quote_id')::uuid, (o ->> 'quote_id')::uuid]) x where x is not null order by 1 loop
      perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || v_lock, 0));
    end loop;
    if to_regclass('public.event_closure') is not null then
      execute 'select exists (select 1 from public.event_closure c where c.quote_id = any($1) and c.closed_at is not null)'
        into v_closed
        using array_remove(array[(n ->> 'quote_id')::uuid, (o ->> 'quote_id')::uuid], null);
      if coalesce(v_closed, false) then
        raise exception 'This event is closed - its cost lines are locked. Re-open the event from its Closure page to change them.'
          using errcode = '42501', hint = 'money_frozen';
      end if;
    end if;
    return coalesce(new, old);
  end if;

  return coalesce(new, old);
end $function$;
create or replace function public._r282_tg_cr_approval()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r32-0282 BIZ-01: no self-approval (an admin only when the studio has no other admin), a price decrease needs
-- Approve discounts (matrix area discount_approve, edit, admin always), every approval is logged
-- R32b (R2-BIZ low): an approval that would leave the invoice (quote total + approved changes) below what the client
-- has already paid (net of refunds) is refused - record a refund first, the same rule as a quotes own total
declare v_me uuid := auth.uid(); v_role text := coalesce(public.user_role(), ''); v_self boolean;
        v_inv numeric; v_paid numeric;
begin
  if not public._r282_api_caller() then return new; end if;
  if new.status is not distinct from old.status or new.status <> 'approved' then return new; end if;
  -- r305-0480: every approval waits for a close that is running, then looks again if the event is closed
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || old.quote_id::text, 0));
  if public._r282_event_closed(old.quote_id) then
    raise exception 'This event is closed - re-open it first (an admin can re-open it from its Closure page).'
      using errcode = '42501', hint = 'event_closed';
  end if;
  v_self := old.created_by is not null and old.created_by = v_me;
  if v_self and not (v_role = 'admin' and not exists (
        select 1 from public.profiles p where p.org_id = old.org_id and p.role = 'admin' and p.id <> v_me)) then
    raise exception 'Someone else must approve a change request you entered.' using errcode = '42501', hint = 'self_approval';
  end if;
  if coalesce(new.price_delta, 0) < 0 and not public.has_area('discount_approve', 'edit') then
    raise exception 'Only an admin (or a role allowed to approve discounts) can approve a change that lowers the price.'
      using errcode = '42501', hint = 'discount_approval';
  end if;
  if coalesce(new.price_delta, 0) < 0 then
    v_inv := public.helm_invoice_total(old.quote_id) + coalesce(new.price_delta, 0);
    v_paid := public.helm_total_paid(old.quote_id, null, null)
              - coalesce((select sum(r.amount) from public.event_refunds r
                           where r.quote_id = old.quote_id and r.kind = 'refund' and r.status in ('approved', 'processed')), 0);
    if v_paid > 0 and v_inv < v_paid - 0.5 then
      raise exception 'Approving this change would make the invoice (%) lower than what the client has already paid (%) - record a refund first.',
        round(v_inv, 2), round(v_paid, 2) using errcode = '23514', hint = 'below_paid';
    end if;
  end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
    values (v_me, (select u.email from auth.users u where u.id = v_me), 'change_request_approved', 'change_requests',
            old.id::text, old.quote_id,
            jsonb_build_object('price_delta', new.price_delta, 'cost_delta', new.cost_delta, 'title', left(coalesce(new.title, ''), 200),
                               'created_by', old.created_by, 'self_approved', v_self, 'role', v_role),
            old.org_id);
  return new;
end $function$;
create or replace function public._r372_cfg(p_org uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- r189-money-0372: the money rules of a studio, every default when it never saved them
  select jsonb_build_object(
    'ot_enabled', coalesce(s.ot_enabled, false), 'ot_mode', coalesce(s.ot_mode, 'multiplier'),
    'ot_multiplier', coalesce(s.ot_multiplier, 1.5), 'ot_rate', s.ot_rate,
    'std_hours', coalesce(s.std_hours, nullif((public._r25_crew_cfg(p_org) ->> 'dayHours')::numeric, 0), 8), 'std_hours_set', s.std_hours,
    'half_day', coalesce(s.half_day, false),
    'allowance_enabled', coalesce(s.allowance_enabled, false), 'allowance_default', coalesce(s.allowance_default, 0),
    'tds_enabled', coalesce(s.tds_enabled, public._r447_gst(p_org)), 'tds_rate', coalesce(s.tds_rate, 2), 'tds_section', coalesce(s.tds_section, '194C'),
    'cancelled_in_pnl', coalesce(s.cancelled_in_pnl, false),
    'gap_pct', coalesce(s.gap_pct, 10), 'gap_abs', coalesce(s.gap_abs, 10000),
    'unplanned_tag', coalesce(s.unplanned_tag, true), 'late_adjust', coalesce(s.late_adjust, 'reopen'),
    'freeze_closed', coalesce(s.freeze_closed, true), 'saved', s.org_id is not null, 'updated_at', s.updated_at)
  from (select 1) one left join public.money_settings s on s.org_id = p_org;
$function$;
create or replace function public.vendor_bill_pay(p_bill uuid, p_amount numeric, p_tds numeric, p_tds_section text, p_paid_on date, p_method text, p_reference text, p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r190-0373: Finance edit, own studio. Idempotent (same key = the same payment, never twice). Never more than what is
-- open. TDS (optional) is its own payout row (source tds + section): the bill counts as settled, every paid sum stays right.
declare v_org uuid := public.current_org_id(); b public.vendor_bills; v_key text := nullif(btrim(coalesce(p_key, '')), '');
        v_amt numeric := round(coalesce(p_amount, 0), 2); v_tds numeric := round(coalesce(p_tds, 0), 2); v_open numeric;
        v_sec text := nullif(upper(btrim(coalesce(p_tds_section, ''))), ''); v_row public.vendor_payouts; v_trow public.vendor_payouts;
        v_method text := left(nullif(btrim(coalesce(p_method, '')), ''), 40); v_ref text := left(nullif(btrim(coalesce(p_reference, '')), ''), 120);
        v_day date; c jsonb; v_cash numeric; v_warn jsonb := '[]'::jsonb; v_closed boolean; v_today date;
begin
  if auth.uid() is null or v_org is null or not public.has_area('finance', 'edit') then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if v_key is not null and length(v_key) > 90 then raise exception 'idempotency key too long' using errcode = '22023'; end if; if v_key is not null then perform pg_advisory_xact_lock(hashtextextended('helm:vpay:' || coalesce(v_org::text, '') || ':' || v_key, 0)); end if; /* r218-0390: a parallel request with the same key finishes first */
  if v_key is not null then
    select * into v_row from public.vendor_payouts p where p.org_id = v_org and p.idempotency_key = v_key;
    if found then
      if v_row.bill_id <> p_bill then raise exception 'idempotency key already used for another bill' using errcode = '22023'; end if;
      select * into v_trow from public.vendor_payouts p where p.org_id = v_org and p.idempotency_key = v_key || ':tds';
      return jsonb_build_object('ok', true, 'duplicate', true, 'payout', to_jsonb(v_row),
                                'tds_payout', case when v_trow.id is not null then to_jsonb(v_trow) end, 'warnings', '[]'::jsonb);
    end if;
    if exists (select 1 from public.vendor_payouts p where p.org_id = v_org and p.idempotency_key = v_key || ':tds') then
      return jsonb_build_object('ok', true, 'duplicate', true, 'warnings', '[]'::jsonb);
    end if;
  end if;
  select * into b from public.vendor_bills x where x.id = p_bill and x.org_id = v_org for update;
  if not found then raise exception 'bill not found' using errcode = 'P0002'; end if;
  if b.status = 'void' then raise exception 'This bill is void.' using errcode = '22023'; end if;
  if v_amt < 0 or v_tds < 0 then raise exception 'Amounts cannot be below zero.' using errcode = '22023'; end if;
  if v_amt + v_tds <= 0 then raise exception 'Enter an amount above zero.' using errcode = '22023'; end if;
  if v_tds > 0 then
    if v_sec is null or v_sec !~ '^19[0-9][A-Z]{0,3}$' then
      raise exception 'Give the TDS section (for example 194C).' using errcode = '22023'; end if;
    if v_tds > b.amount * 0.35 then raise exception 'That TDS looks too high for this bill - check the amount.' using errcode = '22023'; end if;
  end if;
  v_today := public._a198_org_today(v_org);
  v_day := coalesce(p_paid_on, v_today);
  if v_day > v_today + 1 then raise exception 'The payment date is in the future.' using errcode = '22023'; end if;
  v_open := public._r373_open(b.id);
  if v_amt + v_tds > v_open + 0.005 then
    raise exception 'That would overpay the bill: only % is left to pay.', to_char(v_open, 'FM999999999990.00') using errcode = '22023';
  end if;
  v_closed := exists (select 1 from public.event_closure ec where ec.quote_id = b.quote_id and ec.closed_at is not null);
  if v_amt > 0 then
    insert into public.vendor_payouts(bill_id, org_id, amount, paid_on, method, reference, idempotency_key, source)
    values (b.id, v_org, v_amt, v_day, v_method, v_ref, v_key, 'manual')
    returning * into v_row;
  end if;
  if v_tds > 0 then
    insert into public.vendor_payouts(bill_id, org_id, amount, paid_on, method, reference, idempotency_key, source, tds_section, payout_ref)
    values (b.id, v_org, v_tds, v_day, 'TDS ' || v_sec, v_ref, case when v_key is not null then v_key || ':tds' end, 'tds', v_sec, v_row.id)
    returning * into v_trow;
  end if;
  -- cash over the studio limit to one vendor in one day (Section 40A(3)): a warning, never a block
  c := public._r373_cfg(v_org);
  if v_amt > 0 and public._r447_gst(v_org) and coalesce(v_method, '') ~* '^cash' and   -- r305-0480: India only
     coalesce((c ->> 'cash_limit')::numeric, 10000) > 0 then
    select coalesce(sum(p.amount), 0) into v_cash
      from public.vendor_payouts p join public.vendor_bills x on x.id = p.bill_id
     where p.org_id = v_org and p.paid_on = v_day and coalesce(p.source, 'manual') = 'manual' and coalesce(p.method, '') ~* '^cash'
       and ((b.vendor_id is not null and x.vendor_id = b.vendor_id) or (b.vendor_id is null and x.id = b.id));
    if v_cash > (c ->> 'cash_limit')::numeric then
      v_warn := v_warn || jsonb_build_array(jsonb_build_object('code', 'cash_limit', 'total', v_cash, 'limit', (c ->> 'cash_limit')::numeric,
        'text', 'Cash paid to this vendor today is ' || public._r373_money(v_cash, b.currency) || ', over the '
                || public._r373_money((c ->> 'cash_limit')::numeric, b.currency) || ' limit. Cash above the limit to one person in a day may not count as a business expense (Section 40A(3)) - pay by bank or UPI next time.'));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'duplicate', false, 'payout', case when v_row.id is not null then to_jsonb(v_row) end,
    'tds_payout', case when v_trow.id is not null then to_jsonb(v_trow) end,
    'paid', b.amount - v_open + v_amt + v_tds, 'balance', greatest(0, v_open - v_amt - v_tds),
    'after_close', v_closed, 'warnings', v_warn);
end $function$;
create or replace function public.vendor_invoice_review(p_id uuid, p_action text, p_note text DEFAULT NULL::text, p_opts jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id(); v_me uuid := auth.uid(); i public.vendor_invoices; r public.vendor_requests;
  v_note text := public._vr256_clean(p_note, 500); k text; v_claim boolean; v_tdss text; v_tdsa numeric; v_due date; v_over boolean := false;
  v_appr numeric; v_bill uuid; v_label text; o jsonb := coalesce(p_opts, '{}'::jsonb);
begin
  if v_me is null or v_org is null or not public._vr256_can('review') then raise exception 'not authorized' using errcode = '42501'; end if;
  if coalesce(public._trial_locked(v_org), false) then raise exception 'This studio is read-only' using errcode = '25006'; end if;
  if p_action is null or p_action not in ('approve', 'query', 'reject') then raise exception 'unknown action' using errcode = '22023'; end if;
  if jsonb_typeof(o) <> 'object' then raise exception 'options must be an object' using errcode = '22023'; end if;
  for k in select jsonb_object_keys(o) loop
    if k not in ('gst_claimable', 'tds_section', 'tds_amount', 'allow_over', 'due_date') then raise exception 'unknown option %', k using errcode = '22023'; end if;
  end loop;
  if coalesce(v_note, '') ~ '[<>]' then raise exception 'note: no < or >' using errcode = '22023'; end if;
  if p_action in ('query', 'reject') and char_length(coalesce(v_note, '')) < 3 then
    raise exception 'tell the vendor what is wrong (3-500 characters)' using errcode = '22023'; end if;
  select * into i from public.vendor_invoices x where x.id = p_id and x.org_id = v_org for update;
  if i.id is null then raise exception 'invoice not found' using errcode = 'P0002'; end if;
  if i.status <> 'submitted' then raise exception 'this invoice was already reviewed' using errcode = '22023'; end if;
  select * into r from public.vendor_requests x where x.id = i.request_id for update;
  v_label := public._vr256_label(v_me);
  if p_action = 'approve' then
    if o ? 'gst_claimable' and jsonb_typeof(o -> 'gst_claimable') not in ('boolean', 'null') then raise exception 'gst_claimable must be true, false or empty' using errcode = '22023'; end if;
    v_claim := case when jsonb_typeof(o -> 'gst_claimable') = 'boolean' then (o ->> 'gst_claimable')::boolean end;
    v_tdss := nullif(upper(btrim(coalesce(o ->> 'tds_section', ''))), '');
    if v_tdss is not null and v_tdss !~ '^19[0-9][A-Z]{0,3}$' then raise exception 'TDS section looks wrong (e.g. 194C, 194J)' using errcode = '22023'; end if;
    if o ? 'tds_amount' and jsonb_typeof(o -> 'tds_amount') not in ('number', 'null') then raise exception 'TDS amount must be a number' using errcode = '22023'; end if;
    v_tdsa := case when jsonb_typeof(o -> 'tds_amount') = 'number' then round((o ->> 'tds_amount')::numeric, 2) end;
    if v_tdsa is not null and (v_tdsa < 0 or v_tdsa > i.total_amount) then raise exception 'TDS cannot be more than the invoice' using errcode = '22023'; end if;
    if v_tdsa is not null and v_tdsa > 0 and v_tdss is null then raise exception 'pick the TDS section' using errcode = '22023'; end if;
    if nullif(o ->> 'due_date', '') is not null then
      begin v_due := (o ->> 'due_date')::date; exception when others then raise exception 'bad due date' using errcode = '22023'; end;
      if v_due < i.invoice_date or v_due > i.invoice_date + 365 then raise exception 'the due date must be within a year of the invoice date' using errcode = '22023'; end if;
    end if;
    v_over := coalesce((o ->> 'allow_over')::boolean, false);
    select coalesce(sum(x.taxable_amount), 0) into v_appr   -- r305-0480: agreed prices are before tax (the 0452 rule)
      from public.vendor_invoices x where x.request_id = i.request_id and x.status = 'approved';
    if v_appr + i.taxable_amount > r.agreed_amount + 0.005 and not v_over then
      raise exception 'This takes the vendor to % before tax against % agreed - tick "approve above the agreed amount" to go ahead.',
        trim(to_char(v_appr + i.taxable_amount, 'FM999999999990.00')), trim(to_char(r.agreed_amount, 'FM999999999990.00'))
        using errcode = '23514', hint = 'over_agreed'; end if;
    -- the bill: the 0246 ledger counts it as the Actual cost of the booking (claimable GST leaves the margin)
    insert into public.vendor_bills(org_id, quote_id, booking_id, vendor_id, bill_no, bill_date, description, amount, due_date,
        gst_amount, gst_claimable, created_by, currency) /* r259-0447 */
      values (v_org, i.quote_id,
        case when exists (select 1 from public.event_resources b where b.id = i.booking_id and b.org_id = v_org and b.quote_id = i.quote_id) then i.booking_id end,
        i.vendor_id, i.invoice_no, i.invoice_date,
        left('Vendor invoice via Helm link: ' || r.what || coalesce(' (GSTIN ' || i.vendor_gstin || ')', ''), 500),
        i.total_amount, v_due, round(i.cgst + i.sgst + i.igst + coalesce(i.tax_amount, 0), 2), case when coalesce(i.tax_amount, 0) > 0 then coalesce(v_claim, false) else v_claim end, v_me, public._r447_cur(v_org, i.quote_id))
      returning id into v_bill;
    update public.vendor_invoices set status = 'approved', reviewed_at = now(), reviewed_by = v_me, review_note = v_note, bill_id = v_bill,
        gst_claimable = v_claim, tds_section = v_tdss, tds_amount = v_tdsa
     where id = i.id returning * into i;
    perform public._vr256_log(r.id, v_org, 'invoice_approved', 'Invoice ' || i.invoice_no || ' approved' || case when v_appr + i.taxable_amount > r.agreed_amount + 0.005 then ' (above the agreed amount)' else '' end
      || coalesce(' - ' || v_note, ''), 'user', v_me, v_label);
  else
    update public.vendor_invoices set status = case when p_action = 'query' then 'queried' else 'rejected' end,
        reviewed_at = now(), reviewed_by = v_me, review_note = v_note
     where id = i.id returning * into i;
    perform public._vr256_log(r.id, v_org, case when p_action = 'query' then 'invoice_queried' else 'invoice_rejected' end,
      'Invoice ' || i.invoice_no || ': ' || v_note, 'user', v_me, v_label);
  end if;
  return public._vr256_inv(i, true);
end $function$;
create or replace function public._vr256_row__pre0447(p_r vendor_requests)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_money boolean := public._vr256_can('money'); v jsonb; v_inv jsonb; v_billed numeric; v_appr numeric; v_taxable numeric;
begin
  select coalesce(jsonb_agg(public._vr256_inv(i, true) order by i.submitted_at), '[]'::jsonb),
         coalesce(sum(i.total_amount) filter (where i.status in ('submitted', 'queried', 'approved')), 0),
         coalesce(sum(i.total_amount) filter (where i.status = 'approved'), 0),
         coalesce(sum(i.taxable_amount) filter (where i.status in ('submitted', 'queried', 'approved')), 0)   -- r305-0480
    into v_inv, v_billed, v_appr, v_taxable
    from public.vendor_invoices i where i.request_id = p_r.id and i.org_id = p_r.org_id;
  v := jsonb_build_object('id', p_r.id, 'quote_id', p_r.quote_id, 'vendor_id', p_r.vendor_id, 'vendor_name', p_r.vendor_name,
    'contact_email', p_r.contact_email, 'contact_phone', p_r.contact_phone, 'booking_id', p_r.booking_id,
    'what', p_r.what, 'qty', p_r.qty, 'when_at', p_r.when_at, 'when_text', public._dl241_when(p_r.when_at, p_r.org_id),
    'where_text', p_r.where_text, 'details', p_r.details, 'respond_by', p_r.respond_by,
    'respond_by_text', public._dl241_when(p_r.respond_by, p_r.org_id), 'status', p_r.status, 'response_note', p_r.response_note,
    'responded_text', public._dl241_when(p_r.responded_at, p_r.org_id), 'responded_via', p_r.responded_via,
    'replaces_id', p_r.replaces_id, 'replaced_by', p_r.replaced_by, 'delivery_id', p_r.delivery_id,
    'no_response', p_r.no_response_at is not null, 'overdue_reply', p_r.status = 'sent' and p_r.respond_by < now(),
    'created_text', public._dl241_when(p_r.created_at, p_r.org_id), 'created_by', public._vr256_label(p_r.created_by),
    'event_title', (select q.title from public.quotes q where q.id = p_r.quote_id),
    'event_code', (select q.code from public.quotes q where q.id = p_r.quote_id),
    'event_date', (select to_char(q.event_date, 'DD/MM/YYYY') from public.quotes q where q.id = p_r.quote_id),
    'invoices_open', (select count(*) from public.vendor_invoices i where i.request_id = p_r.id and i.status = 'submitted'),
    'invoices_queried', (select count(*) from public.vendor_invoices i where i.request_id = p_r.id and i.status = 'queried'),
    'invoices_approved', (select count(*) from public.vendor_invoices i where i.request_id = p_r.id and i.status = 'approved'),
    'emails_queued', (select count(*) from public.vendor_request_sends s where s.request_id = p_r.id and s.channel = 'email' and s.status = 'pending'),
    'emails_sent', (select count(*) from public.vendor_request_sends s where s.request_id = p_r.id and s.channel = 'email' and s.status = 'sent'),
    'can_money', v_money, 'can_assign', public._vr256_can('assign'), 'can_review', public._vr256_can('review'));
  if v_money then
    v := v || jsonb_build_object('agreed_amount', p_r.agreed_amount, 'currency', p_r.currency, 'invoices', v_inv,
      'billed', v_billed, 'approved_total', v_appr, 'over_agreed', v_taxable > p_r.agreed_amount + 0.005);
  else
    v := v || jsonb_build_object('agreed_amount', null, 'invoices', '[]'::jsonb);
  end if;
  return v;
end $function$;
notify pgrst, 'reload schema';
select 'R305 part 2 of 4: every function is in place' as item, count(*) as functions, bool_and(coalesce((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.want, false)) as ok
  from (values
    ('_a46_tg_money_freeze()', '299072a8c623dd45b968787c3eeda716 c5694157f37bce81de853fd91766a60b', '299072a8c623dd45b968787c3eeda716', '', true),
    ('_a49_close_blockers(uuid)', '102f17ef776be5628bc989de65626bb2 f8b7386c7890884d78308e6b223db568', '102f17ef776be5628bc989de65626bb2', '', true),
    ('_a49_close_blockers__pre0372(uuid)', '0c69d28c68f418f38dd547922b10d254 b5456cf7b418b440df36d28c5c0470bc', 'b5456cf7b418b440df36d28c5c0470bc', '', true),
    ('_pkg_paid(uuid)', 'd95dd57191dcc0ea672c4cd18fc76d43 e18620ac5e14104adc088035143359db', 'd95dd57191dcc0ea672c4cd18fc76d43', '', true),
    ('_pst_allocate(uuid)', '0e9fbec64b066869102653f1593fdada 6090a85bf50121e28821f145d7455786', '6090a85bf50121e28821f145d7455786', '', true),
    ('_pst_allocate__pre0372(uuid)', '00540be14654026d12e4d0d760f84671 5efed5f4a9430d45d2842dbdd5b67dcf', '5efed5f4a9430d45d2842dbdd5b67dcf', '', true),
    ('_r21_cost_lines(uuid,uuid)', 'c0bd938043d3ad1f7613e6f970fdd7ee f9be824245baf2a787f60cab2c332aa2', 'c0bd938043d3ad1f7613e6f970fdd7ee', '', true),
    ('_r21_event_money(uuid,uuid,boolean)', '5b7c12f90384896799e825153a266f8d 65231bc204014537ed2ee3eab91a46ab', '65231bc204014537ed2ee3eab91a46ab', '', true),
    ('_r22_close_checks(uuid,uuid)', '922470d7aaafb74454a417aff0bb8ab0 ca5f6ca8326d7760fa335353f47a5515', 'ca5f6ca8326d7760fa335353f47a5515', '', true),
    ('_r282_tg_cr_approval()', 'd55678cd65c76c6d670d816d772a51ee e163b6c83f5216953d27a3f2113f8138', 'd55678cd65c76c6d670d816d772a51ee', '', true),
    ('_r372_cancelled_row(uuid,uuid)', '608bbb6f3986f2170daa0e85f68a047b 8c34ac6c3876930125454d1419d19052', '8c34ac6c3876930125454d1419d19052', '', true),
    ('_r372_cfg(uuid)', '9e6aed13cb1b56475439e6577a982d47 a43a3594a94877a697f5dc001e23d601 a6bcc928846d01f1e99f82774fe47dc2', 'a43a3594a94877a697f5dc001e23d601', '', true),
    ('_r387_event_pnl(uuid,uuid,jsonb)', '38a54ce3850efdba4092f320da5f0f59 40a8f34f9951a0f0db601e8a379dc658', '38a54ce3850efdba4092f320da5f0f59', '', true),
    ('_r404_reverse(uuid,text,text,uuid)', 'c01c7040f7d86eb3938803cd6beab387 d25c8d434983c51da0b1ffd15349ca61', 'c01c7040f7d86eb3938803cd6beab387', '', true),
    ('_r404_room(uuid)', '326307b67b7cae1a505a952be4cf0b4e 7423e2b28ca8c32b9fbdf7b5dc0d10b2', '7423e2b28ca8c32b9fbdf7b5dc0d10b2', '', true),
    ('_r443_left(uuid)', '90772731cb61fbdeb29fcfc37521a326 e97c7435c34162d6d9a9c58a0f8248ef', 'e97c7435c34162d6d9a9c58a0f8248ef', '', true),
    ('_r480_cancelled_money(jsonb,uuid,uuid)', '9ddda1c97a1de0fdd7833d3da7f4ed56', '9ddda1c97a1de0fdd7833d3da7f4ed56', '', false),
    ('_r480_keep(uuid)', 'cc5639feb7f75fe16ca93ea7a2eede33', 'cc5639feb7f75fe16ca93ea7a2eede33', '', false),
    ('_r480_lost_advances(jsonb,uuid,uuid)', '3dd719d146e2778f8b9a580ebd055394', '3dd719d146e2778f8b9a580ebd055394', '', false),
    ('_r480_paid_net(uuid)', 'a426a564d3c31630696d525ff52fc0a7', 'a426a564d3c31630696d525ff52fc0a7', '', false),
    ('_r480_sched_paid(uuid)', '2484974248ca181e20c9fff836ed2019', '2484974248ca181e20c9fff836ed2019', '', false),
    ('_r480_settled(uuid)', '8dcda8488889ee75d69a3280d282401b', '8dcda8488889ee75d69a3280d282401b', '', false),
    ('_r480_tg_keep()', '5ef1cf75ce756ecd2460506d5ad12266', '5ef1cf75ce756ecd2460506d5ad12266', '', false),
    ('_r480_tg_refund_col()', '33ea7733345d27ef154cb198d1531c7c', '33ea7733345d27ef154cb198d1531c7c', '', false),
    ('_vb_event_pnl__pre0246(uuid,uuid)', '38ff7f132f016c1dc1a2a39b63a4d70a b2664a62c2923148e7e35c32a10b2cbc', 'b2664a62c2923148e7e35c32a10b2cbc', '', true),
    ('_vb_event_pnl__pre0372(uuid,uuid)', '97d0b034dbe8a2359368cd289a2c41bb f7d93e72460fcb3902b13f362d15b16c', 'f7d93e72460fcb3902b13f362d15b16c', '', true),
    ('_vr256_row__pre0447(vendor_requests)', '41c911d1bf4a96a072cf24c9a52adcd7 a878de2ad5a75fc54c90a13fa8e4774a', '41c911d1bf4a96a072cf24c9a52adcd7', '', true),
    ('dashboard_due_today()', '9f01d49fd3267460b3fb5f8e96b039a1 ffbc4c105c1ea88d4540c711281f195d', 'ffbc4c105c1ea88d4540c711281f195d', '', true),
    ('dashboard_money_for(integer,text)', '36e246711d0b2794ddf29520d68f9f8b 8fd1253a8e5b32ea8a9d538d42acd35b', '8fd1253a8e5b32ea8a9d538d42acd35b', '', true),
    ('enforce_no_overpayment()', '1182539830f1cb2523e17c480949ebeb 981ac6568223c76574f21e9b9dc91392', '981ac6568223c76574f21e9b9dc91392', '', true),
    ('enforce_no_overpayment_ms()', '8fd0a471952dbded1e3d77c4e69577a3 ffc5e111349422aec8b6876a79994fc7', '8fd0a471952dbded1e3d77c4e69577a3', '', true),
    ('event_money_cash(uuid)', '6f3a5bb35688f575f6a063add8e099c7 f5c0905afba4e808e1d29f743f3c50f1', 'f5c0905afba4e808e1d29f743f3c50f1', '', true),
    ('event_money_header(uuid)', '8dc9826d71d0638b9c67c7e56de52940 eb4afaf24ac70b9eb76df9c227322c65', '8dc9826d71d0638b9c67c7e56de52940', '', true),
    ('insights_event_costs(date,date)', '3df36297907df1c2386b3fbd48850128 6592b45edf29c0de3437b88e242b170a', '3df36297907df1c2386b3fbd48850128', '', true),
    ('insights_events(date,date)', '4f5c5957a285e4ad0d8b1b6bd2b01a27 5060c6ff9a9b5218ab2ff51b9ae7ffb9', '4f5c5957a285e4ad0d8b1b6bd2b01a27', '', true),
    ('insights_overview(date,date,text)', '1de66f9cdd31f9161394bb04bed57b13 c54625d79fa137e2af20558ea409ee8e', 'c54625d79fa137e2af20558ea409ee8e', '', true),
    ('milestone_undo_paid(uuid,text,text)', '6f1d563a8d43c82fdf38708511a038f1 f4a3d36c0a20f618b5ad928e7b8d910f', '6f1d563a8d43c82fdf38708511a038f1', '', true),
    ('payment_schedule_for_quote(uuid)', '3cd30c3ae2a2cf65f714423a7b9aa3b3 5f4c2badd25f5babdf6d4e9b57bdb72f', '5f4c2badd25f5babdf6d4e9b57bdb72f', '', true),
    ('public_payment_schedule(uuid)', '0b5ac9a991ed223d7a6e6c35ba717a77 0b722938ecdf30ef7b56134cc0d42eb1', '0b5ac9a991ed223d7a6e6c35ba717a77', '', true),
    ('public_quote_paid_status__pre0260(uuid)', 'afd2af2b9bb0ec72854fd55ee5522500 d3593d70b45534c34732a98d5cf33988', 'd3593d70b45534c34732a98d5cf33988', '', true),
    ('settle_milestone__pre0282(uuid,text,text)', '2ba8493881f9e147e06b493543549a81 ee5d7fe555bbcf485111ca8ed805af9d', '2ba8493881f9e147e06b493543549a81', '', true),
    ('vendor_bill_pay(uuid,numeric,numeric,text,date,text,text,text)', '326d8e020d3c784a722751d4e34433a0 b4823c38ffed6821193c62988439f441', 'b4823c38ffed6821193c62988439f441', '', true),
    ('vendor_invoice_review(uuid,text,text,jsonb)', '1a0cb640942156933707c0a778924c2d b1f2522161405c1e4acfada00af88338', 'b1f2522161405c1e4acfada00af88338', '', true)) v(f, ok, want, later, must);
commit;
