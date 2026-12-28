-- APPLY-0495 - R315: Helm HQ's switches list and "Database and server" card load every time (they may record the HQ sign-in).
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0494. STAGING first, then HELM-PROD-MUMBAI.
-- No table and no stored row is changed. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0495_r315_hq_reads_record_session.sql - R315 (21 Dec 2026): two Helm HQ Overview reads can record the HQ session again.
-- Forward-only, safe to run twice. ASCII only. No table and no stored row is changed. REQUIRES 0412 + 0472.
--
-- In plain words: hq_switches (0412, the list of switches) and hq_system_db_stats (0472, the "Database and server" card) were
-- marked STABLE. The database then runs them in a read-only transaction, but the HQ gate they call first (_hq27_require)
-- records the HQ person's sign-in / last seen (insert, then an update at most once a minute). That write was refused with
-- "cannot execute INSERT in a read-only transaction" (25006), so the switches list and the card failed to load whenever the
-- gate had something to record. They are now VOLATILE, like every other HQ call. What they return is unchanged.
-- Note: running APPLY-0412 or APPLY-0472 again puts STABLE back (on hq_switches / hq_system_db_stats) - run APPLY-0495
-- again after either.
do $$ begin
  if to_regprocedure('public.hq_switches()') is not null then alter function public.hq_switches() volatile; end if;
  if to_regprocedure('public.hq_system_db_stats()') is not null then alter function public.hq_system_db_stats() volatile; end if;
end $$;
commit;

select 'hq_switches may record the HQ sign-in (volatile)' as check, (select provolatile = 'v' from pg_proc where oid = 'public.hq_switches()'::regprocedure) as ok
union all select 'hq_system_db_stats may record the HQ sign-in (volatile)', (select provolatile = 'v' from pg_proc where oid = 'public.hq_system_db_stats()'::regprocedure)
union all select 'signed-in people may call both, visitors may not (HQ role checked inside, unchanged)', has_function_privilege('authenticated', 'public.hq_switches()', 'execute') and has_function_privilege('authenticated', 'public.hq_system_db_stats()', 'execute') and not has_function_privilege('anon', 'public.hq_switches()', 'execute') and not has_function_privilege('anon', 'public.hq_system_db_stats()', 'execute');
