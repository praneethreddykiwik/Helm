-- r305-setup.sql -- 0483: (1) a new free trial gets the whole sample studio with the closed-event lock ON (run with helm.r397_plan_lock=on),
-- (2) the sample clean-up buttons keep what the studio really used (own payment / bill on a sample event, sample vendor / person / item used by
-- a real event), an untouched sample still goes completely, (3) PAN / tax number hidden without Finance, (4) Helm's own invoice follows the
-- studio's country, Indian invoices unchanged, (5) Plan & billing shows the billed currency. Fake data only, local disposable PG, rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(n serial, name text, result text); grant all on _rs to anon, authenticated, service_role; grant all on sequence _rs_n_seq to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$ begin execute 'reset role'; perform auth.logout(); execute 'reset role'; end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs(name, result) values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.put(p_k text, p_v text) returns void language sql as $$ insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v $$;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$ begin execute p_sql; return ''; exception when others then return sqlstate||' '||sqlerrm; end $$;
create or replace function pg_temp.trial(p_email text) returns jsonb language plpgsql as $$
declare u uuid; r jsonb; begin
  perform pg_temp.su(); u := auth.seed_user(p_email); perform pg_temp.login(p_email);
  r := public.start_self_serve_trial('R305 '||split_part(p_email, '@', 1), 'Asia/Kolkata', 'INR', 'demo');
  perform pg_temp.su(); return r;
end $$;
create or replace function pg_temp.pay(p_org uuid) returns void language plpgsql as $$
begin perform pg_temp.su(); update public.studio_subscriptions set status = 'active', current_period_start = current_date, current_period_end = current_date + 30 where org_id = p_org; end $$;
create or replace function pg_temp.sample(p_org uuid) returns text language sql as $$
  select concat_ws('/', (select count(*) from public.quotes where org_id = p_org and is_demo), (select count(*) from public.leads where org_id = p_org and is_demo),
    (select count(*) from public.crew_members where org_id = p_org and is_demo), (select count(*) from public.vendors where org_id = p_org and is_demo),
    (select count(*) from public.inventory_items where org_id = p_org and is_demo), (select count(*) from public.menu_templates where org_id = p_org and is_demo),
    (select count(*) from public.dish_catalog where org_id = p_org and is_demo)) $$;
grant execute on all functions in schema pg_temp to anon, authenticated, service_role;

