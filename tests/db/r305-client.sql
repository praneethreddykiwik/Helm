-- r305-client.sql -- 0479 (R305 client team): a higher price after the advance asks the client again and blocks nothing; client
-- pages count approved change requests; an expired link is replaced on Share; the planned payments
-- before the approval; the studio day in the booklet; a package Accept keeps later price changes; a cancelled event stays
-- cancelled; lock order; saved versions are read-only for the browser. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
-- earlier suites paste 0435 and 0437 again (older bodies): the rules of 0479 first, twice = safe to run again
\ir ../../supabase/migrations/0479_r305_client.sql
\ir ../../supabase/migrations/0479_r305_client.sql
create temp table _rs(name text, result text);
create temp table _kv(k text primary key, v jsonb);
create or replace function pg_temp.t(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: ' || left(coalesce(p_detail, ''), 600) end); end $$;
create or replace function pg_temp.as_j(p_who text, p_sql text) returns jsonb language plpgsql as $$
declare v jsonb; begin
  if p_who = 'anon' then perform auth.login_anon(); else perform auth.login_as((select id from auth.users where email = p_who)); end if;
  execute p_sql into v; perform auth.logout(); execute 'reset role'; return v;
exception when others then perform auth.logout(); execute 'reset role'; return jsonb_build_object('err', sqlstate || ' ' || sqlerrm); end $$;
create or replace function pg_temp.q(p_n int) returns uuid language sql as $$ select ('a0000000-0000-4000-8000-000004790' || lpad(p_n::text, 3, '0'))::uuid $$;
create or replace function pg_temp.r(p_n int) returns public.quotes language sql as $$ select * from public.quotes where id = pg_temp.q(p_n) $$;
create or replace function pg_temp.tok(p_n int) returns uuid language sql as $$ select approval_token from public.quotes where id = pg_temp.q(p_n) $$;
create or replace function pg_temp.ph(p_n int) returns text language sql as $$ select '+919876543' || lpad(p_n::text, 3, '0') $$;
create or replace function pg_temp.ev(p_n int, p_days int default 60) returns void language sql as $$
  insert into public.quotes(id, code, title, status, client, pricing, current_version, approval_status, org_id, approval_token, event_date, lifecycle_stage)
    values (pg_temp.q(p_n), 'R305-' || p_n, 'Event ' || p_n, 'quote', jsonb_build_object('name', 'Riya', 'email', 'riya@example.com', 'phone', pg_temp.ph(p_n)),
            '{"chairs":100,"chairPrice":50,"guests":100,"platePrice":750,"gstPct":18,"total":94400}', 1, 'sent',
            'a0000000-0000-4000-8000-000000000001', gen_random_uuid(), current_date + p_days, 'quote') $$;
create or replace function pg_temp.yes(p_n int) returns jsonb language plpgsql as $$   -- the client approves with a code
begin
  insert into public.quote_otps(quote_id, phone, code_hash, expires_at, org_id, created_at)
    select q.id, public._otp_canon_phone(q.approval_token, pg_temp.ph(p_n)), extensions.crypt('123456', extensions.gen_salt('bf', 4)), now() + interval '10 minutes', q.org_id, clock_timestamp()
      from public.quotes q where q.id = pg_temp.q(p_n);
  return pg_temp.as_j('anon', format('select public.verify_and_consent(%L, %L, ''123456'', true, ''v1'', ''I agree'', ''Riya'', ''ua'')', pg_temp.tok(p_n), pg_temp.ph(p_n)));
end $$;
create or replace function pg_temp.pay(p_n int, p_amt numeric, p_key text default null) returns jsonb language sql as $$
  select pg_temp.as_j('a_admin@a.test', format('select public.record_payment(%L, %s, ''cash'', null, null, null, %L)', pg_temp.q(p_n), p_amt, p_key)) $$;
create or replace function pg_temp.price(p_n int, p_guests int) returns jsonb language sql as $$   -- the Save quotation button
  select pg_temp.as_j('a_admin@a.test', format('select public.save_quotation_version(%L, %L::jsonb)', pg_temp.q(p_n),
    jsonb_build_object('chairs', 100, 'chairPrice', 50, 'guests', p_guests, 'platePrice', 750, 'gstPct', 18))) $$;
create or replace function pg_temp.page(p_n int) returns jsonb language sql as $$
  select pg_temp.as_j('anon', format('select public.public_get_quote(%L)', pg_temp.tok(p_n))) $$;
create or replace function pg_temp.bells(p_n int) returns bigint language sql as $$
  select count(*) from public.notifications where quote_id = pg_temp.q(p_n) and kind = 'reapproval_required' $$;

-- 1 the price goes up after the advance
select pg_temp.ev(1);
select pg_temp.t('1a the client approves 94,400', pg_temp.yes(1) ->> 'approved' = 'true' and (pg_temp.r(1)).approval_status = 'approved');
select pg_temp.t('1b the advance is recorded: paid + confirmed', pg_temp.pay(1, 28320) ->> 'booking' = 'confirmed' and (pg_temp.r(1)).approval_status = 'paid' and (pg_temp.r(1)).status = 'confirmed' and not (pg_temp.r(1)).consent_stale);
select pg_temp.price(1, 100);
select pg_temp.t('1c the same price does not ask', not (pg_temp.r(1)).consent_stale and pg_temp.bells(1) = 0);
select pg_temp.price(1, 90);
select pg_temp.t('1d a lower price does not ask', ((pg_temp.r(1)).pricing ->> 'total')::numeric = 85550 and not (pg_temp.r(1)).consent_stale and pg_temp.bells(1) = 0, (pg_temp.r(1)).pricing ->> 'total');
insert into _kv values ('up', pg_temp.price(1, 200));
select pg_temp.t('1e a higher price asks again, the booking stays paid and confirmed', (pg_temp.r(1)).consent_stale and (pg_temp.r(1)).approval_status = 'paid' and (pg_temp.r(1)).status = 'confirmed'
  and (pg_temp.r(1)).consent_stale_prev_total = 94400 and (pg_temp.r(1)).consent_stale_new_total = 182900, (select v::text from _kv where k = 'up'));
select pg_temp.t('1f the office gets the notice, and it is in the record', pg_temp.bells(1) = 1 and exists (select 1 from public.audit_log where quote_id = pg_temp.q(1) and action = 'consent_stale'));
select pg_temp.t('1g the client page asks', pg_temp.page(1) ->> 'reapproval_required' = 'true' and pg_temp.page(1) ->> 'client_approved' = 'false', pg_temp.page(1)::text);
select pg_temp.t('1g2 the client portal (the link that is shared) asks too', pg_temp.as_j('anon', format('select public.public_get_portal(%L)', pg_temp.tok(1))) ->> 'reapproval_required' = 'true');
select pg_temp.t('1h a payment still goes in', pg_temp.pay(1, 1000) ->> 'receipt_no' is not null and (pg_temp.r(1)).approval_status = 'paid' and (pg_temp.r(1)).consent_stale);
update public.event_plan set menu_locked = true where quote_id = pg_temp.q(1);
select pg_temp.t('1i no stage is blocked by it', not exists (select 1 from unnest(array['planning','resources','ready','event_day','settlement']) s,
   jsonb_array_elements(pg_temp.as_j('a_admin@a.test', format('select public.lifecycle_stage_blockers(%L, %L)', pg_temp.q(1), s))) b where b ? 'stale'));
select pg_temp.t('1j the plan can be locked', pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.set_plan_lock(%L, true))', pg_temp.q(1))) ->> 'err' is null, pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.set_plan_lock(%L, true))', pg_temp.q(1)))::text);
select pg_temp.t('1k the closing check does not name it', pg_temp.as_j('a_admin@a.test', format('select public.close_event_blockers(%L)', pg_temp.q(1)))::text !~* 'approv|stale');
select pg_temp.t('1l a new link keeps it paid', pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.reissue_approval_link(%L))', pg_temp.q(1))) ->> 'err' is null and (pg_temp.r(1)).approval_status = 'paid' and (pg_temp.r(1)).consent_stale);
update public.quote_consents set created_at = now() - interval '1 day' where quote_id = pg_temp.q(1);   -- one transaction = one clock
insert into _kv values ('yes2', pg_temp.yes(1));
select pg_temp.t('1m the client says yes to the new price: settled, still paid', (select v ->> 'approved' = 'true' from _kv where k = 'yes2') and not (pg_temp.r(1)).consent_stale and (pg_temp.r(1)).approval_status = 'paid'
  and (select count(*) = 2 from public.quote_consents where quote_id = pg_temp.q(1)) and pg_temp.page(1) ->> 'client_approved' = 'true');
