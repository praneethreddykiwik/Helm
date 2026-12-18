-- 0483 (R305 setup): new free trials get the sample studio again with the closed-event lock on, sample clean-up keeps everything the
-- studio really used, PAN and tax number are hidden from team members without Finance, Helm invoices use the country of the studio,
-- Plan and billing shows the billed currency. Functions only (same signatures, owners and grants). No row is changed. Safe to run twice.

-- 1. New free trials get the sample studio again (the copy was refused by the closed-event lock)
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

-- 2. A sample event the studio really used is kept by every clean-up button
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

-- 3. A sample person, vendor or item used by a real event is switched off and kept, never deleted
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

-- 4. PAN, tax number and mandate reference only for people who edit the account or see Finance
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

-- 5. Helms own invoice uses the studios country, and calls a number a GSTIN only in India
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

-- 6. Settings, Plan and billing shows the price in the currency the studio is billed in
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

-- grants stay as they were (create or replace keeps them). Repeated here so a fresh database is the same.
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
