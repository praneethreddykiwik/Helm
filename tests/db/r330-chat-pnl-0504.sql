-- r330-chat-pnl-0504.sql - R330 speed round 2: chat page / unread counts / profit report (0504). Proves: (1) applied twice, three new
-- read-only (STABLE) definer functions with an empty search_path, signed-in only (anon refused), nothing else changed; (2) CHAT PAGE:
-- chat_conversation_page answers exactly the rows (every column, same order) the chat page reads today through the chat_msg_sel rule -
-- newest page, the page before a message (also on a timestamp tie), re-sync "since" - for a member, a non-member, the broadcast, a DM,
-- another studio, a client login (none) and signed out (no execute); deleted messages stay as before; (3) UNREAD: chat_unread_counts
-- lists exactly the chats the rule lets the person read, with unread (the bell's rule) / unread_any (the chat list's rule) counted from
-- the person's read mark = the same counts over the rule's rows with no cap (130 unread counted as 130, not 80 / 60), the newest
-- message / members / newest event card among the newest 80 = what the page drew from its own reads; (4) PROFIT REPORT:
-- business_pnl_fast = business_pnl byte for byte (same text) on the R212 seed + cancelled events + events on the same day, for the
-- admin, a manager, a sales login without the Business area (the same error), another studio's admin, many periods (open, wide,
-- narrow, one day, empty, reversed / too long = the same error), with the "count cancelled events" setting off and on; (5) reading
-- writes nothing. Local disposable PG only. Fake data only. Rolled back.
set client_min_messages = warning;
begin;
create temp table _rm(name text, result text); grant all on _rm to anon, authenticated, service_role;
create temp table _rkv(k text primary key, v text); grant all on _rkv to anon, authenticated, service_role;

create or replace function pg_temp.su() returns void language plpgsql as $$
begin execute 'reset role'; perform auth.logout(); execute 'reset role'; end $$;
create or replace function pg_temp.login(p_email text) returns void language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email, 'aal', 'aal1')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.anon() returns void language plpgsql as $$
begin perform pg_temp.su(); perform set_config('role', 'anon', false); end $$;
create or replace function pg_temp.res(p_name text, p_ok boolean, p_detail text default '') returns void language plpgsql as $$
begin insert into _rm values (p_name, case when coalesce(p_ok, false) then 'PASS' else 'FAIL: '||coalesce(p_detail,'') end); end $$;
grant execute on function pg_temp.res(text, boolean, text) to anon, authenticated, service_role;
create or replace function pg_temp.try(p_sql text) returns text language plpgsql as $$
begin execute p_sql; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
grant execute on function pg_temp.try(text) to anon, authenticated, service_role;
create or replace function pg_temp.j(p_sql text) returns jsonb language plpgsql as $$
declare v jsonb; begin execute p_sql into v; return v; exception when others then return jsonb_build_object('err', sqlstate || ' ' || sqlerrm); end $$;
grant execute on function pg_temp.j(text) to anon, authenticated, service_role;
create or replace function pg_temp.put(p_k text, p_v text) returns void language plpgsql as $$
begin insert into _rkv values (p_k, p_v) on conflict (k) do update set v = excluded.v; end $$;
grant execute on function pg_temp.put(text, text) to anon, authenticated, service_role;
create or replace function pg_temp.get(p_k text) returns text language sql as $$ select v from _rkv where k = p_k $$;
grant execute on function pg_temp.get(text) to anon, authenticated, service_role;
create or replace function pg_temp.member(p_email text, p_role text, p_org uuid) returns uuid language plpgsql as $$
declare u uuid; begin
  perform pg_temp.su(); select id into u from auth.users where email = p_email;
  if u is null then u := auth.seed_user(p_email); end if;
  insert into public.profiles(id, email, role, org_id, must_change_password, created_at) values (u, p_email, p_role, p_org, false, now())
    on conflict (id) do update set org_id = excluded.org_id, role = excluded.role;
  return u;
end $$;
create or replace function pg_temp.rows_hash() returns text language sql as $$
  select md5(coalesce((select string_agg(to_jsonb(k)::text, ',' order by k.id) from public.event_costs k), '')
          || coalesce((select string_agg(to_jsonb(b)::text, ',' order by b.id) from public.vendor_bills b), '')
          || coalesce((select string_agg(to_jsonb(p)::text, ',' order by p.id) from public.vendor_payouts p), '')
          || coalesce((select string_agg(to_jsonb(p)::text, ',' order by p.id) from public.quote_payments p), '')
          || coalesce((select string_agg(to_jsonb(s)::text, ',' order by s.id) from public.event_pnl_snapshots s), '')
          || coalesce((select count(*)::text from public.audit_log), '')) $$;
-- calls of a function in THIS transaction so far (track_functions = all)
create or replace function pg_temp.calls(p_fn text) returns bigint language sql as $$
  select coalesce(pg_stat_get_xact_function_calls(to_regprocedure(p_fn)), 0) $$;
grant execute on function pg_temp.calls(text) to anon, authenticated, service_role;

-- ---- setup (the R212 seed from r249-money-once-0431.sql, unchanged): 40 busy events in studio A (6 closed + frozen, 1 closed under the legacy rules), 8 in studio B (closed events not frozen) --------
do $$
declare a uuid := 'a0000000-0000-4000-8000-000000000001'; bo uuid := 'b0000000-0000-4000-8000-000000000001';
  o uuid; q uuid; i int; j int; n int; v_ven uuid[]; v_crew uuid[]; v_item uuid[]; bk uuid; b uuid; ch uuid; sh uuid; d date; c uuid;
  rf uuid; v_cut timestamptz;
