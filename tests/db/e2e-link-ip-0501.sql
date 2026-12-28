-- e2e-link-ip-0501.sql - E2E-1226 LINKS-03: the invitation RSVP limit and "link viewed" records use the address the platform
-- saw, never the first x-forwarded-for value. Proves: 0501 applied twice; _lv261_req answers the same IP as _r57_trusted_ip
-- (cf-connecting-ip first, else the LAST non-internal x-forwarded-for hop, else x-real-ip); a made-up first hop no longer
-- changes the RSVP network key (_r34_ip_hash); the user agent part is unchanged; the helper stays closed to app roles; nothing
-- stored changes. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
-- everything (both runs of 0501 too) is inside ONE transaction that is rolled back at the end: safe on a shared lab database
begin;
set client_min_messages = error;
\ir ../../supabase/migrations/0501_e2e_link_ip.sql
\ir ../../supabase/migrations/0501_e2e_link_ip.sql
set client_min_messages = warning;
create temp table _rs(name text, result text);
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
create or replace function pg_temp.hdr(p jsonb) returns void language plpgsql as $$
begin perform set_config('request.headers', p::text, true); end $$;
create temp table _md5 as select
  (select md5(coalesce(string_agg(r::text, '|' order by r.id), '')) from public.event_site_rsvps r) as rsvps;

do $$ declare a text; b text; begin
  perform pg_temp.res('01 applied twice: _lv261_req exists, reads _r57_trusted_ip, closed to app roles',
    to_regprocedure('public._lv261_req()') is not null
    and position('_r57_trusted_ip()' in pg_get_functiondef('public._lv261_req()'::regprocedure)) > 0
    and position('split_part' in pg_get_functiondef('public._lv261_req()'::regprocedure)) = 0
    and not has_function_privilege('anon', 'public._lv261_req()', 'execute')
    and not has_function_privilege('authenticated', 'public._lv261_req()', 'execute'));

  -- the realistic attack: a typed first hop, then the real address the platform appended, then the internal proxy
  perform pg_temp.hdr('{"x-forwarded-for": "203.0.113.7, 198.51.100.20, 172.18.0.5", "user-agent": "UA-test/1"}');
  a := public._r34_ip_hash();
  perform pg_temp.res('02 a typed first hop is ignored: the IP is the last non-internal hop',
    public._lv261_req() ->> 'ip' = '198.51.100.20' and public._lv261_req() ->> 'ip' = public._r57_trusted_ip(),
    coalesce(public._lv261_req() ->> 'ip', 'null'));
  perform pg_temp.res('03 the user agent is still read', public._lv261_req() ->> 'ua' = 'UA-test/1');
  perform pg_temp.hdr('{"x-forwarded-for": "203.0.113.99, 198.51.100.20, 172.18.0.5"}');
  b := public._r34_ip_hash();
  perform pg_temp.res('04 rotating the typed first hop keeps the same RSVP network key (the limit holds)',
    a is not null and a = b, coalesce(a, 'null') || ' vs ' || coalesce(b, 'null'));
  perform pg_temp.hdr('{"x-forwarded-for": "203.0.113.99, 198.51.100.21, 172.18.0.5"}');
  perform pg_temp.res('05 a different real network still gets its own key', public._r34_ip_hash() is distinct from a);

  perform pg_temp.hdr('{"cf-connecting-ip": "192.0.2.44", "x-forwarded-for": "203.0.113.7, 198.51.100.20"}');
  perform pg_temp.res('06 cf-connecting-ip still wins (production answer unchanged)', public._lv261_req() ->> 'ip' = '192.0.2.44');
  perform pg_temp.hdr('{"x-real-ip": "192.0.2.55"}');
  perform pg_temp.res('07 x-real-ip when nothing else', public._lv261_req() ->> 'ip' = '192.0.2.55');
  perform pg_temp.hdr('{"x-forwarded-for": "not-an-ip"}');
  perform pg_temp.res('08 garbage gives no IP (null), never an error',
    public._lv261_req() ->> 'ip' is null and public._r34_ip_hash() is null);
  perform set_config('request.headers', '', true);
  perform pg_temp.res('09 no headers at all: no IP, empty user agent',
    public._lv261_req() = '{"ip": null, "ua": ""}'::jsonb);
end $$;

-- zero data loss: a third run changes no RSVP row
set client_min_messages = error;
\ir ../../supabase/migrations/0501_e2e_link_ip.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.res('10 a third run changes no RSVP row',
    (select md5(coalesce(string_agg(r::text, '|' order by r.id), '')) from public.event_site_rsvps r) = (select rsvps from _md5));
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 and count(*) = 10 then 'E2E-LINK-IP-0501: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'E2E-LINK-IP-0501: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
