-- r284-manual-0467.sql -- R284: the per-role user manual (chapters in the database, one HQ switch OFF by default).
-- Proves: switch OFF = nobody (status says off, a chapter is refused, nothing logged); HQ preview studios only; switch ON = every
-- studio; role scoping from the studio's own Roles & access matrix (sales: no money / settings / admin / crew chapters; admin:
-- all; no-access fallback role / unknown role / no studio: nothing); a hidden chapter answers not_for_you and is logged; the chapter HTML carries the reader's
-- name, studio, time and a log reference between the paragraphs (baked in, aria-hidden), no script; free trial = the short manual
-- (paid = full); ended never-paid trial = short; rate limit (never blocks below the limit, limited row once a minute, HQ flag
-- once an hour); fast reading flag (once an hour, never blocks); reading log: studio admin own studio only (table + call), other
-- roles / other studios nothing; HQ: Owner reads + switches (fresh code, audited), unknown preview links reported, Viewer /
-- Sales / studio admin / anon refused; chapter text only replaced by a higher revision; trial retention lists; applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0467_r284_role_manual.sql
\ir ../../supabase/migrations/0467_r284_role_manual.sql
set client_min_messages = warning;
begin;
-- R289 (0469): this suite proves the 13-chapter 0467 manual - the v6 chapters 0469 adds (and the v6t free-trial chapters of 0471) are set aside here (rolled back)
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'manual_chapters' and column_name = 'edition') then
    execute 'delete from public.manual_chapters where edition <> ''r284'''; end if;
end $$;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
-- HQ people: two-step (totp) p_code_age seconds ago
create or replace function pg_temp.hq(p_email text, p_code_age integer default 10) returns void language plpgsql as $$
declare u uuid; t double precision := extract(epoch from now()); amr jsonb; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email; perform auth.login_as(u);
  amr := jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', floor(t - p_code_age)), jsonb_build_object('method', 'password', 'timestamp', floor(t - 3600)));
  perform set_config('request.jwt.claims', (auth.jwt() || jsonb_build_object('aal', 'aal2', 'amr', amr))::text, false);
  execute 'set role authenticated';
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
-- the contents list (keys, in order) for a studio person
create or replace function pg_temp.keys(p_email text) returns text language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_email); r := public.manual_status(); perform pg_temp.su();
  if not coalesce((r ->> 'enabled')::boolean, false) then return 'OFF'; end if;
  return (select string_agg(x ->> 'key', ',' order by o) from jsonb_array_elements(r -> 'chapters') with ordinality as t(x, o));
end $$;
create or replace function pg_temp.open(p_email text, p_key text) returns jsonb language plpgsql as $$
declare r jsonb; begin perform pg_temp.login(p_email); r := public.manual_chapter(p_key); perform pg_temp.su(); return r; end $$;
create or replace function pg_temp.reads(p_email text) returns int language sql as $$
  select count(*)::int from public.manual_reads where user_id = pg_temp.uid(p_email) $$;
create or replace function pg_temp.reset_reads() returns void language sql as $$
  delete from public.manual_reads; delete from public.hq_manual_flags $$;