begin
  perform pg_temp.member('r212_mgr@a.test', 'manager', a);
  perform pg_temp.member('r212_coord@a.test', 'planner', a);   -- R330 merge: 'coordinator' is refused once an earlier suite has removed the retired roles (run-all order)
  perform pg_temp.su();
  update public.organizations set timezone = 'Asia/Kolkata' where id in (a, bo);
  insert into public.money_settings(org_id, freeze_closed) values (bo, false) on conflict (org_id) do update set freeze_closed = false;
  insert into public.app_config(org_id, key, value) values (a, 'crew', '{"payBasis":"day","dayHours":8}'::jsonb) on conflict do nothing;
  foreach o in array array[a, bo] loop
    v_ven := '{}'; v_crew := '{}'; v_item := '{}';
    for i in 1..12 loop
      insert into public.vendors(name, category, org_id) values ('R212 vendor ' || i,
        (array['Catering','Decor','Sound','Venue','Transport','Furniture','Florist','Lights'])[1 + i % 8], o) returning id into c;
      v_ven := v_ven || c;
    end loop;
    for i in 1..30 loop
      insert into public.crew_members(name, phone, day_rate, org_id) values ('R212 crew ' || i, '+9197' || lpad((i + case when o = a then 0 else 100 end)::text, 8, '0'),
        case when i % 13 = 0 then null else 800 + (i % 7) * 100 end, o) returning id into c;
      v_crew := v_crew || c;
    end loop;
    for i in 1..20 loop
      insert into public.inventory_items(name, category, total_qty, unit_cost, org_id)
        values ('R212 item ' || i, (array['Chairs','Lights','Linen','Glassware','Decor'])[1 + i % 5], 500, case when i % 11 = 0 then 0 else 50 + i end, o) returning id into c;
      v_item := v_item || c;
    end loop;
    n := case when o = a then 40 else 8 end;
    for i in 1..n loop
      d := current_date - 60 + i * 3;
      insert into public.quotes(code, title, status, lifecycle_stage, client, pricing, current_version, approval_status, org_id, event_date, created_at, updated_at)
        values ('R212-' || case when o = a then 'A' else 'B' end || lpad(i::text, 3, '0'), 'R212 event ' || i, 'confirmed', 'settlement',
                jsonb_build_object('name', 'Client ' || i),
                jsonb_build_object('subtotal', 400000 + i * 1000, 'discount', 0, 'gstPct', 18, 'total', round((400000 + i * 1000) * 1.18)), 1, 'approved', o, d,
                now() - interval '300 days', now())
        returning id into q;
      for j in 1..8 loop
        insert into public.event_resources(quote_id, vendor_id, kind, label, cost, advance, status, contract, org_id, created_at)
          values (q, v_ven[1 + (i + j) % 12], (array['catering','decor','sound','venue','transport','furniture','flowers','lights'])[j], 'Booking ' || j,
                  10000 + j * 2500, case when j % 3 = 0 then 2000 end,
                  (array['booked','confirmed','enquiry','delivered','cancelled','confirmed','booked','confirmed'])[j], j % 2 = 0, o, d - 40 + j) returning id into bk;
        insert into public.event_costs(quote_id, category, description, kind, estimated, actual, booking_id, org_id, requirement_key, created_at)
          values (q, (array['Catering','Decor','Sound','Venue','Transport','Furniture','Florist','Lights'])[j], 'Line for booking ' || j, 'vendor',
                  9000 + j * 2500, case when j % 4 = 0 then 11000 + j * 2500 end, bk, o, case when j = 1 then 'std:catering' end, d - 45 + j);
        if j % 4 <> 3 then
          insert into public.vendor_bills(quote_id, booking_id, vendor_id, bill_no, bill_date, amount, gst_amount, gst_claimable, due_date, status, void_reason, org_id, created_at)
            values (q, bk, v_ven[1 + (i + j) % 12], 'B' || i || '-' || j, d - 5, 11800 + j * 2950, case when j % 3 <> 0 then 1800 + j * 450 end,
                    case when j = 5 then false end, d + 10, case when j = 7 then 'void' else 'open' end, case when j = 7 then 'wrong bill' end, o,
                    (d - 5)::timestamptz + interval '10 hours') returning id into b;
          insert into public.vendor_payouts(bill_id, org_id, amount, paid_on, method, source) values (b, o, 4000, d - 3, 'upi', case when j % 3 = 0 then 'advance' end);
          if j % 2 = 0 then
            insert into public.vendor_payouts(bill_id, org_id, amount, paid_on, method, source, tds_section) values (b, o, 300, d, 'tds', 'tds', '194C');
          end if;
        end if;
      end loop;
      for j in 1..3 loop
        insert into public.vendor_bills(quote_id, vendor_id, bill_no, bill_date, description, amount, gst_amount, due_date, status, org_id, created_at)
          values (q, v_ven[1 + (i * 3 + j) % 12], 'L' || i || '-' || j, d, 'Loose bill ' || j || ' generator', 5000 + j * 1000 + (i % 4) * 4000,
                  case when j = 2 then 900 end, d + 5, 'open', o, d::timestamptz + interval '12 hours');
      end loop;
      for j in 1..12 loop
        insert into public.event_costs(quote_id, category, description, kind, estimated, actual, org_id, requirement_key, crew_covered, created_at)
          values (q, (array['Logistics','Staff','Misc','Decor','Transport','Contingency'])[1 + j % 6], 'Budget line ' || j,
                  case when j % 4 = 0 then 'vendor' else 'other' end, case when j = 9 then 0 else 1000 * j end, case when j % 3 = 0 then 1100 * j end, o,
                  case when j = 6 then 'std:contingency' when j = 2 then 'std:staff' end, j = 2,
                  case when j > 10 then d::timestamptz + interval '13 hours' else d - 30 end);
      end loop;
      for j in 1..10 loop
        c := v_crew[1 + (i * 10 + j) % 30];
        insert into public.event_tasks(quote_id, category, title, crew_id, status, org_id, responded_at)
          values (q, 'setup', 'Task ' || j, c, (array['accepted','assigned','in_progress','completed','rejected'])[1 + j % 5], o, case when j % 2 = 0 then now() end);
        insert into public.event_tasks(quote_id, category, title, status, org_id) values (q, 'prep', 'Unassigned task ' || j, 'unassigned', o);
        insert into public.event_day(quote_id, kind, who, ref_id, status, org_id)
          values (q, 'arrival', 'Crew', c, (array['arrived','left','no_show','expected'])[1 + j % 4], o);
        if j % 3 = 0 then
          insert into public.crew_checkins(org_id, quote_id, crew_id, work_day, check_in_at, check_out_at)
            values (o, q, c, d, d::timestamptz + interval '8 hours', case when j % 2 = 0 then d::timestamptz + interval '17 hours' end);
        end if;
        if j % 4 = 0 then
          insert into public.crew_wage_confirmations(org_id, quote_id, crew_id, days, hours, ot_hours, allowance) values (o, q, c, 1, 9, 1, 200);
        end if;
      end loop;
      insert into public.open_shifts(org_id, quote_id, title, shift_date, start_time, end_time, wage, wage_basis, status)
        values (o, q, 'Extra hands', d, '09:00', '18:00', 150, case when i % 2 = 0 then 'hour' else 'day' end, 'closed') returning id into sh;
      insert into public.open_shift_claims(org_id, shift_id, quote_id, crew_id, status, decided_at) values (o, sh, q, v_crew[1 + (i * 10 + 1) % 30], 'approved', now());
      for j in 1..4 loop
        insert into public.expense_claims(quote_id, who, description, amount, status, org_id, created_at)
          values (q, 'Staff ' || j, 'Petty ' || j, 500 * j, (array['pending','approved','paid','rejected'])[j], o, d::timestamptz + interval '15 hours');
      end loop;
      insert into public.change_requests(quote_id, title, price_delta, cost_delta, status, org_id)
        values (q, 'Extra lights', 11800, 6000, 'approved', o), (q, 'More chairs', 2000, 900, 'requested', o);
      insert into public.event_refunds(quote_id, kind, amount, reason, status, org_id)
        values (q, 'refund', 3000, 'Short delivery', case when i % 2 = 0 then 'processed' else 'pending' end, o);
      for j in 1..3 loop
        insert into public.quote_payments(quote_id, amount, status, paid_at, org_id, provider, method, simulated, receipt_no)
          values (q, 100000 + (i % 3) * 20000, 'paid', d::timestamptz - (j * interval '20 days'), o, 'manual', 'bank', false, 'R212-' || i || '-' || j);
        insert into public.payment_milestones(quote_id, label, amount, status, seq, due_date, org_id)
          values (q, 'Part ' || j, round((400000 + i * 1000) * 1.18 / 3), case when j = 1 then 'paid' else 'due' end, j, d - 30 + j * 15, o);
      end loop;
      if i % 5 = 0 then insert into public.client_tds(org_id, quote_id, amount, section, rate) values (o, q, 8000, '194C', 2); end if;
      if i % 7 = 0 then insert into public.money_corrections(org_id, quote_id, category, amount, reason) values (o, q, 'food', 1500, 'Extra plates'); end if;
      for j in 1..6 loop
        insert into public.inventory_reservations(item_id, quote_id, qty, status, org_id) values (v_item[1 + (i * 6 + j) % 20], q, 10 + j, 'reserved', o);
      end loop;
      for j in 1..5 loop
        insert into public.inventory_checkouts(item_id, quote_id, qty_out, issued_to, qty_in, status, org_id, written_off, qty_used)
          values (v_item[1 + (i * 5 + j) % 20], q, 20, 'Crew', 17, 'returned', o, case when j % 2 = 0 then 3 else 0 end, case when j = 4 then 1 else 0 end)
          returning id into ch;
        if j = 2 then
          insert into public.inventory_stock_events(org_id, checkout_id, item_id, quote_id, kind, qty, amount)
            values (o, ch, v_item[1 + (i * 5 + j) % 20], q, 'repaired', 1, 250);
          insert into public.inventory_stock_events(org_id, checkout_id, item_id, quote_id, kind, qty)
            values (o, ch, v_item[1 + (i * 5 + j) % 20], q, 'found', 1);
        end if;
        if j = 4 and i % 3 = 0 then
          insert into public.event_refunds(quote_id, kind, amount, reason, status, org_id) values (q, 'recovery', 400, 'Broken glasses', 'processed', o) returning id into rf;
          insert into public.inventory_stock_events(org_id, checkout_id, item_id, quote_id, kind, qty, amount, refund_id)
            values (o, ch, v_item[1 + (i * 5 + j) % 20], q, 'charge_client', 1, 400, rf);
        end if;
      end loop;
    end loop;
  end loop;
  -- closed events: the close trigger freezes the P&L (studio B does not freeze); one studio A event closed before the r21 rules
  select r.effective_at into v_cut from public.helm_money_rules r where r.rule = 'r21-ledger';
  for q in select x.id from public.quotes x where x.org_id = a and x.code like 'R212-A%' order by x.code limit 7 loop
    insert into public.event_closure(quote_id, closed_at, org_id) values (q, now(), a);
  end loop;
  update public.event_closure c set closed_at = coalesce(v_cut, now()) - interval '1 day'
   where c.quote_id = (select x.id from public.quotes x where x.code = 'R212-A001' and x.org_id = a);
  for q in select x.id from public.quotes x where x.org_id = bo and x.code like 'R212-B%' order by x.code limit 2 loop
    insert into public.event_closure(quote_id, closed_at, org_id) values (q, now(), bo);
  end loop;
  -- a later rate change on a frozen event: the live figure moves, the frozen one does not
  update public.crew_members set day_rate = coalesce(day_rate, 0) + 700
   where org_id = a and id in (select t.crew_id from public.event_tasks t join public.quotes x on x.id = t.quote_id where x.code = 'R212-A003' and t.crew_id is not null);
  perform pg_temp.put('h0', pg_temp.rows_hash());
