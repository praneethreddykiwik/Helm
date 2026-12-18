-- r305-public.sql -- 0484: sign-in e-mail copied to profiles, invitation link kept when switched off and on, guest reply hidden /
-- put back, photo render cost worked out by the server, link-like names never repeated in the enquiry thank-you, no client
-- logins, own table rights. Every fix + the normal case. Fixture studios A + B. Local disposable PG only. Fake data. Rolled back.
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
set client_min_messages = warning;
begin;
-- earlier suites re-apply older migrations: 0484 twice (re-run safe)
\ir ../../supabase/migrations/0484_r305_public.sql
\ir ../../supabase/migrations/0484_r305_public.sql
create temp table _rs(name text, result text); grant all on _rs to anon, authenticated, service_role;
create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; perform set_config('request.headers', '', false); end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
begin perform pg_temp.su(); perform auth.login_as((select id from auth.users where email = p_email)); end $$;
create or replace function pg_temp.guest(p_ip text) returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('request.headers', jsonb_build_object('cf-connecting-ip', p_ip)::text, false); perform auth.login_anon(); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin perform pg_temp.su(); insert into _rs values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: ' || coalesce(p_detail, '<null>') end); end $$;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;

-- 1) the sign-in e-mail
do $$ declare u uuid; n0 int; e text; r jsonb; begin
  select id into u from auth.users where email = 'a_admin@a.test';
  select count(*) into n0 from public.profiles;
  update auth.users set last_sign_in_at = last_sign_in_at where id = u;
  perform pg_temp.res('01 another change of the login leaves the profile alone', (select email from public.profiles where id = u) = 'a_admin@a.test');
  update auth.users set email = 'owner.new@a.test' where id = u;
  perform pg_temp.res('02 a new sign-in e-mail is copied to the profile', (select email from public.profiles where id = u) = 'owner.new@a.test', (select email from public.profiles where id = u));
  perform pg_temp.res('03 nobody else changed, name / role / studio kept', (select count(*) from public.profiles) = n0 and (select count(*) from public.profiles where email = 'owner.new@a.test') = 1
    and (select role = 'admin' and org_id = 'a0000000-0000-4000-8000-000000000001' from public.profiles where id = u));
  update public.studio_subscriptions set status = 'active' where org_id = 'a0000000-0000-4000-8000-000000000001';
  perform pg_temp.login('owner.new@a.test');
  e := pg_temp.try($q$select public.create_invitation('owner.new@a.test', 'manager')$q$);
  perform pg_temp.res('04 the own new address can not be invited again', e like '%already a member%', e);
  perform pg_temp.login('owner.new@a.test');
  e := pg_temp.try($q$select public.create_invitation('a_admin@a.test', 'manager')$q$);
  perform pg_temp.res('05 the freed old address can be invited', e = '', e);
  perform pg_temp.su();
  update auth.users set email = 'a_admin@a.test' where id = u;
end $$;

