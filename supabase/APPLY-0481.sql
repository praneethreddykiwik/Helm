-- APPLY-0481 - R305 part 3 of 4, review fixes: crew + tasks. Paste the whole file and press Run. Safe to run twice.
-- Run the four parts in order. STAGING first, LIVE only when the release is approved.
-- It first checks that every function it replaces is the version that was tested. If not it stops and changes nothing.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
do $r305guard$
declare v_bad text; v_late text;
begin
  if (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public._a46_tg_money_freeze()')) is distinct from '299072a8c623dd45b968787c3eeda716' then
    raise exception 'R305: run part 2 first. Nothing was changed.';
  end if;
  with v(f, ok, want, later, must) as (values
    ('_a42_tg_crew_revoke_links()', 'c6c0236fd4010c9bb57a824ea1590143 da9ae170c65250cd69a6667f46a16a20', 'c6c0236fd4010c9bb57a824ea1590143', '', true),
    ('_r23_claim_task(uuid)', '2ab898d6fd6b8bac89f06666a1a856fd c519f008496b19914bd7d1cb93ac6c07', '2ab898d6fd6b8bac89f06666a1a856fd', '', true),
    ('_r283_do_deactivate(uuid,uuid,text,uuid)', '4172c2d5bea95ceee2fb032910762df7 b37806f51d871b8d19942e54aafae1d3', 'b37806f51d871b8d19942e54aafae1d3', '', true),
    ('_r311_tg_task_flow()', '4d3c93e87f9ff1e47d2462cc2fd209f2 ebf19189cc6c63fcb1fd188cc592ff86', 'ebf19189cc6c63fcb1fd188cc592ff86', '', true),
    ('_r361_tg_task_assigned()', 'eb6b421600cbbd2e4ba4ec7c11b1ae85 ee291249706f8dbc5bb3b82ee3805760', 'ee291249706f8dbc5bb3b82ee3805760', '', true),
    ('_r363_tg_event_changed()', '05ec97c5aaec79bbfe22bf16cea1b4fc 3207f7b63ed9851745ca3d1cfc7b2e40', '3207f7b63ed9851745ca3d1cfc7b2e40', '', true),
    ('_r363_tg_task_changed()', '2f081837ef63dded32f5989147d451ad 5e520109983c5fb9d41b0a18a64772a1', '5e520109983c5fb9d41b0a18a64772a1', '', true),
    ('_r370_staff_of_link(text)', '645f0fa5ab6153121eae4c2bc4f7786c ae0ea207d493537c7e76453949ecd262', 'ae0ea207d493537c7e76453949ecd262', '', true),
    ('_r397_auto(uuid)', '1bb18191c7e27e41c9c3f4a67c59e3f3 7686ea8b563efd67e1961123ea43fafa', '1bb18191c7e27e41c9c3f4a67c59e3f3', '', true),
    ('_r441_auto_at(uuid)', '41950f3ba91be1ffea2e486c9e8a6bfc 4866116ceea3f431d29dde46e9b565fd', '4866116ceea3f431d29dde46e9b565fd', '', true),
    ('_r481_event_flip(uuid,uuid,boolean)', '2fbe12c2718de27bb62b5dd7b1f50d9b', '2fbe12c2718de27bb62b5dd7b1f50d9b', '', false),
    ('_r481_fresh_links(uuid,uuid)', '6f1855eba8da6c9a6372d6153d52ec27', '6f1855eba8da6c9a6372d6153d52ec27', '', false),
    ('_r481_is_night(text)', 'f323ff63c2976883cc665c90d5dff738', 'f323ff63c2976883cc665c90d5dff738', '', false),
    ('_r481_live_link(uuid,uuid,text,uuid)', '72064ecb1ae2f108aaae6b6f6d0ec916', '72064ecb1ae2f108aaae6b6f6d0ec916', '', false),
    ('_r481_move_tasks(uuid,uuid,text,text)', '44e4285951c444401ce35b060b5eb34c', '44e4285951c444401ce35b060b5eb34c', '', false),
    ('_r481_next_day(text,time without time zone)', 'd948b63539695376c20e1488e9268037', 'd948b63539695376c20e1488e9268037', '', false),
    ('_r481_night_start(uuid,uuid,date)', '2080ec00dd89f3dabe82fb61f220bc98', '2080ec00dd89f3dabe82fb61f220bc98', '', false),
    ('_r481_shift_clash(uuid,uuid)', 'bc2d405559208d6e3371767c5cfa86a3', 'bc2d405559208d6e3371767c5cfa86a3', '', false),
    ('assign_tasks__pre0144(uuid,text,text[],uuid,text,text)', '2a348e1d4bc108e063be3e1e6b444dd1 fcc0cf93405c9b2cab5d2a7db8488f00', '2a348e1d4bc108e063be3e1e6b444dd1', '', true),
    ('crew_check(uuid,text,numeric,numeric,numeric)', '94aac914cd34b23eccc5a1ad323b0bbe b84a1a6b606815fb3d7b17a1766c6dae', 'b84a1a6b606815fb3d7b17a1766c6dae', '', true),
    ('crew_claim_shift(uuid,uuid)', 'b831ba6f6a9739eac8f2caeec6a33fc8 f06a21ea98975f05395f6808a084bf29', 'b831ba6f6a9739eac8f2caeec6a33fc8', '', true),
    ('crew_link_home__pre0299(uuid)', 'a3446a4732551710ddb36eb22faf4ff0 b520554b1597091b5aae22ecdb60556c', 'b520554b1597091b5aae22ecdb60556c', '', true),
    ('live_events_today(integer)', '6d37c4541576acb7b194e132044fab31 f140af1b1b4573bccd394101a989418f', 'f140af1b1b4573bccd394101a989418f', '', true),
    ('my_tasks()', '022013f0424c14e5ee693638b2ca54cb 488d790d63d9ea4ebac6b2275b35c2a2', '022013f0424c14e5ee693638b2ca54cb', '', true),
    ('open_shifts_for_event(uuid)', '90d49bceae9bd6bb057b35948b42ccd8 e45df6615fa75e3ecc659853bef8c66c', '90d49bceae9bd6bb057b35948b42ccd8', '', true),
    ('reassign_task__pre0144(uuid,uuid,text,text)', '34202709833302c5a0ffc98c88051f35 fc94e90918b9946a1e2e323532f37701', '34202709833302c5a0ffc98c88051f35', '', true),
    ('runsheet_reminder_targets(uuid)', '2a3753f59031f621b6aa22758e43e3c7 9976ace0a0fb03f05407ab704082b2f8', '9976ace0a0fb03f05407ab704082b2f8', '', true),
    ('runsheet_reminders_tick__pre0432()', 'a981fef27e1c8403958030883f6fb61e da8d57479b3fbfba26aa37881ab65003', 'a981fef27e1c8403958030883f6fb61e', '', true),
    ('runsheet_team_options()', '2c6b34bcbe53b0771ab5e15fa52112d0 45f086a4216c33b91e30fe0a32e24813', '45f086a4216c33b91e30fe0a32e24813', '', true),
    ('staff_link_view__pre0367(text)', '5f7c1cbb89d4b7a1f74467e5b0ebc82a eb94a4b528f46811c7a7bd13ab87819a', '5f7c1cbb89d4b7a1f74467e5b0ebc82a', '', true),
    ('staff_update_claim__pre0436(integer)', '785ed6fe7a7958b347002dd068707b6a f32c46eb3603327631e344200fd02226', '785ed6fe7a7958b347002dd068707b6a', '', true),
    ('task_wa_claim(integer)', '1924f0c5b30568051634b7ab5f2d534b cfc6a2c78c70b0dce79d7ba431c4c7cb', 'cfc6a2c78c70b0dce79d7ba431c4c7cb', '', true),
    ('team_member_open_work(uuid)', '233579af8dac75b136daf467979c977c 5e1692b543d4c2add4bd97ad68997711', '5e1692b543d4c2add4bd97ad68997711', '', true),
    ('team_reactivate_member__pre0285(uuid)', '5aa7aafa7c9ce383432bbc1f4ae6ae96 f9791cccf70e2a7a1b3e11c850875b75', '5aa7aafa7c9ce383432bbc1f4ae6ae96', '', true),
    ('tg_task_assign132()', '5d5957546ac96295a86959962e9e5c31 b393c12906e16da58dc192fad20b3b88', '5d5957546ac96295a86959962e9e5c31', '', true),
    ('work_links_for_event(uuid)', '1535af6f0c8ef38036c7243d4c508a46 2280139c6f78ab2b227f6958e6a21207', '2280139c6f78ab2b227f6958e6a21207', '', true),
    ('worker_assignment_updates(uuid)', '1d4c11bcf914a7a1c493f7dd9a2cb0f3 9cd064dbcd1de275f8c944e56cec76f2', '1d4c11bcf914a7a1c493f7dd9a2cb0f3', '', true),
    ('worker_get_tasks(uuid)', '1ee4aecc44d91eee3cb819fec91b7cb4 baf8a06fa0b70c29bd4cb4051843325a', 'baf8a06fa0b70c29bd4cb4051843325a', '', true))
  select string_agg(v.f, ', ') filter (where ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is null and v.must) or ((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is not null and position((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) in v.ok) = 0 and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) is distinct from nullif(v.later, ''))),
         string_agg(v.f, ', ') filter (where v.later <> '' and (select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.later)
    into v_bad, v_late from v;
  if v_late is not null then raise exception 'R305 part 3 was already run and a later part is in place. Nothing to do, nothing was changed.'; end if;
  if v_bad is not null then raise exception 'R305 part 3 stopped, nothing was changed. These functions are not the tested version: %', v_bad; end if;
end $r305guard$;
create or replace function public._r481_next_day(p_event_time text, p_line time)
returns integer language sql stable set search_path = '' as $$
  select case when p_line < time '06:00' and public._r23_parse_time(p_event_time) >= time '12:00' then 1 else 0 end
$$;
create or replace function public._r481_is_night(p_tz text)
returns boolean language sql stable set search_path = '' as $$
  select (now() at time zone p_tz)::time < time '06:00'
$$;
create or replace function public._r481_night_start(p_quote uuid, p_crew uuid, p_day date)
returns timestamptz language plpgsql stable security definer set search_path = '' as $$
declare v_org uuid; v_tz text; v timestamptz;
begin
  select q.org_id into v_org from public.quotes q where q.id = p_quote;
  if v_org is null then return null; end if;
  v_tz := public._r23_tz(v_org);
  select max(x.at) into v from (
    select (s.shift_date + s.start_time) at time zone v_tz as at
      from public.open_shift_claims c join public.open_shifts s on s.id = c.shift_id
     where c.quote_id = p_quote and c.crew_id = p_crew and c.status = 'approved' and s.shift_date = p_day and s.start_time is not null
    union all
    select t.planned_start from public.event_tasks t
     where t.quote_id = p_quote and t.crew_id = p_crew and t.status not in ('rejected', 'cancelled')
       and t.planned_start is not null and (t.planned_start at time zone v_tz)::date = p_day) x;
  return v;
end $$;
create or replace function public._r481_live_link(p_quote uuid, p_org uuid, p_phone text, p_crew uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare w public.work_tokens; c public.crew_members; v_new uuid := gen_random_uuid();
begin
  select * into w from public.work_tokens x where x.quote_id = p_quote and x.phone = p_phone for update;
  if w.token is null then return null; end if;
  if w.revoked_at is null then return w.token; end if;
  if p_crew is not null then
    select * into c from public.crew_members m where m.id = p_crew and m.org_id = p_org;
    if c.id is null or not coalesce(c.active, true) or public.helm_norm_phone(c.phone) is distinct from public.helm_norm_phone(p_phone)
       or coalesce(public._r440_crew_off(p_org, p_crew), false) then return w.token; end if;
  elsif coalesce(public._r283_off_phone(p_org, p_phone), false)
     or (exists (select 1 from public.crew_members m where m.org_id = p_org and not m.active and public.helm_norm_phone(m.phone) = public.helm_norm_phone(p_phone))
         and not exists (select 1 from public.crew_members m where m.org_id = p_org and m.active and public.helm_norm_phone(m.phone) = public.helm_norm_phone(p_phone))) then
    return w.token;
  end if;
  update public.work_tokens x set phone = x.phone || ' old ' || translate(left(md5(x.token::text), 12), '0123456789', 'ghijklmnop') where x.token = w.token;
  insert into public.work_tokens (token, quote_id, phone, name, org_id) values (v_new, p_quote, p_phone, coalesce(c.name, w.name), p_org);
  return v_new;
end $$;
create or replace function public._r481_fresh_links(p_org uuid, p_crew uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare c public.crew_members; r record; n integer := 0;
begin
  select * into c from public.crew_members m where m.id = p_crew and m.org_id = p_org and m.active;
  if c.id is null or nullif(public.helm_norm_phone(c.phone), '') is null or coalesce(public._r440_crew_off(p_org, p_crew), false) then return 0; end if;
  for r in
    select distinct t.quote_id, t.assignee_phone as phone
      from public.event_tasks t join public.quotes q on q.id = t.quote_id and q.org_id = p_org
     where t.org_id = p_org and t.crew_id = p_crew and coalesce(t.assignee_kind, 'in_house') = 'in_house'
       and t.status in ('assigned', 'accepted', 'in_progress') and public.helm_norm_phone(t.assignee_phone) = public.helm_norm_phone(c.phone)
       and q.deleted_at is null and coalesce(q.status, '') not in ('cancelled', 'lost')
       and coalesce(q.lifecycle_stage, '') not in ('closed', 'cancelled', 'archived')
       and (q.event_date is null or q.event_date >= public._a198_org_today(p_org) - 1)
     limit 200
  loop
    if public._r481_live_link(r.quote_id, p_org, r.phone, p_crew) is null then
      insert into public.work_tokens (quote_id, phone, name, org_id) values (r.quote_id, r.phone, c.name, p_org) on conflict (quote_id, phone) do nothing;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public._r481_move_tasks(p_org uuid, p_crew uuid, p_old text, p_new text)
returns integer language plpgsql security definer set search_path = '' as $$
declare r record; n integer := 0; k integer;
begin
  if nullif(public.helm_norm_phone(p_new), '') is null or nullif(public.helm_norm_phone(p_old), '') is null
     or length(public.helm_norm_phone(p_new)) < 8 then return 0; end if;
  perform set_config('helm.r481_same_person', 'on', true);
  for r in
    select distinct t.quote_id from public.event_tasks t join public.quotes q on q.id = t.quote_id and q.org_id = p_org
     where t.org_id = p_org and t.crew_id = p_crew and coalesce(t.assignee_kind, 'in_house') = 'in_house'
       and t.status in ('assigned', 'accepted', 'in_progress') and public.helm_norm_phone(t.assignee_phone) = public.helm_norm_phone(p_old)
       and q.deleted_at is null and coalesce(q.lifecycle_stage, '') not in ('closed', 'archived')
  loop
    begin
      update public.event_tasks t set assignee_phone = p_new
       where t.quote_id = r.quote_id and t.org_id = p_org and t.crew_id = p_crew and coalesce(t.assignee_kind, 'in_house') = 'in_house'
         and t.status in ('assigned', 'accepted', 'in_progress') and public.helm_norm_phone(t.assignee_phone) = public.helm_norm_phone(p_old);
      get diagnostics k = row_count; n := n + k;
    exception when others then raise warning 'r305-0481: tasks of one event kept the old number (%)', sqlstate;
    end;
  end loop;
  perform set_config('helm.r481_same_person', '', true);
  return n;
end $$;
create or replace function public._r481_shift_clash(p_shift uuid, p_crew uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s public.open_shifts; v_tz text; v_s timestamptz; v_e timestamptz; v jsonb;
begin
  select * into s from public.open_shifts x where x.id = p_shift;
  if s.id is null or s.start_time is null or p_crew is null then return null; end if;
  v_tz := public._r23_tz(s.org_id);
  v_s := (s.shift_date + s.start_time) at time zone v_tz;
  v_e := public._r438_end(v_s, case when s.end_time is not null then
           ((s.shift_date + s.end_time) + case when s.end_time <= s.start_time then interval '1 day' else interval '0' end) at time zone v_tz end, null);
  select jsonb_build_object('start', to_char(t.planned_start at time zone v_tz, 'HH24:MI'),
                            'end', to_char(public._r438_end(t.planned_start, t.planned_end, t.duration_min) at time zone v_tz, 'HH24:MI'), 'code', q.code)
    into v
    from public.event_tasks t join public.quotes q on q.id = t.quote_id and q.org_id = s.org_id and q.deleted_at is null
   where t.org_id = s.org_id and t.crew_id = p_crew and coalesce(t.assignee_kind, 'in_house') = 'in_house'
     and t.status in ('assigned', 'accepted', 'in_progress') and t.planned_start is not null
     and coalesce(q.status, '') not in ('cancelled', 'lost') and coalesce(q.lifecycle_stage, '') not in ('closed', 'cancelled', 'archived')
     and t.planned_start < v_e and public._r438_end(t.planned_start, t.planned_end, t.duration_min) > v_s
   order by t.planned_start, t.id limit 1;
  return v;
end $$;
create or replace function public._r481_event_flip(p_org uuid, p_quote uuid, p_off boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare r record; v_p jsonb; v_told boolean; v_rest jsonb;
        v_gone constant text := 'The event has been cancelled - your tasks for it are off';
        v_back constant text := 'The event is back on - your tasks for it are on again';
begin
  -- the opposite line of a notice that still waits is taken out (other lines stay)
  for r in select u.id, u.changes from public.staff_update_outbox u
            where u.quote_id = p_quote and u.org_id = p_org and u.status = 'pending' and u.sent_at is null and u.claimed_at is null for update
  loop
    select coalesce(jsonb_agg(x.v order by x.o), '[]'::jsonb) into v_rest
      from jsonb_array_elements(r.changes) with ordinality x(v, o) where x.v not in (to_jsonb(v_gone), to_jsonb(v_back));
    if jsonb_array_length(v_rest) = jsonb_array_length(r.changes) then continue; end if;
    update public.staff_update_outbox u set changes = v_rest, change_count = greatest(jsonb_array_length(v_rest), u.change_count - 1), cancelled = false, updated_at = now(),
           status = case when jsonb_array_length(v_rest) = 0 then 'skipped' else u.status end,
           reason = case when jsonb_array_length(v_rest) = 0 then case when p_off then 'event_off_again' else 'event_back_on' end else u.reason end,
           sent_at = case when jsonb_array_length(v_rest) = 0 then now() else u.sent_at end
     where u.id = r.id;
  end loop;
  for r in
    select distinct on (coalesce(t.crew_id::text, public._assign132_phone(t.assignee_phone))) t.crew_id, public._assign132_phone(t.assignee_phone) as phone
      from public.event_tasks t
     where t.quote_id = p_quote and t.org_id = p_org and coalesce(t.assignee_kind, 'in_house') = 'in_house'
       and t.status not in ('completed', 'cancelled', 'rejected')
       and (t.crew_id is not null or public._assign132_phone(t.assignee_phone) is not null)
     order by coalesce(t.crew_id::text, public._assign132_phone(t.assignee_phone)), t.created_at
     limit 200
  loop
    v_p := public._r361_person(p_org, r.crew_id, r.phone);
    if v_p is null then continue; end if;
    -- the last message they got about this event: true = it said the event is off
    select u.changes @> jsonb_build_array(v_gone) into v_told from public.staff_update_outbox u
     where u.quote_id = p_quote and u.recipient = v_p ->> 'email' and (u.status = 'sent' or (u.status = 'pending' and u.claimed_at is not null))
     order by coalesce(u.sent_at, u.claimed_at) desc limit 1;
    if not found then v_told := false; end if;
    if p_off and not v_told then perform public._r363_note(p_org, p_quote, r.crew_id, r.phone, array[v_gone], true);
    elsif not p_off and v_told then perform public._r363_note(p_org, p_quote, r.crew_id, r.phone, array[v_back], false);
    end if;
  end loop;
end $$;
do $$ declare f text; begin
  foreach f in array array['public._r481_next_day(text,time)', 'public._r481_is_night(text)', 'public._r481_night_start(uuid,uuid,date)',
      'public._r481_live_link(uuid,uuid,text,uuid)', 'public._r481_fresh_links(uuid,uuid)', 'public._r481_move_tasks(uuid,uuid,text,text)',
      'public._r481_shift_clash(uuid,uuid)', 'public._r481_event_flip(uuid,uuid,boolean)'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    execute 'grant execute on function ' || f || ' to service_role';
  end loop;
end $$;
CREATE OR REPLACE FUNCTION public._a42_tg_crew_revoke_links()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if (coalesce(old.active, true) and not coalesce(new.active, true))
     or public.helm_norm_phone(new.phone) is distinct from public.helm_norm_phone(old.phone) then
    -- only when no other ACTIVE staff row in the studio still has the old number
    if not exists (select 1 from public.crew_members c where c.org_id = old.org_id and c.id <> old.id
                      and coalesce(c.active, true)
                      and public.helm_norm_phone(c.phone) = public.helm_norm_phone(old.phone)) then
      perform public._a42_revoke_links_for_phone(old.org_id, old.phone,
        case when coalesce(new.active, true) then 'phone_changed' else 'deactivated' end);
    end if;
  end if;
  -- r305-0481: the open work follows the person to the new number, and an active person gets fresh links
  begin
    if coalesce(new.active, true) then
      if public.helm_norm_phone(new.phone) is distinct from public.helm_norm_phone(old.phone) then
        perform public._r481_move_tasks(new.org_id, new.id, old.phone, new.phone);
        perform public._r481_fresh_links(new.org_id, new.id);
      elsif not coalesce(old.active, true) then
        perform public._r481_fresh_links(new.org_id, new.id);
      end if;
    end if;
  exception when others then
    raise warning 'r305-0481: open work not moved to the new number (%)', sqlstate;
  end;
  return null;
end $function$;
CREATE OR REPLACE FUNCTION public.tg_task_assign132()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- helm-0132-assign-notify
declare v_org uuid; v_tz text; v_phone text; v_name text; v_when text;
begin
  if coalesce(current_setting('helm.r481_same_person', true), '') = 'on' then return new; end if;   -- r305-0481: only the number changed
  if tg_op = 'UPDATE' and (new.assignee_phone, new.assignee_name, new.crew_id, new.title, new.planned_start)
       is not distinct from (old.assignee_phone, old.assignee_name, old.crew_id, old.title, old.planned_start) then
    return new;
  end if;
  v_phone := nullif(btrim(coalesce(new.assignee_phone, '')), '');
  v_name := new.assignee_name;
  begin
    select q.org_id into v_org from public.quotes q where q.id = new.quote_id;
    if v_phone is null and new.crew_id is not null then
      select cm.phone, coalesce(v_name, cm.name) into v_phone, v_name from public.crew_members cm
       where cm.id = new.crew_id and cm.org_id = v_org;
    end if;
  exception when others then v_phone := null;
  end;
  if v_phone is null then return new; end if;
  new.assign_changed_at := now();
  begin
    select coalesce(nullif(o.timezone, ''), 'Asia/Kolkata') into v_tz from public.organizations o where o.id = v_org;
    v_when := case when new.planned_start is not null
                   then to_char(new.planned_start at time zone coalesce(v_tz, 'Asia/Kolkata'), 'DD Mon HH24:MI') end;
    perform public._assign132_enqueue(v_org, new.quote_id, 'task', new.id, v_phone, v_name, new.title, v_when, null);
  exception when others then
    raise warning 'helm-0132: task notify skipped (%)', sqlstate;
  end;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public._r361_tg_task_assigned()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r170-0361: never makes the save fail merges the tasks given to one person within a minute into one e-mail
declare v_org uuid; v_p jsonb; v_phone text; v_id uuid;
begin
  if coalesce(current_setting('helm.r481_same_person', true), '') = 'on' then return null; end if;   -- r305-0481: only the number changed
  if tg_op = 'UPDATE' and (new.crew_id, new.assignee_phone) is not distinct from (old.crew_id, old.assignee_phone) then return null; end if;
  begin
    if coalesce(new.assignee_kind, 'in_house') <> 'in_house' or new.status in ('completed', 'cancelled', 'rejected') then return null; end if;
    v_org := new.org_id;
    if not public._r361_on(v_org) or not public._r361_live(v_org, new.quote_id) then return null; end if;
    v_phone := public._assign132_phone(new.assignee_phone);
    v_p := public._r361_person(v_org, new.crew_id, v_phone);
    if v_p is null then return null; end if;
    -- one waiting e-mail per person per event: a later task joins it (and it waits another minute)
    select o.id into v_id from public.staff_email_outbox o
     where o.quote_id = new.quote_id and o.recipient = v_p ->> 'email' and o.kind = 'task_assigned'
       and o.status = 'pending' and o.sent_at is null and o.claimed_at is null
     order by o.created_at desc limit 1;
    if v_id is not null then
      update public.staff_email_outbox set not_before = greatest(not_before, now() + interval '1 minute'), updated_at = now() where id = v_id;
      return null;
    end if;
    insert into public.staff_email_outbox (org_id, quote_id, task_id, crew_id, phone, kind, recipient, name, dedupe_key, not_before, created_by)
    values (v_org, new.quote_id, new.id, (v_p ->> 'crew_id')::uuid, v_phone, 'task_assigned', v_p ->> 'email', left(v_p ->> 'name', 120),
            'assign|' || new.quote_id::text || '|' || (v_p ->> 'email') || '|' || gen_random_uuid()::text,
            now() + interval '1 minute', auth.uid())
    on conflict (dedupe_key) do nothing;
  exception when others then
    raise warning 'r170-0361: task e-mail not queued (%)', sqlstate;
  end;
  return null;
end $function$;
CREATE OR REPLACE FUNCTION public._r363_tg_task_changed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r172-0363 r255-0440: never makes the save fail
declare v_actor uuid := auth.uid(); v_lines text[] := '{}'; v_title text; v_old_phone text; v_new_phone text;
        v_label jsonb := '{"assigned":"Assigned","accepted":"Accepted","in_progress":"In progress","completed":"Done","rejected":"Declined","cancelled":"Cancelled"}';
begin
  begin
    if coalesce(current_setting('helm.r481_same_person', true), '') = 'on' then return null; end if;   -- r305-0481: only the number changed
    if v_actor is null then return null; end if;   -- worker links, timers, system jobs: quiet
    if coalesce(old.assignee_kind, 'in_house') <> 'in_house' and coalesce(new.assignee_kind, 'in_house') <> 'in_house' then return null; end if;
    v_old_phone := public._assign132_phone(old.assignee_phone);
    v_new_phone := public._assign132_phone(new.assignee_phone);
    -- the person the task is for, acting on it with their own login: quiet
    if exists (select 1 from public.crew_members cm where cm.org_id = new.org_id and cm.profile_id = v_actor
                 and (cm.id = old.crew_id or cm.id = new.crew_id
                      or (public._assign132_phone(cm.phone) is not null and public._assign132_phone(cm.phone) in (v_old_phone, v_new_phone)))) then
      return null; end if;
    v_title := left(coalesce(nullif(btrim(new.title), ''), old.title, 'a task'), 120);
    -- given to someone else: the previous person is told (the new person gets the 0361 new work e-mail)
    if (old.crew_id, v_old_phone) is distinct from (new.crew_id, v_new_phone) then
      if coalesce(old.assignee_kind, 'in_house') = 'in_house' and old.status not in ('completed', 'cancelled', 'rejected')
         and (old.crew_id is not null or v_old_phone is not null) then
        perform public._r363_note(old.org_id, old.quote_id, old.crew_id, v_old_phone, array['No longer yours: ' || v_title]);
      end if;
      return null;
    end if;
    if coalesce(new.assignee_kind, 'in_house') <> 'in_house' or (new.crew_id is null and v_new_phone is null) then return null; end if;
    -- edits to a task that was already closed and stays closed: quiet
    if old.status in ('completed', 'cancelled', 'rejected') and new.status = old.status then return null; end if;
    if new.title is distinct from old.title then
      v_lines := v_lines || ('Renamed: "' || left(coalesce(old.title, ''), 100) || '" is now "' || left(coalesce(new.title, ''), 100) || '"'); end if;
    if new.planned_start is distinct from old.planned_start then
      v_lines := v_lines || (v_title || ': start time changed from ' || public._r363_when(old.planned_start, new.org_id) || ' to ' || public._r363_when(new.planned_start, new.org_id)); end if;
    if new.planned_end is distinct from old.planned_end then
      v_lines := v_lines || (v_title || ': finish time changed from ' || public._r363_when(old.planned_end, new.org_id) || ' to ' || public._r363_when(new.planned_end, new.org_id)); end if;
    if new.note is distinct from old.note then
      v_lines := v_lines || (v_title || ': instructions updated'); end if;
    if new.category is distinct from old.category then
      v_lines := v_lines || (v_title || ': moved to ' || left(coalesce(new.category, ''), 60)); end if;
    if new.status is distinct from old.status then
      if new.status = 'cancelled' then v_lines := v_lines || ('Cancelled: ' || v_title);
      elsif old.status in ('completed', 'cancelled', 'rejected') then v_lines := v_lines || ('Opened again: ' || v_title);
      elsif old.status = 'assigned' and new.status = 'accepted' then v_lines := v_lines || (v_title || ': accepted for you by the office');   -- r255-0440
      else v_lines := v_lines || (v_title || ': status changed from ' || coalesce(v_label ->> old.status, old.status) || ' to ' || coalesce(v_label ->> new.status, new.status) || ' by the office');
      end if;
    end if;
    if coalesce(array_length(v_lines, 1), 0) > 0 then
      perform public._r363_note(new.org_id, new.quote_id, new.crew_id, v_new_phone, v_lines);
    end if;
  exception when others then
    raise warning 'r172-0363: task change not noted (%)', sqlstate;
  end;
  return null;
end $function$;
CREATE OR REPLACE FUNCTION public._r311_tg_task_flow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r92-task-lifecycle-0311
declare
  v_claims jsonb; v_actor uuid; v_email text; v_app boolean;
  v_status boolean; v_verify boolean; v_assign boolean; v_cleared boolean;
begin
  v_status := new.status is distinct from old.status;
  v_verify := new.verify_status is distinct from old.verify_status;
  v_assign := (new.crew_id is distinct from old.crew_id and new.crew_id is not null)
           or (new.vendor_id is distinct from old.vendor_id and new.vendor_id is not null)
           or (new.assignee_phone is distinct from old.assignee_phone and nullif(btrim(coalesce(new.assignee_phone, '')), '') is not null);
  v_cleared := (new.crew_id is null and old.crew_id is not null) or (new.vendor_id is null and old.vendor_id is not null);
  if not (v_status or v_verify or v_assign or v_cleared) then return new; end if;
  v_app := public._r311_app_call();

  if v_app then
    if v_status then
      if not public._r311_move_ok(old.status, new.status) then
        raise exception 'This task cannot move from % to %.', replace(old.status, '_', ' '), replace(new.status, '_', ' ')
          using errcode = '22023', hint = 'r311_task_flow';
      end if;
      -- completed -> in_progress only as a failed quality check of a task that was waiting for QC
      if old.status = 'completed' and new.status = 'in_progress'
         and not (old.verify_status = 'pending' and new.verify_status = 'rejected') then
        raise exception 'A finished task goes back to work only when the quality check fails it.'
          using errcode = '22023', hint = 'r311_task_flow';
      end if;
    end if;
    if v_assign and old.status not in ('unassigned', 'assigned', 'rejected')
       and not (new.crew_id is not distinct from old.crew_id and coalesce(current_setting('helm.r481_same_person', true), '') = 'on') /* r305-0481 */ then
      raise exception 'Locked: task accepted - it cannot be given to someone else now.'
        using errcode = '22023', hint = 'r311_reassign_locked';
    end if;
    if v_verify and new.verify_status in ('passed', 'rejected') and old.verify_status is distinct from 'pending' then
      raise exception 'This task is not waiting for a quality check.' using errcode = '22023', hint = 'r311_qc_not_pending';
    end if;
  end if;

  begin v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb; exception when others then v_claims := null; end;
  if (v_claims ->> 'sub') ~* '^[0-9a-f-]{36}$' then v_actor := (v_claims ->> 'sub')::uuid; end if;
  v_email := coalesce(v_claims ->> 'email', case when v_app then null else 'db:' || session_user::text end);
  if v_status then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
    values (v_actor, v_email, 'task.status', 'event_tasks', new.id::text, new.quote_id,
            jsonb_build_object('from', old.status, 'to', new.status, 'title', left(new.title, 200)), new.org_id);
  end if;
  if v_verify then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
    values (v_actor, v_email, 'task.verify', 'event_tasks', new.id::text, new.quote_id,
            jsonb_build_object('from', old.verify_status, 'to', new.verify_status, 'title', left(new.title, 200),
                               'verified_by', old.verified_by, 'verified_at', old.verified_at), new.org_id);
  end if;
  if v_assign or v_cleared then
    insert into public.audit_log(actor, actor_email, action, entity, entity_id, quote_id, changed, org_id)
    values (v_actor, v_email, 'task.assignee', 'event_tasks', new.id::text, new.quote_id,
            jsonb_build_object('from', jsonb_build_object('crew_id', old.crew_id, 'vendor_id', old.vendor_id, 'name', old.assignee_name),
                               'to', jsonb_build_object('crew_id', new.crew_id, 'vendor_id', new.vendor_id, 'name', new.assignee_name),
                               'status', old.status, 'title', left(new.title, 200)), new.org_id);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.assign_tasks__pre0144(p_quote_id uuid, p_category text, p_titles text[], p_crew_id uuid, p_name text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare q public.quotes; tok uuid; t text; n int := 0; s int;
begin
  if not public.can_edit() then raise exception 'not authorized' using errcode='42501'; end if;
  select * into q from public.quotes where id = p_quote_id and org_id = public.current_org_id();
  if q.id is null then raise exception 'no such event'; end if;
  if p_phone is null or length(regexp_replace(p_phone,'[^0-9]','','g')) < 8 then raise exception 'valid worker phone required'; end if;
  tok := public._r481_live_link(p_quote_id, q.org_id, p_phone, p_crew_id);   -- r305-0481: a link that was switched off is replaced by a new one
  if tok is null then tok := gen_random_uuid();
    insert into public.work_tokens(token,quote_id,phone,name) values (tok,p_quote_id,p_phone,p_name); end if;
  foreach t in array coalesce(p_titles,'{}') loop
    select seq into s from public.task_templates where category=p_category and title=t and org_id=public.current_org_id();
    insert into public.event_tasks(quote_id,category,title,seq,crew_id,assignee_name,assignee_phone,status,created_by)
      values (p_quote_id,p_category,t,coalesce(s,999),p_crew_id,p_name,p_phone,'assigned',auth.uid());
    n := n + 1;
  end loop;
  perform public._notify(p_quote_id,'sms',p_phone,'task_assigned',
    jsonb_build_object('count',n,'category',p_category,'token',tok));
  return jsonb_build_object('work_token',tok,'tasks_created',n);
end; $function$;
CREATE OR REPLACE FUNCTION public.reassign_task__pre0144(p_task_id uuid, p_crew_id uuid, p_name text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare qt uuid; tok uuid;
begin
  if not public.can_edit() then raise exception 'not authorized' using errcode='42501'; end if;
  select quote_id into qt from public.event_tasks where id=p_task_id and org_id=public.current_org_id();
  if qt is null then raise exception 'no such task'; end if;
  tok := public._r481_live_link(qt, public.current_org_id(), p_phone, p_crew_id);   -- r305-0481: a link that was switched off is replaced by a new one
  if tok is null then tok := gen_random_uuid();
    insert into public.work_tokens(token,quote_id,phone,name) values (tok,qt,p_phone,p_name); end if;
  update public.event_tasks set crew_id=p_crew_id, assignee_name=p_name, assignee_phone=p_phone,
    status='assigned', responded_at=null, started_at=null, completed_at=null where id=p_task_id;
  perform public._notify(qt,'sms',p_phone,'task_assigned', jsonb_build_object('reassigned',true,'token',tok));
  return jsonb_build_object('work_token',tok);
end; $function$;
CREATE OR REPLACE FUNCTION public._r23_claim_task(p_claim uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r23-crew-0265
declare cl record; s public.open_shifts; c public.crew_members; w public.work_tokens; v_tz text; v_task uuid; v_title text;
begin
  select * into cl from public.open_shift_claims where id = p_claim;
  select * into s from public.open_shifts where id = cl.shift_id;
  select * into c from public.crew_members where id = cl.crew_id and org_id = s.org_id;
  if s.id is null or c.id is null then raise exception 'shift not found' using errcode = 'P0002'; end if;
  perform public._r481_live_link(s.quote_id, s.org_id, c.phone, c.id);   -- r305-0481
  w := public._r23_ensure_token(s.quote_id, c);
  v_tz := public._r23_tz(s.org_id);
  v_title := left('Shift: ' || s.title
    || case when s.start_time is not null then ' ' || to_char(s.start_time, 'HH24:MI')
            || case when s.end_time is not null then '-' || to_char(s.end_time, 'HH24:MI') else '' end else '' end
    || ' (' || to_char(s.shift_date, 'DD/MM/YYYY') || ')', 500);
  insert into public.event_tasks (quote_id, org_id, category, title, seq, crew_id, assignee_name, assignee_phone, status,
                                  responded_at, planned_start, planned_end, note)
  values (s.quote_id, s.org_id, s.task_category, v_title, 900, c.id, c.name, coalesce(w.phone, c.phone), 'accepted', now(),
          case when s.start_time is not null then (s.shift_date + s.start_time) at time zone v_tz end,
          case when s.start_time is not null and s.end_time is not null then
                 ((s.shift_date + s.end_time) + case when s.end_time <= s.start_time then interval '1 day' else interval '0' end) at time zone v_tz end,
          left('Claimed from an open shift' || case when nullif(btrim(coalesce(s.note, '')), '') is not null then ': ' || s.note else '' end, 600))
  returning id into v_task;
  update public.open_shift_claims set task_id = v_task where id = p_claim;
  return v_task;
end $function$;
CREATE OR REPLACE FUNCTION public.work_links_for_event(p_quote uuid)
 RETURNS TABLE(phone text, name text, token uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r58-work-links-0299: the raw link is a key to that persons tasks - Staff EDIT only (view roles get no rows)
#variable_conflict use_column
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_area('staff', 'view'), false) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if not coalesce(public._r385_can_assign() /* r208-0385 */, false) then return; end if;
  return query select w.phone, w.name, w.token from public.work_tokens w where w.quote_id = p_quote and w.org_id = v_org
    and w.revoked_at is null /* r305-0481 */;
end $function$;
CREATE OR REPLACE FUNCTION public.staff_link_view__pre0367(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r172-0363
declare l public.staff_links; c public.crew_members; v_phone text; v_today date; v_events jsonb := '[]'::jsonb; e record;
        v_tok uuid; v_ev jsonb; v_tasks jsonb; v_studio text;
begin
  perform public._r341_limit('staff_link', 600, 240);
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok', false, 'reason', 'bad_link'); end if;
  select * into l from public.staff_links x where x.token = p_token and x.revoked_at is null;
  if l.id is null then return jsonb_build_object('ok', false, 'reason', 'bad_link'); end if;
  select * into c from public.crew_members m where m.id = l.crew_id and m.org_id = l.org_id and m.active;
  if c.id is null or coalesce(public._r125_closed(l.org_id), false) then return jsonb_build_object('ok', false, 'reason', 'bad_link'); end if;
  if coalesce(public._r440_crew_off(l.org_id, c.id), false) then return jsonb_build_object('ok', false, 'reason', 'bad_link'); end if;   -- r305-0481: deactivated
  if l.last_used_at is null or l.last_used_at < now() - interval '10 minutes' then
    begin update public.staff_links set last_used_at = now() where id = l.id;
    exception when others then null;   -- a read-only studio: the page still answers
    end;
  end if;
  v_phone := public._assign132_phone(c.phone);
  begin v_today := public._a198_org_today(l.org_id); exception when others then v_today := current_date; end;
  select o.name into v_studio from public.organizations o where o.id = l.org_id;
  for e in
    select q.id as quote_id, min(t.planned_start) as first_start, q.event_date,
           (array_agg(t.assignee_phone order by (public.helm_norm_phone(t.assignee_phone) = public.helm_norm_phone(c.phone)) desc, t.created_at) filter (where coalesce(t.assignee_phone, '') <> ''))[1] as task_phone
      from public.event_tasks t join public.quotes q on q.id = t.quote_id and q.org_id = l.org_id
     where t.org_id = l.org_id and q.deleted_at is null and coalesce(q.status, '') not in ('cancelled', 'lost')
       and not coalesce(q.is_demo, false)
       and t.status not in ('completed', 'cancelled', 'rejected') and coalesce(t.assignee_kind, 'in_house') = 'in_house'
       and (t.crew_id = c.id or (v_phone is not null and public._assign132_phone(t.assignee_phone) = v_phone))
       and (q.event_date is null or q.event_date >= v_today - 1)
     group by q.id, q.event_date
     order by q.event_date nulls last, min(t.planned_start) nulls last
     limit 30
  loop
    v_tok := null;
    if e.task_phone is not null then
      select wt.token into v_tok from public.work_tokens wt
       where wt.quote_id = e.quote_id and wt.org_id = l.org_id and wt.phone = e.task_phone
         and wt.revoked_at is null and (wt.expires_at is null or wt.expires_at > now())
       order by wt.created_at desc limit 1;
      -- r305-0481: tasks still on an older number: the live link of the number they have now
      if v_tok is null and public.helm_norm_phone(e.task_phone) is distinct from public.helm_norm_phone(c.phone) then
        select wt.token into v_tok from public.work_tokens wt
         where wt.quote_id = e.quote_id and wt.org_id = l.org_id and wt.phone = c.phone
           and wt.revoked_at is null and (wt.expires_at is null or wt.expires_at > now())
         order by wt.created_at desc limit 1;
      end if;
      if v_tok is null and not exists (select 1 from public.work_tokens wt where wt.quote_id = e.quote_id and wt.phone = e.task_phone) then
        begin
          insert into public.work_tokens (quote_id, phone, name, org_id) values (e.quote_id, e.task_phone, left(c.name, 120), l.org_id)
          on conflict do nothing;
          select wt.token into v_tok from public.work_tokens wt
           where wt.quote_id = e.quote_id and wt.org_id = l.org_id and wt.phone = e.task_phone
             and wt.revoked_at is null and (wt.expires_at is null or wt.expires_at > now())
           order by wt.created_at desc limit 1;
        exception when others then v_tok := null;
        end;
      end if;
    end if;
    v_ev := public._r338_event(e.quote_id);
    select coalesce(jsonb_agg(jsonb_build_object('title', left(t.title, 160), 'category', left(coalesce(t.category, ''), 60),
             'start', public._r338_time(t.planned_start, l.org_id), 'day', public._r338_day(t.planned_start, l.org_id),
             'status', t.status, 'waits_for', public._r436_waits(t.depends_on, t.org_id, t.quote_id) /* r253-0436 */) order by t.planned_start nulls last, t.category, t.seq), '[]'::jsonb)
      into v_tasks
      from (select * from public.event_tasks t
             where t.quote_id = e.quote_id and t.org_id = l.org_id
               and t.status not in ('completed', 'cancelled', 'rejected') and coalesce(t.assignee_kind, 'in_house') = 'in_house'
               and (t.crew_id = c.id or (v_phone is not null and public._assign132_phone(t.assignee_phone) = v_phone))
             order by t.planned_start nulls last, t.category, t.seq limit 40) t;
    v_events := v_events || jsonb_build_array(jsonb_build_object(
      'event', v_ev ->> 'event', 'date', v_ev ->> 'date', 'time', v_ev ->> 'time', 'venue', v_ev ->> 'venue',
      'link', case when v_tok is null then null else v_tok::text end, 'tasks', v_tasks));
  end loop;
  return jsonb_build_object('ok', true, 'name', split_part(btrim(coalesce(c.name, '')), ' ', 1), 'studio', v_studio,
    'today', v_today, 'events', v_events);
end $function$;
CREATE OR REPLACE FUNCTION public._r370_staff_of_link(p_token text)
 RETURNS crew_members
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r187-0370
declare l public.staff_links; c public.crew_members;
begin
  perform public._r341_limit('staff_link', 600, 240);
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into l from public.staff_links x where x.token = p_token and x.revoked_at is null;
  if l.id is null then return null; end if;
  select * into c from public.crew_members m where m.id = l.crew_id and m.org_id = l.org_id and m.active;
  if c.id is null or coalesce(public._r125_closed(l.org_id), false) then return null; end if;
  if coalesce(public._r440_crew_off(l.org_id, c.id), false) then return null; end if;   -- r305-0481: deactivated
  return c;
end $function$;
CREATE OR REPLACE FUNCTION public._r283_do_deactivate(p_org uuid, p_user uuid, p_reason text, p_by uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r33-0283: p_by = the admin who decided (a delayed change: the admin who asked), else the caller
declare v_end jsonb; v_by uuid := coalesce(p_by, auth.uid()); v_links integer := 0; v_ph text;
begin
  insert into public.team_member_status as s (user_id, org_id, status, changed_at, changed_by, reason, deactivated_at)
    values (p_user, p_org, 'deactivated', now(), v_by, left(nullif(btrim(coalesce(p_reason, '')), ''), 500), now())
  on conflict (user_id, org_id) do update
    set status = 'deactivated', changed_at = now(), changed_by = excluded.changed_by, reason = excluded.reason, deactivated_at = now(),
        ban_set_until = null, ban_prior = null;
  v_end := public._r283_end_sessions(p_user);
  update public.team_member_status set ban_set_until = (v_end ->> 'ban_set_until')::timestamptz, ban_prior = (v_end ->> 'ban_prior')::timestamptz
   where user_id = p_user and org_id = p_org;
  -- nothing waits on a person who has left: their pending admin change / ownership hand-over is closed (kept, marked void)
  update public.team_admin_changes set status = 'void', decided_at = now(), note = 'The person was deactivated.'
   where org_id = p_org and target_user = p_user and status = 'pending';
  update public.team_owner_transfers set status = 'void', decided_at = now()
   where org_id = p_org and status = 'pending' and (to_user = p_user or from_user = p_user);
  -- their crew / work links (WhatsApp task + crew-home links) stop working: marked revoked (never deleted).
  -- Reactivating does NOT bring old links back new links are issued as usual.
  for v_ph in select distinct x from (
      select c.phone as x from public.crew_members c where c.org_id = p_org and c.profile_id = p_user
      union select m.phone from public.member_profiles m where m.user_id = p_user
      union select m.whatsapp from public.member_profiles m where m.user_id = p_user) z
    where nullif(btrim(coalesce(x, '')), '') is not null loop
    v_links := v_links + coalesce(public._a42_revoke_links_for_phone(p_org, v_ph, 'member deactivated (0283)'), 0);
  end loop;
  -- r305-0481: their permanent staff link stops too
  update public.staff_links l set revoked_at = now()
   where l.org_id = p_org and l.revoked_at is null
     and l.crew_id in (select c.id from public.crew_members c where c.org_id = p_org and c.profile_id = p_user);
  perform public._r283_notify(p_org, 'member_deactivated', p_user, jsonb_build_object('target', public._r283_name(p_user)), false, v_by);
  perform public._r283_audit(p_org, 'team.deactivate', p_user,
    jsonb_build_object('reason', left(p_reason, 500), 'sessions', v_end -> 'sessions', 'tokens_revoked', v_end -> 'tokens_revoked',
                       'links_revoked', v_links), v_by);
  return v_end || jsonb_build_object('links_revoked', v_links);
end $function$;
CREATE OR REPLACE FUNCTION public.team_reactivate_member__pre0285(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r33-0283
declare v_org uuid := public.current_org_id(); v_me uuid := auth.uid(); t public.profiles; s public.team_member_status; v_lim integer;
begin
  if v_me is null or v_org is null or not public.is_admin() then raise exception 'not authorized' using errcode = '42501'; end if;
  select * into t from public.profiles p where p.id = p_user and p.org_id = v_org;
  if t.id is null then raise exception 'no such user' using errcode = 'P0002'; end if;
  select * into s from public.team_member_status x where x.user_id = p_user and x.org_id = v_org for update;
  if s.user_id is null or s.status <> 'deactivated' then return jsonb_build_object('ok', true, 'already', true); end if;
  if coalesce(t.role, '') <> 'client' then
    perform pg_advisory_xact_lock(hashtextextended('helm:seat:' || v_org::text, 0));
    v_lim := public._trial_seat_limit(v_org);
    -- like joining (R32b): only the active members count, never open invitations
    if v_lim is not null and (select count(*) from public.profiles p where p.org_id = v_org and p.id <> p_user
                               and coalesce(p.role, '') <> 'client' and not public._r283_is_off(p.id, v_org)) >= v_lim then
      perform public._r282_seat_refuse(v_org, v_lim, false);
    end if;
  end if;
  update public.team_member_status set status = 'active', changed_at = now(), changed_by = v_me, reason = null
   where user_id = p_user and org_id = v_org;
  -- sign-in back on: only the exact value this file set is lifted (a ban someone else set stays)
  if s.ban_set_until is not null
     and exists (select 1 from pg_attribute a where a.attrelid = 'auth.users'::regclass and a.attname = 'banned_until' and not a.attisdropped) then
    begin
      execute 'update auth.users set banned_until = $3, updated_at = now() where id = $1 and banned_until = $2' using p_user, s.ban_set_until, s.ban_prior;
    exception when others then null;
    end;
  end if;
  -- r305-0481: fresh task links for the open work they still have (the old addresses stay dead)
  begin
    perform public._r481_fresh_links(v_org, c.id) from public.crew_members c where c.org_id = v_org and c.profile_id = p_user and c.active;
  exception when others then raise warning 'r305-0481: task links not renewed (%)', sqlstate;
  end;
  perform public._r283_notify(v_org, 'member_reactivated', p_user, jsonb_build_object('target', public._r283_name(p_user)), false);
  perform public._r283_audit(v_org, 'team.reactivate', p_user, jsonb_build_object('role', t.role));
  return jsonb_build_object('ok', true, 'reactivated', true);
end $function$;
CREATE OR REPLACE FUNCTION public.task_wa_claim(p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r130-0338: rows re-checked at claim time - the task must still be waiting for this person at this time
declare o record; v_out jsonb := '[]'::jsonb; t public.event_tasks; v_ok boolean;
begin
  update public.task_wa_outbox set status = 'failed', reason = 'too_many_attempts', sent_at = now(), updated_at = now() where status = 'queued' and attempts >= public._r342_max_attempts();
  update public.task_wa_outbox set status = 'skipped', reason = 'too_old', sent_at = now(), updated_at = now() where status = 'queued' and created_at < now() - interval '2 hours';
  for o in select * from public.task_wa_outbox x
     where x.status = 'queued' and (x.claimed_at is null or x.claimed_at < now() - interval '5 minutes')
     order by x.due_at limit greatest(1, least(coalesce(p_limit, 25), 100)) for update skip locked
  loop
    select * into t from public.event_tasks where id = o.task_id;
    v_ok := found and o.phone is not null;
    if v_ok and o.kind in ('reminder', 'late') then
      v_ok := t.status in ('assigned', 'accepted') and public._assign132_phone(t.assignee_phone) = o.phone
              and o.slot_key like t.id::text || '|' || extract(epoch from t.planned_start)::bigint::text || '|%';
    elsif v_ok and o.kind = 'office_alert' then
      v_ok := t.status in ('assigned', 'accepted');
    end if;
    if not coalesce(v_ok, false) then
      update public.task_wa_outbox set status = 'skipped', reason = 'task_changed', sent_at = now(), updated_at = now() where id = o.id;
      continue;
    end if;
    -- r305-0481: nobody who was deactivated gets a task reminder (office alerts go to the office)
    if o.kind in ('reminder', 'late') and coalesce(public._r460_crew_off(o.org_id, t.crew_id, o.phone), false) then
      update public.task_wa_outbox set status = 'skipped', reason = 'deactivated', sent_at = now(), updated_at = now() where id = o.id;
      continue;
    end if;
    if exists (select 1 from public.whatsapp_opt_outs x where x.phone = o.phone and x.opted_out and (x.org_id is null or x.org_id = o.org_id)) then
      update public.task_wa_outbox set status = 'skipped', reason = 'opted_out', sent_at = now(), updated_at = now() where id = o.id;
      continue;
    end if;
    update public.task_wa_outbox set claimed_at = now(), attempts = attempts + 1, updated_at = now() where id = o.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', o.id, 'org_id', o.org_id, 'to', o.phone, 'template', o.template,
      'params', o.params, 'link_path', o.link_path, 'kind', o.kind));
  end loop;
  return v_out;
end $function$;
CREATE OR REPLACE FUNCTION public.worker_get_tasks(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r257-0443 (r252-0434 r253-0436 kept below): + studio { name, accent, logo } of the links own event
-- (the 0436 answer is kept as worker_get_tasks__pre0443: the link check + limit _work_token_live(p_token) happens there)
-- r305-0481: + start, end, day of each task and the venue (no notes: those are written for the office)
declare v jsonb := public.worker_get_tasks__pre0443(p_token); v_org uuid; v_q uuid;
begin
  if jsonb_typeof(v) is distinct from 'object' then return v; end if;
  select q.org_id, q.id into v_org, v_q from public.work_tokens w join public.quotes q on q.id = w.quote_id where w.token = p_token;
  begin
    if jsonb_typeof(v -> 'tasks') = 'array' and jsonb_typeof(v -> 'event') = 'object' then
      v := jsonb_set(v, '{tasks}', coalesce((
        select jsonb_agg(x.j || jsonb_build_object('start', public._r338_time(t.planned_start, v_org), 'end', public._r338_time(t.planned_end, v_org),
                                                   'day', public._r338_day(t.planned_start, v_org)) order by x.o)
          from jsonb_array_elements(v -> 'tasks') with ordinality x(j, o)
          left join public.event_tasks t on t.id::text = x.j ->> 'id' and t.quote_id = v_q), '[]'::jsonb));
      v := jsonb_set(v, '{event}', (v -> 'event') || jsonb_build_object('venue', public._r338_event(v_q) -> 'venue'));
    end if;
  exception when others then raise warning 'r305-0481: task times not added (%)', sqlstate;
  end;
  return v || jsonb_build_object('studio', public._r443_studio(v_org));
exception when undefined_function or undefined_column or undefined_table then
  return v;   -- the extra field is a nice-to-have: the worker page always gets its tasks
end $function$;
CREATE OR REPLACE FUNCTION public.worker_assignment_updates(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- helm-0132-assign-notify + r58-assign-person-0299: token-scoped (same liveness gate as worker_get_tasks) an item is
-- this links when its owner id (staff / vendor / team login) is the person with the links phone old rows without
-- an owner id only when a staff record has that name AND the links phone
declare w public.work_tokens; v_phone text; rs jsonb; tk jsonb;
begin
  w := public._work_token_live(p_token);
  v_phone := public._assign132_phone(w.phone);
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'title', i.title, 'start_time', to_char(i.start_time, 'HH24:MI'),
           'duration_min', i.duration_min, 'location', i.location, 'note', i.note, 'changed_at', i.assign_changed_at)
           order by public._r481_next_day(q0.event_time, i.start_time), i.start_time nulls last, i.seq), '[]'::jsonb) into rs
    from public.run_sheet_items i join public.quotes q0 on q0.id = i.quote_id   -- r305-0481: after midnight comes last
   where i.quote_id = w.quote_id and v_phone is not null
     and ((i.owner_crew_id is not null
            and exists (select 1 from public.crew_members cm
                         where cm.id = i.owner_crew_id and cm.org_id = w.org_id and public._assign132_phone(cm.phone) = v_phone))
       or (i.owner_vendor_id is not null
            and exists (select 1 from public.vendors vv
                         where vv.id = i.owner_vendor_id and vv.org_id = w.org_id and public._assign132_phone(vv.phone) = v_phone))
       or (i.owner_user_id is not null
            and exists (select 1 from public.crew_members cm
                         where cm.profile_id = i.owner_user_id and cm.org_id = w.org_id and public._assign132_phone(cm.phone) = v_phone))
       or (i.owner_crew_id is null and i.owner_vendor_id is null and i.owner_user_id is null
            and nullif(btrim(coalesce(i.owner, '')), '') is not null
            and exists (select 1 from public.crew_members cm
                         where cm.org_id = w.org_id and cm.active and lower(btrim(cm.name)) = lower(btrim(i.owner))
                           and public._assign132_phone(cm.phone) = v_phone)));
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'changed_at', t.assign_changed_at)), '[]'::jsonb) into tk
    from public.event_tasks t
   where t.quote_id = w.quote_id and t.assignee_phone = w.phone and t.assign_changed_at is not null;
  return jsonb_build_object('runsheet', rs, 'tasks', tk);
end $function$;
CREATE OR REPLACE FUNCTION public.crew_check(p_token uuid, p_action text, p_lat numeric DEFAULT NULL::numeric, p_lng numeric DEFAULT NULL::numeric, p_accuracy numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r23-crew-0265: server time only location -> distance only (the coordinates are never stored)
declare
  w public.work_tokens; c public.crew_members; v_cfg jsonb; v_tz text; v_today date; q record; v_site record;
  v_dist integer; v_within boolean; v_acc integer; v_exp timestamptz; v_late integer; v_rec public.crew_checkins; v_days date[];
  v_grace integer; v_night boolean := false;
begin
  w := public._work_token_live(p_token);
  c := public._r23_crew_of_token(w);
  if c.id is null then raise exception 'This link is not linked to a staff member - ask the office.' using errcode = '42501'; end if;
  v_cfg := public._r25_crew_cfg(w.org_id);
  if not (v_cfg ->> 'selfCheckin')::boolean then raise exception 'Self check-in is switched off - check in with the office.' using errcode = '42501'; end if;
  if p_action not in ('in', 'out') then raise exception 'invalid action' using errcode = '22023'; end if;
  if not public._r23_on_event(w.quote_id, c.id) then raise exception 'You are not on this event.' using errcode = '42501'; end if;
  select qq.event_date, qq.status, qq.deleted_at, qq.lifecycle_stage into q from public.quotes qq where qq.id = w.quote_id;
  if q.deleted_at is not null or coalesce(q.status, '') in ('cancelled', 'lost') then
    raise exception 'This event is no longer running.' using errcode = '22023'; end if;
  v_tz := public._r23_tz(w.org_id);
  v_today := public._a198_org_today(w.org_id);
  -- location (optional): checked against the events check-in location when the studio switched it on
  if p_lat is not null or p_lng is not null then
    if p_lat is null or p_lng is null or not (p_lat between -90 and 90) or not (p_lng between -180 and 180) then
      raise exception 'invalid location' using errcode = '22023'; end if;
    v_acc := case when p_accuracy is not null and p_accuracy >= 0 and p_accuracy < 100000 then round(p_accuracy)::integer end;
  end if;
  select s2.lat, s2.lng, s2.radius_m into v_site from public.event_checkin_sites s2 where s2.quote_id = w.quote_id and s2.org_id = w.org_id;
  if v_site.lat is not null and p_lat is not null then
    v_dist := public._r23_dist_m(p_lat, p_lng, v_site.lat, v_site.lng);
    v_within := v_dist <= v_site.radius_m + least(coalesce(v_acc, 0), 200);
  end if;
  if (v_cfg ->> 'geofence')::boolean and v_site.lat is not null then
    if p_lat is null then raise exception 'Allow location on your phone to check in, or ask the office to check you in.' using errcode = '22023'; end if;
    if not v_within then
      raise exception 'You seem to be % m from the venue. Check in when you reach the venue (or ask the office).', v_dist using errcode = '22023'; end if;
  end if;

  if p_action = 'in' then
    select array_agg(distinct d) into v_days from (
      select q.event_date as d
      union select s.shift_date from public.open_shift_claims x join public.open_shifts s on s.id = x.shift_id
               where x.quote_id = w.quote_id and x.crew_id = c.id and x.status = 'approved'
      union select (t.planned_start at time zone v_tz)::date from public.event_tasks t
               where t.quote_id = w.quote_id and t.crew_id = c.id and t.status not in ('rejected', 'cancelled') and t.planned_start is not null) x
     where d is not null;
    -- r305-0481: until 06:00 the night still belongs to the evening before
    if not (v_today = any (coalesce(v_days, '{}'::date[]))) and public._r481_is_night(v_tz) and (v_today - 1) = any (coalesce(v_days, '{}'::date[])) then
      v_today := v_today - 1; v_night := true;
    end if;
    if not (v_today = any (coalesce(v_days, '{}'::date[]))) then
      raise exception 'Check-in opens on the event day.' using errcode = '22023'; end if;
    perform pg_advisory_xact_lock(hashtextextended('helm.r23.check:' || w.quote_id::text || ':' || c.id::text, 0));
    select * into v_rec from public.crew_checkins k where k.quote_id = w.quote_id and k.crew_id = c.id and k.work_day = v_today;
    if v_rec.id is not null then   -- already in today: the first time stays (never overwritten)
      return jsonb_build_object('ok', true, 'already', true, 'check_in', to_char(v_rec.check_in_at at time zone v_tz, 'HH24:MI'),
                                'check_out', to_char(v_rec.check_out_at at time zone v_tz, 'HH24:MI'));
    end if;
    v_exp := case when v_night then public._r481_night_start(w.quote_id, c.id, v_today) else public._r23_expected_start(w.quote_id, c.id, v_today) end;
    if v_exp is not null and now() < v_exp - interval '3 hours' and false then   -- r268-0453: the early wait is paused
      raise exception 'Too early - check-in opens at %.', to_char((v_exp - interval '3 hours') at time zone v_tz, 'HH24:MI') using errcode = '22023'; end if;
    v_late := case when v_exp is not null and now() > v_exp then floor(extract(epoch from (now() - v_exp)) / 60)::integer else 0 end;
    insert into public.crew_checkins (org_id, quote_id, crew_id, work_day, check_in_at, expected_start, late_min, in_distance_m, in_accuracy_m, in_within, source)
      values (w.org_id, w.quote_id, c.id, v_today, now(), v_exp, v_late, v_dist, v_acc, v_within, 'crew') returning * into v_rec;
    -- the event-day roster (command.html / closure / ledger): arrived
    update public.event_day d set status = 'arrived' where d.quote_id = w.quote_id and d.org_id = w.org_id and d.kind = 'arrival'
       and d.ref_id = c.id and d.status in ('expected', 'no_show');
    if not exists (select 1 from public.event_day d where d.quote_id = w.quote_id and d.org_id = w.org_id and d.kind = 'arrival' and d.ref_id = c.id) then
      insert into public.event_day (quote_id, org_id, kind, who, role, ref_id, status, note)
        values (w.quote_id, w.org_id, 'arrival', left(c.name, 200), left(coalesce(nullif(btrim(c.department), ''), 'Staff'), 60), c.id, 'arrived', 'self check-in') on conflict do nothing /* r254-0437 */;
    end if;
    v_grace := (v_cfg ->> 'lateGraceMin')::integer;
    if v_late > v_grace then
      perform public._r23_notify(w.quote_id, 'crew_late', jsonb_build_object('worker', c.name, 'late_min', v_late));
    end if;
    return jsonb_build_object('ok', true, 'check_in', to_char(v_rec.check_in_at at time zone v_tz, 'HH24:MI'), 'late_min', v_late,
                              'late', v_late > v_grace, 'within', v_within, 'distance_m', v_dist);
  end if;

  -- out: the latest open check-in of this event (also after midnight)
  perform pg_advisory_xact_lock(hashtextextended('helm.r23.check:' || w.quote_id::text || ':' || c.id::text, 0));
  select * into v_rec from public.crew_checkins k where k.quote_id = w.quote_id and k.crew_id = c.id and k.check_out_at is null
   order by k.check_in_at desc limit 1;
  if v_rec.id is null then raise exception 'Check in first.' using errcode = '22023'; end if;
  if now() - v_rec.check_in_at > interval '24 hours' then
    raise exception 'Your check-in is more than 24 hours old - ask the office to enter your out time.' using errcode = '22023'; end if;
  update public.crew_checkins set check_out_at = now(), out_distance_m = v_dist, out_within = v_within, updated_at = now()
   where id = v_rec.id returning * into v_rec;
  update public.event_day d set status = 'left' where d.quote_id = w.quote_id and d.org_id = w.org_id and d.kind = 'arrival'
     and d.ref_id = c.id and d.status in ('arrived', 'expected');
  return jsonb_build_object('ok', true, 'check_in', to_char(v_rec.check_in_at at time zone v_tz, 'HH24:MI'),
                            'check_out', to_char(v_rec.check_out_at at time zone v_tz, 'HH24:MI'),
                            'hours', round((extract(epoch from (v_rec.check_out_at - v_rec.check_in_at)) / 3600.0)::numeric, 2));
end $function$;
CREATE OR REPLACE FUNCTION public.crew_link_home__pre0299(p_token uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r23-crew-0265: token-scoped only the callers own rows + open shifts of the links studio
declare
  w public.work_tokens; c public.crew_members; v_cfg jsonb; v_tz text; v_today date; q record;
  v_avail jsonb := '[]'::jsonb; v_busy jsonb := '[]'::jsonb; v_shifts jsonb := '[]'::jsonb; v_ci jsonb;
  v_days date[]; v_rec public.crew_checkins; v_exp timestamptz; v_site record; v_cur text; v_day date; v_night boolean := false;
begin
  w := public._work_token_live(p_token);
  c := public._r23_crew_of_token(w);
  v_cfg := public._r25_crew_cfg(w.org_id);
  v_tz := public._r23_tz(w.org_id);
  v_today := public._a198_org_today(w.org_id);
  select coalesce(nullif(btrim(o.currency), ''), 'INR') into v_cur from public.organizations o where o.id = w.org_id;
  if c.id is null then
    return jsonb_build_object('crew', null, 'today', v_today, 'currency', coalesce(v_cur, 'INR'));
  end if;
  select qq.id, qq.event_date, qq.event_time, qq.status, qq.deleted_at into q from public.quotes qq where qq.id = w.quote_id;

  if (v_cfg ->> 'availability')::boolean then
    select coalesce(jsonb_agg(jsonb_build_object('day', a.day, 'status', a.status, 'note', a.note, 'by_office', a.source = 'office') order by a.day), '[]'::jsonb)
      into v_avail from public.crew_availability a
     where a.crew_id = c.id and a.org_id = w.org_id and a.day between v_today and v_today + 120 and a.status = 'unavailable';
    -- days they already work (dates only - never other events names)
    select coalesce(jsonb_agg(distinct d order by d), '[]'::jsonb) into v_busy from (
      select coalesce((t.planned_start at time zone v_tz)::date, qq.event_date) as d
        from public.event_tasks t join public.quotes qq on qq.id = t.quote_id and qq.org_id = w.org_id and qq.deleted_at is null
       where t.org_id = w.org_id and t.crew_id = c.id and t.status not in ('rejected', 'cancelled')
         and coalesce(qq.status, '') not in ('cancelled', 'lost')) x
     where d between v_today and v_today + 120;
  end if;

  if (v_cfg ->> 'openShifts')::boolean then
    select coalesce(jsonb_agg(z.j order by z.shift_date, z.start_time nulls first, z.id), '[]'::jsonb) into v_shifts from (
      select s.id, s.shift_date, s.start_time, jsonb_build_object(
          'id', s.id, 'title', s.title, 'event_title', coalesce(nullif(btrim(qq.title), ''), qq.code), 'event_code', qq.code,
          'venue', nullif(btrim(coalesce(ep.venue_name, '')), ''),
          'date', s.shift_date, 'start', to_char(s.start_time, 'HH24:MI'), 'end', to_char(s.end_time, 'HH24:MI'),
          'wage', s.wage, 'basis', s.wage_basis, 'needed', s.needed, 'mode', s.claim_mode, 'note', s.note,
          'filled', (select count(*) from public.open_shift_claims x where x.shift_id = s.id and x.status = 'approved'),
          'my_status', (select x.status from public.open_shift_claims x where x.shift_id = s.id and x.crew_id = c.id),
          'my_reason', (select x.decline_reason from public.open_shift_claims x where x.shift_id = s.id and x.crew_id = c.id),
          'status', s.status,
          -- their own live link for that event once they are on the shift (to open its tasks / check in)
          'my_link', case when s.quote_id <> w.quote_id and exists (select 1 from public.open_shift_claims x where x.shift_id = s.id and x.crew_id = c.id and x.status = 'approved')
                          then (select wt.token from public.work_tokens wt where wt.quote_id = s.quote_id and wt.org_id = w.org_id
                                   and public.helm_norm_phone(wt.phone) = public.helm_norm_phone(c.phone) and wt.revoked_at is null
                                   and (wt.expires_at is null or wt.expires_at > now()) order by wt.created_at desc limit 1) end,
          'unavailable', exists (select 1 from public.crew_availability a where a.crew_id = c.id and a.day = s.shift_date and a.status = 'unavailable'),
          'on_event', public._r23_on_event(s.quote_id, c.id)) as j
        from public.open_shifts s
        join public.quotes qq on qq.id = s.quote_id and qq.org_id = w.org_id and qq.deleted_at is null
        left join public.event_plan ep on ep.quote_id = qq.id and ep.org_id = w.org_id
       where s.org_id = w.org_id and s.shift_date between v_today and v_today + 60
         and coalesce(qq.status, '') not in ('cancelled', 'lost') and coalesce(qq.lifecycle_stage, '') not in ('closed', 'cancelled', 'archived')
         and (s.department is null or lower(btrim(s.department)) = lower(btrim(coalesce(c.department, ''))))
         and (s.status = 'open' or exists (select 1 from public.open_shift_claims x where x.shift_id = s.id and x.crew_id = c.id))
       order by s.shift_date, s.start_time nulls first, s.id limit 30) z;
  end if;

  if (v_cfg ->> 'selfCheckin')::boolean and public._r23_on_event(w.quote_id, c.id) then
    select array_agg(distinct d) into v_days from (
      select q.event_date as d
      union select s.shift_date from public.open_shift_claims x join public.open_shifts s on s.id = x.shift_id
               where x.quote_id = w.quote_id and x.crew_id = c.id and x.status = 'approved'
      union select (t.planned_start at time zone v_tz)::date from public.event_tasks t
               where t.quote_id = w.quote_id and t.crew_id = c.id and t.status not in ('rejected', 'cancelled') and t.planned_start is not null) x
     where d is not null;
    -- r305-0481: until 06:00 the night still belongs to the evening before
    v_day := v_today;
    if not (v_today = any (coalesce(v_days, '{}'::date[]))) and public._r481_is_night(v_tz) and (v_today - 1) = any (coalesce(v_days, '{}'::date[])) then
      v_day := v_today - 1; v_night := true;
    end if;
    select * into v_rec from public.crew_checkins k where k.quote_id = w.quote_id and k.crew_id = c.id
     order by (k.work_day = v_day) desc, (k.check_out_at is null) desc, k.check_in_at desc limit 1;   -- r305-0481: the record of this work day first
    if v_rec.id is not null and v_rec.work_day < v_day and v_rec.check_out_at is not null then v_rec := null; end if;
    v_exp := case when v_night then public._r481_night_start(w.quote_id, c.id, v_day) else public._r23_expected_start(w.quote_id, c.id, v_day) end;
    select s2.lat, s2.lng, s2.radius_m into v_site from public.event_checkin_sites s2 where s2.quote_id = w.quote_id and s2.org_id = w.org_id;
    v_ci := jsonb_build_object(
      'today_ok', v_day = any (coalesce(v_days, '{}'::date[])), 'day', v_day,
      'check_in_hours', case when v_rec.check_in_at is not null then round((extract(epoch from (now() - v_rec.check_in_at)) / 3600.0)::numeric, 1) end,
      'days', to_jsonb(coalesce(v_days, '{}'::date[])),
      'event_live', q.deleted_at is null and coalesce(q.status, '') not in ('cancelled', 'lost'),
      'expected_start', to_char(v_exp at time zone v_tz, 'HH24:MI'),
      'opens_ts', case when v_exp is not null then to_char((v_exp - interval '3 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') end,
      'now_ts', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), /* r257-0443 */
      'opens_at', case when v_exp is not null then to_char((v_exp - interval '3 hours') at time zone v_tz, 'HH24:MI') end,
      'check_in', to_char(v_rec.check_in_at at time zone v_tz, 'HH24:MI'), 'check_out', to_char(v_rec.check_out_at at time zone v_tz, 'HH24:MI'),
      'work_day', v_rec.work_day, 'late_min', v_rec.late_min,
      'needs_location', (v_cfg ->> 'geofence')::boolean and v_site.lat is not null,
      'site_known', v_site.lat is not null);
  end if;

  return jsonb_build_object(
    'crew', jsonb_build_object('name', c.name, 'department', c.department),
    'today', v_today, 'currency', coalesce(v_cur, 'INR'),
    'settings', jsonb_build_object('availability', v_cfg -> 'availability', 'openShifts', v_cfg -> 'openShifts', 'selfCheckin', v_cfg -> 'selfCheckin'),
    'availability', v_avail, 'busy', v_busy, 'shifts', v_shifts, 'checkin', v_ci);
end $function$;
CREATE OR REPLACE FUNCTION public.live_events_today(p_hours integer DEFAULT 24)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r174-0365
declare
  v_org uuid := public.current_org_id();
  v_role text;
  v_tz text;
  v_now timestamptz := now();
  v_today date;
  v_h integer := least(greatest(coalesce(p_hours, 24), 1), 72);
  v_until timestamptz;
  v_events jsonb;
  v_night boolean;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  select lower(coalesce(pr.role, '')) into v_role from public.profiles pr where pr.id = auth.uid() and pr.org_id = v_org;
  if coalesce(v_role, '') in ('crew', 'worker')
     or not (public.has_area('staff', 'view') or public.has_area('calendar', 'view') or public.has_area('quotes', 'view')) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  v_tz := coalesce(nullif(public._r23_tz(v_org), ''), 'Asia/Kolkata');
  v_today := public._a198_org_today(v_org);
  v_night := public._r481_is_night(v_tz);   -- r305-0481: until 06:00 last evening is still running
  v_until := v_now + make_interval(hours => v_h);

  with ev as (
    select q.id, q.code, q.title, q.event_date, q.event_time, q.status, ep.venue_name
      from public.quotes q
      left join public.event_plan ep on ep.quote_id = q.id and ep.org_id = v_org
     where q.org_id = v_org and q.deleted_at is null
       and coalesce(q.status, '') not in ('cancelled', 'lost')
       and coalesce(q.lifecycle_stage, '') not in ('closed', 'cancelled', 'archived')
       and ( q.event_date between v_today and (v_until at time zone v_tz)::date
             or (v_night and q.event_date = v_today - 1 and coalesce(public._r23_parse_time(q.event_time), time '12:00') >= time '12:00')
             or exists (select 1 from public.event_tasks t2
                         where t2.quote_id = q.id and t2.org_id = v_org
                           and coalesce(t2.status, '') not in ('cancelled', 'rejected', 'completed')
                           and t2.planned_start between v_now - interval '12 hours' and v_until) )
  ), tk as (
    select t.quote_id, t.id, t.title, t.category, t.status, t.crew_id, coalesce(cm.name, t.assignee_name) as who,
           t.planned_start, t.responded_at, t.started_at, t.completed_at,
           (t.status in ('assigned', 'accepted') and t.planned_start is not null and t.planned_start < v_now) as late
      from public.event_tasks t
      join ev on ev.id = t.quote_id
      left join public.crew_members cm on cm.id = t.crew_id and cm.org_id = v_org
     where t.org_id = v_org and coalesce(t.status, '') <> 'cancelled'
  ), act as (
    select x.quote_id, x.at, x.kind, x.who, x.title,
           row_number() over (partition by x.quote_id order by x.at desc) as rn
      from (
        select quote_id, completed_at as at, 'completed' as kind, who, title from tk where completed_at is not null
        union all select quote_id, started_at, 'started', who, title from tk where started_at is not null
        union all select quote_id, responded_at, case when status = 'rejected' then 'rejected' else 'accepted' end, who, title
                    from tk where responded_at is not null
      ) x
  )
  select coalesce(jsonb_agg(e.j order by e.first_at nulls last, e.event_date, e.code), '[]'::jsonb) into v_events
    from (
      select ev.event_date, ev.code,
             (select min(planned_start) from tk where tk.quote_id = ev.id) as first_at,
             jsonb_build_object(
               'quote_id', ev.id, 'code', ev.code, 'title', ev.title, 'event_date', ev.event_date, 'event_time', ev.event_time,
               'status', ev.status, 'venue', ev.venue_name,
               'is_today', ev.event_date = v_today or (v_night and ev.event_date = v_today - 1
                              and coalesce(public._r23_parse_time(ev.event_time), time '12:00') >= time '12:00'),
               'total', (select count(*) from tk where tk.quote_id = ev.id),
               'unassigned', (select count(*) from tk where tk.quote_id = ev.id and (tk.status = 'unassigned' or tk.crew_id is null and tk.who is null)),
               'waiting', (select count(*) from tk where tk.quote_id = ev.id and tk.status = 'assigned'),
               'accepted', (select count(*) from tk where tk.quote_id = ev.id and tk.status = 'accepted'),
               'started', (select count(*) from tk where tk.quote_id = ev.id and tk.status = 'in_progress'),
               'done', (select count(*) from tk where tk.quote_id = ev.id and tk.status = 'completed'),
               'rejected', (select count(*) from tk where tk.quote_id = ev.id and tk.status = 'rejected'),
               'late', (select count(*) from tk where tk.quote_id = ev.id and tk.late),
               'staff', (select count(distinct tk.crew_id) from tk where tk.quote_id = ev.id and tk.crew_id is not null),
               'staff_confirmed', (select count(distinct tk.crew_id) from tk where tk.quote_id = ev.id and tk.crew_id is not null
                                     and tk.status in ('accepted', 'in_progress', 'completed')),
               'checked_in', (select count(distinct c.crew_id) from public.crew_checkins c
                               where c.quote_id = ev.id and c.org_id = v_org and (c.work_day = v_today or (v_night and ev.event_date = v_today - 1 and c.work_day = ev.event_date))),
               'first_start', (select min(planned_start) from tk where tk.quote_id = ev.id),
               'next_start', (select min(planned_start) from tk where tk.quote_id = ev.id and tk.planned_start >= v_now
                                and tk.status in ('assigned', 'accepted')),
               'last', (select jsonb_build_object('at', a.at, 'kind', a.kind, 'who', a.who, 'title', a.title)
                          from act a where a.quote_id = ev.id and a.rn = 1),
               'late_tasks', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'title', l.title, 'who', l.who, 'category', l.category,
                                                                          'status', l.status, 'planned_start', l.planned_start)
                                                       order by l.planned_start)
                                         from (select * from tk where tk.quote_id = ev.id and tk.late order by tk.planned_start limit 6) l), '[]'::jsonb)
             ) as j
        from ev
       order by 3 nulls last, ev.event_date, ev.code
       limit 30
    ) e;

  return jsonb_build_object('now', v_now, 'today', v_today, 'tz', v_tz, 'hours', v_h, 'events', coalesce(v_events, '[]'::jsonb));
end $function$;
CREATE OR REPLACE FUNCTION public.crew_claim_shift(p_token uuid, p_shift uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r23-crew-0265: the row lock on the shift serializes claims - never more people than needed
declare
  w public.work_tokens; c public.crew_members; s public.open_shifts; v_cfg jsonb; n int; v_today date;
  v_prev record; v_claim uuid; v_status text; ev public.work_tokens; q record; v_clash jsonb;
begin
  w := public._work_token_live(p_token);
  c := public._r23_crew_of_token(w);
  if c.id is null then raise exception 'This link is not linked to a staff member - ask the office.' using errcode = '42501'; end if;
  v_cfg := public._r25_crew_cfg(w.org_id);
  if not (v_cfg ->> 'openShifts')::boolean then raise exception 'Open shifts are switched off for this studio.' using errcode = '42501'; end if;
  select * into s from public.open_shifts where id = p_shift and org_id = w.org_id for update;
  if s.id is null then raise exception 'shift not found' using errcode = 'P0002'; end if;
  select qq.deleted_at, qq.status, qq.lifecycle_stage into q from public.quotes qq where qq.id = s.quote_id and qq.org_id = w.org_id;
  if q.deleted_at is not null or coalesce(q.status, '') in ('cancelled', 'lost') or coalesce(q.lifecycle_stage, '') in ('closed', 'cancelled', 'archived') then
    raise exception 'This event is no longer running.' using errcode = '22023'; end if;
  v_today := public._a198_org_today(w.org_id);
  if s.status <> 'open' then raise exception '%', case s.status when 'filled' then 'This shift is already full.' else 'This shift is closed.' end using errcode = '22023'; end if;
  if s.shift_date < v_today then raise exception 'This shift is in the past.' using errcode = '22023'; end if;
  if s.department is not null and lower(btrim(s.department)) <> lower(btrim(coalesce(c.department, ''))) then
    raise exception 'This shift is for the % team.', s.department using errcode = '42501'; end if;
  if exists (select 1 from public.crew_availability a where a.crew_id = c.id and a.day = s.shift_date and a.status = 'unavailable') then
    raise exception 'You marked yourself unavailable on that day - change it first.' using errcode = '22023'; end if;
  select count(*) into n from public.open_shift_claims x where x.crew_id = c.id and x.claimed_at > now() - interval '1 hour';
  if n >= 20 then raise exception 'Too many claims - try again in an hour.' using errcode = '54000'; end if;
  select * into v_prev from public.open_shift_claims x where x.shift_id = s.id and x.crew_id = c.id;
  if v_prev.id is not null and v_prev.status in ('pending', 'approved') then
    return jsonb_build_object('ok', true, 'status', v_prev.status, 'already', true);
  end if;
  if v_prev.id is not null and v_prev.status = 'declined' then
    raise exception 'The office has not given you this shift.' using errcode = '42501'; end if;
  select count(*) into n from public.open_shift_claims x where x.shift_id = s.id and x.status = 'approved';
  if n >= s.needed then raise exception 'This shift is already full.' using errcode = '22023'; end if;
  -- r305-0481: one claim of a person at a time, and a shift that overlaps their other work waits for the office
  perform pg_advisory_xact_lock(hashtextextended('helm.r481.claim:' || c.id::text, 0));
  v_clash := public._r481_shift_clash(s.id, c.id);
  v_status := case when s.claim_mode = 'first_come' and v_clash is null then 'approved' else 'pending' end;
  if v_prev.id is not null then   -- they withdrew earlier and claim again: the same row (never a second one)
    update public.open_shift_claims set status = v_status, claimed_at = now(), decided_at = case when v_status = 'approved' then now() end,
           decided_by = null, decline_reason = null, task_id = null where id = v_prev.id returning id into v_claim;
  else
    insert into public.open_shift_claims (org_id, shift_id, quote_id, crew_id, status, decided_at)
      values (w.org_id, s.id, s.quote_id, c.id, v_status, case when v_status = 'approved' then now() end) returning id into v_claim;
  end if;
  if v_status = 'approved' then
    perform public._r23_claim_task(v_claim);
    perform public._r23_shift_fill_check(s.id);
    perform public._r23_notify(s.quote_id, 'shift_claimed', jsonb_build_object('worker', c.name, 'shift', s.title));
  else
    perform public._r23_notify(s.quote_id, 'shift_claim_pending', jsonb_build_object('worker', c.name, 'shift', s.title));
  end if;
  ev := public._r23_ensure_token(s.quote_id, c);
  return jsonb_build_object('ok', true, 'status', v_status, 'event_token', ev.token,
    'clash', case when v_clash is not null then jsonb_build_object('start', v_clash ->> 'start', 'end', v_clash ->> 'end') end);
end $function$;
CREATE OR REPLACE FUNCTION public.open_shifts_for_event(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r23-crew-0265: wages shown to people who can edit Staff (they post them)
declare v_org uuid := public.current_org_id(); v_wage boolean;
begin
  if auth.uid() is null or v_org is null or not public.has_area('staff', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.quotes q where q.id = p_quote and q.org_id = v_org) then raise exception 'no such event' using errcode = 'P0002'; end if;
  v_wage := public.has_area('staff', 'edit');
  return jsonb_build_object('can_edit', public.has_area('staff', 'edit'), 'settings', public._r25_crew_cfg(v_org),
    'shifts', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'title', s.title, 'department', s.department, 'date', s.shift_date,
        'start', to_char(s.start_time, 'HH24:MI'), 'end', to_char(s.end_time, 'HH24:MI'),
        'wage', case when v_wage then s.wage end, 'basis', s.wage_basis, 'needed', s.needed, 'mode', s.claim_mode,
        'category', s.task_category, 'note', s.note, 'status', s.status, 'notified', s.notified, 'created_at', s.created_at,
        'claims', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'crew_id', c.crew_id, 'name', cm.name, 'department', cm.department,
                              'status', c.status, 'claimed_at', c.claimed_at, 'decided_at', c.decided_at, 'reason', c.decline_reason,
                              'task_id', c.task_id,
                              'clash', case when c.status = 'pending' then public._r481_shift_clash(s.id, c.crew_id) end /* r305-0481 */) order by c.claimed_at)
                             from public.open_shift_claims c join public.crew_members cm on cm.id = c.crew_id
                            where c.shift_id = s.id), '[]'::jsonb)) order by s.shift_date, s.start_time nulls first, s.created_at)
       from public.open_shifts s where s.quote_id = p_quote and s.org_id = v_org), '[]'::jsonb));
