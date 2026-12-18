-- APPLY-0476 - R298: the notification rules in one step each (the bell, the badge and every new notification get cheaper). Paste the whole file. Safe to run twice.
-- Run on STAGING first, then on LIVE. Nothing about who sees what changes: a rule is swapped only when it answers exactly like the one that is live.
-- It can take up to half a minute: every rule is compared with the live one over a long check list before it is swapped.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0476_r298_notify_flat.sql - R298 (owner, 15 Dec 2026, make everything efficient: the bell is the slowest call of the app on
-- live: 3,096 calls, 317 ms on average, never under 124 ms, 13% of all database time). Forward-only, additive, safe to run twice.
-- ASCII only.
-- REQUIRES 0054 ... 0445 (the notification catalog, the kind -> type rule, the default rule and the allowed rules as they are
-- after 0445). Paste the whole file in the Supabase SQL editor - the last statement answers one row per check.
--
-- What existed before: every time a new notification type was added, the rules below got one more layer on top (the old
-- body kept as <name>__preNNNN and called by the new one). After 14 such rounds, working out the type of ONE notification
-- kind meant 14 function calls inside each other, the catalog of types was read again from a text copy on every look-up
-- (198 times for one bell), and the question who gets a type by default went through 11 layers. The bell asks these questions a
-- few hundred times per call. That - not the size of any table - is where the time went: measured on a test studio, half
-- of one bell call was working out which types are switched off for the person, and a sixth the kind -> type rule.
--
-- In plain words:
--   The SAME rules, each written out in one step instead of many layers. Nothing about WHO sees WHAT changes.
--     1  notification_catalog()      - the finished list of 32 types as one fixed value (was: 15 layers + a text copy per request)
--     2  _notify_cat / notify_required - the same look-up in the list, one step
--     3  notify_default              - the 11 layers as one list of rules, in the same order
--     4  notify_allowed / notify_allowed_user - the same body, one step
--     5  notification_type_of        - the 14 layers as one list of rules, in the same order
--   SAFETY NET, on every database this file runs on. A new body is put in place ONLY if both are true:
--     a  the body that is live there, and every kept layer under it, has exactly the text this file knows (44 bodies, by
--        md5) - a layer nobody told this file about is never written over
--     b  the new body gives exactly the same answer as the live one for every kind / type / channel / role / studio /
--        person on the check list (every kind word any layer names on that database, every kind and channel stored in
--        notifications, odd spellings, the roles and switches of the studios with the most settings)
--   If either fails, that one function is left exactly as it was (NOTICE) and its check row at the end says false and
--   names the reason. The other functions do not depend on it.
--   The body that was live is kept once as <name>__pre0476 (server only, no app privilege).
--   FROM NOW ON a new type is added the usual way (keep the body, wrap it) - one layer on top of the one-step body.
--
-- ZERO DATA LOSS: read-only functions only. No table, column, row, index, policy or grant is changed or deleted. Arguments,
-- results, owner, security (definer / invoker), search_path and grants of the seven functions stay as they are.
-- Rollback (per function): create or replace it from the kept <name>__pre0476 body (same arguments), nothing else to undo.

-- ---- 0) preflight ------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['public.notification_catalog()', 'public._notify_cat(text)', 'public.notify_required(text,text)',
      'public.notify_default(uuid,text,text,text)', 'public.notify_allowed(uuid,text,text,text)',
      'public.notify_allowed_user(uuid,uuid,text,text)', 'public.notification_type_of(text,text)'] loop
    if to_regprocedure(f) is null then raise exception 'STOP 0476: % is missing - an earlier update is not on this database; nothing was changed', f; end if;
  end loop;
  if to_regclass('public.notifications') is null or to_regclass('public.notification_prefs') is null
     or to_regclass('public.role_access') is null or to_regclass('public.profiles') is null then
    raise exception 'STOP 0476: notifications / notification_prefs / role_access / profiles missing - this is not a Helm database; nothing was changed'; end if;
end $$;

-- ---- 1) helpers (server only) ------------------------------------------------------------------------------------------
-- the body that is live now, kept as <name>__pre0476 with no app privilege (written again each time a body is swapped, so
-- it is always the body the new one was compared with)
create or replace function public._r476_keep(p_fn text)
returns void language plpgsql volatile set search_path = '' as $$
-- r298-0476
declare v_oid oid := to_regprocedure(p_fn); v_name text; v_types text; v_def text; v_pre text; r text;
begin
  if v_oid is null then raise exception 'r298-0476: % is missing', p_fn; end if;
  select p.proname, oidvectortypes(p.proargtypes) into v_name, v_types from pg_catalog.pg_proc p where p.oid = v_oid;
  v_pre := format('public.%I(%s)', v_name || '__pre0476', v_types);
  v_def := pg_catalog.pg_get_functiondef(v_oid);
  v_def := regexp_replace(v_def, '^CREATE OR REPLACE FUNCTION public\.' || v_name || '\(', 'CREATE OR REPLACE FUNCTION public.' || v_name || '__pre0476(');
  if position(v_name || '__pre0476(' in v_def) = 0 then raise exception 'r298-0476: could not keep %', p_fn; end if;
  execute v_def;
  execute format('revoke all on function %s from public', v_pre);
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_catalog.pg_roles where rolname = r) then execute format('revoke all on function %s from %I', v_pre, r); end if;
  end loop;
