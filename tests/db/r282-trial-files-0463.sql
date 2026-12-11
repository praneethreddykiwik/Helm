-- r282-trial-files-0463.sql -- R282 (0463): the automatic clean-up of uploaded files of free-trial studios whose data the trial
-- deletion has ALREADY deleted. Proves trial_retention_files_due lists ONLY the right files and trial_retention_files_mark
-- changes ONLY the three new columns:
--   (a) a deleted, ended, never-paid trial's files in the 7 studio-upload buckets are listed (exactly those);
--   (b) NOT listed: a running trial, a paid studio, the sample master, the 00000000 template, a deleted studio that later
--       went on an active plan (like the owner's paid test studio on prod), another studio (fixture Studio A) - even with status 'deleted';
--   (c) a bucket outside the allowlist (helm-manual, upload-quarantine, any other) is never listed;
--   (d) look-alike folders (<id>x/..., <id>-copy/..., <ID upper>/...), a nested other/<id>/file and a bare <id> object never listed;
--   (e) deletion switch OFF -> nothing listed (the emergency stop);
--   (f) anon, a signed-in person, a studio admin and an HQ owner cannot call either function; the service role can;
--   (g) mark: files_removed adds up, files_left set, files_checked_at set - only the three columns, only on a 'deleted' row;
--       a cleaned studio is looked at again at most once a day; the HQ list row shows removed / left / last check;
--   (h) no row of any table (public + storage) is deleted by either function; no delete / truncate / insert in their bodies;
--   (i) R284 review: trial_retention_files_mark_empty records due studios with NO file left (files_left 0, checked now) so they
--       are looked at once a day, not every run; same filters; switch off = 0; service role only; removes nothing.
-- Re-applies 0463 twice. Local disposable PG only. Fake data only. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
\ir ../../supabase/migrations/0463_r282_trial_files_cleanup.sql
\ir ../../supabase/migrations/0463_r282_trial_files_cleanup.sql
set client_min_messages = warning;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.login(p_email text, p_aal text default 'aal2') returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', p_aal)::text, false);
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
create or replace function pg_temp.mkuser(p_email text) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  update auth.users set email_confirmed_at = now() where id = u;
  return u;
end $$;
-- a new person starts a free trial (as in trial-retention-0184.sql / r282-hq-trial-deletion-0461.sql)
create or replace function pg_temp.trial(p_email text, p_name text) returns uuid language plpgsql as $$
declare r jsonb; u uuid; begin
  u := pg_temp.mkuser(p_email);
  insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (u, p_email, 'admin', null, false, now())
    on conflict (id) do update set org_id = null, role = 'admin';
  perform pg_temp.login(p_email, 'aal1');
  r := public.start_self_serve_trial(p_name, 'Asia/Kolkata', 'INR', 'demo');
  perform pg_temp.su(); return (r ->> 'org_id')::uuid;
end $$;
-- the trial ended p_days ago; the daily billing job has moved the subscription to past_due
create or replace function pg_temp.expire(p_org uuid, p_days integer) returns void language plpgsql as $$
begin
  update public.organizations set trial_ends_at = now() - make_interval(days => p_days) where id = p_org;
  update public.studio_subscriptions set status = 'past_due',
         trial_ends_at = ((now() - make_interval(days => p_days)) at time zone 'UTC')::date where org_id = p_org;
end $$;
-- the deletion has run for this studio (the schedule row the 0184 purge / TRIAL-DELETION-4 leave behind)
create or replace function pg_temp.mark_deleted(p_org uuid) returns void language plpgsql as $$
begin
  insert into public.trial_retention_schedule(org_id, status, expired_at, delete_on, deleted_at, updated_at)
    values (p_org, 'deleted', now() - interval '70 days', current_date - 1, now() - interval '1 hour', now())
    on conflict (org_id) do update set status = 'deleted', deleted_at = now() - interval '1 hour';
end $$;
-- a few files of one studio: one in every studio-upload bucket
create or replace function pg_temp.files(p_org uuid) returns void language plpgsql as $$
declare b text; begin
  foreach b in array array['booklet-snapshots', 'chat-media', 'event-docs', 'invite-media', 'member-avatars', 'task-proof', 'vendor-invoices'] loop
    insert into storage.objects(bucket_id, name) values (b, p_org::text || '/' || gen_random_uuid()::text || '/' || gen_random_uuid()::text || '.png');
  end loop;
end $$;
-- the files the service role is handed (as comms-dispatch calls it)
create or replace function pg_temp.due(p_limit integer default 1000) returns setof text language plpgsql as $$
declare r record; begin
  perform pg_temp.as_service();
  for r in select * from public.trial_retention_files_due(p_limit) loop return next r.org_id::text || '|' || r.bucket || '|' || r.name; end loop;
  perform pg_temp.su();
end $$;
create or replace function pg_temp.due_arr(p_limit integer default 1000) returns text[] language sql as $$
  select coalesce(array_agg(x order by x), '{}') from pg_temp.due(p_limit) x $$;
create or replace function pg_temp.due_orgs() returns text[] language sql as $$
  select coalesce(array_agg(distinct split_part(x, '|', 1)), '{}') from pg_temp.due(1000) x $$;
-- what storage.objects holds for one studio, in the allowlisted buckets, as the dispatcher must see it
create or replace function pg_temp.expected(p_org uuid) returns text[] language sql as $$
  select coalesce(array_agg(p_org::text || '|' || o.bucket_id || '|' || o.name order by p_org::text || '|' || o.bucket_id || '|' || o.name), '{}')
    from storage.objects o
   where split_part(o.name, '/', 1) = p_org::text and strpos(o.name, '/') > 0
     and o.bucket_id in ('booklet-snapshots', 'chat-media', 'event-docs', 'invite-media', 'member-avatars', 'task-proof', 'vendor-invoices') $$;
-- row count of every table in public + storage (a deletion anywhere changes it)
create or replace function pg_temp.counts() returns jsonb language plpgsql as $$
declare t record; n bigint; v jsonb := '{}'::jsonb; begin
  for t in select c.oid::regclass::text as rel from pg_class c join pg_namespace s on s.oid = c.relnamespace
            where s.nspname in ('public', 'storage') and c.relkind in ('r', 'p') order by 1 loop
    execute 'select count(*) from ' || t.rel into n;
    v := v || jsonb_build_object(t.rel, n);
  end loop;
  return v;
end $$;
-- a schedule row without the three new columns (to prove nothing else changes)
create or replace function pg_temp.sched_other(p_org uuid) returns text language sql as $$
  select (to_jsonb(t) - 'files_removed' - 'files_left' - 'files_checked_at')::text from public.trial_retention_schedule t where t.org_id = p_org $$;
create or replace function pg_temp.mark(p_org uuid, p_removed integer, p_left integer) returns boolean language plpgsql as $$
declare r boolean; begin
  perform pg_temp.as_service(); r := public.trial_retention_files_mark(p_org, p_removed, p_left); perform pg_temp.su(); return r;
end $$;

-- ---- setup ------------------------------------------------------------------------------------------------------------------------------
do $$ declare d uuid; d2 uuid; a uuid; p uuid; l uuid; orga uuid; sm uuid := 'a5a5a5a5-0166-4000-8000-000000000001'; tpl uuid := '00000000-0000-4000-8000-000000000001'; begin
  perform pg_temp.su();
  insert into public.platform_admins(email) values ('admin@helm.events') on conflict do nothing;
  update public.platform_admins set role = 'owner', status = 'active', require_mfa = false where email = 'admin@helm.events';
  perform pg_temp.mkuser('admin@helm.events'); perform pg_temp.mkuser('r463nobody@t.test');
  update public.helm_trial_retention set delete_enabled = false, retention_days = 60, require_email_notice = true where id;
  -- D: an ended, never-paid trial whose data the deletion has deleted (the ONLY studio whose files may go)
  d := pg_temp.trial('r463_del@t.test', 'Deleted R463 Trial'); perform pg_temp.put('D', d::text);
  perform pg_temp.expire(d, 75); perform pg_temp.mark_deleted(d);
  -- D2: a second deleted trial (the throttle / mark checks)
  d2 := pg_temp.trial('r463_del2@t.test', 'Second R463 Trial'); perform pg_temp.put('D2', d2::text);
  perform pg_temp.expire(d2, 80); perform pg_temp.mark_deleted(d2);
  -- A: a running trial, even with a (wrong) 'deleted' schedule row
  a := pg_temp.trial('r463_run@t.test', 'Running R463 Trial'); perform pg_temp.put('A', a::text); perform pg_temp.mark_deleted(a);
  -- P: an ended trial that paid
  p := pg_temp.trial('r463_paid@t.test', 'Paid R463 Studio'); perform pg_temp.put('P', p::text);
  perform pg_temp.expire(p, 75);
  insert into public.subscription_payments(org_id, amount, currency, paid_on, method) values (p, 2999, 'INR', current_date, 'upi');
  perform pg_temp.mark_deleted(p);
  -- L: deleted, then went on an active plan (prod: the owner's paid test studio)
  l := pg_temp.trial('r463_later@t.test', 'Later Paid R463'); perform pg_temp.put('L', l::text);
  perform pg_temp.expire(l, 75); perform pg_temp.mark_deleted(l);
  update public.studio_subscriptions set status = 'active' where org_id = l;
  -- the sample master and the 00000000 template, each with a 'deleted' row
  perform pg_temp.put('SM', sm::text);
  if not exists (select 1 from public.organizations where id = tpl) then insert into public.organizations(id, name) values (tpl, 'Helm Template R463'); end if;
  perform pg_temp.put('TPL', tpl::text);
  perform pg_temp.mark_deleted(sm); perform pg_temp.mark_deleted(tpl);
  -- Studio A (the fixture studio, not a free trial) with a 'deleted' row
  orga := 'a0000000-0000-4000-8000-000000000001'; perform pg_temp.put('ORGA', orga::text);
  perform pg_temp.mark_deleted(orga);
  -- files: every studio has one file in each allowlisted bucket
  perform pg_temp.files(x) from unnest(array[d, d2, a, p, l, sm, tpl, orga]) x;
  -- D also has files that must NEVER be listed
  insert into storage.buckets(id, name, public) values ('r463-other', 'r463-other', false) on conflict (id) do nothing;
  insert into storage.objects(bucket_id, name) values
    ('helm-manual', d::text || '/manual.pdf'),                                    -- (c) Helm's own manual bucket
    ('upload-quarantine', 'chat-media/' || d::text || '/x/bad.png'),              -- (c) quarantine keeps <bucket>/<studio>/...
    ('upload-quarantine', d::text || '/q.png'),                                   -- (c) even with the studio folder first
    ('r463-other', d::text || '/other.png'),                                      -- (c) any other bucket
    ('chat-media', d::text || 'x/look-alike.png'),                                -- (d) <id>x/...
    ('event-docs', d::text || '-copy/look-alike.pdf'),                            -- (d) <id>-copy/...
    ('invite-media', upper(d::text) || '/upper.png'),                             -- (d) the id in capitals
    ('invite-media', 'otherorg/' || d::text || '/nested.png'),                    -- (d) nested otherorg/<id>/file
    ('event-docs', orga::text || '/' || d::text || '/nested.pdf'),                -- (d) the id inside ANOTHER studio's folder
    ('chat-media', d::text),                                                      -- (d) a bare <id> object (no folder)
    ('member-avatars', '/' || d::text || '/lead.png');                            -- (d) a leading slash
  perform pg_temp.put('COUNTS0', pg_temp.counts()::text);
  perform pg_temp.put('NOBJ0', (select count(*) from storage.objects)::text);
exception when others then perform pg_temp.su(); insert into _rs values ('00 setup', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 1) structure + privileges ----------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 service role may call both; public / anon / authenticated may not; the HQ helper stays server only',
    has_function_privilege('service_role', 'public.trial_retention_files_due(integer)', 'execute')
    and has_function_privilege('service_role', 'public.trial_retention_files_mark(uuid,integer,integer)', 'execute')
    and not exists (select 1 from unnest(array['public.trial_retention_files_due(integer)', 'public.trial_retention_files_mark(uuid,integer,integer)',
                                               'public._r461_row(uuid,public.helm_trial_retention)']) f, unnest(array['anon', 'authenticated']) r
                     where has_function_privilege(r, f, 'execute'))
    and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid in ('public.trial_retention_files_due(integer)'::regprocedure,
                     'public.trial_retention_files_mark(uuid,integer,integer)'::regprocedure) and a.grantee = 0));
  perform pg_temp.res('02 three nullable columns (integer, integer, timestamptz); no new table; schedule still closed to the app',
    (select string_agg(column_name || ':' || data_type || ':' || is_nullable, ',' order by column_name) from information_schema.columns
      where table_schema = 'public' and table_name = 'trial_retention_schedule' and column_name in ('files_removed', 'files_left', 'files_checked_at'))
      = 'files_checked_at:timestamp with time zone:YES,files_left:integer:YES,files_removed:integer:YES'
    and to_regclass('public.trial_retention_files') is null
    and not has_table_privilege('authenticated', 'public.trial_retention_schedule', 'select,insert,update,delete')
    and not has_table_privilege('anon', 'public.trial_retention_schedule', 'select,insert,update,delete'));
  perform pg_temp.res('03 both definer + empty search_path; no delete / truncate / insert / purge in either body; mark updates the schedule only',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('trial_retention_files_due', 'trial_retention_files_mark') and p.prosecdef and p.proconfig = array['search_path=""']) = 2
    and not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
      and p.proname in ('trial_retention_files_due', 'trial_retention_files_mark', '_r461_row')
      and p.prosrc ~* '\mdelete\M|\mtruncate\M|\minsert\M|_purge_org|purge_due|\mdrop\M')
    and (select p.prosrc from pg_proc p where p.oid = 'public.trial_retention_files_due(integer)'::regprocedure) !~* '\mupdate\M'
    and (select (length(p.prosrc) - length(replace(lower(p.prosrc), 'update ', ''))) / 7 from pg_proc p
          where p.oid = 'public.trial_retention_files_mark(uuid,integer,integer)'::regprocedure) = 1
    and (select p.prosrc from pg_proc p where p.oid = 'public.trial_retention_files_mark(uuid,integer,integer)'::regprocedure)
          ~ 'update public\.trial_retention_schedule t');
