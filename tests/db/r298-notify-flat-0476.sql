-- r298-notify-flat-0476.sql - R298 (0476): the seven notification rule functions written out in one step answer EXACTLY like
-- the layered bodies they replace, and everything built on them answers the same. Seeds studio C (12 people: admin, manager,
-- coordinator, sales x2, planner, designer, crew, worker, operations, supervisor, quality) with ~1,500 notifications of every
-- kind and channel, inbox state, mutes, switched-off / switched-on types per role, per person and for every role, and access
-- rows for the areas the default rule reads. Then works everything out twice in one transaction - with the 0476 bodies, and
-- with the kept __pre0476 bodies put back in their place (the answers before 0476):
--   helpers   notification_type_of (every kind word of every layer x odd spellings x channels), notification_catalog,
--             _notify_cat, notify_required, notify_default, notify_allowed (studios x roles x types x channels),
--             notify_allowed_user and _notify_hidden_types (people x studios, also a studio that is not theirs)
--   per person bell_feed (10 / 100 / default), my_pending, inbox_feed (4 tabs), my_notification_prefs,
--             admin_get_notification_prefs, _r23_visible, _r23_rows, _r23_counts
--   writes    the same new notifications inserted in both modes get the same status (switched-off text messages: suppressed)
-- Plus: nobody sees another studio's notice; arguments / result / definer / search_path / grants of the seven unchanged;
-- kept bodies + helpers server only; the one-step bodies call no __pre layer; the safety net: a layer this file does not
-- know (on the kind rule and on the catalog) is left exactly as it is while the others stay one-step, and a new body
-- that answers differently is undone.
-- The "before" run uses other plans on purpose (session settings), so the comparison also holds when the database
-- changes its plans.
-- Needs the freshly migrated bodies (run EARLY in run-all). Re-applies 0476 twice. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0476_r298_notify_flat.sql
\ir ../../supabase/migrations/0476_r298_notify_flat.sql
set client_min_messages = warning;
begin;
create temp table _r298(name text, result text); grant all on _r298 to anon, authenticated, service_role;
create temp table _r298o(mode text, email text, call text, v jsonb); grant all on _r298o to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin perform pg_temp.su(); insert into _r298 values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
-- one call as the signed-in person; an error is kept as its text (it must be the same error before and after)
create or replace function pg_temp.try(p_sql text) returns jsonb language plpgsql as $$
declare v jsonb; begin execute p_sql into v; return v; exception when others then return jsonb_build_object('error', sqlstate); end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;

-- ---- seed (deterministic ids) -----------------------------------------------------------------------------------------
do $$
declare v_c uuid := 'c3000000-0000-4000-8000-000000000476'; v_a uuid := 'a0000000-0000-4000-8000-000000000001';
        v_b uuid := 'b0000000-0000-4000-8000-000000000001';
        roles text[] := array['admin','manager','coordinator','sales','sales','planner','designer','crew','worker','operations','supervisor','quality'];
        u uuid; i int; ids uuid[] := '{}'; a_admin uuid;
