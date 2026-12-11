-- r284-invite-passcode-0468.sql -- 0468: the OPTIONAL invitation passcode (R284; the parked R40 work on today's main + the follow-ups).
-- Off (the default) = every public door answers exactly as before; on = the invitation, link state, RSVP, reveal and the photo checks
-- refuse without a valid server-signed proof; right / wrong passcode; only WRONG tries count: 30 per network per invitation per
-- 15 minutes, then that network is slowed (one try a minute) - never locked, nobody else affected - and the studio gets ONE bell;
-- 250 per invitation per hour from all networks -> every caller of it slowed the same way (proof holders untouched), same one bell;
-- a bcrypt hash to check + an encrypted copy in Vault the studio can show (no Vault = works, cannot be shown); change = old proofs and
-- old share-link passcodes dead at once; studio isolation; audit rows; the sender reads the passcode at send time; applied twice;
-- re-run after 0284 / 0334. Rolled back. Local disposable PG only. Nothing is ever sent.
\set ON_ERROR_STOP 0
set client_min_messages = warning;
begin;
-- earlier suites re-apply 0284 / 0334 / 0341 bodies or reset grants: re-apply 0468 twice (re-run safe)
\ir ../../supabase/migrations/0468_r284_invite_passcode.sql
\ir ../../supabase/migrations/0468_r284_invite_passcode.sql
create temp table _r284(name text, result text); grant all on _r284 to anon, authenticated, service_role;
create temp table _r284kv(k text primary key, v text); grant all on _r284kv to anon, authenticated, service_role;

create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _r284 values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: ' || coalesce(p_detail, '<null>') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _r284kv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _r284kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.headers', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
begin perform pg_temp.su(); perform auth.login_as((select id from auth.users where email = p_email)); end $$;
-- a guest (anon) from one network, optionally holding a passcode proof (x-helm-invite-pass) and a site link (photos)
create or replace function pg_temp.guest(p_ip text, p_pass text default null, p_slug text default null) returns void language plpgsql as $$
declare h jsonb := '{}'::jsonb;
begin
  perform pg_temp.su();
  if p_ip is not null then h := h || jsonb_build_object('cf-connecting-ip', p_ip, 'x-forwarded-for', '198.51.100.250'); end if;
  if p_pass is not null then h := h || jsonb_build_object('x-helm-invite-pass', p_pass); end if;
  if p_slug is not null then h := h || jsonb_build_object('x-helm-site-slug', p_slug); end if;
  perform set_config('request.headers', h::text, false);
  perform auth.login_anon();
end $$;
create or replace function pg_temp.form(p_name text, p_att text, p_guests text, p_extra jsonb default '{}'::jsonb) returns jsonb language sql as $$
  select jsonb_build_object('name', p_name, 'attending', p_att, 'guests', p_guests) || p_extra;
$$;
grant execute on function pg_temp.form(text, text, text, jsonb) to anon, authenticated, service_role;
-- the site's data as a guest sees it ('ERR ...' when refused)
create or replace function pg_temp.page(p_slug text) returns text language plpgsql as $$
declare d jsonb;
begin select x.data into d from public.public_event_site(p_slug) x; return coalesce(d::text, '');
exception when others then return 'ERR ' || sqlerrm; end $$;
grant execute on function pg_temp.page(text) to anon, authenticated, service_role;
-- the hashed network key the counters use
create or replace function pg_temp.netkey(p_site text, p_ip text) returns text language sql as $$
  select p_site || ':' || case when p_ip is null then 'noip' else encode(sha256(convert_to('helm-invite-pass:' || p_ip, 'UTF8')), 'hex') end;
$$;

-- ---- 0) set-up: studio A (wedding, address + map + phone + one photo), studio B (birthday) ------------------------------------------
do $$ declare qa uuid := 'a0000000-0000-4000-8000-00000000da01'; qb uuid := 'b0000000-0000-4000-8000-00000000da01';
  s public.event_sites; v_photo text; begin
  perform pg_temp.login('a_admin@a.test');
  s := public.create_event_site(qa, 'wedding', 'gala');
  v_photo := 'a0000000-0000-4000-8000-000000000001/' || qa::text || '/0123456789abcdef0123456789abcdef.jpg';
  perform pg_temp.put('PHOTO', v_photo);
  update public.event_sites set title = 'Ayla and Sam', data = jsonb_build_object('names', 'Ayla and Sam', 'date', '2099-06-01',
    'time', '7 PM', 'venue', 'The Grand Palm', 'address', '12 Lake Road, Hyderabad', 'mapUrl', 'https://maps.example/x',
    'host', 'Rao family', 'hostPhone', '+91 98765 43210', 'rsvpForm', true,
    'schedule', jsonb_build_array(jsonb_build_object('time', '7 PM', 'label', 'Sangeet')),
    'photos', jsonb_build_array('https://x.supabase.co/storage/v1/object/public/invite-media/' || v_photo)) where id = s.id;
  perform pg_temp.put('SA', s.id::text);
  s := public.publish_event_site(s.id, true); perform pg_temp.put('SLUG_A', s.slug);
  perform pg_temp.login('b_admin@b.test');
  s := public.create_event_site(qb, 'birthday', 'jubilee');
  update public.event_sites set title = 'Maya', data = jsonb_build_object('names', 'Maya', 'rsvpForm', true, 'venue', 'Party Hall') where id = s.id;
  s := public.publish_event_site(s.id, true); perform pg_temp.put('SB', s.id::text); perform pg_temp.put('SLUG_B', s.slug);
  perform pg_temp.su();
  perform pg_temp.put('LIVE', public.event_site_live_until(pg_temp.get('SA')::uuid)::text);
  perform pg_temp.put('TPL', (select template from public.event_sites where id = pg_temp.get('SA')::uuid));
  -- before 0468 existed in this transaction the guest answers were these (the kept bodies): the "off = unchanged" baseline
  perform pg_temp.put('BASE_INFO_B', public.public_invite_info__pre0468(pg_temp.get('SLUG_B'))::text);
end $$;

