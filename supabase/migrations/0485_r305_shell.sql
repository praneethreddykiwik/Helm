-- 0485 (R305 shell): reminders, STOP replies, chat message time, names in the bell. Additive. Safe to run twice. No existing row is changed.
--   1 payment reminders follow a moved due date (a date already reminded is not reminded again, also not on release day)
--   2 wa_recipient_opted_out_for(phone, studio): a STOP stops that studio (and a Helm-wide STOP stops all). The old function stays
--   3 a chat message written straight into the table gets the server time
--   4 the bell and inbox: no event name, code or teammate e-mail in event notices for a person without Quotes view

-- 1 ---------------------------------------------------------------------------------------------------------------
-- true = the reminder kept under this key was certainly for another due date. In doubt false, so nothing goes out twice.
create or replace function public._r485_pay_moved(p_key text, p_due date, p_org uuid)
 returns boolean
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
-- r305-0485
declare o public.comms_outbox; v_day date; v_stage text; v_txt text; v_n integer; v_seen boolean := false;
begin
  if p_due is null then return false; end if;
  select * into o from public.comms_outbox x where x.dedupe_key = p_key;
  if o.id is null then return false; end if;
  if o.payload ? 'due_date' then return (o.payload ->> 'due_date') is distinct from p_due::text; end if;
  -- a row from before 0485 has no due date. The message normally names it: the same date there = already reminded
  v_txt := coalesce(o.payload ->> 'text', '');
  if position(public._comms_date(p_due, p_org) in v_txt) > 0 then return false; end if;
  -- else work it out from the day it was queued
  begin
    select (o.created_at at time zone coalesce(g.timezone, 'Asia/Kolkata'))::date into v_day from public.organizations g where g.id = p_org;
  exception when others then v_day := o.created_at::date;
  end;
  v_day := coalesce(v_day, o.created_at::date);
  v_stage := coalesce(o.payload ->> 'stage', '');
  if v_stage = 'due' then return abs(p_due - v_day) > 1; end if;
  if v_stage ~ '^od[0-9]+$' then return p_due >= v_day + 1; end if;
  if v_stage = 'pre' then
    -- every "due in N days" counts: the payment name or the event name can hold one too
    for v_n in select (x.m)[1]::integer from regexp_matches(v_txt, 'due in ([0-9]{1,3}) day', 'g') x(m) loop
      v_seen := true;
      if abs(p_due - (v_day + v_n)) <= 1 then return false; end if;
    end loop;
    return v_seen or p_due > v_day + 31;
  end if;
  return false;
end $function$;
revoke all on function public._r485_pay_moved(text, date, uuid) from public, anon, authenticated;
grant execute on function public._r485_pay_moved(text, date, uuid) to service_role;

-- the live body of _comms_queue_pay with two small additions (nothing else in it changes)
do $do$
declare d text; n text;
  a1 text := $q$else 'pay:' || m.id || ':' || p_stage || ':' || ch end;$q$;
  a2 text := $q$'stage', p_stage, 'manual', p_manual, 'studio', v_studio,$q$;
begin
  select pg_get_functiondef('public._comms_queue_pay(uuid,text,text,boolean,uuid)'::regprocedure) into d;
  if position('r305-0485' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a1, ''))) / length(a1) <> 1 or (length(d) - length(replace(d, a2, ''))) / length(a2) <> 1 then
    raise exception '0485: _comms_queue_pay is not the expected version - nothing changed'; end if;
  n := replace(d, a1, a1 || $q$
    /* r305-0485: the due date was moved after this reminder went out - the new date gets its own */
    if not coalesce(p_manual, false) and public._r485_pay_moved(v_key, m.due_date, q.org_id) then
      v_key := v_key || ':' || to_char(m.due_date, 'YYYYMMDD'); end if;$q$);
  n := replace(n, a2, a2 || $q$ 'due_date', m.due_date::text,$q$);
  execute n;
end $do$;