-- ---- setup: HQ Owner / Sales / Viewer; studio A sales = the default (leads + crm); a planner in A; switch OFF -----------------------
do $$ declare a uuid; b uuid; begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r284sales@helm.events', 'test', 'sales'), ('r284view@helm.events', 'test', 'viewer')
    on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email in ('r284sales@helm.events', 'r284view@helm.events');
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r284sales@helm.events', 'r284view@helm.events']) e;
  update public.helm_hq_settings set hq_reauth_minutes = 15 where id;
  select org_id into a from public.profiles where email = 'a_admin@a.test';
  select org_id into b from public.profiles where email = 'b_admin@b.test';
  perform pg_temp.put('A', a::text); perform pg_temp.put('B', b::text);
  update public.organizations set slug = 'r284-studio-a', name = 'Studio A' where id = a;
  update public.organizations set slug = 'r284-studio-b' where id = b;
  update public.profiles set full_name = 'Asha <b>Admin</b>' where email = 'a_admin@a.test';
  update public.role_access set can_view = false, can_edit = false where org_id = a and role = 'sales';
  insert into public.role_access(org_id, role, area, can_view, can_edit) values (a, 'sales', 'leads', true, true), (a, 'sales', 'crm', true, false)
    on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
  -- a planner in studio A (the default planner matrix: everything but Settings / users / business)
  perform pg_temp.mkuser('r284plan@a.test');
  insert into public.profiles(id, email, role, org_id, full_name) values (pg_temp.uid('r284plan@a.test'), 'r284plan@a.test', 'planner', a, 'Pat Planner')
    on conflict (id) do update set role = 'planner', org_id = a;
  insert into public.role_access(org_id, role, area, can_view, can_edit)
    select a, d.role, d.area, d.can_view, d.can_edit from public._a49_default_matrix() d where d.role = 'planner'
  on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
  update public.helm_manual_settings set enabled = false, preview_orgs = array[]::uuid[], open_limit = 30, window_minutes = 10,
         burst_chapters = 6, burst_seconds = 20 where id;
  perform pg_temp.reset_reads();
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) structure + privileges -------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 four tables, RLS on; chapters / settings / flags closed to the app; reading log: select only, one admin policy',
    (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.helm_manual_settings'::regclass, 'public.manual_chapters'::regclass,
       'public.manual_reads'::regclass, 'public.hq_manual_flags'::regclass))
    and not has_table_privilege('authenticated', 'public.manual_chapters', 'select') and not has_table_privilege('anon', 'public.manual_chapters', 'select')
    and not has_table_privilege('authenticated', 'public.helm_manual_settings', 'select') and not has_table_privilege('authenticated', 'public.hq_manual_flags', 'select')
    and has_table_privilege('authenticated', 'public.manual_reads', 'select') and not has_table_privilege('authenticated', 'public.manual_reads', 'insert,update,delete')
    and not has_table_privilege('anon', 'public.manual_reads', 'select')
    and (select count(*) from pg_policies where tablename = 'manual_reads') = 1
    and not exists (select 1 from pg_policies where tablename in ('manual_chapters', 'helm_manual_settings', 'hq_manual_flags')));
  perform pg_temp.res('02 the switch is OFF by default (fresh column default) and one row; 13 chapters, 6 in the trial manual',
    (select column_default from information_schema.columns where table_name = 'helm_manual_settings' and column_name = 'enabled') = 'false'
    and (select count(*) from public.helm_manual_settings) = 1
    and (select count(*) from public.manual_chapters) = 13 and (select count(*) from public.manual_chapters where in_trial) = 6);
  perform pg_temp.res('03 helpers server only; 5 calls for signed-in people; nothing for anon',
    not has_function_privilege('authenticated', 'public._r467_visible(text,uuid,text,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r467_chapter_put(text,text,integer,text[],text[],boolean,boolean,integer,text)', 'execute')
    and not has_function_privilege('authenticated', 'public._r467_hq_state()', 'execute')
    and has_function_privilege('authenticated', 'public.manual_status()', 'execute') and has_function_privilege('authenticated', 'public.manual_chapter(text)', 'execute')
    and has_function_privilege('authenticated', 'public.manual_read_log(integer,integer)', 'execute')
    and has_function_privilege('authenticated', 'public.hq_manual_admin()', 'execute') and has_function_privilege('authenticated', 'public.hq_manual_set(boolean,text[])', 'execute')
    and not has_function_privilege('anon', 'public.manual_status()', 'execute') and not has_function_privilege('anon', 'public.manual_chapter(text)', 'execute')
    and not has_function_privilege('anon', 'public.hq_manual_set(boolean,text[])', 'execute'));
  perform pg_temp.res('04 no chapter holds a script, handler, iframe or remote script URL; all ASCII',
    not exists (select 1 from public.manual_chapters where body_html ~* '<script|<style|<iframe|javascript:|\son[a-z]+=' or body_html ~ '[^\x01-\x7f]'));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) switch OFF: nobody; preview studios only; ON: everyone -------------------------------------------------------------------
