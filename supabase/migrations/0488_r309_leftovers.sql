-- 0488_r309_leftovers.sql - R309 (17 Dec 2026): the last small problems. Forward-only, safe to run twice. ASCII only.
-- Paste the whole file in the Supabase SQL editor. The last statement answers one row per check.
-- ZERO DATA LOSS: four function bodies only. No table, column, row, index, policy or grant is changed.
--
-- In plain words:
--   1  sync_quote_to_lead - a quote saved without an e-mail used to take over any lead without a quote that had the same NAME, even
--      another person. Now the phone number must be the same too. Without a match the quote gets its own new lead, as always when
--      nothing matches. Unchanged: the lead already linked to the quote, Convert on a lead, and the match by e-mail.
--      Leads that were mixed before stay as they are.
--   2  the crew task link - after too many tries in a minute the answer is now the standard one for too many requests (HTTP 429).
--      It was sent as a server error (HTTP 500). Same limits, same words.
--   3  record_payment / record_settlement_payment - an amount with more than 2 decimals is refused. The pages already round.

-- 1 ----------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.sync_quote_to_lead()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- audit-via-0340 + helm-0478-lead-sync + r309-0488 (a name alone never picks a lead)
declare
  v_name  text := nullif(btrim(NEW.client->>'name'), '');
  v_email text := nullif(btrim(NEW.client->>'email'), '');
  v_phone text := nullif(btrim(NEW.client->>'phone'), '');
  v_tel text := right(ltrim(regexp_replace(coalesce(NEW.client->>'phone', ''), '[^0-9]', '', 'g'), '0'), 9);   -- r309-0488: the same number however it was typed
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
          -- r309-0488: no e-mail on the quote - the name AND the phone must be the lead's (two clients can share a name)
          or (v_email is null and length(v_tel) >= 8 and lower(btrim(coalesce(name,''))) = lower(v_name)
              and right(ltrim(regexp_replace(coalesce(phone,''), '[^0-9]', '', 'g'), '0'), 9) = v_tel) )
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

-- 2 ----------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._work_token_live__pre0260(p_token uuid)
 RETURNS work_tokens
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r309-0488: too many tries answer HTTP 429 (errcode 54000 was sent as HTTP 500)
-- final-1022-0154: rate limit, then the previous checks unchanged
declare v_ip text;
begin
  begin
    v_ip := coalesce(public._r57_trusted_ip(), '');   -- r128-0336: never the first x-forwarded-for value
  exception when others then v_ip := '';
  end;
  if public._a154_hit('t:' || coalesce(p_token::text, ''), 120)
     or (btrim(v_ip) <> '' and public._a154_hit('ip:' || btrim(v_ip), 600)) then
    raise exception 'too many requests - wait a minute and try again' using errcode = 'PT429';
  end if;
  return public._work_token_live__pre0154(p_token);
end $function$;