-- ---- 1) the full new-trial copy, lock ON ------------------------------------------------------------
select pg_temp.su(); update public.helm_sample_template set active = true where id;
select pg_temp.res('01 this run has the closed-event lock ON', coalesce(current_setting('helm.r397_plan_lock', true), '') <> 'off', current_setting('helm.r397_plan_lock', true));
do $$ declare r jsonb; a uuid; e text; begin
  r := pg_temp.trial('r305_a@t.test'); a := (r ->> 'org_id')::uuid; perform pg_temp.put('A', a::text);
  perform pg_temp.res('02 new trial: the sample is copied', (r #>> '{seed,cloned}')::boolean and r #> '{seed,error}' is null, left((r -> 'seed')::text, 300));
  perform pg_temp.res('03 full sample: 7 events, 16 leads, 12 staff, 16 vendors, 165 items, 6 packages, 145 dishes', pg_temp.sample(a) = '7/16/12/16/165/6/145', pg_temp.sample(a));
  perform pg_temp.res('04 the closed sample event has its floor plan', exists (select 1 from public.quotes q join public.quote_versions v on v.quote_id = q.id where q.org_id = a and q.lifecycle_stage = 'closed'));
  perform pg_temp.res('05 the lock setting is back as it was', coalesce(current_setting('helm.r397_plan_lock', true), '') <> 'off');
  perform pg_temp.put('CQ', (select id::text from public.quotes where org_id = a and lifecycle_stage = 'closed' limit 1));
  perform pg_temp.login('r305_a@t.test');
  e := pg_temp.try(format('insert into public.quote_versions(quote_id, version_no, data) values (%L, 99, ''{}''::jsonb)', pg_temp.get('CQ')));
  perform pg_temp.su();
  perform pg_temp.res('06 a closed event still refuses a floor plan change', not exists (select 1 from public.quote_versions where quote_id = pg_temp.get('CQ')::uuid and version_no = 99) and e <> '', e);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
do $$ declare r jsonb; begin
  perform pg_temp.trial('r305_b@t.test');
  perform pg_temp.put('B', (select org_id::text from public.profiles where email = 'r305_b@t.test'));
  perform pg_temp.res('07 another trial is full too, and has its own rows', pg_temp.sample(pg_temp.get('B')::uuid) = '7/16/12/16/165/6/145', pg_temp.sample(pg_temp.get('B')::uuid));
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('07', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
do $$ declare a uuid; u uuid; r jsonb; e text := ''; begin   -- the 'Load the sample data' button of a trial that came out empty
  perform pg_temp.su(); u := auth.seed_user('r305_d@t.test'); perform pg_temp.login('r305_d@t.test');
  a := (public.start_self_serve_trial('R305 empty', 'Asia/Kolkata', 'INR', 'own') ->> 'org_id')::uuid;
  begin r := public.seed_demo_data(); exception when others then e := sqlstate||' '||sqlerrm; end;
  perform pg_temp.su();
  perform pg_temp.res('07b an empty trial fills itself with Load the sample data', pg_temp.sample(a) = '7/16/12/16/165/6/145', e||' '||pg_temp.sample(a));
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('07b', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) clean-up: untouched sample goes, used rows stay -------------------------------------------
do $$ declare r jsonb; b uuid := pg_temp.get('B')::uuid; begin
  perform pg_temp.pay(b); perform pg_temp.login('r305_b@t.test');
  r := public.clear_sample_data(); perform pg_temp.su();
  perform pg_temp.res('08 an untouched sample is cleared completely', pg_temp.sample(b) = '0/0/0/0/0/0/0' and (r ->> 'kept_in_use')::int = 0, pg_temp.sample(b)||' '||r::text);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('08', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
-- one used studio per button
create or replace function pg_temp.used(p_tag text) returns uuid language plpgsql as $$
declare a uuid; q uuid; q2 uuid; own uuid; v uuid; c uuid; c2 uuid; i uuid; l uuid; begin
  perform pg_temp.trial(p_tag||'@t.test'); select org_id into a from public.profiles where email = p_tag||'@t.test'; perform pg_temp.pay(a);
  select id into q from public.quotes where org_id = a and is_demo and lifecycle_stage <> 'closed' and id in (select quote_id from public.leads where org_id = a) order by code limit 1;
  select id into q2 from public.quotes where org_id = a and is_demo and lifecycle_stage <> 'closed' and id <> q order by code desc limit 1;
  select id into v from public.vendors x where x.org_id = a and x.is_demo order by name limit 1;
  select id into c from public.crew_members x where x.org_id = a and x.is_demo order by name limit 1;
  select id into c2 from public.crew_members x where x.org_id = a and x.is_demo order by name offset 1 limit 1;
  select id into i from public.inventory_items x where x.org_id = a and x.is_demo order by name limit 1;
  insert into public.quotes(code, title, status, client, pricing, current_version, approval_status, org_id) values ('OWN-'||p_tag, 'Own event', 'quote', '{"name":"Own"}', '{"subtotal":1000,"discount":0,"gstPct":18,"total":1180}', 1, 'none', a) returning id into own;
  insert into public.quote_payments(org_id, quote_id, amount, status, provider, simulated, method) values (a, q, 5000, 'paid', 'manual', false, 'cash');
  insert into public.vendor_bills(org_id, quote_id, vendor_id, amount) values (a, q2, v, 700);
  insert into public.vendor_bills(org_id, quote_id, vendor_id, amount) values (a, own, v, 900);
  insert into public.crew_checkins(org_id, quote_id, crew_id, work_day, check_in_at) values (a, own, c, current_date, now());
  insert into public.crew_wage_confirmations(org_id, quote_id, crew_id, days) values (a, own, c2, 1);
  perform pg_temp.put(p_tag, a::text); perform pg_temp.put(p_tag||'q', q::text); perform pg_temp.put(p_tag||'q2', q2::text); perform pg_temp.put(p_tag||'own', own::text); perform pg_temp.put(p_tag||'v', v::text); perform pg_temp.put(p_tag||'c', c::text); perform pg_temp.put(p_tag||'c2', c2::text);
  return a;
end $$;
create or replace function pg_temp.kept(p_tag text) returns text language sql as $$
  select concat_ws('/', (select count(*) from public.quotes where id in (pg_temp.get(p_tag||'q')::uuid, pg_temp.get(p_tag||'q2')::uuid, pg_temp.get(p_tag||'own')::uuid) and not is_demo),
    (select count(*) from public.quote_payments where quote_id = pg_temp.get(p_tag||'q')::uuid and amount = 5000),
    (select count(*) from public.vendor_bills where org_id = pg_temp.get(p_tag)::uuid and vendor_id = pg_temp.get(p_tag||'v')::uuid),
    (select count(*) from public.crew_checkins where quote_id = pg_temp.get(p_tag||'own')::uuid and crew_id = pg_temp.get(p_tag||'c')::uuid),
    (select count(*) from public.crew_wage_confirmations where quote_id = pg_temp.get(p_tag||'own')::uuid and crew_id = pg_temp.get(p_tag||'c2')::uuid),
    (select count(*) from public.leads where quote_id = pg_temp.get(p_tag||'q')::uuid)) $$;
do $$ declare f record; r jsonb; e text; a uuid; begin
  for f in select * from (values ('r305_c1', 'clear_sample_data'), ('r305_c2', 'clear_demo_data'), ('r305_c3', 'delete_all_sample_data'), ('r305_c4', 'reset_demo_data')) x(tag, fn) loop
    begin
      a := pg_temp.used(f.tag); e := '';
      perform pg_temp.login(f.tag||'@t.test');
      begin execute format('select public.%I()', f.fn) into r; exception when others then e := sqlstate||' '||sqlerrm; end;
      perform pg_temp.su();
      perform pg_temp.res('1x '||f.fn||': own payment, bills, attendance, wages and the two used sample events stay', e = '' and pg_temp.kept(f.tag) = '3/1/2/1/1/1', e||' '||pg_temp.kept(f.tag));
      perform pg_temp.res('1x '||f.fn||': says how many events were kept', coalesce((r ->> 'events_kept')::int, (r ->> 'kept_in_use')::int) = 2, r::text);
      if f.fn <> 'reset_demo_data' then
        perform pg_temp.res('1x '||f.fn||': a used sample person / vendor is switched off, the other events are gone',
          (select not bool_or(active) from public.crew_members where org_id = a and is_demo) and (select not active from public.vendors where id = pg_temp.get(f.tag||'v')::uuid)
          and not exists (select 1 from public.quotes where org_id = a and is_demo));
      end if;
    exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('1x '||f.fn, 'FAIL: '||sqlstate||' '||sqlerrm); end;
  end loop;
  perform pg_temp.res('20 no other studio was touched: the first trial is still complete', pg_temp.sample(pg_temp.get('A')::uuid) = '7/16/12/16/165/6/145', pg_temp.sample(pg_temp.get('A')::uuid));
end $$;

do $$ declare a uuid; u uuid; q uuid[]; r jsonb; begin   -- the other kinds of real use, and a used event that is already closed
  perform pg_temp.trial('r305_e@t.test'); select org_id, id into a, u from public.profiles where email = 'r305_e@t.test'; perform pg_temp.pay(a);
  select array_agg(id order by code) into q from public.quotes where org_id = a and is_demo and lifecycle_stage <> 'closed';
  insert into public.event_costs(org_id, quote_id, category, description, estimated, actual, created_by) values (a, q[1], 'misc', 'Own flowers', 100, 100, u);
  insert into public.crew_checkins(org_id, quote_id, crew_id, work_day, check_in_at) select a, q[2], c.id, current_date, now() from public.crew_members c where c.org_id = a order by name limit 1;
  insert into public.payment_claims(org_id, quote_id, milestone_id, amount, method) select a, m.quote_id, m.id, 500, 'upi' from public.payment_milestones m where m.quote_id = any(q[3:]) limit 1;
  perform set_config('helm.r397_plan_lock', 'off', true);
  insert into public.vendor_bills(org_id, quote_id, vendor_id, amount) select a, (select id from public.quotes where org_id = a and lifecycle_stage = 'closed'), v.id, 300 from public.vendors v where v.org_id = a order by name limit 1;
  perform set_config('helm.r397_plan_lock', '', true);
  perform pg_temp.login('r305_e@t.test'); r := public.clear_sample_data(); perform pg_temp.su();
  perform pg_temp.res('20a own cost, attendance, a client payment claim and a bill on a closed event keep their 4 events', (r ->> 'kept_in_use')::int = 4
    and (select count(*) from public.quotes where org_id = a and not is_demo) = 4 and exists (select 1 from public.event_costs where org_id = a and description = 'Own flowers'), r::text);
  perform pg_temp.res('20b the enquiry of a kept event is the studio''s own, none is left as demo', not exists (select 1 from public.leads where org_id = a and is_demo)
    and (select count(*) from public.leads where org_id = a and quote_id is not null) >= 1);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('20x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) PAN and tax number -------------------------------------------------------------------------
do $$ declare o uuid; r jsonb; begin
  perform pg_temp.su(); select org_id into o from public.profiles where email = 'a_admin@a.test'; perform pg_temp.put('SA', o::text);
  insert into public.studio_account(org_id) values (o) on conflict do nothing;
  update public.studio_account set pan = 'ABCDE1234F', tax_id = '27ABCDE1234F1Z5', tax_id_type = 'IN_GSTIN', gstin = '27ABCDE1234F1Z5', payment_mandate_ref = 'MAND123', primary_contact_name = 'Asha Rao', country = 'IN', state = 'Maharashtra' where org_id = o;
  update public.role_access set can_view = false, can_edit = false where org_id = o and role = 'sales' and area in ('finance', 'users');
  perform pg_temp.login('a_staff@a.test'); r := public.my_studio_account(); perform pg_temp.su();
  perform pg_temp.res('21 without Finance: no PAN, tax number, mandate or contact name', not (r ?| array['pan', 'tax_id', 'tax_id_type', 'payment_mandate_ref', 'gstin', 'primary_contact_name', 'referred_by']) and r ? 'can_edit', r::text);
  perform pg_temp.login('a_admin@a.test'); r := public.my_studio_account(); perform pg_temp.su();
  perform pg_temp.res('22 the admin still sees them', r ->> 'pan' = 'ABCDE1234F' and r ->> 'tax_id' = '27ABCDE1234F1Z5' and (r ->> 'can_edit')::boolean, r::text);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) Helm's invoice -----------------------------------------------------------------------------
create or replace function pg_temp.inv(p_org uuid) returns jsonb language plpgsql as $$
declare p uuid; r jsonb; begin
  p := public._sub_record_payment(p_org, 1180, 'INR', current_date, current_date, current_date + 30, 'upi', 'R305', null, null, null, null, null);
  select jsonb_build_object('regime', tax_regime, 'pos', place_of_supply, 'b', buyer, 'rate', gst_rate) into r from public.subscription_payments where id = p; return r;
end $$;
do $$ declare o uuid := pg_temp.get('SA')::uuid; r jsonb; t jsonb; begin
  r := pg_temp.inv(o);
  perform pg_temp.res('23 an Indian studio: unchanged', r ->> 'regime' like 'IN_GST%' and r ->> 'pos' = 'Maharashtra' and r #>> '{b,country}' = 'IN' and r #>> '{b,gstin}' = '27ABCDE1234F1Z5' and r #>> '{b,tax_id_type}' = 'IN_GSTIN' and (r ->> 'rate')::numeric = 18, r::text);
  update public.studio_account set country = null, state = null, pan = null, tax_id = null, tax_id_type = null, gstin = null where org_id = o;
  update public.organizations set country = null, gst_number = '27ABCDE1234F1Z5', tax_region = null where id = o;
  r := pg_temp.inv(o);
  perform pg_temp.res('24 no country anywhere: still treated as India', r ->> 'regime' = 'IN_GST_INTER' and r ->> 'pos' = 'IN' and r #>> '{b,gstin}' = '27ABCDE1234F1Z5' and r #>> '{b,tax_id_type}' = 'IN_GSTIN', r::text);
  update public.organizations set country = 'AE', gst_number = '100123456700003', tax_region = 'Dubai' where id = o;
  r := pg_temp.inv(o); t := public._resolve_tax(o, current_date, 1180);
  perform pg_temp.res('25 a UAE studio: buyer AE, export, the TRN is not a GSTIN', r ->> 'regime' not like 'IN_GST%' and r ->> 'pos' = 'AE' and r #>> '{b,country}' = 'AE' and r #>> '{b,state}' = 'Dubai'
    and r #>> '{b,tax_id}' = '100123456700003' and r #>> '{b,tax_id_type}' = 'AE_TRN' and r #> '{b,gstin}' = 'null'::jsonb and t ->> 'regime' = r ->> 'regime', r::text);
  update public.organizations set country = 'US', gst_number = '12-3456789' where id = o; r := pg_temp.inv(o);
  perform pg_temp.res('26 a US studio: EIN', r ->> 'pos' = 'US' and r #>> '{b,tax_id_type}' = 'US_EIN', r::text);
  update public.studio_account set country = 'GB', tax_id = 'GB123456789', tax_id_type = 'UK_VAT' where org_id = o; r := pg_temp.inv(o);
  perform pg_temp.res('27 the billing details the studio typed win', r ->> 'pos' = 'GB' and r #>> '{b,tax_id}' = 'GB123456789' and r #>> '{b,tax_id_type}' = 'UK_VAT', r::text);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) Plan & billing price -----------------------------------------------------------------------
do $$ declare o uuid := pg_temp.get('SA')::uuid; r jsonb; pl uuid; begin
  select id into pl from public.helm_plans where code = 'studio';
  insert into public.studio_subscriptions(org_id, plan_id, status) values (o, pl, 'active') on conflict (org_id) do update set plan_id = excluded.plan_id, status = 'active';
  insert into public.helm_plan_prices(plan_id, currency, price_monthly) values (pl, 'USD', 59) on conflict (plan_id, currency) do update set price_monthly = 59;
  update public.studio_account set billing_currency = 'INR' where org_id = o;
  perform pg_temp.login('a_admin@a.test'); r := public.my_subscription(); perform pg_temp.su();
  perform pg_temp.res('28 billed in rupees: the list price', r #>> '{plan,currency}' = 'INR' and (r #>> '{plan,price_monthly}')::numeric = (select coalesce((select price_monthly from public.helm_plan_prices where plan_id = pl and currency = 'INR'), price_monthly) from public.helm_plans where id = pl), (r -> 'plan')::text);
  update public.studio_account set billing_currency = 'USD' where org_id = o;
  perform pg_temp.login('a_admin@a.test'); r := public.my_subscription(); perform pg_temp.su();
  perform pg_temp.res('29 billed in dollars: $59', r #>> '{plan,currency}' = 'USD' and (r #>> '{plan,price_monthly}')::numeric = 59, (r -> 'plan')::text);
  update public.studio_account set billing_currency = 'EUR' where org_id = o;
  perform pg_temp.login('a_admin@a.test'); r := public.my_subscription(); perform pg_temp.su();
  perform pg_temp.res('30 no price in that currency: the list price, never empty', r #>> '{plan,currency}' = 'INR' and (r #>> '{plan,price_monthly}')::numeric > 0, (r -> 'plan')::text);
  perform pg_temp.login('a_staff@a.test'); r := public.my_subscription(); perform pg_temp.su();
  perform pg_temp.res('31 a team member still gets the status only', not r ? 'plan' and r ->> 'status' = 'active', r::text);
exception when others then perform pg_temp.su(); insert into _rs(name, result) values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
select pg_temp.su();
select name, result from _rs where result <> 'PASS' order by n;
select case when count(*) = 34 and bool_and(result = 'PASS') then 'R305-SETUP: ALL PASS (34/34)' else 'R305-SETUP: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