select pg_temp.price(1, 250); select pg_temp.price(1, 195);
select pg_temp.t('1n back below the approved price: the question goes away', not (pg_temp.r(1)).consent_stale and (pg_temp.r(1)).approval_status = 'paid');
-- as before: raised BEFORE the first money, and paid without any client approval
select pg_temp.ev(2); select pg_temp.yes(2); select pg_temp.price(2, 200);
select pg_temp.t('1o before the advance nothing changed: back to sent and confirm is held', (pg_temp.r(2)).approval_status = 'sent' and (pg_temp.r(2)).consent_stale
  and pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.confirm_quote(%L, null, null))', pg_temp.q(2))) ->> 'err' like 'HL428%');
select pg_temp.ev(3); select pg_temp.pay(3, 5000); select pg_temp.price(3, 200);
select pg_temp.t('1p advance without a client approval: no re-approval question', not (pg_temp.r(3)).consent_stale and pg_temp.bells(3) = 0);

-- 2 change requests in the client totals
select pg_temp.ev(4); select pg_temp.yes(4); select pg_temp.pay(4, 94400);
insert into public.change_requests(quote_id, org_id, title, status, price_delta) values
  (pg_temp.q(4), 'a0000000-0000-4000-8000-000000000001', 'LED wall', 'approved', 50000), (pg_temp.q(4), 'a0000000-0000-4000-8000-000000000001', 'Asked', 'requested', 7), (pg_temp.q(4), 'a0000000-0000-4000-8000-000000000001', 'No', 'rejected', 9);
