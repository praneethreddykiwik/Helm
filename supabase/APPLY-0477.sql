-- R304 (0477): a studio can send its client e-mails from its own Gmail. STAGING first, live only when the owner says so.
-- Nothing changes until the Google secrets are set and a studio presses Connect Gmail. Safe to run twice.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- 0477_r304_studio_gmail.sql - R304 (owner, 15 Dec 2026: let a studio send client e-mails from its OWN Gmail / Google Workspace).
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0117 (_integ_vault_put / _integ_vault_get), 0179 (trial_send_blocked), 0285 (_r285_step_up), current_org_id(), is_admin(),
--          has_area(). 0150 (comms_settings.email_from_name) is used when it exists.
--
-- What existed before: every e-mail leaves from Helms own address a studio can only set the sender name and the reply-to (0150).
--
-- In plain words:
--   1  studio_mail_accounts: one row per studio that ever connected a mailbox: the address, the state and where the key is kept. The
--      key itself (Google refresh token, permission send e-mail only) is in the Vault, never in this table. No page can read the
--      table or the key.
--   2  studio_mail_oauth_states: a one-use ticket per Connect Gmail click, 10 minutes. Only its hash is kept.
--   3  studio_mail_begin(): the studio ADMIN starts connecting. Asks for a fresh two-step code (like the reply-to address). A free
--      trial can not connect (nothing leaves Helm in a trial). studio_mail_org(): the admins own studio, for the edge function.
--   4  studio_mail_state_open / _take, studio_mail_save, studio_mail_orgs, studio_mail_creds, studio_mail_mark: server only.
--   5  studio_mail_disconnect(): the admin disconnects the key is removed from the Vault, the row stays as a record.
--   6  my_studio_mail(): what the Integrations page shows (people who may open Settings). Never the key.
--
-- NOTHING CHANGES until the two Google secrets are set on the edge functions and a studio presses Connect Gmail.
-- ZERO DATA LOSS: two new tables and new functions only. The only things ever deleted are a used / expired ticket and the
-- disconnected studios OWN key.

do $$
begin
  if to_regprocedure('public._integ_vault_put(uuid,text,text)') is null or to_regprocedure('public._integ_vault_get(uuid)') is null then
    raise exception 'STOP 0477: run 0117 (integration accounts) first'; end if;
  if to_regprocedure('public._r285_step_up(uuid)') is null then raise exception 'STOP 0477: run 0285 first'; end if;
  if to_regprocedure('public.trial_send_blocked(uuid,uuid,uuid)') is null then raise exception 'STOP 0477: run 0179 first'; end if;
  if to_regprocedure('public.current_org_id()') is null or to_regprocedure('public.is_admin()') is null
     or to_regprocedure('public.has_area(text,text)') is null then raise exception 'STOP 0477: current_org_id / is_admin / has_area missing'; end if;
end $$;

-- ---- 1) tables (no API privilege at all) -------------------------------------------------------------------------------
create table if not exists public.studio_mail_accounts (
  org_id uuid primary key references public.organizations(id) on delete cascade,
  provider text not null default 'google' check (provider in ('google')),
  email text not null check (length(email) between 6 and 254),
  status text not null default 'connected' check (status in ('connected', 'error', 'disabled')),
  token_secret_id uuid,
  last_error text check (last_error is null or last_error ~ '^[a-z_]{1,40}$'),
  paused_until timestamptz,
  connected_by uuid,
  connected_at timestamptz not null default now(),
  last_sent_at timestamptz,
  notified_at timestamptz,
  disconnected_at timestamptz,
  updated_at timestamptz not null default now()
);
create table if not exists public.studio_mail_oauth_states (
  state_hash text primary key check (state_hash ~ '^[0-9a-f]{64}$'),
  org_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null,
  verifier text check (verifier is null or verifier ~ '^[A-Za-z0-9_-]{43,128}$'),
  redirect_uri text check (redirect_uri is null or length(redirect_uri) <= 300),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '10 minutes'
);
create index if not exists ix_studio_mail_oauth_states_org_0477 on public.studio_mail_oauth_states (org_id);
alter table public.studio_mail_accounts enable row level security;
alter table public.studio_mail_oauth_states enable row level security;