exception when others then perform pg_temp.su(); insert into _rs values ('0x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 2) (e) switch OFF: nothing --------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.res('04 (e) deletion switched OFF: nothing is listed (deleted trial with files present)',
    cardinality(pg_temp.due_arr()) = 0 and cardinality(pg_temp.expected(pg_temp.get('D')::uuid)) = 7);
exception when others then perform pg_temp.su(); insert into _rs values ('2x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 3) switch ON: exactly the right files ---------------------------------------------------------------------------------------------
do $$ declare got text[]; want text[]; begin
  perform pg_temp.su();
  update public.helm_trial_retention set delete_enabled = true where id;
  got := pg_temp.due_arr();
  want := (select array_agg(x order by x) from unnest(pg_temp.expected(pg_temp.get('D')::uuid) || pg_temp.expected(pg_temp.get('D2')::uuid)) x);
  perform pg_temp.res('05 (a) a deleted, ended, never-paid trial: its 7 files (one per studio-upload bucket) are listed - exactly those, nothing more',
    got = want and cardinality(got) = 14
    and (select count(distinct split_part(x, '|', 2)) from unnest(got) x) = 7, array_to_string(got, ' ; '));
  perform pg_temp.res('06 _trial_retention_block says already_deleted for D (the 0184 answer the list relies on)',
    public._trial_retention_block(pg_temp.get('D')::uuid) = 'already_deleted', public._trial_retention_block(pg_temp.get('D')::uuid));
  perform pg_temp.res('07 (b) a running trial with a deleted row: not listed (not_expired)',
    not (pg_temp.get('A') = any (pg_temp.due_orgs())) and public._trial_retention_block(pg_temp.get('A')::uuid) = 'not_expired',
    public._trial_retention_block(pg_temp.get('A')::uuid));
  perform pg_temp.res('08 (b) a paid studio with a deleted row: not listed (has_payment)',
    not (pg_temp.get('P') = any (pg_temp.due_orgs())) and public._trial_retention_block(pg_temp.get('P')::uuid) = 'has_payment',
    public._trial_retention_block(pg_temp.get('P')::uuid));
  perform pg_temp.res('09 (b) deleted, then an active plan (like the owner''s paid test studio): not listed',
    not (pg_temp.get('L') = any (pg_temp.due_orgs())) and public._trial_retention_block(pg_temp.get('L')::uuid) = 'status_active',
    public._trial_retention_block(pg_temp.get('L')::uuid));
  perform pg_temp.res('10 (b) the sample master and the 00000000 template: not listed',
    not (pg_temp.get('SM') = any (pg_temp.due_orgs())) and not (pg_temp.get('TPL') = any (pg_temp.due_orgs()))
    and cardinality(pg_temp.expected(pg_temp.get('SM')::uuid)) = 7 and cardinality(pg_temp.expected(pg_temp.get('TPL')::uuid)) = 7);
  perform pg_temp.res('11 (b) another studio (fixture Studio A, not a trial) with a deleted row: not listed',
    not (pg_temp.get('ORGA') = any (pg_temp.due_orgs())));
  perform pg_temp.res('12 (c) helm-manual, upload-quarantine and any other bucket: never listed',
    not exists (select 1 from unnest(got) x where split_part(x, '|', 2) not in ('booklet-snapshots', 'chat-media', 'event-docs', 'invite-media',
                                                                               'member-avatars', 'task-proof', 'vendor-invoices')));
  perform pg_temp.res('13 (d) look-alikes never listed: <id>x/, <id>-copy/, capitals, otherorg/<id>/, <other studio>/<id>/, bare <id>, leading /',
    not exists (select 1 from unnest(got) x where split_part(x, '|', 3) like '%look-alike%' or split_part(x, '|', 3) like '%upper%'
                  or split_part(x, '|', 3) like '%nested%' or split_part(x, '|', 3) like '%lead%' or split_part(x, '|', 3) = pg_temp.get('D'))
    and not exists (select 1 from unnest(got) x where split_part(split_part(x, '|', 3), '/', 1) <> split_part(x, '|', 1)));
  perform pg_temp.res('14 p_limit is respected (2 -> 2 rows, 0 / negative -> 1 row, never more than 1000)',
    cardinality(pg_temp.due_arr(2)) = 2 and cardinality(pg_temp.due_arr(0)) = 1 and cardinality(pg_temp.due_arr(-5)) = 1
    and cardinality(pg_temp.due_arr(null)) = 14);
exception when others then perform pg_temp.su(); insert into _rs values ('3x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 4) (f) nobody else can call them ---------------------------------------------------------------------------------------------------
do $$ declare e1 text; e2 text; e3 text; e4 text; e5 text; e6 text; e7 text; e8 text; v_admin text; begin
  perform pg_temp.as_anon();
  e1 := pg_temp.try('select * from public.trial_retention_files_due(10)');
  e2 := pg_temp.try('select public.trial_retention_files_mark(' || quote_literal(pg_temp.get('D')) || '::uuid, 1, 0)');
  perform pg_temp.login('r463nobody@t.test');
  e3 := pg_temp.try('select * from public.trial_retention_files_due(10)');
  e4 := pg_temp.try('select public.trial_retention_files_mark(' || quote_literal(pg_temp.get('D')) || '::uuid, 1, 0)');
  perform pg_temp.su();
  select p.email into v_admin from public.profiles p where p.org_id = pg_temp.get('ORGA')::uuid and p.role = 'admin' and p.email is not null limit 1;
  perform pg_temp.login(v_admin);
  e5 := pg_temp.try('select * from public.trial_retention_files_due(10)');
  e6 := pg_temp.try('select public.trial_retention_files_mark(' || quote_literal(pg_temp.get('D')) || '::uuid, 1, 0)');
  perform pg_temp.login('admin@helm.events');
  e7 := pg_temp.try('select * from public.trial_retention_files_due(10)');
  e8 := pg_temp.try('select public.trial_retention_files_mark(' || quote_literal(pg_temp.get('D')) || '::uuid, 1, 0)');
  perform pg_temp.su();
  perform pg_temp.res('15 (f) anon, a signed-in non-member, a studio admin and an HQ owner are refused (42501) by both',
    v_admin is not null and e1 like '42501%' and e2 like '42501%' and e3 like '42501%' and e4 like '42501%' and e5 like '42501%' and e6 like '42501%'
    and e7 like '42501%' and e8 like '42501%',
    coalesce(v_admin, 'no admin') || ' / ' || e1 || ' / ' || e3 || ' / ' || e5 || ' / ' || e7 || ' / ' || e8);
  perform pg_temp.res('16 (f) ... and none of those calls changed the schedule row',
    (select files_checked_at is null and files_removed is null and files_left is null from public.trial_retention_schedule where org_id = pg_temp.get('D')::uuid));
exception when others then perform pg_temp.su(); insert into _rs values ('4x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 5) (g) mark: only the three columns, only deleted rows --------------------------------------------------------------------------
do $$ declare d uuid := pg_temp.get('D')::uuid; before_d text; before_a text; r1 boolean; r2 boolean; r3 boolean; r4 boolean; r5 boolean; x jsonb; begin
  perform pg_temp.su();
  x := public._r461_row(d, public._tr184_settings());
  perform pg_temp.res('17 HQ row before any check: files_removed / files_checked_at null (nothing pretended)',
    x ->> 'state' = 'deleted' and x -> 'files_removed' = 'null'::jsonb and x -> 'files_checked_at' = 'null'::jsonb, x::text);
  before_d := pg_temp.sched_other(d);
  update public.trial_retention_schedule set status = 'held', hold_reason = 'r463 test hold' where org_id = pg_temp.get('A')::uuid;
  before_a := (select to_jsonb(t)::text from public.trial_retention_schedule t where t.org_id = pg_temp.get('A')::uuid);
  r1 := pg_temp.mark(d, 3, 4);
  r2 := pg_temp.mark(d, 4, 0);
  r3 := pg_temp.mark(pg_temp.get('A')::uuid, 9, 9);   -- not 'deleted' -> nothing
  r4 := pg_temp.mark(null, 1, 1);
  r5 := pg_temp.mark(gen_random_uuid(), 1, 1);
  perform pg_temp.res('18 (g) mark: files_removed adds up (3 + 4 = 7), files_left = the last count (0), files_checked_at = now',
    r1 and r2 and (select files_removed = 7 and files_left = 0 and files_checked_at >= now() - interval '1 minute'
                     from public.trial_retention_schedule where org_id = d));
  perform pg_temp.res('19 (g) mark changed NOTHING else on the row (status, dates, updated_at, hold, failures...)',
    pg_temp.sched_other(d) = before_d, pg_temp.sched_other(d) || ' vs ' || before_d);
  perform pg_temp.res('20 (g) a row that is not deleted (held), no studio, an unknown studio: refused (false), unchanged',
    not r3 and not r4 and not r5
    and (select to_jsonb(t)::text from public.trial_retention_schedule t where t.org_id = pg_temp.get('A')::uuid) = before_a);
  perform pg_temp.mark(pg_temp.get('D2')::uuid, -5, -7);
  perform pg_temp.res('21 (g) negative numbers are stored as 0',
    (select files_removed = 0 and files_left = 0 from public.trial_retention_schedule where org_id = pg_temp.get('D2')::uuid));
  x := public._r461_row(d, public._tr184_settings());
  perform pg_temp.res('22 HQ row: 7 removed automatically, 0 left, the time of the last check',
    (x ->> 'files_removed')::int = 7 and (x ->> 'files_left')::int = 0 and (x ->> 'files_checked_at') is not null, x::text);
  x := public._r461_row(pg_temp.get('A')::uuid, public._tr184_settings());
  perform pg_temp.res('23 HQ row of a studio that is not deleted: no file numbers',
    x -> 'files_removed' = 'null'::jsonb and x -> 'files_left' = 'null'::jsonb and x -> 'files_checked_at' = 'null'::jsonb, x::text);
  update public.trial_retention_schedule set status = 'deleted', hold_reason = null where org_id = pg_temp.get('A')::uuid;
exception when others then perform pg_temp.su(); insert into _rs values ('5x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 6) a cleaned studio is looked at again at most once a day ---------------------------------------------------------------------------
do $$ declare d uuid := pg_temp.get('D')::uuid; begin
  perform pg_temp.su();
  perform pg_temp.res('24 checked today with 0 left: not listed again today (no work every minute)', not (d::text = any (pg_temp.due_orgs())));
  update public.trial_retention_schedule set files_checked_at = now() - interval '25 hours' where org_id = d;
  perform pg_temp.res('25 checked more than a day ago: listed again (a file added later is still found)', d::text = any (pg_temp.due_orgs()));
  update public.trial_retention_schedule set files_checked_at = now(), files_left = 2 where org_id = d;
  perform pg_temp.res('26 files left at the last check: listed again on the next run (retry)', d::text = any (pg_temp.due_orgs()));
  -- the HQ list row before any check falls back to the count the deletion itself recorded (0461 behaviour kept)
  insert into public.trial_retention_runs(org_id, action, ok, counts) values (pg_temp.get('D2')::uuid, 'purge', true,
    jsonb_build_object('rows', jsonb_build_object('quotes', 3), 'storage_objects_left', 5, 'manual', 'r463 test'));
  update public.trial_retention_schedule set files_checked_at = null, files_left = null, files_removed = null where org_id = pg_temp.get('D2')::uuid;
  perform pg_temp.res('27 HQ row before the first check: files_left = the count the deletion recorded (5)',
    (public._r461_row(pg_temp.get('D2')::uuid, public._tr184_settings()) ->> 'files_left')::int = 5);
  -- switching deletion off again stops everything at once
  update public.helm_trial_retention set delete_enabled = false where id;
  perform pg_temp.res('28 (e) switched OFF again: nothing listed (the emergency stop)', cardinality(pg_temp.due_arr()) = 0);
  update public.helm_trial_retention set delete_enabled = true where id;
exception when others then perform pg_temp.su(); insert into _rs values ('6x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 7) (h) nothing deleted anywhere --------------------------------------------------------------------------------------------------
do $$ declare c0 jsonb := pg_temp.get('COUNTS0')::jsonb; c1 jsonb; bad text; begin
  perform pg_temp.su();
  c1 := pg_temp.counts();
  select string_agg(k.key || ' ' || k.value || '->' || coalesce(c1 ->> k.key, 'gone'), ', ') into bad
    from jsonb_each_text(c0) k where coalesce((c1 ->> k.key)::bigint, -1) < k.value::bigint;
  perform pg_temp.res('29 (h) no table in public or storage lost a row (every call above made); every file is still in storage.objects',
    bad is null and (select count(*) from storage.objects)::text = pg_temp.get('NOBJ0'), coalesce(bad, 'objects ' || (select count(*) from storage.objects)));
  perform pg_temp.res('30 the HQ list call keeps its 0461 gate (See studios first) and the helper stays its only change',
    position('perform public._hq27_require(''studios.read'', false);' in pg_get_functiondef('public.hq_trial_deletion_list(text,text,uuid,integer,integer)'::regprocedure)) > 0
    and position('_r463' in pg_get_functiondef('public.hq_trial_deletion_list(text,text,uuid,integer,integer)'::regprocedure)) = 0);
exception when others then perform pg_temp.su(); insert into _rs values ('7x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

-- ---- 8) (R284 review) due studios with NO file left are recorded as "0 left, checked now" - never re-scanned every run -------------------
create or replace function pg_temp.mark_empty() returns integer language plpgsql as $$
declare r integer; begin
  perform pg_temp.as_service(); r := public.trial_retention_files_mark_empty(); perform pg_temp.su(); return r;
end $$;
do $$ declare e uuid; a2 uuid; p2 uuid; n0 int; n1 int; n2 int; n3 int; c0 jsonb; c1 jsonb; bad text; others0 text; others1 text;
  e1 text; e2 text; e3 text; before_e text; begin
  perform pg_temp.su();
  -- E: an ended, never-paid trial whose data the deletion deleted, and that never uploaded a file
  e := pg_temp.trial('r463_empty@t.test', 'Empty R463 Trial'); perform pg_temp.put('E', e::text);
  perform pg_temp.expire(e, 75); perform pg_temp.mark_deleted(e);
  -- A2: a running trial with a (wrong) deleted row and no files; P2: an ended trial that paid, deleted row, no files
  a2 := pg_temp.trial('r463_run2@t.test', 'Running R463 Empty'); perform pg_temp.mark_deleted(a2);
  p2 := pg_temp.trial('r463_paid2@t.test', 'Paid R463 Empty'); perform pg_temp.expire(p2, 75);
  insert into public.subscription_payments(org_id, amount, currency, paid_on, method) values (p2, 2999, 'INR', current_date, 'upi');
  perform pg_temp.mark_deleted(p2);
  perform pg_temp.put('A2', a2::text); perform pg_temp.put('P2', p2::text);
  -- (f) nobody but the service role may call it
  perform pg_temp.as_anon(); e1 := pg_temp.try('select public.trial_retention_files_mark_empty()');
  perform pg_temp.login('r463nobody@t.test'); e2 := pg_temp.try('select public.trial_retention_files_mark_empty()');
  perform pg_temp.login('admin@helm.events'); e3 := pg_temp.try('select public.trial_retention_files_mark_empty()');
  perform pg_temp.su();
  perform pg_temp.res('31 mark_empty: service role only (anon, signed-in, HQ owner refused 42501); definer, empty search_path, no delete / insert / truncate',
    e1 like '42501%' and e2 like '42501%' and e3 like '42501%'
    and has_function_privilege('service_role', 'public.trial_retention_files_mark_empty()', 'execute')
    and not exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = 'public.trial_retention_files_mark_empty()'::regprocedure and a.grantee = 0)
    and (select p.prosecdef and p.proconfig = array['search_path=""'] and p.prosrc !~* '\mdelete\M|\mtruncate\M|\minsert\M|_purge_org|purge_due|\mdrop\M'
           from pg_proc p where p.oid = 'public.trial_retention_files_mark_empty()'::regprocedure),
    e1 || ' / ' || e2 || ' / ' || e3);
  -- (e) deletion switched OFF: 0, nothing written
  others0 := (select string_agg(to_jsonb(t)::text, ',' order by t.org_id) from public.trial_retention_schedule t);
  update public.helm_trial_retention set delete_enabled = false where id;
  n0 := pg_temp.mark_empty();
  perform pg_temp.res('32 (e) deletion switched OFF: mark_empty does nothing (0)', n0 = 0
    and (select string_agg(to_jsonb(t)::text, ',' order by t.org_id) from public.trial_retention_schedule t) = others0, n0::text);
  update public.helm_trial_retention set delete_enabled = true where id;
  -- switch ON: only E (due, no files) is recorded; studios with files, running / paid trials, the sample master and template are not
  before_e := pg_temp.sched_other(e);
  others0 := (select string_agg(to_jsonb(t)::text, ',' order by t.org_id) from public.trial_retention_schedule t where t.org_id <> e);
  c0 := pg_temp.counts();
  n1 := pg_temp.mark_empty();
  perform pg_temp.res('33 a due studio with no file left: files_left = 0, checked now, files_removed untouched (null); answered 1',
    n1 = 1 and (select files_left = 0 and files_checked_at >= now() - interval '1 minute' and files_removed is null
                  from public.trial_retention_schedule where org_id = e), n1::text);
  perform pg_temp.res('34 nothing else changed: no other schedule row (studios with files, running / paid trials, sample master, template), no other column of E',
    (select string_agg(to_jsonb(t)::text, ',' order by t.org_id) from public.trial_retention_schedule t where t.org_id <> e) = others0
    and pg_temp.sched_other(e) = before_e);
  c1 := pg_temp.counts();
  select string_agg(k.key || ' ' || k.value || '->' || coalesce(c1 ->> k.key, 'gone'), ', ') into bad
    from jsonb_each_text(c0) k where (c1 ->> k.key) is distinct from k.value;
  perform pg_temp.res('35 (h) mark_empty removes nothing: every table in public + storage has the same number of rows', bad is null, coalesce(bad, ''));
  -- the once-a-day rule now applies: a second run today records nothing; the list never names E
  n2 := pg_temp.mark_empty();
  perform pg_temp.res('36 run again the same day: 0 (E is not looked at again until tomorrow); E never listed as a file',
    n2 = 0 and not (e::text = any (pg_temp.due_orgs())), n2::text);
  update public.trial_retention_schedule set files_checked_at = now() - interval '25 hours' where org_id = e;
  n3 := pg_temp.mark_empty();
  perform pg_temp.res('37 a day later: looked at once more (1), checked now again', n3 = 1
    and (select files_checked_at >= now() - interval '1 minute' from public.trial_retention_schedule where org_id = e), n3::text);
  -- a file that turns up later is still found (after the day), and mark_empty never hides a studio that has a file
  update public.trial_retention_schedule set files_checked_at = now() - interval '25 hours' where org_id = e;
  insert into storage.objects(bucket_id, name) values ('chat-media', e::text || '/late/late.png');
  perform pg_temp.res('38 a studio with a file is never marked empty; after the day its file is listed',
    pg_temp.mark_empty() = 0 and (select files_checked_at < now() - interval '1 day' from public.trial_retention_schedule where org_id = e)
    and e::text = any (pg_temp.due_orgs()));
  -- a file in a bucket outside the seven (helm-manual) does not count: E is still "nothing to remove" there
  delete from storage.objects where bucket_id = 'chat-media' and name = e::text || '/late/late.png';   -- test-only (rolled back)
  insert into storage.objects(bucket_id, name) values ('helm-manual', e::text || '/manual.pdf');
  perform pg_temp.res('39 only the seven studio-upload buckets count (a helm-manual file is never listed, so the studio is marked)',
    pg_temp.mark_empty() = 1 and not (e::text = any (pg_temp.due_orgs())));
exception when others then perform pg_temp.su(); insert into _rs values ('8x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R282-TRIAL-FILES-0463: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R282-TRIAL-FILES-0463: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
