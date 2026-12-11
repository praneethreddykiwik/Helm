-- r275-hq-signup-0459.sql -- R275: Helm HQ is told about every new studio (free trial / paid plan / Google) and every first paid plan.
-- Proves: a free-trial sign-up, a "pay now" sign-up and a Google sign-up each write ONE 'signup' notice (from the organizations
-- trigger); HQ's list shows studio, plan type, plan, payment pending, studio-zone + India time, owner name, owner e-mail + phone
-- MASKED (no raw address anywhere), country / city, e-mail / Google, referral code, trial end; the first activation of a trial /
-- direct studio writes ONE 'upgraded' notice (replay adds none), a lapsed paid plan renewing or a restart after a pause writes none;
-- the sample master studio writes none; a broken notice table never blocks a sign-up; read / unread per HQ person (never a delete),
-- mark all; filters; Sales may read + "Show" through hq_reveal, Viewer / a studio admin / anon are refused, the tables are closed
-- to the app; feed writes one hq.view row; the trial-retention keep list holds the new table; re-run safe (backfill once).
-- Re-applies 0459 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0459_r275_hq_signup_notices.sql
\ir ../../supabase/migrations/0459_r275_hq_signup_notices.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_aal text default 'aal1') returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', p_aal)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- a new person starts a free trial
create or replace function pg_temp.trial(p_email text, p_name text) returns uuid language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.mkuser(p_email); perform pg_temp.login(p_email);
  r := public.start_self_serve_trial(p_name, 'Asia/Kolkata', 'INR', 'demo');
  perform pg_temp.su(); return (r ->> 'org_id')::uuid;
end $$;
-- the HQ feed row of one studio + kind, as the given HQ person
create or replace function pg_temp.row_of(p_org uuid, p_kind text, p_who text default 'admin@helm.events') returns jsonb language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_who, 'aal2');
  r := public.hq_signup_feed('all', 200, 0);
  perform pg_temp.su();
  return (select x from jsonb_array_elements(r -> 'rows') x where x ->> 'org_id' = p_org::text and x ->> 'kind' = p_kind limit 1);
end $$;
create or replace function pg_temp.cnt(p_org uuid, p_kind text) returns int language sql as $$
  select count(*)::int from public.hq_signup_notices where org_id = p_org and kind = p_kind $$;

