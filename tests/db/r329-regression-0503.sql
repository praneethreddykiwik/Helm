-- r329-regression-0503.sql - R329 pre-release regression findings. Proves: 0503 applied twice; the chat row rule chat_can_see is
-- marked expensive (COST 1000) and its body / volatility / definer / search_path / grants are the same as before; the chat_messages
-- row rule still uses it and still decides who sees which chat (member yes, non-member no, broadcast to everyone, client no, other
-- studio no); client_timeline: a role that can open neither Leads nor Quotes gets 42501 "not allowed" for any ref, a record of its
-- own studio in an area it cannot open gets 42501, a ref that truly does not exist / is in another studio / is a deleted event
-- stays P0002 "not found", permitted refs still open, the client role / signed-out caller are still refused, anon has no execute;
-- a third run changes no row. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
begin;
set client_min_messages = warning;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); perform set_config('request.jwt.claim.sub', '', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
-- one value as somebody ('anon' or an e-mail), as text; an error answers 'err:<sqlstate>:<message>'
create or replace function pg_temp.as_val(p_who text, p_sql text) returns text language plpgsql as $$
declare v text;
begin
  perform pg_temp.su();
  if p_who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', false);
    execute 'set role anon';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.id, 'role', 'authenticated', 'email', u.email, 'aal', 'aal2')::text, false)
      from auth.users u where u.email = p_who;
    perform set_config('request.jwt.claim.sub', (select id::text from auth.users where email = p_who), false);
    execute 'set role authenticated';
  end if;
  execute p_sql into v;
  perform pg_temp.su(); return v;
exception when others then perform pg_temp.su(); return 'err:' || sqlstate || ':' || sqlerrm;
end $$;
-- the client page for somebody: 'ok' (a timeline came back) or 'err:<sqlstate>:<message>'
create or replace function pg_temp.tl(p_who text, p_ref uuid) returns text language plpgsql as $$
declare v text;
begin
  v := pg_temp.as_val(p_who, format('select (case when public.client_timeline(%L::uuid) ? %L then %L else %L end)', p_ref, 'items', 'ok', 'no items'));
  return v;
end $$;
-- one studio's matrix row for a role (test data only)
create or replace function pg_temp.area(p_org uuid, p_role text, p_area text, p_view boolean) returns void language plpgsql as $$
begin perform pg_temp.su();
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at) values (p_role, p_area, p_view, false, p_org, now())
  on conflict (role, area, org_id) do update set can_view = excluded.can_view, can_edit = false;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

-- ================================================================================= before: the old cost, the rule's body
alter function public.chat_can_see(uuid) cost 100;
create temp table _before as select md5(p.prosrc) as src, p.provolatile as vol, p.prosecdef as def, p.proconfig::text as cfg,
  has_function_privilege('authenticated', p.oid, 'execute') as auth_x, has_function_privilege('anon', p.oid, 'execute') as anon_x
  from pg_proc p where p.oid = 'public.chat_can_see(uuid)'::regprocedure;
set client_min_messages = error;
\ir ../../supabase/migrations/0503_r329_regression.sql
\ir ../../supabase/migrations/0503_r329_regression.sql
set client_min_messages = warning;

-- fake data of Studio A / B: a lead, an event, a deleted event, chats; a client login
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; b uuid := 'b0000000-0000-4000-8000-000000000001';
  adm uuid; stf uuid; badm uuid; c uuid; bc uuid;
