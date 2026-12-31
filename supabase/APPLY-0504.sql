-- APPLY-0504 - R330 speed round 2: a chat opens with one quick read (the chat rule is checked once per chat, not once per message),
-- unread badges are counted by the server (right past 80 messages), and the Business page's profit report has a faster twin with the
-- same answer byte for byte.
-- Paste the whole file and press Run. Safe to run twice. Run it after APPLY-0503. STAGING first, then HELM-PROD-MUMBAI.
-- Three new read-only functions only. No table, column, stored row, index, policy, grant or existing function is changed.
-- The last rows must all say true.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0504_r330_chat_pnl.sql - R330 speed round 2 (chat + business profit report), 30 Dec 2026. Forward-only, additive, safe to run twice.
-- ASCII only. REQUIRES 0016 + 0018 (chat tables, chat_can_see, chat_members.last_read_at), 0124 / 0239 / 0372 (business_pnl chain:
-- _vb_event_pnl, _r372_cfg, _r372_cancelled_row), has_area + current_org_id + user_role (base schema).
-- No table, column, row, index, policy or grant of an existing object is changed. No existing function is replaced.
-- No CREATE INDEX here (nothing to run CONCURRENTLY).
--
-- In plain words:
--   D  chat_conversation_page(conversation, limit, before_at, before_id, since) - one page of a chat's messages. It asks the
--      chat rule (chat_can_see) ONCE for the chat, then reads the messages straight from the index. Before, the database asked
--      the rule once per message row (444 rows -> about 240 ms for 51 messages on the heavy lab studio). Same rows, same
--      columns, same order the chat page reads today: deleted messages stay (the page shows them as "Message deleted"),
--      only messages of the caller's studio, nothing for a client login, a signed-out caller, another studio's chat, or a
--      group / DM the caller is not in. The broadcast ("Everyone") is open to every member of the studio, as before.
--   E  chat_unread_counts(detail) - one row per chat the caller may see, with the unread counts worked out by the server from
--      the caller's own read mark (chat_members.last_read_at, 0018), so a badge is right however many messages are unread
--      (before, the chat page counted only the 80 messages it had loaded and the bell only the newest 60 of the studio).
--        unread      = messages from someone else (a person, not the system), not deleted, after my read mark  (the bell's rule)
--        unread_any  = messages not sent by me (system cards too, deleted ones too), after my read mark       (the chat list's rule)
--      plus the newest unread message (bell preview), and with detail = true the newest message, the members and the newest
--      event card among the newest 80 messages (what the chat list draws), so the chat list needs one call, not one per chat.
--   F  business_pnl_fast(from, to) - the Business page's profit report with the SAME answer as business_pnl (byte for byte:
--      same checks, same errors, same events, same order, same numbers), about 25% faster: the event rows are collected in an
--      array and turned into JSON once, instead of copying the whole growing list once per event. Each event's numbers come
--      from the same public._vb_event_pnl as business_pnl uses, so a later change to the event money rules reaches both.
--      business_pnl itself and who may call it are unchanged. tests/db/r330-chat-pnl-0504.sql compares the two answers.
-- ZERO DATA LOSS: three new read-only (STABLE) functions. Nothing is written, changed or removed.
-- ROLLBACK (manual, only if ever needed): drop function public.chat_conversation_page(uuid, integer, timestamptz, uuid, timestamptz);
--   drop function public.chat_unread_counts(boolean); drop function public.business_pnl_fast(date, date);
--   (the pages fall back to the old reads when a function is missing).

-- ---- 0) preflight: stop before changing anything ----------------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['public.chat_can_see(uuid)', 'public.current_org_id()', 'public.user_role()', 'public.has_area(text,text)',
                           'public.business_pnl(date,date)', 'public._vb_event_pnl(uuid,uuid)', 'public._r372_cfg(uuid)',
                           'public._r372_cancelled_row(uuid,uuid)'] loop
    if to_regprocedure(f) is null then raise exception 'STOP 0504: % is missing (an earlier migration is not applied)', f; end if;
  end loop;
  if to_regclass('public.chat_messages') is null or to_regclass('public.chat_members') is null or to_regclass('public.chat_conversations') is null then
    raise exception 'STOP 0504: the chat tables are missing (0016)'; end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'chat_members' and column_name = 'last_read_at') then
    raise exception 'STOP 0504: chat_members.last_read_at is missing (0016 / 0018)'; end if;
  if position('r189-money-0372' in pg_get_functiondef('public.business_pnl(date,date)'::regprocedure)) = 0 then
    raise exception 'STOP 0504: business_pnl is not the 0372 body (run APPLY-0372 first)'; end if;