-- ---- setup: HQ Owner / Sales / Viewer, a plan, sample template on --------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r275sales@helm.events', 'test', 'sales'), ('r275view@helm.events', 'test', 'viewer')
    on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email in ('r275sales@helm.events', 'r275view@helm.events');
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r275sales@helm.events', 'r275view@helm.events']) e;
  update public.helm_hq_settings set hq_reauth_minutes = 15 where id;
  insert into public.helm_plans(code, name, price_monthly, currency, active) values ('r275studio', 'R275 Studio', 2999, 'INR', true)
    on conflict (code) do update set active = true, name = 'R275 Studio';
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) structure + privileges -------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 two tables, RLS on, no policy, no app table privilege',
    (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.hq_signup_notices'::regclass, 'public.hq_signup_reads'::regclass))
    and not exists (select 1 from pg_policies where tablename in ('hq_signup_notices', 'hq_signup_reads'))
    and not has_table_privilege('authenticated', 'public.hq_signup_notices', 'select')
    and not has_table_privilege('anon', 'public.hq_signup_notices', 'select')
    and not has_table_privilege('authenticated', 'public.hq_signup_reads', 'select,insert,update,delete'));
  perform pg_temp.res('02 triggers on organizations (insert) + studio_subscriptions (insert / update of status)',
    exists (select 1 from pg_trigger where tgname = 'zz_r459_hq_signup' and tgrelid = 'public.organizations'::regclass and not tgisinternal)
    and exists (select 1 from pg_trigger where tgname = 'zz_r459_hq_upgrade' and tgrelid = 'public.studio_subscriptions'::regclass and not tgisinternal));
  perform pg_temp.res('03 HQ calls: authenticated yes, anon no; helpers server only',
    has_function_privilege('authenticated', 'public.hq_signup_feed(text,integer,integer)', 'execute')
    and has_function_privilege('authenticated', 'public.hq_signup_unread()', 'execute')
    and has_function_privilege('authenticated', 'public.hq_signup_mark(uuid[],boolean)', 'execute')
    and has_function_privilege('authenticated', 'public.hq_signup_mark_all()', 'execute')
    and not has_function_privilege('anon', 'public.hq_signup_feed(text,integer,integer)', 'execute')
    and not has_function_privilege('anon', 'public.hq_signup_unread()', 'execute')
    and not has_function_privilege('authenticated', 'public._r459_add(uuid,text,jsonb,text,timestamp with time zone)', 'execute')
    and not has_function_privilege('authenticated', 'public._r459_row(public.hq_signup_notices,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r459_unread(uuid)', 'execute'));
  perform pg_temp.res('04 trial retention keeps the HQ record; every org table still classified purge / keep',
    'hq_signup_notices' = any (public._tr184_keep_tables()) and not ('hq_signup_notices' = any (public._tr184_purge_tables()))
    and not exists (select 1 from unnest(public._tr184_org_tables()) t where t <> all(public._tr184_purge_tables()) and t <> all(public._tr184_keep_tables())));
  perform pg_temp.res('05 re-run safe: one key per studio (the 30-day backfill ran twice, no duplicates)',
    not exists (select 1 from public.hq_signup_notices group by dedupe_key having count(*) > 1)
    and (select count(*) from public.organizations o where o.created_at > now() - interval '30 days' and not coalesce(o.is_sample_master, false)
          and not exists (select 1 from public.hq_signup_notices n where n.org_id = o.id and n.kind = 'signup')) = 0);
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) a free-trial sign-up -----------------------------------------------------------------------------------------------------
do $$ declare t uuid; r jsonb; begin
  t := pg_temp.trial('r275_trial@t.test', 'R275 Trial Studio'); perform pg_temp.put('T', t::text);
  update public.profiles set full_name = 'Trial Owner' where id = pg_temp.uid('r275_trial@t.test');
  insert into public.studio_account(org_id, primary_contact_phone, city, country, state, referred_by)
    values (t, '+919876543210', 'Hyderabad', 'IN', 'Telangana', 'FRIEND26')
  on conflict (org_id) do update set primary_contact_phone = excluded.primary_contact_phone, city = excluded.city, country = excluded.country,
    state = excluded.state, referred_by = excluded.referred_by;
  perform pg_temp.res('06 trial sign-up: ONE signup notice', pg_temp.cnt(t, 'signup') = 1, pg_temp.cnt(t, 'signup')::text);
  r := pg_temp.row_of(t, 'signup');
  perform pg_temp.res('07 trial row: studio, free_trial, trial end (studio day), status trial, owner name, e-mail sign-up',
    r ->> 'studio' = 'R275 Trial Studio' and r ->> 'plan_type' = 'free_trial' and r ->> 'trial_ends_on' is not null
    and r ->> 'status' = 'trial' and r ->> 'owner_name' = 'Trial Owner' and r ->> 'method' = 'email'
    and (r ->> 'owner_user_id')::uuid = pg_temp.uid('r275_trial@t.test') and not (r ->> 'read')::boolean, coalesce(r::text, 'no row'));
  perform pg_temp.res('08 times: the studio zone (_r23_tz) + India time, both YYYY-MM-DD HH24:MI of the studio''s creation',
    r ->> 'tz' = public._r23_tz(t)
    and r ->> 'signup_local' = to_char((select o.created_at from public.organizations o where o.id = t) at time zone public._r23_tz(t), 'YYYY-MM-DD HH24:MI')
    and r ->> 'signup_ist' = to_char((select o.created_at from public.organizations o where o.id = t) at time zone 'Asia/Kolkata', 'YYYY-MM-DD HH24:MI')
    and (r ->> 'signup_at')::timestamptz = (select o.created_at from public.organizations o where o.id = t), coalesce(r::text, ''));
  perform pg_temp.res('09 owner e-mail + phone MASKED, city / state / country, referral code',
    r ->> 'owner_email' = 'r2' || chr(8226) || chr(8226) || chr(8226) || '@t.test'
    and r ->> 'phone' = repeat(chr(8226), 10) || '10'
    and r ->> 'city' = 'Hyderabad' and r ->> 'state' = 'Telangana' and r ->> 'country' = 'IN'
    and r -> 'referral' ->> 'code' = 'FRIEND26' and (r ->> 'masked')::boolean, coalesce(r::text, ''));
  perform pg_temp.res('10 no raw address / phone anywhere in the HQ answer',
    position('r275_trial@t.test' in r::text) = 0 and position('98765' in r::text) = 0, r::text);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) a "pay now" sign-up and a Google sign-up ----------------------------------------------------------------------------------
