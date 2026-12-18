-- r311-unsubscribe.sql -- R311 (0491): a Stop these e-mails link in a studios client payment / quote reminders.
-- Proves: before 0491 a reminders link could not be made; after it the sender gets a v2 token (no address in it) for a
-- pay_reminder / quote_expiry e-mail row, never for other purposes or WhatsApp rows; the public page shows the studio, a
-- masked address and the reminders label; unsubscribe (link or one-click) stops reminders of THAT studio for THAT address
-- only (another studio, another address, the follow-up topic untouched); twice = same answer; undo within 30 days; an
-- older stop-all from the studio does not stop reminders; a GET-free page path (status) changes nothing; forged token refused;
-- anon / signed-in cannot call the sender function; skip note accepts reminders; applied twice; nothing deleted. Rolled back.
\set ON_ERROR_STOP 0
set client_min_messages = error;
begin;
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create temp table _kv(k text primary key, v text); grant all on _kv to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"anon"}', false); execute 'set role anon'; end $$;
create or replace function pg_temp.as_service() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.jwt.claims', '{"role":"service_role"}', false); execute 'set role service_role'; end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _kv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _kv where k = p_k $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;

-- 0x: before 0491 (if not applied yet in this database) a reminders link is refused
do $$
declare r jsonb;
begin
  perform pg_temp.as_service();
  if to_regprocedure('public.comms_outbox_reminder_unsub(uuid)') is null then
    r := public.email_unsub_link('a0000000-0000-4000-8000-000000000001', 'asha.r311@example.com', 'reminders');
    perform pg_temp.res('00 before 0491: no reminders link', not (r ->> 'ok')::boolean, r::text);
  else
    perform pg_temp.res('00 before 0491: (already applied here, skipped)', true);
  end if;
  perform pg_temp.su();
exception when others then perform pg_temp.su(); perform pg_temp.res('00 before 0491', false, sqlstate || ' ' || sqlerrm); end $$;
reset role;

\ir ../../supabase/migrations/0491_r311_mail_reminders.sql
\ir ../../supabase/migrations/0491_r311_mail_reminders.sql
set client_min_messages = warning;

do $$
declare a uuid := 'a0000000-0000-4000-8000-000000000001'; b uuid := 'b0000000-0000-4000-8000-000000000001';
        p1 uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); q1 uuid := gen_random_uuid(); fu uuid := gen_random_uuid();
        wa uuid := gen_random_uuid(); pb uuid := gen_random_uuid(); po uuid := gen_random_uuid();
        r jsonb; r2 jsonb; t text;
