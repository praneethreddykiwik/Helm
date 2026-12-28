-- APPLY-0496 - R315: the app may save the last day of a multi-day event, and a closed event keeps its number of days.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0495. STAGING first, then HELM-PROD-MUMBAI.
-- No table and no stored row is changed. Before Phase 9 (APPLY-0423..0425, on hold) it changes nothing, and APPLY-0424
-- now carries this same block, so Phase 9 brings it along. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0496_r315_event_end_date_grant.sql - R315 (21 Dec 2026): the app may save the LAST day of a multi-day event, and a closed
-- event keeps its number of days. Forward-only, safe to run twice. ASCII only. No table and no stored row is changed.
-- Needs 0424 (Phase 9, quotes.event_end_date); before 0424 it changes nothing. APPLY-0424.sql carries this same block, so
-- pasting Phase 9 later brings it along.
--
-- In plain words: 0424 added quotes.event_end_date and the Quotes page saves it (with the first day) after every
-- "Save pricing", but signed-in staff were never given UPDATE on that one column (0049 lists the columns they may change).
-- So the save was refused (42501) and the page said "You don't have permission to update the event date on the calendar"
-- - the pricing itself was saved. This grants that one column, like event_date next to it. Which rows a person may change
-- is still decided by the quotes row rules (own studio, Quotes edit); the 0424 check (last day = first day .. +60) stays.
-- 0424 froze a closed event's last day only when the first day did not move in the same save; with the column granted, a
-- save that moves both could change a closed event's length. ab_r496_closed_days (runs after ab_r424_end_date) refuses an
-- app change to the number of days of a closed event; moving it (same length) and clearing its date work as before.
do $r496$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'quotes' and column_name = 'event_end_date') then
    execute 'grant update (event_end_date) on public.quotes to authenticated';
    execute $f$
create or replace function public._r496_tg_closed_days()
returns trigger language plpgsql security definer set search_path = '' as $b$
-- r315-0496: a closed event keeps its number of days when changed from the app (0424 froze the last day alone)
begin
  if new.event_date is null then return new; end if;
  if coalesce(new.event_end_date - new.event_date, 0) is not distinct from coalesce(old.event_end_date - old.event_date, 0) then return new; end if;
  if public._r282_api_caller() and public._r282_event_closed(new.id) then
    raise exception 'This event is closed - re-open it first (an admin can re-open it from its Closure page).'
      using errcode = '42501', hint = 'event_closed';
  end if;
  return new;
end $b$$f$;
    execute 'revoke all on function public._r496_tg_closed_days() from public';
    execute 'revoke all on function public._r496_tg_closed_days() from anon, authenticated';
    execute 'drop trigger if exists ab_r496_closed_days on public.quotes';
    execute 'create trigger ab_r496_closed_days before update of event_date, event_end_date on public.quotes for each row execute function public._r496_tg_closed_days()';
  end if;
end $r496$;
commit;

select 'staff may save the last day of an event (or Phase 9 / 0424 is not applied yet: nothing to do)' as check,
  case when not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'quotes' and column_name = 'event_end_date')
       then true else has_column_privilege('authenticated', 'public.quotes', 'event_end_date', 'UPDATE') end as ok
union all select 'a closed event keeps its number of days (or Phase 9 / 0424 is not applied yet: nothing to do)',
  not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'quotes' and column_name = 'event_end_date')
  or exists (select 1 from pg_trigger t where t.tgname = 'ab_r496_closed_days' and t.tgrelid = 'public.quotes'::regclass);