do $$ declare d uuid; g uuid; r jsonb; v text; u uuid; begin
  perform pg_temp.mkuser('r275_direct@t.test'); v := public._account_terms_version();
  perform pg_temp.login('r275_direct@t.test');
  perform public.accept_account_terms(v, 'test-agent', 'signup');
  r := public.create_direct_studio('R275 Direct Studio', 'r275studio', 'yearly', v, 'test-agent');
  perform pg_temp.su(); d := (r ->> 'org_id')::uuid; perform pg_temp.put('D', d::text);
  r := pg_temp.row_of(d, 'signup');
  perform pg_temp.res('11 pay-now sign-up: ONE notice; paid, plan R275 Studio yearly, payment pending, no trial end',
    pg_temp.cnt(d, 'signup') = 1 and r ->> 'plan_type' = 'paid' and r ->> 'plan_code' = 'r275studio' and r ->> 'plan_name' = 'R275 Studio'
    and r ->> 'interval' = 'yearly' and (r ->> 'payment_pending')::boolean and r ->> 'trial_ends_on' is null, coalesce(r::text, 'no row'));
  u := pg_temp.mkuser('r275_google@t.test');
  insert into auth.identities(user_id, identity_data, provider, provider_id)
    values (u, jsonb_build_object('sub', 'g-r275', 'email', 'r275_google@t.test'), 'google', 'g-r275');
  g := pg_temp.trial('r275_google@t.test', 'R275 Google Studio'); perform pg_temp.put('G', g::text);
  r := pg_temp.row_of(g, 'signup');
  perform pg_temp.res('12 Google sign-up: method google', r ->> 'method' = 'google', coalesce(r::text, 'no row'));
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) first paid plan = 'upgraded'; replay / renewal / restart = nothing -------------------------------------------------------
do $$ declare t uuid := pg_temp.get('T')::uuid; d uuid := pg_temp.get('D')::uuid; r jsonb; x jsonb; s public.studio_subscriptions; begin
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_activate_plan(t, 'r275studio', 'monthly', 3538.82, 'upi', current_date, current_date, 'UPI-R275');
  perform pg_temp.su(); select * into s from public.studio_subscriptions where org_id = t;
  perform pg_temp.res('13 trial -> paid: activation unchanged (active) + ONE upgraded notice from free_trial with plan + billing',
    r ->> 'result' = 'activated' and s.status = 'active' and pg_temp.cnt(t, 'upgraded') = 1, coalesce(r::text, ''));
  x := pg_temp.row_of(t, 'upgraded');
  perform pg_temp.res('14 upgraded row: from free_trial, R275 Studio, monthly, period',
    x -> 'detail' ->> 'from' = 'free_trial' and x -> 'detail' ->> 'plan' = 'R275 Studio' and x -> 'detail' ->> 'interval' = 'monthly'
    and x -> 'detail' ->> 'period_start' is not null and x ->> 'studio' = 'R275 Trial Studio', coalesce(x::text, 'no row'));
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_activate_plan(t, 'r275studio', 'monthly', 3538.82, 'upi', current_date, current_date, 'UPI-R275');
  perform pg_temp.su();
  perform pg_temp.res('15 the same payment again (replay): still ONE upgraded notice', pg_temp.cnt(t, 'upgraded') = 1);
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_activate_plan(d, 'r275studio', 'yearly', 35388, 'bank', current_date, current_date, 'NEFT-R275');
  perform pg_temp.su();
  x := pg_temp.row_of(d, 'upgraded');
  perform pg_temp.res('16 pay-now studio pays: ONE upgraded notice from direct_signup',
    pg_temp.cnt(d, 'upgraded') = 1 and x -> 'detail' ->> 'from' = 'direct_signup', coalesce(x::text, r::text));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ declare l uuid; p uuid; begin
  -- a paid studio whose plan lapsed (past_due with a paid period) renews; a paused never-paid trial is restarted
  l := pg_temp.trial('r275_lapsed@t.test', 'R275 Lapsed Studio');
  p := pg_temp.trial('r275_paused@t.test', 'R275 Paused Studio');
  perform pg_temp.su();
  update public.studio_subscriptions set status = 'past_due', current_period_start = current_date - 40, current_period_end = current_date - 10 where org_id = l;
  update public.studio_subscriptions set status = 'active', current_period_start = current_date, current_period_end = current_date + 30 where org_id = l;
  update public.studio_subscriptions set status = 'suspended' where org_id = p;
  update public.studio_subscriptions set status = 'active', current_period_start = current_date, current_period_end = current_date + 30 where org_id = p;
  perform pg_temp.res('17 a lapsed paid plan renewing / a restart after a pause: no upgraded notice',
    pg_temp.cnt(l, 'upgraded') = 0 and pg_temp.cnt(p, 'upgraded') = 0, pg_temp.cnt(l, 'upgraded') || '/' || pg_temp.cnt(p, 'upgraded'));