-- 3 ----------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_payment(p_quote uuid, p_amount numeric, p_method text DEFAULT 'cash'::text, p_receipt_no text DEFAULT NULL::text, p_milestone uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- pay-schedule-0264: the receipt row is written to quote_payments by record_payment__pre0264 (ledger + caps unchanged),
-- then every milestone the money now fully covers is paid
-- r32-0282 BIZ-02: allowed after closing (the closed-event freeze lets this call mark milestones) and logged
declare v_out jsonb; v_n integer := 0; v_closed boolean := public._r282_event_closed(p_quote);
begin
  -- r309-0488: never a part of a paisa (the pages round to 2 decimals, a direct call did not)
  if p_amount is not null and p_amount <> round(p_amount, 2) then
    raise exception 'Enter the amount with at most 2 decimals.' using errcode = '22023';
  end if;
  if v_closed then perform set_config('helm.r282_pay', p_quote::text, true); end if;
  v_out := public.record_payment__pre0264(p_quote, p_amount, p_method, p_receipt_no, p_milestone, p_note, p_idempotency_key);
  if not coalesce((v_out ->> 'idempotent_replay')::boolean, false) then
    begin v_n := public._pst_allocate(p_quote);
    exception when others then v_n := 0; raise warning 'pay-schedule-0264: milestone cover skipped (%)', sqlstate;
    end;
    perform public._r435_paid(p_quote); /* r252-0435 */
    if v_n > 0 then v_out := v_out || jsonb_build_object('milestones_covered', v_n); end if;
    if v_closed then
      insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
        select auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'payment_after_close', 'quote_payments',
               p_quote::text, p_quote, jsonb_build_object('amount', p_amount, 'method', p_method, 'receipt_no', p_receipt_no), q.org_id
          from public.quotes q where q.id = p_quote;
    end if;
  end if;
  if v_closed then perform set_config('helm.r282_pay', '', true); end if;
  return v_out;
end $function$;

-- 3 ----------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_settlement_payment(p_quote uuid, p_amount numeric, p_method text DEFAULT 'cash'::text, p_receipt_no text DEFAULT NULL::text, p_milestone uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- pay-schedule-0264: the receipt row is written to quote_payments by record_settlement_payment__pre0264 (ledger + caps
-- unchanged), then every milestone the money now fully covers is paid
-- r32-0282 R32b R2-BIZ-NEW-3: allowed after closing (the closed-event freeze lets this call mark milestones) and logged
declare v_out jsonb; v_n integer := 0; v_closed boolean := public._r282_event_closed(p_quote);
begin
  -- r309-0488: never a part of a paisa (the pages round to 2 decimals, a direct call did not)
  if p_amount is not null and p_amount <> round(p_amount, 2) then
    raise exception 'Enter the amount with at most 2 decimals.' using errcode = '22023';
  end if;
  if v_closed then perform set_config('helm.r282_pay', p_quote::text, true); end if;
  v_out := public.record_settlement_payment__pre0264(p_quote, p_amount, p_method, p_receipt_no, p_milestone, p_note, p_idempotency_key);
  if not coalesce((v_out ->> 'idempotent_replay')::boolean, false) then
    begin v_n := public._pst_allocate(p_quote);
    exception when others then v_n := 0; raise warning 'pay-schedule-0264: milestone cover skipped (%)', sqlstate;
    end;
    if v_n > 0 then v_out := v_out || jsonb_build_object('milestones_covered', v_n); end if;
    if v_closed then
      insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
        select auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'payment_after_close', 'quote_payments',
               p_quote::text, p_quote, jsonb_build_object('amount', p_amount, 'method', p_method, 'receipt_no', p_receipt_no,
                                                          'milestone', p_milestone, 'via', 'record_settlement_payment'), q.org_id
          from public.quotes q where q.id = p_quote;
    end if;
  end if;
  if v_closed then perform set_config('helm.r282_pay', '', true); end if;
  return v_out;
end $function$;

-- checks ---------------------------------------------------------------------------------------------------------------
select '01 a name alone never picks a lead' as check, position('r309-0488' in p.prosrc) > 0 and p.prosecdef as ok from pg_proc p where p.oid = 'public.sync_quote_to_lead()'::regprocedure
union all select '02 the crew link answers too many requests as 429', position('PT429' in p.prosrc) > 0 from pg_proc p where p.oid = 'public._work_token_live__pre0260(uuid)'::regprocedure
union all select '03 advance: at most 2 decimals', position('r309-0488' in p.prosrc) > 0 from pg_proc p where p.oid = 'public.record_payment(uuid,numeric,text,text,uuid,text,text)'::regprocedure
union all select '04 settlement payment: at most 2 decimals', position('r309-0488' in p.prosrc) > 0 from pg_proc p where p.oid = 'public.record_settlement_payment(uuid,numeric,text,text,uuid,text,text)'::regprocedure
union all select '05 outsiders still cannot call them', not has_function_privilege('anon', 'public.record_payment(uuid,numeric,text,text,uuid,text,text)', 'execute')
  and not has_function_privilege('anon', 'public.record_settlement_payment(uuid,numeric,text,text,uuid,text,text)', 'execute') and not has_function_privilege('authenticated', 'public._work_token_live__pre0260(uuid)', 'execute')
order by 1;