begin
  perform pg_temp.su();
  insert into public.organizations(id, name, currency, timezone, brand, plan, created_at)
    values (v_c, 'Studio C r298', 'INR', 'Asia/Kolkata', '{}'::jsonb, 'pro', now()) on conflict (id) do nothing;
  for i in 1..array_length(roles, 1) loop
    select id into u from auth.users where email = 'r298_' || i || '@c.test';
    if u is null then u := auth.seed_user('r298_' || i || '@c.test'); end if;
    insert into public.profiles(id, email, role, org_id, must_change_password, created_at)
      values (u, 'r298_' || i || '@c.test', roles[i], v_c, false, now())
      on conflict (id) do update set role = excluded.role, org_id = excluded.org_id;
    ids := ids || u;
  end loop;
  -- a signed-in login that belongs to no studio
  if not exists (select 1 from auth.users where email = 'r298_nostudio@c.test') then perform auth.seed_user('r298_nostudio@c.test'); end if;
  select id into a_admin from auth.users where email = 'a_admin@a.test';
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
    select r, a, true, (r <> 'planner'), v_c, now()
      from (values ('sales'), ('manager'), ('planner')) rr(r), (values ('quotes'), ('finance'), ('proposal')) aa(a)
  on conflict (role, area, org_id) do nothing;
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at) values
    ('planner', 'closure', true, false, v_c, now()), ('operations', 'closure', true, false, v_c, now())
  on conflict (role, area, org_id) do nothing;
  insert into public.quotes(id, code, title, status, client, pricing, current_version, approval_status, org_id, created_at, updated_at, event_date)
    select md5('r298q' || g)::uuid, 'C476-' || g, 'Event ' || g, 'quote', '{"name":"Client"}'::jsonb, '{"subtotal":100000,"discount":0,"gstPct":18,"total":118000}'::jsonb, 1, 'sent', v_c,
           now() - (g || ' days')::interval, now(), (now() + (g || ' days')::interval)::date
      from generate_series(1, 20) g
  on conflict (id) do nothing;

  set local session_replication_role = replica;   -- bulk test rows: no notification triggers (rolled back)
  insert into public.notifications(id, quote_id, channel, recipient, kind, status, detail, created_at, org_id)
  select md5('r298n' || g)::uuid,
         case when g % 5 = 0 then null else md5('r298q' || (1 + g % 20))::uuid end,
         (array['in_app','in_app','sms','email','whatsapp'])[1 + g % 5], null, k.kind, (array['simulated','sent','failed'])[1 + g % 3],
         case when g % 97 = 0 then null
              when g % 89 = 0 then '"just text"'::jsonb
              when g % 83 = 0 then '[1, 2]'::jsonb
              else jsonb_strip_nulls(jsonb_build_object(
                'message', case when g % 4 = 0 then 'Paid Rs. ' || g || ' (total)' when g % 7 = 0 then 'Amount due ' || g else 'Update ' || g end,
                'amount', case when g % 3 = 0 then g * 10 end, 'total', case when g % 5 = 0 then g * 100 end,
                'balance_due', case when g % 11 = 0 then g end, 'Discount', case when g % 13 = 0 then 5 end,
                'link', case when g % 2 = 0 then 'https://x.test/l/' || md5(g::text) end, 'token', case when g % 9 = 0 then md5('t' || g) end,
                'work_url', case when g % 10 = 0 then 'https://x.test/w/' || g end,
                'task', 'Task ' || g, 'label', 'Label ' || g,
                'notify', case when g % 3 = 0 then jsonb_build_array(ids[1 + g % 12]::text, ids[1 + (g * 5) % 12]::text)
                               when g % 3 = 1 then jsonb_build_array(a_admin::text)
                               when g % 17 = 0 then '[]'::jsonb end)) end,
         now() - ((g * 7) || ' minutes')::interval, v_c
    from generate_series(1, 1500) g
    cross join lateral (select (array['task_assigned','task_update','task_reminder','task_due','design_update','approval_link','otp',
                                      'whatsapp_message','payment_link','payment_reminder','payment_receipt','advance_paid','chat_message',
                                      'other','price_change','pkg_payment','pkg_selected','client_link_viewed','client_view_followup',
                                      'event_close_request','event_close_decision','task_escalated','vendor_bill_due','team_signin',
                                      'security_alert','team_safety','studio_security','plan_active','wa_templates','inventory_low_stock',
                                      'payment_overdue','invoice_sent','refund_issued','budget_alert','quote_sent', null])[1 + (g * 7) % 36] as kind) k
  on conflict (id) do nothing;
  -- studios v_a and v_b: their own rows (one names a studio v_c person on its notify list)
  insert into public.notifications(id, channel, kind, status, detail, created_at, org_id)
  select md5('r298ab' || g)::uuid, 'in_app', (array['task_update','team_signin','payment_receipt','vendor_bill_due','other'])[1 + g % 5], 'simulated',
         jsonb_build_object('message', 'other studio ' || g, 'amount', g, 'notify', jsonb_build_array(a_admin::text, ids[1 + g % 12]::text)),
         now() - (g || ' minutes')::interval, case when g % 2 = 0 then v_a else v_b end
    from generate_series(1, 300) g
  on conflict (id) do nothing;
  -- inbox state: read / Done / snoozed (still) / back from snooze / marked unread
  insert into public.notification_inbox_state(user_id, notification_id, org_id, read_at, unread_at, done_at, snoozed_until, snooze_returned_at, updated_at)
  select p.id, n.id, n.org_id,
         case when h % 5 = 0 then n.created_at + interval '1 minute' end,
         case when h % 29 = 0 then now() - interval '30 minutes' end,
         case when h % 11 = 1 then n.created_at + interval '2 minutes' end,
         case when h % 13 = 2 then now() + interval '1 day' when h % 7 = 3 then now() - ((h % 300) || ' minutes')::interval end,
         case when h % 17 = 4 then now() - ((h % 200) || ' minutes')::interval end,
         now()
    from public.profiles p
    join public.notifications n on n.org_id = p.org_id
    cross join lateral (select abs(hashtext(p.id::text || n.id::text)) as h) hh
   where p.org_id in (v_a, v_b, v_c) and (h % 5 = 0 or h % 29 = 0 or h % 11 = 1 or h % 13 = 2 or h % 7 = 3 or h % 17 = 4)
  on conflict do nothing;
  -- rows written in one statement share one time; the bell orders by time only, so ties have no fixed order before or
  -- after 0388 - give every row of the three studios its own time (a microsecond apart) so the comparison is exact
  update public.notifications n set created_at = n.created_at - make_interval(secs => r.rn / 1000000.0)
    from (select x.id, row_number() over (partition by x.org_id, x.created_at order by x.id) - 1 as rn
            from public.notifications x where x.org_id in (v_a, v_b, v_c)) r
   where r.id = n.id and r.rn > 0;
  set local session_replication_role = origin;
  -- "mark all read": some recently, some long ago, some never
  insert into public.notification_seen(user_id, last_seen_at, org_id)
    select ids[k], now() - ((k * 37) || ' minutes')::interval, v_c from generate_series(1, 12) k where k % 4 <> 0
  on conflict (user_id) do update set last_seen_at = excluded.last_seen_at, org_id = excluded.org_id;
  -- (people 4, 8 and 12 are new in this transaction and get no row above: they never marked all read)
  -- mutes + switched-off types (a role default and one person)
  insert into public.notification_mutes(user_id, org_id, type) values (ids[2], v_c, 'chat_message'), (ids[4], v_c, 'task_update'), (ids[8], v_c, 'other')
  on conflict do nothing;
  insert into public.notification_prefs(org_id, role, user_id, type, channel, enabled) values
    (v_c, 'crew', null, 'design_update', 'in_app', false), (v_c, 'sales', null, 'task_reminder', 'in_app', false)
  on conflict do nothing;
  insert into public.notification_prefs(org_id, role, user_id, type, channel, enabled) values (v_c, '*', ids[6], 'task_assigned', 'in_app', false)
  on conflict do nothing;
end $$;