begin perform pg_temp.su(); set local session_replication_role = replica;   -- test rows only: no pricing / notice triggers
  select id into adm from auth.users where email = 'a_admin@a.test';
  select id into stf from auth.users where email = 'a_staff@a.test';
  select id into badm from auth.users where email = 'b_admin@b.test';
  insert into public.quotes (id, code, title, status, client, pricing, org_id) values
    ('a0000000-0000-4000-8000-0000000503e1', 'A-R329-1', 'R329 event', 'quote', '{"name":"Rina Varma","phone":"+91 97000 05031"}', '{"total":1000}', a),
    ('a0000000-0000-4000-8000-0000000503e2', 'A-R329-2', 'R329 deleted event', 'quote', '{"name":"Gone Person"}', '{"total":1}', a),
    ('b0000000-0000-4000-8000-0000000503e1', 'B-R329-1', 'R329 B event', 'quote', '{"name":"Rina Varma"}', '{"total":2}', b);
  update public.quotes set deleted_at = now() where id = 'a0000000-0000-4000-8000-0000000503e2';
  insert into public.leads (id, name, phone, status, org_id) values
    ('a0000000-0000-4000-8000-0000000503a1', 'Lina Lead', '9700005039', 'new', a),
    ('b0000000-0000-4000-8000-0000000503a1', 'Lina Lead', '9700005039', 'new', b);
  insert into public.chat_conversations (id, org_id, kind, title, created_by) values
    ('a0000000-0000-4000-8000-0000000503c1', a, 'group', 'R329 private', adm),
    ('b0000000-0000-4000-8000-0000000503c1', b, 'group', 'R329 B private', badm);
  -- the studio's one "Everyone" chat (one per studio): the existing one, else a new one
  select id into bc from public.chat_conversations where org_id = a and kind = 'broadcast';
  if bc is null then bc := 'a0000000-0000-4000-8000-0000000503c2';
    insert into public.chat_conversations (id, org_id, kind, title, created_by) values (bc, a, 'broadcast', 'R329 everyone', adm); end if;
  insert into public.chat_members (conversation_id, user_id, org_id) values
    ('a0000000-0000-4000-8000-0000000503c1', adm, a), ('b0000000-0000-4000-8000-0000000503c1', badm, b);
  insert into public.chat_messages (conversation_id, org_id, sender_id, kind, body) values
    ('a0000000-0000-4000-8000-0000000503c1', a, adm, 'text', 'r329 private words'),
    (bc, a, adm, 'text', 'r329 hello everyone'),
    ('b0000000-0000-4000-8000-0000000503c1', b, badm, 'text', 'r329 studio b words');
  c := coalesce((select id from auth.users where email = 'r329_client@a.test'), auth.seed_user('r329_client@a.test'));
  insert into public.profiles(id, email, role, org_id, full_name, must_change_password, created_at) values
    (c, 'r329_client@a.test', 'client', a, 'R329 Client', false, now())
    on conflict (id) do update set role = excluded.role, org_id = excluded.org_id;
  set local session_replication_role = origin;
end $$;

create temp table _md5 as select
  (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) as quotes,
  (select md5(coalesce(string_agg(l::text, '|' order by l.id), '')) from public.leads l) as leads,
  (select md5(coalesce(string_agg(m::text, '|' order by m.id), '')) from public.chat_messages m) as msgs;

-- ================================================================================= PERF: chat_can_see COST 1000, nothing else changed
do $$ declare p record; o record; begin
  select * into o from _before;
  select md5(x.prosrc) as src, x.provolatile as vol, x.prosecdef as def, x.proconfig::text as cfg, x.procost as cost,
         has_function_privilege('authenticated', x.oid, 'execute') as auth_x, has_function_privilege('anon', x.oid, 'execute') as anon_x
    into p from pg_proc x where x.oid = 'public.chat_can_see(uuid)'::regprocedure;
  perform pg_temp.res('01 applied twice: chat_can_see COST 1000, client_timeline carries the 0503 + 0478 text, marker 503',
    p.cost = 1000
    and position('helm-0503-not-allowed' in pg_get_functiondef('public.client_timeline(uuid,integer)'::regprocedure)) > 0
    and position('helm-0478-same-name' in pg_get_functiondef('public.client_timeline(uuid,integer)'::regprocedure)) > 0
    and (to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 503)), p.cost::text);
  perform pg_temp.res('02 the chat rule itself is unchanged: same body, volatility, definer, search_path and grants',
    p.src = o.src and p.vol = o.vol and p.def = o.def and p.cfg is not distinct from o.cfg and p.auth_x = o.auth_x and p.anon_x = o.anon_x,
    format('%s/%s %s/%s %s/%s', p.src, o.src, p.vol, o.vol, p.cfg, o.cfg));
  perform pg_temp.res('03 the chat_messages read rule still goes through chat_can_see',
    exists (select 1 from pg_policy where polrelid = 'public.chat_messages'::regclass and polcmd in ('r', '*')
            and pg_get_expr(polqual, polrelid) like '%chat_can_see%'));
  perform pg_temp.res('04 client_timeline: definer, empty search_path, stable, members yes / anon no',
    (select prosecdef and proconfig @> array['search_path=""'] and provolatile = 's' from pg_proc where oid = 'public.client_timeline(uuid,integer)'::regprocedure)
    and has_function_privilege('authenticated', 'public.client_timeline(uuid,integer)', 'execute')
    and not has_function_privilege('anon', 'public.client_timeline(uuid,integer)', 'execute'));