-- a suspended / read-only studio can not start connecting (the same guard as every studio table). studio_mail_accounts has no
-- guard on purpose: disconnecting must always work, and nothing else writes it for a signed-in person
do $$ begin
  if to_regprocedure('public.tg_studio_read_only()') is not null
     and not exists (select 1 from pg_trigger t where t.tgrelid = 'public.studio_mail_oauth_states'::regclass and t.tgname = 'zzz_studio_read_only') then
    create trigger zzz_studio_read_only before insert or update or delete on public.studio_mail_oauth_states
      for each row execute function public.tg_studio_read_only('org_id'); end if;
end $$;

-- ---- 2) the signed-in studio admin -------------------------------------------------------------------------------------
create or replace function public.studio_mail_org()
returns uuid language plpgsql stable security definer set search_path = '' as $$
-- r304-0477
declare v_org uuid := public.current_org_id();
begin
  if auth.uid() is null or v_org is null or not coalesce(public.is_admin(), false) then
    raise exception 'not_allowed' using errcode = '42501'; end if;
  return v_org;
end $$;

create or replace function public._r304_hash(p text)
returns text language sql immutable set search_path = '' as $$
  -- r304-0477
  select encode(pg_catalog.sha256(convert_to(coalesce(p, ''), 'UTF8')), 'hex');
$$;

create or replace function public.studio_mail_begin()
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare v_org uuid := public.studio_mail_org(); v_state text;
begin
  if coalesce(public.trial_send_blocked(v_org), true) then
    raise exception 'MAIL_TRIAL: Connecting your own Gmail opens with a paid plan.' using errcode = 'P0001', hint = 'trial'; end if;
  perform public._r285_step_up(v_org);
  delete from public.studio_mail_oauth_states s where s.org_id = v_org and s.expires_at < now();
  if (select count(*) from public.studio_mail_oauth_states s where s.org_id = v_org) >= 10 then
    raise exception 'MAIL_BUSY: Too many tries. Wait 10 minutes and try again.' using errcode = 'P0001', hint = 'busy'; end if;
  v_state := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.studio_mail_oauth_states(state_hash, org_id, user_id) values (public._r304_hash(v_state), v_org, auth.uid());
  return v_state;
end $$;

create or replace function public.studio_mail_disconnect()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare v_org uuid := public.studio_mail_org(); r public.studio_mail_accounts;
begin
  select * into r from public.studio_mail_accounts a where a.org_id = v_org for update;
  if r.org_id is null or r.status = 'disabled' then return jsonb_build_object('ok', true, 'status', 'none'); end if;
  if r.token_secret_id is not null and to_regclass('vault.secrets') is not null then
    -- a database where this role may not delete from the Vault: the key is overwritten instead, so it is gone either way
    begin execute 'delete from vault.secrets where id = $1' using r.token_secret_id;
    exception when insufficient_privilege then perform public._integ_vault_put(r.token_secret_id, 'removed', 'studio_mail:' || v_org::text); end;
  end if;
  update public.studio_mail_accounts a set status = 'disabled', token_secret_id = null, last_error = null, paused_until = null,
         disconnected_at = now(), updated_at = now() where a.org_id = v_org;
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (auth.uid(), (select u.email from auth.users u where u.id = auth.uid()), 'studio_mail.disconnect', 'studio_mail_accounts', v_org::text,
            jsonb_build_object('email', r.email), v_org, now());
  return jsonb_build_object('ok', true, 'status', 'disconnected');
end $$;

