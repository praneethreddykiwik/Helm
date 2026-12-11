-- PRECHECK-R284.sql - READ ONLY. Paste into the Supabase SQL editor BEFORE APPLY-0459 ... APPLY-0468 (staging first, then production).
-- It changes nothing: no table, no function, no setting. It only reads function bodies and the catalog.
-- What it confirms (every row must say true before you paste the APPLY files):
--   * 0458 (the last migration before this release) is applied;
--   * 0459 is either not applied yet or fully there (never half);
--   * every exact-text spot ("anchor") that APPLY-0459 / 0460 / 0465 / 0467 / 0468 edit in place is there EXACTLY ONCE:
--       the free-trial clean-up lists (_tr184_purge_tables / _tr184_keep_tables, from 0184) and the two invitation-photo checks
--       (0260 / 0334). An APPLY file that does not find its anchor exactly once leaves that body unchanged (a notice) or stops;
--       this file tells you before you start.
-- Safe to run any number of times, before or after the APPLY files (the anchors stay exactly once after them).
-- If a row says false: stop and send the result to the developer. Do not paste the APPLY files.
-- ASCII only, no temporary tables, no session settings. chr(39) is a single quote.
with f as (
  select pg_get_functiondef(to_regprocedure('public._tr184_purge_tables()')) as p,
         pg_get_functiondef(to_regprocedure('public._tr184_keep_tables()')) as k,
         pg_get_functiondef(to_regprocedure('public.invite_media_guest_read_ok__pre0334(text)')) as g,
         pg_get_functiondef(to_regprocedure('public.invite_media_on_published_site__pre0334(text)')) as s,
         chr(39) as q
),
a(n, used_by, list, anchor) as (
  select '03', 'APPLY-0460', 'purge', q || 'vendor_offers' || q || ', ' from f
  union all select '04', 'APPLY-0465', 'purge', q || 'chat_reactions' || q || ', ' || q || 'chat_messages' || q from f
  union all select '05', 'APPLY-0467', 'purge', q || 'notifications' || q from f
  union all select '06', 'APPLY-0468', 'purge', q || 'event_sites' || q from f
  union all select '07', 'APPLY-0460', 'keep', q || 'task_reminder_settings' || q || ', ' from f
  union all select '08', 'APPLY-0465', 'keep', q || 'comms_settings' || q || ', ' from f
  union all select '09', 'APPLY-0459 + APPLY-0467', 'keep', q || 'hq_security_notices' || q from f
  union all select '10', 'APPLY-0468', 'photo_read', 'and not public._a260_quote_cancelled(s.quote_id)' from f
  union all select '11', 'APPLY-0468', 'photo_site', 'and not public._a260_quote_cancelled(s.quote_id)' from f
),
cnt as (
  select a.n, a.used_by, a.list, a.anchor,
         case a.list when 'purge' then f.p when 'keep' then f.k when 'photo_read' then f.g else f.s end as body
    from a cross join f
)
select x.item, x.ok from (
  select '01 0458 is applied (money_recovery_clears has its two guards and is in the free-trial clean-up list)' as item,
         to_regclass('public.money_recovery_clears') is not null
         and exists (select 1 from pg_trigger t where t.tgrelid = to_regclass('public.money_recovery_clears') and t.tgname = 'zzz_studio_read_only')
         and exists (select 1 from pg_trigger t where t.tgrelid = to_regclass('public.money_recovery_clears') and t.tgname = 'zz_quote_org_match')
         and (select f.p is null or position(f.q || 'money_recovery_clears' || f.q in f.p) > 0 from f) as ok, '01' as n
  union all
  select '02 0459 is ' || case when to_regclass('public.hq_signup_notices') is null then 'not applied yet (expected before this release)'
                               else 'already applied - checking it is complete' end,
         (to_regclass('public.hq_signup_notices') is null and to_regclass('public.hq_signup_reads') is null
            and to_regprocedure('public.hq_signup_feed(text,integer,integer)') is null)
         or (to_regclass('public.hq_signup_notices') is not null and to_regclass('public.hq_signup_reads') is not null
            and to_regprocedure('public.hq_signup_feed(text,integer,integer)') is not null
            and to_regprocedure('public.hq_signup_mark_all()') is not null), '02'
  union all
  select c.n || ' ' || c.used_by || ': ' || case when c.list in ('purge', 'keep') then '_tr184_' || c.list || '_tables()'
                                                when c.list = 'photo_read' then 'invite_media_guest_read_ok__pre0334(text)'
                                                else 'invite_media_on_published_site__pre0334(text)' end
         || ' contains [' || c.anchor || '] exactly once'
         || case when c.body is null then ' (function missing)' else ' (found ' || ((length(c.body) - length(replace(c.body, c.anchor, repeat('x', 0)))) / length(c.anchor))::text || ')' end,
         c.body is not null and (length(c.body) - length(replace(c.body, c.anchor, repeat('x', 0)))) / length(c.anchor) = 1, c.n
    from cnt c
) x
order by x.n;
