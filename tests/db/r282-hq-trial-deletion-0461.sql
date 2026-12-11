-- r282-hq-trial-deletion-0461.sql -- R282: Helm HQ sees the free-trial deletion list and can hold / release one studio.
-- Proves: privileges (two HQ calls for signed-in people, helpers + every 0184 platform function still server only, tables
-- closed); switch OFF: an ended trial shows as "not scheduled yet" with the date it would get (>= 30 days); switch ON:
-- scheduled + deletion date + days left + the 30-day warning and its e-mail state; search by name / link; filters;
-- one studio only (p_org); no e-mail address in the answer; Owner holds with a reason (HQ log + run log), the hold
-- survives the hourly check, Admin releases (scheduled again with >= 30 days' notice); refusals (already on hold, not
-- on hold, no reason, a paid studio, a deleted studio, a bad filter); a by-hand deletion shows as deleted with rows,
-- files left and "by hand"; Sales reads but can't hold; Viewer, a studio admin, a signed-in non-HQ person, an HQ owner
-- without two-step and anon are refused; NOTHING is deleted by any of these calls.
-- Re-applies 0461 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0461_r282_hq_trial_deletion.sql
\ir ../../supabase/migrations/0461_r282_hq_trial_deletion.sql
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
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- a new person starts a free trial (as in trial-retention-0184.sql)
create or replace function pg_temp.trial(p_email text, p_name text) returns uuid language plpgsql as $$
declare r jsonb; u uuid; begin
  u := pg_temp.mkuser(p_email);
  insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (u, p_email, 'admin', null, false, now())
    on conflict (id) do update set org_id = null, role = 'admin';
  perform pg_temp.login(p_email, 'aal1');
  r := public.start_self_serve_trial(p_name, 'Asia/Kolkata', 'INR', 'demo');
  perform pg_temp.su(); return (r ->> 'org_id')::uuid;
end $$;
-- the trial ended p_days ago; the daily billing job has moved the subscription to past_due
create or replace function pg_temp.expire(p_org uuid, p_days integer) returns void language plpgsql as $$
begin
  update public.organizations set trial_ends_at = now() - make_interval(days => p_days) where id = p_org;
  update public.studio_subscriptions set status = 'past_due',
         trial_ends_at = ((now() - make_interval(days => p_days)) at time zone 'UTC')::date where org_id = p_org;
end $$;
-- row counts of every org table for one studio
create or replace function pg_temp.snap(p_org uuid) returns jsonb language plpgsql as $$
declare t text; n bigint; v jsonb := '{}'::jsonb; begin
  foreach t in array public._tr184_org_tables() loop
    execute format('select count(*) from public.%I where org_id = $1', t) into n using p_org;
    if n > 0 then v := v || jsonb_build_object(t, n); end if;
  end loop;
  return v;
end $$;
-- true when no table lost a row between two snapshots (the 0184 bell / ledger rows the hourly check writes may be added)
create or replace function pg_temp.no_loss(p_before text, p_after jsonb) returns boolean language sql as $$
  select not exists (select 1 from jsonb_each_text(p_before::jsonb) b where coalesce((p_after ->> b.key)::bigint, 0) < b.value::bigint) $$;
create or replace function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Kolkata')::date $$;
-- the HQ list as the given HQ person
create or replace function pg_temp.list(p_who text, p_search text default null, p_show text default 'all', p_org uuid default null) returns jsonb language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_who, 'aal2');
  r := public.hq_trial_deletion_list(p_search, p_show, p_org, 200, 0);
  perform pg_temp.su(); return r;
end $$;
create or replace function pg_temp.row_of(p_org uuid, p_who text default 'admin@helm.events') returns jsonb language sql as $$
  select x from jsonb_array_elements(pg_temp.list(p_who) -> 'rows') x where x ->> 'org_id' = p_org::text limit 1 $$;
create or replace function pg_temp.ids(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'org_id'), '{}') from jsonb_array_elements(r -> 'rows') x $$;