-- ---- 1) structure + grants ------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.res('01 new table: RLS on, no anon / signed-in / service privilege, read-only guard',
    (select c.relrowsecurity from pg_class c where c.oid = 'public.event_site_passcodes'::regclass)
    and not has_table_privilege('anon', 'public.event_site_passcodes', 'select')
    and not has_table_privilege('authenticated', 'public.event_site_passcodes', 'select')
    and not has_table_privilege('authenticated', 'public.event_site_passcodes', 'insert')
    and not has_table_privilege('authenticated', 'public.event_site_passcodes', 'update')
    and not has_table_privilege('service_role', 'public.event_site_passcodes', 'select')
    and exists (select 1 from pg_trigger where tgrelid = 'public.event_site_passcodes'::regclass and tgname = 'zzz_studio_read_only'));
  perform pg_temp.res('02 guests: the same doors + unlock; kept bodies, helpers and studio RPCs are not for guests',
    has_function_privilege('anon', 'public.public_event_site(text)', 'execute')
    and has_function_privilege('anon', 'public.public_invite_info(text)', 'execute')
    and has_function_privilege('anon', 'public.public_invite_rsvp(text, jsonb)', 'execute')
    and has_function_privilege('anon', 'public.public_invite_reveal(text, text)', 'execute')
    and has_function_privilege('anon', 'public.public_invite_unlock(text, text)', 'execute')
    and not has_function_privilege('anon', 'public.public_event_site__pre0468(text)', 'execute')
    and not has_function_privilege('authenticated', 'public.public_event_site__pre0468(text)', 'execute')
    and not has_function_privilege('service_role', 'public.public_event_site__pre0468(text)', 'execute')
    and not has_function_privilege('anon', 'public.public_invite_info__pre0468(text)', 'execute')
    and not has_function_privilege('anon', 'public.public_invite_rsvp__pre0468(text, jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.public_invite_reveal__pre0468(text, text)', 'execute')
    and not has_function_privilege('anon', 'public._r284_pass_ok(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public._r284_full(text, text, integer, integer)', 'execute')
    and not has_function_privilege('anon', 'public._r284_alert(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.event_site_set_passcode(uuid, boolean, text)', 'execute')
    and not has_function_privilege('anon', 'public.event_site_passcode_state(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.event_site_passcode_reveal(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.event_site_set_passcode(uuid, boolean, text)', 'execute')
    and has_function_privilege('authenticated', 'public.event_site_passcode_state(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.event_site_passcode_reveal(uuid)', 'execute')
    and has_function_privilege('service_role', 'public.invite_site_send_passcode(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.invite_site_send_passcode(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.invite_site_send_passcode(uuid)', 'execute'));
  perform pg_temp.res('03 trial clean-up (0184) also empties the new table (once, before event_sites)',
    to_regprocedure('public._tr184_purge_tables()') is null
    or ((select count(*) from unnest(public._tr184_purge_tables()) x where x = 'event_site_passcodes') = 1
        and (select count(*) from unnest(public._tr184_purge_tables()) x where x = 'event_sites') = 1
        and array_position(public._tr184_purge_tables(), 'event_site_passcodes') < array_position(public._tr184_purge_tables(), 'event_sites')));
  perform pg_temp.res('04 the photo read checks carry the passcode condition (kept bodies the storage checks call)',
    position('r284-0468' in pg_get_functiondef('public.invite_media_guest_read_ok__pre0334(text)'::regprocedure)) > 0
    and position('r284-0468' in pg_get_functiondef('public.invite_media_on_published_site__pre0334(text)'::regprocedure)) > 0
    and position('__pre0334' in pg_get_functiondef('public.invite_media_guest_read_ok(text)'::regprocedure)) > 0);
end $$;

-- ---- 2) passcode OFF (the default): every door answers exactly as before ----------------------------------------------------------------
do $$ declare a text; b text; r jsonb; begin
  perform pg_temp.guest('203.0.113.7', null, pg_temp.get('SLUG_A'));
  a := pg_temp.page(pg_temp.get('SLUG_A'));
  perform pg_temp.su();
  select x.data::text into b from public.public_event_site__pre0468(pg_temp.get('SLUG_A')) x;
  perform pg_temp.guest('203.0.113.7', null, pg_temp.get('SLUG_A'));
  perform pg_temp.res('05 off: the invitation equals the kept (pre-0468) answer, with address, phone, photo', a = b
    and position('Lake Road' in a) > 0 and position('98765' in a) > 0 and position('invite-media' in a) > 0, a);
  r := public.public_invite_info(pg_temp.get('SLUG_A'));
  perform pg_temp.res('06 off: link state unchanged (live + studio name)', r = '{"state": "live", "studio": "Studio A"}'::jsonb
    and public.public_invite_info(pg_temp.get('SLUG_B'))::text = pg_temp.get('BASE_INFO_B'), r::text);
  perform pg_temp.res('07 off: the photo can be read by a guest holding the link', public.invite_media_guest_read_ok(pg_temp.get('PHOTO'))
    and public.invite_media_on_published_site(pg_temp.get('PHOTO')));
  r := public.public_invite_rsvp(pg_temp.get('SLUG_A'), pg_temp.form('Early guest', 'yes', '2'));
  perform pg_temp.res('08 off: replies work as before', (r ->> 'ok')::boolean and r ->> 'token' ~ '^[0-9a-f]{64}$', r::text);
  perform pg_temp.put('TOK0', r ->> 'token');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'anything');
  perform pg_temp.res('09 off: unlock says no passcode is needed (no token)', (r ->> 'ok')::boolean and (r ->> 'open')::boolean and not (r ? 'token'), r::text);
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_passcode_state(pg_temp.get('SA')::uuid);
  perform pg_temp.res('10 off: studio state = off, nothing set', r = '{"on": false, "set": false, "can_show": false}'::jsonb, r::text);
  perform pg_temp.su();
  perform pg_temp.res('11 off: no passcode row exists for any site; nothing counted', not exists (select 1 from public.event_site_passcodes)
    and not exists (select 1 from public.auth_rate_hits h where h.bucket like 'inv_pass.%'));
end $$;

-- ---- 3) the studio switches it on: validation, permissions, hash + encrypted copy -------------------------------------------------------
-- B first, WITHOUT Vault: the passcode works, it just cannot be shown
do $$ declare r jsonb; begin
  perform pg_temp.login('b_admin@b.test');
  r := public.event_site_set_passcode(pg_temp.get('SB')::uuid, true, 'Party Time');
  -- (a database that already has Vault cannot show the no-Vault case: then only "on" is checked)
  perform pg_temp.res('12 no Vault: switched on, cannot be shown (nothing stored readable)', (r ->> 'on')::boolean
    and (to_regclass('vault.secrets') is not null or (not (r ->> 'can_show')::boolean
         and (public.event_site_passcode_reveal(pg_temp.get('SB')::uuid) -> 'passcode') = 'null'::jsonb)), r::text);
  perform pg_temp.su();
