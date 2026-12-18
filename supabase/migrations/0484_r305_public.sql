-- 0484_r305_public.sql - R305 (owner review, 16 Dec 2026: public pages, sign-in, invitation, closure).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0334 (invitation publish), 0342 (enquiry reply), 0411 (render caps), 0284 (guest replies).
--
-- In plain words:
--   1  When a person changes their sign-in e-mail, the copy in the team list changes with it, so security and billing
--      notices go to the new address. Only changes from now on. Older rows are not touched (see the report).
--   2  Turning an invitation off and on again keeps its link, also after the names were corrected. Only
--      Make new link changes a link that was shared before.
--   3  The studio can hide a guest reply from the count and put it back. Nothing is deleted.
--   4  A photo render is booked with a cost worked out here, never with a number sent by the browser.
--   5  The thank-you to an enquiry never repeats a name or event that looks like a web address.
--   6  Nobody can be invited with the old client role, and that role can not read the rate card.
--   7  Event files and design steps have their own table rights (needed on a new database only).
-- ZERO DATA LOSS: two new empty columns, three new functions, six functions replaced with the same arguments and rights.
-- No row, table, policy or existing column is changed or removed.

-- ---- 1) the sign-in e-mail and its copy in profiles stay the same ----------------------------------------------------------
create or replace function public._r305_tg_login_email()
returns trigger language plpgsql security definer set search_path = '' as $$
-- r305-0484: a failure here never blocks the e-mail change itself
begin
  if new.email is not null and btrim(new.email) <> '' and new.email is distinct from old.email then
    begin
      update public.profiles set email = new.email where id = new.id and email is distinct from new.email;
    exception when others then
      raise warning 'r305: profiles.email not updated (%)', sqlstate;
    end;
  end if;
  return null;
end $$;
do $$ declare r text; begin
  execute 'revoke all on function public._r305_tg_login_email() from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public._r305_tg_login_email() from %I', r);
    end if;
  end loop;
  execute 'create or replace trigger zz_r305_login_email after update of email on auth.users for each row execute function public._r305_tg_login_email()';
end $$;

-- ---- 2) an invitation that was published once keeps its link ---------------------------------------------------------------
create or replace function public.publish_event_site__pre0334(p_id uuid, p_publish boolean default true)
returns public.event_sites language plpgsql security definer set search_path = 'public' as $$
-- r305-0484: the name-based link is made on the FIRST publish only
declare v_org uuid := current_org_id(); v_row public.event_sites; v_base text; v_slug text; v_try int := 0;
begin
  if v_org is null then raise exception 'no organization in context'; end if;
  if not has_area('quotes','edit') then raise exception 'not permitted'; end if;
  select * into v_row from public.event_sites where id = p_id and org_id = v_org;
  if not found then raise exception 'invitation site not found'; end if;
  if not p_publish then
    update public.event_sites set status='unpublished', updated_at=now()
     where id=p_id and org_id=v_org returning * into v_row; return v_row;
  end if;
  v_base := lower(coalesce(nullif(trim(v_row.title),''), v_row.data->>'names', 'invitation'));
  v_base := trim(both '-' from regexp_replace(v_base, '[^a-z0-9]+', '-', 'g'));
  v_base := left(v_base, 40);
  if coalesce(v_base,'') = '' then v_base := 'invitation'; end if;
  if v_row.slug is null or (v_row.published_at is null and v_row.slug not like v_base || '-%') then
    loop
      v_slug := v_base || '-' || substr(replace(gen_random_uuid()::text,'-',''), 1, 16);
      exit when not exists (select 1 from public.event_sites where slug=v_slug and id<>p_id);
      v_try := v_try + 1; exit when v_try > 6;
    end loop;
  else v_slug := v_row.slug; end if;
  update public.event_sites
     set slug=v_slug, status='published', published_at=coalesce(published_at,now()), updated_at=now()
   where id=p_id and org_id=v_org returning * into v_row;
  return v_row;
end $$;

-- ---- 3) hide a guest reply / put it back -----------------------------------------------------------------------------------
alter table public.event_site_rsvps add column if not exists hidden_at timestamptz;
alter table public.event_site_rsvps add column if not exists hidden_by uuid;
comment on column public.event_site_rsvps.hidden_at is 'r305-0484: set = the studio left this reply out of the count (the reply is kept)';

