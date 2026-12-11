-- r284-unsubscribe-0464.sql -- R284: e-mail unsubscribe per address + topic, address-free signed links, consent record.
-- Proves: the senders' link (email_unsub_link) is a v2 token with NO address in it, stable per address + sender + topic;
-- the public page RPCs (anon, token only) show sender / topic / MASKED address and unsubscribe; a forged signature, an
-- unknown id, an id moved onto another address's signature or a garbage token are refused; one address's token never
-- changes another address or another topic; undo works within 30 days of the opt-out and is refused after; v1 (0165)
-- links still work (topic 'all'); every change lands in the append-only consent record (also the 0165 path); the
-- follow-up / greeting insert gates skip / suppress an opted-out address and note the skip (no address stored); the
-- senders' checks (email_topic_opted_out, comms_outbox_unsub2) answer opted out; Helm topics cannot be minted for a
-- studio and the other way round; anon / signed-in callers cannot run the service functions or read any table;
-- rate limit per token; a signed-in person sees + changes only their own address (source 'settings'); applied twice
-- (no duplicate consent rows), nothing deleted. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0464_r284_email_unsubscribe.sql
\ir ../../supabase/migrations/0464_r284_email_unsubscribe.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.as_service() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"service_role"}', false); execute 'set role service_role'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;

-- 1x: the senders' links
do $$
declare a jsonb; a2 jsonb; b jsonb; w jsonb; s jsonb; t text;
begin
  perform pg_temp.as_service();
  a := public.email_unsub_link(null, 'Alice.R284@Example.com', 'trial');
  a2 := public.email_unsub_link(null, 'alice.r284@example.com', 'trial');
  b := public.email_unsub_link(null, 'bob.r284@example.com', 'trial');
  w := public.email_unsub_link(null, 'alice.r284@example.com', 'welcome');
  s := public.email_unsub_link('a0000000-0000-4000-8000-000000000001', 'carol.r284@example.com', 'follow_up');
  perform pg_temp.put('a', a ->> 'token'); perform pg_temp.put('b', b ->> 'token'); perform pg_temp.put('w', w ->> 'token'); perform pg_temp.put('s', s ->> 'token');
  t := a ->> 'token';
  perform pg_temp.res('10 sender link: v2 token, not opted out', (a ->> 'ok')::boolean and t ~ '^v2\.[0-9a-f]{32}\.[0-9a-f]{64}$' and not (a ->> 'opted_out')::boolean, a::text);
  perform pg_temp.res('11 the token carries no address (plain or hex)', position('alice' in lower(t)) = 0
    and position(encode(convert_to('alice.r284@example.com', 'UTF8'), 'hex') in t) = 0
    and position(encode(convert_to('example.com', 'UTF8'), 'hex') in t) = 0, t);
  perform pg_temp.res('12 one link per address + sender + topic (same token again, case-insensitive)', a ->> 'token' = a2 ->> 'token'
    and a ->> 'token' <> b ->> 'token' and a ->> 'token' <> w ->> 'token', '');
  perform pg_temp.res('13 Helm topics only for Helm, studio topics only for a studio',
    not (public.email_unsub_link('a0000000-0000-4000-8000-000000000001', 'x.r284@example.com', 'trial') ->> 'ok')::boolean
    and not (public.email_unsub_link(null, 'x.r284@example.com', 'follow_up') ->> 'ok')::boolean
    and not (public.email_unsub_link(null, 'x.r284@example.com', 'nonsense') ->> 'ok')::boolean
    and not (public.email_unsub_link(null, 'not-an-address', 'trial') ->> 'ok')::boolean
    and (s ->> 'ok')::boolean, s::text);
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 2x: the public page (anon): what stops, forgeries refused
do $$
declare g jsonb; a text := pg_temp.get('a'); b text := pg_temp.get('b'); p text[]; q text[]; e text;
begin
  perform pg_temp.as_anon();
  g := public.public_email_prefs_get(a);
  perform pg_temp.res('20 anon sees sender, topic and a MASKED address only', (g ->> 'ok')::boolean and g ->> 'sender' = 'Helm' and g ->> 'topic' = 'trial'
    and g ->> 'email' = 'a***@example.com' and not (g ->> 'opted_out')::boolean and position('alice' in g::text) = 0
    and g ->> 'topic_label' like 'free-trial%', g::text);
  p := string_to_array(a, '.'); q := string_to_array(b, '.');
  perform pg_temp.res('21 forged signature refused', not (public.public_email_prefs_get(p[1] || '.' || p[2] || '.' || repeat('0', 64)) ->> 'ok')::boolean
    and not (public.public_email_prefs_set(p[1] || '.' || p[2] || '.' || repeat('0', 64), true) ->> 'ok')::boolean, '');
  perform pg_temp.res('22 unknown id refused', not (public.public_email_prefs_get('v2.' || repeat('a', 32) || '.' || p[3]) ->> 'ok')::boolean, '');
  perform pg_temp.res('23 a token cannot be moved to another address (id of B + signature of A, and back)',
    not (public.public_email_prefs_get('v2.' || q[2] || '.' || p[3]) ->> 'ok')::boolean
    and not (public.public_email_prefs_set('v2.' || p[2] || '.' || q[3], true) ->> 'ok')::boolean, '');
  perform pg_temp.res('24 garbage / empty / null refused', not (public.public_email_prefs_get('') ->> 'ok')::boolean
    and not (public.public_email_prefs_get(null) ->> 'ok')::boolean and not (public.public_email_prefs_get('v2.<script>') ->> 'ok')::boolean
    and not (public.public_email_prefs_set(a, null) ->> 'ok')::boolean, '');
  e := pg_temp.try($q$ select count(*) from public.email_optout_topics $q$) || pg_temp.try($q$ select count(*) from public.email_unsub_links $q$)
    || pg_temp.try($q$ select count(*) from public.email_consent_events $q$) || pg_temp.try($q$ select count(*) from public.email_optout_skips $q$)
    || pg_temp.try($q$ select count(*) from public.email_optouts $q$) || pg_temp.try($q$ select count(*) from public.email_unsub_secret $q$);
  perform pg_temp.res('25 anon reads no table', (length(e) - length(replace(e, '42501', ''))) / 5 = 6, e);
  perform pg_temp.res('26 anon runs no service / signed-in function',
    pg_temp.try($q$ select public.email_unsub_link(null, 'z.r284@example.com', 'trial') $q$) like '42501%'
    and pg_temp.try($q$ select public.email_topic_opted_out(null, 'alice.r284@example.com', 'trial') $q$) like '42501%'
    and pg_temp.try($q$ select public.email_unsub2_set('x', true, 'link') $q$) like '42501%'
    and pg_temp.try($q$ select public.email_optout_note_skip('comms', null, null, 'trial', 'opted_out') $q$) like '42501%'
    and pg_temp.try($q$ select public._r284_apply(null, 'a', 'trial', true, 'link') $q$) like '42501%'
    and pg_temp.try($q$ select public.my_email_prefs() $q$) like '42501%', '');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 3x: unsubscribe, scope, consent record, undo window