end $$;

-- ---- D: one page of a chat, the chat rule asked once ------------------------------------------------------------------------------
create or replace function public.chat_conversation_page(p_conversation uuid, p_limit integer default 51,
  p_before_at timestamptz default null, p_before_id uuid default null, p_since timestamptz default null)
returns setof public.chat_messages
language plpgsql stable security definer set search_path to ''
as $function$
-- helm-0504-chat-page: same rows as "select * from chat_messages where conversation_id = ..." under the chat_msg_sel rule
-- (org_id = current_org_id() and chat_can_see(conversation_id)) - the rule is asked once for the chat, not once per row
declare v_org uuid := public.current_org_id(); v_n int := least(greatest(coalesce(p_limit, 51), 1), 1000);
begin
  if auth.uid() is null or v_org is null or p_conversation is null then return; end if;
  if not coalesce(public.chat_can_see(p_conversation), false) then return; end if;
  if p_since is not null then
    -- re-sync what is already on screen: every message from then on, oldest first (the page's cap: 1000)
    return query select m.* from public.chat_messages m
      where m.conversation_id = p_conversation and m.org_id = v_org and m.created_at >= p_since
      order by m.created_at asc, m.id asc limit 1000;
    return;
  end if;
  -- the newest p_limit messages (older than p_before_at / p_before_id when given), newest first
  return query select m.* from public.chat_messages m
    where m.conversation_id = p_conversation and m.org_id = v_org
      and (p_before_at is null or m.created_at < p_before_at
           or (p_before_id is not null and m.created_at = p_before_at and m.id < p_before_id))
    order by m.created_at desc, m.id desc limit v_n;
end $function$;
revoke all on function public.chat_conversation_page(uuid, integer, timestamptz, uuid, timestamptz) from public, anon;
grant execute on function public.chat_conversation_page(uuid, integer, timestamptz, uuid, timestamptz) to authenticated, service_role;

-- ---- E: unread counts per chat, from the server ----------------------------------------------------------------------------------
create or replace function public.chat_unread_counts(p_detail boolean default false)
returns table(conversation_id uuid, kind text, title text, dm_key text, quote_id uuid, last_message_at timestamptz,
  last_read_at timestamptz, unread integer, unread_any integer, last_unread jsonb, last_message jsonb, members jsonb, event_card jsonb)
language plpgsql stable security definer set search_path to ''
as $function$
-- helm-0504-unread: the chats chat_can_see lets the caller read (studio, not a client login, the broadcast or a chat I am in),
-- each counted from MY read mark (chat_members.last_read_at, 0018) - the same rows the chat_msg_sel rule shows me
declare v_me uuid := auth.uid(); v_org uuid := public.current_org_id();
begin
  if v_me is null or v_org is null then return; end if;
  if coalesce(public.user_role(), '') = 'client' then return; end if;   -- chat_can_see: a client login sees no chat
  return query
  select c.id, c.kind, c.title, c.dm_key, c.quote_id, c.last_message_at, me.last_read_at,
    (select count(*)::int from public.chat_messages m
      where m.conversation_id = c.id and m.org_id = v_org and m.sender_id <> v_me and not m.deleted
        and m.created_at > coalesce(me.last_read_at, '-infinity'::timestamptz)),
    (select count(*)::int from public.chat_messages m
      where m.conversation_id = c.id and m.org_id = v_org and m.sender_id is distinct from v_me
        and m.created_at > coalesce(me.last_read_at, '-infinity'::timestamptz)),
    (select jsonb_build_object('id', m.id, 'conversation_id', m.conversation_id, 'sender_id', m.sender_id, 'kind', m.kind,
              'body', m.body, 'meta', m.meta, 'created_at', m.created_at)
       from public.chat_messages m
      where m.conversation_id = c.id and m.org_id = v_org and m.sender_id <> v_me and not m.deleted
        and m.created_at > coalesce(me.last_read_at, '-infinity'::timestamptz)
      order by m.created_at desc, m.id desc limit 1),
    case when p_detail then (select to_jsonb(m) from public.chat_messages m
      where m.conversation_id = c.id and m.org_id = v_org order by m.created_at desc, m.id desc limit 1) end,
    case when p_detail then (select coalesce(jsonb_agg(to_jsonb(k) order by k.joined_at, k.user_id), '[]'::jsonb)
      from public.chat_members k where k.conversation_id = c.id and k.org_id = v_org) end,
    case when p_detail then (select to_jsonb(x) from (select m.* from public.chat_messages m
        where m.conversation_id = c.id and m.org_id = v_org order by m.created_at desc, m.id desc limit 80) x
      where x.kind = 'card' and x.sender_id is null and x.meta ->> 'kind' = 'event'
      order by x.created_at desc, x.id desc limit 1) end
  from public.chat_conversations c
  left join public.chat_members me on me.conversation_id = c.id and me.user_id = v_me
  where c.org_id = v_org and (c.kind = 'broadcast' or me.user_id is not null)
  order by c.last_message_at desc nulls last, c.id;
end $function$;
revoke all on function public.chat_unread_counts(boolean) from public, anon;
grant execute on function public.chat_unread_counts(boolean) to authenticated, service_role;

-- ---- F: the profit report, same answer, faster ------------------------------------------------------------------------------------
create or replace function public.business_pnl_fast(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer set search_path to ''
as $function$
-- helm-0504-pnl-fast: business_pnl (0372) -> business_pnl__pre0372 (0239) -> business_pnl__pre0239 (0124) in one body, the same
-- checks / errors / queries / order; the rows are gathered in an array (no copy of the whole list per event)
declare v_org uuid := public.current_org_id(); v_from date := coalesce(p_from, current_date - 365);
        v_to date := coalesce(p_to, current_date + 365); v_ev jsonb[] := '{}'; v_cx jsonb[] := '{}'; x record; e jsonb; r jsonb;
begin
  if auth.uid() is null or public.current_org_id() is null or not public.has_area('business', 'view') then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if auth.uid() is null or v_org is null or not public.has_area('finance', 'view') then
    raise exception 'not authorized' using errcode = '42501'; end if;
  if v_to < v_from then raise exception 'the end date is before the start date' using errcode = '22023'; end if;
  if v_to - v_from > 1100 then raise exception 'range too long (max 3 years)' using errcode = '22023'; end if;
  for x in select q.id from public.quotes q
            where q.org_id = v_org and q.deleted_at is null and q.status = 'confirmed'
              and coalesce(q.lifecycle_stage, 'quote') not in ('lead', 'discovery', 'proposal')
              and q.event_date between v_from and v_to
            order by q.event_date limit 2000 loop
    e := public._vb_event_pnl(x.id, v_org);
    if e is not null then v_ev := array_append(v_ev, e); end if;
  end loop;
  r := jsonb_build_object('from', v_from, 'to', v_to, 'events', to_jsonb(v_ev));
  if not coalesce((public._r372_cfg(v_org) ->> 'cancelled_in_pnl')::boolean, false) then return r; end if;
  for x in select q.id from public.quotes q
            where q.org_id = v_org and q.deleted_at is null and q.status = 'cancelled' and not coalesce(q.is_demo, false)
              and q.event_date between v_from and v_to
            order by q.event_date limit 500 loop
    e := public._r372_cancelled_row(x.id, v_org);
    if e is not null and ((e ->> 'kept')::numeric > 0 or (e ->> 'vendors')::numeric > 0) then v_cx := array_append(v_cx, e); end if;
  end loop;
  return r || jsonb_build_object('events', (r -> 'events') || to_jsonb(v_cx), 'cancelled_counted', true,
                                 'cancelled_events', coalesce(array_length(v_cx, 1), 0));
end $function$;
revoke all on function public.business_pnl_fast(date, date) from public, anon;
grant execute on function public.business_pnl_fast(date, date) to authenticated, service_role;

-- ---- record this update -----------------------------------------------------------------------------------------------------------
do $$
begin
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (504, '0504_r330_chat_pnl') on conflict (num) do nothing;
  end if;
end $$;
commit;

select '01 one page of a chat (chat_conversation_page): read-only, definer, empty search_path, the chat rule asked once' as check,
  (select p.prosecdef and p.provolatile = 's' and p.proconfig @> array['search_path=""']
          and position('public.chat_can_see(p_conversation)' in p.prosrc) > 0 and position('helm-0504-chat-page' in p.prosrc) > 0
     from pg_proc p where p.oid = 'public.chat_conversation_page(uuid,integer,timestamptz,uuid,timestamptz)'::regprocedure) as ok
union all select '02 unread counts per chat (chat_unread_counts): read-only, definer, empty search_path, no chat for a client login',
  (select p.prosecdef and p.provolatile = 's' and p.proconfig @> array['search_path=""']
          and position('= ''client''' in p.prosrc) > 0 and position('helm-0504-unread' in p.prosrc) > 0
     from pg_proc p where p.oid = 'public.chat_unread_counts(boolean)'::regprocedure)
union all select '03 the faster profit report (business_pnl_fast): read-only, definer, empty search_path, same Business + Finance checks',
  (select p.prosecdef and p.provolatile = 's' and p.proconfig @> array['search_path=""']
          and position('has_area(''business'', ''view'')' in p.prosrc) > 0 and position('has_area(''finance'', ''view'')' in p.prosrc) > 0
          and position('public._vb_event_pnl(x.id, v_org)' in p.prosrc) > 0
     from pg_proc p where p.oid = 'public.business_pnl_fast(date,date)'::regprocedure)
union all select '04 signed-in only: the three new functions are refused to anon; business_pnl and the chat rule keep their grants',
  has_function_privilege('authenticated', 'public.chat_conversation_page(uuid,integer,timestamptz,uuid,timestamptz)', 'execute')
  and not has_function_privilege('anon', 'public.chat_conversation_page(uuid,integer,timestamptz,uuid,timestamptz)', 'execute')
  and has_function_privilege('authenticated', 'public.chat_unread_counts(boolean)', 'execute')
  and not has_function_privilege('anon', 'public.chat_unread_counts(boolean)', 'execute')
  and has_function_privilege('authenticated', 'public.business_pnl_fast(date,date)', 'execute')
  and not has_function_privilege('anon', 'public.business_pnl_fast(date,date)', 'execute')
  and has_function_privilege('authenticated', 'public.business_pnl(date,date)', 'execute')
  and not has_function_privilege('anon', 'public.business_pnl(date,date)', 'execute')
  and has_function_privilege('authenticated', 'public.chat_can_see(uuid)', 'execute')
union all select '05 business_pnl itself is unchanged (the 0372 body)',
  position('r189-money-0372' in pg_get_functiondef('public.business_pnl(date,date)'::regprocedure)) > 0
union all select '06 this update is recorded (helm_schema_markers 504)',
  to_regclass('public.helm_schema_markers') is null or exists (select 1 from public.helm_schema_markers where num = 504);
