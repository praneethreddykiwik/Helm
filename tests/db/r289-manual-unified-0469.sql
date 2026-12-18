-- r289-manual-unified-0469.sql -- R289: ONE manual - the full v6 manual inside the per-role manual (0467) with every protection.
-- Proves: 55 v6 chapters loaded (50 of 0469 + 5 of 0487) (part, areas, admin only), the 13 0467 chapters kept byte-identical but hidden by edition; the free
-- trial short manual = exactly the 7 agreed chapters; role scoping from the studio matrix (sales / planner / admin-only chapters);
-- a chapter opens with the server watermark and pictures only as the figure token (no img anywhere); the limit still applies through
-- the wrapper; device / network marks are hashes only (no raw address or device id stored), shared_login flag after a 3rd device or a
-- 3rd network within 60 minutes (one per hour, never a lock-out, HQ list); no header = no mark, no flag; anon refused; kept bodies
-- server only; trial purge list; edition switch back to r284; re-paste of 0467 then 0469 re-wraps; applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
select md5(string_agg(key || '|' || title || '|' || rev || '|' || body_html, '#' order by key)) as r284_md5 from public.manual_chapters where edition = 'r284' \gset
\ir ../../supabase/migrations/0469_r289_manual_unified.sql
\ir ../../supabase/migrations/0469_r289_manual_unified.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
insert into _kv values ('r284_md5', :'r284_md5');

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false);
  perform set_config('request.headers', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_headers jsonb default null) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', coalesce(p_headers, '{}'::jsonb)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.hq(p_email text) returns void language plpgsql as $$
declare u uuid; t double precision := extract(epoch from now()); amr jsonb; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email; perform auth.login_as(u);
  amr := jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', floor(t - 10)), jsonb_build_object('method', 'password', 'timestamp', floor(t - 3600)));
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
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.keys(p_email text) returns text language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_email); r := public.manual_status(); perform pg_temp.su();
  if not coalesce((r ->> 'enabled')::boolean, false) then return 'OFF'; end if;
  return (select string_agg(x ->> 'key', ',' order by o) from jsonb_array_elements(r -> 'chapters') with ordinality as t(x, o));
end $$;
create or replace function pg_temp.open(p_email text, p_key text, p_dev text default null, p_ip text default null) returns jsonb language plpgsql as $$
declare r jsonb; h jsonb := '{}'::jsonb; begin
  if p_dev is not null then h := h || jsonb_build_object('x-helm-device', p_dev); end if;
  if p_ip is not null then h := h || jsonb_build_object('cf-connecting-ip', p_ip); end if;
  perform pg_temp.login(p_email, h); r := public.manual_chapter(p_key); perform pg_temp.su(); return r;
end $$;
create or replace function pg_temp.reset_reads() returns void language sql as $$
  delete from public.manual_reads; delete from public.hq_manual_flags; delete from public.manual_read_prints $$;