create or replace function pg_temp.st(p_n int) returns jsonb language sql as $$ select pg_temp.as_j('anon', format('select public.public_quote_paid_status(%L)', pg_temp.tok(p_n))) $$;
create or replace function pg_temp.po(p_n int) returns jsonb language sql as $$ select pg_temp.as_j('anon', format('select public.public_get_portal(%L)', pg_temp.tok(p_n))) $$;
select pg_temp.t('2a an approved extra is in the total, pending and rejected are not', (pg_temp.st(4) ->> 'total')::numeric = 144400 and (pg_temp.st(4) ->> 'paid')::numeric = 94400 and (pg_temp.po(4) ->> 'total')::numeric = 144400, pg_temp.st(4)::text);
insert into public.change_requests(quote_id, org_id, title, status, price_delta) values (pg_temp.q(4), 'a0000000-0000-4000-8000-000000000001', 'Less', 'approved', -60000);
select pg_temp.t('2b an approved reduction too', (pg_temp.st(4) ->> 'total')::numeric = 84400 and (pg_temp.po(4) ->> 'total')::numeric = 84400);
select pg_temp.ev(5); update public.quotes set pricing = '{}' where id = pg_temp.q(5);
select pg_temp.t('2c a quote with no price stays without one', pg_temp.st(5) -> 'total' = 'null' and (pg_temp.po(5) ->> 'total')::numeric = 0, pg_temp.st(5)::text);

select pg_temp.ev(6);

-- 4 an expired link
insert into _kv values ('old', to_jsonb(pg_temp.tok(6)));
insert into _kv values ('same', pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.generate_approval_token(%L))', pg_temp.q(6))));
select pg_temp.t('4a a live link is shared again as it is', (select v from _kv where k = 'same') = (select v from _kv where k = 'old'));
update public.quotes set approval_token_expires_at = now() - interval '1 day' where id = pg_temp.q(6);
select pg_temp.t('4b expired: the client can not open it', pg_temp.page(6) ->> 'err' is not null);
insert into _kv values ('new', pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.generate_approval_token(%L))', pg_temp.q(6))));
select pg_temp.t('4c Share gives a new link that opens', (select v from _kv where k = 'new') <> (select v from _kv where k = 'old') and pg_temp.page(6) ->> 'code' = 'R305-6' and (pg_temp.r(6)).approval_status = 'sent', (select v::text from _kv where k = 'new'));
select pg_temp.t('4d another studio can not', pg_temp.as_j('b_admin@b.test', format('select to_jsonb(public.generate_approval_token(%L))', pg_temp.q(6))) ->> 'err' like '42501%');