end $$;

-- the check lists (read only): kinds, channels, types (long and short list), studios, roles, people
create or replace function public._r476_kinds()
returns setof text language sql stable set search_path = '' as $$
  -- r298-0476: every kind word any layer of the kind -> type rule names on THIS database, every kind stored in
  -- notifications, and odd spellings of each (upper case, spaces, a letter before / after)
  with lit as (
    select distinct m[1] as k
      from pg_catalog.pg_proc p
      join pg_catalog.pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
      cross join lateral regexp_matches(p.prosrc, '''([a-z0-9_\\%]{1,60})''', 'g') m
     where p.proname like 'notification\_type\_of%'
  ), base as (
    select replace(replace(l.k, '\', ''), '%', '') as k from lit l
    union select s.kind from (select distinct n.kind from public.notifications n) s where s.kind is not null
    union select t from unnest(array['', ' ', 'zz_unknown', 'design', 'design_', 'design_x', 'designs', 'nurture', 'nurture_', 'nurture_x',
                                     'chat', 'chat_', 'chat_x', 'payment', 'payments', 'task', 'whatsapp', 'other']) t
  )
  select null::text
  union select b.k from base b
  union select upper(b.k) from base b
  union select '  ' || b.k || ' ' from base b
  union select b.k || 'x' from base b
  union select 'x' || b.k from base b
  union select b.k || '_x' from base b;
$$;
create or replace function public._r476_channels()
returns setof text language sql stable set search_path = '' as $$
  -- r298-0476
  select c from unnest(array[null, '', 'in_app', 'email', 'sms', 'whatsapp', 'push', 'WhatsApp', ' whatsapp', 'whatsapp ', 'IN_APP']) c
  union select s.channel from (select distinct n.channel from public.notifications n) s;
$$;
create or replace function public._r476_types()
returns setof text language sql stable set search_path = '' as $$
  -- r298-0476: every type of the catalog (also in upper case and with a space), no type, an unknown type
  select null::text union select '' union select 'zz_unknown'
  union select e ->> 'type' from jsonb_array_elements(public.notification_catalog()) e
  union select upper(e ->> 'type') from jsonb_array_elements(public.notification_catalog()) e
  union select (e ->> 'type') || ' ' from jsonb_array_elements(public.notification_catalog()) e;
$$;
create or replace function public._r476_types_core()
returns setof text language sql stable set search_path = '' as $$
  -- r298-0476: the short list for the rules that also depend on studio / role / person: every type of the catalog, no
  -- type, an unknown type, one type in upper case and one with a space (a type is matched letter for letter)
  select null::text union select '' union select 'zz_unknown' union select 'TEAM_SIGNIN' union select 'pkg_payment '
  union select e ->> 'type' from jsonb_array_elements(public.notification_catalog()) e;
$$;
create or replace function public._r476_orgs()
returns setof uuid language sql stable set search_path = '' as $$
  -- r298-0476: no studio, a studio that does not exist, and the studios with the most access rows / notification switches
  select null::uuid union select '00000000-0000-4000-8000-000000000476'::uuid
  union select x.org_id from (select ra.org_id from public.role_access ra where ra.org_id is not null
                               group by ra.org_id order by count(*) desc, ra.org_id limit 2) x
  union select x.org_id from (select np.org_id from public.notification_prefs np where np.org_id is not null
                               group by np.org_id order by count(*) desc, np.org_id limit 2) x;
$$;
create or replace function public._r476_roles()
returns setof text language sql stable set search_path = '' as $$
  -- r298-0476: no role, every role, admin, an unknown role, and the roles with the most access rows / switches in the
  -- check-list studios
  select null::text union select '*' union select 'admin' union select 'zz_norole' union select ''
  union select x.role from (select ra.role from public.role_access ra where ra.org_id in (select o from public._r476_orgs() o)
                             group by ra.role order by count(*) desc, ra.role limit 6) x
  union select x.role from (select np.role from public.notification_prefs np where np.org_id in (select o from public._r476_orgs() o)
                             group by np.role order by count(*) desc, np.role limit 4) x;
$$;
create or replace function public._r476_people()
returns table(org_id uuid, user_id uuid) language sql stable set search_path = '' as $$
  -- r298-0476: nobody (also nobody of a real studio), a person who does not exist, people with their own switches, one
  -- person per role of the check-list studios, and one person asked about a studio that is not theirs
  select null::uuid, null::uuid
  union select o, null::uuid from public._r476_orgs() o
  union select o, '00000000-0000-4000-8000-000000000476'::uuid from public._r476_orgs() o
  union select x.org_id, x.user_id from (select distinct np.org_id, np.user_id from public.notification_prefs np
                                          where np.user_id is not null order by 1, 2 limit 10) x
  union select x.org_id, x.id from (select p.org_id, p.id, row_number() over (partition by p.org_id, p.role order by p.id) as rn
                                      from public.profiles p where p.org_id in (select o from public._r476_orgs() o)) x where x.rn <= 1
  union select x.o, x.id from (select o.o, p.id, row_number() over (partition by o.o order by p.id) as rn
                                 from public._r476_orgs() o(o) join public.profiles p on p.org_id is distinct from o.o) x where x.rn <= 1;
$$;

-- the bodies this file knows: for each of the seven functions, the layered body that is live after 0445 and every kept
-- layer under it (name + md5 of its text, as on a database migrated from the repo). A function is swapped only when every
-- one of them is on this database with exactly that text - a layer nobody told this file about is never written over.
create or replace function public._r476_known_list()
returns table(fn text, layer text, body_md5 text) language sql immutable set search_path = '' as $$
  -- r298-0476
  select v.fn, v.layer, v.body_md5 from (values
    ('public._notify_cat(text)', 'public._notify_cat(text)', '7c74b84cb30f7d1c89de699719c80b8f'),
    ('public.notification_catalog()', 'public.notification_catalog()', 'd0f153aa5aa262a49b6402fc2103a99e'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0383()', 'ad3793d9e4a9ed4c0b5f2a80ceecaba8'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0358()', 'a9018912f5f0aeafdb695dd843c4e42b'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0354()', 'd85d00f4706c4675ab62882b04c70432'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0329()', 'df09e36daf00fe65bf86ea38881a6b6e'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0293()', '45dd56d4d0a23e42f4f13a9e29be10c8'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0285()', 'e9c61be1fe0fac177155b7d5ac953dbb'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0283()', 'b323e39e72d5726e93e99cba3ab0cb58'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0264()', '4bec511a5c21e0440a4501d991b5c282'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0261()', 'e4dcdc0c1ea9660278a5d8651eb34c9d'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0250()', 'eb933222b1ae51c305a918d0693ac060'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0078()', 'b6130769e6ac3a8af6e4c943ad3a280c'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0069()', 'b557cd638e4d69d74cba0db36a113a65'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0058()', 'e18ef35bfd797a85398338eed1e3bdb8'),
    ('public.notification_catalog()', 'public.notification_catalog__pre0054()', 'a186bd46016418cac11e26763938365d'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of(text,text)', 'ef298be33d0eddd2feea4ef3f0d30757'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0445(text,text)', 'c9027ea30bbac0eda3b7aa5d02f0c51b'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0383(text,text)', '657822562de2e31e867bbf43f4f40c71'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0354(text,text)', '980bdc9b4c28b1659dc280633fd1a3dd'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0329(text,text)', '19f685bcf2de335fc4fa5883fef63054'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0285(text,text)', '2241c0631c31e3e034bef42ea1c0e2aa'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0283(text,text)', 'efdb64cfd9b61265ff71c1ea7a6a7a77'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0264(text,text)', 'd91057a6c04c442486abca230c95df83'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0261(text,text)', '1beb98eb50802a095904e1a2ab21512d'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0250(text,text)', '9a0b49f87f524db2c3810ba925b0be28'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0078(text,text)', 'bbb1611b5ee6d0dfdfbf237a4e607ba1'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0069(text,text)', '75495973c1d4fc28a43e8671c0504d38'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0058(text,text)', 'e7d685ce8568631f21eb36e3a672f73a'),
    ('public.notification_type_of(text,text)', 'public.notification_type_of__pre0054(text,text)', '50f2d7ccaad20ffc4ef93559902ef6b6'),
    ('public.notify_allowed(uuid,text,text,text)', 'public.notify_allowed(uuid,text,text,text)', '621891749a3efd7bfdb3c7f9944d56ca'),
    ('public.notify_allowed_user(uuid,uuid,text,text)', 'public.notify_allowed_user(uuid,uuid,text,text)', '59c8fe7d9fc402b6ebb66803d7a4a613'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default(uuid,text,text,text)', '0dfc963f4dfdf417623a5d2f2ca734d1'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0383(uuid,text,text,text)', '0ecf84bc8722a42cef351af50eb1acf6'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0354(uuid,text,text,text)', '6969f20b8f397d76bc528f6ffa3ce341'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0329(uuid,text,text,text)', 'db4ff66a74ec5492935f81661f721b28'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0285(uuid,text,text,text)', '661fd46efa6b711a88f5a627b520600d'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0283(uuid,text,text,text)', '04f8f11ad97daeb88074887e80fd694e'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0261(uuid,text,text,text)', '547a9032fa02b07badbc193b4139616f'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0078(uuid,text,text,text)', '99473adf5736252bca1864757ffcecaa'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0069(uuid,text,text,text)', 'c7f0708ea5373fab930876cbacabf928'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0058(uuid,text,text,text)', 'fdd18a09090d8787914ee6f8c6d4d7ec'),
    ('public.notify_default(uuid,text,text,text)', 'public.notify_default__pre0054(uuid,text,text,text)', '5a5c7281ab418e25a7c4c21da1c0c11e'),
    ('public.notify_required(text,text)', 'public.notify_required(text,text)', '10a538a00f2f5a68db6a07045c294b82')
  ) v(fn, layer, body_md5);
$$;
-- the first layer of a function that is missing or has another text here (null = all known, the one-step body may go in)
create or replace function public._r476_unknown(p_fn text)
returns text language sql stable set search_path = '' as $$
  -- r298-0476
  select case when not exists (select 1 from public._r476_known_list() k where k.fn = p_fn) then coalesce(p_fn, '?')
              else (select k.layer from public._r476_known_list() k
                     where k.fn = p_fn
                       and not exists (select 1 from pg_catalog.pg_proc p where p.oid = to_regprocedure(k.layer) and md5(p.prosrc) = k.body_md5)
                     order by k.layer limit 1) end;
$$;
-- one line for the check rows: why a function is not the one-step body (empty when it is)
create or replace function public._r476_why(p_fn text)
returns text language sql stable set search_path = '' as $$
  -- r298-0476
  select case
    when position('r298-0476' in coalesce((select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(p_fn)), '')) > 0 then ''
    when public._r476_unknown(p_fn) is not null then ' - LEFT AS IT WAS: ' || public._r476_unknown(p_fn) || ' is not the body this file knows'
    else ' - LEFT AS IT WAS: an answer differed from the live body (see the NOTICE lines of this run)' end;
$$;

-- the comparison of each function with its kept body: how many answers differ over the check list (0 = the same)
create or replace function public._r476_diff_sql(p_fn text)
returns text language sql immutable set search_path = '' as $$
  -- r298-0476
  select case p_fn
    when 'public.notification_catalog()' then $q$
    select case when public.notification_catalog() = public.notification_catalog__pre0476()
                 and public.notification_catalog()::text = public.notification_catalog__pre0476()::text then 0 else 1 end
$q$
    when 'public._notify_cat(text)' then $q$
    select count(*) from public._r476_types() t
     where public._notify_cat(t) is distinct from public._notify_cat__pre0476(t)
$q$
    when 'public.notify_required(text,text)' then $q$
    select count(*) from public._r476_types() t cross join public._r476_channels() c
     where public.notify_required(t, c) is distinct from public.notify_required__pre0476(t, c)
$q$
    when 'public.notify_default(uuid,text,text,text)' then $q$
    select count(*) from public._r476_orgs() o cross join public._r476_roles() r cross join public._r476_types_core() t
      cross join unnest(array[null, 'in_app', 'email', 'sms']) c
     where public.notify_default(o, r, t, c) is distinct from public.notify_default__pre0476(o, r, t, c)
$q$
    when 'public.notify_allowed(uuid,text,text,text)' then $q$
    select count(*) from public._r476_orgs() o cross join public._r476_roles() r cross join public._r476_types_core() t
      cross join unnest(array[null, 'in_app', 'email', 'sms']) c
     where public.notify_allowed(o, r, t, c) is distinct from public.notify_allowed__pre0476(o, r, t, c)
$q$
    when 'public.notify_allowed_user(uuid,uuid,text,text)' then $q$
    select count(*) from public._r476_people() u cross join public._r476_types_core() t
      cross join unnest(array[null, 'in_app', 'email', 'sms']) c
     where public.notify_allowed_user(u.org_id, u.user_id, t, c) is distinct from public.notify_allowed_user__pre0476(u.org_id, u.user_id, t, c)
$q$
    when 'public.notification_type_of(text,text)' then $q$
    select count(*) from public._r476_kinds() k cross join public._r476_channels() c
     where public.notification_type_of(k, c) is distinct from public.notification_type_of__pre0476(k, c)
$q$
  end;
$$;
-- true when the function is the one-step body AND answers like its kept body over the check list (read only, any error = false)
create or replace function public._r476_same(p_fn text)
returns boolean language plpgsql stable set search_path = '' as $$
-- r298-0476
declare v_bad bigint;
begin
  if to_regprocedure(p_fn) is null or public._r476_diff_sql(p_fn) is null then return false; end if;
  if position('r298-0476' in coalesce((select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(p_fn)), '')) = 0 then return false; end if;
  begin
    execute public._r476_diff_sql(p_fn) into v_bad;
  exception when others then return false;
  end;
  return coalesce(v_bad, 1) = 0;
end $$;

-- puts ONE new body in place when - and only when - (1) the live body and every layer under it are the ones this file
-- knows (_r476_unknown) and (2) the new body answers exactly like the live one over the check list
--   p_fn   the function, p_new  its new definition (create or replace, must carry the r298-0476 marker)
-- The comparison is _r476_diff_sql(p_fn): <name> (new) against <name>__pre0476 (the body live before).
-- Any difference or error: the swap is undone (the inner block is one savepoint), NOTICE, answer unchanged.
create or replace function public._r476_install(p_fn text, p_new text)
returns text language plpgsql volatile set search_path = '' as $$
-- r298-0476
declare v_oid oid := to_regprocedure(p_fn); v_bad bigint; v_u text;
begin
  if v_oid is null then return 'missing'; end if;
  if position('r298-0476' in coalesce((select p.prosrc from pg_catalog.pg_proc p where p.oid = v_oid), '')) > 0 then return 'already'; end if;
  v_u := public._r476_unknown(p_fn);
  if v_u is not null then
    raise notice '0476: % left unchanged (% is not the body this file knows)', p_fn, v_u;
    return 'unchanged';
  end if;
  begin
    perform public._r476_keep(p_fn);
    execute p_new;
    if position('r298-0476' in coalesce((select p.prosrc from pg_catalog.pg_proc p where p.oid = to_regprocedure(p_fn)), '')) = 0 then
      raise exception 'the new body did not replace %', p_fn; end if;
    execute public._r476_diff_sql(p_fn) into v_bad;
    if coalesce(v_bad, 1) <> 0 then raise exception '% answers differ from the live body', coalesce(v_bad, -1); end if;
  exception when others then
    raise notice '0476: % left unchanged (%)', p_fn, sqlerrm;
    return 'unchanged';
  end;
  return 'flat';
end $$;

do $$ declare f text; r text; begin
  foreach f in array array['public._r476_keep(text)', 'public._r476_kinds()', 'public._r476_channels()', 'public._r476_types()',
                           'public._r476_types_core()', 'public._r476_orgs()', 'public._r476_roles()', 'public._r476_people()', 'public._r476_known_list()', 'public._r476_unknown(text)', 'public._r476_why(text)',
                           'public._r476_diff_sql(text)', 'public._r476_same(text)', 'public._r476_install(text,text)'] loop
    execute format('revoke all on function %s from public', f);
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_catalog.pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
end $$;

-- ---- 2) the catalog: the finished list as one fixed value -----------------------------------------------------------------
do $do$ declare v text; begin
  v := public._r476_install('public.notification_catalog()', $new$
create or replace function public.notification_catalog()
returns jsonb language plpgsql immutable security definer set search_path = '' as $f$
-- r298-0476: the finished list of the 32 types as ONE fixed value = what the layers 0054, 0058, 0069, 0078, 0250, 0261,
-- 0264, 0283, r35-0285, r52-notif-0293, r121-0329, r156-0354, r163-0358 and r205-0383 put together (kept body:
-- notification_catalog__pre0476). A new type: keep this body and add the type on top, as before.
begin
  return $cat$[
    {"type": "approval_link", "gated": [], "group": "Sales", "label": "Approval link sent", "money": false, "audience": "client", "channels": ["in_app", "sms"], "required": ["sms"], "description": "The client was sent the link to review and approve their quote."},
    {"type": "otp", "gated": [], "group": "Sales", "label": "Approval code (OTP) sent", "money": false, "audience": "client", "channels": ["in_app", "sms"], "required": ["sms"], "description": "A one-time code was texted to the client so they can approve the quote."},
    {"type": "whatsapp_message", "gated": [], "group": "Sales", "label": "WhatsApp message sent", "money": false, "audience": "client", "channels": ["in_app", "whatsapp"], "required": ["whatsapp"], "description": "A teammate sent a WhatsApp message (event update, reminder or crew note) from Helm."},
    {"type": "nurture_greeting", "gated": [], "group": "Sales", "label": "Birthday / anniversary greeting", "money": false, "audience": "client", "channels": ["in_app", "email"], "required": ["email"], "description": "A greeting e-mail was queued for a past client's birthday or anniversary (Nurture)."},
    {"type": "design_update", "gated": [], "group": "Planning", "label": "Design stage changed", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "An event's design moved to a new stage (draft, revision, approved and so on)."},
    {"type": "task_assigned", "gated": ["sms"], "group": "Planning", "label": "Tasks assigned", "money": false, "audience": "staff", "channels": ["in_app", "sms"], "required": [], "description": "Tasks were assigned to a crew member or outsourced to a vendor; they are texted their work link."},
    {"type": "task_update", "gated": [], "group": "Operations", "label": "Task accepted / started / done", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "A crew member accepted, rejected, started or completed a task from their work link."},
    {"type": "task_reminder", "gated": ["sms"], "group": "Operations", "label": "Task reminder", "money": false, "audience": "staff", "channels": ["in_app", "sms"], "required": [], "description": "A repeating reminder text to the person who owns an open task."},
    {"type": "task_due", "gated": ["sms"], "group": "Operations", "label": "Task due", "money": false, "audience": "staff", "channels": ["in_app", "sms"], "required": [], "description": "A task reached its start time; the person who owns it is texted."},
    {"type": "payment_link", "gated": [], "group": "Finance", "label": "Payment link sent", "money": true, "audience": "client", "channels": ["in_app", "sms"], "required": ["sms"], "description": "The client was texted a link to pay."},
    {"type": "payment_reminder", "gated": [], "group": "Finance", "label": "Payment reminder sent", "money": true, "audience": "client", "channels": ["in_app", "sms"], "required": ["sms"], "description": "A teammate sent the client a reminder that a payment is due."},
    {"type": "payment_receipt", "gated": [], "group": "Finance", "label": "Payment receipt", "money": true, "audience": "client", "channels": ["in_app", "email", "sms"], "required": ["email", "sms"], "description": "The client was sent a receipt after paying."},
    {"type": "advance_paid", "gated": ["email"], "group": "Finance", "label": "Payment received (studio e-mail)", "money": true, "audience": "studio", "channels": ["in_app", "email"], "required": [], "description": "An e-mail to your studio inbox when a payment is recorded or paid online."},
    {"type": "payment_reconcile", "gated": [], "group": "Finance", "label": "Payment needs attention", "money": true, "audience": "studio", "channels": ["in_app", "email"], "required": ["email"], "description": "An online payment could not be applied to its event automatically (refund or match it by hand)."},
    {"type": "chat_message", "gated": [], "group": "Chat", "label": "Chat messages", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "Unread direct, group and Everyone messages shown in the bell."},
    {"type": "other", "gated": [], "group": "System", "label": "Other updates", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "Any other event activity Helm logs for your studio."},
    {"type": "security_alert", "gated": ["email"], "group": "Security", "label": "Security alerts (Helm HQ only)", "money": false, "audience": "hq", "channels": ["in_app", "email"], "required": [], "description": "Security alerts go to the Helm team only (Helm HQ). Studio members do not receive them."},
    {"type": "billing_trial", "gated": [], "group": "Billing", "label": "Free trial reminders", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "Your Helm free trial ends in 7, 3 or 1 day(s), or has ended. Admins only by default."},
    {"type": "pkg_selected", "gated": ["whatsapp"], "group": "Sales", "label": "Client picked a package", "money": false, "audience": "staff", "channels": ["in_app", "whatsapp"], "required": [], "description": "A client chose a menu package and guest count from their booklet. Shown to roles with Package review access."},
    {"type": "pkg_accepted", "gated": [], "group": "Sales", "label": "Package accepted", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "A reviewer accepted a client's package choice; the updated quote was sent to the client."},
    {"type": "pkg_declined", "gated": [], "group": "Sales", "label": "Package declined", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "A reviewer declined a client's package choice (with a reason)."},
    {"type": "pkg_payment", "gated": ["whatsapp"], "group": "Finance", "label": "Package payment received", "money": true, "audience": "staff", "channels": ["in_app", "whatsapp"], "required": [], "description": "A payment was received on an event priced from a client package. Shown to roles with Package payments access."},
    {"type": "inventory_low_stock", "gated": ["whatsapp"], "group": "Operations", "label": "Low stock on an event date", "money": false, "audience": "staff", "channels": ["in_app", "whatsapp"], "required": [], "description": "Events on the same date need more of an inventory item than the studio owns (reservations, layout needs and check-outs). Shown to roles with Inventory access."},
    {"type": "client_follow_up", "gated": [], "group": "Sales", "label": "Client follow-up sent", "money": false, "audience": "client", "channels": ["in_app", "email", "whatsapp"], "required": ["email", "whatsapp"], "description": "An automatic, polite follow-up went to a client who opened their booklet or quote but has not approved yet."},
    {"type": "client_link_viewed", "gated": [], "group": "Sales", "label": "Client opened their link", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "Your client opened their proposal, quotation or booklet for the first time (and, if switched on in Control Center, later visits). Shown to roles with Quotes access."},
    {"type": "client_view_followup", "gated": [], "group": "Sales", "label": "Viewed but not approved", "money": false, "audience": "staff", "channels": ["in_app"], "required": [], "description": "A client opened their link some days ago and has not approved yet - the quote's owner and the admins get a reminder with a one-tap Send a nudge."},
    {"type": "payment_overdue", "gated": [], "group": "Finance", "label": "Client payment overdue", "money": true, "audience": "studio", "channels": ["in_app"], "required": [], "description": "A client's scheduled payment is past its due date and not fully paid yet (one notice per payment, the day after it was due)."},
    {"type": "team_safety", "gated": [], "group": "Team", "label": "Team and owner changes", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "An admin will be removed or changed (24-hour wait), an admin change was cancelled or done, or the studio owner changed. Admins only by default."},
    {"type": "studio_security", "gated": [], "group": "System", "label": "Payment details and sensitive settings", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "Payment details (UPI / bank) changed, cancelled or live; reply-to or business e-mail, online-payment keys, money access, admins added or removed, two-step turned off. Admins only."},
    {"type": "plan_active", "gated": [], "group": "Billing", "label": "Plan active", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "Helm made your paid plan active (plan, billing, next renewal). Admins only by default."},
    {"type": "wa_templates", "gated": [], "group": "Studio", "label": "WhatsApp templates", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "Meta finished reviewing the WhatsApp message templates (all approved, or which ones were rejected and why), a template category changed, or the number health dropped. Admins only by default."},
    {"type": "team_signin", "gated": [], "group": "Team", "label": "Teammate sign-ins", "money": false, "audience": "studio", "channels": ["in_app"], "required": [], "description": "A teammate signed in (first sign-in each day by default, or every sign-in; set in Settings -> Notifications -> Teammate sign-ins). Owner and admins only."}
  ]$cat$::jsonb;
end $f$
$new$);
  raise notice '0476: notification_catalog - %', v;
end $do$;

-- ---- 3) the look-up in the catalog ---------------------------------------------------------------------------------------
do $do$ declare v text; begin
  v := public._r476_install('public._notify_cat(text)', $new$
create or replace function public._notify_cat(p_type text)
returns jsonb language plpgsql immutable set search_path = '' as $f$
-- r298-0476: the same look-up (notification-prefs-0036 body), one step
begin
  return (select e from jsonb_array_elements(public.notification_catalog()) e where e ->> 'type' = p_type limit 1);
end $f$
$new$);
  raise notice '0476: _notify_cat - %', v;
  v := public._r476_install('public.notify_required(text,text)', $new$
create or replace function public.notify_required(p_type text, p_channel text)
returns boolean language plpgsql immutable set search_path = '' as $f$
-- r298-0476: the same rule (notification-prefs-0036 body), one step
begin
  return coalesce((public._notify_cat(p_type) -> 'required') ? coalesce(p_channel, ''), false);
end $f$
$new$);
  raise notice '0476: notify_required - %', v;
end $do$;

-- ---- 4) the default rule: the 11 layers as one list, same order ----------------------------------------------------------
do $do$ declare v text; begin
  v := public._r476_install('public.notify_default(uuid,text,text,text)', $new$
create or replace function public.notify_default(p_org uuid, p_role text, p_type text, p_channel text)
returns boolean language plpgsql stable security definer set search_path = '' as $f$
-- r298-0476: who gets a type when nobody chose - the layers r205-0383 (team_signin), r156-0354 (wa_templates), r121-0329
-- (plan_active), r35-0285 (studio_security), r33-0283 (team_safety), r23-link-views-0261, comms-0078, package-flow-0069,
-- trial-reminders-0058, security-alerts-0054 and the 0036 base, in that order, as one list (kept body: notify_default__pre0476)
begin
  return case
    when p_type in ('team_signin', 'wa_templates', 'plan_active', 'studio_security', 'team_safety')
      then coalesce(p_role = 'admin', false) and p_channel = 'in_app'
    when p_type in ('client_link_viewed', 'client_view_followup') then
      coalesce(p_role = 'admin', false) or coalesce(p_role = '*', false)
      or exists (select 1 from public.role_access ra where ra.org_id = p_org and ra.role = p_role and ra.can_view and ra.area = 'quotes')
    when p_type in ('inventory_low_stock', 'client_follow_up') then
      coalesce(p_role = 'admin', false) or coalesce(p_role = '*', false)
      or exists (select 1 from public.role_access ra where ra.org_id = p_org and ra.role = p_role and ra.can_view
                   and ra.area = case when p_type = 'inventory_low_stock' then 'inventory' else 'quotes' end)
    when p_type in ('pkg_selected', 'pkg_accepted', 'pkg_declined', 'pkg_payment') then
      coalesce(p_role = 'admin', false) or coalesce(p_role = '*', false)
      or exists (select 1 from public.role_access ra where ra.org_id = p_org and ra.role = p_role and ra.can_view
                   and ra.area = case when p_type = 'pkg_payment' then 'pkg_payments' else 'pkg_review' end)
    when p_type = 'billing_trial' then coalesce(p_role = 'admin', false) and p_channel = 'in_app'
    when p_type = 'security_alert' and p_channel = 'in_app' then coalesce(p_role = 'admin', false)
    when public.notify_required(p_type, p_channel) then true
    when p_channel = 'in_app' and coalesce((public._notify_cat(p_type) ->> 'money')::boolean, false) then
      coalesce(p_role = 'admin', false)
      or exists (select 1 from public.role_access ra
                  where ra.org_id = p_org and ra.role = p_role and ra.area = 'finance' and ra.can_view)
    else true end;
end $f$
$new$);
  raise notice '0476: notify_default - %', v;
end $do$;

-- ---- 5) the allowed rules: same bodies, one step -------------------------------------------------------------------------
do $do$ declare v text; begin
  v := public._r476_install('public.notify_allowed(uuid,text,text,text)', $new$
create or replace function public.notify_allowed(p_org uuid, p_role text, p_type text, p_channel text)
returns boolean language plpgsql stable security definer set search_path = '' as $f$
-- r298-0476: the same rule (notification-prefs-0036 body: required, else the switch of the role, else the switch for every role, else
-- the default), one step
begin
  return case when public.notify_required(p_type, p_channel) then true else coalesce(
    (select np.enabled from public.notification_prefs np
      where np.org_id = p_org and np.user_id is null and np.role = coalesce(p_role, '*')
        and np.type = p_type and np.channel = p_channel),
    (select np.enabled from public.notification_prefs np
      where np.org_id = p_org and np.user_id is null and np.role = '*'
        and np.type = p_type and np.channel = p_channel),
    public.notify_default(p_org, coalesce(p_role, '*'), p_type, p_channel)) end;
end $f$
$new$);
  raise notice '0476: notify_allowed - %', v;
  v := public._r476_install('public.notify_allowed_user(uuid,uuid,text,text)', $new$
create or replace function public.notify_allowed_user(p_org uuid, p_user uuid, p_type text, p_channel text)
returns boolean language plpgsql stable security definer set search_path = '' as $f$
-- r298-0476: the same rule (notification-prefs-0036 body: required, else the own switch of the person, else the role rule), one step
begin
  return case when public.notify_required(p_type, p_channel) then true else coalesce(
    (select np.enabled from public.notification_prefs np
      where np.org_id = p_org and np.user_id = p_user and np.type = p_type and np.channel = p_channel),
    public.notify_allowed(p_org, (select p.role from public.profiles p where p.id = p_user and p.org_id = p_org),
                          p_type, p_channel)) end;
end $f$
$new$);
  raise notice '0476: notify_allowed_user - %', v;