do $$
declare r jsonb; a text := pg_temp.get('a'); n0 int; n1 int;
begin
  select count(*) into n0 from public.email_consent_events where email_lc = 'alice.r284@example.com';
  perform pg_temp.as_anon();
  r := public.public_email_prefs_set(a, true);
  perform pg_temp.res('30 one press unsubscribes (page shows it, undo open)', (r ->> 'ok')::boolean and (r ->> 'opted_out')::boolean and (r ->> 'can_undo')::boolean, r::text);
  r := public.public_email_prefs_set(a, true);
  perform pg_temp.su();
  perform pg_temp.res('31 only that address + topic stops', public.email_topic_opted_out(null, 'alice.r284@example.com', 'trial')
    and not public.email_topic_opted_out(null, 'alice.r284@example.com', 'welcome')
    and not public.email_topic_opted_out(null, 'bob.r284@example.com', 'trial')
    and not public.email_is_opted_out(null, 'alice.r284@example.com'), '');
  select count(*) into n1 from public.email_consent_events where email_lc = 'alice.r284@example.com' and topic = 'trial' and opted_out and source = 'link';
  perform pg_temp.res('32 consent record: one row for the change (a second press adds none)', n1 = 1 and n0 = 0, n0 || '/' || n1);
  perform pg_temp.as_anon();
  r := public.public_email_prefs_set(a, false);
  perform pg_temp.res('33 undo within 30 days opts back in', (r ->> 'ok')::boolean and not (r ->> 'opted_out')::boolean, r::text);
  r := public.public_email_prefs_set(a, true);
  perform pg_temp.su();
  update public.email_optout_topics set updated_at = now() - interval '31 days' where email_lc = 'alice.r284@example.com' and topic = 'trial';
  perform pg_temp.as_anon();
  r := public.public_email_prefs_set(a, false);
  perform pg_temp.res('34 undo after 30 days refused (still opted out)', (r ->> 'opted_out')::boolean and r ->> 'reason' = 'undo_closed' and not (r ->> 'can_undo')::boolean, r::text);
  perform pg_temp.su();
  perform pg_temp.res('35 consent record keeps every change, oldest first', (select array_agg(opted_out order by id) from public.email_consent_events
    where email_lc = 'alice.r284@example.com' and topic = 'trial') = array[true, false, true], '');
  perform pg_temp.as_service();
  r := public.email_unsub_link(null, 'alice.r284@example.com', 'trial');
  perform pg_temp.res('36 the sender is told (opted out, same token)', (r ->> 'opted_out')::boolean and r ->> 'token' = a, r::text);
  r := public.email_unsub2_set(pg_temp.get('w'), true, 'one_click');
  perform pg_temp.su();
  perform pg_temp.res('37 one-click (edge function) path: recorded as one_click', (r ->> 'opted_out')::boolean and exists (select 1 from public.email_consent_events
    where email_lc = 'alice.r284@example.com' and topic = 'welcome' and source = 'one_click' and opted_out), r::text);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 4x: v1 links (0165) still work; the 0165 path is recorded too; "everything" covers every topic