end $$;

-- ---- the migration, twice ------------------------------------------------------------------------------------------------------

-- ---- chat + more money test data ------------------------------------------------------------------------------------------------
do $$
declare a uuid := 'a0000000-0000-4000-8000-000000000001'; bo uuid := 'b0000000-0000-4000-8000-000000000001';
  adm uuid; stf uuid; mgr uuid; badm uuid; cli uuid; bc uuid; g uuid := 'a0000000-0000-4000-8000-0000000504c1';
  h uuid := 'a0000000-0000-4000-8000-0000000504c2'; dm uuid := 'a0000000-0000-4000-8000-0000000504c3'; gb uuid := 'b0000000-0000-4000-8000-0000000504c1';
  i int; t0 timestamptz := now() - interval '10 days'; q uuid;
begin
  perform pg_temp.su();
  select id into adm from auth.users where email = 'a_admin@a.test';
  select id into stf from auth.users where email = 'a_staff@a.test';
  select id into mgr from auth.users where email = 'r212_mgr@a.test';
  select id into badm from auth.users where email = 'b_admin@b.test';
  cli := pg_temp.member('r330_client@a.test', 'client', a);
  perform pg_temp.su();
  set local session_replication_role = replica;   -- test rows only: no notice / bell triggers
  select id into bc from public.chat_conversations where org_id = a and kind = 'broadcast';
  if bc is null then bc := 'a0000000-0000-4000-8000-0000000504c9';
    insert into public.chat_conversations (id, org_id, kind, title, created_by) values (bc, a, 'broadcast', 'Everyone', adm); end if;
  insert into public.chat_conversations (id, org_id, kind, title, created_by, quote_id) values
    (g, a, 'group', 'R330 ops', adm, (select x.id from public.quotes x where x.code = 'R212-A010')),
    (h, a, 'group', 'R330 private', mgr, null);
  -- R330 merge: an earlier suite in run-all may have left this pair's DM (one per pair) - this transaction is rolled back
  delete from public.chat_conversations where dm_key = least(adm::text, stf::text) || ':' || greatest(adm::text, stf::text);
  insert into public.chat_conversations (id, org_id, kind, dm_key, created_by) values (dm, a, 'dm', least(adm::text, stf::text) || ':' || greatest(adm::text, stf::text), adm);
  insert into public.chat_conversations (id, org_id, kind, title, created_by) values (gb, bo, 'group', 'R330 B', badm);
  insert into public.chat_members (conversation_id, user_id, org_id, member_role, joined_at) values
    (g, adm, a, 'admin', t0), (g, mgr, a, 'member', t0 + interval '1 minute'), (h, mgr, a, 'admin', t0),
    (dm, adm, a, 'member', t0), (dm, stf, a, 'member', t0), (gb, badm, bo, 'admin', t0);
  -- 130 messages in the ops group from the manager (every 9th deleted, every 25th an event card from the system), 5 on one timestamp
  for i in 1..130 loop
    insert into public.chat_messages (conversation_id, org_id, sender_id, kind, body, meta, deleted, created_at) values
      (g, a, case when i % 25 = 0 then null else mgr end, case when i % 25 = 0 then 'card' else 'text' end,
       case when i % 9 = 0 then null else 'r330 ops ' || i end,
       case when i % 25 = 0 then jsonb_build_object('kind', 'event', 'event_type', 'wedding', 'title', 'Card ' || i) end,
       i % 9 = 0, case when i between 60 and 64 then t0 + interval '60 minutes' else t0 + (i || ' minutes')::interval end);
  end loop;
  -- an event card older than the newest 80 only (the page never saw it): the newest card in the last 80 is the answer
  for i in 1..40 loop
    insert into public.chat_messages (conversation_id, org_id, sender_id, kind, body, created_at) values
      (bc, a, case when i % 2 = 0 then adm else stf end, 'text', 'r330 everyone ' || i, t0 + (i || ' minutes')::interval);
  end loop;
  insert into public.chat_messages (conversation_id, org_id, sender_id, kind, body, created_at) values
    (h, a, mgr, 'text', 'r330 private words', t0), (dm, a, adm, 'text', 'r330 dm 1', t0), (dm, a, stf, 'text', 'r330 dm 2', t0 + interval '1 minute'),
    (gb, bo, badm, 'text', 'r330 studio b', t0);
  -- read marks: the admin read the ops group up to message 30, the manager up to 120; the staff read the broadcast up to 20
  update public.chat_members set last_read_at = t0 + interval '30 minutes' where conversation_id = g and user_id = adm;
  update public.chat_members set last_read_at = t0 + interval '120 minutes' where conversation_id = g and user_id = mgr;
  insert into public.chat_members (conversation_id, user_id, org_id, last_read_at) values (bc, stf, a, t0 + interval '20 minutes');
  update public.chat_conversations c set last_message_at = (select max(m.created_at) from public.chat_messages m where m.conversation_id = c.id)
   where c.id in (g, h, dm, gb, bc);
  -- profit report: three events on one day (order of a tie), two cancelled events with money kept
  for i in 1..3 loop
    insert into public.quotes(code, title, status, lifecycle_stage, client, pricing, current_version, approval_status, org_id, event_date, created_at, updated_at)
      values ('R330-T' || i, 'R330 tie ' || i, 'confirmed', 'settlement', '{"name":"Tie"}', jsonb_build_object('subtotal', 100000 * i, 'discount', 0, 'gstPct', 18, 'total', 118000 * i),
              1, 'approved', a, current_date - 15, now(), now()) returning id into q;
    insert into public.event_costs(quote_id, category, description, kind, estimated, org_id) values (q, 'Decor', 'Tie line', 'other', 5000 * i, a);
  end loop;
  update public.quotes set status = 'cancelled' where org_id = a and code in ('R212-A020', 'R212-A021');
  set local session_replication_role = origin;