end $$;

-- ================================================================================= who sees which chat is the same
do $$ declare v text; begin
  v := pg_temp.as_val('a_admin@a.test', $q$select count(*)::text from public.chat_messages where body like 'r329 %'$q$);
  perform pg_temp.res('05 a member sees its private chat + the studio broadcast, never studio B', v = '2', v);
  v := pg_temp.as_val('a_staff@a.test', $q$select string_agg(body, ',' order by body) from public.chat_messages where body like 'r329 %'$q$);
  perform pg_temp.res('06 a non-member sees only the broadcast', v = 'r329 hello everyone', coalesce(v, 'null'));
  v := pg_temp.as_val('r329_client@a.test', $q$select count(*)::text from public.chat_messages where body like 'r329 %'$q$);
  perform pg_temp.res('07 a client login sees no chat', v = '0', v);
  v := pg_temp.as_val('b_admin@b.test', $q$select string_agg(body, ',' order by body) from public.chat_messages where body like 'r329 %'$q$);
  perform pg_temp.res('08 studio B sees only its own chat', v = 'r329 studio b words', coalesce(v, 'null'));
  v := pg_temp.as_val('anon', $q$select count(*)::text from public.chat_messages where body like 'r329 %'$q$);
  perform pg_temp.res('09 signed out: no chat', v = '0' or v like 'err:42501%', v);
  -- the bell's read (newest messages from others) answers the same rows as before
  v := pg_temp.as_val('a_staff@a.test', $q$select string_agg(body, ',' order by created_at desc) from (select body, created_at from public.chat_messages
         where sender_id <> auth.uid() and deleted = false and body like 'r329 %' order by created_at desc limit 60) s$q$);
  perform pg_temp.res('10 the bell unread read for a non-member: the broadcast only', v = 'r329 hello everyone', coalesce(v, 'null'));
end $$;