end $do$;

-- ---- 6) the kind -> type rule: the 14 layers as one list, same order -----------------------------------------------------
do $do$ declare v text; begin
  v := public._r476_install('public.notification_type_of(text,text)', $new$
create or replace function public.notification_type_of(p_kind text, p_channel text default null)
returns text language plpgsql immutable security definer set search_path = '' as $f$
-- r298-0476: the type of a notification kind - the layers r258-0445 (payment_followup / payment_claimed), r205-0383,
-- r156-0354, r121-0329, r35-0285, r33-0283, pay-schedule-0264, r23-link-views-0261, r21-secnotice-0250, comms-0078,
-- package-flow-0069, trial-reminders-0058, security-alerts-0054 and the 0036 base, in that order, as one list
-- (kept body: notification_type_of__pre0476). A new kind: keep this body and add the kind on top, as before.
declare k text := lower(btrim(coalesce(p_kind, '')));
begin
  return case
    when k in ('payment_followup', 'payment_claimed') then 'payment_overdue'
    when k in ('team_signin', 'wa_templates', 'plan_active', 'studio_security', 'team_safety', 'payment_overdue',
               'client_link_viewed', 'client_view_followup', 'security_alert', 'inventory_low_stock', 'client_follow_up',
               'pkg_selected', 'pkg_accepted', 'pkg_declined', 'pkg_payment') then k
    when k = 'trial_reminder' then 'billing_trial'
    when k in ('approval_link', 'otp', 'payment_link', 'payment_reminder', 'payment_receipt', 'advance_paid',
               'payment_reconcile', 'task_assigned', 'task_reminder', 'task_due') then k
    when k in ('payment', 'payment_received') then 'payment_receipt'
    when k in ('task_accept', 'task_reject', 'task_start', 'task_complete') then 'task_update'
    when k like 'design\_%' then 'design_update'
    when k like 'nurture\_%' then 'nurture_greeting'
    when k like 'chat\_%' then 'chat_message'
    when coalesce(p_channel, '') = 'whatsapp' then 'whatsapp_message'
    else 'other' end;
end $f$
$new$);
  raise notice '0476: notification_type_of - %', v;
