-- r309-manual-0489.sql - R309: both user manuals follow the new Settings page (0489). Runs in one transaction, rolled back.
\set ON_ERROR_STOP on
begin;
create temp table _rs(name text, res text) on commit drop;
create function pg_temp.res(p_name text, p_ok boolean) returns void language sql as $$ insert into _rs values (p_name, case when coalesce(p_ok, false) then 'ok' else 'FAIL' end) $$;
-- back to the text of 0487 for this test (the run-all database already has 0489)
delete from public.manual_chapters where edition in ('v6', 'v6t');
\ir ../../supabase/migrations/0487_r307_manual_dec.sql
update public.manual_chapters set audience = 'none' where key in ('trial', 'after');   -- what 0471 does on a real database
create temp table _before on commit drop as select to_jsonb(s) as j from public.helm_manual_settings s;
create temp table _ch on commit drop as select * from public.manual_chapters;
create function pg_temp.old_places() returns bigint language sql as $$ select count(*) from public.manual_chapters m where m.edition in ('v6', 'v6t')
  and (m.body_html like '%Settings &#8594; Reminders%' or m.body_html like '%>Workspace</td>%' or m.body_html like '%Pricing &amp; coupons &#8594; Money rules%') $$;
select pg_temp.res('01 before: the 0487 text names old Settings places', pg_temp.old_places() > 0);

\ir ../../supabase/migrations/0489_r309_manual_settings.sql
create temp table _once on commit drop as select key, body_html, rev, audience from public.manual_chapters;
\ir ../../supabase/migrations/0489_r309_manual_settings.sql

select pg_temp.res('02 after: no old Settings place is left', pg_temp.old_places() = 0);
select pg_temp.res('03 55 paid chapters at revision 3, 14 trial chapters, t-settings at revision 3',
  (select count(*) from public.manual_chapters where edition = 'v6' and rev = 3) = 55 and (select count(*) from public.manual_chapters where edition = 'v6t' and audience = 'trial') = 14
  and (select rev from public.manual_chapters where key = 't-settings') = 3);
select pg_temp.res('04 the second run changes nothing', not exists (select 1 from public.manual_chapters c full join _once o on o.key = c.key
  where row(c.body_html, c.rev, c.audience) is distinct from row(o.body_html, o.rev, o.audience)));
select pg_temp.res('05 the HQ switch row is unchanged in every column', (select jsonb_agg(to_jsonb(s)) from public.helm_manual_settings s) is not distinct from (select jsonb_agg(j) from _before));
select pg_temp.res('06 who may read a chapter is unchanged: same keys, audience, areas, admin only, trial',
  not exists (select 1 from public.manual_chapters c full join _ch o on o.key = c.key where row(c.key, c.audience, c.areas, c.admin_only, c.edition, c.in_trial) is distinct from row(o.key, o.audience, o.areas, o.admin_only, o.edition, o.in_trial)));
select pg_temp.res('07 chapters of other editions are byte-identical', not exists (select 1 from _ch o left join public.manual_chapters c on c.key = o.key where o.edition not in ('v6', 'v6t') and c.body_html is distinct from o.body_html));
select pg_temp.res('08 pasting 0487 again later never brings the old text back', public._r469_chapter_put('control', 'old', 1, array['controls'], false, false, 2, 'x', '<p>old</p>') = 'control'
  and (select body_html <> '<p>old</p>' and rev = 3 from public.manual_chapters where key = 'control'));
select pg_temp.res('09 every link of the paid manual has a chapter; no script, handler, style or img',
  not exists (select 1 from public.manual_chapters c, regexp_matches(c.body_html, 'href="#([a-z0-9_-]+)"', 'g') m where c.edition = 'v6' and not exists (select 1 from public.manual_chapters x where x.key = m[1] and x.edition = 'v6'))
  and not exists (select 1 from public.manual_chapters where body_html ~* '<script|<iframe|<img|<style|javascript:|\son[a-z]+=|\sstyle='));
select name, res from _rs order by name;
select case when bool_and(res = 'ok') then 'R309-MANUAL-0489: ALL PASS (' || count(*) || '/' || count(*) || ')' else 'R309-MANUAL-0489: FAILED' end from _rs;
rollback;
