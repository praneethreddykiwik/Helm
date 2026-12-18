-- APPLY-0491 - R311: a Stop these e-mails link in a studio's payment and quote reminders to clients. Paste the whole file and press Run.
-- Safe to run twice. Run it after APPLY-0490. STAGING first, LIVE only when the release is approved.
-- No row is changed. Nothing is sent by this file; the sender uses it only after comms-dispatch is deployed. The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0491_r311_mail_reminders.sql - R311 (18 Dec 2026): a Stop these e-mails link in a studios payment and quote reminders.
-- Forward-only, safe to run twice. ASCII only. Paste the whole file in the Supabase SQL editor. The last statement answers one row per check.
-- ZERO DATA LOSS: no row is changed or deleted. Four topic lists allow one more value, five function bodies change, one new function.
--
-- In plain words:
--   1  a new optional e-mail kind reminders (one studio) = the payment reminders and quote-expiry reminders a studio sends its client.
--   2  the client can stop them with the link in the e-mail (or the one-click button in Gmail / Yahoo), for THAT studio only.
--      Undo works for 30 days, like the other links. Receipts, approval links and everything else still arrive.
--   3  an earlier stop everything from this studio (follow-ups and greetings) does NOT stop reminders - those people
--      never chose that, so their reminders keep coming as today.
--   4  comms_outbox_reminder_unsub(row) - the sender asks for the link and whether the person stopped reminders. Service role only.

-- 1 ---------------------------------------------------------------------------------------------------- the topic lists
alter table public.email_unsub_links drop constraint if exists email_unsub_links_topic_check;
alter table public.email_unsub_links add constraint email_unsub_links_topic_check
  check (topic = any (array['trial', 'welcome', 'activity', 'follow_up', 'greetings', 'reminders']));
alter table public.email_optout_topics drop constraint if exists email_optout_topics_topic_check;
alter table public.email_optout_topics add constraint email_optout_topics_topic_check
  check (topic = any (array['trial', 'welcome', 'activity', 'follow_up', 'greetings', 'reminders']));
alter table public.email_consent_events drop constraint if exists email_consent_events_topic_check;
alter table public.email_consent_events add constraint email_consent_events_topic_check
  check (topic = any (array['all', 'trial', 'welcome', 'activity', 'follow_up', 'greetings', 'reminders']));
alter table public.email_optout_skips drop constraint if exists email_optout_skips_topic_check;
alter table public.email_optout_skips add constraint email_optout_skips_topic_check
  check (topic = any (array['trial', 'welcome', 'activity', 'follow_up', 'greetings', 'reminders']));