end $do$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true ---------------------------------------------------------------------------
-- A row 01 to 07 that says false: that one rule was left exactly as it was (still correct, only not faster). The row
-- names the reason - send it to Claude.
select c.item, c.ok from (values
  ('01 the list of notification types is the one-step version' || public._r476_why('public.notification_catalog()'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notification_catalog()')), '')) > 0),
  ('02 the look-up of one type is the one-step version' || public._r476_why('public._notify_cat(text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public._notify_cat(text)')), '')) > 0),
  ('03 the rule which channels cannot be switched off is the one-step version' || public._r476_why('public.notify_required(text,text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notify_required(text,text)')), '')) > 0),
  ('04 the rule who gets a type when nobody chose is the one-step version' || public._r476_why('public.notify_default(uuid,text,text,text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notify_default(uuid,text,text,text)')), '')) > 0),
  ('05 the rule for a role is the one-step version' || public._r476_why('public.notify_allowed(uuid,text,text,text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notify_allowed(uuid,text,text,text)')), '')) > 0),
  ('06 the rule for one person is the one-step version' || public._r476_why('public.notify_allowed_user(uuid,uuid,text,text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notify_allowed_user(uuid,uuid,text,text)')), '')) > 0),
  ('07 the which-type rule (kind of a notification to its type) is the one-step version' || public._r476_why('public.notification_type_of(text,text)'), position('r298-0476' in coalesce((select p.prosrc from pg_proc p where p.oid = to_regprocedure('public.notification_type_of(text,text)')), '')) > 0),
  ('08 checked again now: the type list, the look-up, the cannot-switch-off rule and the which-type rule answer exactly like the kept ones',
      public._r476_same('public.notification_catalog()') and public._r476_same('public._notify_cat(text)')
      and public._r476_same('public.notify_required(text,text)') and public._r476_same('public.notification_type_of(text,text)')),
  ('09 the rules that were live are kept, server only (no app role may run them)',
      (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
          and p.proname in ('notification_catalog__pre0476', '_notify_cat__pre0476', 'notify_required__pre0476', 'notify_default__pre0476',
                            'notify_allowed__pre0476', 'notify_allowed_user__pre0476', 'notification_type_of__pre0476')
          and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
          and not has_function_privilege('service_role', p.oid, 'execute')) = 7),
  ('10 who may run the rules is unchanged (signed-in people: the type list and the which-type rule only - nobody signed out)',
      has_function_privilege('authenticated', 'public.notification_type_of(text,text)', 'execute')
      and has_function_privilege('authenticated', 'public.notification_catalog()', 'execute')
      and not has_function_privilege('authenticated', 'public.notify_default(uuid,text,text,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.notify_allowed(uuid,text,text,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.notify_allowed_user(uuid,uuid,text,text)', 'execute')
      and not has_function_privilege('authenticated', 'public._notify_cat(text)', 'execute')
      and not has_function_privilege('authenticated', 'public.notify_required(text,text)', 'execute')
      and not has_function_privilege('anon', 'public.notification_type_of(text,text)', 'execute')
      and not has_function_privilege('anon', 'public.notification_catalog()', 'execute')),
  ('11 the check helpers are server only (no app role may run them)',
      (select count(*) = 14 and bool_and(not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
                                        and not has_function_privilege('service_role', p.oid, 'execute'))
         from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '\_r476\_%')),
  ('12 the type list has every type once and the rules answer (a payment follow-up counts as payment overdue)',
      (select count(*) = count(distinct e ->> 'type') and count(*) >= 32 from jsonb_array_elements(public.notification_catalog()) e)
      and public.notification_type_of('payment_followup', 'in_app') = 'payment_overdue'
      and public.notify_required('otp', 'sms') and not public.notify_required('task_update', 'in_app'))
) c(item, ok);
commit;
