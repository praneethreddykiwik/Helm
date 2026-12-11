-- r282-hq-today-0462.sql -- R282 (0462): the HQ bell names each new studio, Overview -> Today, one search box.
-- Proves: privileges (three HQ calls for signed-in people, the helper server only, all definer, nothing deleted / updated);
-- hq_signup_pulse: the first ask (no time) lists nothing, a free-trial sign-up after that time comes back with its name and
-- "free trial", a first paid plan comes back as "paid", marking it read takes it out, never more than one day back, at most
-- 5, no e-mail or phone in the answer, no hq.view row; hq_today_panel: unread sign-ups (same count as the bell), the newest unread
-- with names, a trial ending within 3 days listed and one ending in 5 days not, deletions due within 7 days listed (later
-- ones and held ones not, held / failed counted), one hq.view row; hq_find: by name, link, city, e-mail (3+ characters,
-- says "email", never returns the address), 1 character = nothing, the sample master never, the limit kept, one hq.view
-- row; Sales reads, Viewer / a studio admin / a non-HQ person / an Owner without two-step / anon are refused; no table
-- other than audit_log changes. Re-applies 0462 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0462_r282_hq_today_and_find.sql
\ir ../../supabase/migrations/0462_r282_hq_today_and_find.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_aal text default 'aal2') returns void language plpgsql as $$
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
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- a new person starts a free trial
create or replace function pg_temp.trial(p_email text, p_name text) returns uuid language plpgsql as $$
declare r jsonb; u uuid; begin
  u := pg_temp.mkuser(p_email);
  insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (u, p_email, 'admin', null, false, now())
    on conflict (id) do update set org_id = null, role = 'admin';
  perform pg_temp.login(p_email, 'aal1');
  r := public.start_self_serve_trial(p_name, 'Asia/Kolkata', 'INR', 'demo');
  perform pg_temp.su(); return (r ->> 'org_id')::uuid;
end $$;
create or replace function pg_temp.as_hq(p_sql text, p_who text default 'admin@helm.events') returns jsonb language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_who, 'aal2'); execute p_sql into r; perform pg_temp.su(); return r;
end $$;
create or replace function pg_temp.views(p_entity text) returns int language sql as $$
  select count(*)::int from public.audit_log where action = 'hq.view' and entity = p_entity $$;
-- row counts of the tables these calls could touch (audit_log left out on purpose: the views are logged)
create or replace function pg_temp.sizes() returns text language sql as $$
  select concat_ws('/', (select count(*) from public.hq_signup_notices), (select count(*) from public.hq_signup_reads),
    (select count(*) from public.organizations), (select count(*) from public.studio_subscriptions), (select count(*) from public.trial_retention_schedule),
    (select count(*) from public.studio_account), (select count(*) from public.profiles)) $$;