create or replace function public.event_site_rsvp_hide(p_id uuid, p_hidden boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- r305-0484: own studio, quotes edit - the same rule as editing the invitation. Never deletes a reply.
declare v_org uuid := public.current_org_id(); v_id uuid;
begin
  if auth.uid() is null or v_org is null then raise exception 'not authorized' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'edit') then raise exception 'not permitted' using errcode = '42501'; end if;
  update public.event_site_rsvps x
     set hidden_at = case when coalesce(p_hidden, true) then coalesce(x.hidden_at, now()) end,
         hidden_by = case when coalesce(p_hidden, true) then coalesce(x.hidden_by, auth.uid()) end
   where x.id = p_id and x.org_id = v_org returning x.id into v_id;
  if v_id is null then raise exception 'reply not found' using errcode = 'P0002'; end if;
  return jsonb_build_object('id', v_id, 'hidden', coalesce(p_hidden, true));
end $$;
do $$ declare r text; begin
  execute 'revoke all on function public.event_site_rsvp_hide(uuid, boolean) from public';
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke all on function public.event_site_rsvp_hide(uuid, boolean) from anon';
  end if;
  foreach r in array array['authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('grant execute on function public.event_site_rsvp_hide(uuid, boolean) to %I', r);
    end if;
  end loop;
end $$;

create or replace function public.event_site_rsvp_list(p_site uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r34-invite-0284
-- r305-0484: + hidden per row and hidden_count; hidden replies are left out of every total
declare v_org uuid := public.current_org_id();
begin
  if v_org is null then raise exception 'no organization in context' using errcode = '42501'; end if;
  if not public.has_area('quotes', 'view') then raise exception 'not permitted' using errcode = '42501'; end if;
  if not exists (select 1 from public.event_sites s where s.id = p_site and s.org_id = v_org) then
    raise exception 'invitation site not found' using errcode = 'P0002'; end if;
  return (select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.guest_name, 'attending', r.attending,
               'guests', r.party_size, 'message', r.message, 'created_at', r.created_at, 'updated_at', r.updated_at,
               'hidden', r.hidden_at is not null)
             order by r.created_at desc)
        from (select * from public.event_site_rsvps y where y.site_id = p_site and y.org_id = v_org order by y.created_at desc limit 3000) r), '[]'::jsonb),
    'replies', count(*) filter (where x.hidden_at is null),
    'yes', count(*) filter (where x.hidden_at is null and x.attending = 'yes'),
    'maybe', count(*) filter (where x.hidden_at is null and x.attending = 'maybe'),
    'no', count(*) filter (where x.hidden_at is null and x.attending = 'no'),
    'guests_yes', coalesce(sum(x.party_size) filter (where x.hidden_at is null and x.attending = 'yes'), 0),
    'guests_maybe', coalesce(sum(x.party_size) filter (where x.hidden_at is null and x.attending = 'maybe'), 0),
    'hidden_count', count(*) filter (where x.hidden_at is not null))
    from public.event_site_rsvps x where x.site_id = p_site and x.org_id = v_org);
end $$;

-- ---- 4) photo render: the cost is worked out here --------------------------------------------------------------------------
create or replace function public.photo_render_begin(p_quote_id uuid, p_n integer, p_quality text, p_size text, p_model text, p_cost numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- trial-lockdown-0173: free trial check, then the original
-- r305-0484: p_cost from the caller is ignored (one studio could use up the Helm-wide limit). Same estimates as the
-- render-photo function, which still writes the real cost itself when the picture is ready
begin
  perform public._tl173_guard();
  return public.photo_render_begin__pre0173($1, $2, $3, $4, $5,
    case p_quality when 'low' then 0.02 when 'medium' then 0.07 else 0.25 end * greatest(coalesce(p_n, 1), 1));
end $$;

-- ---- 5) enquiry thank-you: a name that is really a link is not repeated ----------------------------------------------------
-- same rule as linkLike in comms-dispatch/r24-automation.mjs. Real names stay: K.Srinivas, Dr.Rao, Wedding/Reception
create or replace function public._r305_link_like(p_text text)
returns boolean language sql immutable set search_path = '' as $$
  -- r305-0484
  select coalesce(p_text, '') ~* '://|www\.|@|[^[:space:].]\.(com|net|org|info|biz|xyz|online|site|store|shop|app|dev|live|link|click|top|pro|club|vip|co|io|in|me|uk|us|ae|sg|ru|cn|tk|ml|ga|cf|gq|ly|cc|tv)($|[^a-z0-9])'
      or regexp_replace(coalesce(p_text, ''), '(^|[^a-z0-9])(dr|mr|mrs|ms|miss|smt|sri|shri|prof|md|mohd|er|adv|capt|col|maj|st)\.', '\1 ', 'gi') ~* '[^[:space:].]{2,}\.[a-z]{2,}'
