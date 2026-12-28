-- studio-isolation-all-tables.sql - people of up to three studios try to SEE, CHANGE and DELETE other studios' rows in every
-- table that has an org_id and holds such rows. All must be refused or touch 0 rows. The same run on their OWN rows must
-- find some, so a login that is blocked everywhere cannot pass. Everything is rolled back.
\set ON_ERROR_STOP 1
set client_min_messages = warning;
begin;
create temp table _iso(own boolean, who text, t text, rows_there bigint, seen text, changed text, removed text) on commit drop;
grant all on _iso to public;
create or replace function pg_temp.go(p_own boolean) returns void language plpgsql as $$
declare u record; t text; o bigint; w text := case when p_own then 'org_id = %L::uuid' else 'org_id is distinct from %L::uuid and org_id is not null' end; s text; c text; d text; n bigint;
begin
  for u in select p.id, p.org_id, p.role::text role, a.email from public.profiles p join auth.users a on a.id = p.id
            where p.org_id in (select org_id from public.profiles group by 1 order by count(*) desc limit 3) loop
    for t in select c2.table_name from information_schema.columns c2 join information_schema.tables x using (table_schema, table_name)
              where c2.table_schema = 'public' and c2.column_name = 'org_id' and x.table_type = 'BASE TABLE' order by 1 loop
      execute format('select count(*) from public.%I where ' || w, t, u.org_id) into o;
      continue when o = 0;
      begin perform auth.login_as(u.id); execute format('select count(*) from public.%I where ' || w, t, u.org_id) into n; s := n::text; exception when others then s := 'refused'; end; perform auth.logout();
      begin perform auth.login_as(u.id); execute format('update public.%I set org_id = org_id where ' || w, t, u.org_id); get diagnostics n = row_count; c := n::text; raise exception 'undo' using errcode = 'ZZ001'; exception when sqlstate 'ZZ001' then null; when others then c := 'refused'; end; perform auth.logout();
      begin perform auth.login_as(u.id); execute format('delete from public.%I where ' || w, t, u.org_id); get diagnostics n = row_count; d := n::text; raise exception 'undo' using errcode = 'ZZ001'; exception when sqlstate 'ZZ001' then null; when others then d := 'refused'; end; perform auth.logout();
      insert into _iso values (p_own, u.role || ' ' || left(u.org_id::text, 8), t, o, s, c, d);
    end loop; end loop; end $$;
select pg_temp.go(false); select pg_temp.go(true);
select who, t, seen, changed, removed from _iso where not own and (seen not in ('0','refused') or changed not in ('0','refused') or removed not in ('0','refused')) order by 2, 1 limit 25;
select case when count(*) filter (where not own and (seen not in ('0','refused') or changed not in ('0','refused') or removed not in ('0','refused'))) = 0
             and count(distinct t) filter (where not own) >= 50 and count(*) filter (where own and seen not in ('0','refused')) >= 100
            then 'STUDIO-ISOLATION: ALL PASS' else 'STUDIO-ISOLATION: FAILED' end || ' (' || count(*) filter (where not own) || ' tries, '
       || count(distinct t) filter (where not own) || ' tables; own rows seen ' || count(*) filter (where own and seen not in ('0','refused')) || ' times)' as summary from _iso;
rollback;