-- no two rows of one person may share a sort time: the bell and the inbox order by time only, so rows with the same time have
-- no fixed order (it then depends on the plan the database picks, and plans change when statistics appear, e.g. when
-- autovacuum runs). Snooze times get their own fraction of a second, a microsecond apart per person; created_at
-- is already unique per studio (seed above). The comparison below is then exact whatever plan is used.
do $$
begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  update public.notification_inbox_state s
     set snoozed_until = s.snoozed_until + make_interval(secs => 0.4 + r.rn / 1000000.0),
         snooze_returned_at = s.snooze_returned_at + make_interval(secs => 0.2 + r.rn / 1000000.0)
    from (select x.user_id, x.notification_id, row_number() over (partition by x.user_id order by x.notification_id) as rn
            from public.notification_inbox_state x
           where x.org_id in ('c3000000-0000-4000-8000-000000000476', 'a0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000001')) r
   where r.user_id = s.user_id and r.notification_id = s.notification_id
     and (s.snoozed_until is not null or s.snooze_returned_at is not null);
  set local session_replication_role = origin;
end $$;

-- more switches and access rows, so every branch of the default / allowed rules has both answers in the data
do $$
declare v_c uuid := 'c3000000-0000-4000-8000-000000000476'; u1 uuid; u3 uuid; u9 uuid;
begin
  perform pg_temp.su();
  select id into u1 from auth.users where email = 'r298_1@c.test';
  select id into u3 from auth.users where email = 'r298_3@c.test';
  select id into u9 from auth.users where email = 'r298_9@c.test';
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at) values
    ('operations', 'inventory', true, false, v_c, now()), ('supervisor', 'pkg_review', true, false, v_c, now()),
    ('quality', 'pkg_payments', true, false, v_c, now()), ('coordinator', 'finance', true, false, v_c, now()),
    ('crew', 'quotes', false, false, v_c, now()), ('worker', 'inventory', false, false, v_c, now())
  on conflict (role, area, org_id) do nothing;
  insert into public.notification_prefs(org_id, role, user_id, type, channel, enabled) values
    (v_c, '*', null, 'task_reminder', 'sms', false), (v_c, 'manager', null, 'task_due', 'sms', false),
    (v_c, 'crew', null, 'payment_overdue', 'in_app', true), (v_c, 'sales', null, 'team_signin', 'in_app', true),
    (v_c, '*', null, 'client_link_viewed', 'in_app', false), (v_c, 'admin', null, 'wa_templates', 'in_app', false),
    (v_c, 'planner', null, 'inventory_low_stock', 'in_app', true), (v_c, '*', null, 'pkg_selected', 'in_app', true),
    (v_c, 'worker', null, 'chat_message', 'in_app', false), (v_c, 'designer', null, 'billing_trial', 'in_app', true),
    -- an admin switch that says the opposite of what every role gets: a person without a role must NOT fall back to it
    (v_c, 'admin', null, 'design_update', 'in_app', false), (v_c, 'admin', null, 'team_safety', 'in_app', false)
  on conflict do nothing;
  insert into public.notification_prefs(org_id, role, user_id, type, channel, enabled) values
    (v_c, '*', u9, 'payment_receipt', 'in_app', true), (v_c, '*', u1, 'plan_active', 'in_app', false),
    (v_c, '*', u3, 'inventory_low_stock', 'in_app', true), (v_c, '*', u3, 'task_update', 'in_app', false),
    (v_c, '*', u9, 'security_alert', 'in_app', true)
  on conflict do nothing;
end $$;

-- ---- 01 the migrated state --------------------------------------------------------------------------------------------------
select pg_temp.res('01 all seven functions are the one-step r298-0476 bodies and none of them calls a __pre layer',
  (select count(*) = 7 and bool_and(position('r298-0476' in p.prosrc) > 0 and p.prosrc !~ '__pre[0-9]{4}\(')
     from pg_proc p where p.oid in ('public.notification_catalog()'::regprocedure, 'public._notify_cat(text)'::regprocedure,
       'public.notify_required(text,text)'::regprocedure, 'public.notify_default(uuid,text,text,text)'::regprocedure,
       'public.notify_allowed(uuid,text,text,text)'::regprocedure, 'public.notify_allowed_user(uuid,uuid,text,text)'::regprocedure,
       'public.notification_type_of(text,text)'::regprocedure)),
  (select string_agg(p.proname, ', ') from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('notification_catalog', '_notify_cat', 'notify_required', 'notify_default', 'notify_allowed', 'notify_allowed_user', 'notification_type_of')
      and position('r298-0476' in p.prosrc) = 0));

-- ---- rules of the house (before the bodies are swapped about below) -----------------------------------------------------------
select pg_temp.res('02 arguments, result, language-independent settings unchanged: definer / invoker, volatility, search_path, owner as the kept body',
  (select count(*) = 7 and bool_and(n.prosecdef = o.prosecdef and n.provolatile = o.provolatile and n.proconfig = o.proconfig and n.proowner = o.proowner
                   and n.proretset = o.proretset and n.prorettype = o.prorettype and n.proisstrict = o.proisstrict and n.proparallel = o.proparallel
                   and pg_get_function_arguments(n.oid) = pg_get_function_arguments(o.oid)
                   and coalesce(n.proconfig, '{}') @> array['search_path=""'])
     from pg_proc n join pg_proc o on o.pronamespace = n.pronamespace and o.proname = n.proname || '__pre0476'
    where n.pronamespace = 'public'::regnamespace
      and n.proname in ('notification_catalog', '_notify_cat', 'notify_required', 'notify_default', 'notify_allowed', 'notify_allowed_user', 'notification_type_of')));
