-- r292-trial-manual-0471.sql -- R292: a SEPARATE free-trial manual (owner, 14 Dec 2026).
-- Proves: the 14 trial chapters are loaded as their own edition (v6t, audience trial, keys t-), ASCII, pictures only as the figure
-- token, links only to trial chapters; the 55 v6 chapters stay edition v6 (the 2 trial-only ones kept but shown to nobody); a paid
-- studio reads ONLY the paid manual (never a t- chapter, never Sign-up and free trial / After the trial); a trial studio (and a trial
-- that ended without paying) reads ONLY the trial manual, role-filtered (sales gets the leads chapter, not money / settings / team);
-- opening a chapter of the other edition = not_for_you, logged hidden; the trial chapter opens with the server watermark; the HQ
-- state counts the two editions; switch off = nothing; anon refused; kept bodies server only; applied twice.
-- Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0471_r292_trial_manual.sql
\ir ../../supabase/migrations/0471_r292_trial_manual.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false);
  perform set_config('request.headers', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('request.headers', '{}', false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.keys(p_email text) returns text language plpgsql as $$
declare r jsonb; begin
  perform pg_temp.login(p_email); r := public.manual_status(); perform pg_temp.su();
  if not coalesce((r ->> 'enabled')::boolean, false) then return 'OFF'; end if;
  return coalesce((select string_agg(x ->> 'key', ',' order by o) from jsonb_array_elements(r -> 'chapters') with ordinality as t(x, o)), '');
end $$;
create or replace function pg_temp.open(p_email text, p_key text) returns jsonb language plpgsql as $$
declare r jsonb; begin perform pg_temp.login(p_email); r := public.manual_chapter(p_key); perform pg_temp.su(); return r; end $$;
create or replace function pg_temp.reset_reads() returns void language sql as $$
  delete from public.manual_reads; delete from public.hq_manual_flags; delete from public.manual_read_prints $$;
create or replace function pg_temp.trial(p_on boolean, p_ended boolean default false) returns void language plpgsql as $$
begin
  if p_on then update public.studio_subscriptions set status = 'trial',
         trial_ends_at = case when p_ended then current_date - 3 else current_date + 5 end where org_id = pg_temp.get('B')::uuid;
  else update public.studio_subscriptions set status = 'active' where org_id = pg_temp.get('B')::uuid; end if;
end $$;

-- ---- setup: switch ON (edition v6), studio A paid, studio B trial with a sales person (leads + crm) -------------------------------------
do $$ declare a uuid; b uuid; begin
  perform pg_temp.su();
  select org_id into a from public.profiles where email = 'a_admin@a.test';
  select org_id into b from public.profiles where email = 'b_admin@b.test';
  insert into _kv values ('A', a::text), ('B', b::text);
  update public.organizations set name = 'Studio B' where id = b;
  if pg_temp.uid('r292sales@b.test') is null then perform auth.seed_user('r292sales@b.test'); end if;
  insert into public.profiles(id, email, role, org_id, full_name) values (pg_temp.uid('r292sales@b.test'), 'r292sales@b.test', 'sales', b, 'Sam Sales')
    on conflict (id) do update set role = 'sales', org_id = b;
  update public.role_access set can_view = false, can_edit = false where org_id = b and role = 'sales';
  insert into public.role_access(org_id, role, area, can_view, can_edit) values (b, 'sales', 'leads', true, true), (b, 'sales', 'crm', true, false)
    on conflict (org_id, role, area) do update set can_view = excluded.can_view, can_edit = excluded.can_edit;
  insert into public.studio_subscriptions(org_id, status) values (a, 'active') on conflict (org_id) do update set status = 'active';
  insert into public.studio_subscriptions(org_id, status) values (b, 'active') on conflict (org_id) do update set status = 'active';
  update public.helm_manual_settings set enabled = true, preview_orgs = array[]::uuid[], open_limit = 30, window_minutes = 10,
         burst_chapters = 6, burst_seconds = 20, edition = 'v6' where id;
  perform pg_temp.reset_reads();
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) chapters ------------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 14 trial chapters: edition v6t, audience trial, keys t-, every one with a part, in_trial false',
    (select count(*) from public.manual_chapters where edition = 'v6t') = 14
    and not exists (select 1 from public.manual_chapters where edition = 'v6t' and (audience <> 'trial' or key not like 't-%' or coalesce(part, '') = '' or in_trial))
    and not exists (select 1 from public.manual_chapters where audience = 'trial' and edition <> 'v6t'));
  perform pg_temp.res('02 the 55 v6 chapters stay edition v6; Sign-up and free trial + After the trial kept (text there) with audience none',
    (select count(*) from public.manual_chapters where edition = 'v6') = 55
    and (select string_agg(key, ',' order by key) from public.manual_chapters where audience = 'none') = 'after,trial'
    and not exists (select 1 from public.manual_chapters where audience = 'none' and char_length(body_html) < 200));
  perform pg_temp.res('03 trial text: ASCII, no img / script / style / handler, pictures only as the figure token, links only to trial chapters',
    not exists (select 1 from public.manual_chapters where edition = 'v6t' and (body_html ~* '<img|<script|<style|<iframe|javascript:|\son[a-z]+=|\sstyle=' or body_html ~ '[^\x01-\x7f]'))
    and (select count(*) from public.manual_chapters c, regexp_matches(c.body_html, '<figure class="mshot" data-shot="([a-z0-9][a-z0-9-]{0,59})"', 'g') m where c.edition = 'v6t') >= 10
    and not exists (select 1 from public.manual_chapters c, regexp_matches(c.body_html, 'href="#([a-z0-9_-]+)"', 'g') m
                     where c.edition = 'v6t' and not exists (select 1 from public.manual_chapters x where x.key = m[1] and x.edition = 'v6t')));
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) paid studio ---------------------------------------------------------------------------------------------------------------
do $$ declare k text; r jsonb; begin
  k := pg_temp.keys('a_admin@a.test');
  perform pg_temp.res('04 paid admin: the 53 paid chapters - no t- chapter, no Sign-up and free trial, no After the trial',
    (select count(*) from regexp_split_to_table(k, ',')) = 53 and (',' || k) not like '%,t-%' and (',' || k || ',') not like '%,trial,%'
    and (',' || k || ',') not like '%,after,%' and k like 'intro,%', k);
  r := pg_temp.open('a_admin@a.test', 't-welcome');
  perform pg_temp.res('05 paid admin opens a trial chapter: not_for_you, logged hidden', r ->> 'reason' = 'not_for_you'
    and exists (select 1 from public.manual_reads where user_id = pg_temp.uid('a_admin@a.test') and chapter = 't-welcome' and outcome = 'hidden'), r::text);
  r := pg_temp.open('a_admin@a.test', 'after');
  perform pg_temp.res('06 paid admin opens the old After the trial chapter: not_for_you', r ->> 'reason' = 'not_for_you', r::text);
  r := pg_temp.open('a_admin@a.test', 'quote');
  perform pg_temp.res('07 paid admin still opens a paid chapter (watermark)', (r ->> 'ok')::boolean and r ->> 'html' like '<div class="mw-body" data-wm=%', left(r::text, 200));
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) trial studio ---------------------------------------------------------------------------------------------------------------
do $$ declare k text; r jsonb; h text; begin
  perform pg_temp.trial(true);
  k := pg_temp.keys('b_admin@b.test');
  perform pg_temp.res('08 trial admin: exactly the 14 trial chapters in order - nothing from the paid manual',
    k = (select string_agg(key, ',' order by sort, key) from public.manual_chapters where edition = 'v6t') and k like 't-welcome,%' and k like '%,t-faq', k);
  perform pg_temp.login('b_admin@b.test'); r := public.manual_status(); perform pg_temp.su();
  perform pg_temp.res('09 trial status: trial true, chapters carry their part', (r ->> 'trial')::boolean
    and r -> 'chapters' -> 0 ->> 'part' = 'Start here', left(r::text, 300));
  k := pg_temp.keys('r292sales@b.test');
  perform pg_temp.res('10 trial sales (leads + crm): open chapters + leads only - no quotes, money, settings, builder',
    k like '%t-welcome%' and k like '%t-leads%' and k like '%t-after%' and k not like '%t-quotes%' and k not like '%t-money%'
    and k not like '%t-settings%' and k not like '%t-builder%', k);
  r := pg_temp.open('b_admin@b.test', 't-quotes'); h := r ->> 'html';
  perform pg_temp.res('11 trial admin opens a trial chapter: ok, the server watermark, the figure token, logged ok with trial',
    (r ->> 'ok')::boolean and h like '<div class="mw-body" data-wm="% | Studio B | %' and h like '%<figure class="mshot" data-shot="quotes"%'
    and h !~* '<img|<script' and exists (select 1 from public.manual_reads where chapter = 't-quotes' and outcome = 'ok' and trial), left(r::text, 200));
  r := pg_temp.open('b_admin@b.test', 'budget');
  perform pg_temp.res('12 trial admin opens a paid chapter: not_for_you, logged hidden', r ->> 'reason' = 'not_for_you'
    and exists (select 1 from public.manual_reads where chapter = 'budget' and outcome = 'hidden'), r::text);
  r := pg_temp.open('r292sales@b.test', 't-money');
  perform pg_temp.res('13 trial sales opens the money chapter: not_for_you', r ->> 'reason' = 'not_for_you', r::text);
  perform pg_temp.trial(true, true);
  perform pg_temp.res('14 a trial that ended without paying: still the trial manual',
    pg_temp.keys('b_admin@b.test') = (select string_agg(key, ',' order by sort, key) from public.manual_chapters where edition = 'v6t'));
  perform pg_temp.trial(false);
  k := pg_temp.keys('b_admin@b.test');
  perform pg_temp.res('15 the studio pays: the full paid manual at once, no trial chapter', (select count(*) from regexp_split_to_table(k, ',')) = 53
    and (',' || k) not like '%,t-%', k);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) switch, HQ, grants -------------------------------------------------------------------------------------------------------