end $function$;
CREATE OR REPLACE FUNCTION public.runsheet_reminders_tick__pre0432()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET lock_timeout TO '10s'
AS $function$
declare r record; i public.run_sheet_items; c jsonb; t jsonb; v_at timestamptz; v_fire timestamptz; v_off integer; v_offs integer[];
  v_key text; v_id uuid; v_txt text; v_trial boolean; v_conv uuid; v_phone text; v_tok uuid; v_link text; v_n integer := 0; v_skip integer := 0; v_off_name text;
begin
  -- r24-automation-0269: service role / pg_cron only
  for r in
    select ri.id as item_id, q.id as quote_id, q.org_id, q.event_date, q.event_time, coalesce(nullif(btrim(q.title), ''), q.code) as ev
      from public.run_sheet_items ri
      join public.quotes q on q.id = ri.quote_id and q.org_id = ri.org_id
      join public.organizations o on o.id = q.org_id
      left join public.automation_settings s on s.org_id = q.org_id
     where coalesce(s.runsheet_enabled, true)
       and ri.start_time is not null
       and q.event_date between current_date - 1 and current_date + 2
       and q.deleted_at is null and coalesce(q.status, '') <> 'cancelled' and coalesce(q.lifecycle_stage, '') <> 'closed'
       and not coalesce(q.is_demo, false) and not coalesce(o.is_sample_master, false)
  loop
    begin
      select * into i from public.run_sheet_items x where x.id = r.item_id;
      if not public._r24_item_on(i) then continue; end if;
      v_at := public._r24_item_at(r.event_date + public._r481_next_day(r.event_time, i.start_time), i.start_time, r.org_id);
      if v_at is null or v_at < now() - interval '3 hours' or v_at > now() + interval '1465 minutes' then continue; end if;
      if coalesce(public._trial_locked(r.org_id), false) then continue; end if;
      c := public._r24_cfg(r.org_id);
      v_offs := coalesce(i.remind_offsets, array(select jsonb_array_elements_text(c -> 'runsheet_offsets')::int));
      foreach v_off in array coalesce(v_offs, '{}'::integer[]) loop
        v_fire := v_at - make_interval(mins => v_off);
        if now() < v_fire or now() >= v_fire + interval '20 minutes' then continue; end if;
        t := public._r24_target(i, r.org_id);
        v_txt := public._r24_text(i.title, i.start_time, i.location, v_off, r.ev);
        v_trial := coalesce(public._tb179_no_send(r.org_id), false);
        -- r305-0481: the owner was deactivated: the event manager (or an admin) is told in the bell instead
        v_off_name := null;
        if t is not null and (coalesce(public._r283_is_off((t ->> 'user_id')::uuid, r.org_id), false)
             or coalesce(public._r440_crew_off(r.org_id, (t ->> 'crew_id')::uuid), false)) then
          v_off_name := coalesce(nullif(btrim(t ->> 'name'), ''), 'the owner'); t := null;
        end if;
        v_key := 'rs:' || i.id || ':' || floor(extract(epoch from v_at))::bigint || ':' || v_off || ':';
        -- a) the bell, for a person with a Helm login
        if t is not null and (t ->> 'user_id') is not null then
          v_id := null;
          insert into public.runsheet_reminder_sends(org_id, quote_id, item_id, offset_min, channel, recipient, dedupe_key, status, sent_at)
            values (r.org_id, r.quote_id, i.id, v_off, 'bell', t ->> 'user_id', v_key || 'bell', 'sent', now())
            on conflict (dedupe_key) do nothing returning id into v_id;
          if v_id is not null then
            insert into public.notifications(quote_id, channel, kind, status, detail, org_id)
              values (r.quote_id, 'in_app', 'event_reminder', 'simulated',
                      jsonb_build_object('label', left(v_txt || ' - ' || coalesce(t ->> 'name', 'owner'), 500), 'via', 'comms', 'source', '0269',
                                         'runsheet_item', i.id, 'notify', jsonb_build_array(t ->> 'user_id')), r.org_id);
            v_n := v_n + 1;
          end if;
        end if;
        if v_off_name is not null then
          v_id := null;
          insert into public.runsheet_reminder_sends(org_id, quote_id, item_id, offset_min, channel, recipient, dedupe_key, status, sent_at)
            values (r.org_id, r.quote_id, i.id, v_off, 'bell', 'manager', v_key || 'bell', 'sent', now())
            on conflict (dedupe_key) do nothing returning id into v_id;
          if v_id is not null then
            insert into public.notifications(quote_id, channel, kind, status, detail, org_id)
              values (r.quote_id, 'in_app', 'event_reminder', 'simulated',
                      jsonb_build_object('label', left(v_txt || ' - ' || v_off_name || ' is switched off in Helm, please give this to someone else', 500),
                                         'via', 'comms', 'source', '0481', 'runsheet_item', i.id, 'notify', public._r434_manager(r.org_id, r.quote_id)), r.org_id);
            v_n := v_n + 1;
          end if;
        end if;
        -- b) the e-mail (queued for comms-dispatch trials never)
        if t is not null and public._dl241_email_ok(t ->> 'email') then
          v_id := null;
          insert into public.runsheet_reminder_sends(org_id, quote_id, item_id, offset_min, channel, recipient, dedupe_key)
            values (r.org_id, r.quote_id, i.id, v_off, 'email', t ->> 'email', v_key || 'email')
            on conflict (dedupe_key) do nothing returning id into v_id;
          if v_id is not null then
            if v_trial or not (c ->> 'runsheet_email')::boolean then
              update public.runsheet_reminder_sends set status = 'skipped', sent_at = now(),
                     reason = case when v_trial then 'free_trial' else 'email_off' end where id = v_id;
              v_skip := v_skip + 1;
            else v_n := v_n + 1; end if;
          end if;
        end if;
        -- c) WhatsApp for a staff member / vendor: into the 0132 queue (sent only when the studios WhatsApp is on)
        v_phone := case when t is not null and (t ->> 'kind') in ('staff', 'vendor') then public._assign132_phone(t ->> 'phone') end;
        if v_phone is not null then
          v_id := null;
          insert into public.runsheet_reminder_sends(org_id, quote_id, item_id, offset_min, channel, recipient, dedupe_key)
            values (r.org_id, r.quote_id, i.id, v_off, 'whatsapp', v_phone, v_key || 'whatsapp')
            on conflict (dedupe_key) do nothing returning id into v_id;
          if v_id is not null then
            if v_trial or not (c ->> 'runsheet_whatsapp')::boolean then
              update public.runsheet_reminder_sends set status = 'skipped', sent_at = now(),
                     reason = case when v_trial then 'free_trial' else 'whatsapp_off' end where id = v_id;
              v_skip := v_skip + 1;
            else
              v_tok := null;
              if (t ->> 'kind') = 'staff' then
                select wt.token into v_tok from public.work_tokens wt
                 where wt.quote_id = r.quote_id and wt.org_id = r.org_id and public._assign132_phone(wt.phone) = v_phone
                   and wt.revoked_at is null and (wt.expires_at is null or wt.expires_at > now())
                 order by wt.created_at desc limit 1;
              end if;
              v_link := case when v_tok is not null then 'work.html?token=' || v_tok::text end;
              insert into public.assign_notify_outbox(org_id, quote_id, item_kind, item_id, phone, name, body, link_path, updated_at)
                values (r.org_id, r.quote_id, 'runsheet', i.id, v_phone, left(t ->> 'name', 120),
                        left('Hi ' || coalesce(nullif(btrim(t ->> 'name'), ''), 'there') || ', reminder from '
                             || coalesce((select o.name from public.organizations o where o.id = r.org_id), 'your studio') || ': ' || v_txt || '.'
                             || case when v_link is not null then ' Open your link:' else '' end, 880),
                        v_link, now() - interval '2 minutes');
              update public.runsheet_reminder_sends set status = 'queued', reason = 'whatsapp_queue' where id = v_id;
              v_n := v_n + 1;
            end if;
          end if;
        end if;
        -- d) the events team chat group, when the line asks for it
        if i.remind_group then
          v_id := null;
          insert into public.runsheet_reminder_sends(org_id, quote_id, item_id, offset_min, channel, recipient, dedupe_key, status, sent_at)
            values (r.org_id, r.quote_id, i.id, v_off, 'chat', null, v_key || 'chat', 'sent', now())
            on conflict (dedupe_key) do nothing returning id into v_id;
          if v_id is not null then
            select x.id into v_conv from public.chat_conversations x where x.quote_id = r.quote_id and x.org_id = r.org_id and x.kind = 'group'
             order by x.created_at limit 1;
            if v_conv is null then
              update public.runsheet_reminder_sends set status = 'skipped', reason = 'no_group' where id = v_id;
            else
              insert into public.chat_messages(conversation_id, org_id, sender_id, kind, body, meta)
                values (v_conv, r.org_id, null, 'system', left(chr(9200) || ' ' || v_txt || coalesce(' - @' || (t ->> 'name'), ''), 600),
                        case when t is not null and (t ->> 'user_id') is not null
                             and exists (select 1 from public.chat_members m where m.conversation_id = v_conv and m.user_id = (t ->> 'user_id')::uuid)
                             then jsonb_build_object('mentions', jsonb_build_array(t ->> 'user_id'), 'runsheet_item', i.id)
                             else jsonb_build_object('runsheet_item', i.id) end);
              begin update public.chat_conversations set last_message_at = now() where id = v_conv; exception when others then null; end;
              v_n := v_n + 1;
            end if;
          end if;
        end if;
      end loop;
    exception when others then raise warning 'r24-0269: tick skipped one run-sheet line (%)', sqlstate;
    end;
  end loop;
  return jsonb_build_object('done', v_n, 'skipped', v_skip);
