-- r291-hq-manual-reads-0470.sql -- R291: HQ sees the full user-manual reading log (hq_manual_reads).
-- Proves: grants (signed-in only, anon refused); HQ Owner reads every studio newest first with total + rows (studio, link,
-- person, masked e-mail, role, chapter, chapter title, result, trial) and no chapter text; pages (limit / offset, limit clamped
-- to 500); filters studio (name or link), person (name or e-mail), result (ok / limited / hidden, unknown refused), last N days;
-- one hq.view audit row per call; HQ Sales / Viewer, a studio admin and anon refused; nothing written to the reading log;
-- applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0470_r291_hq_manual_reads.sql
\ir ../../supabase/migrations/0470_r291_hq_manual_reads.sql
set client_min_messages = warning;
begin;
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
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- one call as the HQ Owner
create or replace function pg_temp.q(p_limit int default 100, p_offset int default 0, p_studio text default null, p_person text default null,
                                     p_outcome text default null, p_days int default 30) returns jsonb language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.hq('admin@helm.events');
  r := public.hq_manual_reads(p_limit, p_offset, p_studio, p_person, p_outcome, p_days);
  perform pg_temp.su(); return r;
end $$;

-- ---- setup: HQ Owner / Sales / Viewer; studio A + B; 8 openings of known times -----------------------------------------------------
do $$ declare a uuid; b uuid; ua uuid; ub uuid; begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  insert into public.platform_admins(email, added_by, role) values ('r291sales@helm.events', 'test', 'sales'), ('r291view@helm.events', 'test', 'viewer')
    on conflict do nothing;
  update public.platform_admins set status = 'active', require_mfa = false where email in ('r291sales@helm.events', 'r291view@helm.events');
  perform pg_temp.mkuser(e) from unnest(array['admin@helm.events', 'r291sales@helm.events', 'r291view@helm.events']) e;
  select org_id into a from public.profiles where email = 'a_admin@a.test';
  select org_id into b from public.profiles where email = 'b_admin@b.test';
  update public.organizations set slug = 'r291-studio-a', name = 'Studio Alpha' where id = a;
  update public.organizations set slug = 'r291-studio-b', name = 'Studio Beta' where id = b;
  update public.profiles set full_name = 'Asha Admin' where email = 'a_admin@a.test';
  update public.profiles set full_name = 'Bala Boss' where email = 'b_admin@b.test';
  ua := pg_temp.uid('a_admin@a.test'); ub := pg_temp.uid('b_admin@b.test');
  delete from public.manual_reads;
  insert into public.manual_reads(org_id, user_id, chapter, role, trial, outcome, opened_at) values
    (a, ua, 'leads',   'admin', false, 'ok',      now() - interval '1 minute'),
    (a, ua, 'quote',   'admin', false, 'ok',      now() - interval '2 minutes'),
    (a, ua, 'money',   'admin', false, 'limited', now() - interval '3 minutes'),
    (b, ub, 'leads',   'admin', true,  'ok',      now() - interval '4 minutes'),
    (b, ub, 'admin',   'admin', true,  'hidden',  now() - interval '5 minutes'),
    (b, ub, 'faq',     'admin', true,  'ok',      now() - interval '2 days'),
    (a, ua, 'faq',     'admin', false, 'ok',      now() - interval '10 days'),
    (a, ua, 'leads',   'admin', false, 'ok',      now() - interval '60 days');
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) privileges ------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 signed-in people may call it (HQ role checked inside), anon may not; definer with an empty search path',
    has_function_privilege('authenticated', 'public.hq_manual_reads(integer,integer,text,text,text,integer)', 'execute')
    and not has_function_privilege('anon', 'public.hq_manual_reads(integer,integer,text,text,text,integer)', 'execute')
    and (select p.prosecdef and 'search_path=""' = any (p.proconfig) from pg_proc p
          where p.oid = 'public.hq_manual_reads(integer,integer,text,text,text,integer)'::regprocedure));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) HQ Owner reads -------------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; n0 bigint; a0 bigint; begin
  perform pg_temp.su(); n0 := (select count(*) from public.manual_reads);
  a0 := (select count(*) from public.audit_log where action = 'hq.view' and entity = 'hq_manual' and entity_id = 'reads');
  r := pg_temp.q();
  perform pg_temp.res('02 default = last 30 days, all studios, newest first: 7 of 8 rows',
    (r ->> 'total')::int = 7 and jsonb_array_length(r -> 'rows') = 7
    and (r -> 'rows' -> 0 ->> 'chapter') = 'leads' and (r -> 'rows' -> 0 ->> 'studio') = 'Studio Alpha'
    and (r -> 'rows' -> 6 ->> 'chapter') = 'faq' and (r -> 'rows' -> 6 ->> 'studio') = 'Studio Alpha', left(r::text, 500));
  perform pg_temp.res('03 a row carries studio, link, person, role, chapter, result, trial - the e-mail masked, no chapter text',
    (r -> 'rows' -> 3 ->> 'studio') = 'Studio Beta' and (r -> 'rows' -> 3 ->> 'slug') = 'r291-studio-b' and (r -> 'rows' -> 3 ->> 'person') = 'Bala Boss'
    and (r -> 'rows' -> 3 ->> 'role') = 'admin' and (r -> 'rows' -> 3 ->> 'outcome') = 'ok' and (r -> 'rows' -> 3 ->> 'trial')::boolean
    and coalesce(r -> 'rows' -> 3 ->> 'email', '') <> 'b_admin@b.test' and position('b_admin@b.test' in r::text) = 0
    and position('<p>' in r::text) = 0 and (r ->> 'marker') = 'r291-0470', left(r::text, 500));
  perform pg_temp.res('04 one hq.view audit row per call, nothing written to the reading log',
    (select count(*) from public.audit_log where action = 'hq.view' and entity = 'hq_manual' and entity_id = 'reads') = a0 + 1
    and (select count(*) from public.manual_reads) = n0);
  r := pg_temp.q(2, 0);
  perform pg_temp.res('05 pages: limit 2 = the 2 newest, total still 7', (r ->> 'total')::int = 7 and jsonb_array_length(r -> 'rows') = 2
    and (r -> 'rows' -> 1 ->> 'chapter') = 'quote', left(r::text, 300));
  r := pg_temp.q(2, 2);
  perform pg_temp.res('06 pages: offset 2 = the next 2', jsonb_array_length(r -> 'rows') = 2 and (r -> 'rows' -> 0 ->> 'chapter') = 'money'
    and (r -> 'rows' -> 1 ->> 'studio') = 'Studio Beta', left(r::text, 300));
  r := pg_temp.q(100000, -5);
  perform pg_temp.res('07 limit clamped to 500, a negative offset to 0', (r ->> 'limit')::int = 500 and (r ->> 'offset')::int = 0, left(r::text, 200));
  r := pg_temp.q(100, 0, 'beta');
  perform pg_temp.res('08 studio filter by name, any case, part of it', (r ->> 'total')::int = 3, left(r::text, 200));
  r := pg_temp.q(100, 0, 'R291-STUDIO-A');
  perform pg_temp.res('09 studio filter by link', (r ->> 'total')::int = 4, left(r::text, 200));
  r := pg_temp.q(100, 0, null, 'asha');
  perform pg_temp.res('10 person filter by name', (r ->> 'total')::int = 4, left(r::text, 200));
  r := pg_temp.q(100, 0, null, 'b_admin@b');
  perform pg_temp.res('11 person filter by e-mail', (r ->> 'total')::int = 3, left(r::text, 200));
  r := pg_temp.q(100, 0, null, null, 'limited');
  perform pg_temp.res('12 result filter: paused', (r ->> 'total')::int = 1 and (r -> 'rows' -> 0 ->> 'chapter') = 'money', left(r::text, 200));
  r := pg_temp.q(100, 0, null, null, 'hidden');
  perform pg_temp.res('13 result filter: not for their role', (r ->> 'total')::int = 1 and (r -> 'rows' -> 0 ->> 'studio') = 'Studio Beta', left(r::text, 200));
  r := pg_temp.q(100, 0, null, null, null, 7);
  perform pg_temp.res('14 last 7 days', (r ->> 'total')::int = 6, left(r::text, 200));
  r := pg_temp.q(100, 0, null, null, null, 90);
  perform pg_temp.res('15 last 90 days: all 8; days clamped to 1..366', (r ->> 'total')::int = 8 and (pg_temp.q(1, 0, null, null, null, 9999) ->> 'days')::int = 366, left(r::text, 200));
  r := pg_temp.q(100, 0, 'nobody-like-this');
  perform pg_temp.res('16 no match = total 0, empty list', (r ->> 'total')::int = 0 and jsonb_array_length(r -> 'rows') = 0, left(r::text, 200));
  r := pg_temp.q(100, 0, '%', '_');
  perform pg_temp.res('17 percent and underscore are plain text, not wildcards', (r ->> 'total')::int = 0, left(r::text, 200));
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) refused --------------------------------------------------------------------------------------------------------------------
do $$ declare e text; begin
  perform pg_temp.hq('admin@helm.events');
  e := pg_temp.try($q$ select public.hq_manual_reads(100, 0, null, null, 'deleted', 30) $q$);
  perform pg_temp.su();
  perform pg_temp.res('18 an unknown result filter is refused', e like '22023%', e);
  perform pg_temp.hq('r291sales@helm.events');
  e := pg_temp.try($q$ select public.hq_manual_reads() $q$);
  perform pg_temp.su();
  perform pg_temp.res('19 HQ Sales (no settings permission) refused', e like '42501%', e);
  perform pg_temp.hq('r291view@helm.events');
  e := pg_temp.try($q$ select public.hq_manual_reads() $q$);
  perform pg_temp.su();
  perform pg_temp.res('20 HQ Viewer refused', e like '42501%', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try($q$ select public.hq_manual_reads() $q$);
  perform pg_temp.su();
  perform pg_temp.res('21 a studio admin refused', e like '42501%', e);
  perform pg_temp.as_anon();
  e := pg_temp.try($q$ select public.hq_manual_reads() $q$);
  perform pg_temp.su();
  perform pg_temp.res('22 anon refused', e like '42501%', e);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('23 applied twice: one function, marker 470',
    (select count(*) from pg_proc where proname = 'hq_manual_reads' and pronamespace = 'public'::regnamespace) = 1
    and exists (select 1 from public.helm_schema_markers where num = 470));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R291-HQ-MANUAL-READS-0470: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R291-HQ-MANUAL-READS-0470: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
