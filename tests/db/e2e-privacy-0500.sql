-- e2e-privacy-0500.sql - E2E-1226 PP-01 / TEN-01. Proves: 0500 applied twice; PP-01 - the activity log (audit_log) never shows
-- a non-admin the day rate or a pay field of a team member who signs in to Helm (the values staff_pay_fields hides), old rows
-- included, while the same person still sees that member's other changes and the pay of a member without a login (as
-- staff_pay_fields does); a role without Staff - Can see gets no team-member row that holds extra fields; an admin still sees
-- everything; other areas of the log are unchanged. TEN-01 - the item rate card (table, get_item_rate_cards, page_bootstrap)
-- reaches an admin and roles that can see quotes / finance / templates / layouts / design / item pricing; crew, worker and a
-- leads-only sales role get no rows and the shipped default card (hidden, no error); a client is still refused; nothing crosses
-- studios. PP-01 (member profiles) - the day rate an admin saves through Control Center -> Team (admin_update_member_profile ->
-- _mp_apply, audit entity member_profiles) is hidden from a non-admin too, old rows included, while the member's other profile
-- changes still show; an admin sees all. DB-04 - update_my_profile / complete_my_profile are refused at aal1 with a verified 2FA
-- factor and for a deactivated member (nothing saved), and work as before at aal2 and without 2FA. A third run changes no row.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0500_e2e_privacy.sql
\ir ../../supabase/migrations/0500_e2e_privacy.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); perform set_config('request.jwt.claim.sub', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.put(p_k text, p_v text) returns void language sql as $$ insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v $$;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
-- become somebody ('anon' or an e-mail) for the next statements of this block; pg_temp.su() ends it
create or replace function pg_temp.login(p_who text) returns void language plpgsql as $$
begin
  perform pg_temp.su();
  if p_who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', false);
    execute 'set role anon';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', coalesce(pg_temp.get('aal'), 'aal1'))::text, false)
      from auth.users u where u.email = p_who;
    perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
    execute 'set role authenticated';
  end if;
end $$;
-- run one statement as somebody; every change is undone at once. Answers 'ok:<rows>' or 'err:<sqlstate>:<message>'
create or replace function pg_temp.as_try(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint; m text; s text;
begin
  perform pg_temp.login(p_who);
  execute p_sql; get diagnostics n = row_count;
  raise exception 'UNDO:%', n;
exception when others then
  m := sqlerrm; s := sqlstate;
  perform pg_temp.su();
  if m like 'UNDO:%' then return 'ok:' || substr(m, 6); end if;
  return 'err:' || s || ':' || m;
end $$;
-- the same, but the change is kept (to set up a state for the next step)
create or replace function pg_temp.as_do(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.login(p_who);
  execute p_sql; get diagnostics n = row_count;
  perform pg_temp.su(); return 'ok:' || n;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
-- one value read as somebody (a single-value SELECT), null on error
create or replace function pg_temp.as_val(p_who text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.login(p_who);
  execute p_sql into v;
  perform pg_temp.su(); return v;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
-- a_staff@a.test gets role p_role in studio A with exactly the listed areas (view) switched on
create or replace function pg_temp.be(p_role text, p_areas text[]) returns void language plpgsql as $$
declare a uuid := 'a0000000-0000-4000-8000-000000000001';
begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  update public.profiles set role = p_role where email = 'a_staff@a.test';
  set local session_replication_role = origin;
  update public.role_access set can_view = false, can_edit = false where org_id = a and role = p_role;
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
    select p_role, x, true, false, a, now() from unnest(p_areas) x
    on conflict (role, area, org_id) do update set can_view = true, can_edit = false;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
-- ================================================================================= applied twice, helpers + policies
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 applied twice: two RESTRICTIVE select policies, helpers run as owner, signed-in only, marker 500',
    (select count(*) from pg_policies where policyname = 'r500_audit_staff_pay' and tablename = 'audit_log' and permissive = 'RESTRICTIVE' and cmd = 'SELECT') = 1
    and (select count(*) from pg_policies where policyname = 'r500_rate_cards_price_roles' and tablename = 'item_rate_cards' and permissive = 'RESTRICTIVE' and cmd = 'SELECT') = 1
    and (select bool_and(prosecdef) from pg_proc where oid in ('public._r500_audit_crew_visible(uuid,text,jsonb)'::regprocedure, 'public._r500_sees_prices()'::regprocedure))
    and not has_function_privilege('anon', 'public._r500_audit_crew_visible(uuid,text,jsonb)', 'execute')
    and not has_function_privilege('anon', 'public._r500_sees_prices()', 'execute')
    and has_function_privilege('authenticated', 'public._r500_sees_prices()', 'execute')
    and has_function_privilege('authenticated', 'public.get_item_rate_cards()', 'execute')
    and not has_function_privilege('anon', 'public.get_item_rate_cards()', 'execute')
    and exists (select 1 from public.helm_schema_markers where num = 500));
end $$;

-- ================================================================================= PP-01 setup: three team members, written by the admin
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; r text; begin
  perform pg_temp.su();
  insert into public.crew_members(org_id, name, phone, role, profile_id) values
    (a, 'R500 Linked', '+919800000501', 'Worker', (select id from public.profiles where email = 'a_staff@a.test'));
  insert into public.crew_members(org_id, name, phone, role) values (a, 'R500 Casual', '+919800000502', 'Worker');
  insert into public.crew_members(org_id, name, phone, role) values (a, 'R500 Extra', '+919800000503', 'Worker');
  perform pg_temp.put('L', (select id::text from public.crew_members where name = 'R500 Linked'));
  perform pg_temp.put('U', (select id::text from public.crew_members where name = 'R500 Casual'));
  perform pg_temp.put('X', (select id::text from public.crew_members where name = 'R500 Extra'));
  -- an "old" row, written as the log looked before 0500 (the trigger never redacted pay): its pay must be hidden too
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (null, 'old@a.test', 'update', 'crew_members', pg_temp.get('L'), '{"day_rate":[null,999],"attributes":[{},{"monthly_salary":"77777"}]}'::jsonb, a, now() - interval '30 days');
  r := pg_temp.as_do('a_admin@a.test', format('update public.crew_members set day_rate = 2500, attributes = %L::jsonb where id = %L',
         '{"monthly_salary":"45000","ifsc":"HDFC0001234","blood_group":"O+"}', pg_temp.get('L')));
  r := r || ' ' || pg_temp.as_do('a_admin@a.test', format('update public.crew_members set notes = %L where id = %L', 'R500 plain note', pg_temp.get('L')));
  r := r || ' ' || pg_temp.as_do('a_admin@a.test', format('update public.crew_members set day_rate = 1800, attributes = %L::jsonb where id = %L',
         '{"monthly_salary":"30000"}', pg_temp.get('U')));
  r := r || ' ' || pg_temp.as_do('a_admin@a.test', format('update public.crew_members set attributes = %L::jsonb where id = %L', '{"blood_group":"B+"}', pg_temp.get('X')));
  perform pg_temp.res('02 setup: the admin''s four edits are saved and logged with their values (as before 0500)',
    r = 'ok:1 ok:1 ok:1 ok:1'
    and exists (select 1 from public.audit_log where entity = 'crew_members' and entity_id = pg_temp.get('L') and changed -> 'day_rate' ->> 1 = '2500')
    and exists (select 1 from public.audit_log where entity = 'crew_members' and entity_id = pg_temp.get('L') and changed::text like '%45000%')
    and exists (select 1 from public.audit_log where entity = 'crew_members' and entity_id = pg_temp.get('L') and changed ? 'notes'), r);
end $$;

-- ================================================================================= PP-01: a manager (Control Center + Staff)
do $$ declare v text; w text; begin
  perform pg_temp.be('manager', array['controls', 'staff']);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) from public.audit_log where entity = 'crew_members' and entity_id = %L
        and (changed::text like '%%2500%%' or changed::text like '%%45000%%' or changed::text like '%%77777%%' or changed::text like '%%999%%')$q$, pg_temp.get('L')));
  perform pg_temp.res('03 manager: no log row shows the day rate or salary of a member who signs in (new 2500 / 45000, old 999 / 77777)', v = '0', v);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) from public.audit_log where entity = 'crew_members' and entity_id = %L and changed -> 'notes' ->> 1 = 'R500 plain note'$q$, pg_temp.get('L')));
  perform pg_temp.res('04 manager: the same member''s other change (a note) is still in the log', v = '1', v);
  v := pg_temp.as_val('a_staff@a.test', format($q$select string_agg(changed -> 'day_rate' ->> 1, ',') from public.audit_log where entity = 'crew_members' and entity_id = %L$q$, pg_temp.get('U')));
  w := pg_temp.as_val('a_staff@a.test', format($q$select (day_rate::text || '/' || (attributes ->> 'monthly_salary') || '/' || pay_hidden::text) from public.staff_pay_fields(array[%L::uuid])$q$, pg_temp.get('U')));
  perform pg_temp.res('05 manager: a member WITHOUT a login - the log shows the pay exactly like staff_pay_fields does', v = '1800' and w = '1800/30000/false', v || ' | ' || w);
  w := pg_temp.as_val('a_staff@a.test', format($q$select (coalesce(day_rate::text, '-') || '/' || coalesce(attributes ->> 'monthly_salary', '-') || '/' || pay_hidden::text) from public.staff_pay_fields(array[%L::uuid])$q$, pg_temp.get('L')));
  perform pg_temp.res('06 ... and for the member WITH a login staff_pay_fields hides the pay too (the rule the log now follows)', w = '-/-/true', w);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) from public.audit_log where entity = 'crew_members' and entity_id = %L and changed::text like '%%B+%%'$q$, pg_temp.get('X')));
  perform pg_temp.res('07 manager: a change to extra fields without pay (blood group) is shown to a Staff viewer', v = '1', v);
  v := pg_temp.as_val('a_staff@a.test', $q$select count(*) from public.audit_log where entity is distinct from 'crew_members'$q$);
  perform pg_temp.res('08 manager: every other area of the log is shown exactly as before (same rows as the owner''s copy)',
    v = (select count(*)::text from public.audit_log where org_id = 'a0000000-0000-4000-8000-000000000001' and entity is distinct from 'crew_members'), v);
  v := pg_temp.as_val('a_staff@a.test', $q$select count(*) from (select * from public.audit_log order by at desc, id desc limit 51) x$q$);
  w := pg_temp.as_val('a_staff@a.test', $q$select count(*) from public.audit_log where actor_email ilike '%a.test%' or entity ilike '%crew%' or changed ->> 'name' ilike '%R500%'$q$);
  perform pg_temp.res('09 manager: the Activity log page reads (select *, newest first, search) answer without an error', v ~ '^[0-9]+$' and v::int > 0 and w ~ '^[0-9]+$', v || ' | ' || w);
  v := pg_temp.as_val('a_staff@a.test', format($q$select public._r500_audit_crew_visible('b0000000-0000-4000-8000-000000000001', %L, '{"name":"x"}'::jsonb)::text$q$, pg_temp.get('X')));
  perform pg_temp.res('10 the helper never answers true for another studio', v = 'false', v);
