-- 0479 R305 client side and booking fixes
-- Additive and safe to run twice. Replaces function bodies only (same name, arguments, owner, rights). No row is changed by this file.
-- 1 client-0 and quote-0: a HIGHER price after the advance asks the client again. The booking stays paid and nothing on it is blocked.
-- 2 client-1 and gap_ripple-0: the client pages count approved change requests in the total.
-- 3 client-3: sharing again after the link expired gives a new working link.
-- 4 client-4: the planned payments are shown before the approval (read only, nothing is stored).
-- 5 gap_uae-7: the booklet gets the day of the studio.
-- 6 gap_races-0: accepting a package keeps the price changes made after the client chose.
-- 7 gap_races-1: a cancelled event stays cancelled when money is recorded, and can not be confirmed.
-- 8 gap_races-4: the approval and the TDS entry take the payment lock first, like every payment does.
-- 9 quote-7: saved quotation versions can not be rewritten from the browser.

-- 1 ------------------------------------------------------------------------------------------------------------------
-- true = the price went up AFTER money was received on a paid booking: ask the client, block nothing
create or replace function public._r479_stale_after_paid(p_quote uuid)
 returns boolean language sql stable security definer set search_path to ''
as $function$
  select coalesce((select q.approval_status = 'paid' and coalesce(q.consent_stale, false) and q.consent_stale_at is not null
                          and exists (select 1 from public.quote_payments p where p.quote_id = q.id and p.status = 'paid'
                                         and greatest(p.created_at, p.paid_at) <= q.consent_stale_at)
                     from public.quotes q where q.id = p_quote), false);
