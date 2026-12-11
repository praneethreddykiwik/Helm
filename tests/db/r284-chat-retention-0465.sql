-- r284-chat-retention-0465.sql -- R284 (0465): team-chat files deleted automatically, studio opt-in.
-- Proves:
--   (a) every studio starts Off; only a studio ADMIN of that studio can read / preview / change it (staff, anon, another studio no);
--   (b) turning on needs confirm, starts a 7-day grace period, writes an audit row + a security event + an admins-only bell;
--       turning off needs no confirm and stops everything; a longer period keeps the date, a shorter one starts a new grace;
--   (c) chat_file_retention_due lists ONLY chat-media objects of opted-in studios after the grace period, older than the cutoff
--       (boundaries: N days + 1 minute yes, N days - 1 minute no), referenced by exactly one live photo / voice message of that
--       studio, first folder exactly the studio id; never another studio, another bucket, a look-alike / nested / capital / bare
--       path, a shared key, a deleted message, a text / card message, the sample studio, a suspended / held studio, or while the
--       Helm emergency stop is on;
--   (d) record: 'planned' accepts only re-checked items (forged ones refused), 'removed' only a planned item that Storage no
--       longer has (then the message shows removed, its text untouched), 'failed' lists it again; re-runs change nothing;
--   (e) the job calls are service role only; signed-in people can never set the removed columns;
--   (f) no table in public loses a row; trial-retention lists classify the two new tables.
-- Re-applies 0465 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0465_r284_chat_file_retention.sql
\ir ../../supabase/migrations/0465_r284_chat_file_retention.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal2')::text, false);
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
begin execute p_sql; return 'ok'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;

-- a chat message with a file (superuser; triggers off so the hostile shapes can be written), + its Storage object
create or replace function pg_temp.msg(p_org uuid, p_conv uuid, p_age interval, p_kind text default 'image', p_path text default null,
                                       p_object boolean default true, p_bucket text default 'chat-media', p_size bigint default 1000)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_path text;
begin
  v_path := coalesce(p_path, p_org::text || '/' || p_conv::text || '/' || replace(gen_random_uuid()::text, '-', '') || '.jpg');
  set local session_replication_role = replica;
  insert into public.chat_messages(id, conversation_id, org_id, sender_id, kind, body, media_path, media_mime, created_at)
    values (v_id, p_conv, p_org, (select id from auth.users where email = 'a_staff@a.test'), p_kind, 'caption ' || v_id::text,
            case when p_kind in ('image', 'voice') then v_path end, 'image/jpeg', now() - p_age);
  set local session_replication_role = origin;
  if p_object and p_kind in ('image', 'voice') then
    insert into storage.objects(bucket_id, name, metadata) values (p_bucket, v_path, jsonb_build_object('size', p_size));
  end if;
  return v_id;
end $$;
create or replace function pg_temp.due(p_limit integer default 500) returns setof text language plpgsql as $$
declare r record; begin
  perform pg_temp.as_service();
  for r in select * from public.chat_file_retention_due(p_limit) loop
    return next r.org_id::text || '|' || r.message_id::text || '|' || r.bucket || '|' || r.name || '|' || coalesce(r.size_bytes::text, '-') || '|' || r.days || '|' || r.planned || '|' || r.in_storage;
  end loop;
  perform pg_temp.su();
end $$;
create or replace function pg_temp.due_ids() returns text[] language sql as $$
  select coalesce(array_agg(split_part(x, '|', 2) order by split_part(x, '|', 2)), '{}') from pg_temp.due() x $$;
create or replace function pg_temp.ids(variadic p text[]) returns text[] language sql as $$
  select coalesce(array_agg(x order by x), '{}') from unnest(p) x $$;
create or replace function pg_temp.item(p_mid uuid) returns jsonb language sql as $$
  select jsonb_build_object('message_id', m.id, 'name', m.media_path) from public.chat_messages m where m.id = p_mid $$;
