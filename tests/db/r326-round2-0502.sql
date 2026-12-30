-- r326-round2-0502.sql - R326 round-2 findings. Proves: 0502 applied twice; CTL-01 "Re-open" of an event that was never closed is
-- refused (admin and manager) and nothing moves, a real re-open (admin + reason) goes back to the stage before closing (activity
-- log), a manager still cannot re-open, the audit record names the stage; CTL-07 / CTL-04 no new approval / booklet link for a
-- cancelled or closed event, an open event still gets one; CTL-03 a locked menu refuses dish adds / deletes, package changes, a
-- direct unlock and a plan delete through the app, venue edits still save, Lock menu (set_plan_lock) unlocks, server jobs pass;
-- CTL-04 a closed event refuses dishes, plan and checklist through the app (photos still save), server jobs pass, re-open unlocks;
-- review fixes: no record = Settlement, an early stage before closing is put back, crew task notices by phone / task id reach
-- the crew login, no removed coordinator role, a locked menu resent with only space differences saves; ROLES-02 a
-- client / crew login sees only notices addressed to it (inbox + bell window), sales still sees the studio stream; ROLES-07 the
-- event brief says 42501 "not allowed"; SETTINGS-06 odd capacity / advance values are refused, good ones save, an old odd value
-- sent back unchanged never blocks a save; CTL-08 the client OTP message names no setting; a third run changes no row.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
begin;
set client_min_messages = error;
\ir ../../supabase/migrations/0502_r326_round2.sql
\ir ../../supabase/migrations/0502_r326_round2.sql
set client_min_messages = warning;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); perform set_config('request.jwt.claim.sub', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
-- run one statement as somebody ('anon' or an e-mail); every change is undone. Answers 'ok:<rows>' or 'err:<sqlstate>:<hint>:<message>'
create or replace function pg_temp.as_try(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint; h text; m text; s text;
begin
  perform pg_temp.su();
  if p_who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', false);
    execute 'set role anon';
  elsif p_who <> 'su' then
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal2')::text, false)
      from auth.users u where u.email = p_who;
    perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
    execute 'set role authenticated';
  end if;
  execute p_sql; get diagnostics n = row_count;
  raise exception 'UNDO:%', n;
exception when others then
  get stacked diagnostics h = pg_exception_hint; m := sqlerrm; s := sqlstate;
  perform pg_temp.su();
  if m like 'UNDO:%' then return 'ok:' || substr(m, 6); end if;
  return 'err:' || s || ':' || coalesce(h, '') || ':' || m;
end $$;
-- the same, but the change is kept
create or replace function pg_temp.as_do(p_who text, p_sql text) returns text language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.su();
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal2')::text, false)
    from auth.users u where u.email = p_who;
  perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
  execute 'set role authenticated';
  execute p_sql; get diagnostics n = row_count;
  perform pg_temp.su(); return 'ok:' || n;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
-- one value as somebody (kept), as text
create or replace function pg_temp.as_val(p_who text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.su();
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal2')::text, false)
    from auth.users u where u.email = p_who;
  perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
  execute 'set role authenticated';
  execute p_sql into v;
  perform pg_temp.su(); return v;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

-- fake people of Studio A: a manager (Closure + Venue & menu rights), a client and a crew login
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; u uuid; e text; r text; begin
  foreach e in array array['r326_mgr@a.test', 'r326_client@a.test', 'r326_crew@a.test'] loop
    select id into u from auth.users where email = e;
    if u is null then u := auth.seed_user(e); end if;
    r := case e when 'r326_mgr@a.test' then 'manager' when 'r326_client@a.test' then 'client' else 'crew' end;
    insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (u, e, r, o, false, now())
      on conflict (id) do update set role = excluded.role, org_id = excluded.org_id;
  end loop;
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
    select 'manager', a, true, true, o, now() from unnest(array['closure', 'plan', 'quotes', 'controls']) a
  on conflict (role, area, org_id) do update set can_view = true, can_edit = true;
end $$;

create temp table _md5 as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes;

-- ================================================================================= applied twice, helpers closed
do $$ begin
  perform pg_temp.res('01 applied twice: three r502 triggers on (none on photos), helpers closed to app roles, marker 502, stage moves added once',
    (select count(*) from pg_trigger where not tgisinternal and tgname in ('zz_r502_plan_lock', 'zz_r502_menu_lock', 'zz_r502_closed')) = 3
    and not exists (select 1 from pg_trigger where tgname = 'zz_r502_closed' and tgrelid = 'public.event_media'::regclass)
    and not has_function_privilege('authenticated', 'public._r502_reopen_stage(uuid)', 'execute')
    and not has_function_privilege('anon', 'public._r502_link_guard(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r502_pricing_limits(jsonb,jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public._a156_reopen_guard(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.set_plan_lock(uuid,boolean)', 'execute')
    and has_function_privilege('authenticated', 'public.crew_event_brief(uuid)', 'execute')
    and (select count(*) from public.quote_stage_moves where from_stage = 'closed' and note = 're-opened (r326-0502)') = 5
    and position('helm.a156_reopen' in pg_get_functiondef('public.quote_stage_allowed(text,text)'::regprocedure)) > 0
    and (to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 502)));
  perform pg_temp.res('02 the kept close body, reopen_event, request_otp and the bell window copy carry the 0502 text',
    position('_r502_reopen_stage' in pg_get_functiondef('public.close_event__pre0042(uuid,boolean)'::regprocedure)) > 0
    and position($t$else 'settlement' end$t$ in pg_get_functiondef('public.close_event__pre0042(uuid,boolean)'::regprocedure)) = 0
    and position('r326-0502' in pg_get_functiondef('public.reopen_event(uuid,text)'::regprocedure)) > 0
    and position('own_only' in pg_get_functiondef('public._r401_vis(uuid,uuid)'::regprocedure)) > 0
    and position('sms_live' in pg_get_functiondef('public.request_otp__base(uuid,text)'::regprocedure)) > 0   -- the flag is still read
    and position('otp_dev_echo=true in app_config' in pg_get_functiondef('public.request_otp__base(uuid,text)'::regprocedure)) = 0);
end $$;

-- ================================================================================= CTL-01 re-open
do $$ declare q text := 'a0000000-0000-4000-8000-00000000da01'; r text; r2 text; v_stage text; begin
  update public.quotes set status = 'confirmed', lifecycle_stage = 'quote' where id = q::uuid;
  delete from public.event_closure where quote_id = q::uuid;
  r := pg_temp.as_try('a_admin@a.test', format('select public.close_event(%L, false)', q));
  r2 := pg_temp.as_try('r326_mgr@a.test', format('select public.close_event(%L, false, null)', q));
  perform pg_temp.res('03 "Re-open" of an event that was never closed is refused (admin + manager, both forms), nothing moves',
    r like 'err:22023:event_not_closed:This event is not closed.%' and r2 like 'err:22023:event_not_closed:%'
    and (select lifecycle_stage from public.quotes where id = q::uuid) = 'quote'
    and not exists (select 1 from public.event_closure where quote_id = q::uuid), r || ' / ' || r2);
  -- close it from Event day (as the server: one update, the activity log records event_day -> closed)
  update public.quotes set lifecycle_stage = 'event_day' where id = q::uuid;
  insert into public.event_closure(quote_id, org_id, closed_at) values (q::uuid, 'a0000000-0000-4000-8000-000000000001', now());
  update public.quotes set lifecycle_stage = 'closed' where id = q::uuid;
  r := pg_temp.as_try('r326_mgr@a.test', format('select public.close_event(%L, false)', q));
  perform pg_temp.res('04 a manager still cannot re-open a closed event (admin + reason only)', r like 'err:42501::Only an admin%', r);
  perform pg_temp.res('05 the stage before closing is read from the activity log', public._r502_reopen_stage(q::uuid) = 'event_day',
    public._r502_reopen_stage(q::uuid));
  r := pg_temp.as_do('a_admin@a.test', format('select public.reopen_event(%L, %L)', q, 'client asked for more photos'));
  select lifecycle_stage into v_stage from public.quotes where id = q::uuid;
  perform pg_temp.res('06 admin re-open (reason) goes back to Event day, the closure is open, the record says "to: event_day"',
    r = 'ok:1' and v_stage = 'event_day'
    and exists (select 1 from public.event_closure where quote_id = q::uuid and closed_at is null)
    and (select a.changed ->> 'to' from public.audit_log a where a.quote_id = q::uuid and a.action = 'event_reopen' order by a.at desc limit 1) = 'event_day',
    r || ' stage=' || coalesce(v_stage, '-'));
  perform pg_temp.res('07 the re-open move is a legal stage move (no warning)',
    not exists (select 1 from public.quote_stage_warnings w where w.quote_ref = q::uuid and w.from_stage = 'closed' and w.xact = txid_current())
    and coalesce((select t.legal from public.quote_stage_transitions t where t.quote_ref = q::uuid and t.xact = txid_current() and t.from_stage = 'closed' order by t.id desc limit 1), true));
  -- fallbacks: the closure row alone (stage still settlement / planning) keeps that stage; nothing recorded = Settlement (old)
  update public.quotes set lifecycle_stage = 'planning' where id = q::uuid;
  perform pg_temp.res('08 fallbacks: a stage that is not "closed" is kept; no record = Settlement (the old behaviour)',
    public._r502_reopen_stage(q::uuid) = 'planning' and public._r502_reopen_stage(gen_random_uuid()) = 'settlement',
    public._r502_reopen_stage(q::uuid) || ' / ' || public._r502_reopen_stage(gen_random_uuid()));
  -- review fix: closed straight from an early stage (Quote) -> re-open puts Quote back (not Event day), as a legal move
  update public.event_closure set closed_at = null where quote_id = q::uuid;
  delete from public.event_closure where quote_id = q::uuid;
  update public.quotes set lifecycle_stage = 'quote' where id = q::uuid;
  -- this suite is one transaction (every row has the same time): the earlier closing records are made older, as in real life
  update public.audit_log set at = at - interval '1 hour' where quote_id = q::uuid and entity = 'quotes';
  insert into public.event_closure(quote_id, org_id, closed_at) values (q::uuid, 'a0000000-0000-4000-8000-000000000001', now());
  update public.quotes set lifecycle_stage = 'closed' where id = q::uuid;
  r := pg_temp.as_do('a_admin@a.test', format('select public.reopen_event(%L, %L)', q, 'client wants to change the date'));
  select lifecycle_stage into v_stage from public.quotes where id = q::uuid;
  perform pg_temp.res('34 closed from an early stage (Quote): re-open puts Quote back, not Event day, with no illegal-move warning; outside a re-open Closed -> Draft stays illegal',
    r = 'ok:1' and v_stage = 'quote'
    and exists (select 1 from public.event_closure where quote_id = q::uuid and closed_at is null)
    and not exists (select 1 from public.quote_stage_warnings w where w.quote_ref = q::uuid and w.from_stage = 'closed' and w.xact = txid_current())
    and not public.quote_stage_allowed('closed', 'draft') and public.quote_stage_allowed('closed', 'event_day'),
    r || ' stage=' || coalesce(v_stage, '-'));
  update public.quotes set lifecycle_stage = 'quote', status = 'quote' where id = q::uuid;
  delete from public.event_closure where quote_id = q::uuid;
end $$;

-- ================================================================================= CTL-07 / CTL-04 client links
do $$ declare q text := 'a0000000-0000-4000-8000-00000000da01'; r1 text; r2 text; r3 text; r4 text; r5 text; begin
  update public.quotes set status = 'cancelled' where id = q::uuid;
  r1 := pg_temp.as_try('a_admin@a.test', format('select public.generate_approval_token(%L)', q));
  r2 := pg_temp.as_try('a_admin@a.test', format('select public.booklet_share(%L, 30, null, null, null)', q));
  perform pg_temp.res('09 cancelled event: no new approval link, no new booklet link ("restore it first")',
    r1 like 'err:22023:event_cancelled:This event is cancelled - restore it first.%' and r2 like 'err:22023:event_cancelled:%', r1 || ' / ' || r2);
  update public.quotes set status = 'confirmed' where id = q::uuid;
  insert into public.event_closure(quote_id, org_id, closed_at) values (q::uuid, 'a0000000-0000-4000-8000-000000000001', now());
  r3 := pg_temp.as_try('a_admin@a.test', format('select public.generate_approval_token(%L)', q));
  r4 := pg_temp.as_try('a_admin@a.test', format('select public.booklet_share(%L, 30, null, null, null, null)', q));
  perform pg_temp.res('10 closed event: no new approval link, no new booklet link ("re-open it first")',
    r3 like 'err:22023:event_closed:This event is closed - re-open it first%' and r4 like 'err:22023:event_closed:%', r3 || ' / ' || r4);
  delete from public.event_closure where quote_id = q::uuid;
  update public.quotes set status = 'quote' where id = q::uuid;
  r5 := pg_temp.as_try('a_admin@a.test', format('select public.generate_approval_token(%L)', q));
  perform pg_temp.res('11 an open event still gets a new approval link', r5 = 'ok:1', r5);
end $$;

-- ================================================================================= CTL-03 menu lock (plan lock switch on, as on production)
do $$ declare q text := 'a0000000-0000-4000-8000-00000000da01'; r text; a text := ''; d uuid; begin
  perform set_config('helm.r397_plan_lock', 'on', false);
  insert into public.event_plan(quote_id, org_id, package, venue_name) values (q::uuid, 'a0000000-0000-4000-8000-000000000001', 'Gold', 'Hall 1')
    on conflict (quote_id) do update set package = 'Gold', venue_name = 'Hall 1', menu_locked = false, locked_at = null, locked_by = null;
  insert into public.event_menu_items(id, quote_id, org_id, dish_name, seq) values (gen_random_uuid(), q::uuid, 'a0000000-0000-4000-8000-000000000001', 'Paneer', 1)
    returning id into d;
  r := pg_temp.as_try('r326_mgr@a.test', format('update public.event_plan set menu_locked = true where quote_id = %L', q));
  perform pg_temp.res('12 a direct save cannot lock the menu (only Lock menu can)', r like 'err:42501:menu_lock:%', r);
  r := pg_temp.as_do('a_admin@a.test', format('select public.set_plan_lock(%L, true)', q));
  perform pg_temp.res('13 Lock menu (set_plan_lock) locks it', r = 'ok:1' and (select menu_locked from public.event_plan where quote_id = q::uuid), r);
  r := pg_temp.as_try('r326_mgr@a.test', format('insert into public.event_menu_items(quote_id, dish_name, seq) values (%L, %L, 9)', q, 'Extra dish')); a := a || r || ' | ';
  perform pg_temp.res('14 locked: a direct dish add is refused', r like 'err:42501:menu_locked:The menu is locked - unlock it to change dishes.%', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('delete from public.event_menu_items where id = %L', d));
  perform pg_temp.res('15 locked: a direct dish delete is refused', r like 'err:42501:menu_locked:%', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('update public.event_plan set package = %L where quote_id = %L', 'Platinum', q));
  perform pg_temp.res('16 locked: a direct package change is refused', r like 'err:42501:menu_locked:The menu is locked - unlock it to change the package or menu.%', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('update public.event_plan set menu_locked = false, locked_at = null, locked_by = null where quote_id = %L', q));
  perform pg_temp.res('17 locked: a direct unlock is refused (only Lock menu can unlock)', r like 'err:42501:menu_lock:%', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('delete from public.event_plan where quote_id = %L', q));
  perform pg_temp.res('18 locked: deleting the plan row (which would drop the lock) is refused', r like 'err:42501:menu_locked:%' or r = 'ok:0', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('update public.event_plan set venue_name = %L where quote_id = %L', 'Hall 2', q));
  perform pg_temp.res('19 locked menu: venue details still save', r = 'ok:1', r);
  -- review fix: the page sends the stored package / menu back; space-only / blank-vs-null differences are not a menu change
  r := pg_temp.as_try('r326_mgr@a.test', format('update public.event_plan set package = %L, menu = %L, venue_name = %L where quote_id = %L', E' Gold \t', '', 'Hall 3', q));
  perform pg_temp.res('39 locked menu: the stored package sent back with only space / blank differences saves', r = 'ok:1', r);
  r := pg_temp.as_try('r326_mgr@a.test', format('select public.set_event_plan(%L, %L, null, null, null, %L, null)', q, 'Hall 4', 'Gold'));
  perform pg_temp.res('40 locked menu: set_event_plan with the stored package / menu (what the page now sends) saves the venue', r = 'ok:1', r);
  r := pg_temp.as_try('su', format('update public.event_plan set package = %L where quote_id = %L', 'Server fix', q));
  perform pg_temp.res('20 server jobs / the service role are not affected', r = 'ok:1', r);
  r := pg_temp.as_do('a_admin@a.test', format('select public.set_plan_lock(%L, false)', q));
  perform pg_temp.res('21 Lock menu unlocks it, then a dish can be added again',
    r = 'ok:1' and not (select menu_locked from public.event_plan where quote_id = q::uuid)
    and pg_temp.as_try('r326_mgr@a.test', format('insert into public.event_menu_items(quote_id, dish_name, seq) values (%L, %L, 9)', q, 'Extra dish')) = 'ok:1', r);
end $$;

-- ================================================================================= CTL-04 closed event lock
do $$ declare q text := 'a0000000-0000-4000-8000-00000000da01'; r1 text; r2 text; r3 text; r4 text; r5 text; r6 text; begin
  perform set_config('helm.r397_plan_lock', 'on', false);
  update public.quotes set status = 'confirmed', lifecycle_stage = 'settlement' where id = q::uuid;
  insert into public.event_closure(quote_id, org_id, closed_at) values (q::uuid, 'a0000000-0000-4000-8000-000000000001', now())
    on conflict (quote_id) do update set closed_at = now();
  update public.quotes set lifecycle_stage = 'closed' where id = q::uuid;
  r1 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_menu_items(quote_id, dish_name, seq) values (%L, %L, 10)', q, 'Late dish'));
  r2 := pg_temp.as_try('a_admin@a.test', format('update public.event_plan set venue_name = %L where quote_id = %L', 'Hall 9', q));
  r3 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_checklist(quote_id, section, title, seq) values (%L, %L, %L, 1)', q, 'logistics', 'After close'));
  r4 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_media(quote_id, url) values (%L, %L)', q, 'https://example.test/p.jpg'));
  perform pg_temp.res('35 closed: photos still save (delivering photos after closing is normal)', r4 = 'ok:1', r4);
  perform pg_temp.res('22 closed: dishes, venue plan and checklist refuse changes through the app (event_closed)',
    r1 like 'err:42501:event_closed:This event is closed, so its menu cannot be changed.%'
    and r2 like 'err:42501:event_closed:This event is closed, so its venue and menu plan cannot be changed.%'
    and r3 like 'err:42501:event_closed:This event is closed, so its checklist cannot be changed.%',
    r1 || ' / ' || r2 || ' / ' || r3);
  r5 := pg_temp.as_try('su', format('insert into public.event_checklist(quote_id, org_id, section, title, seq) values (%L, %L, %L, %L, 1)', q, 'a0000000-0000-4000-8000-000000000001', 'logistics', 'Server note'));
  perform pg_temp.res('23 closed: server jobs are not affected', r5 = 'ok:1', r5);
  update public.event_closure set closed_at = null where quote_id = q::uuid;
  update public.quotes set lifecycle_stage = 'settlement' where id = q::uuid;
  r6 := pg_temp.as_try('a_admin@a.test', format('insert into public.event_checklist(quote_id, section, title, seq) values (%L, %L, %L, 1)', q, 'logistics', 'After re-open'));
  perform pg_temp.res('24 re-opened: the checklist saves again', r6 = 'ok:1', r6);
  update public.quotes set lifecycle_stage = 'quote', status = 'quote' where id = q::uuid;
  delete from public.event_closure where quote_id = q::uuid;
  perform set_config('helm.r397_plan_lock', 'off', false);
end $$;

-- ================================================================================= ROLES-02 inbox
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; c uuid; w uuid; s uuid; n1 uuid := gen_random_uuid(); n2 uuid := gen_random_uuid(); begin
  select id into c from auth.users where email = 'r326_client@a.test';
  select id into w from auth.users where email = 'r326_crew@a.test';
  select id into s from auth.users where email = 'a_staff@a.test';
  insert into public.notifications(id, org_id, channel, kind, status, detail, created_at) values
    (n1, o, 'in_app', 'task_accept', 'sent', '{"worker": "Some Crew", "message": "Task accepted"}'::jsonb, now()),
    (n2, o, 'in_app', 'task_assigned', 'sent', jsonb_build_object('notify', jsonb_build_array(c::text, w::text), 'message', 'For you'), now());
  perform pg_temp.res('25 a client / crew login sees only the notice addressed to it (inbox rule + bell window copy)',
    not exists (select 1 from public._r388_vis(o, c) v where v.id = n1) and exists (select 1 from public._r388_vis(o, c) v where v.id = n2)
    and not exists (select 1 from public._r388_vis(o, w) v where v.id = n1) and exists (select 1 from public._r388_vis(o, w) v where v.id = n2)
    and not exists (select 1 from public._r401_vis(o, c) v where v.id = n1) and exists (select 1 from public._r401_vis(o, c) v where v.id = n2));
  perform pg_temp.res('26 other roles keep the studio stream (sales sees the studio-wide notice)',
    exists (select 1 from public._r388_vis(o, s) v where v.id = n1));
  delete from public.notifications where id in (n1, n2);
end $$;

-- review fix: task notices are addressed by phone (recipient) and carry the task id - the crew login must still see its own
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; q uuid := 'a0000000-0000-4000-8000-00000000da01';
  c uuid; w uuid; m uuid; cm uuid; cm2 uuid; t1 uuid; t2 uuid;
  n3 uuid := gen_random_uuid(); n4 uuid := gen_random_uuid(); n5 uuid := gen_random_uuid(); n6 uuid := gen_random_uuid(); n7 uuid := gen_random_uuid();
begin
  select id into c from auth.users where email = 'r326_client@a.test';
  select id into w from auth.users where email = 'r326_crew@a.test';
  select id into m from auth.users where email = 'r326_mgr@a.test';
  insert into public.crew_members(name, phone, org_id, profile_id) values ('R326 Crew', '+919812300001', o, w) returning id into cm;
  insert into public.crew_members(name, phone, org_id) values ('R326 Other', '+919812300002', o) returning id into cm2;
  insert into public.event_tasks(quote_id, category, title, crew_id, org_id) values (q, 'setup', 'R326 mine', cm, o) returning id into t1;
  insert into public.event_tasks(quote_id, category, title, crew_id, org_id) values (q, 'setup', 'R326 other', cm2, o) returning id into t2;
  insert into public.notifications(id, org_id, channel, kind, status, recipient, quote_id, detail, created_at) values
    (n3, o, 'whatsapp', 'task_assigned', 'sent', '+91 98123 00001', q, jsonb_build_object('task', 'R326 mine', 'task_id', t2::text), now()),
    (n4, o, 'whatsapp', 'task_reminder', 'sent', null, q, jsonb_build_object('task_id', t1::text), now()),
    (n5, o, 'whatsapp', 'task_due', 'sent', '+919812300002', q, jsonb_build_object('task_id', t2::text), now()),
    (n6, o, 'whatsapp', 'task_due', 'sent', '123', q, jsonb_build_object('task_id', 'not-a-uuid'), now()),
    (n7, o, 'in_app', 'event_close_request', 'sent', null, q, '{}'::jsonb, now());
  perform pg_temp.res('36 crew: a task notice addressed to its phone (any spacing) and one carrying its task id are seen (inbox + bell copy)',
    exists (select 1 from public._r388_vis(o, w) v where v.id = n3) and exists (select 1 from public._r388_vis(o, w) v where v.id = n4)
    and exists (select 1 from public._r401_vis(o, w) v where v.id = n3) and exists (select 1 from public._r401_vis(o, w) v where v.id = n4));
  perform pg_temp.res('37 crew: another crew''s task notice and a bad phone / task id value are not seen (and never error); a client sees none',
    not exists (select 1 from public._r388_vis(o, w) v where v.id in (n5, n6))
    and not exists (select 1 from public._r388_vis(o, c) v where v.id in (n3, n4, n5, n6)));
  perform pg_temp.res('38 no removed coordinator role in the inbox rule (0400); a manager still sees close requests',
    position('''coordinator''' in pg_get_functiondef('public._r388_vis(uuid,uuid)'::regprocedure)) = 0
    and position('''coordinator''' in pg_get_functiondef('public._r401_vis(uuid,uuid)'::regprocedure)) = 0
    and exists (select 1 from public._r388_vis(o, m) v where v.id = n7));
  delete from public.notifications where id in (n3, n4, n5, n6, n7);
  delete from public.event_tasks where id in (t1, t2);
  delete from public.crew_members where id in (cm, cm2);
end $$;

-- ================================================================================= ROLES-07 event brief
do $$ declare r text; r2 text; begin
  r := pg_temp.as_try('a_staff@a.test', $q$select public.crew_event_brief('a0000000-0000-4000-8000-00000000da01')$q$);
  r2 := pg_temp.as_try('r326_client@a.test', $q$select public.crew_event_brief('a0000000-0000-4000-8000-00000000da01')$q$);
  perform pg_temp.res('27 the event brief answers 42501 "not allowed" (403), not P0002 (500), for sales and client',
    r like 'err:42501::not allowed%' and r2 like 'err:42501::not allowed%', r || ' / ' || r2);
end $$;

-- ================================================================================= SETTINGS-06 capacity / advance
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; v text; bad text := ''; r text; n int := 0; begin
  insert into public.app_config(org_id, key, value) values (o, 'pricing', '{"chairPrice": 200}'::jsonb)
    on conflict (org_id, key) do update set value = '{"chairPrice": 200}'::jsonb;
  foreach v in array array['{"maxGuests": "abc"}', '{"maxGuests": -5}', '{"maxGuests": 999999999}', '{"maxGuests": {"x": 1}}', '{"maxGuests": 12.5}',
      '{"maxPlates": 0}', '{"maxChairs": "100001"}', '{"maxHallFt": 1e9}', '{"maxHallFt": 10}', '{"maxHallFt": 30.5}', '{"advancePct": 500}',
      '{"advancePct": -1}', '{"advancePct": true}'] loop
    r := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)', (('{"chairPrice": 200}'::jsonb) || v::jsonb)::text));
    n := n + 1;
    if r not like 'err:22023:%' then bad := bad || v || ' -> ' || r || ' | '; end if;
  end loop;
  perform pg_temp.res('28 13 odd capacity / advance values are refused with a message (22023)', n = 13 and bad = '', bad);
  r := pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": 5000, "maxPlates": "6000", "maxChairs": 4000, "maxHallFt": 500, "advancePct": 30, "maxBars": 0}'::jsonb)$q$);
  perform pg_temp.res('29 good values (and blank / null) save', r = 'ok:1'
    and pg_temp.as_try('a_admin@a.test', $q$select public.set_pricing_config('{"chairPrice": 200, "maxGuests": null, "advancePct": ""}'::jsonb)$q$) = 'ok:1', r);
  update public.app_config set value = value || '{"maxGuests": 999999999, "advancePct": 500}'::jsonb where org_id = o and key = 'pricing';
  r := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
         ((select value from public.app_config where org_id = o and key = 'pricing') || '{"chairPrice": 250}'::jsonb)::text));
  perform pg_temp.res('30 an old odd value sent back unchanged never blocks saving another setting', r = 'ok:1', r);
  r := pg_temp.as_try('a_admin@a.test', format('select public.set_pricing_config(%L::jsonb)',
         ((select value from public.app_config where org_id = o and key = 'pricing') || '{"maxGuests": 888888888}'::jsonb)::text));
  perform pg_temp.res('31 ... but changing it to another odd value is refused', r like 'err:22023::Max guests can be 1 to 1,00,000%', r);
  delete from public.app_config where org_id = o and key = 'pricing';