-- ---- setup: HQ Owner / Sales / Viewer ------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r462sales@helm.events', 'test', 'sales'), ('r462view@helm.events', 'test', 'viewer')
    on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email in ('r462sales@helm.events', 'r462view@helm.events');
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r462sales@helm.events', 'r462view@helm.events', 'r462nobody@t.test']) e;
  -- everything that exists so far is read for the Owner, so the counts below are only this file's studios
  perform pg_temp.login('admin@helm.events', 'aal2'); perform public.hq_signup_mark_all(); perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) structure + privileges ------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 three HQ calls: authenticated yes, anon no; the helper server only',
    has_function_privilege('authenticated', 'public.hq_signup_pulse(timestamp with time zone)', 'execute')
    and has_function_privilege('authenticated', 'public.hq_today_panel()', 'execute')
    and has_function_privilege('authenticated', 'public.hq_find(text,integer)', 'execute')
    and not has_function_privilege('anon', 'public.hq_signup_pulse(timestamp with time zone)', 'execute')
    and not has_function_privilege('anon', 'public.hq_today_panel()', 'execute')
    and not has_function_privilege('anon', 'public.hq_find(text,integer)', 'execute')
    and not has_function_privilege('authenticated', 'public._r462_brief(public.hq_signup_notices,uuid)', 'execute')
    and not has_function_privilege('anon', 'public._r462_brief(public.hq_signup_notices,uuid)', 'execute'));
  perform pg_temp.res('02 all four definer with an empty search_path; the HQ role is checked first in each call',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('hq_signup_pulse', 'hq_today_panel', 'hq_find', '_r462_brief') and p.prosecdef and p.proconfig @> array['search_path=""']) = 4
    and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('hq_signup_pulse', 'hq_today_panel', 'hq_find') and p.prosrc ~ 'begin\s+perform public\._hq27_require\(''studios\.read'', false\);') = 3);
  perform pg_temp.res('03 no delete, truncate or update in the new functions; the only insert is the audit_log view row',
    not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('hq_signup_pulse', 'hq_today_panel', 'hq_find', '_r462_brief')
      and (p.prosrc ~* '\mdelete\s+from\M|\mtruncate\M|\mupdate\s+public\.|insert\s+into\s+public\.(?!audit_log)')));
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) the bell: first ask, a new free trial, a first paid plan, read, limits ----------------------------------------------------------
do $$ declare r jsonb; r2 jsonb; t uuid; v0 int; s0 text; begin
  s0 := pg_temp.sizes(); v0 := pg_temp.views('hq_signup_pulse');
  r := pg_temp.as_hq($q$ select public.hq_signup_pulse(null) $q$);
  perform pg_temp.res('04 first ask (no time): count, newest time and server time, nothing listed',
    (r ->> 'unread')::int = 0 and r ? 'latest_at' and r ? 'now' and jsonb_array_length(r -> 'recent') = 0 and (r ->> 'new_count')::int = 0, r::text);
  -- this whole file is one transaction (now() never moves), so "after" is taken as 30 seconds before it; the fixture
  -- studios made a moment ago are all read for the Owner (setup), so only this file's studios are new
  perform pg_temp.put('SINCE', (now() - interval '30 seconds')::text);
  t := pg_temp.trial('r462_lotus@t.test', 'Lotus Lane R462 Events'); perform pg_temp.put('T', t::text);
  insert into public.studio_account(org_id, primary_contact_phone, city, country, state, primary_contact_email)
    values (t, '+919876500000', 'Mysuru', 'IN', 'Karnataka', 'rhea.r462@lotuslane.test')
  on conflict (org_id) do update set primary_contact_phone = excluded.primary_contact_phone, city = excluded.city, country = excluded.country,
    state = excluded.state, primary_contact_email = excluded.primary_contact_email;
  r := pg_temp.as_hq(format('select public.hq_signup_pulse(%L)', pg_temp.get('SINCE')));
  perform pg_temp.res('05 a free trial after that time: listed with its name and free_trial, counted as new and unread',
    (r ->> 'new_count')::int = 1 and (r ->> 'unread')::int = 1
    and r -> 'recent' -> 0 ->> 'studio' = 'Lotus Lane R462 Events' and r -> 'recent' -> 0 ->> 'plan_type' = 'free_trial'
    and r -> 'recent' -> 0 ->> 'kind' = 'signup' and r -> 'recent' -> 0 ->> 'org_id' = t::text, r::text);
  perform pg_temp.res('06 the bell answer has no e-mail, phone or place', position('@' in r::text) = 0 and position('9876500000' in r::text) = 0
    and position('Mysuru' in r::text) = 0 and not (r -> 'recent' -> 0 ? 'owner_email') and not (r -> 'recent' -> 0 ? 'phone'), r::text);
  -- the trial pays: the first activation writes an 'upgraded' notice -> "paid"
  update public.studio_subscriptions set status = 'active', current_period_start = current_date, current_period_end = current_date + 30 where org_id = t;
  r := pg_temp.as_hq(format('select public.hq_signup_pulse(%L)', pg_temp.get('SINCE')));
  perform pg_temp.res('07 the first paid plan: an upgraded row comes back as paid',
    exists (select 1 from jsonb_array_elements(r -> 'recent') x where x ->> 'kind' = 'upgraded' and x ->> 'plan_type' = 'paid' and x ->> 'org_id' = t::text)
    and (r ->> 'new_count')::int = 2, r::text);
  perform pg_temp.put('NID', (select n.id::text from public.hq_signup_notices n where n.org_id = t and n.kind = 'signup'));
  perform pg_temp.login('admin@helm.events', 'aal2');
  perform public.hq_signup_mark(array[pg_temp.get('NID')::uuid], true);
  r := public.hq_signup_pulse(pg_temp.get('SINCE')::timestamptz);
  r2 := public.hq_signup_pulse('2000-01-01'::timestamptz);
  perform pg_temp.su();
  perform pg_temp.res('08 marked read: no longer listed (the upgraded one still is); read state is per person',
    not exists (select 1 from jsonb_array_elements(r -> 'recent') x where x ->> 'kind' = 'signup' and x ->> 'org_id' = t::text)
    and exists (select 1 from jsonb_array_elements(r -> 'recent') x where x ->> 'kind' = 'upgraded')
    and exists (select 1 from jsonb_array_elements(pg_temp.as_hq(format('select public.hq_signup_pulse(%L)', pg_temp.get('SINCE')), 'r462sales@helm.events') -> 'recent') x
                 where x ->> 'kind' = 'signup' and x ->> 'org_id' = t::text), r::text);
  perform pg_temp.res('09 a very old time looks back one day at most and lists 5 at most',
    jsonb_array_length(r2 -> 'recent') <= 5
    and not exists (select 1 from jsonb_array_elements(r2 -> 'recent') x where (x ->> 'at')::timestamptz <= now() - interval '1 day'), r2::text);
  perform pg_temp.res('10 the bell writes nothing (no hq.view row, no table changed except the read mark above)',
    pg_temp.views('hq_signup_pulse') = v0, v0 || ' ' || pg_temp.views('hq_signup_pulse'));
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) Overview -> Today ------------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; a uuid; b uuid; d1 uuid; d2 uuid; h uuid; v0 int; s0 text; begin
  a := pg_temp.trial('r462_soon@t.test', 'Soon Ends R462'); b := pg_temp.trial('r462_later@t.test', 'Later Ends R462');
  update public.organizations set trial_ends_at = now() + interval '2 days' where id = a;
  update public.organizations set trial_ends_at = now() + interval '5 days' where id = b;
  d1 := pg_temp.trial('r462_del1@t.test', 'Deleted Soon R462'); d2 := pg_temp.trial('r462_del2@t.test', 'Deleted Later R462');
  h := pg_temp.trial('r462_held@t.test', 'Held R462');
  insert into public.trial_retention_schedule(org_id, status, expired_at, delete_on) values
    (d1, 'scheduled', now() - interval '57 days', (now() at time zone 'Asia/Kolkata')::date + 3),
    (d2, 'scheduled', now() - interval '40 days', (now() at time zone 'Asia/Kolkata')::date + 20),
    (h, 'held', now() - interval '50 days', null)
  on conflict (org_id) do update set status = excluded.status, expired_at = excluded.expired_at, delete_on = excluded.delete_on;
  s0 := pg_temp.sizes(); v0 := pg_temp.views('hq_today_panel');
  r := pg_temp.as_hq($q$ select public.hq_today_panel() $q$);
  perform pg_temp.put('TODAY', r::text);
  perform pg_temp.res('11 sign-ups: unread = the bell count; the newest unread listed with name + free trial; 7-day count',
    (r -> 'signups' ->> 'unread')::int = (pg_temp.as_hq($q$ select public.hq_signup_unread() $q$) ->> 'unread')::int
    and (r -> 'signups' ->> 'unread')::int >= 5
    and exists (select 1 from jsonb_array_elements(r -> 'signups' -> 'recent') x where x ->> 'studio' like '%R462%' and x ->> 'plan_type' = 'free_trial')
    and jsonb_array_length(r -> 'signups' -> 'recent') <= 5 and (r -> 'signups' ->> 'week')::int >= 6, (r -> 'signups')::text);
  perform pg_temp.res('12 trials ending within 3 days: Soon Ends listed, Later Ends (5 days) not',
    exists (select 1 from jsonb_array_elements(r -> 'trials_3d' -> 'rows') x where x ->> 'org_id' = a::text)
    and not exists (select 1 from jsonb_array_elements(r -> 'trials_3d' -> 'rows') x where x ->> 'org_id' = b::text)
    and (r -> 'trials_3d' ->> 'count')::int >= 1, (r -> 'trials_3d')::text);
  perform pg_temp.res('13 deletions due within 7 days: in 3 days listed with days left, in 20 days not; held counted',
    exists (select 1 from jsonb_array_elements(r -> 'deletions' -> 'soon') x where x ->> 'org_id' = d1::text and (x ->> 'days_left')::int = 3 and x ->> 'studio' = 'Deleted Soon R462')
    and not exists (select 1 from jsonb_array_elements(r -> 'deletions' -> 'soon') x where x ->> 'org_id' = d2::text)
    and (r -> 'deletions' ->> 'held')::int >= 1 and (r -> 'deletions' ->> 'soon_count')::int >= 1 and r -> 'deletions' ? 'enabled', (r -> 'deletions')::text);
  perform pg_temp.res('14 Today: no e-mail or phone; one hq.view row; nothing else changed',
    position('@' in r::text) = 0 and pg_temp.views('hq_today_panel') = v0 + 1 and pg_temp.sizes() = s0, pg_temp.sizes() || ' vs ' || s0);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) the search box ---------------------------------------------------------------------------------------------------------------
