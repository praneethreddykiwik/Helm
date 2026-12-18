-- r307-manual-0487.sql - R307: the December manual text (0487). Runs in one transaction, rolled back.
\set ON_ERROR_STOP on
begin;
create temp table _rs(name text, res text) on commit drop;
create function pg_temp.res(p_name text, p_ok boolean) returns void language sql as $$ insert into _rs values (p_name, case when p_ok then 'ok' else 'FAIL' end) $$;
create temp table _before on commit drop as select enabled, edition, preview_orgs from public.helm_manual_settings where id;
create temp table _old on commit drop as select key, body_html from public.manual_chapters where edition = 'r284';

\ir ../../supabase/migrations/0487_r307_manual_dec.sql
\ir ../../supabase/migrations/0487_r307_manual_dec.sql

select pg_temp.res('01 55 paid chapters at revision 2, the five new ones shown to paid studios',
  (select count(*) from public.manual_chapters where edition = 'v6' and rev >= 2) = 55
  and (select count(*) from public.manual_chapters where key in ('price-changes', 'move-date', 'runsheet', 'country-tax', 'import-excel') and audience = 'both') = 5);
select pg_temp.res('02 14 trial chapters, still trial only; trial and after still hidden from paid studios',
  (select count(*) from public.manual_chapters where edition = 'v6t' and audience = 'trial') = 14
  and (select string_agg(key, ',' order by key) from public.manual_chapters where audience = 'none') = 'after,trial');
select pg_temp.res('03 the HQ switch, edition and preview studios are unchanged',
  (select row(s.enabled, s.edition, s.preview_orgs) from public.helm_manual_settings s where s.id) is not distinct from (select row(b.enabled, b.edition, b.preview_orgs) from _before b));
select pg_temp.res('04 the 0467 chapters are byte-identical',
  not exists (select 1 from _old o left join public.manual_chapters c on c.key = o.key where c.body_html is distinct from o.body_html));
select pg_temp.res('05 an older revision can never overwrite the new text',
  public._r469_chapter_put('quote', 'old', 1, array['quotes'], false, true, 1, 'x', '<p>old</p>') = 'quote'
  and (select body_html <> '<p>old</p>' and rev >= 2 from public.manual_chapters where key = 'quote'));
select pg_temp.res('06 every in-page link of the paid manual points to a paid chapter key',
  not exists (select 1 from public.manual_chapters c, regexp_matches(c.body_html, 'href="#([a-z0-9_-]+)"', 'g') m
               where c.edition = 'v6' and not exists (select 1 from public.manual_chapters x where x.key = m[1] and x.edition = 'v6')));
select pg_temp.res('07 no script, handler, style or img in any chapter',
  not exists (select 1 from public.manual_chapters where body_html ~* '<script|<iframe|<img|<style|javascript:|\son[a-z]+=|\sstyle='));
select name, res from _rs order by name;
select case when bool_and(res = 'ok') then 'R307-MANUAL-0487: ALL PASS (' || count(*) || '/' || count(*) || ')' else 'R307-MANUAL-0487: FAILED' end from _rs;
rollback;