select pg_temp.res('03 grants unchanged: signed-in people may run notification_type_of + notification_catalog only; the five inner rules stay server only; anon runs none',
  has_function_privilege('authenticated', 'public.notification_type_of(text,text)', 'execute')
  and has_function_privilege('authenticated', 'public.notification_catalog()', 'execute')
  and (select bool_and(not has_function_privilege('authenticated', f::regprocedure, 'execute') and has_function_privilege('service_role', f::regprocedure, 'execute'))
         from unnest(array['public._notify_cat(text)', 'public.notify_required(text,text)', 'public.notify_default(uuid,text,text,text)',
                           'public.notify_allowed(uuid,text,text,text)', 'public.notify_allowed_user(uuid,uuid,text,text)']) f)
  and (select bool_and(not has_function_privilege('anon', f::regprocedure, 'execute'))
         from unnest(array['public._notify_cat(text)', 'public.notify_required(text,text)', 'public.notify_default(uuid,text,text,text)',
                           'public.notify_allowed(uuid,text,text,text)', 'public.notify_allowed_user(uuid,uuid,text,text)',
                           'public.notification_type_of(text,text)', 'public.notification_catalog()']) f)
  and has_function_privilege('service_role', 'public.notification_type_of(text,text)', 'execute')
  and has_function_privilege('service_role', 'public.notification_catalog()', 'execute'));
select pg_temp.res('04 the seven kept __pre0476 bodies and the fourteen _r476 helpers: no anon / authenticated / service_role privilege',
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and (p.proname in ('notification_catalog__pre0476', '_notify_cat__pre0476', 'notify_required__pre0476', 'notify_default__pre0476',
                         'notify_allowed__pre0476', 'notify_allowed_user__pre0476', 'notification_type_of__pre0476')
           or p.proname like '\_r476\_%')
      and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
      and not has_function_privilege('service_role', p.oid, 'execute')) = 21
  and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_r476\_%') = 14
  and (select bool_and(coalesce(p.proconfig, '{}') @> array['search_path=""']) from pg_proc p
        where p.pronamespace = 'public'::regnamespace and p.proname like '\_r476\_%'));
select pg_temp.res('05 the kept bodies are the layered ones (r258-0445 on the kind rule, r205-0383 on the catalog and the default rule)',
  position('notification_type_of__pre0445' in (select prosrc from pg_proc where oid = 'public.notification_type_of__pre0476(text,text)'::regprocedure)) > 0
  and position('notification_catalog__pre0383' in (select prosrc from pg_proc where oid = 'public.notification_catalog__pre0476()'::regprocedure)) > 0
  and position('notify_default__pre0383' in (select prosrc from pg_proc where oid = 'public.notify_default__pre0476(uuid,text,text,text)'::regprocedure)) > 0);
select pg_temp.res('05b the known list fits this database: every kept body has the text 0476 expects (the 7 bodies that were live, by md5, and all 37 layers under them)',
  (select count(*) = 44 and bool_and(exists (select 1 from pg_proc p
       where p.oid = to_regprocedure(case when k.layer = k.fn then regexp_replace(k.layer, '\(', '__pre0476(') else k.layer end) and md5(p.prosrc) = k.body_md5))
     from public._r476_known_list() k),
  (select string_agg(k.layer, ', ') from public._r476_known_list() k where not exists (select 1 from pg_proc p
       where p.oid = to_regprocedure(case when k.layer = k.fn then regexp_replace(k.layer, '\(', '__pre0476(') else k.layer end) and md5(p.prosrc) = k.body_md5)));
select pg_temp.res('06 the one-step kind rule still carries the r258-0445 note (0445 run again does not wrap it a second time), the catalog still has 32 types',
  position('r258-0445' in (select prosrc from pg_proc where oid = 'public.notification_type_of(text,text)'::regprocedure)) > 0
  and jsonb_array_length(public.notification_catalog()) = 32
  and (select count(distinct e ->> 'type') from jsonb_array_elements(public.notification_catalog()) e) = 32);

select pg_temp.res('06b the built-in checker (_r476_same, used by the paste file) says same for all seven, false for a function it does not know',
  (select bool_and(public._r476_same(f)) from unnest(array['public.notification_catalog()', 'public._notify_cat(text)', 'public.notify_required(text,text)',
     'public.notify_default(uuid,text,text,text)', 'public.notify_allowed(uuid,text,text,text)', 'public.notify_allowed_user(uuid,uuid,text,text)',
     'public.notification_type_of(text,text)']) f)
  and not public._r476_same('public.bell_feed(integer)') and not public._r476_same('public.no_such_function()') and public._r476_same(null) is not true
  and (select bool_and(public._r476_why(f) = '') from unnest(array['public.notification_catalog()', 'public._notify_cat(text)', 'public.notify_required(text,text)',
     'public.notify_default(uuid,text,text,text)', 'public.notify_allowed(uuid,text,text,text)', 'public.notify_allowed_user(uuid,uuid,text,text)',
     'public.notification_type_of(text,text)']) f)
  and (select count(*) = 44 and count(distinct fn) = 7 and count(distinct layer) = 44 from public._r476_known_list()));