exception when others then perform pg_temp.su(); insert into _rs values ('17x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) never for the sample master; never blocks a sign-up ---------------------------------------------------------------------
do $$ declare m uuid := gen_random_uuid(); b uuid; e text; begin
  perform pg_temp.su();
  insert into public.organizations(id, name, slug, is_sample_master) values (m, 'R275 Sample Master', 'r275-sample-master', true);
  perform pg_temp.res('18 the sample master studio: no notice', pg_temp.cnt(m, 'signup') = 0);
  alter table public.hq_signup_notices rename to hq_signup_notices_r275_away;
  e := pg_temp.try($q$ select pg_temp.trial('r275_broken@t.test', 'R275 Broken Notice Studio') $q$);
  alter table public.hq_signup_notices_r275_away rename to hq_signup_notices;
  b := (select o.id from public.organizations o where o.name = 'R275 Broken Notice Studio');
  perform pg_temp.res('19 a broken notice table never blocks the sign-up (studio created, no notice)',
    e = '' and b is not null and pg_temp.cnt(b, 'signup') = 0, e);
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) read / unread per HQ person; mark all; filters ----------------------------------------------------------------------------
do $$ declare t uuid := pg_temp.get('T')::uuid; n_id uuid; r jsonb; u0 int; u1 int; u2 int; s0 int; rows0 bigint; begin
  select id into n_id from public.hq_signup_notices where org_id = t and kind = 'signup';
  perform pg_temp.login('r275sales@helm.events', 'aal2'); s0 := (public.hq_signup_unread() ->> 'unread')::int;
  perform pg_temp.login('admin@helm.events', 'aal2');
  u0 := (public.hq_signup_unread() ->> 'unread')::int;
  r := public.hq_signup_mark(array[n_id], true); u1 := (r ->> 'unread')::int;
  perform pg_temp.su(); perform pg_temp.res('20 mark read: unread -1 for me, the row says read', u1 = u0 - 1 and (pg_temp.row_of(t, 'signup') ->> 'read')::boolean, u0 || '->' || u1);
  perform pg_temp.login('r275sales@helm.events', 'aal2');
  perform pg_temp.res('21 read state is per HQ person (Sales still unread)', (public.hq_signup_unread() ->> 'unread')::int = s0);
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_signup_feed('unread', 200, 0);
  perform pg_temp.res('22 filter unread leaves out the read one; filter upgraded = upgraded only',
    not exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'id' = n_id::text)
    and not exists (select 1 from jsonb_array_elements(public.hq_signup_feed('upgraded', 200, 0) -> 'rows') x where x ->> 'kind' <> 'upgraded')
    and exists (select 1 from jsonb_array_elements(public.hq_signup_feed('upgraded', 200, 0) -> 'rows') x));
  perform pg_temp.su(); select count(*) into rows0 from public.hq_signup_reads;
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_signup_mark(array[n_id], false); u2 := (r ->> 'unread')::int;
  perform pg_temp.su();
  perform pg_temp.res('23 mark unread: back to unread, the read row kept (read_at null - nothing deleted)',
    u2 = u0 and (select count(*) from public.hq_signup_reads) = rows0
    and (select r2.read_at from public.hq_signup_reads r2 where r2.notice_id = n_id and r2.user_id = pg_temp.uid('admin@helm.events')) is null, u0 || '/' || u2);
  perform pg_temp.login('admin@helm.events', 'aal2');
  r := public.hq_signup_mark_all();
  perform pg_temp.res('24 mark all read: 0 unread; a 2nd time changes nothing',
    (r ->> 'unread')::int = 0 and (public.hq_signup_mark_all() ->> 'changed')::int = 0, r::text);
  perform pg_temp.res('25 bad filter / more than 200 ids refused',
    pg_temp.try($q$ select public.hq_signup_feed('everything', 10, 0) $q$) like '22023%'
    and pg_temp.try($q$ select public.hq_signup_mark((select array_agg(gen_random_uuid()) from generate_series(1, 201)), true) $q$) like '22023%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 7) who may see it; Show = hq_reveal; the view is logged ---------------------------------------------------------------------
do $$ declare t uuid := pg_temp.get('T')::uuid; r jsonb; e text; n0 int; n1 int; begin
  perform pg_temp.su(); select count(*) into n0 from public.audit_log where action = 'hq.view' and entity = 'hq_signups';
  perform pg_temp.login('r275sales@helm.events', 'aal2');
  r := public.hq_signup_feed('all', 5, 0);
  perform pg_temp.su(); select count(*) into n1 from public.audit_log where action = 'hq.view' and entity = 'hq_signups';
  perform pg_temp.res('26 Sales (See studios) reads the list; one hq.view row per list', jsonb_typeof(r -> 'rows') = 'array' and n1 = n0 + 1, n0 || '->' || n1);
  perform pg_temp.put('TU', pg_temp.uid('r275_trial@t.test')::text);
  perform pg_temp.login('r275sales@helm.events', 'aal2');
  r := public.hq_reveal('member', pg_temp.get('TU'), 'email');
  e := public.hq_reveal('studio', t::text, 'phone') ->> 'value';
  perform pg_temp.su();
  perform pg_temp.res('27 Show: hq_reveal gives the real owner e-mail and studio phone (logged by hq_reveal)',
    r ->> 'value' = 'r275_trial@t.test' and e = '+919876543210', r::text || ' ' || coalesce(e, ''));
  perform pg_temp.login('r275view@helm.events', 'aal2');
  e := pg_temp.try($q$ select public.hq_signup_feed('all', 5, 0) $q$);
  perform pg_temp.res('28 Viewer refused (HQ_ROLE)', e like '42501%HQ_ROLE%', e);
  perform pg_temp.login('a_admin@a.test', 'aal2');
  perform pg_temp.res('29 a studio admin: list, count and marks refused; tables closed',
    pg_temp.try($q$ select public.hq_signup_feed('all', 5, 0) $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_signup_unread() $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_signup_mark_all() $q$) like '42501%'
    and pg_temp.try($q$ select count(*) from public.hq_signup_notices $q$) like '42501%');
  perform pg_temp.as_anon();
  perform pg_temp.res('30 anon refused', pg_temp.try($q$ select public.hq_signup_feed('all', 5, 0) $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_signup_unread() $q$) like '42501%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R275-HQ-SIGNUP-0459: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R275-HQ-SIGNUP-0459: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
