-- r313-render-allowance.sql -- R313 (0493): photo renders limited by the studio's Helm plan.
-- Limit reached at exactly the allowance, HQ top-up raises it for this month only, the studio can lower but not raise,
-- HQ-only grants (audit row), other studio unaffected, Helm-wide caps still apply, free trial still locked,
-- Get more pictures request. Concurrency: tests/db/r313-render-concurrency.sh. Local disposable PG only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal2')::text, false);
  perform set_config('request.headers', '{}', false); perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin perform pg_temp.su(); insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
declare h text; begin execute p_sql; return '';
exception when others then get stacked diagnostics h = pg_exception_hint; return sqlstate || ' [' || coalesce(h, '') || '] ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.render(p_q text, p_n int) returns text language sql as $$
  select pg_temp.try(format('select public.photo_render_begin(%L, %s, ''low'', ''1536x1024'', ''gpt-image-2'', 0)', p_q, p_n)) $$;
grant execute on function pg_temp.render(text, int) to authenticated;

do $$ declare qa text := 'a0000000-0000-4000-8000-00000000da01'; qb text := 'b0000000-0000-4000-8000-00000000da01';
  oa uuid := 'a0000000-0000-4000-8000-000000000001'; ob uuid := 'b0000000-0000-4000-8000-000000000001';
  r jsonb; e text; n int; v_starter uuid;