end $function$;
CREATE OR REPLACE FUNCTION public.runsheet_reminder_targets(p_quote uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id(); c jsonb; q record; i public.run_sheet_items; t jsonb; v_out jsonb := '[]'::jsonb;
  v_ways text[]; v_offs integer[]; v_trial boolean; v_off boolean;
begin
  if auth.uid() is null or v_org is null or not public.has_area('runsheet', 'view') then raise exception 'not authorized' using errcode = '42501'; end if;
  select x.id, x.event_date, x.is_demo into q from public.quotes x where x.id = p_quote and x.org_id = v_org;
  if q.id is null then raise exception 'not authorized' using errcode = '42501'; end if;
  c := public._r24_cfg(v_org);
  v_trial := coalesce(public._tb179_no_send(v_org), false);
  for i in select * from public.run_sheet_items r where r.quote_id = p_quote and r.org_id = v_org order by r.start_time nulls last, r.seq loop
    t := public._r24_target(i, v_org);
    v_offs := coalesce(i.remind_offsets, array(select jsonb_array_elements_text(c -> 'runsheet_offsets')::int));
    v_ways := '{}';
    -- r305-0481: the owner was deactivated: the event manager gets the bell
    v_off := t is not null and (coalesce(public._r283_is_off((t ->> 'user_id')::uuid, v_org), false) or coalesce(public._r440_crew_off(v_org, (t ->> 'crew_id')::uuid), false));
    if v_off then v_ways := array['bell'];
    elsif t is not null then
      if (t ->> 'user_id') is not null then v_ways := v_ways || 'bell'::text; end if;
      if not v_trial and (c ->> 'runsheet_email')::boolean and public._dl241_email_ok(t ->> 'email') then v_ways := v_ways || 'email'::text; end if;
      if not v_trial and (c ->> 'runsheet_whatsapp')::boolean and (t ->> 'kind') in ('staff', 'vendor')
         and public._assign132_phone(t ->> 'phone') is not null then v_ways := v_ways || 'whatsapp'::text; end if;
    end if;
    if i.remind_group then v_ways := v_ways || 'group'::text; end if;
    v_out := v_out || jsonb_build_array(jsonb_build_object('id', i.id,
      'on', (c ->> 'runsheet_enabled')::boolean and public._r24_item_on(i) and not q.is_demo,
      'item_on', public._r24_item_on(i), 'custom', i.remind_offsets is not null,
      'offsets', to_jsonb(v_offs), 'name', t ->> 'name', 'kind', t ->> 'kind', 'ways', to_jsonb(v_ways), 'owner_off', v_off,
      'group', i.remind_group, 'needs_time', i.start_time is null or q.event_date is null));
  end loop;
  return jsonb_build_object('enabled', (c ->> 'runsheet_enabled')::boolean, 'offsets', c -> 'runsheet_offsets', 'sample', q.is_demo,
    'trial_no_send', v_trial, 'items', v_out);
end $function$;
CREATE OR REPLACE FUNCTION public.runsheet_team_options()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not public.has_area('runsheet', 'edit') then raise exception 'not authorized' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', coalesce(nullif(btrim(p.full_name), ''), split_part(p.email, '@', 1)),
                     'role', p.role) order by lower(coalesce(nullif(btrim(p.full_name), ''), p.email)))
                     from public.profiles p where p.org_id = v_org and coalesce(p.role, '') not in ('', 'client')
                       and not coalesce(public._r283_is_off(p.id, v_org), false) /* r305-0481 */), '[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.team_member_open_work(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r33-0283
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not public.is_admin() then raise exception 'not authorized' using errcode = '42501'; end if;
  if not exists (select 1 from public.profiles p where p.id = p_user and p.org_id = v_org) then
    raise exception 'no such user' using errcode = 'P0002'; end if;
  return jsonb_build_object(
    'tasks', coalesce((select jsonb_agg(x order by x ->> 'code', x ->> 'title') from (
        select jsonb_build_object('id', t.id, 'title', t.title, 'status', t.status, 'quote_id', t.quote_id, 'code', q.code, 'event', q.title) x
          from public.event_tasks t join public.crew_members c on c.id = t.crew_id and c.org_id = v_org
          join public.quotes q on q.id = t.quote_id and q.org_id = v_org
         where t.org_id = v_org and c.profile_id = p_user and t.status in ('assigned', 'accepted', 'in_progress')
         limit 100) z), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(x order by x ->> 'code') from (
        select jsonb_build_object('quote_id', q.id, 'code', q.code, 'event', q.title, 'status', q.status) x
          from public.quotes q
         where q.org_id = v_org and q.manager_id = p_user and q.deleted_at is null
           and coalesce(q.status, '') not in ('cancelled', 'lost', 'declined', 'archived')
           and not exists (select 1 from public.event_closure e where e.quote_id = q.id and e.closed_at is not null)
         limit 100) z), '[]'::jsonb),
    'leads', coalesce((select jsonb_agg(x order by x ->> 'name') from (
        select jsonb_build_object('id', l.id, 'name', coalesce(l.name, ''), 'status', l.status) x
          from public.leads l
         where l.org_id = v_org and l.owner = p_user and coalesce(l.status, '') not in ('won', 'lost')
         limit 100) z), '[]'::jsonb),
    -- r305-0481: run-sheet lines of coming events that still name them
    'runsheet', coalesce((select jsonb_agg(x order by x ->> 'code', x ->> 'title') from (
        select jsonb_build_object('id', i.id, 'title', i.title, 'quote_id', q.id, 'code', q.code, 'event', q.title) x
          from public.run_sheet_items i join public.quotes q on q.id = i.quote_id and q.org_id = v_org and q.deleted_at is null
         where i.org_id = v_org and coalesce(q.status, '') not in ('cancelled', 'lost') and q.event_date >= public._a198_org_today(v_org)
           and (i.owner_user_id = p_user
                or i.owner_crew_id in (select c.id from public.crew_members c where c.org_id = v_org and c.profile_id = p_user))
         limit 100) z), '[]'::jsonb));