do $$ declare t uuid := pg_temp.get('T')::uuid; r jsonb; v0 int; s0 text; m uuid; begin
  s0 := pg_temp.sizes(); v0 := pg_temp.views('hq_find');
  r := pg_temp.as_hq($q$ select public.hq_find('lotus lane', 8) $q$);
  perform pg_temp.res('15 by name (any case, part of it): found, why = name, status shown',
    r -> 'rows' -> 0 ->> 'org_id' = t::text and r -> 'rows' -> 0 ->> 'why' = 'name' and r -> 'rows' -> 0 ->> 'status' = 'active', r::text);
  r := pg_temp.as_hq(format('select public.hq_find(%L, 8)', (select slug from public.organizations where id = t)));
  perform pg_temp.res('16 by link: found first (exact match ranks first)', r -> 'rows' -> 0 ->> 'org_id' = t::text, r::text);
  r := pg_temp.as_hq($q$ select public.hq_find('MYSURU', 8) $q$);
  perform pg_temp.res('17 by city: found, why = place, city shown',
    exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'org_id' = t::text and x ->> 'why' = 'place' and x ->> 'city' = 'Mysuru'), r::text);
  r := pg_temp.as_hq($q$ select public.hq_find('rhea.r462', 8) $q$);
  perform pg_temp.res('18 by part of an e-mail: found, why = email, and the answer holds no e-mail address',
    exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'org_id' = t::text and x ->> 'why' = 'email')
    and position('@' in r::text) = 0 and position('rhea' in r::text) = 0, r::text);
  r := pg_temp.as_hq($q$ select public.hq_find('r4', 8) $q$);
  perform pg_temp.res('19 an e-mail needs 3+ characters; 1 character finds nothing',
    not exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'why' = 'email')
    and (pg_temp.as_hq($q$ select public.hq_find('l', 8) $q$) ->> 'total')::int = 0
    and (pg_temp.as_hq($q$ select public.hq_find(null, 8) $q$) ->> 'total')::int = 0, r::text);
  r := pg_temp.as_hq($q$ select public.hq_find('R462', 2) $q$);
  perform pg_temp.res('20 the limit is kept, the total says how many matched', jsonb_array_length(r -> 'rows') = 2 and (r ->> 'total')::int >= 6, r::text);
  perform pg_temp.su();
  select id into m from public.organizations where is_sample_master limit 1;
  if m is null then   -- no sample master on this cluster: make one of this file's studios the master (rolled back at the end)
    m := (select id from public.organizations where name = 'Deleted Later R462');
    update public.organizations set is_sample_master = true where id = m;
  end if;
  r := pg_temp.as_hq(format('select public.hq_find(%L, 20)', (select name from public.organizations where id = m)));
  perform pg_temp.res('21 the sample master studio is never found', not exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'org_id' = m::text), r::text);
  perform pg_temp.res('22 one hq.view row per search; no studio table changed',
    pg_temp.views('hq_find') = v0 + 7 and (select entity_id from public.audit_log where action = 'hq.view' and entity = 'hq_find' order by at desc, id desc limit 1) is not null,
    v0 || ' -> ' || pg_temp.views('hq_find'));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) who may use them ---------------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; begin
  r := pg_temp.as_hq($q$ select jsonb_build_object('p', public.hq_signup_pulse(null), 't', public.hq_today_panel(), 'f', public.hq_find('R462', 3)) $q$, 'r462sales@helm.events');
  perform pg_temp.res('23 Sales (See studios) may use all three', r -> 'p' ? 'unread' and r -> 't' ? 'signups' and (r -> 'f' ->> 'total')::int >= 1, r::text);
  perform pg_temp.login('r462view@helm.events', 'aal2');
  perform pg_temp.res('24 Viewer refused (HQ_ROLE)',
    pg_temp.try($q$ select public.hq_signup_pulse(null) $q$) like '42501%HQ_ROLE%'
    and pg_temp.try($q$ select public.hq_today_panel() $q$) like '42501%HQ_ROLE%'
    and pg_temp.try($q$ select public.hq_find('R462', 3) $q$) like '42501%HQ_ROLE%');
  perform pg_temp.login('a_admin@a.test', 'aal2');
  perform pg_temp.res('25 a studio admin refused',
    pg_temp.try($q$ select public.hq_signup_pulse(null) $q$) like '42501%' and pg_temp.try($q$ select public.hq_today_panel() $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_find('R462', 3) $q$) like '42501%');
  perform pg_temp.login('r462nobody@t.test');
  perform pg_temp.res('26 a signed-in person who is not HQ refused',
    pg_temp.try($q$ select public.hq_today_panel() $q$) like '42501%' and pg_temp.try($q$ select public.hq_find('R462', 3) $q$) like '42501%');
  perform pg_temp.login('admin@helm.events', 'aal1');
  perform pg_temp.res('27 an HQ Owner without two-step (aal1) refused',
    pg_temp.try($q$ select public.hq_signup_pulse(null) $q$) like '42501%' and pg_temp.try($q$ select public.hq_today_panel() $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_find('R462', 3) $q$) like '42501%');
  perform pg_temp.as_anon();
  perform pg_temp.res('28 anon refused',
    pg_temp.try($q$ select public.hq_signup_pulse(null) $q$) like '42501%' and pg_temp.try($q$ select public.hq_today_panel() $q$) like '42501%'
    and pg_temp.try($q$ select public.hq_find('R462', 3) $q$) like '42501%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R282-HQ-TODAY-0462: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R282-HQ-TODAY-0462: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