end $$;
do $$ begin perform pg_temp.put('h0', pg_temp.rows_hash() || md5(coalesce((select string_agg(to_jsonb(m)::text, ',' order by m.id) from public.chat_messages m), '')
  || coalesce((select string_agg(to_jsonb(m)::text, ',' order by m.conversation_id, m.user_id) from public.chat_members m), '')
  || coalesce((select string_agg(to_jsonb(q)::text, ',' order by q.id) from public.quotes q), ''))); end $$;

-- ---- the migration, twice ------------------------------------------------------------------------------------------------------
set client_min_messages = error;
\ir ../../supabase/migrations/0504_r330_chat_pnl.sql
\ir ../../supabase/migrations/0504_r330_chat_pnl.sql
set client_min_messages = warning;
create or replace function pg_temp.h() returns text language sql as $$
  select pg_temp.rows_hash() || md5(coalesce((select string_agg(to_jsonb(m)::text, ',' order by m.id) from public.chat_messages m), '')
  || coalesce((select string_agg(to_jsonb(m)::text, ',' order by m.conversation_id, m.user_id) from public.chat_members m), '')
  || coalesce((select string_agg(to_jsonb(q)::text, ',' order by q.id) from public.quotes q), '')) $$;

do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('01 applied twice: three read-only definer functions, empty search_path; nothing written',
    (select count(*) = 3 and bool_and(p.prosecdef and p.provolatile = 's' and coalesce(p.proconfig, '{}') @> array['search_path=""']) from pg_proc p
      where p.oid in ('public.chat_conversation_page(uuid,integer,timestamptz,uuid,timestamptz)'::regprocedure,
                      'public.chat_unread_counts(boolean)'::regprocedure, 'public.business_pnl_fast(date,date)'::regprocedure))
    and pg_temp.h() = pg_temp.get('h0'));
  perform pg_temp.res('02 signed-in only: authenticated + service_role may run them, anon and public may not',
    (select bool_and(has_function_privilege('authenticated', f, 'execute') and has_function_privilege('service_role', f, 'execute')
                     and not has_function_privilege('anon', f, 'execute'))
       from unnest(array['public.chat_conversation_page(uuid,integer,timestamptz,uuid,timestamptz)', 'public.chat_unread_counts(boolean)',
                         'public.business_pnl_fast(date,date)']) f));
  perform pg_temp.res('03 business_pnl itself is unchanged (body, grants) and the chat rule still uses chat_can_see',
    position('r189-money-0372' in pg_get_functiondef('public.business_pnl(date,date)'::regprocedure)) > 0
    and position('_fast' in pg_get_functiondef('public.business_pnl(date,date)'::regprocedure)) = 0
    and has_function_privilege('authenticated', 'public.business_pnl(date,date)', 'execute')
    and not has_function_privilege('anon', 'public.business_pnl(date,date)', 'execute')
    and exists (select 1 from pg_policy where polrelid = 'public.chat_messages'::regclass and polcmd in ('r', '*')
                and pg_get_expr(polqual, polrelid) like '%chat_can_see%'));