end $function$;
CREATE OR REPLACE FUNCTION public._r397_auto(p_quote uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r227-0397 (the same rule as HelmTaskStatus.opsMode on the pages)
declare q record; v_tz text; v_day0 timestamptz; v_day1 timestamptz; v_first timestamptz; t time;
begin
  select qq.org_id, qq.status, qq.lifecycle_stage, qq.event_date, qq.event_time into q from public.quotes qq where qq.id = p_quote;
  if q.org_id is null or coalesce(q.status, '') <> 'confirmed' then return false; end if;
  if coalesce(q.lifecycle_stage, '') in ('event_day', 'settlement', 'closed') then return true; end if;
  if q.event_date is null then return false; end if;
  v_tz := public._r23_tz(q.org_id);
  v_day0 := (q.event_date::timestamp) at time zone v_tz;
  v_day1 := ((q.event_date + 1)::timestamp) at time zone v_tz;
  begin t := public._r23_parse_time(q.event_time); exception when others then t := null; end;
  v_first := least(
    (select min((q.event_date + public._r481_next_day(q.event_time, r.start_time) + r.start_time) at time zone v_tz) /* r305-0481 */ from public.run_sheet_items r where r.quote_id = p_quote and r.start_time is not null),
    (select min(k.planned_start) from public.event_tasks k where k.quote_id = p_quote and k.status <> 'cancelled'
        and k.planned_start >= v_day0 and k.planned_start < v_day1),
    case when t is not null then (q.event_date + t) at time zone v_tz end);
  return now() >= coalesce(v_first - interval '1 hour', v_day0);
end $function$;
CREATE OR REPLACE FUNCTION public._r441_auto_at(p_quote uuid)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r256-0441: 1 hour before the first thing on the event day, else midnight (studio clock) - null = not confirmed / no date
declare q record; v_tz text; v_day0 timestamptz; v_day1 timestamptz; v_first timestamptz; t time;
begin
  select qq.org_id, qq.status, qq.event_date, qq.event_time into q from public.quotes qq where qq.id = p_quote;
  if q.org_id is null or coalesce(q.status, '') <> 'confirmed' or q.event_date is null then return null; end if;
  v_tz := public._r23_tz(q.org_id);
  v_day0 := (q.event_date::timestamp) at time zone v_tz;
  v_day1 := ((q.event_date + 1)::timestamp) at time zone v_tz;
  begin t := public._r23_parse_time(q.event_time); exception when others then t := null; end;
  v_first := least(
    (select min((q.event_date + public._r481_next_day(q.event_time, r.start_time) + r.start_time) at time zone v_tz) /* r305-0481 */ from public.run_sheet_items r where r.quote_id = p_quote and r.start_time is not null),
    (select min(k.planned_start) from public.event_tasks k where k.quote_id = p_quote and k.status <> 'cancelled'
        and k.planned_start >= v_day0 and k.planned_start < v_day1),
    case when t is not null then (q.event_date + t) at time zone v_tz end);
  return coalesce(v_first - interval '1 hour', v_day0);
end $function$;
CREATE OR REPLACE FUNCTION public._r363_tg_event_changed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r172-0363: never makes the save fail
declare v_lines text[] := '{}'; v_cancel boolean := false; v_ov text; v_nv text;
        v_was_off boolean := old.deleted_at is not null or coalesce(old.status, '') = 'cancelled';
        v_is_off boolean := new.deleted_at is not null or coalesce(new.status, '') = 'cancelled';
begin
  begin
    if auth.uid() is null or coalesce(new.is_demo, false) then return null; end if;
    -- r305-0481: each person hears about a cancellation or a restore only when it changes what they were last told
    if v_was_off is distinct from v_is_off then
      perform public._r481_event_flip(new.org_id, new.id, v_is_off);
    end if;
    if (new.status = 'cancelled' and coalesce(old.status, '') <> 'cancelled') or (new.deleted_at is not null and old.deleted_at is null) then
      null;   -- told above
    elsif new.deleted_at is null and coalesce(new.status, '') <> 'cancelled' then
      if new.event_date is distinct from old.event_date then
        v_lines := v_lines || ('Event date changed from ' || coalesce(to_char(old.event_date, 'FMDD Mon YYYY'), 'not set') || ' to ' || coalesce(to_char(new.event_date, 'FMDD Mon YYYY'), 'not set')); end if;
      if new.event_time is distinct from old.event_time then
        v_lines := v_lines || ('Event time changed from ' || coalesce(nullif(btrim(old.event_time), ''), 'not set') || ' to ' || coalesce(nullif(btrim(new.event_time), ''), 'not set')); end if;
      v_ov := nullif(btrim(coalesce(old.client ->> 'venue', '')), '');
      v_nv := nullif(btrim(coalesce(new.client ->> 'venue', '')), '');
      if v_nv is distinct from v_ov then
        v_lines := v_lines || ('Venue changed from ' || left(coalesce(v_ov, 'not set'), 80) || ' to ' || left(coalesce(v_nv, 'not set'), 80)); end if;
    end if;
    if coalesce(array_length(v_lines, 1), 0) > 0 then
      perform public._r363_note_event(new.org_id, new.id, v_lines, v_cancel);
    end if;
  exception when others then
    raise warning 'r172-0363: event change not noted (%)', sqlstate;
  end;
  return null;
end $function$;
CREATE OR REPLACE FUNCTION public.staff_update_claim__pre0436(p_limit integer DEFAULT 25)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- r172-0363: every row re-checked at send time fails closed (skipped) when anything changed
declare r record; v_out jsonb := '[]'::jsonb; v_ok boolean; v_why text; v_p jsonb; v_tasks jsonb; v_ident jsonb; v_ev jsonb;
        v_link text; v_tphone text;
begin
  update public.staff_update_outbox set status = 'failed', reason = 'too_many_attempts', sent_at = now(), updated_at = now()
   where sent_at is null and status = 'pending' and attempts >= public._r342_max_attempts();
  update public.staff_update_outbox set status = 'skipped', reason = 'too_old', sent_at = now(), updated_at = now()
   where sent_at is null and status = 'pending' and created_at < now() - interval '1 day';
  for r in select o.* from public.staff_update_outbox o
            where o.sent_at is null and o.status = 'pending' and o.not_before <= now()
              and (o.claimed_at is null or o.claimed_at < now() - interval '10 minutes')
            order by o.not_before limit greatest(1, least(coalesce(p_limit, 25), 100)) for update of o skip locked
  loop
    v_ok := true; v_why := null; v_tasks := '[]'::jsonb; v_link := null; v_tphone := null;
    if not public._r363_can(r.org_id, r.quote_id, r.cancelled) then v_ok := false; v_why := 'not_live';
    elsif r.cancelled and public._r363_can(r.org_id, r.quote_id, false) then v_ok := false; v_why := 'event_back_on';   -- r305-0481
    elsif not public._r361_on(r.org_id) then v_ok := false; v_why := 'switched_off';
    elsif coalesce(public._r283_off_email(r.org_id, r.recipient), false) then v_ok := false; v_why := 'deactivated';
    elsif jsonb_array_length(r.changes) = 0 then v_ok := false; v_why := 'nothing_changed';
    end if;
    if v_ok then
      v_p := public._r361_person(r.org_id, r.crew_id, r.phone);
      if v_p is null or (v_p ->> 'email') is distinct from r.recipient then v_ok := false; v_why := 'person_changed'; end if;
    end if;
    if not coalesce(v_ok, false) then
      update public.staff_update_outbox set status = 'skipped', reason = coalesce(v_why, 'recheck'), sent_at = now(), updated_at = now() where id = r.id;
      continue;
    end if;
    -- their open tasks on this event now (none when the event is cancelled)
    if not r.cancelled then
      select coalesce(jsonb_agg(jsonb_build_object('title', left(x.title, 160), 'category', left(coalesce(x.category, ''), 60),
               'start', public._r338_time(x.planned_start, r.org_id), 'day', public._r338_day(x.planned_start, r.org_id))
               order by x.planned_start nulls last, x.category, x.seq), '[]'::jsonb)
        into v_tasks
        from (select * from public.event_tasks x where x.quote_id = r.quote_id and x.org_id = r.org_id
                 and x.status not in ('completed', 'cancelled', 'rejected') and coalesce(x.assignee_kind, 'in_house') = 'in_house'
                 and public._r361_mine(x, (v_p ->> 'crew_id')::uuid, r.phone)
               order by x.planned_start nulls last, x.category, x.seq limit 25) x;
      select public._assign132_phone(x.assignee_phone) into v_tphone from public.event_tasks x
       where x.quote_id = r.quote_id and x.org_id = r.org_id and public._r361_mine(x, (v_p ->> 'crew_id')::uuid, r.phone)
         and x.assignee_phone is not null limit 1;
    end if;
    -- the permanent link, else the per-event link
    v_link := coalesce(public._r363_link(r.org_id, (v_p ->> 'crew_id')::uuid),
                       case when v_tphone is not null then public._r338_link(r.quote_id, r.org_id, v_tphone) end);
    v_ev := public._r338_event(r.quote_id);
    select jsonb_build_object('from_name', cs.email_from_name, 'reply_to', cs.email_reply_to) into v_ident
      from public.comms_settings cs where cs.org_id = r.org_id;
    update public.staff_update_outbox set claimed_at = now(), attempts = attempts + 1, updated_at = now() where id = r.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'id', r.id, 'to', r.recipient, 'kind', 'task_update', 'name', r.name, 'quote_id', r.quote_id,
      'studio', (select o.name from public.organizations o where o.id = r.org_id),
      'event', v_ev ->> 'event', 'event_date', v_ev ->> 'date', 'venue', v_ev ->> 'venue',
      'changes', r.changes, 'more', greatest(0, r.change_count - jsonb_array_length(r.changes)),
      'cancelled', r.cancelled, 'tasks', v_tasks, 'link_path', v_link,
      'identity', coalesce(v_ident, '{}'::jsonb)));
  end loop;
  return v_out;