-- ---- every answer, in both modes ----------------------------------------------------------------------------------------------
create or replace function pg_temp.collect(p_mode text) returns void language plpgsql as $$
declare r record; o uuid; t text; v_c uuid := 'c3000000-0000-4000-8000-000000000476'; v_a uuid := 'a0000000-0000-4000-8000-000000000001'; v_w jsonb;
begin
  perform pg_temp.su();
  -- helpers, as the server
  insert into _r298o values (p_mode, '-', 'h_type_of',
    (select jsonb_agg(jsonb_build_array(k, c, public.notification_type_of(k, c)) order by k nulls first, c nulls first)
       from public._r476_kinds() k cross join public._r476_channels() c));
  insert into _r298o values (p_mode, '-', 'h_type_of_1arg',
    (select jsonb_agg(jsonb_build_array(k, public.notification_type_of(k)) order by k nulls first) from public._r476_kinds() k));
  insert into _r298o values (p_mode, '-', 'h_catalog', public.notification_catalog());
  insert into _r298o values (p_mode, '-', 'h_catalog_text', to_jsonb(public.notification_catalog()::text));
  insert into _r298o values (p_mode, '-', 'h_cat',
    (select jsonb_agg(jsonb_build_array(x, public._notify_cat(x)) order by x nulls first) from public._r476_types() x));
  insert into _r298o values (p_mode, '-', 'h_required',
    (select jsonb_agg(jsonb_build_array(x, c, public.notify_required(x, c)) order by x nulls first, c nulls first)
       from public._r476_types() x cross join public._r476_channels() c));
  insert into _r298o values (p_mode, '-', 'h_default',
    (select jsonb_agg(jsonb_build_array(og, rl, x, c, public.notify_default(og, rl, x, c)) order by og nulls first, rl nulls first, x nulls first, c nulls first)
       from unnest(array[null, v_c, v_a, '00000000-0000-4000-8000-000000000476'::uuid]) og
      cross join (select null::text as rl union select '*' union select '' union select 'zz_norole' union select distinct p.role from public.profiles p
                  union select distinct ra.role from public.role_access ra) rr
      cross join public._r476_types_core() x cross join unnest(array[null, '', 'in_app', 'email', 'sms', 'whatsapp']) c));
  insert into _r298o values (p_mode, '-', 'h_allowed',
    (select jsonb_agg(jsonb_build_array(og, rl, x, c, public.notify_allowed(og, rl, x, c)) order by og nulls first, rl nulls first, x nulls first, c nulls first)
       from unnest(array[null, v_c, v_a, '00000000-0000-4000-8000-000000000476'::uuid]) og
      cross join (select null::text as rl union select '*' union select '' union select 'zz_norole' union select distinct p.role from public.profiles p
                  union select distinct ra.role from public.role_access ra) rr
      cross join public._r476_types_core() x cross join unnest(array[null, '', 'in_app', 'email', 'sms', 'whatsapp']) c));
  insert into _r298o values (p_mode, '-', 'h_allowed_user',
    (select jsonb_agg(jsonb_build_array(og, uu, x, c, public.notify_allowed_user(og, uu, x, c)) order by og nulls first, uu nulls first, x nulls first, c nulls first)
       from unnest(array[null, v_c, v_a]) og
      cross join (select null::uuid as uu union select '00000000-0000-4000-8000-000000000476'::uuid
                  union select u.id from auth.users u where u.email like 'r298\_%@c.test' or u.email in ('a_admin@a.test', 'a_staff@a.test', 'b_admin@b.test')) uq
      cross join public._r476_types_core() x cross join unnest(array[null, 'in_app', 'email', 'sms', 'whatsapp']) c));
  insert into _r298o values (p_mode, '-', 'h_hidden',
    (select jsonb_agg(jsonb_build_array(og, uu, to_jsonb(public._notify_hidden_types(og, uu))) order by og nulls first, uu nulls first)
       from unnest(array[null, v_c, v_a]) og
      cross join (select null::uuid as uu union select u.id from auth.users u
                   where u.email like 'r298\_%@c.test' or u.email in ('a_admin@a.test', 'a_staff@a.test', 'b_admin@b.test')) uq));
  -- per person, signed in
  for r in select u.id, u.email from auth.users u
            where u.email like 'r298\_%@c.test' or u.email in ('a_admin@a.test', 'a_staff@a.test', 'b_admin@b.test', 'b_staff@b.test')
            order by u.email loop
    perform pg_temp.login(r.email);
    insert into _r298o values (p_mode, r.email, 'bell10', pg_temp.try('select public.bell_feed(10)'));
    insert into _r298o values (p_mode, r.email, 'bell100', pg_temp.try('select public.bell_feed(100)'));
    insert into _r298o values (p_mode, r.email, 'bell', pg_temp.try('select public.bell_feed()'));
    insert into _r298o values (p_mode, r.email, 'pending', pg_temp.try('select public.my_pending() - ''as_of'''));
    foreach t in array array['unread', 'all', 'done', 'snoozed'] loop
      insert into _r298o values (p_mode, r.email, 'inbox_' || t, pg_temp.try(format('select public.inbox_feed(%L, null, null, 100, null)', t)));
    end loop;
    insert into _r298o values (p_mode, r.email, 'my_prefs', pg_temp.try('select to_jsonb(public.my_notification_prefs())'));
    insert into _r298o values (p_mode, r.email, 'admin_prefs', pg_temp.try('select to_jsonb(public.admin_get_notification_prefs())'));
    insert into _r298o values (p_mode, r.email, 'type_rpc', pg_temp.try('select to_jsonb(public.notification_type_of(''design_final'', ''whatsapp''))'));
    insert into _r298o values (p_mode, r.email, 'catalog_rpc', pg_temp.try('select public.notification_catalog()'));
    perform pg_temp.su();
    o := (select p.org_id from public.profiles p where p.id = r.id);
    insert into _r298o values (p_mode, r.email, 'visible',
      (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]'::jsonb) from public._r23_visible(o, r.id) x));
    insert into _r298o values (p_mode, r.email, 'rows',
      (select coalesce(jsonb_agg(to_jsonb(x) order by x.id), '[]'::jsonb) from public._r23_rows(o, r.id) x));
    insert into _r298o values (p_mode, r.email, 'counts', public._r23_counts(o, r.id));
  end loop;
  perform pg_temp.su();
  -- writes: the same new notifications (the switch for text messages is read by the insert trigger); the rows are undone
  -- at once (the inner block is a savepoint), only what they were stored as is kept
  begin
    insert into public.notifications(id, channel, kind, status, detail, created_at, org_id)
    select md5('r298w' || k || c)::uuid, c, k, 'simulated', jsonb_build_object('message', 'write ' || k), now(), v_c
      from unnest(array['task_reminder', 'task_due', 'task_assigned', 'otp', 'payment_receipt', 'chat_ping', 'design_final', 'trial_reminder', 'zz_unknown']) k
     cross join unnest(array['sms', 'email', 'whatsapp', 'in_app']) c;
    select jsonb_agg(jsonb_build_array(n.kind, n.channel, n.status, n.detail ->> 'suppressed_by') order by n.kind, n.channel) into v_w
      from public.notifications n where n.org_id = v_c and n.detail ->> 'message' like 'write %';
    raise exception 'undo the test rows' using errcode = 'R2980';
  exception when sqlstate 'R2980' then null;
  end;
  insert into _r298o values (p_mode, '-', 'writes', v_w);
end $$;

-- the kept __pre0476 bodies back in place (= the answers before 0476), or the 0476 ones
create or replace function pg_temp.swap(p_old boolean) returns void language plpgsql as $$
declare f record;
begin
  perform pg_temp.su();
  for f in select * from (values ('notification_catalog', '', true), ('_notify_cat', 'text', false), ('notify_required', 'text,text', false),
                              ('notify_default', 'uuid,text,text,text', false), ('notify_allowed', 'uuid,text,text,text', false),
                              ('notify_allowed_user', 'uuid,uuid,text,text', false), ('notification_type_of', 'text,text', true)) x(n, a, page) loop
    if p_old then
      execute format('alter function public.%I(%s) rename to %I', f.n, f.a, f.n || '__r298new');
      execute format('alter function public.%I(%s) rename to %I', f.n || '__pre0476', f.a, f.n);
      execute format('grant execute on function public.%I(%s) to service_role', f.n, f.a);
      if f.page then execute format('grant execute on function public.%I(%s) to authenticated', f.n, f.a); end if;
    else
      execute format('revoke all on function public.%I(%s) from authenticated, service_role', f.n, f.a);
      execute format('alter function public.%I(%s) rename to %I', f.n, f.a, f.n || '__pre0476');
      execute format('alter function public.%I(%s) rename to %I', f.n || '__r298new', f.a, f.n);
    end if;
  end loop;
end $$;

select pg_temp.collect('new');
-- other plans for the "before" answers on purpose (this transaction only): the answers must not depend on the plan the
-- database picks. Not ANALYZE: it would leave the table size it saw behind even after the rollback, and later suites
-- would then plan differently.
select pg_temp.su();
set local enable_hashjoin = off;
set local enable_mergejoin = off;
set local plan_cache_mode = force_generic_plan;
select pg_temp.swap(true);
select pg_temp.res('07 in "before" mode the layered bodies really are in place (kind rule calls __pre0445, default rule calls __pre0383)',
  position('notification_type_of__pre0445' in (select prosrc from pg_proc where oid = 'public.notification_type_of(text,text)'::regprocedure)) > 0
  and position('notify_default__pre0383' in (select prosrc from pg_proc where oid = 'public.notify_default(uuid,text,text,text)'::regprocedure)) > 0
  and position('r298-0476' in (select prosrc from pg_proc where oid = 'public.notification_catalog()'::regprocedure)) = 0);
select pg_temp.collect('old');
select pg_temp.swap(false);

do $$
declare n int; d int; ex text; hn int;
begin
  perform pg_temp.su();
  select count(*) into hn from _r298o where mode = 'new' and email = '-';
  select count(*), min(o.call) into d, ex
    from _r298o o join _r298o x on x.email = o.email and x.call = o.call and x.mode = 'new'
   where o.mode = 'old' and o.email = '-' and o.v is distinct from x.v;
  perform pg_temp.res('08 the helper answers are identical before / after 0476 (kind rule 2 forms, catalog as value and as text, look-up, required, default, allowed, allowed for a person, switched-off types, writes)',
    hn = 11 and d = 0 and (select count(*) from _r298o where mode = 'old' and email = '-') = hn
    and not exists (select 1 from _r298o where email = '-' and v is null), format('%s answers, %s differ, first: %s', hn, d, ex));
  select count(*) into n from _r298o where mode = 'new' and email <> '-';
  select count(*), min(o.email || ' ' || o.call) into d, ex
    from _r298o o join _r298o x on x.email = o.email and x.call = o.call and x.mode = 'new'
   where o.mode = 'old' and o.email <> '-' and o.v is distinct from x.v;
  perform pg_temp.res('09 every answer per person identical before / after 0476 (17 people x 15 calls: bell 10 / 100 / default, my_pending, inbox x4, my prefs, admin prefs, the two page calls, _r23_visible, _r23_rows, _r23_counts)',
    n = 17 * 15 and d = 0 and (select count(*) from _r298o where mode = 'old' and email <> '-') = n, format('%s answers, %s differ, first: %s', n, d, ex));
  perform pg_temp.res('10 the bell answered (no error) for every studio member, and the two page calls answered for everybody',
    not exists (select 1 from _r298o where call like 'bell%' and email <> 'r298_nostudio@c.test' and (v ? 'error' or jsonb_typeof(v -> 'items') <> 'array'))
    and not exists (select 1 from _r298o where call in ('type_rpc', 'catalog_rpc') and (v is null or (jsonb_typeof(v) = 'object' and v ? 'error')))
    and (select count(distinct v) from _r298o where call = 'type_rpc') = 1
    and (select v from _r298o where call = 'type_rpc' limit 1) = to_jsonb('design_update'::text));
end $$;

-- ---- what the answers contain (on the new answers) -----------------------------------------------------------------------
do $$
declare ok boolean; vv jsonb;
begin
  perform pg_temp.su();
  -- nobody sees another studio's row: every id in every answer belongs to the person's own studio
  select bool_and(n.org_id = p.org_id) into ok
    from _r298o o join auth.users u on u.email = o.email join public.profiles p on p.id = u.id
    cross join lateral (select e ->> 'id' as id from jsonb_array_elements(case when o.call in ('visible', 'rows') then o.v
                          when jsonb_typeof(o.v -> 'items') = 'array' then o.v -> 'items' else '[]'::jsonb end) e) i
    join public.notifications n on n.id::text = i.id
   where o.mode = 'new' and o.email <> '-';
  perform pg_temp.res('11 nobody sees another studio''s notification (bell, inbox, rule, rows)', ok);
  select bool_and(jsonb_typeof(n.detail -> 'notify') = 'array' and (n.detail -> 'notify') ? u.id::text) into ok
    from _r298o o join auth.users u on u.email = o.email
    cross join lateral jsonb_array_elements(o.v) e join public.notifications n on n.id::text = e ->> 'id'
   where o.mode = 'new' and o.call = 'visible' and n.kind in ('task_escalated', 'vendor_bill_due', 'team_signin');
  perform pg_temp.res('12 task_escalated / vendor_bill_due / team_signin only for the people on their notify list; nobody sees security_alert',
    ok and exists (select 1 from _r298o o, jsonb_array_elements(o.v) e where o.mode = 'new' and o.call = 'visible' and e ->> 'kind' = 'team_signin')
    and not exists (select 1 from _r298o o, jsonb_array_elements(o.v) e where o.mode = 'new' and o.call = 'visible' and e ->> 'kind' = 'security_alert'));
  -- the data exercised both answers of every rule
  select x.v into vv from _r298o x where x.mode = 'new' and x.call = 'h_default';
  perform pg_temp.res('13 the test data gives both answers (yes and no) for the default rule, the allowed rule and the person rule, and switched-off types differ between people',
    exists (select 1 from jsonb_array_elements(vv) e where (e ->> 4)::boolean) and exists (select 1 from jsonb_array_elements(vv) e where not (e ->> 4)::boolean)
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 4 is null)
    and (select count(distinct e ->> 2) from jsonb_array_elements(vv) e where not (e ->> 4)::boolean) >= 15
    and exists (select 1 from _r298o o, jsonb_array_elements(o.v) e where o.mode = 'new' and o.call = 'h_allowed' and not (e ->> 4)::boolean and e ->> 2 = 'task_reminder' and e ->> 3 = 'sms')
    and exists (select 1 from _r298o o, jsonb_array_elements(o.v) e where o.mode = 'new' and o.call = 'h_allowed_user' and (e ->> 4)::boolean and e ->> 2 = 'payment_receipt' and e ->> 3 = 'in_app')
    and (select count(distinct e -> 2) from _r298o o, jsonb_array_elements(o.v) e where o.mode = 'new' and o.call = 'h_hidden') >= 6);
  select x.v into vv from _r298o x where x.mode = 'new' and x.call = 'writes';
  perform pg_temp.res('14 writes: a text message of a switched-off type is stored as suppressed, the others as sent in; 36 rows compared',
    jsonb_array_length(vv) = 36
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'task_reminder' and e ->> 1 = 'sms' and e ->> 2 = 'suppressed' and e ->> 3 = 'notification_prefs')
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'task_assigned' and e ->> 1 = 'sms' and e ->> 2 = 'simulated')
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'otp' and e ->> 1 = 'sms' and e ->> 2 = 'simulated'), vv::text);
  select x.v into vv from _r298o x where x.mode = 'new' and x.call = 'h_type_of';
  perform pg_temp.res('15 the kind check list is wide: over 300 spellings x 10+ channels, with every type of the catalog among the answers that a kind can give',
    (select count(distinct e -> 0) from jsonb_array_elements(vv) e) > 300 and (select count(distinct e -> 1) from jsonb_array_elements(vv) e) >= 10
    and (select count(distinct e ->> 2) from jsonb_array_elements(vv) e) >= 30
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'payment_claimed' and e ->> 2 = 'payment_overdue')
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'TEAM_SIGNIN' and e ->> 2 = 'team_signin')
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = '  team_signin ' and e ->> 2 = 'team_signin')
    and exists (select 1 from jsonb_array_elements(vv) e where e ->> 0 = 'zz_unknown' and e ->> 1 = 'whatsapp' and e ->> 2 = 'whatsapp_message')
    and exists (select 1 from jsonb_array_elements(vv) e where e -> 0 = 'null'::jsonb and e -> 1 = 'null'::jsonb and e ->> 2 = 'other'));