$function$;
revoke all on function public._r479_stale_after_paid(uuid) from public, anon, authenticated;
grant execute on function public._r479_stale_after_paid(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.tg_a52_consent_stale()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r305-0479: also after the advance, but then only a HIGHER price asks, and the booking stays paid
declare v_ok numeric; v_new numeric; v_paid boolean := coalesce(old.approval_status, '') = 'paid';
begin
  if new.pricing is not distinct from old.pricing then return new; end if;
  if not (coalesce(old.approval_status, '') in ('approved', 'paid') or coalesce(old.consent_stale, false)) then return new; end if;
  v_ok := public._a52_consent_total(new.id);
  if v_ok is null then return new; end if;
  v_new := public._a52_num(new.pricing -> 'total');
  if v_paid and not coalesce(old.consent_stale, false) and (v_new is null or coalesce(new.status, '') = 'cancelled') then return new; end if;
  if v_new is not distinct from v_ok or (v_paid and v_new < v_ok) then
    if coalesce(old.consent_stale, false) then             -- back to the approved total
      new.consent_stale := false; new.consent_stale_at := null;
      new.consent_stale_prev_total := null; new.consent_stale_new_total := null;
      if new.approval_status = 'sent' then new.approval_status := 'approved'; end if;
    end if;
    return new;
  end if;
  if old.approval_status = 'approved' and new.approval_status = 'approved' then
    new.approval_status := 'sent';
  end if;
  if not coalesce(old.consent_stale, false) then new.consent_stale_at := now(); end if;
  new.consent_stale := true;
  new.consent_stale_prev_total := v_ok;
  new.consent_stale_new_total := v_new;
  insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
    values (auth.uid(), 'consent_stale', 'quotes', new.id::text, new.id,
            jsonb_build_object('approved_total', v_ok, 'new_total', v_new), new.org_id);
  begin
    insert into public.notifications(quote_id, channel, kind, status, detail, org_id)
      values (new.id, 'in_app', 'reapproval_required', 'simulated',
              jsonb_build_object('code', new.code, 'approved_total', v_ok, 'new_total', v_new,
                                 'message', 'Price changed after approval - client must approve again'), new.org_id);
  exception when check_violation then
    insert into public.notifications(quote_id, channel, kind, status, detail, org_id)
      values (new.id, 'email', 'reapproval_required', 'simulated',
              jsonb_build_object('code', new.code, 'approved_total', v_ok, 'new_total', v_new,
                                 'message', 'Price changed after approval - client must approve again'), new.org_id);
  end;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public._a52_assert_fresh(p_quote uuid, p_action text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q record;
begin
  select q2.consent_stale, q2.consent_stale_prev_total, q2.consent_stale_new_total into q
    from public.quotes q2 where q2.id = p_quote;
  if coalesce(q.consent_stale, false) and not public._r479_stale_after_paid(p_quote) /* r305-0479 */ then
    raise exception 'Price changed after approval - the client must approve again before you can %.', p_action
      using errcode = 'HL428',
            detail = jsonb_build_object('approved_total', q.consent_stale_prev_total,
                                        'new_total', q.consent_stale_new_total)::text,
            hint = 'Send the client a new approval link.';
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public._a198_stage_blockers(p_quote uuid, p_stage text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- helm-0198-stages: 0052/0084 gates + planning readiness + event day, dates in the studio time zone
declare q record; v_from int; v_to int; b jsonb := '[]'::jsonb; v_today date; v_need text[] := array[]::text[];
begin
  select q2.lifecycle_stage, q2.event_date, q2.consent_stale, q2.org_id into q from public.quotes q2 where q2.id = p_quote;
  if not found then return b; end if;
  if public._r479_stale_after_paid(p_quote) then q.consent_stale := false; end if;   -- r305-0479: a paid booking goes on
  v_from := coalesce(public._a52_stage_idx(coalesce(q.lifecycle_stage, 'quote')), 4);
  v_to := public._a52_stage_idx(p_stage);
  if v_to is null or v_to <= v_from then return b; end if;            -- same / backward: no forward gate
  v_today := public._a198_org_today(q.org_id);
  if v_from < 5 and v_to >= 5 then                                    -- crosses 'confirmed'
    if coalesce(q.consent_stale, false) then
      b := b || jsonb_build_object('gate', 'confirmed', 'stale', true,
             'message', 'the price changed after the client approved - the client must approve again');
    elsif not public._a52_has_consent(p_quote) then
      b := b || jsonb_build_object('gate', 'confirmed',
             'message', 'the client has not approved the quote yet (OTP consent)');
    end if;
  elsif v_from < 6 and v_to >= 6 and coalesce(q.consent_stale, false) then   -- planning while stale
    b := b || jsonb_build_object('gate', 'planning', 'stale', true,
           'message', 'the price changed after the client approved - the client must approve again');
  end if;
  if v_from < 6 and v_to >= 6 then                                    -- crosses 'planning'
    if not exists (select 1 from public.event_plan p where p.quote_id = p_quote and p.menu_locked) then
      v_need := v_need || 'menu locked'::text;
    end if;
    if not exists (select 1 from public.quote_versions v where v.quote_id = p_quote and coalesce(v.object_count, 0) > 0) then
      v_need := v_need || 'layout v1'::text;
    end if;
    if cardinality(v_need) > 0 then
      b := b || jsonb_build_object('gate', 'planning', 'needs', to_jsonb(v_need),
             'message', 'Planning needs: ' || array_to_string(v_need, ', '));
    end if;
  end if;
  if v_from < 10 and v_to >= 10 and (q.event_date is null or q.event_date > v_today) then
    b := b || jsonb_build_object('gate', 'settlement',
           'message', case when q.event_date is null then 'the event has no date yet'
                           else 'the event date (' || to_char(q.event_date, 'DD Mon YYYY') || ') has not arrived' end);
  elsif v_from < 9 and v_to >= 9 and (q.event_date is null or q.event_date > v_today) then
    b := b || jsonb_build_object('gate', 'event_day',
           'message', case when q.event_date is null then 'the event has no date yet'
                           else 'Event Day opens on ' || public._a198_day(q.event_date) || ' (the event date)' end);
  end if;
  return b;
end $function$;

CREATE OR REPLACE FUNCTION public.payment_link_begin__pre0097(p_token uuid, p_ttl_minutes integer DEFAULT 4320)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.quotes q where q.approval_token = p_token and q.consent_stale
                and not public._r479_stale_after_paid(q.id) /* r305-0479 */) then
    return jsonb_build_object('action', 'not_approved', 'reason', 'reapproval_required');
  end if;
  return public.payment_link_begin__pre0052(p_token, p_ttl_minutes);
end $function$;

CREATE OR REPLACE FUNCTION public.generate_approval_token__pre0039(p_quote_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tok uuid;
begin
  if not (true /* a42-d2: matrix */) then raise exception 'not authorized' using errcode='42501'; end if;
  if not public.has_area('quotes','edit') then raise exception 'not authorized' using errcode='42501'; end if;  -- SEC-05 F10
  perform public.assert_quote_org(p_quote_id);
  select approval_token into tok from public.quotes where id = p_quote_id and org_id = public.current_org_id();
  if tok is null then tok := gen_random_uuid();
    update public.quotes set approval_token = tok, approval_status = case when approval_status in ('paid', 'approved') and (not coalesce(consent_stale, false) or public._r479_stale_after_paid(id) /* r305-0479 */) then approval_status else 'sent' end /* r254-0437 */, updated_at = now()
      where id = p_quote_id and org_id = public.current_org_id();
  else
    update public.quotes set approval_status = case when approval_status='none' then 'sent' else approval_status end
      where id = p_quote_id and org_id = public.current_org_id();
  end if;
  return tok;
end; $function$;

CREATE OR REPLACE FUNCTION public.verify_and_consent__base(p_token uuid, p_phone text, p_code text, p_agreed boolean, p_terms_version text, p_consent_text text, p_client_name text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare q public.quotes; rec public.quote_otps; v_keep boolean;   -- r305-0479
begin
  select * into q from public.quotes where approval_token = p_token
    and (approval_token_expires_at is null or approval_token_expires_at > now());
  if q.id is null then raise exception 'invalid link'; end if;
  v_keep := q.approval_status = 'paid' and (not coalesce(q.consent_stale, false) or public._r479_stale_after_paid(q.id));

  -- lock the active OTP row: concurrent verifications serialize here
  select * into rec from public.quote_otps
    where quote_id = q.id and phone = p_phone and verified_at is null and expires_at > now()
    order by created_at desc limit 1
    for update;

  if rec.id is null then
    return jsonb_build_object('approved', false, 'error','no_active_code', 'message','no active code - request a new OTP');
  end if;
  if rec.attempts >= 5 then
    return jsonb_build_object('approved', false, 'error','locked', 'message','too many attempts - request a new OTP');
  end if;
  if p_code is null or extensions.crypt(p_code, rec.code_hash) is distinct from rec.code_hash then   -- a156
    -- RETURN (not raise) so the increment commits
    update public.quote_otps set attempts = attempts + 1 where id = rec.id;
    return jsonb_build_object('approved', false, 'error','incorrect_code', 'message','incorrect code',
      'remaining', greatest(0, 5 - (rec.attempts + 1)));
  end if;
  if p_agreed is not true then
    return jsonb_build_object('approved', false, 'error','not_agreed', 'message','you must accept the terms to confirm');
  end if;

  update public.quote_otps set verified_at = now() where id = rec.id;        -- single use
  insert into public.quote_consents(quote_id, phone, client_name, terms_version, consent_text, agreed, verified_via_otp, user_agent)
    values (q.id, p_phone, p_client_name, p_terms_version, p_consent_text, true, true, p_user_agent);
  update public.quotes set approval_status = case when v_keep then 'paid' else 'approved' end /* r252-0435 */, updated_at = now() where id = q.id;
  return jsonb_build_object('approved', true);
end; $function$;


-- 2 ------------------------------------------------------------------------------------------------------------------
-- the total a client owes = the quote plus approved change requests (0110 rule). null = no readable price, 0 stays 0
create or replace function public._r479_client_total(p_quote uuid)
 returns numeric language plpgsql stable security definer set search_path to ''
as $function$
declare v numeric;
begin
  select case when coalesce(q.pricing ->> 'total', '') ~ '^-?[0-9]+(\.[0-9]+)?$' then (q.pricing ->> 'total')::numeric end
    into v from public.quotes q where q.id = p_quote;
  if v > 0 then v := trim_scale(round(public.helm_invoice_total(p_quote), 2)); end if;
  return v;
end $function$;
revoke all on function public._r479_client_total(uuid) from public, anon, authenticated;
grant execute on function public._r479_client_total(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.public_quote_paid_status__pre0260(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q public.quotes; v_paid numeric; v_n int; v_last text; v_last_amt numeric; v_days text; v_total numeric;
begin
  perform public.public_get_quote(p_token);   -- raises on an invalid / expired / shelved link
  select * into q from public.quotes where approval_token = p_token;
  if q.id is null then raise exception 'invalid link'; end if;
  select coalesce(sum(amount), 0), count(*) into v_paid, v_n from public.quote_payments where quote_id = q.id and status = 'paid';
  select receipt_no, amount into v_last, v_last_amt from public.quote_payments
    where quote_id = q.id and status = 'paid' order by coalesce(paid_at, created_at) desc limit 1;
  select value->>'balanceDueDays' into v_days from public.app_config where key = 'pricing' and org_id = q.org_id;
  v_total := public._r479_client_total(q.id);   -- r305-0479
  return jsonb_build_object('total', v_total, 'paid', v_paid, 'payments', v_n,
    'last_receipt', v_last, 'last_amount', v_last_amt, 'event_date', q.event_date,
    'balance_due_days', case when coalesce(v_days, '') ~ '^[0-9]{1,3}$' then v_days::int else null end);
end $function$;

CREATE OR REPLACE FUNCTION public.public_get_portal__pre0039(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare q public.quotes; prop public.event_proposal; ms jsonb; gal jsonb; outstanding numeric; studio jsonb;
begin
  select * into q from public.quotes where approval_token = p_token and (approval_token_expires_at is null or approval_token_expires_at > now());
  if q.id is null then raise exception 'invalid link'; end if;
  select * into prop from public.event_proposal where quote_id = q.id and org_id = q.org_id;
  select jsonb_build_object('name', o.name, 'brand', o.brand) into studio
    from public.organizations o where o.id = q.org_id;
  select coalesce(jsonb_agg(jsonb_build_object('label',label,'due_date',due_date,'amount',amount,'status',status)
                            order by seq, due_date), '[]'::jsonb)
    into ms from public.payment_milestones where quote_id = q.id;
  select coalesce(sum(amount),0) into outstanding
    from public.payment_milestones where quote_id = q.id and status not in ('paid','waived');
  select coalesce(jsonb_agg(jsonb_build_object('url',url,'kind',kind,'caption',caption)
                            order by seq, created_at), '[]'::jsonb)
    into gal from public.event_media where quote_id = q.id and in_gallery = true;
  return jsonb_build_object(
    'event', jsonb_build_object('code',q.code,'title',q.title,'event_type',q.event_type,
                                'event_date',q.event_date,'event_time',q.event_time,
                                'status',q.status,'stage',q.lifecycle_stage),
    'studio', studio,
    'client_name', coalesce(q.client->>'name',''),
    'approval_status', q.approval_status,
    'total', coalesce(public._r479_client_total(q.id), 0), 'reapproval_required', coalesce(q.consent_stale, false),   -- r305-0479
    'proposal', case when prop.quote_id is not null and prop.published
                  then jsonb_build_object('concept',prop.concept,'theme',prop.theme,
                                          'palette',prop.palette,'images',prop.images,'scope',prop.scope)
                  else null end,
    'payment', jsonb_build_object('milestones', ms, 'outstanding', outstanding),
    'gallery', gal);
end; $function$;

CREATE OR REPLACE FUNCTION public.public_booklet_packages__pre0260(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.client_booklets; q public.quotes; s public.package_selections; v_pk jsonb; v_cur text;
  v_ready jsonb := null; v_total numeric; v_paid numeric; v_set jsonb; v_sel public.menu_templates; v_mode text; v_totals jsonb;
begin
  b := public._pkg_booklet(p_token, 'pkg.read', 120);
  v_sel := public._bk_selected_pkg(b.quote_id);
  v_mode := case when not public._bk_on(b.sections, 'menu') then 'hidden' when v_sel.id is not null then 'selected' else 'choose' end;
  select * into q from public.quotes x where x.id = b.quote_id;
  select coalesce(o.currency, 'INR') into v_cur from public.organizations o where o.id = q.org_id;
  v_set := public._pkg_settings(q.org_id);
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'description', t.description,
           'per_person', t.price_per_plate, 'currency', coalesce(v_cur, 'INR'), 'min_guests', t.min_guests, 'max_guests', t.max_guests,
           'tier', t.tier, 'diet', t.diet,
           'items', case when jsonb_typeof(t.dishes) = 'array' then t.dishes else '[]'::jsonb end) order by t.seq, t.name), '[]'::jsonb)
    into v_pk from public.menu_templates t where t.org_id = q.org_id
     and ((v_mode = 'choose' and t.active) or (v_mode = 'selected' and t.id = v_sel.id));
  select * into s from public.package_selections x where x.quote_id = q.id and x.status <> 'superseded'
   order by x.created_at desc limit 1;
  if s.id is not null and s.status = 'accepted' and q.approval_token is not null and q.approval_token_revoked_at is null
     and (q.approval_token_expires_at is null or q.approval_token_expires_at > now()) then
    v_ready := jsonb_build_object('approve_url', '/approve?token=' || q.approval_token::text);
  end if;
  v_total := coalesce(public._r479_client_total(q.id), public._pkg_total(q.pricing)); /* r305-0479 */ v_paid := public._pkg_paid(q.id);
  v_totals := case when not public._bk_on(b.sections, 'quotation') then null
    when not public._bk_on(b.sections, 'payments') then jsonb_build_object('total', v_total, 'paid', null, 'balance', null, 'currency', coalesce(v_cur, 'INR'))
    else jsonb_build_object('total', v_total, 'paid', v_paid, 'balance', round(v_total - v_paid, 2), 'currency', coalesce(v_cur, 'INR')) end;
  if v_mode = 'hidden' then s := null; v_ready := null; end if;
  if not public._bk_on(b.sections, 'quotation') then v_ready := null; end if;
  if public.rate_hit('pkg.log', md5('pkg:' || p_token::text), 3600, 1) = 0 then
    insert into public.audit_log(action, entity, entity_id, quote_id, org_id)
      values ('pkg.view', 'package_selections', b.id::text, q.id, q.org_id);
  end if;
  return jsonb_build_object('packages', v_pk,
    'current_selection', case when s.id is null then null else jsonb_build_object('status', s.status, 'package_id', s.package_id,
       'guests', s.guests, 'decline_reason', s.decline_reason, 'updated_at', greatest(s.updated_at, coalesce(s.reviewed_at, s.created_at))) end,
    'quote_ready', v_ready,
    'locked', v_mode <> 'choose' or public._pkg_lock_reason(q.id) is not null,
    'require_otp', coalesce((v_set ->> 'pkg_require_otp')::boolean, false),
    'mode', v_mode,
    'totals', v_totals);
end $function$;


-- 3 ------------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.generate_approval_token__pre0334(p_quote_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_old uuid; tok uuid; v_new uuid;
begin
  select q.approval_token into v_old from public.quotes q where q.id = p_quote_id and q.org_id = public.current_org_id();
  if not public.has_area('quotes', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  tok := public.generate_approval_token__pre0042(p_quote_id);          -- studio + age checks, as before
  if tok is not distinct from v_old then                               -- r305-0479: an expired link is replaced, never handed out again
    update public.quotes q set approval_token = gen_random_uuid(), updated_at = now(),
           approval_token_expires_at = greatest(now() + interval '30 days', public.client_link_deadline(q.event_date, q.org_id, 30))
     where q.id = p_quote_id and q.org_id = public.current_org_id() and q.approval_token = tok
       and q.approval_token_revoked_at is null and q.approval_token_expires_at <= now()
       and coalesce(q.status, '') <> 'cancelled' and q.deleted_at is null and q.archived_at is null
    returning q.approval_token into v_new;
    tok := coalesce(v_new, tok);
  end if;
  if tok is distinct from v_old then
    perform public._a42_expire_open_otps(p_quote_id);
    -- a NEW link starts clean (h07): not revoked, and it gets an expiry (NV-05)
    update public.quotes q
       set approval_token_revoked_at = null,
           approval_token_expires_at = greatest(now() + interval '30 days',
                                                public.client_link_deadline(q.event_date, q.org_id, 30))
     where q.id = p_quote_id and q.org_id = public.current_org_id() and q.approval_token = tok;
  end if;
  return tok;
end $function$;


-- 4 ------------------------------------------------------------------------------------------------------------------
-- the payments the approval would create (same template, same sums, 0264). Read only. null = nothing would be created
create or replace function public._r479_plan_preview(p_quote uuid)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare q public.quotes; v_t jsonb; v_total numeric; v_rows jsonb;
begin
  select * into q from public.quotes x where x.id = p_quote;
  if q.id is null or not public._r435_waiting(q.approval_status, q.status, q.lifecycle_stage) or coalesce(q.is_demo, false)
     or q.deleted_at is not null or q.archived_at is not null or coalesce(q.status, '') = 'cancelled' then return null; end if;
  if not coalesce((select s.auto_apply from public.payment_schedule_settings s where s.org_id = q.org_id), true) then return null; end if;
  if exists (select 1 from public.payment_milestones m where m.quote_id = q.id) then return null; end if;
  v_total := public._r479_client_total(q.id);
  if v_total is null or v_total <= 0 then return null; end if;
  v_t := public._pst_resolve(q.org_id, null);
  v_rows := public._pst_compute(v_t -> 'lines', v_total, public._pst_today(q.org_id), q.event_date);
  return (select jsonb_agg(jsonb_build_object('label', r ->> 'label', 'due_date', r -> 'due_date', 'amount', r -> 'amount', 'state', 'due',
                   'status', 'due', 'paid', 0, 'remaining', r -> 'amount',
                   'on_approval', coalesce(v_t #>> array['lines', ((r ->> 'seq')::integer - 1)::text, 'anchor'], '') = 'approval')
                   order by (r ->> 'seq')::integer)
            from jsonb_array_elements(v_rows) r);
exception when others then return null;   -- a preview never breaks the page
end $function$;
revoke all on function public._r479_plan_preview(uuid) from public, anon, authenticated;
grant execute on function public._r479_plan_preview(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.public_payment_schedule(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q public.quotes; v_today date; v_paid numeric; v_left numeric; m record; v_rows jsonb := '[]'::jsonb;
  v_take numeric; v_rem numeric; v_state text; v_pay jsonb;
begin
  perform public.public_get_quote(p_token);   -- raises on an invalid / expired / shelved link
  select * into q from public.quotes x where x.approval_token = p_token;
  if q.id is null then raise exception 'invalid link' using errcode = '42501'; end if;
  v_today := public._pst_today(q.org_id);
  select coalesce(sum(qp.amount), 0) into v_paid from public.quote_payments qp where qp.quote_id = q.id and qp.status = 'paid';
  v_left := greatest(v_paid - coalesce((select sum(pm.amount) from public.payment_milestones pm where pm.quote_id = q.id and pm.status = 'paid'), 0), 0);
  for m in select pm.* from public.payment_milestones pm where pm.quote_id = q.id and pm.status <> 'waived'
            order by pm.due_date nulls last, pm.seq, pm.created_at, pm.id loop
    if m.status = 'paid' then v_take := coalesce(m.amount, 0); v_rem := 0; v_state := 'paid';
    else
      v_take := least(greatest(coalesce(m.amount, 0), 0), v_left); v_left := v_left - v_take;
      v_rem := round(greatest(coalesce(m.amount, 0), 0) - v_take, 2);
      v_state := case when coalesce(m.amount, 0) > 0 and v_rem <= 0.005 then 'paid'
                      when m.due_date is not null and m.due_date < v_today and not public._r435_held(q.id) /* r252-0435 */ then 'overdue'
                      when v_take > 0.005 then 'part_paid' else 'due' end;
    end if;
    v_rows := v_rows || jsonb_build_array(jsonb_build_object('label', m.label, 'due_date', m.due_date, 'amount', m.amount,
      'state', v_state, 'paid', round(v_take, 2), 'remaining', v_rem,
      'on_approval', coalesce(public._r435_rule(q.id, m.id) ->> 'anchor' = 'approval', false)));
  end loop;
  v_pay := public._pst_pay_details(q.id);
  return jsonb_build_object('currency', coalesce(public._comms_quote_cur(q.id), 'INR'), 'today', v_today,
    'held', public._r435_held(q.id), 'total', round(public.helm_invoice_total(q.id), 2), 'paid', round(v_paid, 2), 'rows', v_rows,
    'planned', case when jsonb_array_length(v_rows) = 0 then public._r479_plan_preview(q.id) end,   -- r305-0479
    'pay', case when v_pay ->> 'link' is null and v_pay ->> 'upi' is null and v_pay ->> 'note' is null then null else v_pay end);
end $function$;

CREATE OR REPLACE FUNCTION public._bk_payments(p_quote uuid, p_org uuid, p_base jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- booklet-payments-0070 / invoice-total-0111 / change-lines-0114
declare q public.quotes; v_total numeric; v_paid numeric; v_rc jsonb; v_ch jsonb;
begin
  select * into q from public.quotes x where x.id = p_quote and x.org_id = p_org;
  if q.id is null then return p_base; end if;
  v_total := public._pkg_total(q.pricing);
  if v_total > 0 then   -- 0111: invoice = quote + approved change orders (0110 rule)
    v_total := v_total + coalesce((select round(sum(coalesce(c.price_delta, 0)), 2)
                                     from public.change_requests c
                                    where c.quote_id = q.id and c.status = 'approved'), 0);
  end if;
  v_paid := public._pkg_paid(q.id);
  select coalesce(jsonb_agg(jsonb_build_object(
           'number', left(pm.receipt_no, 60),
           'date', coalesce(pm.paid_at, pm.created_at),
           'amount', round(pm.amount, 2),
           'method', left(nullif(btrim(coalesce(pm.method, '')), ''), 40))
           order by coalesce(pm.paid_at, pm.created_at), pm.id), '[]'::jsonb)
    into v_rc from public.quote_payments pm
   where pm.quote_id = q.id and pm.org_id = q.org_id and pm.status = 'paid';
  select coalesce(jsonb_agg(jsonb_build_object(
           'title', left(coalesce(nullif(btrim(c.title), ''), 'Change'), 120),
           'amount', round(coalesce(c.price_delta, 0), 2),
           'date', coalesce(c.decided_at, c.created_at))
           order by coalesce(c.decided_at, c.created_at), c.id), '[]'::jsonb)
    into v_ch from public.change_requests c
   where c.quote_id = q.id and c.org_id = q.org_id and c.status = 'approved';
  return coalesce(p_base, '{}'::jsonb) || jsonb_build_object(
    'paid', v_paid, 'total', v_total, 'outstanding', round(v_total - v_paid, 2), 'receipts', v_rc, 'changes', v_ch,
    'today', public._pst_today(q.org_id), 'planned', public._r479_plan_preview(q.id));   -- r305-0479
end $function$;


-- 6 ------------------------------------------------------------------------------------------------------------------
-- the total an Accept would save now, worked out from the live quote
create or replace function public._r479_accept_total(p_pricing jsonb, p_per_person numeric, p_guests integer, p_draft numeric)
 returns numeric language plpgsql stable security definer set search_path to ''
as $function$
begin
  if p_per_person is null or p_guests is null then return p_draft; end if;
  return coalesce((public._pkg_price(p_pricing, p_per_person, p_guests) ->> 'total')::numeric, p_draft);
exception when others then return p_draft;
end $function$;
revoke all on function public._r479_accept_total(jsonb, numeric, integer, numeric) from public, anon, authenticated;
grant execute on function public._r479_accept_total(jsonb, numeric, integer, numeric) to service_role;

CREATE OR REPLACE FUNCTION public.pkg_selection_list(p_quote uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public._pkg_staff(false); v_edit boolean := public.has_area('pkg_review', 'edit');
begin
  return coalesce((select jsonb_agg(j order by (j ->> 'created_at') desc) from (
    select jsonb_build_object('id', s.id, 'quote_id', s.quote_id, 'event_code', q.code, 'event_title', q.title,
      'package_id', s.package_id, 'package', t.name, 'per_person', s.per_person, 'guests', s.guests, 'status', s.status,
      'client_note', s.client_note, 'decline_reason', s.decline_reason, 'draft_version_id', s.draft_version_id,
      'draft_total', case when s.status = 'pending' then public._r479_accept_total(q.pricing, coalesce(s.per_person, t.price_per_plate), s.guests, s.draft_total) else s.draft_total end /* r305-0479 */, 'price_override', s.price_override, 'current_total', public._pkg_total(q.pricing), 'currency', (select coalesce(o.currency, 'INR') from public.organizations o where o.id = v_org) /* r305-0479 */,
      'paid', public._pkg_paid(q.id), 'otp_verified', s.otp_verified, 'drafted_by', s.drafted_by,
      'reviewed_by', s.reviewed_by, 'reviewed_at', s.reviewed_at, 'created_at', s.created_at,
      'locked', public._pkg_lock_reason(q.id) is not null,
      'can_review', v_edit and s.status = 'pending' and s.drafted_by is distinct from auth.uid()) as j
      from public.package_selections s join public.quotes q on q.id = s.quote_id
      left join public.menu_templates t on t.id = s.package_id
     where s.org_id = v_org and (p_quote is null or s.quote_id = p_quote)
     order by s.created_at desc limit 200) x), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.pkg_selection_review__pre0282(p_id uuid, p_action text, p_price_override numeric DEFAULT NULL::numeric, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public._pkg_staff(true); v_me uuid := auth.uid(); s public.package_selections; q public.quotes;
  t public.menu_templates; v_ver public.quotation_versions; v_pricing jsonb; v_single boolean; v_is_admin boolean;
  v_override boolean := false; v_new numeric; v_paid numeric; v_ledger numeric; v_n int := 0;
  v_mode text; v_credit jsonb := null; v_url text; v_had_consent boolean; v_reason text; v_ch text;
begin
  if p_action not in ('accept', 'decline') then raise exception 'action must be accept or decline' using errcode = '22023'; end if;
  select * into s from public.package_selections x where x.id = p_id and x.org_id = v_org;
  if s.id is null then raise exception 'selection not found' using errcode = 'P0002'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pkg:quote:' || s.quote_id::text, 0));
  select * into s from public.package_selections x where x.id = p_id for update;
  if s.status <> 'pending' then raise exception 'this selection is already %', s.status using errcode = '22023'; end if;
  select * into q from public.quotes x where x.id = s.quote_id and x.org_id = v_org for update;
  if q.id is null or q.deleted_at is not null then raise exception 'event not found' using errcode = 'P0002'; end if;

  if p_action = 'decline' then
    v_reason := nullif(btrim(left(coalesce(p_reason, ''), 500)), '');
    if v_reason is null or char_length(v_reason) < 3 then raise exception 'a decline reason is required' using errcode = '22023'; end if;
    update public.package_selections set status = 'declined', decline_reason = v_reason, reviewed_by = v_me, reviewed_at = now(), updated_at = now() where id = s.id;
    insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
      values (v_me, 'pkg.decline', 'package_selections', s.id::text, q.id, jsonb_build_object('reason', v_reason), v_org);
    perform public._pkg_notify(q.id, 'pkg_declined', jsonb_build_object('selection_id', s.id, 'path', 'event.html?id=' || q.id::text || '#quote'), 'sel:' || s.id::text || ':declined');
    perform public._pkg_client_msg(q.id, s.id, 'pkg_declined', jsonb_build_object('reason', v_reason), 'sel:' || s.id::text || ':declined:client');
    return jsonb_build_object('ok', true, 'status', 'declined', 'version_id', null, 'approve_url', null);
  end if;

  if public._pkg_lock_reason(q.id) is not null then
    raise exception 'package selection is closed for this event (%)', public._pkg_lock_reason(q.id) using errcode = 'P0001', hint = 'locked'; end if;
  v_is_admin := coalesce(public.user_role() = 'admin', false);
  v_single := (select count(*) from public.profiles p where p.org_id = v_org and p.role = 'admin') = 1;
  select * into t from public.menu_templates x where x.id = s.package_id;

  if p_price_override is not null then
    if not (p_price_override >= 0 and p_price_override < 1e9) then raise exception 'price override out of range' using errcode = '22003'; end if;
    v_pricing := public._pkg_price(q.pricing, p_price_override, s.guests);
    insert into public.quotation_versions(org_id, quote_id, label, pricing, total, created_by)
      values (v_org, q.id, left('Package draft (adjusted): ' || coalesce(t.name, 'package') || ' x ' || s.guests, 100) || ' #' || left(md5(gen_random_uuid()::text), 6), v_pricing, (v_pricing ->> 'total')::numeric, v_me)
      returning * into v_ver;
    update public.package_selections set draft_version_id = v_ver.id, price_override = round(p_price_override, 2), per_person = round(p_price_override, 2),
      draft_total = v_ver.total, drafted_by = v_me, updated_at = now() where id = s.id;
    insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
      values (v_me, 'pkg.adjust', 'package_selections', s.id::text, q.id, jsonb_build_object('per_person', p_price_override, 'draft_total', v_ver.total), v_org);
    if not (v_is_admin and v_single) then
      return jsonb_build_object('ok', true, 'status', 'pending', 'version_id', v_ver.id, 'approve_url', null, 'needs_checker', true);
    end if;
    v_override := true;
  else
    if s.drafted_by is not null and s.drafted_by = v_me then
      if not (v_is_admin and v_single) then
        raise exception 'someone else must approve a draft you adjusted' using errcode = '42501', hint = 'maker_checker'; end if;
      v_override := true;
    end if;
    select * into v_ver from public.quotation_versions x where x.id = s.draft_version_id and x.quote_id = q.id;
    -- r305-0479: worked out from the quote as it is NOW, so a price change made after the client chose is kept
    v_pricing := public._pkg_price(q.pricing, coalesce(s.per_person, t.price_per_plate), s.guests);
    if v_ver.id is null or v_ver.pricing is distinct from v_pricing then
      insert into public.quotation_versions(org_id, quote_id, label, pricing, total, created_by)
        values (v_org, q.id, left('Package: ' || coalesce(t.name, 'package') || ' x ' || s.guests, 100) || ' #' || left(md5(gen_random_uuid()::text), 6), v_pricing, (v_pricing ->> 'total')::numeric, null)
        returning * into v_ver;
    end if;
  end if;
  if v_override then
    insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
      values (v_me, 'pkg.self_approve_override', 'package_selections', s.id::text, q.id, jsonb_build_object('reason', 'single admin studio'), v_org);
  end if;

  -- the event takes the draft pricing (pricing triggers recompute; 0052 flags re-approval)
  v_had_consent := public._a52_has_consent(q.id);
  v_new := public.helm_quote_total(v_ver.pricing);
  v_paid := public._pkg_paid(q.id);
  select coalesce(sum(pm.amount), 0) into v_ledger from public.quote_payments pm where pm.quote_id = q.id and pm.status = 'paid';
  -- overpay first: the credit / refund-due row must exist BEFORE the price drop (the money
  -- guard checks for it). Never an automatic refund.
  if v_new < v_paid - 0.5 then
    v_mode := public._pkg_settings(v_org) ->> 'overpay_mode';
    insert into public.pkg_credits(org_id, quote_id, selection_id, kind, amount, created_by)
      values (v_org, q.id, s.id, case when v_mode = 'manual_refund' then 'refund_due' else 'credit' end, round(v_paid - v_new, 2), v_me);
    v_credit := jsonb_build_object('mode', v_mode, 'amount', round(v_paid - v_new, 2));
    insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
      values (v_me, 'pkg.overpay', 'pkg_credits', s.id::text, q.id, v_credit || jsonb_build_object('paid', v_paid, 'new_total', v_new), v_org);
  end if;
  if v_new < v_ledger - 0.5 then
    -- narrow, audited bypass of the "total can't drop below paid" guard: a transaction-local
    -- flag naming THIS selection; the guard also requires this transaction's credit row.
    perform set_config('helm.pkg_overpay_ok', s.id::text, true);
    update public.quotes set pricing = v_ver.pricing, updated_at = now() where id = q.id;
    perform set_config('helm.pkg_overpay_ok', '', true);
  else
    update public.quotes set pricing = v_ver.pricing, updated_at = now() where id = q.id;
  end if;
  update public.event_plan set menu_template = t.name, menu_plate_price = coalesce(s.per_person, t.price_per_plate), updated_at = now(), updated_by = v_me
   where quote_id = q.id and org_id = v_org;

  -- unpaid links for the old amount
  update public.quote_payments set status = 'cancelled' where quote_id = q.id and status = 'created';
  get diagnostics v_n = row_count;

  -- a live approval link (rotated when the client must approve again)
  select * into q from public.quotes x where x.id = q.id;
  if q.approval_token is null or q.approval_token_revoked_at is not null or coalesce(q.consent_stale, false)
     or (q.approval_token_expires_at is not null and q.approval_token_expires_at <= now()) then
    perform public._a42_expire_open_otps(q.id);
    update public.quotes x set approval_token = gen_random_uuid(), approval_token_revoked_at = null,
        approval_token_expires_at = greatest(now() + interval '30 days', coalesce(public.client_link_deadline(x.event_date, x.org_id, 30), now())),
        approval_status = case when coalesce(x.approval_status, 'none') = 'none' then 'sent' else x.approval_status end
     where x.id = q.id;
  end if;
  select * into q from public.quotes x where x.id = q.id;
  v_url := '/approve?token=' || q.approval_token::text;

  update public.package_selections set status = 'accepted', reviewed_by = v_me, reviewed_at = now(), draft_version_id = v_ver.id,
    draft_total = v_new, updated_at = now() where id = s.id;
  insert into public.audit_log(actor, action, entity, entity_id, quote_id, changed, org_id)
    values (v_me, 'pkg.accept', 'package_selections', s.id::text, q.id,
            jsonb_build_object('version_id', v_ver.id, 'total', v_new, 'paid', v_paid, 'cancelled_links', v_n,
                               'reapproval', coalesce(q.consent_stale, false), 'had_consent', v_had_consent), v_org);
  perform public._pkg_notify(q.id, 'pkg_accepted', jsonb_build_object('selection_id', s.id, 'version_id', v_ver.id, 'total', v_new,
            'path', 'event.html?id=' || q.id::text || '#quote'), 'sel:' || s.id::text || ':accepted');
  v_ch := public._pkg_client_msg(q.id, s.id, 'pkg_accepted', jsonb_build_object('approve_url', v_url, 'total', v_new,
            'paid', v_paid, 'balance', round(v_new - v_paid, 2), 'currency', (select o.currency from public.organizations o where o.id = v_org),
            'reapproval', coalesce(q.consent_stale, false)), 'sel:' || s.id::text || ':accepted:client');
  return jsonb_build_object('ok', true, 'status', 'accepted', 'version_id', v_ver.id, 'approve_url', v_url,
    'reapproval_required', coalesce(q.consent_stale, false), 'cancelled_links', v_n, 'credit', v_credit, 'total', v_new, 'paid', v_paid);
end $function$;


-- 7 ------------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.record_payment__pre0042(p_quote uuid, p_amount numeric, p_method text DEFAULT 'cash'::text, p_receipt_no text DEFAULT NULL::text, p_milestone uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare q public.quotes; rno text; seqn int; studio_email text; existing public.quote_payments; tries int := 0; v_book text := 'confirmed';   -- r305-0479: a cancelled event stays cancelled
begin
  if not (true /* a42-d2: matrix */) then raise exception 'not authorized' using errcode='42501'; end if;
  if not public.has_area('finance','edit') then raise exception 'not authorized' using errcode='42501'; end if;  -- SEC-05 F10
  perform public.assert_quote_org(p_quote);
  select * into q from public.quotes where id = p_quote and org_id = public.current_org_id();
  if q.id is null then raise exception 'no such event' using errcode='42501'; end if;
  if q.status = 'cancelled' then v_book := 'cancelled'; end if;
  if coalesce(p_amount,0) <= 0 then raise exception 'amount must be greater than zero'; end if;

  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is not null then
    select * into existing from public.quote_payments
      where quote_id = p_quote and idempotency_key = p_idempotency_key limit 1;
    if existing.id is not null then
      return jsonb_build_object('receipt_no', existing.receipt_no, 'amount', existing.amount,
        'method', existing.method, 'booking',v_book, 'idempotent_replay', true);
    end if;
  end if;

  loop
    tries := tries + 1;
    select count(*)+1 into seqn from public.quote_payments where quote_id = p_quote and status = 'paid';
    rno := coalesce(nullif(btrim(coalesce(p_receipt_no,'')),''), 'RCP-'||q.code||'-'||lpad(seqn::text,2,'0'));
    begin
      insert into public.quote_payments(quote_id, provider, amount, status, provider_ref, receipt_no, method, simulated, paid_at, note, idempotency_key)
        values (p_quote, coalesce(p_method,'cash'), p_amount, 'paid', rno, rno, coalesce(p_method,'cash'),
                (coalesce(p_method,'cash') <> 'cash'), now(), nullif(btrim(coalesce(p_note,'')),''),
                nullif(btrim(coalesce(p_idempotency_key,'')),''));
      exit;
    exception
      when unique_violation then
        if nullif(btrim(coalesce(p_receipt_no,'')),'') is not null then
          raise exception 'receipt number % already exists for this event', rno using errcode='23505';
        end if;
        if tries >= 5 then raise; end if;
    end;
  end loop;

  if p_milestone is not null then
    update public.payment_milestones set status='paid', paid_at=now() where id = p_milestone and quote_id = p_quote;
  else
    update public.payment_milestones set status='paid', paid_at=now()
      where id = (select id from public.payment_milestones where quote_id = p_quote and status <> 'paid' order by seq, due_date limit 1);
  end if;

  update public.quotes
     set approval_status = 'paid',
         status = case when status = 'cancelled' then status else 'confirmed' end,
         lifecycle_stage = case when status is distinct from 'cancelled' and lifecycle_stage in ('lead','discovery','proposal','quote','confirmed')
                                then public._r435_pay_stage(quotes.id) /* r252-0435 */ else lifecycle_stage end,
         updated_at = now()
   where id = p_quote and org_id = public.current_org_id()
   returning case when status = 'cancelled' then 'cancelled' else 'confirmed' end into v_book;

  if v_book = 'confirmed' then perform public._r435_confirmed(p_quote, q.approval_status, p_amount, rno); end if;
  select business_email into studio_email from public.organizations where id = q.org_id;
  perform public._notify(p_quote,'email', q.client->>'email', 'payment_receipt',
    jsonb_build_object('code',q.code,'amount',p_amount,'receipt',rno,'method',coalesce(p_method,'cash'),'booking',v_book));
  perform public._notify(p_quote,'email', coalesce(studio_email,''), 'advance_paid',
    jsonb_build_object('code',q.code,'amount',p_amount,'client',q.client->>'name','receipt',rno,'method',coalesce(p_method,'cash')));

  return jsonb_build_object('receipt_no', rno, 'amount', p_amount, 'method', coalesce(p_method,'cash'), 'booking',v_book);
end; $function$;

CREATE OR REPLACE FUNCTION public.confirm_quote(p_quote_id uuid, p_client jsonb, p_pricing jsonb)
 RETURNS quotes
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists (select 1 from public.quotes q where q.id = p_quote_id and q.org_id = public.current_org_id()) then
    raise exception 'no such event' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'edit') then raise exception 'not authorized to confirm' using errcode = '42501'; end if;
  if (select q.status from public.quotes q where q.id = p_quote_id for update) = 'cancelled' then   -- r305-0479
    raise exception 'This event is cancelled - restore it first.' using errcode = '22023', hint = 'event_cancelled'; end if;
  return public.confirm_quote__pre0144(p_quote_id, p_client, p_pricing);
end $function$;


-- 8 ------------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._r307_verify(p_token uuid, p_phone text, p_code text, p_agreed boolean, p_terms_version text, p_consent_text text, p_client_name text, p_user_agent text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r84-otp-once-0307: one approval per quote; a successful verify expires every other open code for the quote
declare v_q uuid; v_status text; v_stale boolean; v_out jsonb;
begin
  if p_token is not null then
    -- r305-0479: the payment lock first, then the quote row (the order every payment uses), so the two never block each other
    select q.id into v_q from public.quotes q where q.approval_token = p_token;
    if v_q is not null then perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || v_q::text, 0)); end if;
    v_q := null;
    select q.id, q.approval_status, coalesce(q.consent_stale, false) into v_q, v_status, v_stale
      from public.quotes q
     where q.approval_token = p_token
       and (q.approval_token_expires_at is null or q.approval_token_expires_at > now())
       for update;                                   -- concurrent verifies of one quote serialize here
  end if;
  if v_q is not null and v_status in ('approved', 'paid') and not v_stale and not (v_status = 'paid' and not public._a52_has_consent(v_q)) /* r252-0435 */ then
    perform public._a42_expire_open_otps(v_q);       -- already approved: no second consent, old codes die
    return jsonb_build_object('approved', true, 'already_approved', true,
                              'message', 'This quote is already approved - nothing more to do.');
  end if;
  v_out := public.verify_and_consent__pre0307(p_token, p_phone, p_code, p_agreed, p_terms_version, p_consent_text,
                                              p_client_name, p_user_agent);
  if v_q is not null and coalesce((v_out ->> 'approved')::boolean, false) then
    perform public._a42_expire_open_otps(v_q);       -- every other unused code for this quote is now used up
  end if;
  return v_out;
end $function$;

CREATE OR REPLACE FUNCTION public.client_tds_record(p_quote uuid, p_amount numeric, p_section text DEFAULT NULL::text, p_rate numeric DEFAULT NULL::numeric, p_note text DEFAULT NULL::text, p_payment uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r189-money-0372: Finance edit; allowed after closing (it moves the balance, never the profit), logged
declare v_org uuid := public.current_org_id(); v_amt numeric := round(p_amount, 2); v_sec text := nullif(upper(btrim(coalesce(p_section, ''))), '');
  b jsonb; v_left numeric; v_closed boolean; v_n integer := 0;
begin
  if auth.uid() is null or v_org is null or not public.has_area('finance', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.quotes q where q.id = p_quote and q.org_id = v_org) then raise exception 'event not found' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || p_quote::text, 0));   -- r305-0479: before the row, like every payment
  perform 1 from public.quotes q where q.id = p_quote and q.org_id = v_org for update;
  if not found then raise exception 'event not found' using errcode = '42501'; end if;
  if v_amt is null or v_amt <= 0 then raise exception 'Enter the TDS amount the client deducted.' using errcode = '22023'; end if;
  if v_sec is not null and v_sec !~ '^19[0-9][A-Z]{0,3}$' then raise exception 'The TDS section looks wrong (e.g. 194C, 194J).' using errcode = '22023'; end if;
  if p_rate is not null and (p_rate < 0 or p_rate > 30) then raise exception 'The TDS rate must be 0 to 30%%.' using errcode = '22023'; end if;
  if p_payment is not null and not exists (select 1 from public.quote_payments qp where qp.id = p_payment and qp.quote_id = p_quote) then
    raise exception 'That payment is not on this event.' using errcode = '22023'; end if;
  b := public._a49_close_blockers(p_quote);
  v_left := coalesce((b ->> 'total')::numeric, 0) - coalesce((b ->> 'paid')::numeric, 0) - public._r372_tds(p_quote);
  if v_amt > v_left + 0.5 then
    raise exception 'TDS can''t be more than the balance still owed (%).', to_char(greatest(v_left, 0), 'FM999999999990.00') using errcode = '22023'; end if;
  v_closed := public._r282_event_closed(p_quote);
  insert into public.client_tds(org_id, quote_id, amount, section, rate, payment_id, note, created_by, created_email)
    values (v_org, p_quote, v_amt, v_sec, round(p_rate, 2), p_payment, left(nullif(btrim(coalesce(p_note, '')), ''), 300), auth.uid(), public._r372_who());
  if v_closed then perform set_config('helm.r282_pay', p_quote::text, true); end if;
  begin v_n := public._pst_allocate(p_quote);
  exception when others then v_n := 0; raise warning 'r189-0372: milestone cover skipped (%)', sqlstate;
  end;
  if v_closed then perform set_config('helm.r282_pay', '', true); end if;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
    values (auth.uid(), public._r372_who(), case when v_closed then 'client_tds_after_close' else 'client_tds' end, 'client_tds', p_quote::text, p_quote,
            jsonb_build_object('amount', v_amt, 'section', v_sec, 'milestones_covered', v_n), v_org);
  return public.client_tds_list(p_quote) || jsonb_build_object('milestones_covered', v_n);
end $function$;


-- 9 -----------------------------------------------------------------------------------------------------------------
-- every function that writes this table runs with the rights of its owner, the pages only read it
revoke insert, update, delete on public.quotation_versions from anon, authenticated;