-- 2 ---------------------------------------------------------------------------------------------------- reminders = a studio topic
CREATE OR REPLACE FUNCTION public._r284_topic_ok(p_key uuid, p_topic text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- r284-0464 + r311-0491 (reminders)
  select case when p_key is null or p_topic is null then false
              when p_topic in ('trial', 'welcome', 'activity') then p_key = public._r284_zero()
              when p_topic in ('follow_up', 'greetings', 'reminders') then p_key <> public._r284_zero()
              else false end
$function$;

CREATE OR REPLACE FUNCTION public._r284_label(p_topic text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- r284-0464 + r311-0491: what stops (shown on the page and in Account settings)
  select case p_topic
    when 'trial' then 'free-trial reminders and follow-ups'
    when 'welcome' then 'welcome and getting-started e-mails'
    when 'activity' then 'inbox e-mail digests'
    when 'follow_up' then 'follow-up e-mails about your enquiry'
    when 'greetings' then 'greetings (birthdays, anniversaries and similar)'
    when 'reminders' then 'payment and quote reminder e-mails'
    when 'all' then 'all optional e-mails (follow-ups, greetings, trial tips)'
    else 'optional e-mails' end
$function$;

-- 3 ---------------------------------------------------------------------------------------------------- an older stop-all does not stop reminders
CREATE OR REPLACE FUNCTION public._r284_state(p_key uuid, p_email_lc text, p_topic text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r284-0464 + r311-0491 (reminders: only their own stop counts)
declare v_all boolean; v_all_at timestamptz; v_t boolean; v_t_at timestamptz; v_out boolean; v_undo boolean;
begin
  select o.opted_out, o.updated_at into v_all, v_all_at from public.email_optouts o where o.org_key = p_key and o.email_lc = p_email_lc;
  if p_topic = 'reminders' then v_all := false; end if;
  if p_topic = 'all' then
    v_out := coalesce(v_all, false);
    v_undo := v_out and v_all_at > now() - interval '30 days';
  else
    select t.opted_out, t.updated_at into v_t, v_t_at from public.email_optout_topics t
     where t.org_key = p_key and t.email_lc = p_email_lc and t.topic = p_topic;
    v_out := coalesce(v_all, false) or coalesce(v_t, false);
    v_undo := coalesce(v_t, false) and not coalesce(v_all, false) and v_t_at > now() - interval '30 days';
  end if;
  return jsonb_build_object('ok', true, 'sender', public._eu165_sender(p_key), 'email', public._r284_mask(p_email_lc),
    'topic', p_topic, 'topic_label', public._r284_label(p_topic), 'opted_out', v_out, 'can_undo', coalesce(v_undo, false));
end $function$;

CREATE OR REPLACE FUNCTION public.email_optout_note_skip(p_lane text, p_row uuid, p_org uuid, p_topic text, p_reason text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r284-0464 + r311-0491 (reminders)
begin
  if coalesce(p_lane, repeat('x', 0)) !~ '^[a-z_]{1,32}$' or p_topic not in ('trial', 'welcome', 'activity', 'follow_up', 'greetings', 'reminders')
     or p_reason not in ('opted_out', 'no_link') then return false; end if;
  if p_row is not null and exists (select 1 from public.email_optout_skips s where s.lane = p_lane and s.row_id = p_row) then return true; end if;
  insert into public.email_optout_skips (lane, row_id, org_key, topic, reason) values (p_lane, p_row, public._eu165_key(p_org), p_topic, p_reason);
  return true;
end $function$;

-- 4 ---------------------------------------------------------------------------------------------------- what the sender asks
CREATE OR REPLACE FUNCTION public.comms_outbox_reminder_unsub(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r311-0491: ok + opted_out + token for a pay_reminder or quote_expiry e-mail row, opted_out = this studio reminders only
declare v_org uuid; v_to text; v_purpose text; r jsonb; v_email text;
begin
  select c.org_id, c.recipient, c.purpose into v_org, v_to, v_purpose from public.comms_outbox c where c.id = p_id and c.channel = 'email';
  if v_org is null or v_purpose not in ('pay_reminder', 'quote_expiry') then return jsonb_build_object('ok', false); end if;
  r := public.email_unsub_link(v_org, v_to, 'reminders');
  if coalesce((r ->> 'ok')::boolean, false) is not true then return r; end if;
  v_email := public._eu165_norm(v_to);
  return r || jsonb_build_object('opted_out', exists (select 1 from public.email_optout_topics t
    where t.org_key = public._eu165_key(v_org) and t.email_lc = v_email and t.topic = 'reminders' and t.opted_out));
end $function$;
revoke all on function public.comms_outbox_reminder_unsub(uuid) from public, anon, authenticated;
grant execute on function public.comms_outbox_reminder_unsub(uuid) to service_role;

-- checks ----------------------------------------------------------------------------------------------------
select 'reminders topic allowed' as check_name, public._r284_topic_ok('11111111-1111-1111-1111-111111111111'::uuid, 'reminders') as ok
union all select 'reminders never for Helm itself', not public._r284_topic_ok(public._r284_zero(), 'reminders')
union all select 'reminders label', public._r284_label('reminders') = 'payment and quote reminder e-mails'
union all select 'sender function service only', not has_function_privilege('anon', 'public.comms_outbox_reminder_unsub(uuid)', 'execute')
union all select 'topic list widened', exists (select 1 from pg_constraint where conname = 'email_optout_topics_topic_check' and pg_get_constraintdef(oid) like '%reminders%');

commit;
