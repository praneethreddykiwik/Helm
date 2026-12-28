-- APPLY-0501 - E2E-1226 LINKS-03: the invitation RSVP limit and "link viewed" records use the address the platform saw, never
-- the first x-forwarded-for value (which the caller can type).
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0497. STAGING first, then HELM-PROD-MUMBAI.
-- No table, constraint or stored row is changed. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0501_e2e_link_ip.sql - E2E-1226 LINKS-03 (27 Dec 2026): the invitation RSVP limit and the "link viewed" records use the
-- address the PLATFORM saw, never the first x-forwarded-for value (which the caller can type).
-- Forward-only, additive, safe to run twice. ASCII only. No table, column, policy or stored row is changed.
-- REQUIRES 0261 (_lv261_req) + 0298 (_r57_trusted_ip).
--
-- In plain words:
--   1. public._lv261_req() answered the caller's IP as cf-connecting-ip, else the FIRST x-forwarded-for entry. Proxies APPEND to
--      x-forwarded-for, so that first entry is whatever the caller sent: a script could send a new made-up address with every
--      call and never reach the "30 RSVPs an hour per network" limit of a published invitation (public_invite_rsvp, 0284, via
--      _r34_ip_hash), and could fake the address on "link viewed" records (0261).
--   2. It now takes the address from public._r57_trusted_ip() (0298): cf-connecting-ip, else the LAST x-forwarded-for hop that
--      is not an internal address, else x-real-ip - the same helper the crew link, sign-in and HQ limits already use (0298,
--      0336). Same name, same arguments, same answer shape {ua, ip}; the user agent part is unchanged.
--   Where Cloudflare sets cf-connecting-ip (production) the answer is the same as before. Nothing else changes: the limits
--   per invitation (30 an hour per network, 400 a day, 3000 in all) stay as they are.
-- ZERO DATA LOSS: only this one function body is re-issued (CREATE OR REPLACE). It stays closed to every app role.
-- Note: running APPLY-0261 again puts the old body back - run APPLY-0501 again after it.
-- ROLLBACK (manual, only if ever needed): re-issue public._lv261_req() from 0261_client_link_views.sql.

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$ begin
  if to_regprocedure('public._lv261_req()') is null then raise exception 'STOP 0501: public._lv261_req is missing (0261 not applied)'; end if;
  if to_regprocedure('public._r57_trusted_ip()') is null then raise exception 'STOP 0501: public._r57_trusted_ip is missing (0298 not applied)'; end if;
end $$;

-- ---- 1) the caller's user agent + the trusted IP ----------------------------------------------------------------------------------
create or replace function public._lv261_req()
returns jsonb language plpgsql stable set search_path = '' as $$
-- r23-link-views-0261, e2e1226-0501 (LINKS-03): the IP is the address the platform saw (_r57_trusted_ip), never the
-- first x-forwarded-for entry the caller can type
declare h jsonb; v_ip text; v_ua text;
begin
  begin h := nullif(current_setting('request.headers', true), '')::jsonb; exception when others then h := null; end;
  v_ua := left(coalesce(h ->> 'user-agent', ''), 400);
  begin
    v_ip := public._r57_trusted_ip();
    if v_ip is not null and v_ip <> '' then v_ip := host(v_ip::inet); else v_ip := null; end if;
  exception when others then v_ip := null;
  end;
  return jsonb_build_object('ua', v_ua, 'ip', v_ip);
end $$;

-- ---- 2) grants: internal, as in 0261 -----------------------------------------------------------------------------------------------
revoke all on function public._lv261_req() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then execute 'revoke all on function public._lv261_req() from anon'; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'revoke all on function public._lv261_req() from authenticated'; end if;
end $$;

-- ---- 3) this update's number (helm_schema_version) --------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (501, '0501_e2e_link_ip') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 _lv261_req exists, reads the trusted address (_r57_trusted_ip) and no app role may call it' as check,
  to_regprocedure('public._lv261_req()') is not null
  and position('_r57_trusted_ip()' in pg_get_functiondef('public._lv261_req()'::regprocedure)) > 0
  and position('split_part' in pg_get_functiondef('public._lv261_req()'::regprocedure)) = 0
  and not has_function_privilege('anon', 'public._lv261_req()', 'execute')
  and not has_function_privilege('authenticated', 'public._lv261_req()', 'execute') as ok
union all select '02 the RSVP network key reads _lv261_req (0284 unchanged)',
  position('_lv261_req()' in pg_get_functiondef('public._r34_ip_hash()'::regprocedure)) > 0
union all select '03 the RSVP page is still open to visitors',
  has_function_privilege('anon', 'public.public_invite_rsvp(text, jsonb)', 'execute')
union all select '04 this update is recorded (helm_schema_markers 501)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 501);