-- ================================================================================= client page: not allowed vs not found
do $$ declare a uuid := 'a0000000-0000-4000-8000-000000000001'; v text; ar text;
  q uuid := 'a0000000-0000-4000-8000-0000000503e1'; qd uuid := 'a0000000-0000-4000-8000-0000000503e2'; qb uuid := 'b0000000-0000-4000-8000-0000000503e1';
  l uuid := 'a0000000-0000-4000-8000-0000000503a1'; lb uuid := 'b0000000-0000-4000-8000-0000000503a1'; begin
  -- the admin: every area
  perform pg_temp.res('11 admin opens the event and the lead', pg_temp.tl('a_admin@a.test', q) = 'ok' and pg_temp.tl('a_admin@a.test', l) = 'ok',
    pg_temp.tl('a_admin@a.test', q) || ' / ' || pg_temp.tl('a_admin@a.test', l));
  v := pg_temp.tl('a_admin@a.test', gen_random_uuid());
  perform pg_temp.res('12 admin + unknown id: still not found (P0002)', v like 'err:P0002:not found', v);
  v := pg_temp.tl('a_admin@a.test', qb) || ' / ' || pg_temp.tl('a_admin@a.test', lb);
  perform pg_temp.res('13 admin + another studio''s event / lead: not found (nothing about studio B is told)', v = 'err:P0002:not found / err:P0002:not found', v);
  v := pg_temp.tl('a_admin@a.test', qd);
  perform pg_temp.res('14 admin + a deleted event: not found', v like 'err:P0002:%', v);
  v := pg_temp.tl('a_admin@a.test', null);
  perform pg_temp.res('15 a null id: not found', v like 'err:P0002:%', v);

  -- sales with no Leads and no Quotes view
  foreach ar in array array['leads', 'quotes'] loop perform pg_temp.area(a, 'sales', ar, false); end loop;
  v := pg_temp.tl('a_staff@a.test', q);
  perform pg_temp.res('16 no Leads / Quotes view + an event of its studio: not allowed (42501)', v = 'err:42501:not allowed', v);
  v := pg_temp.tl('a_staff@a.test', l);
  perform pg_temp.res('17 no Leads / Quotes view + a lead of its studio: not allowed', v = 'err:42501:not allowed', v);
  v := pg_temp.tl('a_staff@a.test', gen_random_uuid());
  perform pg_temp.res('18 no Leads / Quotes view + any id: not allowed (the page is closed to this role)', v = 'err:42501:not allowed', v);

  -- Leads only
  perform pg_temp.area(a, 'sales', 'leads', true);
  v := pg_temp.tl('a_staff@a.test', l);
  perform pg_temp.res('19 Leads only: the lead opens', v = 'ok', v);
  v := pg_temp.tl('a_staff@a.test', q);
  perform pg_temp.res('20 Leads only: an event of its studio is not allowed', v = 'err:42501:not allowed', v);
  v := pg_temp.tl('a_staff@a.test', gen_random_uuid());
  perform pg_temp.res('21 Leads only: an unknown id is not found', v = 'err:P0002:not found', v);
  v := pg_temp.tl('a_staff@a.test', qb) || ' / ' || pg_temp.tl('a_staff@a.test', lb);
  perform pg_temp.res('22 Leads only: another studio''s event / lead is not found', v = 'err:P0002:not found / err:P0002:not found', v);
  v := pg_temp.tl('a_staff@a.test', qd);
  perform pg_temp.res('23 Leads only: a deleted event is not found', v = 'err:P0002:not found', v);

  -- Quotes only
  perform pg_temp.area(a, 'sales', 'leads', false); perform pg_temp.area(a, 'sales', 'quotes', true);
  v := pg_temp.tl('a_staff@a.test', q);
  perform pg_temp.res('24 Quotes only: the event opens', v = 'ok', v);
  v := pg_temp.tl('a_staff@a.test', l);
  perform pg_temp.res('25 Quotes only: a lead of its studio is not allowed', v = 'err:42501:not allowed', v);
  v := pg_temp.tl('a_staff@a.test', lb);
  perform pg_temp.res('26 Quotes only: another studio''s lead is not found', v = 'err:P0002:not found', v);

  -- refused callers stay refused the old way
  v := pg_temp.tl('r329_client@a.test', q);
  perform pg_temp.res('27 a client login: still refused (42501)', v like 'err:42501:%', v);
  v := pg_temp.as_val('anon', format('select public.client_timeline(%L::uuid)::text', q));
  perform pg_temp.res('28 signed out: no execute', v like 'err:42501:%', v);
end $$;

-- ================================================================================= zero data loss: a third run changes no row
set client_min_messages = error;
\ir ../../supabase/migrations/0503_r329_regression.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('29 nothing written: quotes, leads and chat messages identical after a third run; cost still 1000',
    (select md5(coalesce(string_agg(q::text, '|' order by q.id), '')) from public.quotes q) = (select quotes from _md5)
    and (select md5(coalesce(string_agg(l::text, '|' order by l.id), '')) from public.leads l) = (select leads from _md5)
    and (select md5(coalesce(string_agg(m::text, '|' order by m.id), '')) from public.chat_messages m) = (select msgs from _md5)
    and (select procost from pg_proc where oid = 'public.chat_can_see(uuid)'::regprocedure) = 1000);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 29 then 'R329-REGRESSION-0503: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R329-REGRESSION-0503: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