end $$;

-- ---- D: the chat page = the rows the chat_msg_sel rule shows, for every person and chat --------------------------------------------
-- one person: for every chat of both studios, the RLS read the page did vs the new function (all columns, in order)
create or replace function pg_temp.page_cmp(p_email text) returns text language plpgsql as $$
declare c uuid; v_ids uuid[]; bad text := ''; n int := 0; e text; g text; x record; k int;
begin
  perform pg_temp.su();
  select array_agg(z.id order by z.id) into v_ids from public.chat_conversations z where z.id::text like '%0504c%' or z.kind = 'broadcast';
  perform pg_temp.login(p_email);
  foreach c in array v_ids loop
    foreach k in array array[51, 81, 1, 500] loop
      -- newest page
      select coalesce(string_agg(to_jsonb(m)::text, '|' order by m.created_at desc, m.id desc), '') into e
        from (select * from public.chat_messages m where m.conversation_id = c order by m.created_at desc, m.id desc limit k) m;
      select coalesce(string_agg(to_jsonb(m)::text, '|'), '') into g from public.chat_conversation_page(c, k) m;
      if e is distinct from g then bad := bad || 'page' || k || ':' || c || ' '; end if; n := n + 1;
    end loop;
    -- the page before a message (scroll-up): every 7th message as the cursor, also inside the 5-message timestamp tie
    for x in select m.created_at, m.id from public.chat_messages m where m.conversation_id = c order by m.created_at, m.id loop
      continue when (abs(hashtext(x.id::text)) % 7) <> 0 and x.created_at <> (select min(created_at) from public.chat_messages where conversation_id = c and body = 'r330 ops 60');
      select coalesce(string_agg(to_jsonb(m)::text, '|' order by m.created_at desc, m.id desc), '') into e
        from (select * from public.chat_messages m where m.conversation_id = c and (m.created_at < x.created_at or (m.created_at = x.created_at and m.id < x.id))
               order by m.created_at desc, m.id desc limit 51) m;
      select coalesce(string_agg(to_jsonb(m)::text, '|'), '') into g from public.chat_conversation_page(c, 51, x.created_at, x.id) m;
      if e is distinct from g then bad := bad || 'before:' || c || ' '; end if;
      -- re-sync: everything from that message on, oldest first
      select coalesce(string_agg(to_jsonb(m)::text, '|' order by m.created_at, m.id), '') into e
        from (select * from public.chat_messages m where m.conversation_id = c and m.created_at >= x.created_at order by m.created_at, m.id limit 1000) m;
      select coalesce(string_agg(to_jsonb(m)::text, '|'), '') into g from public.chat_conversation_page(c, 51, null, null, x.created_at) m;
      if e is distinct from g then bad := bad || 'since:' || c || ' '; end if;
      n := n + 2;
    end loop;
  end loop;
  perform pg_temp.su();
  return n || '|' || bad;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