end $$;
-- a stand-in for Supabase Vault (the real one exists on staging / production)
create schema if not exists vault;
create table if not exists vault.secrets (id uuid primary key default gen_random_uuid(), secret text, name text, description text);
create or replace view vault.decrypted_secrets as select id, secret as decrypted_secret, name from vault.secrets;
create or replace function vault.create_secret(p_secret text, p_name text, p_desc text) returns uuid language sql as $$
  insert into vault.secrets(secret, name, description) values (p_secret, p_name, p_desc) returning id $$;
create or replace function vault.update_secret(p_id uuid, p_secret text) returns void language sql as $$
  update vault.secrets set secret = p_secret where id = p_id $$;
do $$ declare e text; r jsonb; k public.event_site_passcodes; begin
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, %L)', pg_temp.get('SA'), 'abc'));
  perform pg_temp.res('13 too short (3) refused', e like '22023%', e);
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, %L)', pg_temp.get('SA'), repeat('x', 21)));
  perform pg_temp.res('14 too long (21) refused', e like '22023%', e);
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, null)', pg_temp.get('SA')));
  perform pg_temp.res('15 on without a passcode (none saved yet) refused', e like '22023%', e);
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, %L)', pg_temp.get('SA'), 'Rose 2026'));
  perform pg_temp.res('16 another studio cannot set, see or show it',
    e like 'P0002%' and pg_temp.try(format('select public.event_site_passcode_state(%L::uuid)', pg_temp.get('SA'))) like 'P0002%'
    and pg_temp.try(format('select public.event_site_passcode_reveal(%L::uuid)', pg_temp.get('SA'))) like 'P0002%', e);
  perform pg_temp.su();
  update public.role_access set can_edit = false where role = 'sales' and area = 'quotes' and org_id = 'a0000000-0000-4000-8000-000000000001';
  perform pg_temp.login('a_staff@a.test');
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, %L)', pg_temp.get('SA'), 'Rose 2026'));
  perform pg_temp.res('17 a view-only role cannot set it (may see the state)', e like '42501%'
    and pg_temp.try(format('select public.event_site_passcode_state(%L::uuid)', pg_temp.get('SA'))) = '', e);
  perform pg_temp.guest('203.0.113.8');
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, true, %L)', pg_temp.get('SA'), 'Rose 2026'));
  perform pg_temp.res('18 a guest cannot set or show it', e like '42501%'
    and pg_temp.try(format('select public.event_site_passcode_reveal(%L::uuid)', pg_temp.get('SA'))) like '42501%', e);
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_set_passcode(pg_temp.get('SA')::uuid, true, '  Rose 2026  ');
  perform pg_temp.res('19 set: state on, can be shown (the state never carries the passcode)', (r ->> 'on')::boolean and (r ->> 'set')::boolean
    and (r ->> 'can_show')::boolean and position('rose' in lower(r::text)) = 0, r::text);
  r := public.event_site_passcode_reveal(pg_temp.get('SA')::uuid);
  perform pg_temp.res('20 the studio sees the passcode as typed (ends trimmed)', r ->> 'passcode' = 'Rose 2026' and (r ->> 'on')::boolean, r::text);
  perform pg_temp.su();
  select * into k from public.event_site_passcodes where site_id = pg_temp.get('SA')::uuid;
  perform pg_temp.put('SECRET1', k.secret); perform pg_temp.put('VAULT1', k.vault_id::text);
  perform pg_temp.res('21 stored: a bcrypt hash + a Vault id - never the passcode in any column; random 64-hex secret',
    k.pass_hash like '$2%' and k.pass_hash = extensions.crypt('rose 2026', k.pass_hash) and k.secret ~ '^[0-9a-f]{64}$'
    and k.vault_id is not null and position('rose' in lower(row_to_json(k)::text)) = 0
    and k.org_id = 'a0000000-0000-4000-8000-000000000001'
    and (select v.secret from vault.secrets v where v.id = k.vault_id) = 'Rose 2026', row_to_json(k)::text);
  perform pg_temp.res('22 audit rows (B on, A on), without the passcode',
    exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and a.entity_id = pg_temp.get('SA')
              and a.changed ->> 'what' = 'turned_on' and position('rose' in lower(a.changed::text)) = 0 and (a.changed ->> 'new_passcode')::boolean)
    and exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and a.entity_id = pg_temp.get('SB') and a.changed ->> 'what' = 'turned_on')
    and not exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and position('party' in lower(a.changed::text)) > 0));
end $$;

-- ---- 4) passcode ON, no proof: every public door refuses --------------------------------------------------------------------------------
do $$ declare a text; r jsonb; n bigint; begin
  perform pg_temp.put('NRSVP', (select count(*) from public.event_site_rsvps where site_id = pg_temp.get('SA')::uuid)::text);
  perform pg_temp.guest('203.0.113.20', null, pg_temp.get('SLUG_A'));
  a := pg_temp.page(pg_temp.get('SLUG_A'));
  perform pg_temp.res('23 on: public_event_site refuses ("needs a passcode") - no name, venue, address, photo, phone',
    a = 'ERR This invitation needs a passcode' and position('Ayla' in a) = 0, a);
  r := public.public_invite_info(pg_temp.get('SLUG_A'));
  perform pg_temp.res('24 on: link state = live + locked + the theme only (no studio name)',
    r = jsonb_build_object('state', 'live', 'locked', true, 'template', pg_temp.get('TPL')), r::text);
  r := public.public_invite_rsvp(pg_temp.get('SLUG_A'), pg_temp.form('Gatecrasher', 'yes', '2'));
  perform pg_temp.res('25 on: RSVP refused with a generic answer', r = '{"ok": false, "reason": "passcode", "message": "Please enter the passcode first."}'::jsonb, r::text);
  r := public.public_invite_reveal(pg_temp.get('SLUG_A'), pg_temp.get('TOK0'));
  perform pg_temp.res('26 on: reveal refused even with a real guest token', r = '{"ok": false, "reason": "passcode"}'::jsonb, r::text);
  perform pg_temp.res('27 on: the photo cannot be read (both storage checks)',
    not public.invite_media_guest_read_ok(pg_temp.get('PHOTO')) and not public.invite_media_on_published_site(pg_temp.get('PHOTO')));
  perform pg_temp.guest('203.0.113.20', 'p1.4102444800.' || repeat('a', 64), pg_temp.get('SLUG_A'));
  perform pg_temp.res('28 on: a made-up proof is refused everywhere',
    pg_temp.page(pg_temp.get('SLUG_A')) like 'ERR%' and (public.public_invite_info(pg_temp.get('SLUG_A')) ->> 'locked')::boolean
    and not public.invite_media_guest_read_ok(pg_temp.get('PHOTO')));
  perform pg_temp.su();
  select count(*) into n from public.event_site_rsvps where site_id = pg_temp.get('SA')::uuid;
  perform pg_temp.res('29 on: nothing was stored by the refused RSVP', n::text = pg_temp.get('NRSVP'), n::text);
