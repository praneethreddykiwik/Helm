-- APPLY-0457 (R274: an approved damage / loss recovery from the client is part of what the client owes; a client payment clears it before any credit). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. If 0387, 0404 or 0435 is ever pasted again, paste 0457 after it.
-- Same content as supabase/migrations/0457_r274_recovery_balance.sql. The last result lists one row per check.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0457_r274_recovery_balance.sql - R274 an approved recovery from the client (e.g. broken tables) is part of what the client owes.
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0387 (event_money_header / event_money_cash), 0404 (record_payment_with_credit, _r404_room, _r404_key, _r404_audit), 0435.
--
-- In plain words (owner, 1 Dec 2026, found while filming the end-to-end video: "add it to the client balance"): a damage / loss
-- recovery the studio APPROVED (kind 'recovery', status 'approved', not voided) was never part of "Balance due from client" or
-- "Collect from the client", and a client payment for it became a "credit on account". Now:
--   A  A client payment fills the invoice first (unchanged), then CLEARS approved recoveries, oldest first, each one only when the
--      payment covers it in full (it becomes 'processed' = collected; the link is kept in money_recovery_clears). Only what is left
--      after that is a credit on account (unchanged). The same request key again gives the same result (nothing twice).
--   B  The money header (Balance / "Collect from the client") and Cash in & out ("Client owes you") count approved recoveries.
--      "Still to come in" already counted them (unchanged, so nothing is counted twice).
-- Not changed: pending recoveries (not agreed yet) and deductions from a deposit (no money moves) are NOT owed. The invoice total,
-- the 0110 cap, the P&L and the closing checks stay as they are (closing already waits for open recoveries, check "No refunds waiting").
-- ZERO DATA LOSS: one new table; no stored row is changed or removed by this file. The old bodies are kept as
-- record_payment_with_credit__pre0457, event_money_header__pre0457, event_money_cash__pre0457.

do $$ begin
  if to_regprocedure('public.record_payment_with_credit(uuid,numeric,text,text,text)') is null or to_regprocedure('public._r404_room(uuid)') is null
     or to_regprocedure('public._r404_key(text)') is null or to_regclass('public.money_credits') is null then
    raise exception 'STOP 0457: apply 0404 first (credit on account) - nothing was changed'; end if;
  if to_regprocedure('public.event_money_header(uuid)') is null or to_regprocedure('public.event_money_cash(uuid)') is null then
    raise exception 'STOP 0457: apply 0387 first (event money header / cash) - nothing was changed'; end if;
  if to_regclass('public.event_refunds') is null or not exists (select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'event_refunds' and column_name = 'voided_at') then
    raise exception 'STOP 0457: apply 0404 first (event_refunds.voided_at) - nothing was changed'; end if;
end $$;

-- ---- 1) what the client owes for approved recoveries (server only) ------------------------------------------------------------
create or replace function public._r457_recovery_due(p_quote uuid)
returns numeric language sql stable security definer set search_path = '' as $fn$
  -- r274-0457
  select coalesce(round(sum(r.amount), 2), 0) from public.event_refunds r
   where r.quote_id = p_quote and r.kind = 'recovery' and r.status = 'approved' and r.voided_at is null and coalesce(r.amount, 0) > 0
$fn$;

-- ---- 2) which payment cleared which recovery (never deleted; one row per recovery) ---------------------------------------------
create table if not exists public.money_recovery_clears (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null,
  quote_id      uuid not null,
  refund_id     uuid not null references public.event_refunds(id),
  amount        numeric not null check (amount > 0),
  request_key   text not null,
  method        text,
  created_at    timestamptz not null default now(),
  created_by    uuid,
  created_email text
);
create unique index if not exists money_recovery_clears_refund_uq on public.money_recovery_clears (refund_id);
create index if not exists money_recovery_clears_key_idx on public.money_recovery_clears (quote_id, request_key);
alter table public.money_recovery_clears enable row level security;   -- no policy: read and written only by the functions below
revoke all on table public.money_recovery_clears from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then revoke all on table public.money_recovery_clears from anon; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then revoke all on table public.money_recovery_clears from authenticated; end if;
end $$;