begin
  perform pg_temp.su();
  set local session_replication_role = replica;
  update public.quotes set deleted_at = null where id in (qa::uuid, qb::uuid);
  set local session_replication_role = origin;
  -- fixtures: Studio A + B on the Starter plan (paid), sales may render, HQ admin + HQ sales staff
  select id into v_starter from public.helm_plans where code = 'starter';
  update public.helm_plans set photo_renders_monthly = null where code = 'starter';
  insert into public.studio_subscriptions(org_id, plan_id, status) values (oa, v_starter, 'active'), (ob, v_starter, 'active')
    on conflict (org_id) do update set plan_id = excluded.plan_id, status = 'active';
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
    select 'sales', 'photo_render', true, true, o, now() from unnest(array[oa, ob]) o
    on conflict (role, area, org_id) do update set can_view = true, can_edit = true;
  insert into public.role_access(role, area, can_view, can_edit, org_id, updated_at)
    select 'admin', 'photo_render', true, true, o, now() from unnest(array[oa, ob]) o
    on conflict (role, area, org_id) do update set can_view = true, can_edit = true;
  update public.role_access set can_edit = false where role = 'sales' and area = 'controls' and org_id = oa;
  update public.helm_render_cap set renders_on = true, studio_daily_images = 40, helm_daily_images = 300, helm_monthly_images = 3000, helm_monthly_usd = 600 where id;
  if not exists (select 1 from auth.users where email = 'admin@helm.events') then perform auth.seed_user('admin@helm.events'); end if;
  if not exists (select 1 from auth.users where email = 'sales@helm.events') then perform auth.seed_user('sales@helm.events'); end if;
  update auth.users set email_confirmed_at = now() where email in ('admin@helm.events', 'sales@helm.events');
  insert into public.platform_admins(email, user_id, role, status, require_mfa)
    select u.email, u.id, case when u.email like 'admin@%' then 'owner' else 'sales' end, 'active', false
      from auth.users u where u.email in ('admin@helm.events', 'sales@helm.events') order by u.email
    on conflict (email) do update set user_id = excluded.user_id, role = excluded.role, status = 'active', removed_at = null, suspended_at = null;
  delete from public.photo_render_usage where org_id in (oa, ob);
  delete from public.photo_render_settings where org_id in (oa, ob);

  -- 01 plan allowance shows (Starter default 30) for a studio admin
  perform pg_temp.login('a_admin@a.test');
  r := public.photo_render_settings_get();
  perform pg_temp.res('01 Starter plan includes 30, limit 30', (r ->> 'plan_allowance')::int = 30 and (r ->> 'monthly_quota')::int = 30
    and (r ->> 'max_monthly_quota')::int = 30, r::text);
  perform pg_temp.login('a_admin@a.test');
  r := public.photo_render_settings_set(true, 30, 500);   -- hourly 500 so the hour limit does not get in the way

  -- 02/03 exactly at the allowance: 28 used, 2 more pass (30), then 1 more refused with the quota hint
  perform pg_temp.su();
  insert into public.photo_render_usage(org_id, quote_id, model, size, quality, n, status) select oa, qa::uuid, 'm', '1536x1024', 'low', 4, 'ok' from generate_series(1, 7);
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.render(qa, 2);
  perform pg_temp.res('02 render up to exactly 30 passes', e = '', e);
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.render(qa, 1);
  perform pg_temp.res('03 the 31st picture is refused (render_quota)', e like 'P0001 [render_quota]%', e);

  -- 04 a direct insert (any other path) is refused by the trigger too
  perform pg_temp.su();
  e := pg_temp.try(format('insert into public.photo_render_usage(org_id, quote_id, model, size, quality, n, status) values (%L, %L, ''m'', ''1536x1024'', ''low'', 1, ''pending'')', oa, qa));
  perform pg_temp.res('04 database trigger refuses a pending row over the limit', e like 'P0001 [render_quota]%', e);

  -- 05-07 studio cannot raise: not above the plan, cannot grant itself extra, cannot touch the tables
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try('select public.photo_render_settings_set(true, 31, 500)');
  perform pg_temp.res('05 studio admin cannot set above the plan', e like '22023 [render_above_plan]%', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try(format('select public.hq_render_topup(%L, 50, ''self grant'')', oa))
    || '|' || pg_temp.try(format('select public.hq_render_override_set(%L, 5000, ''self grant'')', oa))
    || '|' || pg_temp.try('select public.hq_set_plan_renders(''starter'', 9999)');
  perform pg_temp.res('06 studio admin cannot call the HQ functions', e ~ '^42501.*\|42501.*\|42501', e);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try(format('insert into public.photo_render_topups(org_id, month, images, note) values (%L, current_date, 50, ''xyz'')', oa))
    || '|' || pg_temp.try(format('insert into public.photo_render_hq_limits(org_id, monthly_override) values (%L, 5000)', oa))
    || '|' || pg_temp.try('update public.helm_plans set photo_renders_monthly = 9999');
  perform pg_temp.res('07 studio cannot write top-ups / overrides / plans directly', e ~ '^42501.*\|42501.*\|(42501|$)', e);
  perform pg_temp.su();
  perform pg_temp.res('07b plan row unchanged', (select photo_renders_monthly from public.helm_plans where code = 'starter') is null);

  -- 08 studio can lower: 10 -> limit 10
  perform pg_temp.login('a_admin@a.test');
  r := public.photo_render_settings_set(true, 10, 500);
  perform pg_temp.res('08 studio lowers its limit to 10', (r ->> 'monthly_quota')::int = 10 and (r ->> 'max_monthly_quota')::int = 30, r::text);
  perform pg_temp.login('a_admin@a.test');
  r := public.photo_render_settings_set(true, 30, 500);

  -- 09 HQ sales staff (no Billing edit) refused; HQ admin grants 5 for this month (audit row)
  perform pg_temp.login('sales@helm.events');
  e := pg_temp.try(format('select public.hq_render_topup(%L, 5, ''asked by phone'')', oa));
  perform pg_temp.res('09 HQ staff without Billing edit cannot grant', e like '42501%', e);
  perform pg_temp.login('admin@helm.events');
  e := pg_temp.try(format('select public.hq_render_topup(%L, 5, ''x'')', oa));
  perform pg_temp.res('10 grant needs a note', e like '22023%', e);
  perform pg_temp.login('admin@helm.events');
  r := public.hq_render_topup(oa, 5, 'Paid by UPI, ref 123');
  perform pg_temp.res('11 HQ admin grants 5 extra: limit 35', (r ->> 'limit')::int = 35 and (r ->> 'topup_this_month')::int = 5, r::text);
  perform pg_temp.su();
  perform pg_temp.res('12 grant is in the audit log', exists (select 1 from public.audit_log a where a.action = 'hq.render.topup' and a.entity_id = oa::text
    and a.changed ->> 'note' = 'Paid by UPI, ref 123'));
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.render(qa, 4);
  perform pg_temp.res('13 after the top-up 4 more pass (34)', e = '', e);
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.render(qa, 2);
  perform pg_temp.res('14 ...and 36 is refused', e like 'P0001 [render_quota]%', e);

  -- 15 top-up counts for this month only (a grant dated last month does not count)
  perform pg_temp.su();
  insert into public.photo_render_topups(org_id, month, images, note) values (oa, (date_trunc('month', now()) - interval '1 month')::date, 1000, 'last month');
  perform pg_temp.res('15 last month''s grant does not count', (public._r493_allowance(oa) ->> 'topup_this_month')::int = 5);

  -- 16 other studio unaffected: B still 30, nothing used, top-up not shared
  perform pg_temp.login('b_admin@b.test');
  r := public.photo_render_settings_get();
  perform pg_temp.res('16 Studio B unaffected', (r ->> 'monthly_quota')::int = 30 and (r ->> 'topup_this_month')::int = 0 and (r ->> 'used_this_month')::int = 0, r::text);

  -- 17 HQ view of A (studios.read) + B admin cannot read it
  perform pg_temp.login('sales@helm.events');
  r := public.hq_render_studio(oa);
  perform pg_temp.res('17 HQ studio view: used 34 of 35, plan 30, 1 grant', (r ->> 'used_this_month')::int = 34 and (r ->> 'limit')::int = 35
    and (r ->> 'plan_allowance')::int = 30 and jsonb_array_length(r -> 'topups') = 1, r::text);
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try(format('select public.hq_render_studio(%L)', oa));
  perform pg_temp.res('18 a studio cannot read the HQ view', e like '42501%', e);

  -- 19 HQ override replaces the plan amount; back to plan with null
  perform pg_temp.login('admin@helm.events');
  r := public.hq_render_override_set(ob, 3, 'trial of override');
  perform pg_temp.res('19 override 3 for B', (r ->> 'limit')::int = 3 and (r ->> 'plan_allowance')::int = 30, r::text);
  perform pg_temp.login('b_staff@b.test');
  e := pg_temp.render(qb, 4);
  perform pg_temp.res('20 B over its override refused', e like 'P0001 [render_quota]%', e);
  perform pg_temp.login('admin@helm.events');
  r := public.hq_render_override_set(ob, null, 'back to plan');
  perform pg_temp.res('21 override removed: plan again', (r ->> 'limit')::int = 30, r::text);

  -- 22 plan amount editable by HQ (Billing edit) + hq_plans shows it
  perform pg_temp.login('admin@helm.events');
  r := public.hq_set_plan_renders('starter', 12);
  perform pg_temp.login('admin@helm.events');
  r := public.hq_plans();
  perform pg_temp.res('22 HQ sets Starter to 12', exists (select 1 from jsonb_array_elements(r) x where x ->> 'code' = 'starter'
    and (x ->> 'photo_renders_monthly')::int = 12) and exists (select 1 from jsonb_array_elements(r) x where x ->> 'code' = 'studio'
    and (x ->> 'photo_renders_monthly')::int = 100), r::text);
  perform pg_temp.su();
  perform pg_temp.res('23 B now 12 (plan changed), A 12+5', (public._r493_allowance(ob) ->> 'limit')::int = 12 and (public._r493_allowance(oa) ->> 'limit')::int = 17);

  -- 24 an existing row above the plan is NOT changed; the smaller number counts
  perform pg_temp.su();
  insert into public.photo_render_settings(org_id, enabled, monthly_quota, hourly_limit) values (ob, true, 5000, 500)
    on conflict (org_id) do update set monthly_quota = 5000, hourly_limit = 500;
  perform pg_temp.res('24 stored 5000 (saved before 0493) stays, limit is the plan 12', (select monthly_quota from public.photo_render_settings where org_id = ob) = 5000
    and (public._photo_render_cfg(ob) ->> 'monthly_quota')::int = 12);

  -- 25 Helm-wide cap still applies (studio day cap 3 < plan)
  perform pg_temp.su();
  update public.helm_render_cap set studio_daily_images = 3 where id;
  perform pg_temp.login('b_staff@b.test');
  e := pg_temp.render(qb, 4);
  perform pg_temp.res('25 Helm-wide studio day cap still refuses', e like 'P0001 [render_day_cap]%', e);
  perform pg_temp.su();
  update public.helm_render_cap set studio_daily_images = 40 where id;

  -- 25b-25e owner decision: a number saved before 0493 is ignored; the studio's next save counts; still not above the plan
  perform pg_temp.su();
  update public.studio_subscriptions set plan_id = (select id from public.helm_plans where code = 'studio') where org_id = ob;
  update public.photo_render_settings set monthly_quota = 60 where org_id = ob;
  perform pg_temp.res('25b old saved 60 on the Studio plan is ignored: limit 100', (public._r493_allowance(ob) ->> 'limit')::int = 100
    and (public._r493_allowance(ob) -> 'own_limit') = 'null'::jsonb and (select monthly_quota from public.photo_render_settings where org_id = ob) = 60,
    public._r493_allowance(ob)::text);
  perform pg_temp.login('b_admin@b.test');
  r := public.photo_render_settings_set(true, 40, 500);
  perform pg_temp.res('25c after the studio saves 40 it gets 40', (r ->> 'monthly_quota')::int = 40 and (r ->> 'own_limit')::int = 40, r::text);
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try('select public.photo_render_settings_set(true, 101, 500)');
  perform pg_temp.res('25d still cannot save above the plan (100)', e like '22023 [render_above_plan]%', e);
  perform pg_temp.su();
  perform pg_temp.res('25e the refused save left 40', (public._r493_allowance(ob) ->> 'limit')::int = 40);

  -- 26 Get more pictures: admin sends one request (HQ inbox + notice), again the same day = same request; staff refused
  perform pg_temp.login('b_admin@b.test');
  r := public.photo_render_request_more(50, 'big wedding season');
  perform pg_temp.login('b_admin@b.test');
  perform pg_temp.res('26 request sent once', (r ->> 'duplicate')::boolean = false and (public.photo_render_request_more(10, null) ->> 'duplicate')::boolean, r::text);
  perform pg_temp.su();
  perform pg_temp.res('27 request is in the HQ inbox for Studio B + one notice', (select count(*) from public.sales_requests s where s.org_id = ob and s.plan_code = 'photo-renders') = 1
    and exists (select 1 from public.helm_notice_outbox x where x.kind = 'sales_request' and x.ref_id = (r ->> 'id')::uuid));
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.try('select public.photo_render_request_more(10, null)');
  perform pg_temp.res('28 staff without Settings edit cannot send it', e like '42501%', e);

  -- 29 free trial still locked
  perform pg_temp.su();
  update public.studio_subscriptions set status = 'trial', trial_ends_at = current_date + 10 where org_id = ob;
  perform pg_temp.login('b_staff@b.test');
  e := pg_temp.render(qb, 1);
  perform pg_temp.login('b_admin@b.test');
  e := e || '|' || pg_temp.try('select public.photo_render_request_more(10, null)');
  perform pg_temp.res('29 free trial: render + request refused (trial lock)', e ~ '^42501 \[trial_locked\].*\|42501 \[trial_locked\]', e);

  -- 30 anon refused everywhere
  perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); perform set_config('role', 'anon', false);
  e := pg_temp.try(format('select public.hq_render_topup(%L, 5, ''anon try'')', oa)) || '|' || pg_temp.try('select public.photo_render_request_more(1, null)')
    || '|' || pg_temp.try(format('select public.hq_render_studio(%L)', oa)) || '|' || pg_temp.try('select public.hq_set_plan_renders(''starter'', 1)');
  perform pg_temp.res('30 anon refused', e ~ '^42501.*\|42501.*\|42501.*\|42501', e);
end $$;

select pg_temp.su();
select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R313-RENDER-ALLOWANCE: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R313-RENDER-ALLOWANCE: ' || count(*) filter (where result <> 'PASS') || ' FAILED' end from _rs;
rollback;