create or replace function pg_temp.record(p_org uuid, p_stage text, p_items jsonb) returns text[] language plpgsql as $$
declare v text[]; begin
  perform pg_temp.as_service();
  select coalesce(array_agg(r.message_id::text order by r.message_id::text), '{}') into v from public.chat_file_retention_record(p_org, p_stage, p_items) r;
  perform pg_temp.su(); return v;
end $$;
create or replace function pg_temp.counts() returns jsonb language plpgsql as $$
declare t record; n bigint; v jsonb := '{}'::jsonb; begin
  for t in select c.oid::regclass::text as rel from pg_class c join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' and c.relkind in ('r', 'p') order by 1 loop
    execute 'select count(*) from ' || t.rel into n;
    v := v || jsonb_build_object(t.rel, n);
  end loop;
  return v;
end $$;

-- ---- setup ------------------------------------------------------------------------------------------------------------------------
do $$
declare A uuid := 'a0000000-0000-4000-8000-000000000001'; B uuid := 'b0000000-0000-4000-8000-000000000001';
        S uuid := '00000000-0000-4000-8000-000000000001'; ca uuid := gen_random_uuid(); cb uuid := gen_random_uuid(); cs uuid := gen_random_uuid();
begin
  perform pg_temp.su();
  -- 0024's key check is NOT VALID (older rows may break it): drop it inside this rolled-back transaction to write such rows
  alter table public.chat_messages drop constraint if exists chat_messages_media_path_chk;
  insert into public.organizations(id, name, currency, timezone, brand, plan, created_at)
    values (S, 'Helm sample', 'INR', 'Asia/Kolkata', '{}'::jsonb, 'pro', now()) on conflict (id) do nothing;
  set local session_replication_role = replica;
  insert into public.chat_conversations(id, org_id, kind, title) values (ca, A, 'group', 'A team'), (cb, B, 'group', 'B team'), (cs, S, 'group', 'S team');
  insert into public.chat_members(conversation_id, user_id, org_id) values (ca, (select id from auth.users where email = 'a_staff@a.test'), A);
  set local session_replication_role = origin;
  perform pg_temp.put('A', A::text); perform pg_temp.put('B', B::text); perform pg_temp.put('S', S::text);
  perform pg_temp.put('CA', ca::text); perform pg_temp.put('CB', cb::text);
  -- Studio A: old photo (40 d), old voice (60 d), new photo (5 d), boundary photos (30 d - 1 min, and 30 d + 1 min at first clean-up)
  perform pg_temp.put('A_OLD', pg_temp.msg(A, ca, interval '40 days', 'image', null, true, 'chat-media', 2097152)::text);
  perform pg_temp.put('A_VOICE', pg_temp.msg(A, ca, interval '60 days', 'voice', null, true, 'chat-media', 1048576)::text);
  perform pg_temp.put('A_NEW', pg_temp.msg(A, ca, interval '5 days')::text);
  perform pg_temp.put('A_EDGE_IN', pg_temp.msg(A, ca, interval '30 days 1 minute')::text);
  perform pg_temp.put('A_EDGE_OUT', pg_temp.msg(A, ca, interval '29 days 23 hours 59 minutes')::text);
  -- hostile / never shapes in Studio A (all old)
  perform pg_temp.put('A_TEXT', pg_temp.msg(A, ca, interval '50 days', 'text')::text);
  perform pg_temp.put('A_CARD', pg_temp.msg(A, ca, interval '50 days', 'card')::text);
  perform pg_temp.put('A_DELETED', pg_temp.msg(A, ca, interval '50 days')::text);
  update public.chat_messages set deleted = true where id = pg_temp.get('A_DELETED')::uuid;
  perform pg_temp.put('A_WRONG_BUCKET', pg_temp.msg(A, ca, interval '50 days', 'image', null, true, 'event-docs')::text);
  perform pg_temp.put('A_NO_OBJECT', pg_temp.msg(A, ca, interval '50 days', 'image', null, false)::text);
  perform pg_temp.put('A_OTHER_FOLDER', pg_temp.msg(A, ca, interval '50 days', 'image', B::text || '/' || cb::text || '/aaaa.jpg')::text);
  perform pg_temp.put('A_LOOKALIKE', pg_temp.msg(A, ca, interval '50 days', 'image', A::text || 'x/' || ca::text || '/bbbb.jpg')::text);
  perform pg_temp.put('A_UPPER', pg_temp.msg(A, ca, interval '50 days', 'image', upper(A::text) || '/' || ca::text || '/cccc.jpg')::text);
  perform pg_temp.put('A_NESTED', pg_temp.msg(A, ca, interval '50 days', 'image', 'other/' || A::text || '/' || ca::text || '/dddd.jpg')::text);
  perform pg_temp.put('A_DOTS', pg_temp.msg(A, ca, interval '50 days', 'image', A::text || '/' || ca::text || '/../eeee.jpg')::text);
  perform pg_temp.put('A_BARE', pg_temp.msg(A, ca, interval '50 days', 'image', A::text)::text);
  perform pg_temp.put('A_SHARED1', pg_temp.msg(A, ca, interval '50 days', 'image', A::text || '/' || ca::text || '/shared.jpg')::text);
  perform pg_temp.put('A_SHARED2', pg_temp.msg(A, ca, interval '45 days', 'image', A::text || '/' || ca::text || '/shared.jpg', false)::text);
  -- Studio B: old files, setting Off
  perform pg_temp.put('B_OLD', pg_temp.msg(B, cb, interval '400 days')::text);
  -- the Helm sample studio: old files, a setting row written by hand
  perform pg_temp.put('S_OLD', pg_temp.msg(S, cs, interval '400 days')::text);
  perform pg_temp.put('NOBJ0', (select count(*) from storage.objects)::text);
  perform pg_temp.put('COUNTS0', pg_temp.counts()::text);