do $$ declare r text; v text; begin
  r := pg_temp.page_cmp('a_admin@a.test');
  perform pg_temp.res('04 admin (member of the ops group + DM): every page / page before / re-sync = the rule''s rows', split_part(r, '|', 2) = '' and split_part(r, '|', 1)::int > 50, r);
  r := pg_temp.page_cmp('a_staff@a.test');
  perform pg_temp.res('05 sales (not in the ops / private groups): only the broadcast + its DM, the same rows as the rule', split_part(r, '|', 2) = '' and split_part(r, '|', 1)::int > 20, r);
  r := pg_temp.page_cmp('r212_mgr@a.test');
  perform pg_temp.res('06 manager (ops + private groups): the same rows as the rule', split_part(r, '|', 2) = '' and split_part(r, '|', 1)::int > 50, r);
  r := pg_temp.page_cmp('b_admin@b.test');
  perform pg_temp.res('07 another studio''s admin: studio A chats give nothing, its own chat the same rows', split_part(r, '|', 2) = '', r);
  perform pg_temp.login('a_staff@a.test');
  v := (select count(*)::text from public.chat_conversation_page('a0000000-0000-4000-8000-0000000504c1', 500)) || '/'
    || (select count(*)::text from public.chat_conversation_page('a0000000-0000-4000-8000-0000000504c2', 500)) || '/'
    || (select count(*)::text from public.chat_conversation_page('b0000000-0000-4000-8000-0000000504c1', 500)) || '/'
    || (select count(*)::text from public.chat_conversation_page(null, 500));
  perform pg_temp.su();
  perform pg_temp.res('08 a non-member gets no row of a group, of another studio''s chat or of no chat', v = '0/0/0/0', v);
  perform pg_temp.login('a_admin@a.test');
  v := (select count(*)::text from public.chat_conversation_page('a0000000-0000-4000-8000-0000000504c1', 500) m where m.deleted) || '/'
    || (select count(*)::text from public.chat_conversation_page('a0000000-0000-4000-8000-0000000504c1', 5000)) || '/'
    || (select count(*)::text from public.chat_conversation_page('a0000000-0000-4000-8000-0000000504c1', 0));
  perform pg_temp.su();
  perform pg_temp.res('09 deleted messages stay (14 of 130), the size is kept between 1 and 1000', v = '14/130/1', v);
  perform pg_temp.login('r330_client@a.test');
  v := (select count(*)::text from public.chat_conversations c cross join lateral public.chat_conversation_page(c.id, 500) m where c.org_id = 'a0000000-0000-4000-8000-000000000001')
    || '/' || (select count(*)::text from public.chat_messages m where m.org_id = 'a0000000-0000-4000-8000-000000000001');
  perform pg_temp.su();
  perform pg_temp.res('10 a client login: no message (as under the rule)', v = '0/0', v);
  perform pg_temp.anon();
  v := pg_temp.try('select count(*) from public.chat_conversation_page(''a0000000-0000-4000-8000-0000000504c1'', 50)');
  perform pg_temp.su();
  perform pg_temp.res('11 signed out: no execute (42501)', v like '42501%', v);