end $$;

-- ---- 5) unlocking: wrong / right passcode, the proof opens every door; studio isolation --------------------------------------------------
do $$ declare r jsonb; a text; v_tok text; begin
  perform pg_temp.guest('203.0.113.21');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'tulip 2026');
  perform pg_temp.res('30 wrong passcode: generic answer, no token',
    r = jsonb_build_object('ok', false, 'reason', 'wrong', 'message', 'That passcode did not work. Please check it and try again.'), r::text);
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), ' ROSE 2026 ');
  v_tok := r ->> 'token';
  perform pg_temp.res('31 right passcode (capitals + spaces at the ends do not matter): a signed proof until the live window ends',
    (r ->> 'ok')::boolean and v_tok ~ '^p1\.[0-9]{9,11}\.[0-9a-f]{64}$'
    and abs(extract(epoch from (r ->> 'expires_at')::timestamptz) - extract(epoch from least(coalesce(pg_temp.get('LIVE')::timestamptz, now() + interval '30 days'), now() + interval '400 days'))) <= 1, r::text);
  perform pg_temp.put('PASS1', v_tok);
  perform pg_temp.guest('203.0.113.22', v_tok, pg_temp.get('SLUG_A'));
  a := pg_temp.page(pg_temp.get('SLUG_A'));
  perform pg_temp.res('32 with the proof: the full invitation (names, address, schedule, photo, phone)',
    position('Ayla and Sam' in a) > 0 and position('Lake Road' in a) > 0 and position('Sangeet' in a) > 0
    and position('invite-media' in a) > 0 and position('98765' in a) > 0, a);
  r := public.public_invite_info(pg_temp.get('SLUG_A'));
  perform pg_temp.res('33 with the proof: the link state as before', r = '{"state": "live", "studio": "Studio A"}'::jsonb, r::text);
  perform pg_temp.res('34 with the proof: the photo can be read', public.invite_media_guest_read_ok(pg_temp.get('PHOTO')));
  r := public.public_invite_rsvp(pg_temp.get('SLUG_A'), pg_temp.form('Invited guest', 'yes', '2'));
  perform pg_temp.res('35 with the proof: RSVP accepted', (r ->> 'ok')::boolean, r::text);
  r := public.public_invite_reveal(pg_temp.get('SLUG_A'), pg_temp.get('TOK0'));
  perform pg_temp.res('36 with the proof: reveal works', (r ->> 'ok')::boolean and r #>> '{reply,name}' = 'Early guest', r::text);
  -- studio isolation: A's proof / passcode never open B; B's passcode never opens A
  perform pg_temp.res('37 a proof for one invitation does not open another', pg_temp.page(pg_temp.get('SLUG_B')) like 'ERR%needs a passcode%');
  perform pg_temp.guest('203.0.113.23');
  perform pg_temp.res('38 one studio''s passcode does not unlock another studio''s invitation',
    public.public_invite_unlock(pg_temp.get('SLUG_B'), 'rose 2026') ->> 'reason' = 'wrong'
    and public.public_invite_unlock(pg_temp.get('SLUG_A'), 'party time') ->> 'reason' = 'wrong'
    and (public.public_invite_unlock(pg_temp.get('SLUG_B'), 'party time') ->> 'ok')::boolean);
  -- a tampered proof (expiry moved) and an expired proof (correctly signed with the site's secret) are refused
  perform pg_temp.guest('203.0.113.22', 'p1.' || (split_part(v_tok, '.', 2)::bigint + 86400)::text || '.' || split_part(v_tok, '.', 3));
  perform pg_temp.res('39 a tampered proof (longer expiry) is refused', pg_temp.page(pg_temp.get('SLUG_A')) like 'ERR%');
  perform pg_temp.guest('203.0.113.22', 'p1.' || (extract(epoch from now())::bigint - 60)::text || '.'
    || encode(extensions.hmac(pg_temp.get('SA') || '.' || (extract(epoch from now())::bigint - 60)::text, pg_temp.get('SECRET1'), 'sha256'), 'hex'));
  perform pg_temp.res('40 an expired proof is refused (even when correctly signed)', pg_temp.page(pg_temp.get('SLUG_A')) like 'ERR%');
  perform pg_temp.su();
  delete from public.auth_rate_hits where bucket like 'inv_pass.%';   -- test-only reset (rolled back)
end $$;

-- ---- 6) gentler limits: only wrong tries count; 30 per network per 15 minutes; then SLOWED (never locked); one bell ----------------------
do $$ declare r jsonb; i int; v_wrong int := 0; v_ok int := 0; n_bell bigint; begin
  perform pg_temp.su();
  select count(*) into n_bell from public.notifications where kind = 'invite_passcode_tries';
  perform pg_temp.put('NBELL', n_bell::text);
  -- right tries do not count
  perform pg_temp.guest('203.0.113.32');
  for i in 1..40 loop r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026'); if (r ->> 'ok')::boolean then v_ok := v_ok + 1; end if; end loop;
  perform pg_temp.su();
  perform pg_temp.res('41 forty RIGHT tries: all open, nothing counted', v_ok = 40
    and not exists (select 1 from public.auth_rate_hits h where h.bucket like 'inv_pass.%'), v_ok::text);
  -- 29 wrong tries: still answered "wrong", no slow-down, no bell
  perform pg_temp.guest('203.0.113.30');
  for i in 1..29 loop r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'guess ' || i); if r ->> 'reason' = 'wrong' then v_wrong := v_wrong + 1; end if; end loop;
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('42 29 wrong tries: every one answered, the right passcode still opens at once', v_wrong = 29 and (r ->> 'ok')::boolean, v_wrong || ' ' || r::text);
  perform pg_temp.su();
  perform pg_temp.res('43 no bell yet', (select count(*) from public.notifications where kind = 'invite_passcode_tries')::text = pg_temp.get('NBELL'));
  -- the 30th wrong try reaches the limit: answered "wrong", one bell to the studio
  perform pg_temp.guest('203.0.113.30');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'guess 30');
  perform pg_temp.res('44 the 30th wrong try is still answered normally', r ->> 'reason' = 'wrong', r::text);
  perform pg_temp.su();
  perform pg_temp.res('45 one bell on that event in studio A, no passcode in it',
    (select count(*) from public.notifications where kind = 'invite_passcode_tries')::bigint = pg_temp.get('NBELL')::bigint + 1
    and exists (select 1 from public.notifications n where n.kind = 'invite_passcode_tries' and n.org_id = 'a0000000-0000-4000-8000-000000000001'
                 and n.quote_id = 'a0000000-0000-4000-8000-00000000da01' and n.channel = 'in_app' and n.detail ->> 'site_id' = pg_temp.get('SA')
                 and position('rose' in lower(n.detail::text)) = 0 and n.detail ->> 'label' like 'Many wrong passcode tries on the invitation "Ayla and Sam"%'));
  perform pg_temp.login('a_admin@a.test');
  perform pg_temp.put('BELL_A', (position('Many wrong passcode tries' in public.bell_feed(50)::text) > 0)::text);
  perform pg_temp.login('b_admin@b.test');
  perform pg_temp.put('BELL_B', (position('Many wrong passcode tries' in public.bell_feed(50)::text) > 0)::text);
  perform pg_temp.su();
  perform pg_temp.res('45b the studio admin sees it in the bell; the other studio does not', pg_temp.get('BELL_A') = 'true' and pg_temp.get('BELL_B') = 'false',
    pg_temp.get('BELL_A') || '/' || pg_temp.get('BELL_B'));
  -- over the limit: SLOWED to one try a minute - the first try of the minute is checked (the right one opens), the next waits
  perform pg_temp.guest('203.0.113.30');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('46 over the limit: one try a minute still goes through - the right passcode opens', (r ->> 'ok')::boolean and r ? 'token', r::text);
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('47 ... the next try in that minute waits (generic "wait a minute", retry_after, never a lock-out)',
    r ->> 'reason' = 'rate' and (r ->> 'retry_after')::int between 1 and 60 and not (r ? 'token')
    and r ->> 'message' = 'Too many wrong tries from your network. Please wait a minute and try again.', r::text);
  -- the minute passes (counter window moved back, test only): one more try goes through
  perform pg_temp.su();
  update public.auth_rate_hits set window_start = now() - interval '61 seconds' where bucket = 'inv_pass.slow';
  perform pg_temp.guest('203.0.113.30');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'guess 31');
  perform pg_temp.res('48 a minute later: the next try is checked again (wrong = wrong, no second bell)', r ->> 'reason' = 'wrong', r::text);
  -- everyone else is unaffected: another network on the same invitation, the same network on another invitation
  perform pg_temp.guest('203.0.113.31');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('49 another network on the same invitation opens at once (cf-connecting-ip wins)', (r ->> 'ok')::boolean, r::text);
  perform pg_temp.guest('203.0.113.30');
  r := public.public_invite_unlock(pg_temp.get('SLUG_B'), 'party time');
  perform pg_temp.res('50 the slowed network still opens ANOTHER invitation at once', (r ->> 'ok')::boolean, r::text);
  perform pg_temp.su();
  perform pg_temp.res('51 counters keyed by invitation + hashed network, never the address in clear; still one bell',
    exists (select 1 from public.auth_rate_hits h where h.bucket = 'inv_pass.wrong' and h.key = pg_temp.netkey(pg_temp.get('SA'), '203.0.113.30') and h.n = 31)
    and not exists (select 1 from public.auth_rate_hits h where h.bucket like 'inv_pass.%' and h.key like '%203.0.113%')
    and (select count(*) from public.notifications where kind = 'invite_passcode_tries')::bigint = pg_temp.get('NBELL')::bigint + 1);
  perform pg_temp.res('52 the whole invitation is never locked: no lock-out cap exists (only the per-invitation slow-down counter, see 60*)',
    not exists (select 1 from public.auth_rate_hits h where h.bucket like 'inv_pass.%' and h.bucket not in ('inv_pass.wrong', 'inv_pass.wrong_site', 'inv_pass.slow', 'inv_pass.alert'))
    and position('inv_pass.site' in pg_get_functiondef('public.public_invite_unlock(text,text)'::regprocedure)) = 0
    and position('inv_pass.all' in pg_get_functiondef('public.public_invite_unlock(text,text)'::regprocedure)) = 0);
  -- 15 minutes later the network starts afresh (window moved back, test only)
  update public.auth_rate_hits set window_start = now() - interval '16 minutes' where bucket in ('inv_pass.wrong', 'inv_pass.slow');
  perform pg_temp.guest('203.0.113.30');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('53 after 15 minutes the network is back to normal', (r ->> 'ok')::boolean
    and (public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026') ->> 'ok')::boolean, r::text);
  -- no readable network: one shared 'noip' bucket, slowed the same way (never unlimited, never locked)
  perform pg_temp.guest(null); v_wrong := 0;
  for i in 1..30 loop r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'noip ' || i); if r ->> 'reason' = 'wrong' then v_wrong := v_wrong + 1; end if; end loop;
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'noip x');
  perform pg_temp.res('54 no IP header: the shared noip bucket, 30 wrong tries, then slowed (the next try of that minute waits)',
    v_wrong = 30 and r ->> 'reason' = 'wrong' and public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026') ->> 'reason' = 'rate', v_wrong || ' ' || r::text);
  perform pg_temp.su();
  delete from public.auth_rate_hits where bucket like 'inv_pass.%';   -- test-only reset (rolled back)
end $$;

-- ---- 6b) across ALL networks: 250 wrong tries / hour on one invitation -> every caller SLOWED (one try a minute), never locked; ------------
--          guests who already hold a valid proof are untouched; one bell (still one per 15 minutes); other invitations unaffected
do $$ declare r jsonb; i int; j int; v_wrong int := 0; v_rate int := 0; n_bell bigint; v_tok text; begin
  perform pg_temp.su();
  delete from public.auth_rate_hits where bucket like 'inv_pass.%';   -- test-only reset (rolled back)
  select count(*) into n_bell from public.notifications where kind = 'invite_passcode_tries';
  perform pg_temp.put('NBELL2', n_bell::text);
  -- 249 wrong tries from 25 networks (at most 10 each: no network reaches its own limit of 30)
  for i in 1..25 loop
    perform pg_temp.guest('198.18.0.' || i);
    for j in 1..(case when i = 25 then 9 else 10 end) loop
      r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'spray ' || i || '.' || j);
      if r ->> 'reason' = 'wrong' then v_wrong := v_wrong + 1; elsif r ->> 'reason' = 'rate' then v_rate := v_rate + 1; end if;
    end loop;
  end loop;
  perform pg_temp.su();
  perform pg_temp.res('60a 249 wrong tries from 25 networks: every one answered "wrong", none slowed, no bell',
    v_wrong = 249 and v_rate = 0 and (select count(*) from public.notifications where kind = 'invite_passcode_tries')::text = pg_temp.get('NBELL2')
    and exists (select 1 from public.auth_rate_hits h where h.bucket = 'inv_pass.wrong_site' and h.key = pg_temp.get('SA') and h.n = 249),
    v_wrong || '/' || v_rate);
  perform pg_temp.guest('198.18.1.1');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('60b below the invitation limit: a fresh network opens at once, twice', (r ->> 'ok')::boolean
    and (public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026') ->> 'ok')::boolean, r::text);
  -- the 250th wrong try (a 26th network) reaches the invitation limit: still answered "wrong"; ONE bell, saying "many networks"
  perform pg_temp.guest('198.18.0.26');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'spray 26');
  perform pg_temp.res('60c the 250th wrong try is answered normally', r ->> 'reason' = 'wrong', r::text);
  perform pg_temp.su();
  perform pg_temp.res('60d one bell for the whole-invitation limit, no passcode in it',
    (select count(*) from public.notifications where kind = 'invite_passcode_tries')::bigint = pg_temp.get('NBELL2')::bigint + 1
    and exists (select 1 from public.notifications n where n.kind = 'invite_passcode_tries' and n.org_id = 'a0000000-0000-4000-8000-000000000001'
                 and n.detail ->> 'site_id' = pg_temp.get('SA') and (n.detail ->> 'wide')::boolean
                 and n.detail ->> 'label' like '%250 in an hour from many networks%' and position('rose' in lower(n.detail::text)) = 0));
  -- now EVERY caller of that invitation is slowed: a brand-new network gets one try a minute (the right passcode still opens), then waits
  perform pg_temp.guest('198.18.2.1');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('60e over the invitation limit: a NEW network''s first try of the minute goes through (right passcode opens)',
    (r ->> 'ok')::boolean and r ? 'token', r::text);
  v_tok := r ->> 'token';
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('60f ... its next try in that minute waits (slow-down with retry_after, never a lock-out)',
    r ->> 'reason' = 'rate' and (r ->> 'retry_after')::int between 1 and 60 and not (r ? 'token')
    and r ->> 'message' = 'Too many wrong tries on this invitation. Please wait a minute and try again.', r::text);
  perform pg_temp.guest('198.18.2.2');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'spray x');
  perform pg_temp.res('60g another new network: first try checked (wrong = wrong), the next waits',
    r ->> 'reason' = 'wrong' and public.public_invite_unlock(pg_temp.get('SLUG_A'), 'spray y') ->> 'reason' = 'rate', r::text);
  -- guests who already got in are never affected: the proof from before, and the one just given, still open every door
  perform pg_temp.guest('198.18.2.3', pg_temp.get('PASS1'), pg_temp.get('SLUG_A'));
  perform pg_temp.res('60h a guest holding an earlier proof still opens the invitation, the link state and the photo',
    position('Ayla and Sam' in pg_temp.page(pg_temp.get('SLUG_A'))) > 0
    and public.public_invite_info(pg_temp.get('SLUG_A')) = '{"state": "live", "studio": "Studio A"}'::jsonb
    and public.invite_media_guest_read_ok(pg_temp.get('PHOTO')));
  perform pg_temp.guest('198.18.2.1', v_tok, pg_temp.get('SLUG_A'));
  perform pg_temp.res('60i the proof given while slowed opens the invitation too', position('Ayla and Sam' in pg_temp.page(pg_temp.get('SLUG_A'))) > 0);
  -- other invitations are unaffected
  perform pg_temp.guest('198.18.2.1');
  r := public.public_invite_unlock(pg_temp.get('SLUG_B'), 'party time');
  perform pg_temp.res('60j another invitation opens at once, twice', (r ->> 'ok')::boolean
    and (public.public_invite_unlock(pg_temp.get('SLUG_B'), 'party time') ->> 'ok')::boolean, r::text);
  -- more wrong tries in the same 15 minutes: no second bell
  for i in 1..5 loop
    perform pg_temp.guest('198.18.3.' || i);
    perform public.public_invite_unlock(pg_temp.get('SLUG_A'), 'more ' || i);
  end loop;
  perform pg_temp.su();
  perform pg_temp.res('60k still one bell within 15 minutes; the invitation counter is keyed by the invitation only (no network in it)',
    (select count(*) from public.notifications where kind = 'invite_passcode_tries')::bigint = pg_temp.get('NBELL2')::bigint + 1
    and (select count(*) from public.auth_rate_hits h where h.bucket = 'inv_pass.wrong_site') = 1
    and exists (select 1 from public.auth_rate_hits h where h.bucket = 'inv_pass.wrong_site' and h.key = pg_temp.get('SA') and h.n >= 256)
    and not exists (select 1 from public.auth_rate_hits h where h.bucket like 'inv_pass.%' and h.key like '%198.18%'));
  -- an hour later the invitation starts afresh (windows moved back, test only)
  update public.auth_rate_hits set window_start = now() - interval '61 minutes' where bucket in ('inv_pass.wrong_site', 'inv_pass.slow', 'inv_pass.wrong');
  perform pg_temp.guest('198.18.2.1');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026');
  perform pg_temp.res('60l an hour later: back to normal (two tries in a row both open)', (r ->> 'ok')::boolean
    and (public.public_invite_unlock(pg_temp.get('SLUG_A'), 'rose 2026') ->> 'ok')::boolean, r::text);
  perform pg_temp.su();
  perform pg_temp.res('60m the minimum passcode length is unchanged (4 to 20 characters)',
    position('between 4 and 20' in pg_get_functiondef('public.public_invite_unlock(text,text)'::regprocedure)) > 0
    and position('not between 4 and 20' in pg_get_functiondef('public.event_site_set_passcode(uuid,boolean,text)'::regprocedure)) > 0
    and position('inv_pass.wrong_site' in pg_get_functiondef('public._r284_pass_ok(uuid)'::regprocedure)) = 0);
  delete from public.auth_rate_hits where bucket like 'inv_pass.%';   -- test-only reset (rolled back)