end $$;

-- ---- 1) (a) default off, admin only ------------------------------------------------------------------------------------------------
do $$ declare v jsonb; begin
  perform pg_temp.login('a_admin@a.test'); v := public.chat_file_retention_get(); perform pg_temp.su();
  perform pg_temp.res('01 (a) default: Off for the studio (days 0, no date, no row)', (v ->> 'days')::int = 0 and not (v ->> 'on')::boolean
    and v ->> 'first_cleanup_at' is null and not exists (select 1 from public.chat_file_retention), v::text);
  perform pg_temp.res('02 (a) Off: the job is handed nothing (every studio)', cardinality(pg_temp.due_ids()) = 0);
  perform pg_temp.login('a_staff@a.test');
  perform pg_temp.res('03 (a) a non-admin team member cannot read, preview or change it',
    pg_temp.try('select public.chat_file_retention_get()') like '42501%' and pg_temp.try('select public.chat_file_retention_preview(30)') like '42501%'
    and pg_temp.try('select public.chat_file_retention_set(30, true)') like '42501%');
  perform pg_temp.as_anon();
  perform pg_temp.res('04 (a) signed out: no call at all', pg_temp.try('select public.chat_file_retention_get()') like '42501%'
    and pg_temp.try('select public.chat_file_retention_set(30, true)') like '42501%');
  perform pg_temp.login('a_admin@a.test');
  perform pg_temp.res('05 (e) the two tables are closed to the app (no select / insert / update for signed-in people)',
    pg_temp.try('select count(*) from public.chat_file_retention') like '42501%' and pg_temp.try('select count(*) from public.chat_media_removals') like '42501%'
    and pg_temp.try('insert into public.chat_file_retention(org_id, days, first_cleanup_at) values (public.current_org_id(), 30, now())') like '42501%');
  perform pg_temp.res('06 (e) the job calls are refused to a studio admin', pg_temp.try('select * from public.chat_file_retention_due(10)') like '42501%'
    and pg_temp.try('select * from public.chat_file_retention_record(public.current_org_id(), ' || quote_literal('removed') || ', ' || quote_literal('[]') || '::jsonb)') like '42501%');
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) (b) turning on: confirm, grace period, audit, bell ------------------------------------------------------------------------
do $$ declare v jsonb; p jsonb; r text; n_audit int; begin
  perform pg_temp.login('a_admin@a.test');
  r := pg_temp.try('select public.chat_file_retention_set(30)');
  perform pg_temp.su();
  perform pg_temp.res('07 (b) turning on without confirm is refused and writes nothing', r like '22023%' and not exists (select 1 from public.chat_file_retention)
    and not exists (select 1 from public.audit_log where action = 'chat_retention.set'), r);
  perform pg_temp.login('a_admin@a.test');
  p := public.chat_file_retention_preview(30);
  v := public.chat_file_retention_set(30, true);
  perform pg_temp.su();
  perform pg_temp.res('08 (b) on: 30 days, first clean-up 7 days from now, grace shown',
    (v ->> 'days')::int = 30 and (v ->> 'grace')::boolean
    and abs(extract(epoch from ((v ->> 'first_cleanup_at')::timestamptz - (now() + interval '7 days')))) < 5 and v ->> 'first_cleanup_date' is not null, v::text);
  -- at the first clean-up (now + 7 d) the cutoff is now - 23 d: A_OLD, A_VOICE, A_EDGE_IN, A_EDGE_OUT (not A_NEW, not the never shapes)
  perform pg_temp.res('09 (b) preview: about 4 files / 2 MB + 1 MB + 2 KB at the first clean-up, numbers only',
    (p ->> 'files')::int = 4 and (p ->> 'bytes')::bigint = 2097152 + 1048576 + 2000 and not (p::text ~ 'jpg'), p::text);
  select count(*) into n_audit from public.audit_log a where a.action = 'chat_retention.set' and a.org_id = pg_temp.get('A')::uuid
     and a.actor = (select id from auth.users where email = 'a_admin@a.test') and (a.changed ->> 'from_days')::int = 0 and (a.changed ->> 'to_days')::int = 30;
  perform pg_temp.res('10 (b) one audit row: who, when, from 0 to 30', n_audit = 1);
  perform pg_temp.res('11 (b) one security event + one admins-only bell (studio_security, chat_file_retention)',
    (select count(*) from public.studio_security_events e where e.org_id = pg_temp.get('A')::uuid and e.kind = 'chat_file_retention') = 1
    and (select count(*) from public.notifications n where n.org_id = pg_temp.get('A')::uuid and n.kind = 'studio_security'
          and n.detail ->> 'event' = 'chat_file_retention' and n.detail ->> 'label' like '%turned on automatic deletion of team chat files older than 30 days. First clean-up on%') = 1);
  perform pg_temp.login('a_staff@a.test');
  perform pg_temp.res('12 (b) the bell row is hidden from a non-admin', not exists (select 1 from public.notifications n where n.kind = 'studio_security' and n.detail ->> 'event' = 'chat_file_retention'));
  perform pg_temp.login('a_admin@a.test');
  perform pg_temp.res('13 (b) the admin sees it', exists (select 1 from public.notifications n where n.kind = 'studio_security' and n.detail ->> 'event' = 'chat_file_retention'));
  perform pg_temp.su();
  perform pg_temp.res('14 (b) grace period: nothing is handed to the job for 7 days', cardinality(pg_temp.due_ids()) = 0);
  perform pg_temp.login('b_admin@b.test'); v := public.chat_file_retention_get(); perform pg_temp.su();
  perform pg_temp.res('15 (a) another studio still Off and sees only its own numbers', (v ->> 'days')::int = 0 and (v ->> 'removed_files')::int = 0, v::text);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) (c) after the grace period: exactly the right files ------------------------------------------------------------------------