$$;
do $$ declare r text; begin
  execute 'revoke all on function public._r305_link_like(text) from public';
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on function public._r305_link_like(text) from %I', r);
    end if;
  end loop;
end $$;
do $$
declare v_def text; a text; b text; n int := 0; k int;
  v_pairs text[] := array[
    $a$replace(v_text, '{name}', coalesce(nullif(btrim(r.reply_name), ''), 'there'))$a$,
    $a$replace(v_text, '{name}', case when public._r305_link_like(r.reply_name) then 'there' else coalesce(nullif(btrim(r.reply_name), ''), 'there') end /* r305-0484 */)$a$,
    $a$'{event}', coalesce(nullif(btrim(r.event_type), ''), 'your event'))$a$,
    $a$'{event}', case when public._r305_link_like(r.event_type) then 'your event' else coalesce(nullif(btrim(r.event_type), ''), 'your event') end)$a$];
begin
  v_def := pg_get_functiondef('public.enquiry_reply_claim(integer)'::regprocedure);
  if position('r305-0484' in v_def) > 0 then return; end if;
  for k in 1..2 loop
    a := v_pairs[k * 2 - 1]; b := v_pairs[k * 2];
    if (length(v_def) - length(replace(v_def, a, ''))) = length(a) then v_def := replace(v_def, a, b); n := n + 1; end if;
  end loop;
  if n = 2 then execute v_def;
  else raise notice '0484: enquiry_reply_claim has an unexpected body - left unchanged (the sender itself also checks the name)'; end if;
end $$;

-- ---- 6) the old client login role ------------------------------------------------------------------------------------------
create or replace function public.create_invitation(p_email text, p_role text)
returns jsonb language plpgsql security definer set search_path = '' as $$
-- audit-p2-0156: authorize before any address check (admin_first). The caps are 0155's (one set).
-- r305-0484: clients get no Helm login (owner, 10 Dec 2026). A trial keeps its own sentence (0329)
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not public.is_admin() then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if public._a42_is_operator_email(p_email) then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if lower(btrim(coalesce(p_role, ''))) = 'client' and not (public._tl173_trial_locked(v_org) or public._trial_locked(v_org)) then
    raise exception 'Clients do not need a Helm login. Share the proposal or the client page link instead.' using errcode = '22023', hint = 'client_invite_off';
  end if;
  return public.create_invitation__pre0156(p_email, p_role);
end $$;

create or replace function public.get_item_rate_cards()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r305-0484: the client role can not read the rate card (the same rule as the table)
declare v_org uuid := public.current_org_id(); v_saved jsonb;
begin
  if auth.uid() is null or v_org is null or coalesce(public.user_role(), '') = 'client' then raise exception 'not authorized' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(c.item_type, c.rates), '{}'::jsonb) into v_saved
    from public.item_rate_cards c where c.org_id = v_org;
  return jsonb_build_object(
    'rates',   public._a86_default_rates() || v_saved,
    'canEdit', public.has_area('item_pricing', 'edit'),
    'custom',  coalesce((select jsonb_agg(c.item_type order by c.item_type) from public.item_rate_cards c
                          where c.org_id = v_org and c.updated_by is not null), '[]'::jsonb));
end $$;

-- ---- 7) explicit table rights (row security already limits both tables to the studio) --------------------------------------
do $$ declare t text; begin
  foreach t in array array['event_files', 'design_stages'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
      execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on public.%I to service_role', t);
    end if;
  end loop;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (484, '0484_r305_public') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';