end $function$;
CREATE OR REPLACE FUNCTION public.my_tasks()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- crew-1020-0153
  with d as (   -- r305-0481: today and overdue follow the studio time zone
    select z.today::timestamp at time zone z.tz as d0, (z.today + 1)::timestamp at time zone z.tz as d1
      from (select y.tz, (now() at time zone y.tz)::date as today from (select public._r23_tz(public.current_org_id()) as tz) y) z
  ), mine as (
    select t.id, t.quote_id, t.title, t.category, t.status, t.note,
           t.planned_start, t.planned_end, t.completed_at, t.depends_on,
           t.verify_status, q.code as event_code, q.title as event_title,
           coalesce(t.planned_end, t.planned_start) as due_at,
           (t.completed_at is not null or t.status = 'completed') as is_done,
           (t.depends_on is not null and exists (
              select 1 from public.event_tasks d where d.id = t.depends_on and d.completed_at is null and coalesce(d.status, '') not in ('completed', 'cancelled') /* r252-0434 */)) as is_blocked, public._r436_waits(t.depends_on, t.org_id, t.quote_id) as waits_for /* r253-0436 */
      from public.event_tasks t
      join public.quotes q on q.id = t.quote_id
     where t.org_id = public.current_org_id()
       and t.crew_id in (select public._a153_my_crew_ids())
       and coalesce(t.status, '') not in ('cancelled')
  ),
  tagged as (
    select m.*,
      case
        when m.is_done then 'completed'
        when m.is_blocked then 'blocked'
        when m.due_at is not null and m.due_at < d.d0 then 'overdue'
        when m.due_at is not null and m.due_at < d.d1 then 'today'
        else 'upcoming'
      end as bucket
    from mine m cross join d
  )
  select jsonb_build_object(
    'today',     coalesce((select jsonb_agg(to_jsonb(t) - 'due_at' order by t.due_at nulls last) from tagged t where t.bucket='today'), '[]'::jsonb),
    'overdue',   coalesce((select jsonb_agg(to_jsonb(t) - 'due_at' order by t.due_at) from tagged t where t.bucket='overdue'), '[]'::jsonb),
    'blocked',   coalesce((select jsonb_agg(to_jsonb(t) - 'due_at' order by t.due_at nulls last) from tagged t where t.bucket='blocked'), '[]'::jsonb),
    'upcoming',  coalesce((select jsonb_agg(to_jsonb(t) - 'due_at' order by t.due_at nulls last) from tagged t where t.bucket='upcoming'), '[]'::jsonb),
    'completed', coalesce((select jsonb_agg(to_jsonb(t) - 'due_at' order by t.completed_at desc nulls last) from tagged t where t.bucket='completed'), '[]'::jsonb),
    'counts', jsonb_build_object(
      'today',     (select count(*) from tagged where bucket='today'),
      'overdue',   (select count(*) from tagged where bucket='overdue'),
      'blocked',   (select count(*) from tagged where bucket='blocked'),
      'upcoming',  (select count(*) from tagged where bucket='upcoming'),
      'completed', (select count(*) from tagged where bucket='completed')),
    'as_of', now())