-- ---- setup: HQ Owner / Admin / Sales / Viewer, two ended trials, one running trial, one paid studio ------------------------------------
do $$ declare t1 uuid; t2 uuid; t3 uuid; p uuid; begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r282adm@helm.events', 'test', 'admin'), ('r282sales@helm.events', 'test', 'sales'),
    ('r282view@helm.events', 'test', 'viewer') on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email in ('r282adm@helm.events', 'r282sales@helm.events', 'r282view@helm.events');
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r282adm@helm.events', 'r282sales@helm.events', 'r282view@helm.events', 'r282nobody@t.test']) e;
  update public.helm_hq_settings set hq_reauth_minutes = 15 where id;
  -- deletion switch OFF to begin with (the 0184 default)
  update public.helm_trial_retention set delete_enabled = false, retention_days = 60, require_email_notice = true where id;
  t1 := pg_temp.trial('r282_one@t.test', 'Marigold R282 Events'); perform pg_temp.put('T1', t1::text);
  t2 := pg_temp.trial('r282_two@t.test', 'Lotus R282 Decor'); perform pg_temp.put('T2', t2::text);
  t3 := pg_temp.trial('r282_run@t.test', 'Running R282 Trial'); perform pg_temp.put('T3', t3::text);
  p := pg_temp.trial('r282_paid@t.test', 'Paid R282 Studio'); perform pg_temp.put('P', p::text);
  perform pg_temp.expire(t1, 40); perform pg_temp.expire(t2, 45); perform pg_temp.expire(p, 50);
  insert into public.subscription_payments(org_id, amount, currency, paid_on, method)
    values (p, 2999, 'INR', current_date, 'upi');
  perform pg_temp.put('SNAP1', pg_temp.snap(t1)::text); perform pg_temp.put('SNAP2', pg_temp.snap(t2)::text);
  perform pg_temp.put('SNAPP', pg_temp.snap(p)::text); perform pg_temp.put('SNAPA', pg_temp.snap((select id from public.organizations where name = 'Org A' limit 1))::text);
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) structure + privileges --------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 the two HQ calls: authenticated yes, anon no; helpers server only',
    has_function_privilege('authenticated', 'public.hq_trial_deletion_list(text,text,uuid,integer,integer)', 'execute')
    and has_function_privilege('authenticated', 'public.hq_trial_deletion_hold(uuid,boolean,text)', 'execute')
    and not has_function_privilege('anon', 'public.hq_trial_deletion_list(text,text,uuid,integer,integer)', 'execute')
    and not has_function_privilege('anon', 'public.hq_trial_deletion_hold(uuid,boolean,text)', 'execute')
    and not has_function_privilege('authenticated', 'public._r461_row(uuid,public.helm_trial_retention)', 'execute')
    and not has_function_privilege('authenticated', 'public._r461_jobs()', 'execute')
    and not has_function_privilege('anon', 'public._r461_row(uuid,public.helm_trial_retention)', 'execute'));
  perform pg_temp.res('02 every 0184 platform function (purge, tick, dry run, set hold) still closed to anon + authenticated',
    not exists (select 1 from unnest(array['public._trial_retention_purge_org(uuid)', 'public.trial_retention_purge_due(integer)',
        'public.trial_retention_tick()', 'public.trial_retention_dry_run(uuid,boolean)', 'public.trial_retention_set_hold(uuid,boolean,text)']) f
      where has_function_privilege('authenticated', f, 'execute') or has_function_privilege('anon', f, 'execute')));
  perform pg_temp.res('03 the retention tables stay closed to the app (no select / insert / update / delete)',
    not exists (select 1 from unnest(array['public.helm_trial_retention', 'public.trial_retention_schedule', 'public.trial_retention_notices',
        'public.trial_retention_runs']) t
      where has_table_privilege('authenticated', t, 'select,insert,update,delete') or has_table_privilege('anon', t, 'select,insert,update,delete')));
  perform pg_temp.res('04 no delete statement and no purge call in the new functions',
    not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname in ('hq_trial_deletion_list', 'hq_trial_deletion_hold', '_r461_row', '_r461_jobs')
                   and (p.prosrc ~* '\mdelete\s+from\M|\mtruncate\M|_purge_org|purge_due'))
    and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname in ('hq_trial_deletion_list', 'hq_trial_deletion_hold') and p.prosecdef) = 2);
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) switch OFF: the ended trials show as "not scheduled yet" with the date they would get ------------------------------------------
do $$ declare r jsonb; x jsonb; t1 uuid := pg_temp.get('T1')::uuid; begin
  r := pg_temp.list('admin@helm.events');
  x := pg_temp.row_of(t1);
  perform pg_temp.res('05 switch off: the answer says deletion is off, 60 days, e-mail warning required',
    (r #>> '{settings,delete_enabled}')::boolean = false and (r #>> '{settings,retention_days}')::int = 60
    and (r #>> '{settings,require_email_notice}')::boolean, (r -> 'settings')::text);
  perform pg_temp.res('06 switch off: an ended trial is listed as not scheduled yet, with the date it would get (>= 30 days)',
    x ->> 'state' = 'waiting' and (x ->> 'projected')::boolean and (x ->> 'delete_on')::date >= pg_temp.today() + 30
    and (x ->> 'trial_last_day')::date < pg_temp.today() and x ->> 'studio' = 'Marigold R282 Events', coalesce(x::text, 'null'));
  perform pg_temp.res('07 the running trial and the paid studio are NOT in the list',
    not (pg_temp.get('T3') = any (pg_temp.ids(r))) and not (pg_temp.get('P') = any (pg_temp.ids(r))), pg_temp.ids(r)::text);
  perform pg_temp.res('08 the list never carries an e-mail address or phone', position('@' in r::text) = 0 and position('+91' in r::text) = 0);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) switch ON: scheduled, deletion date, days left, the 30-day warning and its e-mail ------------------------------------------------
do $$ declare r jsonb; x jsonb; t1 uuid := pg_temp.get('T1')::uuid; t2 uuid := pg_temp.get('T2')::uuid; begin
  perform pg_temp.su();
  update public.helm_trial_retention set delete_enabled = true where id;
  perform public.trial_retention_tick();
  x := pg_temp.row_of(t1);
  perform pg_temp.res('09 switch on: scheduled, real deletion date (>= 30 days), days left, not projected',
    x ->> 'state' = 'scheduled' and not (x ->> 'projected')::boolean and (x ->> 'delete_on')::date >= pg_temp.today() + 30
    and (x ->> 'days_left')::int = (x ->> 'delete_on')::date - pg_temp.today() and x ->> 'wait' = 'not_due', coalesce(x::text, 'null'));
  perform pg_temp.res('10 the 30-day warning is listed with its e-mail still waiting',
    jsonb_array_length(x -> 'notices') = 1 and x #>> '{notices,0,kind}' = 'del30' and x #>> '{notices,0,email}' = 'pending'
    and (x #>> '{notices,0,for_date}')::date = (x ->> 'delete_on')::date, coalesce(x -> 'notices', 'null')::text);
  update public.trial_retention_notices set email_status = 'sent', email_sent_at = now() where org_id = t1 and kind = 'del30';
  x := pg_temp.row_of(t1);
  perform pg_temp.res('11 once the e-mail went out the warning says sent, with the time',
    x #>> '{notices,0,email}' = 'sent' and x #>> '{notices,0,sent_at}' is not null, coalesce(x -> 'notices', 'null')::text);
  r := pg_temp.list('admin@helm.events');
  perform pg_temp.res('12 switch on is reported; counts: 2 scheduled, next deletion date',
    (r #>> '{settings,delete_enabled}')::boolean and (r #>> '{counts,scheduled}')::int >= 2
    and (r #>> '{counts,next_delete_on}')::date >= pg_temp.today() + 30, (r -> 'counts')::text);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) search + filters + one studio ---------------------------------------------------------------------------------------------------
do $$ declare r jsonb; t1 uuid := pg_temp.get('T1')::uuid; t2 uuid := pg_temp.get('T2')::uuid; s text; begin
  r := pg_temp.list('admin@helm.events', 'marigold r282');
  perform pg_temp.res('13 search by studio name (any case, part of the name) finds only that studio',
    pg_temp.ids(r) = array[t1::text] and (r ->> 'total')::int = 1, pg_temp.ids(r)::text);
  select o.slug into s from public.organizations o where o.id = t2;
  r := pg_temp.list('admin@helm.events', upper(coalesce(s, 'no-slug')));
  perform pg_temp.res('14 search by link finds the studio; a name nobody has finds nothing',
    (s is null or t2::text = any (pg_temp.ids(r))) and jsonb_array_length(pg_temp.list('admin@helm.events', 'zzz-nobody-r282') -> 'rows') = 0, coalesce(s, 'no slug'));
  r := pg_temp.list('admin@helm.events', null, 'scheduled');
  perform pg_temp.res('15 filter Scheduled lists both; filter On hold and Deleted list neither (yet)',
    t1::text = any (pg_temp.ids(r)) and t2::text = any (pg_temp.ids(r))
    and not (t1::text = any (pg_temp.ids(pg_temp.list('admin@helm.events', null, 'held'))))
    and not (t1::text = any (pg_temp.ids(pg_temp.list('admin@helm.events', null, 'deleted')))));
  r := pg_temp.list('admin@helm.events', null, 'all', t2);
  perform pg_temp.res('16 one studio only (the studio page view)', pg_temp.ids(r) = array[t2::text], pg_temp.ids(r)::text);
  perform pg_temp.login('admin@helm.events');
  perform pg_temp.res('17 a bad filter is refused', pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'everything', null, 10, 0) $q$) like '22023%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) hold (Owner) and release (Admin) ------------------------------------------------------------------------------------------------
do $$ declare r jsonb; x jsonb; e text; t1 uuid := pg_temp.get('T1')::uuid; p uuid := pg_temp.get('P')::uuid; n0 int; n1 int; begin
  perform pg_temp.login('admin@helm.events');
  perform pg_temp.res('18 no reason / too short a reason is refused',
    pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, '')) like '22023%'
    and pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'ok')) like '22023%');
  r := public.hq_trial_deletion_hold(t1, true, 'Studio asked for more time to pay');
  perform pg_temp.su();
  x := pg_temp.row_of(t1);
  perform pg_temp.res('19 Owner puts a studio on hold: state held, reason shown, held time shown',
    r ->> 'status' = 'held' and (r ->> 'changed')::boolean and x ->> 'state' = 'held'
    and x ->> 'hold_reason' = 'Studio asked for more time to pay' and x ->> 'held_at' is not null, r::text || ' ' || coalesce(x::text, ''));
  perform pg_temp.res('20 the hold is in the HQ log (who, reason) and the 0184 run log',
    exists (select 1 from public.audit_log a where a.action = 'hq.trial_deletion.hold' and a.entity_id = t1::text
              and a.actor_email = 'admin@helm.events' and a.changed ->> 'reason' = 'Studio asked for more time to pay')
    and exists (select 1 from public.trial_retention_runs t where t.org_id = t1 and t.action = 'hold' and t.ok));
  perform public.trial_retention_tick();
  perform pg_temp.res('21 the hold survives the hourly check (no new date, no new warning)',
    (select status from public.trial_retention_schedule where org_id = t1) = 'held'
    and (select count(*) from public.trial_retention_notices where org_id = t1) = 1);
  perform pg_temp.login('admin@helm.events');
  e := pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'again please'));
  perform pg_temp.res('22 holding twice is refused', e like '22023%already on hold%', e);
  e := pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', p, 'paid studio test'));
  perform pg_temp.res('23 a paid studio cannot be held (not in the list)', e like '22023%not in the free-trial deletion list%', e);
  e := pg_temp.try(format('select public.hq_trial_deletion_hold(%L, false, %L)', pg_temp.get('T2'), 'release test'));
  perform pg_temp.res('24 releasing a studio that is not on hold is refused', e like '22023%not on hold%', e);
  perform pg_temp.login('r282adm@helm.events');
  r := public.hq_trial_deletion_hold(t1, false, 'Studio said go ahead');
  perform pg_temp.su();
  perform public.trial_retention_tick();
  x := pg_temp.row_of(t1);
  perform pg_temp.res('25 Admin releases: back in the schedule with at least 30 days notice (HQ log row)',
    r ->> 'status' = 'cancelled' and x ->> 'state' = 'scheduled' and (x ->> 'delete_on')::date >= pg_temp.today() + 30
    and exists (select 1 from public.audit_log a where a.action = 'hq.trial_deletion.release' and a.entity_id = t1::text
                  and a.actor_email = 'r282adm@helm.events'), r::text || ' ' || coalesce(x::text, ''));
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) a by-hand deletion (TRIAL-DELETION-4 records) shows as deleted ---------------------------------------------------------------
do $$ declare x jsonb; e text; t2 uuid := pg_temp.get('T2')::uuid; begin
  perform pg_temp.su();
  -- the records the owner's by-hand deletion writes (no business row is touched here: this only writes the ledger rows)
  update public.trial_retention_schedule set status = 'deleted', deleted_at = now() - interval '1 hour', updated_at = now() where org_id = t2;
  insert into public.trial_retention_runs(org_id, action, ok, delete_on, counts)
    values (t2, 'purge', true, current_date, jsonb_build_object('rows', jsonb_build_object('quotes', 7, 'leads', 5), 'audit_log_copies', 3,
            'storage_objects_left', 2, 'manual', 'owner request 2026-12-08, deleted before the 60 days'));
  x := pg_temp.row_of(t2);
  perform pg_temp.res('26 a by-hand deletion: deleted, when, 12 rows, 2 files left, by hand',
    x ->> 'state' = 'deleted' and x ->> 'deleted_at' is not null and (x ->> 'rows_deleted')::int = 12 and (x ->> 'files_left')::int = 2
    and (x ->> 'manual')::boolean and x ->> 'manual_note' like 'owner request%' and x ->> 'days_left' is null, coalesce(x::text, 'null'));
  perform pg_temp.res('27 filter Deleted lists it', t2::text = any (pg_temp.ids(pg_temp.list('admin@helm.events', null, 'deleted'))));
  perform pg_temp.login('admin@helm.events');
  e := pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t2, 'too late test'));
  perform pg_temp.res('28 a deleted studio cannot be held', e like '22023%already deleted%', e);
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 7) who may use it ------------------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; e text; t1 uuid := pg_temp.get('T1')::uuid; n0 int; n1 int; begin
  perform pg_temp.su(); select count(*) into n0 from public.audit_log where action = 'hq.view' and entity = 'hq_trial_deletion';
  r := pg_temp.list('r282sales@helm.events');
  select count(*) into n1 from public.audit_log where action = 'hq.view' and entity = 'hq_trial_deletion';
  perform pg_temp.res('29 Sales (See studios) reads the list; one hq.view row per list', jsonb_typeof(r -> 'rows') = 'array' and n1 = n0 + 1, n0 || '->' || n1);
  perform pg_temp.login('r282sales@helm.events');
  e := pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'sales try'));
  perform pg_temp.res('30 Sales cannot hold (HQ_ROLE)', e like '42501%HQ_ROLE%', e);
  perform pg_temp.login('r282view@helm.events');
  e := pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'all', null, 10, 0) $q$);
  perform pg_temp.res('31 Viewer refused (HQ_ROLE)', e like '42501%HQ_ROLE%', e);
  perform pg_temp.login('a_admin@a.test');
  perform pg_temp.res('32 a studio admin: list and hold refused',
    pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'all', null, 10, 0) $q$) like '42501%'
    and pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'studio admin try')) like '42501%');
  perform pg_temp.login('r282nobody@t.test');
  perform pg_temp.res('33 a signed-in person who is not HQ: list and hold refused',
    pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'all', null, 10, 0) $q$) like '42501%'
    and pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'nobody try')) like '42501%');
  perform pg_temp.login('admin@helm.events', 'aal1');
  perform pg_temp.res('34 an HQ Owner without two-step (aal1) is refused',
    pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'all', null, 10, 0) $q$) like '42501%'
    and pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'aal1 try')) like '42501%');
  perform pg_temp.as_anon();
  perform pg_temp.res('35 anon refused', pg_temp.try($q$ select public.hq_trial_deletion_list(null, 'all', null, 10, 0) $q$) like '42501%'
    and pg_temp.try(format('select public.hq_trial_deletion_hold(%L, true, %L)', t1, 'anon try')) like '42501%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 8) nothing was deleted -------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('36 nothing deleted: no studio table lost a row (both trials, the paid studio, Org A); schedule rows kept',
    pg_temp.no_loss(pg_temp.get('SNAP1'), pg_temp.snap(pg_temp.get('T1')::uuid)) and pg_temp.no_loss(pg_temp.get('SNAP2'), pg_temp.snap(pg_temp.get('T2')::uuid))
    and pg_temp.no_loss(pg_temp.get('SNAPP'), pg_temp.snap(pg_temp.get('P')::uuid))
    and pg_temp.no_loss(pg_temp.get('SNAPA'), pg_temp.snap((select id from public.organizations where name = 'Org A' limit 1)))
    and (select count(*) from public.trial_retention_schedule where org_id in (pg_temp.get('T1')::uuid, pg_temp.get('T2')::uuid)) = 2,
    pg_temp.snap(pg_temp.get('T1')::uuid)::text || ' vs ' || pg_temp.get('SNAP1'));
exception when others then perform pg_temp.su(); insert into _rs values ('8x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R282-HQ-TRIAL-DELETION-0461: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R282-HQ-TRIAL-DELETION-0461: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
