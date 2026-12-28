-- r315-end-date-0496.sql - R315: signed-in staff may save the LAST day of a multi-day event (quotes.event_end_date, 0424), the
-- way the Quotes page does after "Save pricing". Proves: the column grant (0496 applied twice); a studio admin saves a last day on
-- their own event; the 0424 rules still hold (more than 60 days after the first day refused, before the first day refused); an
-- admin of another studio changes nothing; a closed event keeps its number of days but can still be moved. Fails before 0496 (42501). Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0496_r315_event_end_date_grant.sql
\ir ../../supabase/migrations/0496_r315_event_end_date_grant.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
grant execute on function pg_temp.uid(text) to anon, authenticated, service_role;
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- ---- setup: HQ Owner ------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  update public.quotes set event_date = current_date + 30, event_end_date = null where id = 'a0000000-0000-4000-8000-00000000da01';
  perform pg_temp.res('01 signed-in staff may update quotes.event_end_date; visitors may not; nobody can call the 0496 trigger function (applied twice)',
    has_column_privilege('authenticated', 'public.quotes', 'event_end_date', 'UPDATE') and not has_column_privilege('anon', 'public.quotes', 'event_end_date', 'UPDATE')
    and not has_function_privilege('authenticated', 'public._r496_tg_closed_days()', 'execute') and not has_function_privilege('anon', 'public._r496_tg_closed_days()', 'execute'));
end $$;

do $$ declare e text; begin
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try('update public.quotes set event_end_date = current_date + 32 where id = ''a0000000-0000-4000-8000-00000000da01''');
  perform pg_temp.su();
  perform pg_temp.res('02 a studio admin saves the last day of their own event (what the Quotes page sends)', e = '' and
    (select event_end_date from public.quotes where id = 'a0000000-0000-4000-8000-00000000da01') = current_date + 32, e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try('update public.quotes set event_end_date = current_date + 95 where id = ''a0000000-0000-4000-8000-00000000da01''')
       || '|' || pg_temp.try('update public.quotes set event_end_date = current_date + 10 where id = ''a0000000-0000-4000-8000-00000000da01''');
  perform pg_temp.su();
  perform pg_temp.res('03 the 0424 rules still hold: over 60 days after the first day and before the first day are refused', e ~ '^23514.*[|]23514', e);
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try('update public.quotes set event_end_date = current_date + 31 where id = ''a0000000-0000-4000-8000-00000000da01''');
  perform pg_temp.su();
  perform pg_temp.res('04 an admin of another studio changes nothing', (e = '' or e like '42501%') and
    (select event_end_date from public.quotes where id = 'a0000000-0000-4000-8000-00000000da01') = current_date + 32, e);
end $$;

-- a closed event keeps its number of days (0424 froze the last day only when the first day did not move)
do $$ declare e text; begin
  perform pg_temp.su();
  insert into public.event_closure(quote_id, closed_at, org_id) values ('a0000000-0000-4000-8000-00000000da01', now(), 'a0000000-0000-4000-8000-000000000001')
    on conflict (quote_id) do update set closed_at = now();
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try('update public.quotes set event_date = current_date + 40, event_end_date = current_date + 45 where id = ''a0000000-0000-4000-8000-00000000da01''');
  perform pg_temp.su();
  perform pg_temp.res('05 a closed event: moving both days to a different length is refused', e like '42501%closed%' and
    (select event_end_date - event_date from public.quotes where id = 'a0000000-0000-4000-8000-00000000da01') = 2, e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try('update public.quotes set event_date = current_date + 40, event_end_date = current_date + 42 where id = ''a0000000-0000-4000-8000-00000000da01''')
       || '|' || pg_temp.try('update public.quotes set event_date = current_date + 50 where id = ''a0000000-0000-4000-8000-00000000da01''');
  perform pg_temp.su();
  perform pg_temp.res('06 a closed event can still be moved (same number of days; the last day follows the first)', e = '|' and
    (select event_date = current_date + 50 and event_end_date = current_date + 52 from public.quotes where id = 'a0000000-0000-4000-8000-00000000da01'), e);
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 6 then 'R315-END-DATE-0496: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R315-END-DATE-0496: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