-- ---- setup: switch ON, studio A sales = leads + crm, a planner in A (default matrix), HQ Owner ----------------------------------------
do $$ declare a uuid; b uuid; begin
  perform pg_temp.su();
  select org_id into a from public.profiles where email = 'a_admin@a.test';
  select org_id into b from public.profiles where email = 'b_admin@b.test';
  insert into _kv values ('A', a::text), ('B', b::text);
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  if pg_temp.uid('admin@helm.events') is null then perform auth.seed_user('admin@helm.events'); end if;
  update public.organizations set name = 'Studio A' where id = a;
  update public.role_access set can_view = false, can_edit = false where org_id = a and role = 'sales';
  insert into public.role_access(org_id, role, area, can_view, can_edit) values (a, 'sales', 'leads', true, true), (a, 'sales', 'crm', true, false)
    on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
  if pg_temp.uid('r289plan@a.test') is null then perform auth.seed_user('r289plan@a.test'); end if;
  insert into public.profiles(id, email, role, org_id, full_name) values (pg_temp.uid('r289plan@a.test'), 'r289plan@a.test', 'planner', a, 'Pat Planner')
    on conflict (id) do update set role = 'planner', org_id = a;
  insert into public.role_access(org_id, role, area, can_view, can_edit)
    select a, d.role, d.area, d.can_view, d.can_edit from public._a49_default_matrix() d where d.role = 'planner'
  on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
  insert into public.studio_subscriptions(org_id, status) values (a, 'active') on conflict (org_id) do update set status = 'active';
  insert into public.studio_subscriptions(org_id, status) values (b, 'active') on conflict (org_id) do update set status = 'active';
  update public.helm_manual_settings set enabled = true, preview_orgs = array[]::uuid[], open_limit = 30, window_minutes = 10,
         burst_chapters = 6, burst_seconds = 20, edition = 'v6' where id;
  perform pg_temp.reset_reads();
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) chapters loaded, 0467 chapters kept, pictures only as tokens -------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 55 v6 chapters, every one with a part; 5 admin-only; keys never a 0467 key',
    (select count(*) from public.manual_chapters where edition = 'v6') = 55
    and not exists (select 1 from public.manual_chapters where edition = 'v6' and (part is null or part = ''))
    and (select count(*) from public.manual_chapters where edition = 'v6' and admin_only) = 5
    and not exists (select 1 from public.manual_chapters where edition = 'v6'
                     and key = any (array['start', 'daily', 'where', 'leads', 'quotes', 'planning', 'resources', 'eventday', 'money', 'crew', 'settings', 'admin', 'faq'])));
  perform pg_temp.res('02 the 13 0467 chapters are kept byte-identical (edition r284), hidden by the settings edition v6',
    (select count(*) from public.manual_chapters where edition = 'r284') = 13
    and (select md5(string_agg(key || '|' || title || '|' || rev || '|' || body_html, '#' order by key)) from public.manual_chapters where edition = 'r284') = pg_temp.get('r284_md5')
    and (select edition from public.helm_manual_settings where id) = 'v6');
  perform pg_temp.res('03 the trial short manual = exactly the 7 agreed chapters',
    (select string_agg(key, ',' order by sort) from public.manual_chapters where edition = 'v6' and in_trial) = 'intro,trial,around,dashboard,leads-crm,quote,help-faq');
  perform pg_temp.res('04 no img / script / style / handler anywhere; pictures only as the figure token with a safe name; ASCII',
    not exists (select 1 from public.manual_chapters where body_html ~* '<img|<script|<style|<iframe|javascript:|\son[a-z]+=|\sstyle=' or body_html ~ '[^\x01-\x7f]')
    and (select count(*) from public.manual_chapters c, regexp_matches(c.body_html, '<figure class="mshot" data-shot="([a-z0-9][a-z0-9-]{0,59})"', 'g') m where c.edition = 'v6') >= 25
    and not exists (select 1 from public.manual_chapters c where c.edition = 'v6'
                     and (length(c.body_html) - length(replace(c.body_html, '<figure', ''))) / 7
                      <> (select count(*) from regexp_matches(c.body_html, '<figure class="mshot" data-shot="[a-z0-9][a-z0-9-]{0,59}" data-alt="[^"<>]*">', 'g'))));
  perform pg_temp.res('05 chapter links point at chapter keys (renamed eventday -> event-day etc.)',
    not exists (select 1 from public.manual_chapters c, regexp_matches(c.body_html, 'href="#([a-z0-9_-]+)"', 'g') m
                 where c.edition = 'v6' and not exists (select 1 from public.manual_chapters x where x.key = m[1] and x.edition = 'v6'))
    and exists (select 1 from public.manual_chapters where edition = 'v6' and body_html like '%href="#event-day"%'));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) who reads what ----------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; k text; n int; begin
  perform pg_temp.login('a_admin@a.test'); r := public.manual_status(); perform pg_temp.su();
  perform pg_temp.res('06 admin: all 55 v6 chapters in order, each with its part, full_count 55, no 0467 chapter',
    jsonb_array_length(r -> 'chapters') = 55 and r -> 'chapters' -> 0 ->> 'key' = 'intro' and r -> 'chapters' -> 0 ->> 'part' = 'Start here'
    and r -> 'chapters' -> 54 ->> 'key' = 'help-faq' and (r ->> 'full_count')::int = 55 and r ->> 'marker' = 'r289-0469'
    and not exists (select 1 from jsonb_array_elements(r -> 'chapters') x where x ->> 'part' is null), left(r::text, 300));
  k := pg_temp.keys('a_staff@a.test');
  select count(*) into n from public.manual_chapters where edition = 'v6' and not admin_only and (areas = '{}' or areas && array['leads', 'crm']);
  perform pg_temp.res('07 sales (leads + crm): only open + leads chapters - no quote / money / settings / admin-only',
    (select count(*) from regexp_split_to_table(k, ',')) = n and k like '%leads-crm%' and k like '%enquiry-form%'
    and k not like '%,quote,%' and k not like '%budget%' and k not like '%billing%' and k not like '%control%' and k not like '%signup-flow%', k);
  k := pg_temp.keys('r289plan@a.test');
  perform pg_temp.res('08 planner (default matrix): quotes + planning, no admin-only chapter',
    k like '%,quote,%' and k like '%builder%' and k not like '%billing%' and k not like '%team-members%' and k not like '%signup-flow%', k);
  r := pg_temp.open('r289plan@a.test', 'billing');
  perform pg_temp.res('09 planner opens an admin-only chapter: not_for_you, logged hidden', r ->> 'reason' = 'not_for_you'
    and exists (select 1 from public.manual_reads where user_id = pg_temp.uid('r289plan@a.test') and chapter = 'billing' and outcome = 'hidden'), r::text);
  r := pg_temp.open('a_admin@a.test', 'start');
  perform pg_temp.res('10 a 0467 chapter is not shown any more (kept in the table)', r ->> 'reason' = 'not_for_you'
    and exists (select 1 from public.manual_chapters where key = 'start'), r::text);
  -- free trial: studio B
  update public.studio_subscriptions set status = 'trial', trial_ends_at = current_date + 5 where org_id = pg_temp.get('B')::uuid;
  perform pg_temp.login('b_admin@b.test'); r := public.manual_status(); perform pg_temp.su();
  perform pg_temp.res('11 trial studio: exactly the 7 short-manual chapters, full_count 55',
    pg_temp.keys('b_admin@b.test') = 'intro,trial,around,dashboard,leads-crm,quote,help-faq' and (r ->> 'trial')::boolean and (r ->> 'full_count')::int = 55, r::text);
  r := pg_temp.open('b_admin@b.test', 'budget');
  perform pg_temp.res('12 trial: a full-manual chapter -> not_for_you with the choose-a-plan words', r ->> 'message' like '%chooses a plan%', r::text);
  update public.studio_subscriptions set status = 'active' where org_id = pg_temp.get('B')::uuid;
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) one chapter: watermark + picture token ------------------------------------------------------------------------------------
do $$ declare r jsonb; h text; begin
  perform pg_temp.reset_reads();
  r := pg_temp.open('a_admin@a.test', 'quote'); h := r ->> 'html';
  perform pg_temp.res('13 a v6 chapter: title, the server watermark (studio, ref = the log row) and picture tokens - never an img',
    (r ->> 'ok')::boolean and r ->> 'title' = 'Quotes & the quote flow' and h like '<div class="mw-body" data-wm="% | Studio A | %'
    and h like '%| ref ' || (r -> 'viewer' ->> 'ref') || '%' and h like '%<figure class="mshot" data-shot="m-flow"%' and h !~* '<img|<script'
    and exists (select 1 from public.manual_reads where chapter = 'quote' and outcome = 'ok' and left(id::text, 8) = r -> 'viewer' ->> 'ref'), left(h, 200));
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) device / network marks, shared_login --------------------------------------------------------------------------------------
do $$ declare r jsonb; d1 text := 'devAAAAAAAAAAAAAAAAAAAA1'; d2 text := 'devBBBBBBBBBBBBBBBBBBBB2'; d3 text := 'devCCCCCCCCCCCCCCCCCCCC3'; ok_all boolean := true; begin
  perform pg_temp.reset_reads();
  r := pg_temp.open('a_admin@a.test', 'intro', d1, '203.0.113.7');
  perform pg_temp.res('14 one mark per opening: 64-hex hashes only - no raw address or device id stored; ref = the read row',
    (select count(*) from public.manual_read_prints) = 1
    and exists (select 1 from public.manual_read_prints p where p.device_hash ~ '^[0-9a-f]{64}$' and p.net_hash ~ '^[0-9a-f]{64}$'
                  and p.ref = r -> 'viewer' ->> 'ref' and p.user_id = pg_temp.uid('a_admin@a.test'))
    and not exists (select 1 from public.manual_read_prints p where p::text like '%203.0.113%' or p::text like '%devAAAA%'));
  r := pg_temp.open('a_admin@a.test', 'around', d2, '203.0.113.7');
  r := pg_temp.open('a_admin@a.test', 'dashboard', d2, '203.0.113.7');
  perform pg_temp.res('15 two devices on one network: no flag', not exists (select 1 from public.hq_manual_flags where kind = 'shared_login'));
  r := pg_temp.open('a_admin@a.test', 'quote', d3, '203.0.113.7'); ok_all := (r ->> 'ok')::boolean;
  perform pg_temp.res('16 a 3rd device within 60 minutes: ONE shared_login flag for HQ (devices 3) - the chapter still opens',
    ok_all and (select count(*) from public.hq_manual_flags where kind = 'shared_login' and user_id = pg_temp.uid('a_admin@a.test')
                  and (detail ->> 'devices')::int = 3 and org_id = pg_temp.get('A')::uuid) = 1, r::text);
  r := pg_temp.open('a_admin@a.test', 'client', 'devDDDDDDDDDDDDDDDDDDDD4', '198.51.100.9');
  perform pg_temp.res('17 more devices in the same hour: still one flag, never locked out',
    (r ->> 'ok')::boolean and (select count(*) from public.hq_manual_flags where kind = 'shared_login') = 1);
  -- 3 networks, one device (another person)
  r := pg_temp.open('r289plan@a.test', 'intro', d1, '192.0.2.1'); r := pg_temp.open('r289plan@a.test', 'around', d1, '192.0.2.2');
  perform pg_temp.res('18 two networks: no flag for the planner', not exists (select 1 from public.hq_manual_flags where user_id = pg_temp.uid('r289plan@a.test')));
  r := pg_temp.open('r289plan@a.test', 'quote', d1, '198.51.100.20');
  perform pg_temp.res('19 a 3rd network: one shared_login flag (networks 3)', (r ->> 'ok')::boolean
    and exists (select 1 from public.hq_manual_flags where kind = 'shared_login' and user_id = pg_temp.uid('r289plan@a.test') and (detail ->> 'networks')::int = 3));
  update public.manual_read_prints set opened_at = opened_at - interval '61 minutes' where user_id = pg_temp.uid('r289plan@a.test');
  delete from public.hq_manual_flags where user_id = pg_temp.uid('r289plan@a.test');
  r := pg_temp.open('r289plan@a.test', 'builder', d1, '198.51.100.21');
  perform pg_temp.res('20 older than 60 minutes does not count', not exists (select 1 from public.hq_manual_flags where user_id = pg_temp.uid('r289plan@a.test')));
  r := pg_temp.open('a_staff@a.test', 'intro'); r := pg_temp.open('a_staff@a.test', 'around', 'bad id!'); r := pg_temp.open('a_staff@a.test', 'dashboard', 'short');
  perform pg_temp.res('21 no / bad device header and no address: marks with null hashes, no flag, chapters open',
    (r ->> 'ok')::boolean and (select count(*) from public.manual_read_prints where user_id = pg_temp.uid('a_staff@a.test') and device_hash is null and net_hash is null) = 3
    and not exists (select 1 from public.hq_manual_flags where user_id = pg_temp.uid('a_staff@a.test')));
  perform pg_temp.hq('admin@helm.events'); r := public.hq_manual_admin(); perform pg_temp.su();
  perform pg_temp.res('22 HQ Settings - User manual lists the shared_login flag (studio, person) - no bell notice',
    exists (select 1 from jsonb_array_elements(r -> 'flags') x where x ->> 'kind' = 'shared_login' and x ->> 'studio' = 'Studio A')
    and position('notifications' in pg_get_functiondef('public.manual_chapter(text)'::regprocedure)) = 0, left(r::text, 300));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) limit through the wrapper, anon, privileges ----------------------------------------------------------------------------