end $$;

-- ================================================================================= CTL-08 client OTP message
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; r jsonb; begin
  insert into public.app_config(org_id, key, value) values (o, 'channels', '{"sms_live": false, "otp_dev_echo": false}'::jsonb)
    on conflict (org_id, key) do update set value = public.app_config.value || '{"sms_live": false, "otp_dev_echo": false}'::jsonb;
  update public.quotes set approval_token = 'a0000000-0000-4000-8000-0000000000aa', approval_token_expires_at = now() + interval '1 day',
         archived_at = null, deleted_at = null, status = 'quote'
   where id = 'a0000000-0000-4000-8000-00000000da01';
  delete from public.quote_otps where quote_id = 'a0000000-0000-4000-8000-00000000da01';
  perform set_config('helm.flag_org', o::text, false);
  begin
    r := public.request_otp__base('a0000000-0000-4000-8000-0000000000aa', '9876543210');
  exception when others then r := jsonb_build_object('error', sqlerrm);
  end;
  perform set_config('helm.flag_org', '', false);
  perform pg_temp.res('32 no text-message provider: the client sees a plain message that names no setting',
    r ->> 'delivery' = 'unavailable' and r ->> 'message' = 'We couldn''t send a text message code right now. Please use the e-mail code instead.'
    and position('sms_live' in coalesce(r ->> 'message', '')) = 0 and position('app_config' in coalesce(r ->> 'message', '')) = 0, r::text);
end $$;

-- ================================================================================= zero data loss: a third run changes no quote row
create temp table _md5b as select (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes;
set client_min_messages = error;
\ir ../../supabase/migrations/0502_r326_round2.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('33 a third run changes no quote row; stage moves still added once',
    (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) = (select quotes from _md5b)
    and (select count(*) from public.quote_stage_moves where from_stage = 'closed' and note = 're-opened (r326-0502)') = 5);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 40 then 'R326-ROUND2-0502: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R326-ROUND2-0502: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