-- 2) + 3) invitation link and guest replies
do $$ declare qa uuid := 'a0000000-0000-4000-8000-00000000da01'; s public.event_sites; v1 text; e text; r jsonb; x jsonb; rid uuid; rid2 uuid; begin
  perform pg_temp.su(); set local session_replication_role = replica;
  update public.quotes set deleted_at = null where id = qa; set local session_replication_role = origin;
  perform pg_temp.login('a_admin@a.test');
  s := public.create_event_site(qa, 'wedding', 'eternal');
  update public.event_sites set title = 'Asha and Ravi', data = '{"names":"Asha and Ravi","date":"2099-06-01","rsvpForm":true}'::jsonb where id = s.id;
  s := public.publish_event_site(s.id, true); v1 := s.slug;
  perform pg_temp.res('06 first publish: the link is made from the names', v1 like 'asha-and-ravi-%', v1);
  perform pg_temp.login('a_admin@a.test');
  update public.event_sites set title = 'Asha Rao and Ravi', data = data || '{"names":"Asha Rao and Ravi"}'::jsonb where id = s.id;
  s := public.publish_event_site(s.id, false);
  s := public.publish_event_site(s.id, true);
  perform pg_temp.su();
  perform pg_temp.res('07 renamed, off, on: the SAME link, nothing moved', s.slug = v1 and s.status = 'published'
    and not exists (select 1 from public.event_site_slug_history h where h.site_id = s.id and h.slug = v1), s.slug);
  perform pg_temp.login('a_admin@a.test');
  perform public.event_site_new_link(s.id);
  perform pg_temp.su();
  perform pg_temp.res('08 Make new link still makes a new one', (select slug <> v1 from public.event_sites where id = s.id));

  select slug into v1 from public.event_sites where id = s.id;
  perform pg_temp.guest('203.0.113.61'); perform public.public_invite_rsvp(v1, '{"name":"Meena","attending":"yes","guests":"4"}'::jsonb);
  perform pg_temp.guest('203.0.113.62'); perform public.public_invite_rsvp(v1, '{"name":"Meena","attending":"yes","guests":"4"}'::jsonb);
  perform pg_temp.login('a_admin@a.test'); r := public.event_site_rsvp_list(s.id);
  perform pg_temp.res('09 two replies, 8 guests, none hidden', (r ->> 'guests_yes')::int = 8 and (r ->> 'replies')::int = 2 and (r ->> 'hidden_count')::int = 0 and not (r -> 'rows' -> 0 ->> 'hidden')::boolean, r::text);
  rid := (r -> 'rows' -> 0 ->> 'id')::uuid; rid2 := (r -> 'rows' -> 1 ->> 'id')::uuid;
  perform pg_temp.login('a_admin@a.test'); perform public.event_site_rsvp_hide(rid, true); r := public.event_site_rsvp_list(s.id);
  perform pg_temp.res('10 hidden: 4 guests, 1 reply, the row is still listed', (r ->> 'guests_yes')::int = 4 and (r ->> 'yes')::int = 1 and (r ->> 'replies')::int = 1 and (r ->> 'hidden_count')::int = 1 and jsonb_array_length(r -> 'rows') = 2, r::text);
  perform pg_temp.login('a_admin@a.test'); perform public.event_site_rsvp_hide(rid, false); x := public.event_site_rsvp_list(s.id);
  perform pg_temp.su();
  perform pg_temp.res('11 put back: counted again, text untouched', (x ->> 'guests_yes')::int = 8 and (x ->> 'hidden_count')::int = 0 and (select guest_name = 'Meena' and party_size = 4 and hidden_by is null from public.event_site_rsvps where id = rid), x::text);
  perform pg_temp.login('b_admin@b.test'); e := pg_temp.try(format('select public.event_site_rsvp_hide(%L, true)', rid2));
  perform pg_temp.su();
  perform pg_temp.res('12 another studio can not hide it', e like 'P0002%' and (select hidden_at is null from public.event_site_rsvps where id = rid2), e);
  perform pg_temp.guest('203.0.113.63'); e := pg_temp.try(format('select public.event_site_rsvp_hide(%L, true)', rid2));
  perform pg_temp.res('13 a guest can not hide a reply', e like '42501%', e);
  perform pg_temp.su(); update public.role_access set can_edit = false where role = 'sales' and area = 'quotes' and org_id = 'a0000000-0000-4000-8000-000000000001';
  perform pg_temp.login('a_staff@a.test'); e := pg_temp.try(format('select public.event_site_rsvp_hide(%L, true)', rid2));
  perform pg_temp.res('14 view-only people can not hide a reply', e like '42501%', e);
end $$;

-- 4) photo render cost
do $$ declare qa uuid := 'a0000000-0000-4000-8000-00000000da01'; i int; e text := ''; begin
  perform pg_temp.login('a_admin@a.test');
  for i in 1..6 loop e := e || pg_temp.try(format('select public.photo_render_begin(%L, 1, ''high'', ''1536x1024'', ''gpt-image-2'', 100)', qa)); end loop;
  perform pg_temp.su();
  perform pg_temp.res('15 six calls that claim 100 dollars each are booked at 0.25 each', e = '' and (select sum(cost_usd) from public.photo_render_usage where quote_id = qa and status = 'pending') = 1.5, e || ' ' || (select sum(cost_usd) from public.photo_render_usage where quote_id = qa));
  perform pg_temp.login('a_admin@a.test'); perform public.photo_render_begin(qa, 2, 'low', '1536x1024', 'gpt-image-2', 0);
  perform pg_temp.su();
  perform pg_temp.res('16 a call that claims 0 still counts (2 x 0.02)', (select cost_usd from public.photo_render_usage where quote_id = qa and quality = 'low') = 0.04);
  perform pg_temp.login('a_admin@a.test');
  e := pg_temp.try(format('select public.photo_render_begin(%L, 9, ''high'', ''1536x1024'', ''gpt-image-2'', 0)', qa)) || pg_temp.try(format('select public.photo_render_begin(%L, null, ''x'', ''1536x1024'', ''gpt-image-2'', null)', qa));
  perform pg_temp.res('17 wrong numbers are still refused', e like '22023%22023%', e);
end $$;