-- 2 ---------------------------------------------------------------------------------------------------------------
create or replace function public.wa_recipient_opted_out_for(p_phone text, p_org uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  -- r305-0485: the same rule as the queue checks (no studio given = any STOP counts)
  select public._wa_opted_out(p_phone, p_org);
$function$;
revoke all on function public.wa_recipient_opted_out_for(text, uuid) from public, anon, authenticated;
grant execute on function public.wa_recipient_opted_out_for(text, uuid) to service_role;

-- 3 ---------------------------------------------------------------------------------------------------------------
create or replace function public._r485_tg_chat_time()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
-- r305-0485: chat_send and the server jobs (definer / service role) are not touched
begin
  if current_user in ('anon', 'authenticated') then
    new.created_at := now(); new.edited_at := null; new.reactions_changed_at := null;
  end if;
  return new;
end $function$;
revoke all on function public._r485_tg_chat_time() from public, anon, authenticated;
do $do$
begin
  if not exists (select 1 from pg_trigger t where t.tgrelid = 'public.chat_messages'::regclass and t.tgname = 'chat_messages_r485_time_bi') then
    create trigger chat_messages_r485_time_bi before insert on public.chat_messages for each row execute function public._r485_tg_chat_time();
  end if;
end $do$;

-- 4 ---------------------------------------------------------------------------------------------------------------
-- one item of the bell / inbox for a person without Quotes view. Task, crew and other notices keep their text, and so does
-- an event notice that names this person (run sheet, vendor request, delivery: detail.notify)
create or replace function public._r485_strip_item(e jsonb)
 returns jsonb
 language plpgsql
 stable
 set search_path to ''
as $function$
-- r305-0485
declare d jsonb := e -> 'detail'; k text := coalesce(e ->> 'kind', ''); v_day text; v_txt text;
begin
  e := e - 'event_code' - 'event_title';
  if jsonb_typeof(d) is distinct from 'object' then return e; end if;
  d := d - 'event_code' - 'event_title';
  if k like 'pkg%' then d := d - 'code'; end if;                       -- there it is the event code
  if k = 'invite_passcode_tries' and d ? 'label' then                  -- the invitation title names the couple
    d := jsonb_set(d, '{label}', to_jsonb(coalesce(regexp_replace(d ->> 'label', ' ".*"', ''), ''))); end if;
  if k in ('event_reminder', 'event_restored', 'client_links_resumed') and d ? 'label'
     and not (jsonb_typeof(d -> 'notify') is not distinct from 'array' and coalesce((d -> 'notify') ? (auth.uid())::text, false)) then
    begin v_day := to_char((d ->> 'event_date')::date, 'DD Mon YYYY'); exception when others then v_day := null; end;
    v_txt := case when k = 'event_restored' then 'A cancelled event was restored.'
                    when k = 'client_links_resumed' then 'The links of an event work again.'
                    when v_day is not null then 'An event is coming up on ' || v_day || '.'
                    else 'There is an update on an event.' end;   -- vendor requests, deliveries and run sheets are event_reminder rows too
    d := jsonb_set(d, '{label}', to_jsonb(v_txt));
  end if;
  return jsonb_set(e, '{detail}', d);
end $function$;
revoke all on function public._r485_strip_item(jsonb) from public, anon, authenticated;
grant execute on function public._r485_strip_item(jsonb) to service_role;

create or replace function public._r58_strip_event_names(p jsonb)
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  -- r58-inbox-names-0299, r305-0485 (also inside detail)
  select case when p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p -> 'items') is distinct from 'array' then p
    else jsonb_set(p, '{items}', coalesce((select jsonb_agg(case when jsonb_typeof(x.e) = 'object' then public._r485_strip_item(x.e) else x.e end order by x.o)
                                             from jsonb_array_elements(p -> 'items') with ordinality x(e, o)), '[]'::jsonb)) end;
$function$;
revoke all on function public._r58_strip_event_names(jsonb) from public, anon, authenticated;
grant execute on function public._r58_strip_event_names(jsonb) to service_role;