end $$;

-- ================================================================================= PP-01: Control Center without Staff, admin, worker
do $$ declare v text; begin
  perform pg_temp.be('operations', array['controls']);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) filter (where entity_id = %L and changed::text like '%%30000%%') || '/' || count(*) filter (where entity_id = %L and changed::text like '%%B+%%') || '/' || count(*) filter (where entity_id = %L and changed -> 'notes' ->> 1 = 'R500 plain note')
        from public.audit_log where entity = 'crew_members'$q$, pg_temp.get('U'), pg_temp.get('X'), pg_temp.get('L')));
  perform pg_temp.res('11 Control Center without Staff: no row with extra fields or pay (staff_pay_fields refuses this role), the note still shows', v = '0/0/1', v);
  v := pg_temp.as_val('a_admin@a.test', format($q$select count(*) from public.audit_log where entity = 'crew_members' and entity_id = %L
        and (changed::text like '%%2500%%' or changed::text like '%%45000%%' or changed::text like '%%77777%%')$q$, pg_temp.get('L')));
  perform pg_temp.res('12 admin: still sees every pay row (new and old)', v = '2', v);
  perform pg_temp.be('worker', array[]::text[]);
  v := pg_temp.as_val('a_staff@a.test', 'select count(*) from public.audit_log');
  perform pg_temp.res('13 worker (no Control Center): still no log rows at all', v = '0', v);
