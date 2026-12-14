-- Read only for every studio: one new HQ call, nothing else changes.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0472_r294_hq_system_db_stats.sql - R294 (owner, 14 Dec 2026: set up the HQ System health page).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0277 (_hq27_require, _hq27_read_perm).
--
-- What existed before: HQ Overview - System health shows the sending queues and scheduled jobs (hq_ops_health, 0402), but nothing
-- about the database server itself (memory, disk, connections, the biggest tables).
--
-- In plain words:
--   1  ONE new HQ call hq_system_db_stats(): the database size, how many connections are open out of the maximum, and the 10 biggest
--      tables (name, size on disk, about how many rows). Numbers only - no row data, no secrets.
--   2  Who: HQ staff who can see the Overview (the same check as hq_ops_health - two-step, role permission, IP rules). Studios, anon
--      and everybody else are refused. The edge function hq-system-health calls it AS the signed-in person first, so the same check
--      also decides who may see the server numbers (memory, CPU, disk) it reads from Supabase.
--   3  Read only: no table, column, row, policy or existing function is changed or deleted.
-- ROLLBACK (manual, only if ever needed): revoke execute on function public.hq_system_db_stats() from authenticated

do $$ begin
  if to_regprocedure('public._hq27_require(text,boolean)') is null then raise exception 'STOP 0472: 0277 (_hq27_require) is not applied'; end if;
  if to_regprocedure('public._hq27_read_perm(text)') is null then raise exception 'STOP 0472: 0277 (_hq27_read_perm) is not applied'; end if;
end $$;

create or replace function public.hq_system_db_stats()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r294-0472: HQ - Overview - Database and server. Read only.
declare v_tables jsonb;
begin
  perform public._hq27_require(public._hq27_read_perm('hq_metrics'), false);
  select coalesce(jsonb_agg(jsonb_build_object('name', t.name, 'bytes', t.bytes, 'rows', t.est_rows) order by t.bytes desc), '[]'::jsonb)
    into v_tables
    from (select n.nspname || '.' || c.relname as name, pg_catalog.pg_total_relation_size(c.oid) as bytes,
                 greatest(c.reltuples, 0)::bigint as est_rows
            from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace
           where c.relkind in ('r', 'p', 'm')
             and n.nspname not in ('pg_catalog', 'information_schema', 'pg_toast')
             and n.nspname not like 'pg_temp%'
           order by pg_catalog.pg_total_relation_size(c.oid) desc
           limit 10) t;
  return jsonb_build_object(
    'db_bytes', pg_catalog.pg_database_size(pg_catalog.current_database()),
    'connections', (select count(*) from pg_catalog.pg_stat_activity a where a.datname = pg_catalog.current_database()),
    'max_connections', pg_catalog.current_setting('max_connections')::integer,
    'tables', v_tables,
    'at', pg_catalog.now(),
    'marker', 'r294-0472');
end $$;

-- ---- grants: HQ call for signed-in people (the HQ role is checked inside) - nothing for anon -------------------------------------
do $$
declare r text;
begin
  execute 'revoke all on function public.hq_system_db_stats() from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public.hq_system_db_stats() from %I', r);
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'grant execute on function public.hq_system_db_stats() to authenticated';
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (472, '0472_r294_hq_system_db_stats') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the HQ database-stats call exists', to_regprocedure('public.hq_system_db_stats()') is not null
      and position('r294-0472' in pg_get_functiondef('public.hq_system_db_stats()'::regprocedure)) > 0),
  ('02 it checks the HQ Overview permission', position('_hq27_require' in pg_get_functiondef('public.hq_system_db_stats()'::regprocedure)) > 0),
  ('03 signed-in people may call it, anon may not', has_function_privilege('authenticated', 'public.hq_system_db_stats()', 'execute')
      and not has_function_privilege('anon', 'public.hq_system_db_stats()', 'execute')),
  ('04 security definer with an empty search path', (select p.prosecdef and array_to_string(p.proconfig, ',') like '%search_path=%'
      from pg_proc p where p.oid = 'public.hq_system_db_stats()'::regprocedure))
) c(item, ok);
commit;