end $$;

-- ---- the safety net: a layer this file does not know stays exactly as it is ------------------------------------------------
savepoint net;
select pg_temp.su();
alter function public.notification_type_of(text, text) rename to notification_type_of__r298rogue;
create function public.notification_type_of(p_kind text, p_channel text default null)
returns text language sql immutable security definer set search_path = '' as $f$
  -- a later round this file knows nothing about
  select case when lower(btrim(coalesce(p_kind, ''))) = 'zz_rogue_kind' then 'task_update'
              else public.notification_type_of__r298rogue(p_kind, p_channel) end;
$f$;
alter function public.notification_catalog() rename to notification_catalog__r298rogue;
create function public.notification_catalog()
returns jsonb language sql immutable security definer set search_path = '' as $f$
  select public.notification_catalog__r298rogue() || '[{"type":"zz_rogue_type","group":"Team","label":"Rogue","description":"x","audience":"studio","channels":["in_app"],"required":[],"gated":[],"money":false}]'::jsonb;
$f$;
set client_min_messages = error;
\ir ../../supabase/migrations/0476_r298_notify_flat.sql
set client_min_messages = warning;
-- the answer is carried over the rollback in a psql variable (a row written here would be undone with the savepoint)
select (
  position('r298-0476' in (select prosrc from pg_proc where oid = 'public.notification_type_of(text,text)'::regprocedure)) = 0
  and position('zz_rogue_kind' in (select prosrc from pg_proc where oid = 'public.notification_type_of(text,text)'::regprocedure)) > 0
  and public.notification_type_of('zz_rogue_kind', 'in_app') = 'task_update' and public.notification_type_of('payment_claimed') = 'payment_overdue'
  and position('r298-0476' in (select prosrc from pg_proc where oid = 'public.notification_catalog()'::regprocedure)) = 0
  and jsonb_array_length(public.notification_catalog()) = 33
  and public._notify_cat('zz_rogue_type') ->> 'label' = 'Rogue'
  and (select count(*) = 5 and bool_and(position('r298-0476' in p.prosrc) > 0) from pg_proc p
        where p.oid in ('public._notify_cat(text)'::regprocedure, 'public.notify_required(text,text)'::regprocedure,
                        'public.notify_default(uuid,text,text,text)'::regprocedure, 'public.notify_allowed(uuid,text,text,text)'::regprocedure,
                        'public.notify_allowed_user(uuid,uuid,text,text)'::regprocedure))
  and position('r258-0445' in (select prosrc from pg_proc where oid = 'public.notification_type_of__pre0476(text,text)'::regprocedure)) > 0
  and public._r476_unknown('public.notification_type_of(text,text)') = 'public.notification_type_of(text,text)'
  and public._r476_why('public.notification_type_of(text,text)') like ' - LEFT AS IT WAS: public.notification_type_of(text,text) is not the body this file knows'
  and public._r476_why('public.notification_catalog()') like ' - LEFT AS IT WAS: %' and public._r476_why('public.notify_default(uuid,text,text,text)') = ''
  and not public._r476_same('public.notification_type_of(text,text)')
) as r298_net \gset
rollback to savepoint net;
select pg_temp.res('16 safety net: a kind layer and a catalog layer this file does not know are left exactly as they are (their answers kept), the other five stay one-step', :'r298_net'::boolean);
select pg_temp.res('17 after the safety-net test is undone the seven are the one-step bodies again',
  (select count(*) = 7 and bool_and(position('r298-0476' in p.prosrc) > 0)
     from pg_proc p where p.oid in ('public.notification_catalog()'::regprocedure, 'public._notify_cat(text)'::regprocedure,
       'public.notify_required(text,text)'::regprocedure, 'public.notify_default(uuid,text,text,text)'::regprocedure,
       'public.notify_allowed(uuid,text,text,text)'::regprocedure, 'public.notify_allowed_user(uuid,uuid,text,text)'::regprocedure,
       'public.notification_type_of(text,text)'::regprocedure)));