-- what the Integrations page shows. Never the key, never where it is kept
create or replace function public.my_studio_mail()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r304-0477
declare v_org uuid := public.current_org_id(); r public.studio_mail_accounts;
begin
  if auth.uid() is null or v_org is null or not coalesce(public.has_area('controls', 'view'), false) then
    raise exception 'not authorized' using errcode = '42501'; end if;
  select * into r from public.studio_mail_accounts a where a.org_id = v_org;
  return jsonb_build_object('status', case when r.org_id is null or r.status = 'disabled' then 'none' else r.status end,
    'email', case when r.status in ('connected', 'error') then r.email end, 'error', r.last_error,
    'connected_at', case when r.status in ('connected', 'error') then r.connected_at end,
    'last_sent_at', case when r.status in ('connected', 'error') then r.last_sent_at end,
    'paused', coalesce(r.status = 'connected' and r.paused_until > now(), false),
    'is_admin', coalesce(public.is_admin(), false), 'trial', coalesce(public.trial_send_blocked(v_org), true));
end $$;

-- ---- 3) server only (service role) --------------------------------------------------------------------------------------
-- the tickets owner comes back for Googles address: note the one-time verifier + return address (once)
create or replace function public.studio_mail_state_open(p_state text, p_user uuid, p_verifier text, p_redirect text)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare n int;
begin
  update public.studio_mail_oauth_states s set verifier = p_verifier, redirect_uri = p_redirect
   where s.state_hash = public._r304_hash(p_state) and s.user_id = p_user and s.expires_at > now() and s.verifier is null;
  get diagnostics n = row_count;
  return n = 1;
end $$;