do $$ declare d text[]; rows text[]; begin
  update public.chat_file_retention set first_cleanup_at = now() - interval '1 minute' where org_id = pg_temp.get('A')::uuid;
  d := pg_temp.due_ids();
  perform pg_temp.res('16 (c) after the grace: exactly the 3 old photo / voice files of Studio A (30 d + 1 min yes, 30 d - 1 min no)',
    d = pg_temp.ids(pg_temp.get('A_OLD'), pg_temp.get('A_VOICE'), pg_temp.get('A_EDGE_IN')), d::text);
  select array_agg(x) into rows from pg_temp.due() x;
  perform pg_temp.res('17 (c) every row: chat-media, first folder = Studio A, days 30, size from Storage, not planned, in storage',
    (select bool_and(split_part(x, '|', 3) = 'chat-media' and split_part(split_part(x, '|', 4), '/', 1) = pg_temp.get('A')
                     and split_part(x, '|', 1) = pg_temp.get('A') and split_part(x, '|', 6) = '30' and split_part(x, '|', 7) = 'false'
                     and split_part(x, '|', 8) = 'true') from unnest(rows) x)
    and exists (select 1 from unnest(rows) x where split_part(x, '|', 2) = pg_temp.get('A_OLD') and split_part(x, '|', 5) = '2097152'), rows::text);
  perform pg_temp.res('18 (c) never: new file, text / card, deleted message, other bucket, no object, other / look-alike / capital / nested / dots / bare path, shared key',
    not (d && array[pg_temp.get('A_NEW'), pg_temp.get('A_EDGE_OUT'), pg_temp.get('A_TEXT'), pg_temp.get('A_CARD'), pg_temp.get('A_DELETED'),
                    pg_temp.get('A_WRONG_BUCKET'), pg_temp.get('A_NO_OBJECT'), pg_temp.get('A_OTHER_FOLDER'), pg_temp.get('A_LOOKALIKE'),
                    pg_temp.get('A_UPPER'), pg_temp.get('A_NESTED'), pg_temp.get('A_DOTS'), pg_temp.get('A_BARE'), pg_temp.get('A_SHARED1'),
                    pg_temp.get('A_SHARED2')]));
  perform pg_temp.res('19 (c) Studio B (Off) and the sample studio are never listed', not (d && array[pg_temp.get('B_OLD'), pg_temp.get('S_OLD')]));
  -- the sample studio with a setting row written by hand (the call refuses it): still never listed
  insert into public.chat_file_retention(org_id, days, on_since, first_cleanup_at) values (pg_temp.get('S')::uuid, 30, now() - interval '30 days', now() - interval '20 days');
  perform pg_temp.res('20 (c) the Helm sample studio: never, even with a setting row', not (pg_temp.due_ids() && array[pg_temp.get('S_OLD')])
    and public._r465_hold(pg_temp.get('S')::uuid) = 'sample' and public._r465_hold('a5a5a5a5-0166-4000-8000-000000000001'::uuid) = 'sample');
  -- held studios
  insert into public.studio_subscriptions(org_id, status, updated_at) values (pg_temp.get('A')::uuid, 'suspended', now())
    on conflict (org_id) do update set status = 'suspended';
  perform pg_temp.res('21 (c) a suspended studio: nothing', cardinality(pg_temp.due_ids()) = 0 and public._r465_hold(pg_temp.get('A')::uuid) = 'suspended');
  update public.studio_subscriptions set status = 'active' where org_id = pg_temp.get('A')::uuid;
  insert into public.trial_retention_schedule(org_id, status, updated_at) values (pg_temp.get('A')::uuid, 'held', now());
  perform pg_temp.res('22 (c) a studio whose free-trial deletion is held: nothing', cardinality(pg_temp.due_ids()) = 0);
  delete from public.trial_retention_schedule where org_id = pg_temp.get('A')::uuid;
  insert into public.helm_env_settings(key, value) values ('chat_file_cleanup_stop', 'true'::jsonb) on conflict (key) do update set value = excluded.value;
  perform pg_temp.res('23 (c) the Helm emergency stop: nothing', cardinality(pg_temp.due_ids()) = 0);
  update public.helm_env_settings set value = 'false'::jsonb where key = 'chat_file_cleanup_stop';
  perform pg_temp.res('24 (c) back to normal: the same 3 files', cardinality(pg_temp.due_ids()) = 3);
  perform pg_temp.res('25 (c) the per-run limit is respected', cardinality(array(select pg_temp.due(2))) = 2);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) (d) record: planned -> delete -> removed; forged items refused; re-runs change nothing -----------------------------------