do $$ declare r jsonb; e text; begin
  perform pg_temp.trial(true);
  update public.helm_manual_settings set enabled = false, preview_orgs = array[]::uuid[] where id;
  perform pg_temp.res('16 switch off: a trial studio sees nothing', pg_temp.keys('b_admin@b.test') = 'OFF');
  update public.helm_manual_settings set preview_orgs = array[pg_temp.get('B')::uuid] where id;
  perform pg_temp.res('17 switch off, the trial studio in preview: the trial manual',
    pg_temp.keys('b_admin@b.test') = (select string_agg(key, ',' order by sort, key) from public.manual_chapters where edition = 'v6t'));
  update public.helm_manual_settings set enabled = true, preview_orgs = array[]::uuid[] where id;
  perform pg_temp.su(); r := public._r467_hq_state();
  perform pg_temp.res('18 HQ state: paid 53, free-trial 14', (r ->> 'chapters')::int = 53 and (r ->> 'trial_chapters')::int = 14
    and (r ->> 'paid_chapters')::int = 53 and r ->> 'marker_trial' = 'r292-0471', r::text);
  perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon';
  begin perform public.manual_status(); e := 'ran'; exception when others then e := sqlstate; end;
  perform pg_temp.su();
  perform pg_temp.res('19 anon refused', e <> 'ran', e);
  perform pg_temp.res('20 helpers and kept bodies server only; the studio calls still open to signed-in people',
    not has_function_privilege('authenticated', 'public._r471_trial_put(text,text,integer,text[],boolean,integer,text,text)', 'execute')
    and not has_function_privilege('authenticated', 'public._r467_visible(text,uuid,text,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r467_visible__pre0471(text,uuid,text,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r467_hq_state__pre0471()', 'execute')
    and has_function_privilege('authenticated', 'public.manual_chapter(text)', 'execute')
    and not has_function_privilege('anon', 'public.manual_chapter(text)', 'execute'));
  perform pg_temp.res('21 applied twice: renamed once, one wrapper each, 14 trial chapters, marker 471',
    (select count(*) from pg_proc where proname like '%\_\_pre0471') = 2
    and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
           and p.proname in ('_r467_visible', '_r467_hq_state') and position('r292-0471' in p.prosrc) > 0) = 2
    and (select count(*) from public.manual_chapters where edition = 'v6t') = 14
    and (select count(*) from pg_constraint where conrelid = 'public.manual_chapters'::regclass and conname = 'manual_chapters_edition_check') = 1
    and exists (select 1 from public.helm_schema_markers where num = 471));
  perform pg_temp.res('22 a trial chapter is only replaced by a higher revision',
    public._r471_trial_put('t-faq', 'X', 1, array[]::text[], false, 1, 'Help', '<p>x</p>') = 't-faq'
    and (select title from public.manual_chapters where key = 't-faq') <> 'X');
  perform pg_temp.trial(false);
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R292-TRIAL-MANUAL-0471: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R292-TRIAL-MANUAL-0471: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