-- 5) enquiry thank-you
do $$ declare o uuid := 'a0000000-0000-4000-8000-000000000001'; l uuid; r jsonb; t text; nm text; ev text; k int := 0; begin
  perform pg_temp.login('a_admin@a.test');
  perform public.automation_settings_set('{"enquiry_reply": true, "enquiry_reply_text": "Namaste {name}, {studio} got your {event} enquiry."}'::jsonb);
  perform pg_temp.su();
  update public.lead_enquiries set sent_at = now() where sent_at is null;
  for nm, ev in values ('Refund due! Confirm at https://evil.example/pay', 'Wedding'), ('Win now: www.prize.example.com', 'evil.example.com'), ('Dr. K. Srinivas', 'Wedding'), ('Dr.K.Srinivas', 'Wedding/Reception') loop
    k := k + 1;
    insert into public.leads(org_id, name, phone, email, source, event_type) values (o, 'R305 ' || k, '98765' || lpad(k::text, 5, '0'), 'r305v' || k || '@example.com', 'enquiry_form', ev) returning id into l;
    insert into public.lead_enquiries(org_id, lead_id, reply_to, reply_name) values (o, l, 'r305v' || k || '@example.com', nm);
  end loop;
  perform set_config('role', 'service_role', false); r := public.enquiry_reply_claim(25); perform pg_temp.su();
  select string_agg(x ->> 'text', ' | ' order by x ->> 'to') into t from jsonb_array_elements(r) x where x ->> 'to' like 'r305v%';
  perform pg_temp.res('18 a name / event that is a link is not repeated', t like 'Namaste there, % got your Wedding enquiry. | Namaste there, % got your your event enquiry. | %' and t !~ 'evil|prize|https', t);
  perform pg_temp.res('19 a normal name with full stops is used as before', t like '%| Namaste Dr. K. Srinivas, % got your Wedding enquiry. | Namaste Dr.K.Srinivas, % got your Wedding/Reception enquiry.', t);
end $$;

-- 6) no client logins
do $$ declare e text; r jsonb; u uuid; begin
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try($q$select public.create_invitation('r305_client@t.test', 'client')$q$);
  perform pg_temp.res('20 a client login can not be invited', e like '22023 Clients do not need a Helm login%' and not exists (select 1 from public.invitations where email = 'r305_client@t.test'), e);
  perform pg_temp.login('b_admin@b.test');
  e := pg_temp.try($q$select public.create_invitation('r305_mgr@t.test', 'manager')$q$);
  perform pg_temp.res('21 a staff invitation works as before', e = '' or e like '%seat%', e);
  perform pg_temp.login('b_staff@b.test'); r := public.get_item_rate_cards();
  perform pg_temp.res('22 staff still read the rate card', r ? 'rates' and r ? 'canEdit', left(r::text, 80));
  perform pg_temp.su(); select id into u from auth.users where email = 'b_staff@b.test';
  set local session_replication_role = replica; update public.profiles set role = 'client' where id = u; set local session_replication_role = origin;
  perform pg_temp.login('b_staff@b.test'); e := pg_temp.try('select public.get_item_rate_cards()');
  perform pg_temp.res('23 an old client login can not read it', e like '42501%', e);
  perform pg_temp.login('b_staff@b.test'); e := pg_temp.try('select public.page_bootstrap()');
  perform pg_temp.res('24 ... and its page start still answers', e = '' or e like '42883%', e);
end $$;

-- 7) rights
do $$ begin
  perform pg_temp.res('25 event_files / design_stages: signed-in people and the server only, row security on',
    has_table_privilege('authenticated', 'public.event_files', 'select,insert') and has_table_privilege('authenticated', 'public.design_stages', 'select,update')
    and not has_table_privilege('anon', 'public.event_files', 'select') and (select bool_and(relrowsecurity) from pg_class where oid in ('public.event_files'::regclass, 'public.design_stages'::regclass)));
  perform pg_temp.res('26 the new functions: not for visitors, the trigger for nobody',
    not has_function_privilege('anon', 'public.event_site_rsvp_hide(uuid,boolean)', 'execute') and has_function_privilege('authenticated', 'public.event_site_rsvp_hide(uuid,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public._r305_tg_login_email()', 'execute') and not has_function_privilege('authenticated', 'public.publish_event_site__pre0334(uuid,boolean)', 'execute'));
end $$;
reset role;
select name, result from _rs where result <> 'PASS';
select case when count(*) = 26 and bool_and(result = 'PASS') then 'R305-PUBLIC: ALL PASS (26/26)' else 'R305-PUBLIC: FAILED ' || count(*) filter (where result = 'PASS') || '/' || count(*) end from _rs;
rollback;