-- ---- a later round adds a type the usual way: one layer on top of the one-step body ------------------------------------------
savepoint later;
select pg_temp.su();
alter function public.notification_type_of(text, text) rename to notification_type_of__pre9999;
create function public.notification_type_of(p_kind text, p_channel text default null)
returns text language sql immutable security definer set search_path = '' as $f$
  select case when lower(btrim(coalesce(p_kind, ''))) = 'zz_later_kind' then 'team_safety'
              else public.notification_type_of__pre9999(p_kind, p_channel) end;
$f$;
select (
  public.notification_type_of('zz_later_kind') = 'team_safety' and public.notification_type_of('payment_followup') = 'payment_overdue'
  and public.notification_type_of('design_final', 'in_app') = 'design_update' and public.notification_type_of('x', 'whatsapp') = 'whatsapp_message'
  and position('r298-0476' in (select prosrc from pg_proc where oid = 'public.notification_type_of__pre9999(text,text)'::regprocedure)) > 0
) as r298_later \gset
rollback to savepoint later;
select pg_temp.res('18 a later round can wrap the one-step kind rule the usual way: its new kind answers, every older kind answers as before', :'r298_later'::boolean);

-- ---- the answer gate on its own: the live bodies are the known ones, the new body is wrong -> undone --------------------------
savepoint wrong;
select pg_temp.swap(true);
select pg_temp.su();
select (
  public._r476_unknown('public.notify_required(text,text)') is null and public._r476_unknown('public.notification_type_of(text,text)') is null
  and public._r476_install('public.notify_required(text,text)', $new$
create or replace function public.notify_required(p_type text, p_channel text)
returns boolean language plpgsql immutable set search_path = '' as $f$
-- r298-0476: a WRONG body on purpose (gated instead of required)
begin
  return coalesce((public._notify_cat(p_type) -> 'gated') ? coalesce(p_channel, ''), false);
end $f$
$new$) = 'unchanged'
  and position('r298-0476' in (select prosrc from pg_proc where oid = 'public.notify_required(text,text)'::regprocedure)) = 0
  and to_regprocedure('public.notify_required__pre0476(text,text)') is null
  and public.notify_required('otp', 'sms') and not public.notify_required('task_assigned', 'sms')
  and public._r476_install('public.no_such_function()', 'select 1') = 'missing'
) as r298_wrong \gset
rollback to savepoint wrong;
select pg_temp.res('19 the answer gate: with the known bodies live, a new body that answers differently is undone at once (nothing kept, the live rule still answers)', :'r298_wrong'::boolean);

select pg_temp.su();
do $$ declare n int; f int; r record; begin
  select count(*), count(*) filter (where result <> 'PASS') into n, f from _r298;
  for r in select * from _r298 where result <> 'PASS' loop raise warning '% -> %', r.name, r.result; end loop;
  if f = 0 then raise warning 'R298-NOTIFY-FLAT-0476: ALL PASS (%/%)', n, n;
  else raise warning 'R298-NOTIFY-FLAT-0476: % FAILED of %', f, n; end if;
end $$;
rollback;