do $$ declare e text; r jsonb; begin
  perform pg_temp.res('05 OFF: status says off for admin and sales (no list)', pg_temp.keys('a_admin@a.test') = 'OFF' and pg_temp.keys('a_staff@a.test') = 'OFF');
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try($q$ select public.manual_chapter('start') $q$);
  perform pg_temp.su();
  perform pg_temp.res('06 OFF: a chapter is refused (manual_off) and nothing is logged', e like 'P0001%not available%' and pg_temp.reads('a_admin@a.test') = 0, e);
  -- HQ Owner: preview for studio A only (by its link name); an unknown link is reported
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_manual_set(false, array['r284-studio-a', 'no-such-studio']);
  perform pg_temp.su();
  perform pg_temp.res('07 HQ preview: studio A only; the unknown link is reported; still OFF',
    not (r ->> 'enabled')::boolean and jsonb_array_length(r -> 'preview') = 1 and r -> 'preview' -> 0 ->> 'slug' = 'r284-studio-a'
    and r -> 'unknown_slugs' = '["no-such-studio"]'::jsonb, r::text);
  perform pg_temp.login('a_admin@a.test'); r := public.manual_status(); perform pg_temp.su();
  perform pg_temp.res('08 preview: studio A reads (marked preview), studio B still off',
    (r ->> 'enabled')::boolean and (r ->> 'preview')::boolean and pg_temp.keys('b_admin@b.test') = 'OFF', r::text);
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_manual_set(true, null);
  perform pg_temp.su();
  perform pg_temp.res('09 ON: every studio; the preview list kept (null = keep); audited',
    (r ->> 'enabled')::boolean and jsonb_array_length(r -> 'preview') = 1 and pg_temp.keys('b_admin@b.test') <> 'OFF'
    and exists (select 1 from public.audit_log where action = 'hq.manual.switch' and changed -> 'enabled' = '[false, true]'::jsonb), r::text);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) role scoping (from the studio's own matrix) -------------------------------------------------------------------------------
do $$ declare k text; begin
  perform pg_temp.res('10 admin reads all 13 chapters in order',
    pg_temp.keys('a_admin@a.test') = 'start,daily,where,leads,quotes,planning,resources,eventday,money,crew,settings,admin,faq', pg_temp.keys('a_admin@a.test'));
  perform pg_temp.res('11 sales (leads + crm): start, daily, where, leads, faq - no quotes / money / settings / admin / crew',
    pg_temp.keys('a_staff@a.test') = 'start,daily,where,leads,faq', pg_temp.keys('a_staff@a.test'));
  k := pg_temp.keys('r284plan@a.test');
  perform pg_temp.res('12 planner (default matrix): the event chapters + money, no Settings / admin / crew',
    k = 'start,daily,where,leads,quotes,planning,resources,eventday,money,faq', k);
  -- the studio switches Finance on for sales: the money chapter follows the matrix at once
  insert into public.role_access(org_id, role, area, can_view, can_edit) values (pg_temp.get('A')::uuid, 'sales', 'finance', true, false)
    on conflict (org_id, role, area) do update set can_view = true;
  perform pg_temp.res('13 the matrix decides: Finance on for sales -> the money chapter appears',
    pg_temp.keys('a_staff@a.test') = 'start,daily,where,leads,money,faq', pg_temp.keys('a_staff@a.test'));
  update public.role_access set can_view = false where org_id = pg_temp.get('A')::uuid and role = 'sales' and area = 'finance';
  perform pg_temp.res('14 no-access fallback role / no role / unknown role / unknown chapter: never visible; worker = crew',
    not public._r467_visible('start', pg_temp.get('A')::uuid, 'client', false) and not public._r467_visible('start', pg_temp.get('A')::uuid, null, false)
    and not public._r467_visible('start', pg_temp.get('A')::uuid, 'designer', false) and not public._r467_visible('start', pg_temp.get('A')::uuid, 'nobody', false)
    and not public._r467_visible('nope', pg_temp.get('A')::uuid, 'admin', false) and not public._r467_visible('start', null, 'admin', false)
    and public._r467_visible('crew', pg_temp.get('A')::uuid, 'worker', false) and public._r467_visible('crew', pg_temp.get('A')::uuid, 'crew', false)
    and not public._r467_visible('crew', pg_temp.get('A')::uuid, 'sales', false) and not public._r467_visible('admin', pg_temp.get('A')::uuid, 'manager', false));
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) one chapter: watermark baked in, logged; hidden chapter logged + not_for_you ---------------------------------------------
do $$ declare r jsonb; h text; n0 int; begin
  perform pg_temp.reset_reads();
  r := pg_temp.open('a_admin@a.test', 'leads'); h := r ->> 'html';
  perform pg_temp.res('15 chapter: title + HTML; the reader name (escaped), studio, time and ref are baked in between the paragraphs',
    (r ->> 'ok')::boolean and r ->> 'title' = 'Leads and clients'
    and h like '<div class="mw-body" data-wm="Asha &lt;b&gt;Admin&lt;/b&gt; | Studio A | %'
    and (length(h) - length(replace(h, 'class="mwm" aria-hidden="true"', ''))) / length('class="mwm" aria-hidden="true"') >= 5
    and position('<b>Admin</b>' in h) = 0 and h like '%| ref ' || (r -> 'viewer' ->> 'ref') || '%' and h !~* '<script', left(h, 300));
  perform pg_temp.res('16 one ok row in the log: studio A, the reader, the chapter, role, paid; ref = the row id',
    (select count(*) from public.manual_reads where org_id = pg_temp.get('A')::uuid and user_id = pg_temp.uid('a_admin@a.test') and chapter = 'leads'
       and outcome = 'ok' and role = 'admin' and not trial and left(id::text, 8) = r -> 'viewer' ->> 'ref') = 1);
  r := pg_temp.open('a_staff@a.test', 'money');
  perform pg_temp.res('17 sales asks for the money chapter: not_for_you (no text), logged as hidden',
    not (r ->> 'ok')::boolean and r ->> 'reason' = 'not_for_you' and r ->> 'html' is null
    and exists (select 1 from public.manual_reads where user_id = pg_temp.uid('a_staff@a.test') and chapter = 'money' and outcome = 'hidden'), r::text);
  perform pg_temp.login('a_staff@a.test');
  perform pg_temp.res('18 a bad chapter name is refused (22023)', pg_temp.try($q$ select public.manual_chapter('../etc') $q$) like '22023%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) free trial = short manual; paid = full; ended never-paid trial = short ---------------------------------------------------
do $$ declare r jsonb; b uuid := pg_temp.get('B')::uuid; begin
  insert into public.studio_subscriptions(org_id, status, trial_ends_at) values (b, 'trial', current_date + 5)
    on conflict (org_id) do update set status = 'trial';
  perform pg_temp.login('b_admin@b.test'); r := public.manual_status(); perform pg_temp.su();
  perform pg_temp.res('19 trial studio admin: the short manual (6 chapters), says trial, full_count 13',
    pg_temp.keys('b_admin@b.test') = 'start,daily,where,leads,quotes,faq' and (r ->> 'trial')::boolean and (r ->> 'full_count')::int = 13, r::text);
  r := pg_temp.open('b_admin@b.test', 'money');
  perform pg_temp.res('20 trial: a full-manual chapter is not_for_you with the choose-a-plan words, logged as hidden (trial)',
    r ->> 'reason' = 'not_for_you' and r ->> 'message' like '%chooses a plan%'
    and exists (select 1 from public.manual_reads where org_id = b and chapter = 'money' and outcome = 'hidden' and trial), r::text);
  update public.studio_subscriptions set status = 'active' where org_id = b;
  perform pg_temp.res('21 paid: the full manual', (select count(*) from regexp_split_to_table(pg_temp.keys('b_admin@b.test'), ',')) = 13);
  update public.studio_subscriptions set status = 'past_due' where org_id = b;
  insert into public.trial_grants(org_id, email_hash) select b, md5('r284b') where not exists (select 1 from public.trial_grants where org_id = b);
  perform pg_temp.res('22 an ended, never-paid trial: still the short manual', public._r467_trial(b));
  update public.studio_subscriptions set status = 'active' where org_id = b;
  perform pg_temp.res('23 the sample master studio is never a trial reader', not public._r467_trial((select id from public.organizations where is_sample_master limit 1)));
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) rate limit + fast-reading flag ------------------------------------------------------------------------------------------
do $$ declare r jsonb; i int; ok_all boolean := true; begin
  perform pg_temp.reset_reads();
  update public.helm_manual_settings set open_limit = 5, window_minutes = 10, burst_chapters = 50, burst_seconds = 20 where id;
  for i in 1..5 loop r := pg_temp.open('a_admin@a.test', (array['start', 'daily', 'where', 'leads', 'faq'])[i]); ok_all := ok_all and (r ->> 'ok')::boolean; end loop;
  perform pg_temp.res('24 below the limit every chapter opens (normal reading never blocked)', ok_all);
  r := pg_temp.open('a_admin@a.test', 'start');
  perform pg_temp.res('25 over the limit: rate_limited + wait time + a plain message; one limited row; one HQ limit flag',
    not (r ->> 'ok')::boolean and r ->> 'reason' = 'rate_limited' and (r ->> 'retry_after')::int between 1 and 600 and r ->> 'html' is null
    and (select count(*) from public.manual_reads where outcome = 'limited') = 1
    and (select count(*) from public.hq_manual_flags where kind = 'limit' and user_id = pg_temp.uid('a_admin@a.test')) = 1, r::text);
  r := pg_temp.open('a_admin@a.test', 'start'); r := pg_temp.open('a_admin@a.test', 'daily');
  perform pg_temp.res('26 more tries: still one limited row (per minute) and one flag (per hour)',
    (select count(*) from public.manual_reads where outcome = 'limited') = 1 and (select count(*) from public.hq_manual_flags) = 1);
  perform pg_temp.res('27 another person is not limited by it', (pg_temp.open('r284plan@a.test', 'start') ->> 'ok')::boolean);
  update public.manual_reads set opened_at = opened_at - interval '11 minutes' where user_id = pg_temp.uid('a_admin@a.test');
  perform pg_temp.res('28 after the window the reader carries on', (pg_temp.open('a_admin@a.test', 'start') ->> 'ok')::boolean);
  -- fast reading: 3 different chapters within 20 seconds -> one burst flag (never blocks)
  perform pg_temp.reset_reads();
  update public.helm_manual_settings set open_limit = 30, burst_chapters = 3 where id;
  ok_all := true;
  foreach r in array array[pg_temp.open('a_staff@a.test', 'start'), pg_temp.open('a_staff@a.test', 'daily'), pg_temp.open('a_staff@a.test', 'where'),
                           pg_temp.open('a_staff@a.test', 'leads')] loop ok_all := ok_all and (r ->> 'ok')::boolean; end loop;
  perform pg_temp.res('29 fast reading: all chapters still open; ONE burst flag for HQ (studio, person, how many)',
    ok_all and (select count(*) from public.hq_manual_flags where kind = 'burst') = 1
    and exists (select 1 from public.hq_manual_flags where kind = 'burst' and org_id = pg_temp.get('A')::uuid and user_id = pg_temp.uid('a_staff@a.test')
                  and (detail ->> 'chapters')::int >= 3));
  perform pg_temp.res('30 the same chapter again and again is not fast reading', (select count(distinct chapter) from public.manual_reads) = 4);
  update public.helm_manual_settings set burst_chapters = 6 where id;
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 7) the reading log: studio admin, own studio only ---------------------------------------------------------------------------
do $$ declare r jsonb; n int; e text; begin
  perform pg_temp.reset_reads();
  r := pg_temp.open('a_staff@a.test', 'start'); r := pg_temp.open('b_admin@b.test', 'start'); r := pg_temp.open('a_admin@a.test', 'daily');
  perform pg_temp.login('a_admin@a.test'); select count(*) into n from public.manual_reads; r := public.manual_read_log(50, 0); perform pg_temp.su();
  perform pg_temp.res('31 studio A admin: table + call show the 2 studio A rows only (names, titles)',
    n = 2 and (r ->> 'total')::int = 2 and jsonb_array_length(r -> 'rows') = 2
    and not exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'person' like 'b_%')
    and exists (select 1 from jsonb_array_elements(r -> 'rows') x where x ->> 'title' = 'Your day in Helm'), r::text);
  perform pg_temp.login('b_admin@b.test'); select count(*) into n from public.manual_reads; perform pg_temp.su();
  perform pg_temp.res('32 studio B admin: only the one studio B row', n = 1);
  perform pg_temp.login('a_staff@a.test'); select count(*) into n from public.manual_reads;
  e := pg_temp.try($q$ select public.manual_read_log(10, 0) $q$);
  perform pg_temp.res('33 sales (not admin): no rows in the table, the call refused', n = 0 and e like '42501%', e);
  e := pg_temp.try($q$ insert into public.manual_reads(org_id, user_id, chapter, outcome) values (public.current_org_id(), auth.uid(), 'x', 'ok') $q$);
  perform pg_temp.res('34 nobody writes the log by hand', e like '42501%', e);
  perform pg_temp.su();
  perform pg_temp.as_anon();
  perform pg_temp.res('35 anon: status / chapter / log refused',
    pg_temp.try($q$ select public.manual_status() $q$) like '42501%' and pg_temp.try($q$ select public.manual_chapter('start') $q$) like '42501%'
    and pg_temp.try($q$ select count(*) from public.manual_reads $q$) like '42501%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 8) HQ ----------------------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; e text; begin
  r := pg_temp.open('a_staff@a.test', 'leads');
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_manual_admin();
  perform pg_temp.su();
  perform pg_temp.res('36 HQ Owner: switch, limits, preview, counts, recent openings (studio + person + chapter), no chapter text; one hq.view row',
    (r ->> 'enabled')::boolean and (r ->> 'open_limit')::int = 30 and (r ->> 'chapters')::int = 13
    and exists (select 1 from jsonb_array_elements(r -> 'recent') x where x ->> 'studio' = 'Studio A' and x ->> 'chapter' = 'leads')
    and position('<p>' in r::text) = 0 and exists (select 1 from public.audit_log where action = 'hq.view' and entity = 'hq_manual'), left(r::text, 400));
  perform pg_temp.hq('admin@helm.events', 3600);
  e := pg_temp.try($q$ select public.hq_manual_set(false, null) $q$);
  perform pg_temp.su();
  perform pg_temp.res('37 switching needs a fresh two-step code (HQ_REAUTH); nothing changed', e like '42501%HQ_REAUTH%' and (select enabled from public.helm_manual_settings), e);
  perform pg_temp.hq('r284sales@helm.events');
  e := pg_temp.try($q$ select public.hq_manual_admin() $q$) || ' / ' || pg_temp.try($q$ select public.hq_manual_set(false, null) $q$);
  perform pg_temp.su();
  perform pg_temp.res('38 HQ Sales: no settings permission - read and switch refused', e like '42501%HQ_ROLE% / 42501%HQ_ROLE%', e);
  perform pg_temp.hq('r284view@helm.events');
  e := pg_temp.try($q$ select public.hq_manual_admin() $q$);
  perform pg_temp.su();
  perform pg_temp.res('39 HQ Viewer refused', e like '42501%', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try($q$ select public.hq_manual_admin() $q$) || ' / ' || pg_temp.try($q$ select public.hq_manual_set(false, null) $q$)
       || ' / ' || pg_temp.try($q$ select count(*) from public.hq_manual_flags $q$) || ' / ' || pg_temp.try($q$ select count(*) from public.manual_chapters $q$);
  perform pg_temp.su();
  perform pg_temp.res('40 a studio admin: HQ calls refused, flags + chapter text tables closed', e like '42501% / 42501% / 42501% / 42501%', e);
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_manual_set(false, array[]::text[]);
  perform pg_temp.su();
  perform pg_temp.res('41 HQ turns it OFF again (empty preview list): every studio off at once',
    not (r ->> 'enabled')::boolean and jsonb_array_length(r -> 'preview') = 0 and pg_temp.keys('a_admin@a.test') = 'OFF' and pg_temp.keys('b_admin@b.test') = 'OFF', r::text);
exception when others then perform pg_temp.su(); insert into _rs values ('8x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 9) revisions, retention, re-run ---------------------------------------------------------------------------------------------
do $$ declare t0 text; begin
  perform pg_temp.su();
  t0 := (select body_html from public.manual_chapters where key = 'faq');
  perform public._r467_chapter_put('faq', 'X', 1, null, null, false, true, 1, '<p>older</p>');
  perform pg_temp.res('42 the same revision never replaces the text', (select body_html from public.manual_chapters where key = 'faq') = t0);
  perform public._r467_chapter_put('faq', 'Questions people ask', 200, null, null, false, true, 2, '<p>newer</p>');
  perform pg_temp.res('43 a higher revision does; a lower one after it does not',
    (select body_html from public.manual_chapters where key = 'faq') = '<p>newer</p>'
    and public._r467_chapter_put('faq', 'Y', 1, null, null, false, true, 1, '<p>old</p>') = 'faq'
    and (select rev from public.manual_chapters where key = 'faq') = 2 and (select body_html from public.manual_chapters where key = 'faq') = '<p>newer</p>');
  perform pg_temp.res('44 trial retention: the reading log is purged with a trial studio, the HQ flags are kept',
    'manual_reads' = any (public._tr184_purge_tables()) and 'hq_manual_flags' = any (public._tr184_keep_tables())
    and (select count(*) from unnest(public._tr184_purge_tables()) x where x = 'manual_reads') = 1);
  perform pg_temp.res('45 applied twice: one policy, one switch row, 13 chapters, marker 467',
    (select count(*) from pg_policies where tablename = 'manual_reads') = 1 and (select count(*) from public.helm_manual_settings) = 1
    and (select count(*) from public.manual_chapters) = 13 and exists (select 1 from public.helm_schema_markers where num = 467));
exception when others then perform pg_temp.su(); insert into _rs values ('9x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R284-MANUAL-0467: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R284-MANUAL-0467: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
