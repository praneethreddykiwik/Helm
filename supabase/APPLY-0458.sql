-- APPLY-0458 (R274 follow-up: the 0457 recovery table gets the usual studio guards and the free-trial clean-up knows it). Run on STAGING, then production.
-- Safe to run twice. It stops before changing anything if 0457 is missing. If 0184 is ever pasted again, paste 0458 after it.
-- Same content as supabase/migrations/0458_r274_recovery_clears_guards.sql. The last result lists one row per check.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0458_r274_recovery_clears_guards.sql - R274 follow-up to 0457: the new table money_recovery_clears gets the same guards as
-- every other studio money table, and the free-trial clean-up (0184) knows it.
--   1) tenant guard zz_quote_org_match (the event must belong to the same studio) + read-only studio guard zzz_studio_read_only
--   2) free-trial retention: the rows go with the studio's events (_tr184_purge_tables patched in place once, like 0450 / 0454)
-- Forward-only, additive, safe to run twice. No stored row is changed. ASCII only. After 0457.
-- r274-0458

do $$ begin
  if to_regclass('public.money_recovery_clears') is null then
    raise exception '0458: run 0457 first (money_recovery_clears is missing) - nothing changed';
  end if;
end $$;

-- ---- 1) the same guards as the other money tables (0404 pattern) ----------------------------------------------------------------
do $$ begin
  if to_regprocedure('public.tg_studio_read_only()') is not null
     and not exists (select 1 from pg_trigger where tgrelid = 'public.money_recovery_clears'::regclass and tgname = 'zzz_studio_read_only') then
    create trigger zzz_studio_read_only before insert or update or delete on public.money_recovery_clears for each row execute function public.tg_studio_read_only('org_id');
  end if;
  if to_regprocedure('public.tg_quote_org_match()') is not null
     and not exists (select 1 from pg_trigger where tgrelid = 'public.money_recovery_clears'::regclass and tgname = 'zz_quote_org_match') then
    create trigger zz_quote_org_match before insert or update on public.money_recovery_clears for each row execute function public.tg_quote_org_match();
  end if;
end $$;

-- ---- 2) free-trial retention (0184): the rows go with the studio's events -------------------------------------------------------
do $$ declare v_def text; begin
  if to_regprocedure('public._tr184_purge_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
    if position('''money_recovery_clears''' in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, '''event_refunds'', ', ''))) / length('''event_refunds'', ') <> 1 then
        raise notice '0458: _tr184_purge_tables has an unexpected body - left unchanged';
      else execute replace(v_def, '''event_refunds'', ', '''money_recovery_clears'', ''event_refunds'', '); end if;
    end if;
  end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (458, '0458_r274_recovery_clears_guards') on conflict (num) do nothing;
  end if;
end $$;

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c."check", c.ok from (values
  ('01 tenant guard on money_recovery_clears', to_regprocedure('public.tg_quote_org_match()') is null
      or exists (select 1 from pg_trigger where tgrelid = 'public.money_recovery_clears'::regclass and tgname = 'zz_quote_org_match')),
  ('02 read-only studio guard on money_recovery_clears', to_regprocedure('public.tg_studio_read_only()') is null
      or exists (select 1 from pg_trigger where tgrelid = 'public.money_recovery_clears'::regclass and tgname = 'zzz_studio_read_only')),
  ('03 the free-trial clean-up knows the table', to_regprocedure('public._tr184_purge_tables()') is null
      or 'money_recovery_clears' = any (public._tr184_purge_tables())),
  ('04 still server only', not has_table_privilege('authenticated', 'public.money_recovery_clears', 'select'))
) c("check", ok);
commit;