end $$;

-- ---- 7) change = the kill switch: old proofs + old share-link passcodes dead at once; off keeps the row -------------------------------------
do $$ declare r jsonb; v_tok2 text; k public.event_site_passcodes; begin
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_set_passcode(pg_temp.get('SA')::uuid, true, 'Lily 2026');
  perform pg_temp.res('55 change: the studio now sees the new passcode', public.event_site_passcode_reveal(pg_temp.get('SA')::uuid) ->> 'passcode' = 'Lily 2026'
    and (r ->> 'version')::int = 2, r::text);
  perform pg_temp.su();
  select * into k from public.event_site_passcodes where site_id = pg_temp.get('SA')::uuid;
  perform pg_temp.res('56 a new passcode: new hash, NEW secret, version 2, the same Vault entry updated (no stray copy of the old one)',
    k.secret <> pg_temp.get('SECRET1') and k.version = 2 and k.pass_hash = extensions.crypt('lily 2026', k.pass_hash)
    and k.vault_id::text = pg_temp.get('VAULT1') and not exists (select 1 from vault.secrets v where v.secret = 'Rose 2026'), row_to_json(k)::text);
  perform pg_temp.res('57 the change is audited as "changed", without either passcode',
    exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and a.entity_id = pg_temp.get('SA') and a.changed ->> 'what' = 'changed')
    and not exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and (position('lily' in lower(a.changed::text)) > 0 or position('rose' in lower(a.changed::text)) > 0)));
  perform pg_temp.guest('203.0.113.60', pg_temp.get('PASS1'), pg_temp.get('SLUG_A'));
  perform pg_temp.res('58 the old device proof stops working everywhere at once',
    pg_temp.page(pg_temp.get('SLUG_A')) like 'ERR%' and not public.invite_media_guest_read_ok(pg_temp.get('PHOTO'))
    and public.public_invite_rsvp(pg_temp.get('SLUG_A'), pg_temp.form('Old device', 'yes', '1')) ->> 'reason' = 'passcode'
    and (public.public_invite_info(pg_temp.get('SLUG_A')) ->> 'locked')::boolean);
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'Rose 2026');
  perform pg_temp.res('59 a share link carrying the old passcode no longer unlocks', r ->> 'reason' = 'wrong' and not (r ? 'token'), r::text);
  r := public.public_invite_unlock(pg_temp.get('SLUG_A'), 'lily 2026');
  v_tok2 := r ->> 'token'; perform pg_temp.put('PASS2', v_tok2);
  perform pg_temp.guest('203.0.113.60', v_tok2);
  perform pg_temp.res('60 the new passcode opens it', position('Ayla' in pg_temp.page(pg_temp.get('SLUG_A'))) > 0);
  -- off: open to everyone again; the row (and its encrypted copy) is kept
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_set_passcode(pg_temp.get('SA')::uuid, false);
  perform pg_temp.guest('203.0.113.61');
  perform pg_temp.res('61 switched off: open without a proof, exactly as before', position('Ayla' in pg_temp.page(pg_temp.get('SLUG_A'))) > 0
    and public.public_invite_info(pg_temp.get('SLUG_A')) = '{"state": "live", "studio": "Studio A"}'::jsonb and not (r ->> 'on')::boolean, r::text);
  perform pg_temp.su();
  perform pg_temp.res('62 off keeps the row + Vault entry (nothing deleted), audited as "turned_off"',
    (select count(*) from public.event_site_passcodes where site_id = pg_temp.get('SA')::uuid and not enabled and secret = k.secret) = 1
    and exists (select 1 from vault.secrets v where v.id = k.vault_id and v.secret = 'Lily 2026')
    and exists (select 1 from public.audit_log a where a.action = 'event_site.passcode' and a.entity_id = pg_temp.get('SA') and a.changed ->> 'what' = 'turned_off'));
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_set_passcode(pg_temp.get('SA')::uuid, false);
  perform pg_temp.su();
  perform pg_temp.res('63 off again changes nothing and writes no second audit row',
    (select count(*) from public.audit_log a where a.action = 'event_site.passcode' and a.entity_id = pg_temp.get('SA') and a.changed ->> 'what' = 'turned_off') = 1);
  -- back on without typing: the saved passcode (and the proofs made with it) work again
  perform pg_temp.login('a_admin@a.test');
  r := public.event_site_set_passcode(pg_temp.get('SA')::uuid, true, null);
  perform pg_temp.guest('203.0.113.62');
  perform pg_temp.res('64 back on with the saved passcode: locked again', (r ->> 'on')::boolean and pg_temp.page(pg_temp.get('SLUG_A')) like 'ERR%');
  perform pg_temp.guest('203.0.113.62', v_tok2);
  perform pg_temp.res('65 ... and the device that unlocked with it stays in', position('Ayla' in pg_temp.page(pg_temp.get('SLUG_A'))) > 0);
  perform pg_temp.su();