end $$;

-- ================================================================================= TEN-01: the item rate card
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; v text; j jsonb; ar text; ok boolean := true; d text := ''; begin
  perform pg_temp.su();
  update public.item_rate_cards set rates = rates || '{"r500probe": 4321}'::jsonb where org_id = a and item_type = 'stage';
  perform pg_temp.put('n_a', (select count(*)::text from public.item_rate_cards where org_id = a));
  foreach ar in array array['crew', 'worker'] loop
    perform pg_temp.be(ar, array['calendar', 'runsheet']);
    v := pg_temp.as_val('a_staff@a.test', 'select count(*) from public.item_rate_cards');
    j := pg_temp.as_val('a_staff@a.test', 'select public.get_item_rate_cards()::text')::jsonb;
    ok := ok and v = '0' and (j ->> 'hidden')::boolean and not (j ->> 'canEdit')::boolean and j -> 'custom' = '[]'::jsonb
               and j -> 'rates' = public._a86_default_rates() and not (j::text like '%4321%');
    d := d || ar || ':' || v || ':' || left(coalesce(j::text, 'null'), 60) || ' ';
  end loop;
  perform pg_temp.res('14 crew + worker: no table rows, and get_item_rate_cards answers the shipped default card (hidden, no error)', ok, d);
  perform pg_temp.be('worker', array['calendar']);
  j := pg_temp.as_val('a_staff@a.test', 'select public.page_bootstrap()::text')::jsonb;
  perform pg_temp.res('15 worker: the page start still answers, with the hidden default card and no error for it',
    (j -> 'parts' -> 'get_item_rate_cards' ->> 'hidden')::boolean and not (j -> 'errors' ? 'get_item_rate_cards') and not (j::text like '%4321%'), left(coalesce(j::text, 'null'), 200));
  perform pg_temp.be('sales', array['leads', 'crm']);
  v := pg_temp.as_val('a_staff@a.test', 'select count(*) from public.item_rate_cards');
  j := pg_temp.as_val('a_staff@a.test', 'select public.get_item_rate_cards()::text')::jsonb;
  perform pg_temp.res('16 a leads-only sales role: no rows, hidden default card', v = '0' and (j ->> 'hidden')::boolean, v || ' ' || left(coalesce(j::text, ''), 60));
  ok := true; d := '';
  foreach ar in array array['quotes', 'finance', 'templates', 'layouts', 'design', 'item_pricing'] loop
    perform pg_temp.be('worker', array[ar]);
    v := pg_temp.as_val('a_staff@a.test', 'select count(*) from public.item_rate_cards');
    j := pg_temp.as_val('a_staff@a.test', 'select public.get_item_rate_cards()::text')::jsonb;
    ok := ok and v = pg_temp.get('n_a') and not (j ? 'hidden') and (j -> 'rates' -> 'stage' ->> 'r500probe') = '4321';
    d := d || ar || ':' || v || ' ';
  end loop;
  perform pg_temp.res('17 any one of quotes / finance / templates / layouts / design / item pricing (view) gives the studio card', ok, d);
  perform pg_temp.be('manager', array['quotes', 'controls']);
  j := pg_temp.as_val('a_staff@a.test', 'select public.page_bootstrap()::text')::jsonb;
  perform pg_temp.res('18 a quotes role: the page start carries the studio card, not the hidden one',
    (j -> 'parts' -> 'get_item_rate_cards' -> 'rates' -> 'stage' ->> 'r500probe') = '4321' and not (j -> 'parts' -> 'get_item_rate_cards' ? 'hidden'), left(coalesce(j::text, ''), 120));
  v := pg_temp.as_val('a_admin@a.test', 'select count(*) from public.item_rate_cards');
  j := pg_temp.as_val('a_admin@a.test', 'select public.get_item_rate_cards()::text')::jsonb;
  perform pg_temp.res('19 admin: every row and the studio card with canEdit', v = pg_temp.get('n_a') and (j ->> 'canEdit')::boolean and (j -> 'rates' -> 'stage' ->> 'r500probe') = '4321', v);
  v := pg_temp.as_val('a_staff@a.test', $q$select count(*) from public.item_rate_cards where org_id <> 'a0000000-0000-4000-8000-000000000001'$q$);
  perform pg_temp.res('20 a quotes role never reads another studio''s card', v = '0', v);
  perform pg_temp.be('client', array[]::text[]);
  v := pg_temp.as_try('a_staff@a.test', 'select public.get_item_rate_cards()');
  perform pg_temp.res('21 a client login: still refused (42501), no rows', v like 'err:42501:%' and pg_temp.as_val('a_staff@a.test', 'select count(*) from public.item_rate_cards') = '0', v);
  v := pg_temp.as_try('anon', 'select public.get_item_rate_cards()');
  perform pg_temp.res('22 signed out: refused', v like 'err:42501:%', v);