-- the ticket is used up: same person, same studio, not expired. null = refused
create or replace function public.studio_mail_state_take(p_state text, p_user uuid, p_org uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare r public.studio_mail_oauth_states;
begin
  delete from public.studio_mail_oauth_states s
   where s.state_hash = public._r304_hash(p_state) and s.user_id = p_user and s.org_id = p_org and s.expires_at > now() and s.verifier is not null
  returning * into r;
  if r.state_hash is null then return null; end if;
  return jsonb_build_object('verifier', r.verifier, 'redirect_uri', r.redirect_uri);
end $$;

create or replace function public.studio_mail_save(p_org uuid, p_user uuid, p_email text, p_token text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare v_email text := lower(btrim(coalesce(p_email, ''))); r public.studio_mail_accounts; v_sec uuid;
begin
  if p_org is null or p_user is null or v_email !~ '^[^[:space:]@<>"'',;:\\]{1,64}@[a-z0-9.-]{1,190}\.[a-z]{2,24}$' then
    raise exception 'bad_address' using errcode = '22023'; end if;
  if length(coalesce(p_token, '')) not between 20 and 2048 then raise exception 'bad_token' using errcode = '22023'; end if;
  if coalesce(public.trial_send_blocked(p_org), true) then raise exception 'MAIL_TRIAL' using errcode = 'P0001'; end if;
  perform pg_advisory_xact_lock(hashtextextended('helm:studio_mail:' || p_org::text, 0));
  select * into r from public.studio_mail_accounts a where a.org_id = p_org for update;
  v_sec := public._integ_vault_put(r.token_secret_id, p_token, 'studio_mail:' || p_org::text);
  insert into public.studio_mail_accounts as a (org_id, provider, email, status, token_secret_id, connected_by, connected_at)
    values (p_org, 'google', v_email, 'connected', v_sec, p_user, clock_timestamp())
  on conflict (org_id) do update set email = excluded.email, status = 'connected', token_secret_id = excluded.token_secret_id,
    connected_by = excluded.connected_by, connected_at = excluded.connected_at, last_error = null, paused_until = null,
    last_sent_at = null, notified_at = null, disconnected_at = null, updated_at = now();
  insert into public.audit_log(actor, actor_email, action, entity, entity_id, changed, org_id, at)
    values (p_user, (select u.email from auth.users u where u.id = p_user), 'studio_mail.connect', 'studio_mail_accounts', p_org::text,
            jsonb_build_object('email', v_email, 'was', case when r.status in ('connected', 'error') then r.email end), p_org, now());
  return jsonb_build_object('ok', true, 'email', v_email);
end $$;

-- the studios that can send from their own mailbox right now (one call per run of the sender usually an empty list)
create or replace function public.studio_mail_orgs()
returns uuid[] language sql stable security definer set search_path = '' as $$
  -- r304-0477
  select coalesce(array_agg(a.org_id), array[]::uuid[]) from public.studio_mail_accounts a
   where a.status = 'connected' and a.token_secret_id is not null and (a.paused_until is null or a.paused_until <= now());
$$;

create or replace function public.studio_mail_creds(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r304-0477
declare r public.studio_mail_accounts; v_name text; v_tok text;
begin
  select * into r from public.studio_mail_accounts a where a.org_id = p_org and a.status = 'connected' and a.token_secret_id is not null
     and (a.paused_until is null or a.paused_until <= now());
  if r.org_id is null or coalesce(public.trial_send_blocked(p_org), true) then return null; end if;
  v_tok := public._integ_vault_get(r.token_secret_id);
  if coalesce(v_tok, '') = '' then return null; end if;
  if exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'comms_settings' and c.column_name = 'email_from_name') then
    execute 'select nullif(btrim(s.email_from_name), '''') from public.comms_settings s where s.org_id = $1' into v_name using p_org; end if;
  return jsonb_build_object('org_id', r.org_id, 'email', r.email, 'connected_at', r.connected_at, 'token', v_tok,
    'name', coalesce(v_name, (select o.name from public.organizations o where o.id = p_org)));
end $$;

-- the result of a send. ok | broken (Google refused the key: reconnect) | wait (sending limit: Helms address for a while).
-- p_connected_at: an answer about an OLD key never touches a mailbox connected again meanwhile.
-- notify = tell the person who connected it, once per connection
create or replace function public.studio_mail_mark(p_org uuid, p_connected_at timestamptz, p_result text, p_error text default null, p_minutes int default 60)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
-- r304-0477
declare r public.studio_mail_accounts; v_err text := left(regexp_replace(lower(coalesce(p_error, 'other')), '[^a-z_]', '', 'g'), 40); v_notify boolean := false;
begin
  select * into r from public.studio_mail_accounts a where a.org_id = p_org and a.status in ('connected', 'error') and a.connected_at = p_connected_at for update;
  if r.org_id is null then return jsonb_build_object('result', 'ignored', 'notify', false); end if;
  if v_err = '' then v_err := 'other'; end if;
  if p_result = 'ok' then
    if r.last_sent_at is null or r.last_sent_at < now() - interval '1 minute' or r.last_error is not null then
      update public.studio_mail_accounts a set last_sent_at = now(), last_error = null, paused_until = null, updated_at = now() where a.org_id = p_org; end if;
  elsif p_result = 'wait' then
    update public.studio_mail_accounts a set last_error = v_err, paused_until = now() + make_interval(mins => least(greatest(coalesce(p_minutes, 60), 5), 1440)),
           updated_at = now() where a.org_id = p_org;
  elsif p_result = 'broken' then
    v_notify := r.notified_at is null;
    update public.studio_mail_accounts a set status = 'error', last_error = v_err, notified_at = coalesce(a.notified_at, now()), updated_at = now() where a.org_id = p_org;
  else raise exception 'bad_result' using errcode = '22023'; end if;
  return jsonb_build_object('result', p_result, 'notify', v_notify, 'email', r.email,
    'to', case when v_notify then (select u.email from auth.users u where u.id = r.connected_by) end);
end $$;

-- ---- 4) free-trial deletion lists (0184): the mailbox row is a setting (kept), open tickets go (exact-text edits) -----------
do $$ declare v_def text; q text := chr(39);
begin
  if to_regprocedure('public._tr184_purge_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_purge_tables()'::regprocedure);
    if position(q || 'studio_mail_oauth_states' || q in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, q || 'notifications' || q, ''))) / length(q || 'notifications' || q) <> 1 then
        raise notice '0477: _tr184_purge_tables has an unexpected body - left unchanged';
      else execute replace(v_def, q || 'notifications' || q, q || 'notifications' || q || ', ' || q || 'studio_mail_oauth_states' || q); end if;
    end if;
  end if;
  if to_regprocedure('public._tr184_keep_tables()') is not null then
    v_def := pg_get_functiondef('public._tr184_keep_tables()'::regprocedure);
    if position(q || 'studio_mail_accounts' || q in v_def) = 0 then
      if (length(v_def) - length(replace(v_def, q || 'hq_security_notices' || q, ''))) / length(q || 'hq_security_notices' || q) <> 1 then
        raise notice '0477: _tr184_keep_tables has an unexpected body - left unchanged';
      else execute replace(v_def, q || 'hq_security_notices' || q, q || 'hq_security_notices' || q || ', ' || q || 'studio_mail_accounts' || q); end if;
    end if;
  end if;
end $$;

-- ---- 5) grants -----------------------------------------------------------------------------------------------------------
do $$ declare f text; t text; rl text;
begin
  foreach t in array array['studio_mail_accounts', 'studio_mail_oauth_states'] loop
    execute format('revoke all on public.%I from public', t);
    foreach rl in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = rl) then execute format('revoke all on public.%I from %I', t, rl); end if; end loop;
  end loop;
  foreach f in array array['studio_mail_org()', 'studio_mail_begin()', 'studio_mail_disconnect()', 'my_studio_mail()', '_r304_hash(text)',
      'studio_mail_state_open(text, uuid, text, text)', 'studio_mail_state_take(text, uuid, uuid)', 'studio_mail_save(uuid, uuid, text, text)',
      'studio_mail_orgs()', 'studio_mail_creds(uuid)', 'studio_mail_mark(uuid, timestamptz, text, text, int)'] loop
    execute format('revoke all on function public.%s from public', f);
    foreach rl in array array['anon', 'authenticated', 'service_role'] loop
      if exists (select 1 from pg_roles where rolname = rl) then execute format('revoke all on function public.%s from %I', f, rl); end if; end loop;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    foreach f in array array['studio_mail_org()', 'studio_mail_begin()', 'studio_mail_disconnect()', 'my_studio_mail()'] loop
      execute format('grant execute on function public.%s to authenticated', f); end loop; end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    foreach f in array array['studio_mail_state_open(text, uuid, text, text)', 'studio_mail_state_take(text, uuid, uuid)', 'studio_mail_save(uuid, uuid, text, text)',
        'studio_mail_orgs()', 'studio_mail_creds(uuid)', 'studio_mail_mark(uuid, timestamptz, text, text, int)'] loop
      execute format('grant execute on function public.%s to service_role', f); end loop; end if;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (477, '0477_r304_studio_gmail') on conflict (num) do nothing; end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true -------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 both tables exist and are locked (row security on)', coalesce((select bool_and(t.relrowsecurity) and count(*) = 2 from pg_class t
      where t.oid in (to_regclass('public.studio_mail_accounts'), to_regclass('public.studio_mail_oauth_states'))), false)),
  ('02 no page can read them', not has_table_privilege('authenticated', 'public.studio_mail_accounts', 'select')
      and not has_table_privilege('authenticated', 'public.studio_mail_oauth_states', 'select')
      and not has_table_privilege('anon', 'public.studio_mail_accounts', 'select')),
  ('03 starting asks for a fresh two-step code and refuses a free trial', position('_r285_step_up' in pg_get_functiondef('public.studio_mail_begin()'::regprocedure)) > 0
      and position('trial_send_blocked' in pg_get_functiondef('public.studio_mail_begin()'::regprocedure)) > 0),
  ('04 the key can be read by the server only', has_function_privilege('service_role', 'public.studio_mail_creds(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.studio_mail_creds(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.studio_mail_creds(uuid)', 'execute')),
  ('05 signed-in people may open the box, anon may not', has_function_privilege('authenticated', 'public.my_studio_mail()', 'execute')
      and not has_function_privilege('anon', 'public.my_studio_mail()', 'execute')),
  ('06 the secure key store (Vault) is there', to_regclass('vault.secrets') is not null)
) c(item, ok);
commit;