do $$ declare r jsonb; i int; e text; begin
  perform pg_temp.reset_reads();
  update public.helm_manual_settings set open_limit = 5 where id;
  for i in 1..5 loop r := pg_temp.open('a_admin@a.test', 'intro', 'devAAAAAAAAAAAAAAAAAAAA1', '203.0.113.7'); end loop;
  r := pg_temp.open('a_admin@a.test', 'intro', 'devAAAAAAAAAAAAAAAAAAAA1', '203.0.113.7');
  perform pg_temp.res('23 the 30 / 10 min limit still applies through the wrapper (here 5): rate_limited, no mark for the refused opening',
    r ->> 'reason' = 'rate_limited' and (select count(*) from public.manual_read_prints) = 5, r::text);
  update public.helm_manual_settings set open_limit = 30 where id;
  perform pg_temp.as_anon();
  e := pg_temp.try($q$ select public.manual_status() $q$) || ' / ' || pg_temp.try($q$ select public.manual_chapter('intro') $q$)
       || ' / ' || pg_temp.try($q$ select count(*) from public.manual_read_prints $q$);
  perform pg_temp.su();
  perform pg_temp.res('24 anon: status / chapter / marks refused', e like '42501% / 42501% / 42501%', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try($q$ select public.manual_chapter__pre0469('intro') $q$) || ' / ' || pg_temp.try($q$ select public.manual_status__pre0469() $q$)
       || ' / ' || pg_temp.try($q$ select count(*) from public.manual_read_prints $q$) || ' / ' || pg_temp.try($q$ select public._r469_device_hash() $q$);
  perform pg_temp.su();
  perform pg_temp.res('25 a studio admin: kept bodies, marks table and helpers refused', e like '42501% / 42501% / 42501% / 42501%', e);
  perform pg_temp.res('26 trial retention: the marks are purged with a trial studio (once)',
    (select count(*) from unnest(public._tr184_purge_tables()) x where x = 'manual_read_prints') = 1 and 'manual_reads' = any (public._tr184_purge_tables()));
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) going back, re-paste order, applied twice --------------------------------------------------------------------------------
do $$ begin
  update public.helm_manual_settings set edition = 'r284' where id;
  perform pg_temp.res('27 settings edition r284: the 0467 manual comes back as it was (13 chapters)',
    pg_temp.keys('a_admin@a.test') = 'start,daily,where,leads,quotes,planning,resources,eventday,money,crew,settings,admin,faq', pg_temp.keys('a_admin@a.test'));
  update public.helm_manual_settings set edition = 'v6' where id;
  perform pg_temp.res('28 applied twice: renamed once, one wrapper each, one shared_login check, 55 v6, marker 469',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
       and p.proname in ('manual_chapter', 'manual_status', '_r467_visible') and position('r289-0469' in p.prosrc) > 0) = 3
    and (select count(*) from pg_proc where proname like '%\_\_pre0469') = 3
    and (select count(*) from pg_constraint where conrelid = 'public.hq_manual_flags'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%kind%') = 1
    and (select count(*) from public.manual_chapters where edition = 'v6') = 55 and exists (select 1 from public.helm_schema_markers where num = 469));
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- a re-paste of 0467 (plain bodies back), then 0469 again: wrapped again, still 55 v6 shown
set client_min_messages = error;
\ir ../../supabase/migrations/0467_r284_role_manual.sql
\ir ../../supabase/migrations/0469_r289_manual_unified.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.res('29 0467 pasted again then 0469: wrapped again, the admin sees the 55 v6 chapters, kept 0467 text unchanged',
    position('r289-0469' in pg_get_functiondef('public.manual_chapter(text)'::regprocedure)) > 0
    and (select count(*) from regexp_split_to_table(pg_temp.keys('a_admin@a.test'), ',')) = 55
    and (select md5(string_agg(key || '|' || title || '|' || rev || '|' || body_html, '#' order by key)) from public.manual_chapters where edition = 'r284') = pg_temp.get('r284_md5'));
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R289-MANUAL-UNIFIED-0469: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R289-MANUAL-UNIFIED-0469: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