$function$;
do $$ declare v_cols text; begin
  select string_agg(quote_ident(a.attname), ', ' order by a.attnum) into v_cols from pg_catalog.pg_attribute a
   where a.attrelid = 'public.open_shifts'::regclass and a.attnum > 0 and not a.attisdropped and a.attname <> 'wage';
  execute 'revoke select on public.open_shifts from authenticated';
  execute 'grant select (' || v_cols || ') on public.open_shifts to authenticated';
end $$;
select '0481' as file, '1 helper functions are server only' as check, not has_function_privilege('authenticated', 'public._r481_live_link(uuid,uuid,text,uuid)', 'execute')
  and not has_function_privilege('anon', 'public._r481_event_flip(uuid,uuid,boolean)', 'execute') as ok
union all select '0481', '2 the wage column is closed', not has_column_privilege('authenticated', 'public.open_shifts', 'wage', 'select')
  and has_column_privilege('authenticated', 'public.open_shifts', 'title', 'select')
union all select '0481', '3 the crew page functions still answer a link', has_function_privilege('anon', 'public.worker_get_tasks(uuid)', 'execute')
  and has_function_privilege('anon', 'public.crew_check(uuid,text,numeric,numeric,numeric)', 'execute') and has_function_privilege('anon', 'public.staff_link_view(text)', 'execute');