-- ---- 3) A: record_payment_with_credit clears approved recoveries before making a credit (old body kept) -------------------------
do $$ begin
  if to_regprocedure('public.record_payment_with_credit__pre0457(uuid,numeric,text,text,text)') is null then
    alter function public.record_payment_with_credit(uuid,numeric,text,text,text) rename to record_payment_with_credit__pre0457;
  end if;
end $$;

create or replace function public.record_payment_with_credit(p_quote uuid, p_amount numeric, p_method text default 'cash',
                                                              p_note text default null, p_key text default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r274-0457: the invoice first (as 0404), then approved recoveries (each one only when covered in full), then a credit (as 0404)
declare v_org uuid := public.current_org_id(); v_key text := public._r404_key(p_key); v_amt numeric := round(p_amount, 2);
  v_method text := lower(coalesce(nullif(btrim(coalesce(p_method, '')), ''), 'cash'));
  v_room numeric; v_extra numeric; v_cleared numeric := 0; v_rest numeric; v_ids jsonb := '[]'::jsonb; r record; v_out jsonb;
begin
  if auth.uid() is null or v_org is null or not public.has_area('settlement', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  if v_key is null then raise exception 'request key required' using errcode = '22023'; end if;
  if v_method !~ '^[a-z_]{2,20}$' then raise exception 'unknown payment method' using errcode = '22023'; end if;
  if v_amt is null or v_amt <= 0 or v_amt >= 10000000000 then raise exception 'amount must be greater than zero' using errcode = '22023'; end if;
  if not exists (select 1 from public.quotes q where q.id = p_quote and q.org_id = v_org) then raise exception 'no such event' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:pay:quote:' || p_quote::text, 0));
  -- the same form again: what this key already cleared counts as done (never twice)
  select coalesce(sum(c.amount), 0), coalesce(jsonb_agg(c.refund_id), '[]'::jsonb) into v_cleared, v_ids
    from public.money_recovery_clears c where c.org_id = v_org and c.quote_id = p_quote and c.request_key = v_key;
  if v_cleared = 0 and not exists (select 1 from public.money_credits x where x.org_id = v_org and x.request_key = v_key)
     and not exists (select 1 from public.quote_payments x where x.quote_id = p_quote and x.idempotency_key = v_key) then
    v_room := greatest(public._r404_room(p_quote), 0);
    v_extra := round(v_amt - v_room, 2);
    if v_extra > 0.005 then
      for r in select e.id, e.amount from public.event_refunds e
                where e.quote_id = p_quote and e.org_id = v_org and e.kind = 'recovery' and e.status = 'approved' and e.voided_at is null
                  and coalesce(e.amount, 0) > 0
                order by e.created_at, e.id for update loop
        exit when v_extra <= 0.005;
        continue when r.amount > v_extra + 0.005;              -- only a recovery the payment covers in full
        update public.event_refunds set status = 'processed' where id = r.id and status = 'approved';
        if not found then continue; end if;
        insert into public.money_recovery_clears(org_id, quote_id, refund_id, amount, request_key, method, created_by, created_email)
          values (v_org, p_quote, r.id, r.amount, v_key, v_method, auth.uid(), public._r404_who());
        perform public._r404_audit(v_org, p_quote, 'money.recovery_cleared', 'event_refunds', r.id::text,
          jsonb_build_object('amount', r.amount, 'by_payment', v_amt, 'method', v_method));
        v_extra := round(v_extra - r.amount, 2); v_cleared := round(v_cleared + r.amount, 2); v_ids := v_ids || to_jsonb(r.id);
      end loop;
    end if;
  end if;
  v_rest := round(v_amt - v_cleared, 2);
  if v_rest <= 0.005 then
    return jsonb_build_object('paid', 0, 'credit', null, 'recovered', v_cleared, 'recovered_ids', v_ids);
  end if;
  v_out := public.record_payment_with_credit__pre0457(p_quote, v_rest, p_method, p_note, p_key);
  return v_out || jsonb_build_object('recovered', v_cleared, 'recovered_ids', v_ids);
end $$;

-- ---- 4) B: header and cash count approved recoveries in what the client owes (exact text edits, old bodies kept) ---------------
do $$ declare v_def text; v_new text; e jsonb; r record; v_ok boolean;
begin
  for r in select * from (values
    ('event_money_header', jsonb_build_array(
      jsonb_build_array('v_bal := greatest(v_quoted - v_paid - v_tds, 0); if v_bal <= 0.5 then v_bal := 0; end if;',
                        'v_bal := greatest(v_quoted - v_paid - v_tds, 0) + public._r457_recovery_due(p_quote) /* r274-0457: approved recoveries */; if v_bal <= 0.5 then v_bal := 0; end if;'),
      jsonb_build_array('''received'', v_paid, ''client_tds'', v_tds, ''balance'', v_bal,',
                        '''received'', v_paid, ''client_tds'', v_tds, ''balance'', v_bal, ''recovery_due'', public._r457_recovery_due(p_quote),'))),
    ('event_money_cash', jsonb_build_array(
      jsonb_build_array('''tds'', v_tds, ''balance'', v_bal,',
                        '''tds'', v_tds, ''balance'', case when v_bal + public._r457_recovery_due(p_quote) <= 0.5 then 0 else v_bal + public._r457_recovery_due(p_quote) end /* r274-0457: approved recoveries (already in Still to come in) */, ''recovery_due'', public._r457_recovery_due(p_quote),')))
  ) v(fn, edits) loop
    v_def := pg_get_functiondef(('public.' || r.fn || '(uuid)')::regprocedure);
    if position('r274-0457' in v_def) > 0 then continue; end if;      -- already done (second run)
    v_new := v_def; v_ok := true;
    for e in select x from jsonb_array_elements(r.edits) x loop
      if (length(v_new) - length(replace(v_new, e ->> 0, ''))) <> length(e ->> 0) then v_ok := false; exit; end if;
      v_new := replace(v_new, e ->> 0, e ->> 1);
    end loop;
    if not v_ok then raise exception 'STOP 0457: % has an unexpected body - nothing was changed', r.fn; end if;
    if to_regprocedure('public.' || r.fn || '__pre0457(uuid)') is null then
      execute replace(v_def, 'FUNCTION public.' || r.fn || '(', 'FUNCTION public.' || r.fn || '__pre0457(');
    end if;
    execute v_new;
  end loop;
end $$;

-- ---- 5) rights: the new pieces are server only; the payment function keeps its 0404 rights --------------------------------------
do $$ declare f text; begin
  foreach f in array array['public._r457_recovery_due(uuid)', 'public.record_payment_with_credit__pre0457(uuid,numeric,text,text,text)',
                           'public.event_money_header__pre0457(uuid)', 'public.event_money_cash__pre0457(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
  execute 'revoke all on function public.record_payment_with_credit(uuid,numeric,text,text,text) from public';
  if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function public.record_payment_with_credit(uuid,numeric,text,text,text) from anon'; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'grant execute on function public.record_payment_with_credit(uuid,numeric,text,text,text) to authenticated'; end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then execute 'grant execute on function public.record_payment_with_credit(uuid,numeric,text,text,text) to service_role'; end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (457, '0457_r274_recovery_balance') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 a payment clears approved recoveries before a credit', position('r274-0457' in pg_get_functiondef('public.record_payment_with_credit(uuid,numeric,text,text,text)'::regprocedure)) > 0),
  ('02 header and cash count approved recoveries', position('r274-0457' in pg_get_functiondef('public.event_money_header(uuid)'::regprocedure)) > 0
      and position('r274-0457' in pg_get_functiondef('public.event_money_cash(uuid)'::regprocedure)) > 0),
  ('03 the old bodies are kept', to_regprocedure('public.record_payment_with_credit__pre0457(uuid,numeric,text,text,text)') is not null
      and to_regprocedure('public.event_money_header__pre0457(uuid)') is not null and to_regprocedure('public.event_money_cash__pre0457(uuid)') is not null
      and position('r274-0457' in pg_get_functiondef('public.event_money_header__pre0457(uuid)'::regprocedure)) = 0),
  ('04 server only', not has_function_privilege('authenticated', 'public._r457_recovery_due(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.record_payment_with_credit__pre0457(uuid,numeric,text,text,text)', 'execute')
      and not has_table_privilege('authenticated', 'public.money_recovery_clears', 'select')
      and has_function_privilege('authenticated', 'public.record_payment_with_credit(uuid,numeric,text,text,text)', 'execute'))
) c("check", ok);
commit;