begin
  perform pg_temp.su();
  insert into public.comms_outbox (id, org_id, purpose, channel, recipient, dedupe_key) values
    (p1, a, 'pay_reminder', 'email', 'Asha.R311@Example.com', 'r311-p1'),
    (p2, a, 'pay_reminder', 'email', 'ravi.r311@example.com', 'r311-p2'),
    (q1, a, 'quote_expiry', 'email', 'asha.r311@example.com', 'r311-q1'),
    (fu, a, 'follow_up', 'email', 'asha.r311@example.com', 'r311-fu'),
    (wa, a, 'pay_reminder', 'whatsapp', '919800000001', 'r311-wa'),
    (pb, b, 'pay_reminder', 'email', 'asha.r311@example.com', 'r311-pb'),
    (po, a, 'pay_reminder', 'email', 'old.r311@example.com', 'r311-po');
  perform pg_temp.as_service();
  r := public.comms_outbox_reminder_unsub(p1);
  t := r ->> 'token'; perform pg_temp.put('t', t);
  perform pg_temp.res('10 reminder row: v2 token, not stopped', (r ->> 'ok')::boolean and not (r ->> 'opted_out')::boolean and t ~ '^v2\.[0-9a-f]{32}\.[0-9a-f]{64}$', r::text);
  perform pg_temp.res('11 token carries no address', position('asha' in lower(t)) = 0 and position(encode(convert_to('asha', 'UTF8'), 'hex') in t) = 0, t);
  r2 := public.comms_outbox_reminder_unsub(q1);
  perform pg_temp.res('12 quote-expiry row of the same studio + address: same link', r2 ->> 'token' = t, r2::text);
  perform pg_temp.res('13 follow-up row and WhatsApp row get no reminders link', not (public.comms_outbox_reminder_unsub(fu) ->> 'ok')::boolean
    and not (public.comms_outbox_reminder_unsub(wa) ->> 'ok')::boolean and not (public.comms_outbox_reminder_unsub(gen_random_uuid()) ->> 'ok')::boolean, '');
  perform pg_temp.put('tb', public.comms_outbox_reminder_unsub(pb) ->> 'token');
  perform pg_temp.res('14 another studio: a different link', pg_temp.get('tb') <> t, '');

  -- the page (anon, token only)
  perform pg_temp.as_anon();
  r := public.public_email_prefs_get(t);
  perform pg_temp.res('20 page shows studio, reminders label, masked address, not stopped',
    r ->> 'sender' = 'Studio A' and r ->> 'topic' = 'reminders' and r ->> 'topic_label' = 'payment and quote reminder e-mails'
    and position('asha.r311@example.com' in lower(r ->> 'email')) = 0 and not (r ->> 'opted_out')::boolean, r::text);
  r := public.public_email_prefs_get(t);
  perform pg_temp.res('21 looking at the page changes nothing', not (r ->> 'opted_out')::boolean, r::text);
  r := public.public_email_prefs_get(substr(t, 1, length(t) - 1) || case when right(t, 1) = '0' then '1' else '0' end);
  perform pg_temp.res('22 forged token refused, nothing shown', not (r ->> 'ok')::boolean and r ->> 'email' is null, r::text);
  r := public.public_email_prefs_set(t, true);
  r2 := public.public_email_prefs_set(t, true);
  perform pg_temp.res('23 unsubscribe: stopped, can undo; twice = same answer', (r ->> 'opted_out')::boolean and (r ->> 'can_undo')::boolean and r = r2, r::text || r2::text);

  -- the sender sees it, scoped
  perform pg_temp.as_service();
  perform pg_temp.res('30 sender: this address + studio stopped (both reminder kinds)', (public.comms_outbox_reminder_unsub(p1) ->> 'opted_out')::boolean
    and (public.comms_outbox_reminder_unsub(q1) ->> 'opted_out')::boolean, '');
  perform pg_temp.res('31 another address of the same studio still gets reminders', not (public.comms_outbox_reminder_unsub(p2) ->> 'opted_out')::boolean, '');
  perform pg_temp.res('32 the same address at another studio still gets reminders', not (public.comms_outbox_reminder_unsub(pb) ->> 'opted_out')::boolean, '');
  perform pg_temp.res('33 follow-ups of that studio untouched', not public.email_topic_opted_out(a, 'asha.r311@example.com', 'follow_up'), '');
  perform pg_temp.put('note', public.email_optout_note_skip('comms', p1, null, 'reminders', 'opted_out')::text);
  perform pg_temp.su();
  perform pg_temp.res('34 skip note accepts reminders', pg_temp.get('note') = 'true'
    and exists (select 1 from public.email_optout_skips where row_id = p1 and topic = 'reminders'), '');
  perform pg_temp.as_service();

  -- one-click (List-Unsubscribe-Post) on the other studio's link, then undo
  r := public.email_unsub2_set(pg_temp.get('tb'), true, 'one_click');
  perform pg_temp.res('40 one-click stops the other studio too (its own link)', (r ->> 'opted_out')::boolean and (public.comms_outbox_reminder_unsub(pb) ->> 'opted_out')::boolean, r::text);
  perform pg_temp.as_anon();
  r := public.public_email_prefs_set(t, false);
  perform pg_temp.res('41 undo: reminders back on', not (r ->> 'opted_out')::boolean, r::text);
  perform pg_temp.as_service();
  perform pg_temp.res('42 sender agrees after undo', not (public.comms_outbox_reminder_unsub(p1) ->> 'opted_out')::boolean, '');

  -- an older stop-all from this studio (0165) does not stop reminders
  perform pg_temp.su();
  insert into public.email_optouts (org_key, email_lc, opted_out, source) values (public._eu165_key(a), 'old.r311@example.com', true, 'link')
    on conflict (org_key, email_lc) do update set opted_out = true;
  perform pg_temp.as_service();
  r := public.comms_outbox_reminder_unsub(po);
  perform pg_temp.res('50 old stop-all: reminders still go out', (r ->> 'ok')::boolean and not (r ->> 'opted_out')::boolean, r::text);
  perform pg_temp.res('51 old stop-all still stops follow-ups', public.email_topic_opted_out(a, 'old.r311@example.com', 'follow_up'), '');
  perform pg_temp.as_anon();
  r := public.public_email_prefs_get(r ->> 'token');
  perform pg_temp.res('52 page agrees: reminders not stopped, button shown', not (r ->> 'opted_out')::boolean, r::text);
  perform pg_temp.su();
exception when others then perform pg_temp.su(); insert into _rs values ('1x', 'FAIL: '||sqlstate||' '||sqlerrm); end $$;
reset role;

-- 6x: who may call what; Helm topics unchanged
do $$
begin
  perform pg_temp.res('60 anon cannot call the sender function', not has_function_privilege('anon', 'public.comms_outbox_reminder_unsub(uuid)', 'execute'));
  perform pg_temp.res('61 signed-in cannot call the sender function', not has_function_privilege('authenticated', 'public.comms_outbox_reminder_unsub(uuid)', 'execute'));
  perform pg_temp.res('62 reminders cannot be minted for Helm itself', not public._r284_topic_ok(public._r284_zero(), 'reminders'));
  perform pg_temp.res('63 Helm and studio topics as before', public._r284_topic_ok(public._r284_zero(), 'trial') and not public._r284_topic_ok(public._r284_zero(), 'follow_up')
    and public._r284_topic_ok('a0000000-0000-4000-8000-000000000001', 'follow_up') and not public._r284_topic_ok('a0000000-0000-4000-8000-000000000001', 'trial'));
  perform pg_temp.res('64 an unknown topic is still refused', not public._r284_topic_ok('a0000000-0000-4000-8000-000000000001', 'news'));
end $$;

select name, result from _rs order by name;
select case when count(*) filter (where result <> 'PASS') = 0 then 'R311-UNSUBSCRIBE: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R311-UNSUBSCRIBE: ' || count(*) filter (where result <> 'PASS') || ' FAILED of ' || count(*) end as summary from _rs;
rollback;