-- 5 the planned payments, and 6 the studio day in the booklet
create or replace function pg_temp.sch(p_n int) returns jsonb language sql as $$ select pg_temp.as_j('anon', format('select public.public_payment_schedule(%L)', pg_temp.tok(p_n))) $$;
select pg_temp.ev(7); insert into _kv values ('plan', pg_temp.sch(7));
select pg_temp.t('5a before: no rows, three planned ones that add up', (select jsonb_array_length(v -> 'rows') = 0 and jsonb_array_length(v -> 'planned') = 3 and v #>> '{planned,0,on_approval}' = 'true'
  and (select sum((x ->> 'amount')::numeric) from jsonb_array_elements(v -> 'planned') x) = 94400 from _kv where k = 'plan') and not exists (select 1 from public.payment_milestones where quote_id = pg_temp.q(7)), (select v::text from _kv where k = 'plan'));
select pg_temp.yes(7);
select pg_temp.t('5b the approval makes exactly these', (select jsonb_agg(jsonb_build_array(x -> 'label', x -> 'amount', x -> 'due_date')) from jsonb_array_elements(pg_temp.sch(7) -> 'rows') x)
  = (select jsonb_agg(jsonb_build_array(x -> 'label', x -> 'amount', x -> 'due_date')) from _kv, jsonb_array_elements(v -> 'planned') x where k = 'plan') and pg_temp.sch(7) -> 'planned' = 'null');