end $$;

-- ---- 8) the sender reads the CURRENT passcode at send time (never stored in the outbox) ------------------------------------------------------
do $$ declare v_id uuid; v_idb uuid; begin
  perform pg_temp.su();
  insert into public.comms_outbox(org_id, quote_id, purpose, channel, recipient, payload, dedupe_key, status, created_at)
    values ('a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-00000000da01', 'invite_site', 'email', 'alice@example.test',
            jsonb_build_object('site_id', pg_temp.get('SA'), 'link_path', 'i/' || pg_temp.get('SLUG_A'), 'body', 'Hi Alice, here is your invitation website:'),
            'r284-test-a', 'pending', now()) returning id into v_id;
  -- a row claiming another studio's site never gets that passcode
  insert into public.comms_outbox(org_id, quote_id, purpose, channel, recipient, payload, dedupe_key, status, created_at)
    values ('b0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-00000000da01', 'invite_site', 'email', 'bob@example.test',
            jsonb_build_object('site_id', pg_temp.get('SA'), 'link_path', 'i/' || pg_temp.get('SLUG_A'), 'body', 'Hi Bob, here is your invitation website:'),
            'r284-test-b', 'pending', now()) returning id into v_idb;
  perform pg_temp.res('66 the sender gets the current passcode for its own studio''s row only; none in the outbox',
    public.invite_site_send_passcode(v_id) = 'Lily 2026' and public.invite_site_send_passcode(v_idb) is null
    and position('lily' in lower((select payload::text from public.comms_outbox where id = v_id))) = 0);
  perform pg_temp.login('a_admin@a.test');
  perform public.event_site_set_passcode(pg_temp.get('SA')::uuid, false);
  perform pg_temp.su();
  perform pg_temp.res('67 passcode off: the sender sends the plain link (no passcode)', public.invite_site_send_passcode(v_id) is null);
  perform pg_temp.login('a_admin@a.test');
  perform public.event_site_set_passcode(pg_temp.get('SA')::uuid, true, null);
  perform pg_temp.su();
