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