do $$
declare v1 text; r jsonb;
begin
  perform pg_temp.as_service();
  v1 := public.email_unsub_token(null, 'dave.r284@example.com');
  perform pg_temp.as_anon();
  r := public.public_email_prefs_get(v1);
  perform pg_temp.res('40 a v1 link still opens (topic all, masked)', (r ->> 'ok')::boolean and r ->> 'topic' = 'all' and r ->> 'email' = 'd***@example.com', r::text);
  r := public.public_email_prefs_set(v1, true);
  perform pg_temp.su();
  perform pg_temp.res('41 v1 = nothing optional from Helm (every topic)', public.email_topic_opted_out(null, 'dave.r284@example.com', 'trial')
    and public.email_topic_opted_out(null, 'dave.r284@example.com', 'welcome') and public.email_topic_opted_out(null, 'dave.r284@example.com', 'activity'), r::text);
  perform pg_temp.as_service();
  perform public.email_unsub_set(public.email_unsub_token(null, 'erin.r284@example.com'), true, 'mailto');
  perform pg_temp.su();
  perform pg_temp.res('42 the old 0165 function lands in the consent record', exists (select 1 from public.email_consent_events
    where email_lc = 'erin.r284@example.com' and topic = 'all' and source = 'mailto' and opted_out), '');
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 5x: senders respect it - follow-up / greeting insert gates, the follow-up lane check, the skip note
do $$
declare s text := pg_temp.get('s'); r jsonb; okid uuid := gen_random_uuid(); skid uuid := gen_random_uuid(); st1 text; st2 text; n1 text; n2 text;
begin
  perform pg_temp.as_anon();
  r := public.public_email_prefs_set(s, true);
  perform pg_temp.res('50 a studio follow-up link: sender = the studio', (r ->> 'opted_out')::boolean and r ->> 'sender' = 'Studio A' and r ->> 'topic' = 'follow_up', r::text);
  perform pg_temp.su();
  insert into public.comms_outbox (id, org_id, purpose, channel, recipient, dedupe_key) values
    (skid, 'a0000000-0000-4000-8000-000000000001', 'follow_up', 'email', 'Carol.R284@example.com', 'r284-test-skip'),
    (okid, 'a0000000-0000-4000-8000-000000000001', 'follow_up', 'email', 'frank.r284@example.com', 'r284-test-ok');
  select status into st1 from public.comms_outbox where id = skid;
  select status into st2 from public.comms_outbox where id = okid;
  perform pg_temp.res('51 follow-up to the opted-out address stored skipped, another address stays pending', st1 = 'skipped' and st2 = 'pending', st1 || '/' || st2);
  perform pg_temp.res('52 the skip is noted with a reason (no address stored)', exists (select 1 from public.email_optout_skips
    where lane = 'comms' and row_id = skid and topic = 'follow_up' and reason = 'opted_out')
    and not exists (select 1 from public.email_optout_skips where row_id = okid), '');
  perform pg_temp.as_service();
  r := public.comms_outbox_unsub2(okid);
  perform pg_temp.put('frank', r ->> 'token');
  perform pg_temp.res('53 the lane check: pending row not opted out, has a v2 token', (r ->> 'ok')::boolean and not (r ->> 'opted_out')::boolean
    and r ->> 'token' ~ '^v2\.', r::text);
  perform public.email_unsub2_set(r ->> 'token', true, 'link');
  r := public.comms_outbox_unsub2(okid);
  perform pg_temp.res('54 opted out after it was queued -> the lane check says skip', (r ->> 'opted_out')::boolean, r::text);
  perform pg_temp.res('55 skip note via the service call: once per row', public.email_optout_note_skip('comms', okid, 'a0000000-0000-4000-8000-000000000001', 'follow_up', 'opted_out')
    and public.email_optout_note_skip('comms', okid, 'a0000000-0000-4000-8000-000000000001', 'follow_up', 'opted_out')
    and not public.email_optout_note_skip('comms', okid, null, 'follow_up', 'whatever'), '');
  perform pg_temp.su();
  perform pg_temp.res('56 ... one note row', (select count(*) from public.email_optout_skips where row_id = okid) = 1, '');
  perform pg_temp.res('57 the other studio is not affected', not public.email_topic_opted_out('b0000000-0000-4000-8000-000000000001', 'carol.r284@example.com', 'follow_up'), '');
  perform pg_temp.as_service();
  perform public.email_unsub2_set((public.email_unsub_link('a0000000-0000-4000-8000-000000000001', 'gina.r284@example.com', 'greetings')) ->> 'token', true, 'link');
  perform pg_temp.su();
  insert into public.notifications (org_id, channel, recipient, kind, status) values
    ('a0000000-0000-4000-8000-000000000001', 'email', 'gina.r284@example.com', 'nurture_birthday', 'simulated'),
    ('a0000000-0000-4000-8000-000000000001', 'email', 'carol.r284@example.com', 'nurture_birthday', 'simulated');
  select string_agg(recipient || '=' || status, ',' order by recipient) into n1 from public.notifications where recipient like '%.r284@example.com';
  perform pg_temp.res('58 greetings: the opted-out address suppressed; follow-up opt-out does not stop greetings', n1 = 'carol.r284@example.com=simulated,gina.r284@example.com=suppressed', n1);
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 6x: signed in - my own address only
do $$
declare r jsonb; e text;
begin
  perform pg_temp.login('a_admin@a.test');
  r := public.my_email_prefs();
  perform pg_temp.res('60 my prefs: my own address, three Helm topics, all on', (r ->> 'ok')::boolean and r ->> 'email' = 'a_admin@a.test'
    and jsonb_array_length(r -> 'topics') = 3 and not (r ->> 'all_opted_out')::boolean
    and not exists (select 1 from jsonb_array_elements(r -> 'topics') x where (x ->> 'opted_out')::boolean), r::text);
  r := public.set_my_email_pref('activity', true);
  perform pg_temp.res('61 turn one topic off', exists (select 1 from jsonb_array_elements(r -> 'topics') x where x ->> 'topic' = 'activity' and (x ->> 'opted_out')::boolean), r::text);
  r := public.set_my_email_pref('all', true);
  r := public.set_my_email_pref('all', false);
  e := pg_temp.try($q$ select public.set_my_email_pref('follow_up', true) $q$) || '|' || pg_temp.try($q$ select public.set_my_email_pref('x', true) $q$);
  perform pg_temp.res('62 only Helm topics / all from settings', e like '22023%|22023%', e);
  e := pg_temp.try($q$ select count(*) from public.email_optout_topics $q$) || pg_temp.try($q$ select public.email_unsub_link(null, 'a_admin@a.test', 'trial') $q$);
  perform pg_temp.res('63 signed in: no table, no service call', (length(e) - length(replace(e, '42501', ''))) / 5 = 2, e);
  perform pg_temp.su();
  perform pg_temp.res('64 recorded as settings, my address only', public.email_topic_opted_out(null, 'a_admin@a.test', 'activity')
    and not public.email_topic_opted_out(null, 'a_admin@a.test', 'trial') and not public.email_is_opted_out(null, 'a_admin@a.test')
    and exists (select 1 from public.email_consent_events where email_lc = 'a_admin@a.test' and topic = 'activity' and source = 'settings')
    and exists (select 1 from public.email_consent_events where email_lc = 'a_admin@a.test' and topic = 'all' and source = 'settings' and not opted_out)
    and not exists (select 1 from public.email_consent_events where email_lc = 'a_staff@a.test'), '');
  perform pg_temp.login('b_admin@b.test');
  r := public.my_email_prefs();
  perform pg_temp.res('65 another person sees only theirs', r ->> 'email' = 'b_admin@b.test'
    and not exists (select 1 from jsonb_array_elements(r -> 'topics') x where (x ->> 'opted_out')::boolean), r::text);
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- 7x: rate limit, never deletes, idempotent
do $$
declare t text := pg_temp.get('b'); r jsonb; i int; d text;
begin
  perform pg_temp.as_anon();
  for i in 1..21 loop r := public.public_email_prefs_get(t); end loop;
  perform pg_temp.res('70 the same token is rate-limited (per token)', r ->> 'reason' = 'rate' and not (r ->> 'ok')::boolean, r::text);
  perform pg_temp.su();
  select string_agg(p.proname, ',') into d from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and (p.proname like '\_r284\_%' or p.proname in ('email_unsub_link', 'email_topic_opted_out', 'comms_outbox_unsub2',
     'email_optout_note_skip', 'email_unsub2_status', 'email_unsub2_set', 'public_email_prefs_get', 'public_email_prefs_set', 'my_email_prefs', 'set_my_email_pref'))
     and (position('delete ' in lower(pg_get_functiondef(p.oid))) > 0 or position('truncate' in lower(pg_get_functiondef(p.oid))) > 0);
  perform pg_temp.res('71 no 0464 function deletes or truncates anything', d is null, coalesce(d, ''));
  perform pg_temp.res('72 consent table is append-only for the app (no update / delete grants)', not has_table_privilege('authenticated', 'public.email_consent_events', 'update')
    and not has_table_privilege('anon', 'public.email_consent_events', 'delete') and not has_table_privilege('service_role', 'public.email_consent_events', 'delete'), '');
  perform pg_temp.res('73 every security definer function pins search_path', not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef and (p.proname like '\_r284\_%' or p.proname like 'public\_email\_prefs\_%' or p.proname like '%email\_pref%')
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) c where c like 'search_path=%')), '');
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- applied again with opt-outs present (0165 rows, topic rows, links): nothing added, changed or lost
select pg_temp.put('before', (select count(*) || '/' || md5(string_agg(to_jsonb(e)::text, ',' order by e.id)) from public.email_consent_events e)
  || '|' || (select md5(string_agg(to_jsonb(t)::text, ',' order by t.org_key, t.email_lc, t.topic)) from public.email_optout_topics t)
  || '|' || (select md5(string_agg(to_jsonb(o)::text, ',' order by o.org_key, o.email_lc)) from public.email_optouts o)
  || '|' || (select md5(string_agg(to_jsonb(k)::text, ',' order by k.id)) from public.email_unsub_links k));
set client_min_messages = error;
\ir ../../supabase/migrations/0464_r284_email_unsubscribe.sql
set client_min_messages = warning;
select pg_temp.res('74 applied again: consent record, opt-outs and links unchanged', pg_temp.get('before') =
  (select count(*) || '/' || md5(string_agg(to_jsonb(e)::text, ',' order by e.id)) from public.email_consent_events e)
  || '|' || (select md5(string_agg(to_jsonb(t)::text, ',' order by t.org_key, t.email_lc, t.topic)) from public.email_optout_topics t)
  || '|' || (select md5(string_agg(to_jsonb(o)::text, ',' order by o.org_key, o.email_lc)) from public.email_optouts o)
  || '|' || (select md5(string_agg(to_jsonb(k)::text, ',' order by k.id)) from public.email_unsub_links k), pg_temp.get('before'));
select pg_temp.res('75 nothing deleted: every opt-out row still there', (select count(*) from public.email_optout_topics) >= 4
  and (select count(*) from public.email_optouts) >= 2, '');

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R284-UNSUBSCRIBE-0464: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R284-UNSUBSCRIBE-0464: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