select 'R305 part 3 of 4: every function is in place' as item, count(*) as functions, bool_and(coalesce((select md5(p.prosrc) from pg_proc p where p.oid = to_regprocedure('public.' || v.f)) = v.want, false)) as ok
  from (values
    ('_a42_tg_crew_revoke_links()', 'c6c0236fd4010c9bb57a824ea1590143 da9ae170c65250cd69a6667f46a16a20', 'c6c0236fd4010c9bb57a824ea1590143', '', true),
    ('_r23_claim_task(uuid)', '2ab898d6fd6b8bac89f06666a1a856fd c519f008496b19914bd7d1cb93ac6c07', '2ab898d6fd6b8bac89f06666a1a856fd', '', true),
    ('_r283_do_deactivate(uuid,uuid,text,uuid)', '4172c2d5bea95ceee2fb032910762df7 b37806f51d871b8d19942e54aafae1d3', 'b37806f51d871b8d19942e54aafae1d3', '', true),
    ('_r311_tg_task_flow()', '4d3c93e87f9ff1e47d2462cc2fd209f2 ebf19189cc6c63fcb1fd188cc592ff86', 'ebf19189cc6c63fcb1fd188cc592ff86', '', true),
    ('_r361_tg_task_assigned()', 'eb6b421600cbbd2e4ba4ec7c11b1ae85 ee291249706f8dbc5bb3b82ee3805760', 'ee291249706f8dbc5bb3b82ee3805760', '', true),
    ('_r363_tg_event_changed()', '05ec97c5aaec79bbfe22bf16cea1b4fc 3207f7b63ed9851745ca3d1cfc7b2e40', '3207f7b63ed9851745ca3d1cfc7b2e40', '', true),
    ('_r363_tg_task_changed()', '2f081837ef63dded32f5989147d451ad 5e520109983c5fb9d41b0a18a64772a1', '5e520109983c5fb9d41b0a18a64772a1', '', true),
    ('_r370_staff_of_link(text)', '645f0fa5ab6153121eae4c2bc4f7786c ae0ea207d493537c7e76453949ecd262', 'ae0ea207d493537c7e76453949ecd262', '', true),
    ('_r397_auto(uuid)', '1bb18191c7e27e41c9c3f4a67c59e3f3 7686ea8b563efd67e1961123ea43fafa', '1bb18191c7e27e41c9c3f4a67c59e3f3', '', true),
    ('_r441_auto_at(uuid)', '41950f3ba91be1ffea2e486c9e8a6bfc 4866116ceea3f431d29dde46e9b565fd', '4866116ceea3f431d29dde46e9b565fd', '', true),
    ('_r481_event_flip(uuid,uuid,boolean)', '2fbe12c2718de27bb62b5dd7b1f50d9b', '2fbe12c2718de27bb62b5dd7b1f50d9b', '', false),
    ('_r481_fresh_links(uuid,uuid)', '6f1855eba8da6c9a6372d6153d52ec27', '6f1855eba8da6c9a6372d6153d52ec27', '', false),
    ('_r481_is_night(text)', 'f323ff63c2976883cc665c90d5dff738', 'f323ff63c2976883cc665c90d5dff738', '', false),
    ('_r481_live_link(uuid,uuid,text,uuid)', '72064ecb1ae2f108aaae6b6f6d0ec916', '72064ecb1ae2f108aaae6b6f6d0ec916', '', false),
    ('_r481_move_tasks(uuid,uuid,text,text)', '44e4285951c444401ce35b060b5eb34c', '44e4285951c444401ce35b060b5eb34c', '', false),
    ('_r481_next_day(text,time without time zone)', 'd948b63539695376c20e1488e9268037', 'd948b63539695376c20e1488e9268037', '', false),
    ('_r481_night_start(uuid,uuid,date)', '2080ec00dd89f3dabe82fb61f220bc98', '2080ec00dd89f3dabe82fb61f220bc98', '', false),
    ('_r481_shift_clash(uuid,uuid)', 'bc2d405559208d6e3371767c5cfa86a3', 'bc2d405559208d6e3371767c5cfa86a3', '', false),
    ('assign_tasks__pre0144(uuid,text,text[],uuid,text,text)', '2a348e1d4bc108e063be3e1e6b444dd1 fcc0cf93405c9b2cab5d2a7db8488f00', '2a348e1d4bc108e063be3e1e6b444dd1', '', true),
    ('crew_check(uuid,text,numeric,numeric,numeric)', '94aac914cd34b23eccc5a1ad323b0bbe b84a1a6b606815fb3d7b17a1766c6dae', 'b84a1a6b606815fb3d7b17a1766c6dae', '', true),
    ('crew_claim_shift(uuid,uuid)', 'b831ba6f6a9739eac8f2caeec6a33fc8 f06a21ea98975f05395f6808a084bf29', 'b831ba6f6a9739eac8f2caeec6a33fc8', '', true),
    ('crew_link_home__pre0299(uuid)', 'a3446a4732551710ddb36eb22faf4ff0 b520554b1597091b5aae22ecdb60556c', 'b520554b1597091b5aae22ecdb60556c', '', true),
    ('live_events_today(integer)', '6d37c4541576acb7b194e132044fab31 f140af1b1b4573bccd394101a989418f', 'f140af1b1b4573bccd394101a989418f', '', true),
    ('my_tasks()', '022013f0424c14e5ee693638b2ca54cb 488d790d63d9ea4ebac6b2275b35c2a2', '022013f0424c14e5ee693638b2ca54cb', '', true),
    ('open_shifts_for_event(uuid)', '90d49bceae9bd6bb057b35948b42ccd8 e45df6615fa75e3ecc659853bef8c66c', '90d49bceae9bd6bb057b35948b42ccd8', '', true),
    ('reassign_task__pre0144(uuid,uuid,text,text)', '34202709833302c5a0ffc98c88051f35 fc94e90918b9946a1e2e323532f37701', '34202709833302c5a0ffc98c88051f35', '', true),
    ('runsheet_reminder_targets(uuid)', '2a3753f59031f621b6aa22758e43e3c7 9976ace0a0fb03f05407ab704082b2f8', '9976ace0a0fb03f05407ab704082b2f8', '', true),
    ('runsheet_reminders_tick__pre0432()', 'a981fef27e1c8403958030883f6fb61e da8d57479b3fbfba26aa37881ab65003', 'a981fef27e1c8403958030883f6fb61e', '', true),
    ('runsheet_team_options()', '2c6b34bcbe53b0771ab5e15fa52112d0 45f086a4216c33b91e30fe0a32e24813', '45f086a4216c33b91e30fe0a32e24813', '', true),
    ('staff_link_view__pre0367(text)', '5f7c1cbb89d4b7a1f74467e5b0ebc82a eb94a4b528f46811c7a7bd13ab87819a', '5f7c1cbb89d4b7a1f74467e5b0ebc82a', '', true),
    ('staff_update_claim__pre0436(integer)', '785ed6fe7a7958b347002dd068707b6a f32c46eb3603327631e344200fd02226', '785ed6fe7a7958b347002dd068707b6a', '', true),
    ('task_wa_claim(integer)', '1924f0c5b30568051634b7ab5f2d534b cfc6a2c78c70b0dce79d7ba431c4c7cb', 'cfc6a2c78c70b0dce79d7ba431c4c7cb', '', true),
    ('team_member_open_work(uuid)', '233579af8dac75b136daf467979c977c 5e1692b543d4c2add4bd97ad68997711', '5e1692b543d4c2add4bd97ad68997711', '', true),
    ('team_reactivate_member__pre0285(uuid)', '5aa7aafa7c9ce383432bbc1f4ae6ae96 f9791cccf70e2a7a1b3e11c850875b75', '5aa7aafa7c9ce383432bbc1f4ae6ae96', '', true),
    ('tg_task_assign132()', '5d5957546ac96295a86959962e9e5c31 b393c12906e16da58dc192fad20b3b88', '5d5957546ac96295a86959962e9e5c31', '', true),
    ('work_links_for_event(uuid)', '1535af6f0c8ef38036c7243d4c508a46 2280139c6f78ab2b227f6958e6a21207', '2280139c6f78ab2b227f6958e6a21207', '', true),
    ('worker_assignment_updates(uuid)', '1d4c11bcf914a7a1c493f7dd9a2cb0f3 9cd064dbcd1de275f8c944e56cec76f2', '1d4c11bcf914a7a1c493f7dd9a2cb0f3', '', true),
    ('worker_get_tasks(uuid)', '1ee4aecc44d91eee3cb819fec91b7cb4 baf8a06fa0b70c29bd4cb4051843325a', 'baf8a06fa0b70c29bd4cb4051843325a', '', true)) v(f, ok, want, later, must);
commit;