select pg_temp.ev(8); insert into public.client_booklets(id, org_id, quote_id, token) values (pg_temp.q(8), 'a0000000-0000-4000-8000-000000000001', pg_temp.q(8), pg_temp.q(8));
insert into _kv values ('bk', pg_temp.as_j('anon', format('select public.public_get_booklet(%L)', pg_temp.q(8))));
select pg_temp.t('6 the booklet has the studio day and the same plan', (select v #>> '{payments,today}' = public._pst_today('a0000000-0000-4000-8000-000000000001')::text and jsonb_array_length(v #> '{payments,planned}') = 3 from _kv where k = 'bk'), (select v -> 'payments' #>> '{}' from _kv where k = 'bk'));

-- 7 a price change between the client's pick and the Accept
delete from public.package_selections where org_id = 'a0000000-0000-4000-8000-000000000001';
insert into public.menu_templates(id, org_id, tier, diet, name, price_per_plate, dishes, active, seq) values (pg_temp.q(90), 'a0000000-0000-4000-8000-000000000001', 'gold', 'veg', 'R305 Gold', 1000, '["Dal"]', true, 90);
create or replace function pg_temp.pick(p_n int) returns jsonb language sql as $$ select pg_temp.as_j('anon', format('select public.public_booklet_choose(%L, %L, 100, null, null)', pg_temp.q(p_n), pg_temp.q(90))) $$;
create or replace function pg_temp.accept(p_n int) returns jsonb language sql as $$ select pg_temp.as_j('a_admin@a.test', format('select public.pkg_selection_review(%L, ''accept'', null, null)', (select id from public.package_selections where quote_id = pg_temp.q(p_n) and status = 'pending'))) $$;
insert into _kv values ('pick', pg_temp.pick(8));
select pg_temp.as_j('a_admin@a.test', format('update public.quotes set pricing = pricing || ''{"other":50000,"total":153400}'' where id = %L returning to_jsonb(1)', pg_temp.q(8)));
select pg_temp.t('7a the panel shows what Accept will save', (select (x ->> 'draft_total')::numeric = 182900 and x ->> 'currency' = 'INR' from jsonb_array_elements(pg_temp.as_j('a_admin@a.test', format('select public.pkg_selection_list(%L)', pg_temp.q(8)))) x), (select v::text from _kv where k = 'pick'));
insert into _kv values ('acc', pg_temp.accept(8));
select pg_temp.t('7b the 50,000 is kept, plate price and guests come from the package', (select (v ->> 'total')::numeric = 182900 from _kv where k = 'acc') and (pg_temp.r(8)).pricing @> '{"other":50000,"platePrice":1000,"guests":100}', (select v::text from _kv where k = 'acc'));
select pg_temp.ev(9); insert into public.client_booklets(id, org_id, quote_id, token) values (pg_temp.q(9), 'a0000000-0000-4000-8000-000000000001', pg_temp.q(9), pg_temp.q(9));
select pg_temp.pick(9); insert into _kv select 'n', to_jsonb(count(*)) from public.quotation_versions where quote_id = pg_temp.q(9); insert into _kv values ('acc2', pg_temp.accept(9));
select pg_temp.t('7c nothing changed in between: the stored draft is used, no extra version', (select (v ->> 'total')::numeric = 123900 from _kv where k = 'acc2')
  and (select v::int from _kv where k = 'n') = (select count(*) from public.quotation_versions where quote_id = pg_temp.q(9)), (select v::text from _kv where k = 'acc2'));

-- 8 money on a cancelled event
select pg_temp.ev(10); select pg_temp.yes(10); select pg_temp.pay(10, 1000);
select pg_temp.as_j('a_admin@a.test', format('select public.cancel_event(%L, ''Client called it off'')', pg_temp.q(10)));
insert into _kv values ('cx', pg_temp.pay(10, 500, 'r305-k'));
select pg_temp.t('8a the money is recorded, the event stays cancelled', (select v ->> 'booking' = 'cancelled' and v ->> 'receipt_no' is not null from _kv where k = 'cx') and (pg_temp.r(10)).status = 'cancelled' and (select sum(amount) = 1500 from public.quote_payments where quote_id = pg_temp.q(10)), (select v::text from _kv where k = 'cx'));
select pg_temp.t('8b the same press again: the same receipt, still cancelled', pg_temp.pay(10, 500, 'r305-k') @> '{"booking":"cancelled","idempotent_replay":true}');
select pg_temp.t('8c confirm is refused in plain words', pg_temp.as_j('a_admin@a.test', format('select to_jsonb(public.confirm_quote(%L, null, null))', pg_temp.q(10))) ->> 'err' = '22023 This event is cancelled - restore it first.' and (pg_temp.r(10)).status = 'cancelled');
insert into _kv values ('back', pg_temp.as_j('a_admin@a.test', format('select public.restore_event(%L, ''They are back'')', pg_temp.q(10))));
select pg_temp.t('8d Restore works and is written down', (select v ->> 'restored' = 'true' from _kv where k = 'back') and (pg_temp.r(10)).status = 'confirmed' and exists (select 1 from public.event_restorations where quote_id = pg_temp.q(10)));

-- 9 the payment lock comes before the row lock
select pg_temp.t('9 approval and TDS: payment lock first', (select bool_and(strpos(prosrc, 'pg_advisory_xact_lock') > 0 and strpos(prosrc, 'pg_advisory_xact_lock') < strpos(prosrc, 'for update')) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_r307_verify', 'client_tds_record')));

-- 10 saved versions
select pg_temp.t('10a the browser can not rewrite or add a version', pg_temp.as_j('a_staff@a.test', format('update public.quotation_versions set total = 5 where quote_id = %L returning to_jsonb(1)', pg_temp.q(1))) ->> 'err' like '42501%'
  and not has_table_privilege('authenticated', 'public.quotation_versions', 'insert') and not has_table_privilege('authenticated', 'public.quotation_versions', 'delete') and has_table_privilege('authenticated', 'public.quotation_versions', 'select'));
select pg_temp.t('10b Save quotation still saves one', pg_temp.price(9, 120) ->> 'err' is null);
select pg_temp.t('11 the new helpers are not for the browser', not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_r479\_%' and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))));

select name, result from _rs where result <> 'PASS';
select case when bool_and(result = 'PASS') then 'R305-CLIENT: ALL PASS (' || count(*) || '/' || count(*) || ')' else 'R305-CLIENT: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