end $$;

-- ---- 9) "Make new link" keeps the passcode; works with "hide the address until the guest replies" --------------------------------------------
do $$ declare s public.event_sites; r jsonb; a text; begin
  perform pg_temp.login('a_admin@a.test');
  s := public.event_site_new_link(pg_temp.get('SA')::uuid);
  perform pg_temp.put('SLUG_A2', s.slug);
  perform pg_temp.guest('203.0.113.63');
  perform pg_temp.res('68 new link: still locked; the old link says "moved"', s.slug <> pg_temp.get('SLUG_A') and pg_temp.page(s.slug) like 'ERR%needs a passcode%'
    and public.public_invite_info(pg_temp.get('SLUG_A')) = '{"state": "moved"}'::jsonb);
  perform pg_temp.login('a_admin@a.test');
  update public.event_sites set data = data || '{"addressMode": "after_rsvp", "city": "Hyderabad", "address": "12 Lake Road, Hyderabad", "mapUrl": "https://maps.example/x"}'::jsonb
   where id = pg_temp.get('SA')::uuid;
  perform pg_temp.guest('203.0.113.64', pg_temp.get('PASS2'));
  a := pg_temp.page(pg_temp.get('SLUG_A2'));
  r := public.public_invite_rsvp(pg_temp.get('SLUG_A2'), pg_temp.form('Both features', 'yes', '2'));
  perform pg_temp.res('69 unlocked + address hidden: venue + city only, the address after replying Yes',
    position('Grand Palm' in a) > 0 and position('Lake Road' in a) = 0 and r #>> '{reveal,address}' = '12 Lake Road, Hyderabad', a || ' ' || r::text);
  perform pg_temp.su();
end $$;

-- ---- 10) an ended invitation says so (no passcode box); a suspended studio cannot change the passcode ----------------------------------------
do $$ declare r jsonb; e text; begin
  update public.quotes set archived_at = now() where id = 'a0000000-0000-4000-8000-00000000da01';
  perform pg_temp.guest('203.0.113.65');
  r := public.public_invite_unlock(pg_temp.get('SLUG_A2'), 'lily 2026');
  perform pg_temp.res('70 ended (shelved) invitation: unlock answers "not available", no token', r ->> 'reason' = 'closed' and not (r ? 'token'), r::text);
  perform pg_temp.su();
  update public.quotes set archived_at = null where id = 'a0000000-0000-4000-8000-00000000da01';
  insert into public.studio_subscriptions(org_id, status) values ('b0000000-0000-4000-8000-000000000001', 'suspended')
    on conflict (org_id) do update set status = 'suspended';
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try(format('select public.event_site_set_passcode(%L::uuid, false)', pg_temp.get('SB')));
  perform pg_temp.su();
  perform pg_temp.res('71 suspended studio: the passcode cannot be changed (read-only guard), it stays on',
    e <> '' and (select enabled from public.event_site_passcodes where site_id = pg_temp.get('SB')::uuid), e);
  update public.studio_subscriptions set status = 'active' where org_id = 'b0000000-0000-4000-8000-000000000001';