do $$ declare A uuid := pg_temp.get('A')::uuid; got text[]; good jsonb; bad jsonb; body0 text; begin
  good := jsonb_build_array(pg_temp.item(pg_temp.get('A_OLD')::uuid), pg_temp.item(pg_temp.get('A_VOICE')::uuid));
  bad := jsonb_build_array(pg_temp.item(pg_temp.get('A_NEW')::uuid), pg_temp.item(pg_temp.get('A_WRONG_BUCKET')::uuid),
           pg_temp.item(pg_temp.get('A_OTHER_FOLDER')::uuid), pg_temp.item(pg_temp.get('A_SHARED1')::uuid), pg_temp.item(pg_temp.get('B_OLD')::uuid),
           jsonb_build_object('message_id', pg_temp.get('A_OLD'), 'name', A::text || '/' || pg_temp.get('CA') || '/zzzz.jpg'),
           jsonb_build_object('message_id', 'not-a-uuid', 'name', A::text || '/x'), '"junk"'::jsonb);
  got := pg_temp.record(A, 'planned', bad);
  perform pg_temp.res('26 (d) planned: every forged / not-due item refused (new, other bucket, other folder, shared, other studio, wrong name, junk)',
    cardinality(got) = 0 and not exists (select 1 from public.chat_media_removals), got::text);
  got := pg_temp.record(pg_temp.get('B')::uuid, 'planned', jsonb_build_array(pg_temp.item(pg_temp.get('B_OLD')::uuid)));
  perform pg_temp.res('27 (d) planned for Studio B (Off): refused', cardinality(got) = 0);
  got := pg_temp.record(A, 'planned', good);
  perform pg_temp.res('28 (d) planned: the 2 due items accepted and recorded BEFORE the delete (message, path, size, days, time)',
    got = pg_temp.ids(pg_temp.get('A_OLD'), pg_temp.get('A_VOICE'))
    and (select count(*) from public.chat_media_removals r where r.status = 'planned' and r.org_id = A and r.days = 30 and r.planned_at is not null
          and r.size_bytes in (2097152, 1048576) and r.bucket = 'chat-media') = 2, got::text);
  got := pg_temp.record(A, 'removed', good);
  perform pg_temp.res('29 (d) removed while Storage still has the files: refused, nothing marked',
    cardinality(got) = 0 and not exists (select 1 from public.chat_messages m where m.media_removed_at is not null));
  -- the job deletes the files from Storage (what comms-dispatch does through the Storage API)
  body0 := (select body from public.chat_messages where id = pg_temp.get('A_OLD')::uuid);
  delete from storage.objects where bucket_id = 'chat-media' and name in (select m.media_path from public.chat_messages m where m.id in (pg_temp.get('A_OLD')::uuid, pg_temp.get('A_VOICE')::uuid));
  got := pg_temp.record(A, 'removed', good);
  perform pg_temp.res('30 (d) removed after the delete: both recorded, the messages say removed after 30 days, the text is untouched',
    got = pg_temp.ids(pg_temp.get('A_OLD'), pg_temp.get('A_VOICE'))
    and (select count(*) from public.chat_media_removals r where r.status = 'removed' and r.removed_at is not null) = 2
    and (select count(*) from public.chat_messages m where m.media_removed_at is not null and m.media_removed_days = 30) = 2
    and (select body from public.chat_messages where id = pg_temp.get('A_OLD')::uuid) = body0
    and (select media_path from public.chat_messages where id = pg_temp.get('A_OLD')::uuid) is not null, got::text);
  perform pg_temp.res('31 (d) re-run: removed files are not listed again, a second removed changes nothing',
    pg_temp.due_ids() = pg_temp.ids(pg_temp.get('A_EDGE_IN')) and cardinality(pg_temp.record(A, 'removed', good)) = 0
    and (select count(*) from public.chat_media_removals) = 2);
  -- planned, then the delete happened but the "removed" call was lost: listed as planned + gone, recorded on the next run
  perform pg_temp.record(A, 'planned', jsonb_build_array(pg_temp.item(pg_temp.get('A_EDGE_IN')::uuid)));
  delete from storage.objects where bucket_id = 'chat-media' and name = (select media_path from public.chat_messages where id = pg_temp.get('A_EDGE_IN')::uuid);
  perform pg_temp.put('D32', (select count(*) from pg_temp.due() x where split_part(x, '|', 2) = pg_temp.get('A_EDGE_IN')
                                and split_part(x, '|', 7) = 'true' and split_part(x, '|', 8) = 'false')::text);
  got := pg_temp.record(A, 'removed', jsonb_build_array(pg_temp.item(pg_temp.get('A_EDGE_IN')::uuid)));
  perform pg_temp.res('32 (d) planned + already gone: listed once as planned / not in storage, then recorded',
    pg_temp.get('D32') = '1' and got = pg_temp.ids(pg_temp.get('A_EDGE_IN')) and cardinality(pg_temp.due_ids()) = 0, pg_temp.get('D32') || ' ' || got::text);
  -- a failed delete is listed again
  update public.chat_messages set created_at = now() - interval '31 days' where id = pg_temp.get('A_EDGE_OUT')::uuid;
  perform pg_temp.record(A, 'planned', jsonb_build_array(pg_temp.item(pg_temp.get('A_EDGE_OUT')::uuid)));
  got := pg_temp.record(A, 'failed', jsonb_build_array(pg_temp.item(pg_temp.get('A_EDGE_OUT')::uuid)));
  perform pg_temp.res('33 (d) failed: recorded as failed and listed again next run',
    got = pg_temp.ids(pg_temp.get('A_EDGE_OUT'))
    and (select status from public.chat_media_removals where message_id = pg_temp.get('A_EDGE_OUT')::uuid) = 'failed'
    and pg_temp.due_ids() = pg_temp.ids(pg_temp.get('A_EDGE_OUT')),
    coalesce((select status from public.chat_media_removals where message_id = pg_temp.get('A_EDGE_OUT')::uuid), 'none') || ' ' || pg_temp.due_ids()::text);
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) (e) signed-in people cannot set the removed columns; (b) change / off ----------------------------------------------------
do $$ declare v jsonb; r text; n0 int; f0 timestamptz; begin
  perform pg_temp.login('a_staff@a.test');
  r := pg_temp.try('update public.chat_messages set media_removed_at = now(), media_removed_days = 30 where id = ' || quote_literal(pg_temp.get('A_NEW')) || '::uuid');
  perform pg_temp.su();
  perform pg_temp.res('34 (e) the sender cannot mark their own message as removed', r like '42501%'
    and (select media_removed_at from public.chat_messages where id = pg_temp.get('A_NEW')::uuid) is null, r);
  -- longer period: keeps the date; shorter: needs confirm, new grace
  f0 := (select first_cleanup_at from public.chat_file_retention where org_id = pg_temp.get('A')::uuid);
  perform pg_temp.login('a_admin@a.test');
  v := public.chat_file_retention_set(90);
  perform pg_temp.su();
  perform pg_temp.res('35 (b) 30 -> 90 days (keeps more): no confirm needed, the clean-up date stays',
    (v ->> 'days')::int = 90 and (select first_cleanup_at from public.chat_file_retention where org_id = pg_temp.get('A')::uuid) = f0, v::text);
  perform pg_temp.login('a_admin@a.test');
  r := pg_temp.try('select public.chat_file_retention_set(30)');
  v := public.chat_file_retention_set(30, true);
  perform pg_temp.su();
  perform pg_temp.res('36 (b) 90 -> 30 days (deletes more): confirm needed, a new 7-day grace period',
    r like '22023%' and (v ->> 'grace')::boolean and (select first_cleanup_at from public.chat_file_retention where org_id = pg_temp.get('A')::uuid) > now() + interval '6 days 23 hours'
    and cardinality(pg_temp.due_ids()) = 0, r);
  select count(*) into n0 from public.audit_log where action = 'chat_retention.set';
  perform pg_temp.login('a_admin@a.test'); perform public.chat_file_retention_set(30, true); perform pg_temp.su();
  perform pg_temp.res('37 (b) the same choice again: no new audit row', (select count(*) from public.audit_log where action = 'chat_retention.set') = n0);
  update public.chat_file_retention set first_cleanup_at = now() - interval '1 minute' where org_id = pg_temp.get('A')::uuid;
  perform pg_temp.login('a_admin@a.test'); v := public.chat_file_retention_set(0); perform pg_temp.su();
  perform pg_temp.res('38 (b) Off: no confirm, nothing listed at once, the date cleared, audit + bell written',
    (v ->> 'days')::int = 0 and cardinality(pg_temp.due_ids()) = 0
    and (select first_cleanup_at from public.chat_file_retention where org_id = pg_temp.get('A')::uuid) is null
    and (select count(*) from public.audit_log where action = 'chat_retention.set') = n0 + 1
    and exists (select 1 from public.notifications n where n.kind = 'studio_security' and n.detail ->> 'label' like '%turned off automatic deletion%'));
  perform pg_temp.res('39 (d) Off: planned is refused too', cardinality(pg_temp.record(pg_temp.get('A')::uuid, 'planned',
    jsonb_build_array(pg_temp.item(pg_temp.get('A_EDGE_OUT')::uuid)))) = 0);
  perform pg_temp.login('a_admin@a.test'); v := public.chat_file_retention_get(); perform pg_temp.su();
  perform pg_temp.res('40 (a) the admin view counts what was removed (3 files, 3 MB + 1 KB), numbers only',
    (v ->> 'removed_files')::int = 3 and (v ->> 'removed_bytes')::bigint = 2097152 + 1048576 + 1000 and not (v::text ~ 'jpg'), v::text);
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) (f) nothing lost, lists, grants -------------------------------------------------------------------------------------------
do $$ declare c0 jsonb := pg_temp.get('COUNTS0')::jsonb; c1 jsonb; bad text; begin
  perform pg_temp.su();
  c1 := pg_temp.counts();
  select string_agg(k.key || ' ' || k.value || '->' || coalesce(c1 ->> k.key, 'gone'), ', ') into bad
    from jsonb_each_text(c0) k where coalesce((c1 ->> k.key)::bigint, -1) < k.value::bigint;
  perform pg_temp.res('41 (f) no table in public lost a row (every call above made)', bad is null, bad);
  perform pg_temp.res('42 (f) trial retention: the setting is kept, the removal record purged with the chat, nothing unclassified',
    'chat_file_retention' = any (public._tr184_keep_tables()) and 'chat_media_removals' = any (public._tr184_purge_tables())
    and not ('chat_file_retention' = any (public._tr184_purge_tables())) and public.trial_retention_dry_run() -> 'unclassified_tables' = '[]'::jsonb);
  perform pg_temp.res('43 (e) grants: job calls service role only; admin calls signed-in only; helpers nobody',
    has_function_privilege('service_role', 'public.chat_file_retention_due(integer)', 'execute')
    and has_function_privilege('service_role', 'public.chat_file_retention_record(uuid,text,jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.chat_file_retention_due(integer)', 'execute')
    and not has_function_privilege('anon', 'public.chat_file_retention_record(uuid,text,jsonb)', 'execute')
    and has_function_privilege('authenticated', 'public.chat_file_retention_set(integer,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.chat_file_retention_set(integer,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r465_candidates(uuid,timestamp with time zone)', 'execute')
    and not has_function_privilege('service_role', 'public._r465_hold(uuid)', 'execute'));
  perform pg_temp.res('44 (f) no delete / truncate / drop in any 0465 function; Storage is never written by SQL',
    not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
                 and (p.proname like '%r465%' or p.proname like 'chat_file_retention%')
                 and (p.prosrc ~* '\mdelete\M|\mtruncate\M|\mdrop\M' or p.prosrc ~* 'insert into storage|update storage')));
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R284-CHAT-RETENTION-0465: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R284-CHAT-RETENTION-0465: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