end $$;

-- ---- E: unread counts from the server ----------------------------------------------------------------------------------------------
create or replace function pg_temp.unread_cmp(p_email text) returns text language plpgsql as $$
declare bad text := ''; n int := 0; x record; me uuid; lr timestamptz; e text; g text;
begin
  perform pg_temp.su(); select id into me from auth.users where email = p_email;
  perform pg_temp.login(p_email);
  -- the chats: every conversation the person can read messages of (chat_can_see), nothing else
  select coalesce(string_agg(c.id::text, ',' order by c.id), '') into e from public.chat_conversations c where public.chat_can_see(c.id);
  select coalesce(string_agg(u.conversation_id::text, ',' order by u.conversation_id), '') into g from public.chat_unread_counts(true) u;
  if e is distinct from g then bad := bad || 'set ' || e || ' vs ' || g || ' '; end if;
  for x in select * from public.chat_unread_counts(true) loop
    select k.last_read_at into lr from public.chat_members k where k.conversation_id = x.conversation_id and k.user_id = me;
    -- the bell: from others, not deleted, after my mark (the rule's rows, no cap)
    if x.unread is distinct from (select count(*)::int from public.chat_messages m where m.conversation_id = x.conversation_id
         and m.sender_id <> me and not m.deleted and (lr is null or m.created_at > lr)) then bad := bad || 'unread:' || x.conversation_id || ' '; end if;
    -- the chat list: anything not mine (system cards and deleted ones too), after my mark
    if x.unread_any is distinct from (select count(*)::int from public.chat_messages m where m.conversation_id = x.conversation_id
         and m.sender_id is distinct from me and (lr is null or m.created_at > lr)) then bad := bad || 'any:' || x.conversation_id || ' '; end if;
    if x.last_read_at is distinct from lr then bad := bad || 'mark:' || x.conversation_id || ' '; end if;
    if x.last_message is distinct from (select to_jsonb(m) from public.chat_messages m where m.conversation_id = x.conversation_id order by m.created_at desc, m.id desc limit 1)
      then bad := bad || 'last:' || x.conversation_id || ' '; end if;
    if coalesce(x.last_unread ->> 'id', '') is distinct from coalesce((select m.id::text from public.chat_messages m where m.conversation_id = x.conversation_id
         and m.sender_id <> me and not m.deleted and (lr is null or m.created_at > lr) order by m.created_at desc, m.id desc limit 1), '')
      then bad := bad || 'lastun:' || x.conversation_id || ' '; end if;
    if x.members is distinct from (select coalesce(jsonb_agg(to_jsonb(k) order by k.joined_at, k.user_id), '[]'::jsonb) from public.chat_members k where k.conversation_id = x.conversation_id)
      then bad := bad || 'members:' || x.conversation_id || ' '; end if;
    if x.event_card is distinct from (select to_jsonb(z) from (select * from public.chat_messages m where m.conversation_id = x.conversation_id
         order by m.created_at desc, m.id desc limit 80) z where z.kind = 'card' and z.sender_id is null and z.meta ->> 'kind' = 'event'
         order by z.created_at desc, z.id desc limit 1) then bad := bad || 'card:' || x.conversation_id || ' '; end if;
    if not exists (select 1 from public.chat_conversations c where c.id = x.conversation_id
       and (c.kind, c.title, c.dm_key, c.quote_id, c.last_message_at) is not distinct from (x.kind, x.title, x.dm_key, x.quote_id, x.last_message_at)) then bad := bad || 'conv:' || x.conversation_id || ' '; end if;
    n := n + 1;
  end loop;
  -- without detail: the same counts, no members / newest message / card
  if (select string_agg(u.conversation_id || ':' || u.unread || ':' || u.unread_any || ':' || coalesce(u.last_unread::text, ''), ',' order by u.conversation_id) from public.chat_unread_counts(false) u)
     is distinct from (select string_agg(u.conversation_id || ':' || u.unread || ':' || u.unread_any || ':' || coalesce(u.last_unread::text, ''), ',' order by u.conversation_id) from public.chat_unread_counts(true) u)
     or exists (select 1 from public.chat_unread_counts(false) u where u.members is not null or u.last_message is not null or u.event_card is not null)
    then bad := bad || 'light '; end if;
  perform pg_temp.su();
  return n || '|' || bad;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

do $$ declare r text; v text; begin
  r := pg_temp.unread_cmp('a_admin@a.test');
  perform pg_temp.res('12 admin: the chats it can read, each count / mark / newest / members / card = the rule''s rows', split_part(r, '|', 2) = '' and split_part(r, '|', 1)::int >= 3, r);   -- >= : earlier run-all suites leave studio A chats (the set is still checked = the rule's)
  r := pg_temp.unread_cmp('a_staff@a.test');
  perform pg_temp.res('13 sales: broadcast + DM only, the same answers', split_part(r, '|', 2) = '' and split_part(r, '|', 1)::int >= 2, r);
  r := pg_temp.unread_cmp('r212_mgr@a.test');
  perform pg_temp.res('14 manager: broadcast + both groups, the same answers', split_part(r, '|', 2) = '' and split_part(r, '|', 1) = '3', r);
  r := pg_temp.unread_cmp('b_admin@b.test');
  perform pg_temp.res('15 another studio''s admin: only its own chats', split_part(r, '|', 2) = '', r);
  perform pg_temp.login('a_admin@a.test');
  select string_agg(u.unread || '/' || u.unread_any, ',') into v from public.chat_unread_counts(false) u where u.conversation_id = 'a0000000-0000-4000-8000-0000000504c1';
  perform pg_temp.su();
  -- after message 30: 100 messages; 4 cards (50, 75, 100, 125) from the system, 11 deleted from the manager (36 .. 126 step 9, none a card)
  perform pg_temp.res('16 more than 80 unread are all counted: 85 for the bell (no cards, no deleted), 100 for the chat list', v = '85/100', v);
  perform pg_temp.login('r330_client@a.test');
  v := (select count(*)::text from public.chat_unread_counts(true));
  perform pg_temp.su();
  perform pg_temp.res('17 a client login: no chat', v = '0', v);
  perform pg_temp.anon();
  v := pg_temp.try('select count(*) from public.chat_unread_counts(false)');
  perform pg_temp.su();
  perform pg_temp.res('18 signed out: no execute (42501)', v like '42501%', v);
end $$;

-- ---- F: business_pnl_fast = business_pnl, byte for byte ------------------------------------------------------------------------------
create or replace function pg_temp.pnl_cmp(p_email text) returns text language plpgsql as $$
declare bad text := ''; n int := 0; nev int := 0; p record; o jsonb; f jsonb;
begin
  perform pg_temp.login(p_email);
  for p in select * from (values (null::date, null::date), (current_date - 400, current_date + 400), (current_date - 90, current_date + 90),
      (current_date - 60, current_date + 10), (current_date - 15, current_date - 15), (current_date + 500, current_date + 600),
      (current_date + 10, current_date - 10), (current_date - 1000, current_date + 200), ('2020-01-01'::date, null::date), (null::date, current_date)) v(f, t) loop
    o := pg_temp.j(format('select public.business_pnl(%L, %L)', p.f, p.t));
    f := pg_temp.j(format('select public.business_pnl_fast(%L, %L)', p.f, p.t));
    if o::text is distinct from f::text then bad := bad || coalesce(p.f::text, 'null') || '..' || coalesce(p.t::text, 'null') || ' '; end if;
    n := n + 1; nev := nev + coalesce(jsonb_array_length(o -> 'events'), 0);
  end loop;
  perform pg_temp.su();
  return n || '|' || nev || '|' || bad;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

do $$ declare r text; e text; begin
  r := pg_temp.pnl_cmp('a_admin@a.test');
  perform pg_temp.res('19 admin, 10 periods, cancelled not counted: the same text (events found)', split_part(r, '|', 3) = '' and split_part(r, '|', 2)::int >= 100, r);
  r := pg_temp.pnl_cmp('r212_mgr@a.test');
  perform pg_temp.res('20 manager, 10 periods: the same text (answer or the same error)', split_part(r, '|', 3) = '', r);
  r := pg_temp.pnl_cmp('a_staff@a.test');
  perform pg_temp.res('21 sales without the Business area: the same error every time', split_part(r, '|', 3) = '' and split_part(r, '|', 2) = '0', r);
  r := pg_temp.pnl_cmp('b_admin@b.test');
  perform pg_temp.res('22 studio B admin (does not freeze closed events): the same text', split_part(r, '|', 3) = '' and split_part(r, '|', 2)::int > 0, r);
  -- the "count cancelled events" setting on: both add the same cancelled rows
  insert into public.money_settings(org_id, cancelled_in_pnl) values ('a0000000-0000-4000-8000-000000000001', true)
    on conflict (org_id) do update set cancelled_in_pnl = true;
  r := pg_temp.pnl_cmp('a_admin@a.test');
  perform pg_temp.login('a_admin@a.test');
  e := (select coalesce(public.business_pnl(current_date - 400, current_date + 400) ->> 'cancelled_events', 'none'));
  perform pg_temp.su();
  perform pg_temp.res('23 admin with cancelled events counted: the same text, cancelled rows included', split_part(r, '|', 3) = '' and e::int >= 1, r || ' cancelled ' || e);
  r := pg_temp.pnl_cmp('r212_mgr@a.test');
  perform pg_temp.res('24 manager with cancelled events counted: the same text', split_part(r, '|', 3) = '', r);
  perform pg_temp.anon();
  e := pg_temp.try('select public.business_pnl_fast(null, null)');
  perform pg_temp.su();
  perform pg_temp.res('25 signed out: no execute (42501)', e like '42501%', e);
  delete from public.money_settings where org_id = 'a0000000-0000-4000-8000-000000000001' and cancelled_in_pnl;
end $$;

-- ---- zero data loss: a third run changes nothing ------------------------------------------------------------------------------------
set client_min_messages = error;
\ir ../../supabase/migrations/0504_r330_chat_pnl.sql
set client_min_messages = warning;
do $$ begin
  perform pg_temp.su();
  perform pg_temp.res('26 reading wrote nothing: cost lines, bills, payouts, payments, snapshots, audit, chats, members, quotes identical after a third run',
    pg_temp.h() = pg_temp.get('h0'));
end $$;

select name, result from _rm order by name;
select case when count(*) filter (where result <> 'PASS') = 0
            then 'R330-CHAT-PNL-0504: ALL PASS (' || count(*) || '/' || count(*) || ')'
            else 'R330-CHAT-PNL-0504: FAILURES (' || count(*) filter (where result <> 'PASS') || ' of ' || count(*) || ')' end as summary
  from _rm;
rollback;