end $$;

-- ================================================================================= PP-01: pay saved through the member profile (member_profiles)
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; s uuid := (select id from public.profiles where email = 'a_staff@a.test'); r text; v text; w text; begin
  perform pg_temp.be('manager', array['controls', 'staff']);   -- the TEN-01 block left a_staff as a client
  -- an "old" member_profiles row, written the way _mp_apply always logged pay (before 0500): it must be hidden too
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (null, 'old@a.test', 'profile.update', 'member_profiles', s::text, '{"by":"admin","day_rate":{"new":888}}'::jsonb, a, now() - interval '30 days');
  r := pg_temp.as_do('a_admin@a.test', format($q$select public.admin_update_member_profile(%L, '{"full_name":"R500 Linked","phone":"+919800000501"}')$q$, s));
  r := r || ' ' || pg_temp.as_do('a_admin@a.test', format($q$select public.admin_update_member_profile(%L, '{"day_rate":4321}')$q$, s));
  r := r || ' ' || pg_temp.as_do('a_admin@a.test', format($q$select public.admin_update_member_profile(%L, '{"city":"R500 Pune","day_rate":null}')$q$, s));
  perform pg_temp.res('24 setup: the admin saves the member''s day rate through the Team profile - logged as member_profiles {"day_rate":{"new":4321}} (as before 0500)',
    r = 'ok:1 ok:1 ok:1'
    and exists (select 1 from public.audit_log where entity = 'member_profiles' and entity_id = s::text and changed -> 'day_rate' ->> 'new' = '4321'), r);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) from public.audit_log where entity = 'member_profiles' and entity_id = %L
        and (changed::text like '%%4321%%' or changed::text like '%%888%%')$q$, s));
  w := pg_temp.as_val('a_staff@a.test', $q$select count(*) from public.audit_log where changed::text ~ '\m4321\M'$q$);
  perform pg_temp.res('25 manager: no member_profiles row shows the day rate (new 4321, old 888), and no other log row carries 4321 either', v = '0' and w = '0', v || ' | ' || w);
  v := pg_temp.as_val('a_staff@a.test', format($q$select count(*) from public.audit_log where entity = 'member_profiles' and entity_id = %L
        and (changed -> 'full_name' ->> 'new' = 'R500 Linked' or changed -> 'city' ->> 'new' = 'R500 Pune')$q$, s));
  perform pg_temp.res('26 manager: the member''s other profile changes (name + mobile, city with the day rate cleared) still show', v = '2', v);
  v := pg_temp.as_val('a_admin@a.test', format($q$select count(*) from public.audit_log where entity = 'member_profiles' and entity_id = %L
        and (changed -> 'day_rate' ->> 'new' in ('4321', '888'))$q$, s));
  perform pg_temp.res('27 admin: still sees both member-profile pay rows', v = '2', v);
  perform pg_temp.su();
  perform pg_temp.res('28 the member-profile helper: pay with a value hides, an emptied / non-pay change shows, a custom pay word too',
    not public._r500_audit_member_pay_visible(a, '{"day_rate":{"new":5}}') and not public._r500_audit_member_pay_visible(a, '{"monthly_salary":{"old":null,"new":"9"}}')
    and public._r500_audit_member_pay_visible(a, '{"day_rate":{"new":null}}') and public._r500_audit_member_pay_visible(a, '{"emp_type":{"new":"full_time"},"by":"admin"}')
    and public._r500_audit_member_pay_visible(a, null) and public._r500_audit_member_pay_visible(a, '[1]'));