end $$;

-- ---- 11) re-run safe: a re-paste of 0284 / 0334 puts other bodies back; 0468 re-wraps them ----------------------------------------------------
do $$ begin perform pg_temp.put('N_PASS', (select count(*) from public.event_site_passcodes)::text);
  perform pg_temp.put('MD5_PASS', (select md5(string_agg(row_to_json(k)::text, ',' order by k.site_id)) from public.event_site_passcodes k)); end $$;
\o /dev/null
\ir ../../supabase/migrations/0284_invite_rsvp_privacy.sql
\ir ../../supabase/migrations/0334_r125_trial_preview_lockdown.sql
\ir ../../supabase/migrations/0468_r284_invite_passcode.sql
\ir ../../supabase/migrations/0468_r284_invite_passcode.sql
\o
do $$ begin
  perform pg_temp.guest('203.0.113.66');
  perform pg_temp.res('72 re-run (0284, 0334, then 0468 twice): still locked everywhere',
    pg_temp.page(pg_temp.get('SLUG_A2')) like 'ERR%needs a passcode%'
    and public.public_invite_rsvp(pg_temp.get('SLUG_A2'), pg_temp.form('After re-run', 'yes', '1')) ->> 'reason' = 'passcode'
    and (public.public_invite_info(pg_temp.get('SLUG_A2')) ->> 'locked')::boolean);
  perform pg_temp.su();
  perform pg_temp.res('73 re-run: passcode rows byte-identical, four wrappers + four kept bodies, purge list once',
    (select count(*) from public.event_site_passcodes)::text = pg_temp.get('N_PASS')
    and (select md5(string_agg(row_to_json(k)::text, ',' order by k.site_id)) from public.event_site_passcodes k) = pg_temp.get('MD5_PASS')
    and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like '%\_\_pre0468') = 4
    and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
           and p.proname in ('public_event_site', 'public_invite_info', 'public_invite_rsvp', 'public_invite_reveal')
           and position('r284-0468' in p.prosrc) > 0) = 4
    and (select count(*) from unnest(public._tr184_purge_tables()) x where x = 'event_site_passcodes') = 1
    and not has_function_privilege('anon', 'public.public_invite_info__pre0468(text)', 'execute'));
end $$;

-- ---- result -----------------------------------------------------------------------------------------------------------------------------------
select name, result from _r284 where result <> 'PASS' order by name;
select case when count(*) filter (where result <> 'PASS') = 0
            then 'R284-INVITE-PASSCODE-0468: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R284-INVITE-PASSCODE-0468: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end
  from _r284;
rollback;