end $$;

-- ================================================================================= DB-04: the profile form follows the 2FA / deactivated gates
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; s uuid := (select id from public.profiles where email = 'a_staff@a.test'); v text; w text; n0 text; begin
  perform pg_temp.su();
  perform pg_temp.be('manager', array['controls', 'staff']);
  n0 := (select full_name from public.profiles where id = s);
  insert into auth.mfa_factors(id, user_id, friendly_name, factor_type, status, created_at, updated_at)
    values ('a0000000-0000-4000-8000-0000000d0b04', s, 'r500', 'totp', 'verified', now(), now());
  v := pg_temp.as_try('a_staff@a.test', $q$select public.update_my_profile('{"full_name":"R500 aal1 up","phone":"+919800000599"}')$q$);
  w := pg_temp.as_try('a_staff@a.test', $q$select public.complete_my_profile('{"full_name":"R500 aal1 cp","phone":"+919800000599"}')$q$);
  perform pg_temp.res('29 2FA on, before the code (aal1): update_my_profile and complete_my_profile are refused (42501)',
    v like 'err:42501:%' and w like 'err:42501:%', v || ' | ' || w);
  perform pg_temp.res('30 ... and nothing was saved (name, mobile)', (select full_name from public.profiles where id = s) is not distinct from n0
    and not exists (select 1 from public.member_profiles where user_id = s and phone = '+919800000599'));
  perform pg_temp.put('aal', 'aal2');
  v := pg_temp.as_try('a_staff@a.test', $q$select public.update_my_profile('{"full_name":"R500 aal2 up"}')$q$);
  w := pg_temp.as_try('a_staff@a.test', $q$select public.complete_my_profile('{"full_name":"R500 aal2 cp","phone":"+919800000501"}')$q$);
  perform pg_temp.res('31 2FA on, after the code (aal2): both save as before', v like 'ok:%' and w like 'ok:%', v || ' | ' || w);
  perform pg_temp.put('aal', 'aal1');
  perform pg_temp.su();
  delete from auth.mfa_factors where id = 'a0000000-0000-4000-8000-0000000d0b04';
  v := pg_temp.as_try('a_staff@a.test', $q$select public.update_my_profile('{"city":"R500 no2fa"}')$q$);
  perform pg_temp.res('32 no 2FA (aal1): update_my_profile saves exactly as before', v like 'ok:%', v);
  insert into public.team_member_status(user_id, org_id, status) values (s, a, 'deactivated')
    on conflict (user_id, org_id) do update set status = 'deactivated';
  v := pg_temp.as_try('a_staff@a.test', $q$select public.update_my_profile('{"full_name":"R500 deactivated"}')$q$);
  w := pg_temp.as_try('a_staff@a.test', $q$select public.complete_my_profile('{"full_name":"R500 deactivated","phone":"+919800000501"}')$q$);
  perform pg_temp.res('33 a deactivated member: both refused (42501)', v like 'err:42501:%' and w like 'err:42501:%', v || ' | ' || w);
  update public.team_member_status set status = 'active' where user_id = s and org_id = a;   -- the table keeps every row (0283)
  v := pg_temp.as_try('anon', $q$select public.update_my_profile('{"full_name":"x"}')$q$);
  perform pg_temp.res('34 signed out: still refused', v like 'err:42501:%', v);
end $$;

-- ================================================================================= zero data loss: a third run changes no row
create temp table _md5b as select
  (select md5(coalesce(string_agg(x::text, '|' order by x.id), '')) from public.audit_log x) as audit,
  (select md5(coalesce(string_agg(r::text, '|' order by r.org_id, r.item_type), '')) from public.item_rate_cards r) as rates,
  (select md5(coalesce(string_agg(c::text, '|' order by c.id), '')) from public.crew_members c) as crew;
set client_min_messages = error;
\ir ../../supabase/migrations/0500_e2e_privacy.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('23 a third run changes no activity-log, rate-card or team-member row',
    (select md5(coalesce(string_agg(x::text, '|' order by x.id), '')) from public.audit_log x) = (select audit from _md5b)
    and (select md5(coalesce(string_agg(r::text, '|' order by r.org_id, r.item_type), '')) from public.item_rate_cards r) = (select rates from _md5b)
    and (select md5(coalesce(string_agg(c::text, '|' order by c.id), '')) from public.crew_members c) = (select crew from _md5b));
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 34 then 'E2E-PRIVACY-0500: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'E2E-PRIVACY-0500: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
