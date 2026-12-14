-- APPLY-0471 (R292: a SEPARATE free-trial manual - trial studios read the trial edition, paid studios the full manual). STAGING first, then production.
-- Safe to run twice. It stops before changing anything if something it needs is missing. Paste AFTER APPLY-0467, APPLY-0469 and APPLY-0470.
-- Same content as supabase/migrations/0471_r292_trial_manual.sql. The last result lists one row per check - every ok must be true.
-- Nothing is switched on by this paste: the manual switch stays as HQ left it. No new pictures to upload (the trial chapters reuse them).
begin;
set local lock_timeout = '5s';
set local statement_timeout = '5min';
-- Forward-only, additive, safe to run twice. ASCII only.
-- REQUIRES 0467 (the per-role manual) and 0469 (the v6 edition, _r467_visible wrapped once). Paste after 0470.
--
-- What existed before: ONE manual. A free-trial studio read only the 7 v6 chapters marked in_trial - the same text paid studios read.
--
-- In plain words:
--   1  manual_chapters gets a new column audience (default both). The free-trial manual is its OWN set of chapters (keys t-...,
--      audience trial, edition v6), generated from docs/manual/trial/*.md by scripts/build-trial-manual.mjs. It says
--      what the trial can use, its limits, and what opens with a paid plan. in_trial stays false on them (0469 counts its own 7).
--   2  _r467_visible is wrapped once more (the 0469 body kept as _r467_visible__pre0471): a free-trial studio (and a trial that ended
--      without paying) reads ONLY audience trial chapters, a paid studio ONLY audience both chapters. Role filtering, the HQ switch,
--      preview studios, the rate limit, the watermark and the reading log are unchanged (they all run inside the kept bodies).
--   3  The two v6 chapters that only make sense during a trial (Sign-up and free trial, After the trial) get audience none: kept,
--      shown to nobody (the trial edition has its own versions). Their text is not touched.
--   4  _r467_hq_state (HQ - Settings - User manual) is wrapped once: trial_chapters counts the trial edition, paid_chapters the rest.
-- If 0469 is ever pasted again, paste 0471 after it (it re-wraps the newest body).
-- ZERO DATA LOSS: one new column with a default, new chapter rows (new t- keys only - an existing key is only ever replaced by a HIGHER
-- revision of the same trial chapter), audience set on two existing rows (their text untouched), two functions renamed ONCE and
-- wrapped under their old names with the same arguments. No row is deleted.
-- ROLLBACK (manual, only if ever needed): update public.manual_chapters set audience = both (quoted) where key in the two keys above,
-- and set audience = none (quoted) on the t- chapters - trial studios then read nothing until it is put back. Nothing to drop.

-- ---- 0) preflight -----------------------------------------------------------------------------------------------------------------
do $$ begin
  if to_regclass('public.manual_chapters') is null or to_regclass('public.helm_manual_settings') is null then
    raise exception 'STOP 0471: apply 0467 (the per-role user manual) first'; end if;
  if to_regprocedure('public._r467_visible__pre0469(text,uuid,text,boolean)') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'manual_chapters' and column_name = 'edition') then
    raise exception 'STOP 0471: apply 0469 (the v6 manual) first'; end if;
  if to_regprocedure('public._r467_hq_state()') is null and to_regprocedure('public._r467_hq_state__pre0471()') is null then
    raise exception 'STOP 0471: _r467_hq_state is missing'; end if;
end $$;

-- ---- 1) the audience column + edition v6t (the edition check is replaced by a superset, so every existing row still fits) -------------
alter table public.manual_chapters add column if not exists audience text not null default 'both';
do $$ begin
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.manual_chapters'::regclass and c.contype = 'c'
                  and position('v6t' in pg_get_constraintdef(c.oid)) > 0) then
    if exists (select 1 from pg_constraint where conrelid = 'public.manual_chapters'::regclass and conname = 'manual_chapters_edition_check') then
      alter table public.manual_chapters drop constraint manual_chapters_edition_check; end if;
    alter table public.manual_chapters add constraint manual_chapters_edition_check check (edition in ('r284', 'v6', 'v6t'));
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.manual_chapters'::regclass and conname = 'manual_chapters_audience_check') then
    alter table public.manual_chapters add constraint manual_chapters_audience_check check (audience in ('both', 'trial', 'none')); end if;
end $$;

-- ---- 2) rename ONCE (the 0469 bodies are kept, server only) ---------------------------------------------------------------------------
do $$ begin
  if to_regprocedure('public._r467_visible__pre0471(text,uuid,text,boolean)') is null then
    alter function public._r467_visible(text, uuid, text, boolean) rename to _r467_visible__pre0471; end if;
  if to_regprocedure('public._r467_hq_state__pre0471()') is null then
    alter function public._r467_hq_state() rename to _r467_hq_state__pre0471; end if;
end $$;

-- ---- 3) helpers + wrappers ----------------------------------------------------------------------------------------------------------
-- a trial chapter of Helms own text: written once, replaced only by a HIGHER revision of the same trial chapter
create or replace function public._r471_trial_put(p_key text, p_title text, p_sort integer, p_areas text[], p_admin boolean,
                                                  p_rev integer, p_part text, p_body text)
returns text language plpgsql volatile security definer set search_path = '' as $$
-- r292-0471
begin
  if p_key !~ '^t-[a-z0-9][a-z0-9_-]{0,37}$' then raise exception 'trial chapter keys start with t-' using errcode = '22023'; end if;
  insert into public.manual_chapters(key, title, sort, areas, roles, admin_only, in_trial, rev, body_html, updated_at, edition, part, audience)
    values (p_key, p_title, p_sort, coalesce(p_areas, array[]::text[]), array[]::text[], coalesce(p_admin, false), false,
            p_rev, p_body, now(), 'v6t', p_part, 'trial')
  on conflict (key) do update
    set title = excluded.title, sort = excluded.sort, areas = excluded.areas, admin_only = excluded.admin_only,
        rev = excluded.rev, body_html = excluded.body_html, part = excluded.part, updated_at = now()
    where public.manual_chapters.rev < excluded.rev and public.manual_chapters.audience = 'trial' and public.manual_chapters.edition = 'v6t';
  return p_key;
end $$;

-- may this person read this chapter? trial studio = trial edition only, paid studio = the full manual only, then the 0469 rules
create or replace function public._r467_visible(p_key text, p_org uuid, p_role text, p_trial boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
-- r292-0471: audience filter. Paid = the kept 0469 body (edition, role, areas). Trial = the trial edition v6t while HQ shows the
-- v6 manual, then the kept 0467 role and area rules (the in_trial rule is for the old short manual only)
declare v_aud text; v_ed text;
begin
  select c.audience, c.edition into v_aud, v_ed from public.manual_chapters c where c.key = p_key;
  if v_aud is null or v_aud = 'none' then return false; end if;
  if coalesce(p_trial, false) then
    if v_aud <> 'trial' or v_ed <> 'v6t' then return false; end if;
    if not exists (select 1 from public.helm_manual_settings s where s.id and s.edition = 'v6') then return false; end if;
    return public._r467_visible__pre0469(p_key, p_org, p_role, false);
  end if;
  if v_aud <> 'both' then return false; end if;
  return public._r467_visible__pre0471(p_key, p_org, p_role, false);
end $$;

-- HQ - Settings - User manual: the trial edition counted on its own
create or replace function public._r467_hq_state()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
-- r292-0471
declare s public.helm_manual_settings;
begin
  select * into s from public.helm_manual_settings x where x.id;
  return public._r467_hq_state__pre0471() || jsonb_build_object(
    'chapters', (select count(*) from public.manual_chapters c where c.edition = s.edition and c.audience = 'both'),
    'trial_chapters', (select count(*) from public.manual_chapters c where c.edition = 'v6t' and c.audience = 'trial'),
    'paid_chapters', (select count(*) from public.manual_chapters c where c.edition = s.edition and c.audience = 'both'),
    'marker_trial', 'r292-0471');
end $$;

-- ---- 4) the two trial-only v6 chapters leave the paid manual (kept, text untouched) ---------------------------------------------------
update public.manual_chapters set audience = 'none', updated_at = now()
 where key in ('trial', 'after') and edition = 'v6' and audience = 'both';

-- ---- 5) the free-trial chapters (generated from docs/manual/trial/*.md by scripts/build-trial-manual.mjs - do not edit by hand) ------
-- @gen:r292-trial-chapters
select count(*) as trial_chapters_checked from (values
(public._r471_trial_put('t-welcome', $$Welcome to your free trial$$, 10, array[]::text[], false, 1, $$Start here$$,
$$<p>Helm is a private workspace for your event business. Leads, quotes, floor plans, stock, the event day and the money all live in one place, and the quote <b>is</b> the event: you never type anything twice.</p>
<p>Your free trial lets you try all of this for <b>8 days</b>, with no card. This manual is written for the trial: it shows what you can use now and what opens when your studio chooses a plan.</p>
<figure class="mshot" data-shot="index" data-alt="Helm&#39;s home page in your trial studio."><figcaption>Helm&#39;s home page in your trial studio.</figcaption></figure>
<h3>Your trial in one table</h3>
<div class="tbl"><table><tr><th>You can</th><th>Opens with a paid plan</th></tr><tr><td>Create up to <b>2 new quotes</b> (events)</td><td>As many quotes as you need</td></tr><tr><td>Add up to <b>2 new records</b> in each list: leads, inventory items, vendors, staff and venues</td><td>No limits on your lists</td></tr><tr><td>Edit and re-price any sample record</td><td>Imports: Excel / CSV, custom fields, builder layout import</td></tr><tr><td>Change menu prices (per plate, chairs, plates)</td><td>Add, rename or remove dishes and menu packages</td></tr><tr><td>Invite up to <b>2 teammates</b> (you + 2)</td><td>Your whole team</td></tr><tr><td>Plan in 2D and 3D from the 3 templates, a blank floor or a past event</td><td>Your own templates, photo renders, downloads and prints</td></tr><tr><td>Set pricing, coupons, layout rules and role access</td><td>Logo, studio account, notification settings, client link expiry, audit log</td></tr><tr><td>Try every send button as a <b>preview</b></td><td>Real links and messages to clients, guests, crew and vendors</td></tr></table></div>
<div class="note"><b>Test mode - nothing leaves Helm.</b> In the trial no link is made and nothing is sent to clients, crew or vendors. Every send button opens a <b>preview inside your studio</b>. Your own account e-mails (welcome, security, sign-in codes, billing and teammate invites) still arrive.</div>
<h3>Good to know</h3>
<ul><li>The trial studio is set up for India: prices in INR, times in IST.</li><li>One free trial per person and e-mail address. Helm may approve one extension of up to 7 days.</li><li>What happens on day 8 is in <a class="inl" href="#t-after">When the trial ends</a>.</li></ul>
<div class="note">Every page has <b>Tour this page</b> in the sidebar (on a phone, in <b>More</b>). It points at each part of the page and says what it does.</div>$$)),
(public._r471_trial_put('t-around', $$Getting around and your dashboard$$, 20, array[]::text[], false, 1, $$Start here$$,
$$<h3>The sidebar</h3>
<ul><li><b>Workspace</b> &#8212; Dashboard, Quotes, Leads, Calendar, Event day, Approvals and Chat.</li><li><b>Manage</b> &#8212; CRM archive, Nurture, Staff, Inventory and Vendors.</li><li><b>Admin</b> &#8212; Settings and the other admin pages. Some admin pages are not part of the free trial; they show a short note instead.</li><li>On a phone the sidebar becomes a bottom bar: <b>Home</b>, <b>Quotes</b>, <b>Leads</b>, <b>Chat</b> and <b>More</b>.</li></ul>
<p>You only see what your role allows.</p>
<h3>The top bar</h3>
<ul><li><b>Search</b> &#8212; press Cmd K (Mac) or Ctrl K (Windows). It finds clients, quotes, leads, pages and quick actions such as <b>New quote</b>.</li><li><b>Bell</b> &#8212; reminders, approvals waiting on you and your <b>trial reminders</b> (days left).</li><li><b>Help (?)</b> &#8212; Tour this page, keyboard shortcuts and <b>Suggest an idea</b>.</li></ul>
<h3>The dashboard</h3>
<p>From top to bottom: <b>Today</b> (events, tasks due, payments overdue), a greeting with your next event, <b>Continue where you left off</b>, the key numbers (Upcoming, Confirmed events, Open quotes, New leads) with a <b>7D / 1M / 6M / 1Y</b> switch, and cards for your events, tasks and the quotes pipeline.</p>
<figure class="mshot" data-shot="m-dashboard-resume" data-alt="Continue where you left off: one click back into the quote you were preparing."><figcaption>Continue where you left off: one click back into the quote you were preparing.</figcaption></figure>
<p>Click <b>Customize</b> to drag cards into your order or hide them. Your layout follows your account to any computer.</p>
<div class="note"><b>In your free trial:</b> the dashboard is filled from the sample data, so you can see how a busy studio looks from day one. The &quot;Getting started&quot; checklist is not shown, because your trial studio is ready-made.</div>$$)),
(public._r471_trial_put('t-sample', $$The sample data$$, 30, array[]::text[], false, 1, $$Start here$$,
$$<p>Your trial studio comes ready-made, so you can try everything straight away. Sample records are marked <b>Demo &#183;</b> and tagged <b>Sample</b>. Sample contacts are not real people.</p>
<div class="tbl"><table><tr><th>What</th><th>How many</th></tr><tr><td>Leads</td><td>16</td></tr><tr><td>Events with quotes (in every stage, some confirmed with a simulated advance)</td><td>7</td></tr><tr><td>Client requirements</td><td>41</td></tr><tr><td>Inventory items</td><td>165</td></tr><tr><td>Vendors</td><td>16</td></tr><tr><td>Staff</td><td>12</td></tr><tr><td>Venues</td><td>4</td></tr><tr><td>Menu packages (Standard, Gold and Premium, each Veg and Non-veg)</td><td>6</td></tr><tr><td>Dishes</td><td>145</td></tr><tr><td>Layout templates</td><td>3</td></tr><tr><td>Coupons</td><td>3</td></tr></table></div>
<h3>What you can do with it</h3>
<ul><li>Open, edit and re-price any sample record. Change a sample quote, move a sample lead along the board, reserve sample stock for a sample event.</li><li>Sample records <b>don&#39;t count</b> towards your trial limits.</li><li>Your own records (up to 2 new in each list) sit next to the sample ones.</li></ul>
<div class="note"><b>When you choose a plan</b> you decide: keep the sample data, remove it and keep your own records, or start completely clean. See <a class="inl" href="#t-after">When the trial ends</a>.</div>$$)),
(public._r471_trial_put('t-leads', $$Leads and clients$$, 100, array['leads', 'crm', 'nurture']::text[], false, 1, $$Leads & sales$$,
$$<p>Every enquiry starts as a <b>lead</b>. Capture it, move it along as it warms up, then turn it into a quote.</p>
<ol class="steps"><li>Open <b>Leads</b> and click <b>+ New lead</b>: contact name (required), phone, e-mail, source, event type, event date, guests, budget and notes.</li><li>Drag the card across the board as it progresses: <b>New &#8594; Qualified &#8594; Discovery &#8594; Quoted &#8594; Won</b> (or <b>Lost</b>).</li><li>When the client is ready for a price, click <b>Convert -&gt;</b>. Helm creates the quote (the event) and copies the contact details in.</li></ol>
<figure class="mshot" data-shot="leads" data-alt="The Leads board: drag cards between columns."><figcaption>The Leads board: drag cards between columns.</figcaption></figure>
<h3>CRM archive and Nurture</h3>
<ul><li><b>CRM archive</b> keeps every client with a full history: quotes, events, payments and messages on one timeline. Nothing is deleted.</li><li><b>Nurture</b> remembers birthdays, anniversaries and repeat occasions, and flags them when they are due.</li></ul>
<figure class="mshot" data-shot="m-crm" data-alt="The CRM archive: every client and their history."><figcaption>The CRM archive: every client and their history.</figcaption></figure>
<div class="note"><b>In your free trial:</b> you can add up to <b>2 new leads</b>. The 16 sample leads don&#39;t count, and deleting a lead does not free a slot. Your public enquiry form link and messages to clients open with a paid plan.</div>$$)),
(public._r471_trial_put('t-quotes', $$Quotes and the quote flow$$, 200, array['quotes']::text[], false, 1, $$Quotes & clients$$,
$$<p>Every quote is prepared on one guided page. You can jump between steps; the right-hand rail shows the live total and the next action.</p>
<div class="tbl"><table><tr><th>Step</th><th>What you fill in</th></tr><tr><td>1 &#8212; Client &amp; event</td><td>Client name and phone, event type, date, time, city, guests and budget</td></tr><tr><td>2 &#8212; Discovery</td><td>The first conversation: date, mode, who attended, notes</td></tr><tr><td>3 &#8212; Requirements</td><td>The services wanted, each Must-have, Optional or Nice-to-have</td></tr><tr><td>4 &#8212; Venue &amp; access</td><td>A saved venue or a new one, with access notes</td></tr><tr><td>5 &#8212; Menu package</td><td>A package such as Gold Veg, then edit dishes for this event and <b>Lock the menu</b></td></tr><tr><td>6 &#8212; Proposal</td><td>The concept, theme and scope the client sees</td></tr><tr><td>7 &#8212; Floor layout</td><td>Hall size, <b>Generate default layout</b>, then refine it in the builder</td></tr><tr><td>8 &#8212; Quotation</td><td>The live total: chairs, plates, rates, decor, discount, coupon</td></tr></table></div>
<figure class="mshot" data-shot="quotes" data-alt="The Quotes list: every event and where it stands."><figcaption>The Quotes list: every event and where it stands.</figcaption></figure>
<p>After step 8 come <b>Share with client &amp; approval</b> (step 9) and <b>the advance</b> (step 10). In the trial these are previews &#8212; see <a class="inl" href="#t-preview">Sharing in test mode</a>.</p>
<div class="note"><b>In your free trial:</b> you can create up to <b>2 new quotes</b>. The 7 sample events don&#39;t count, and you can open and change all of them. Menu prices (price per plate, chair and plate prices) can be changed; dishes and menu packages can&#39;t be added, renamed or removed.</div>$$)),
(public._r471_trial_put('t-preview', $$Sharing in test mode$$, 210, array['quotes']::text[], false, 1, $$Quotes & clients$$,
$$<p>In the free trial <b>nothing leaves Helm</b>. Every send button &#8212; e-mail, WhatsApp, client page, booklet, invitation &#8212; opens a <b>preview inside your studio</b>, filled with your own data. You see exactly what your client would get, but no link is made and nothing is sent.</p>
<h3>Try the client&#39;s side</h3>
<ol class="steps"><li>Open a quote and go to <b>Share with client &amp; approval</b>.</li><li>Press <b>Send for approval -&gt;</b>. A preview opens: the e-mail, the WhatsApp message and the client page.</li><li>On the client page, approve as if you were the client. Use the test code <b>000000</b>.</li><li>Record the advance in step 10. Payments in the trial are <b>simulated</b>: the receipt is marked <b>TEST</b>.</li></ol>
<figure class="mshot" data-shot="m-booklet-share" data-alt="Share booklet: a checklist shows what&#39;s ready before you share."><figcaption>Share booklet: a checklist shows what&#39;s ready before you share.</figcaption></figure>
<div class="note"><b>Unlock with a paid plan:</b> real links for clients, guests, crew and vendors; WhatsApp and SMS messages; online payment links; and client images on the client pages.</div>$$)),
(public._r471_trial_put('t-builder', $$Floor plans in 2D and 3D$$, 300, array['layouts', 'quotes']::text[], false, 1, $$Planning & layouts$$,
$$<p>Design the room to real measurements, price every item you place, and show it in 3D.</p>
<ol class="steps"><li>Open the builder from step 7 of a quote or from the event.</li><li>Enter the hall length and breadth and the guest count, or pick a saved venue.</li><li>Start from one of the <b>3 layout templates</b>, a generated layout, a blank floor or a past event.</li><li>Drag items from the toolbox: stages, chairs, tables, bars, buffets, lighting, sound and screens. Move, rotate, duplicate and stretch them.</li><li>Switch to <b>3D</b> (or <b>Walk</b>) to look around, then <b>Save</b>. The chair count and items flow into the quote&#39;s price.</li></ol>
<figure class="mshot" data-shot="builder" data-alt="The builder: the price updates as you place items."><figcaption>The builder: the price updates as you place items.</figcaption></figure>
<figure class="mshot" data-shot="m-builder-3d" data-alt="The 3D view: true heights and colours."><figcaption>The 3D view: true heights and colours.</figcaption></figure>
<div class="note"><b>In your free trial:</b> you plan from the 3 templates, a blank floor or a past event. <b>Unlock with a paid plan:</b> your own templates, builder layout import, image and file downloads, and AI photo renders.</div>$$)),
(public._r471_trial_put('t-resources', $$Stock, vendors, staff, venues and the calendar$$, 310, array['inventory', 'vendors', 'staff', 'venues', 'calendar', 'resources']::text[], false, 1, $$Planning & layouts$$,
$$<h3>Inventory</h3>
<p>Your stock with what is owned, reserved for events and still free. On an event, pick an item and click <b>Reserve</b>. Helm checks every other event, so two events never take the same chairs. When there isn&#39;t enough, Helm says so plainly and asks how to cover the gap.</p>
<h3>Vendors and partners</h3>
<p>Your outside partners with their services. Book one on an event to cover a gap.</p>
<h3>Staff</h3>
<p>Your team as records: name, role, phone and day rate. Assign them to tasks on an event.</p>
<h3>Venues</h3>
<p>Halls and spaces with their size and capacity. Pick a venue in a quote or the builder and the hall size fills in.</p>
<h3>Calendar</h3>
<p><b>Events</b> (every dated event, colour-coded), <b>Team</b> (who works when) and <b>Live today</b>.</p>
<figure class="mshot" data-shot="m-calendar-events" data-alt="The calendar: every dated event, colour-coded by status."><figcaption>The calendar: every dated event, colour-coded by status.</figcaption></figure>
<div class="note"><b>In your free trial:</b> add up to <b>2 new records</b> in each list (inventory items, vendors, staff, venues). The sample records don&#39;t count. <b>Unlock with a paid plan:</b> Excel / CSV import, custom fields, and messages that go out to staff and vendors.</div>$$)),
(public._r471_trial_put('t-eventday', $$The event day$$, 500, array['command', 'issues', 'deliveries', 'media', 'runsheet']::text[], false, 1, $$Event day$$,
$$<p>Run the day from the <b>Event-day monitor</b> (sidebar &#8594; <b>Event day</b>, or <b>Monitor -&gt;</b> on an event). Pick an event and the monitor shows where everything stands, with <b>People</b>, <b>Work</b> and <b>Activity</b> tabs and the run-sheet.</p>
<p>Helm picks the step from the studio clock:</p>
<div class="tbl"><table><tr><th>Step</th><th>What you do</th></tr><tr><td>Day before</td><td>A checklist: vendors, menu and guests, floor plan, stock, logistics, people</td></tr><tr><td>Pre-event</td><td>Set-up jobs, crew check-ins and vendor items, then <b>Mark pre-event complete</b></td></tr><tr><td>On the event</td><td>The run-sheet now and next, late tasks, issues and activity</td></tr><tr><td>Wrap-up</td><td>Clearing up and open tasks</td></tr></table></div>
<figure class="mshot" data-shot="m-event-stages" data-alt="The event steps: Day before, Pre-event, On the event, Wrap-up."><figcaption>The event steps: Day before, Pre-event, On the event, Wrap-up.</figcaption></figure>
<div class="note"><b>In your free trial:</b> try the monitor on the sample events. <b>Remind</b> and messages to crew open a preview &#8212; nothing is sent. Run-sheet printing opens with a paid plan.</div>$$)),
(public._r471_trial_put('t-money', $$Budget, payments and closing$$, 600, array['finance', 'settlement', 'closure']::text[], false, 1, $$Money$$,
$$<h3>Budget &amp; margin</h3>
<p>Each event has one Budget page: what it should cost and earn. The client&#39;s requirements become budget lines with estimated cost, quoted price, actual cost and margin, and a green / amber / red light against your target margin.</p>
<figure class="mshot" data-shot="m-budget" data-alt="Budget: estimated against actual, and the margin on every line."><figcaption>Budget: estimated against actual, and the margin on every line.</figcaption></figure>
<h3>Payments &amp; invoice</h3>
<p>Record client payments, pay vendors and staff, and handle refunds. A wrong payment is voided &#8212; kept and crossed out &#8212; never deleted.</p>
<figure class="mshot" data-shot="m-settlement" data-alt="Payments &amp; invoice: collect from the client, pay your vendors and staff."><figcaption>Payments &amp; invoice: collect from the client, pay your vendors and staff.</figcaption></figure>
<h3>Closing an event</h3>
<p>When the event is over, close it to see its final profit.</p>
<div class="note"><b>In your free trial:</b> payments are <b>simulated</b> &#8212; receipts are marked <b>TEST</b> and no money moves. <b>Unlock with a paid plan:</b> PDF invoices and other downloads, and online payment links for your clients.</div>$$)),
(public._r471_trial_put('t-team', $$Your team and chat$$, 700, array[]::text[], false, 1, $$Team & crew$$,
$$<h3>Invite teammates</h3>
<p>The studio admin invites people from <b>Settings &#8594; Users &amp; invites</b>: enter their e-mail and a role, then <b>Send invite</b>. They get an e-mail, click <b>Join</b> and create their login. Invite e-mails do arrive in the trial.</p>
<div class="tbl"><table><tr><th>Role</th><th>Sees by default</th></tr><tr><td>Admin</td><td>Everything</td></tr><tr><td>Event manager</td><td>Almost everything, including Settings</td></tr><tr><td>Planner</td><td>Sales, quotes, builder, planning and the event&#39;s money</td></tr><tr><td>Sales</td><td>Leads and CRM</td></tr><tr><td>Supervisor, Quality engineer, Operations</td><td>Tasks, event day and approvals</td></tr><tr><td>Crew</td><td>Their own tasks and schedule</td></tr></table></div>
<figure class="mshot" data-shot="m-cc-users" data-alt="Users &amp; invites: who is in your studio."><figcaption>Users &amp; invites: who is in your studio.</figcaption></figure>
<h3>Chat</h3>
<p>One-to-one and group chats with text, photos, voice notes and files. On a confirmed event a manager can create an <b>event group</b>.</p>
<div class="note"><b>In your free trial:</b> invite up to <b>2 teammates</b> (you + 2). Open invitations count. Your whole team can join once your studio chooses a plan.</div>$$)),
(public._r471_trial_put('t-settings', $$Settings in the trial$$, 800, array['controls']::text[], false, 1, $$Settings$$,
$$<p>Open <b>Settings</b> from the Admin part of the sidebar. Sections are on the left; the search box at the top finds any setting (try <b>coupon</b> or <b>roles</b>).</p>
<figure class="mshot" data-shot="control" data-alt="Settings: sections on the left, search at the top."><figcaption>Settings: sections on the left, search at the top.</figcaption></figure>
<div class="tbl"><table><tr><th>You can set now</th><th>Opens with a paid plan</th></tr><tr><td>Pricing and coupons</td><td>Logo and studio account details</td></tr><tr><td>Layout rules</td><td>Notification settings</td></tr><tr><td>Roles &amp; access (who sees what)</td><td>Client link auto-expire</td></tr><tr><td>Menu prices</td><td>Imports and custom fields</td></tr><tr><td>Hide amounts (privacy PIN)</td><td>The activity (audit) log</td></tr></table></div>
<div class="note">Settings that are not part of the trial show a short note saying so. Nothing you set in the trial is lost when you choose a plan.</div>$$)),
(public._r471_trial_put('t-after', $$When the trial ends and what changes when you pay$$, 900, array[]::text[], false, 1, $$Help$$,
$$<h3>Reminders</h3>
<p>Helm reminds you 3 days before, 1 day before, on the last day, and 7 days after the trial ends &#8212; in the bell, a banner and by e-mail.</p>
<h3>After 8 days</h3>
<ul><li>The studio becomes <b>read-only</b> for everyone, including invited teammates. You can sign in and look, but nobody can add, change or delete anything until you choose a plan.</li><li>Your data is <b>kept for 60 days</b> after the trial ends, then permanently deleted. Helm e-mails you 30, 7 and 1 day before the deletion date, and the date is never moved earlier.</li></ul>
<h3>Choosing a plan</h3>
<p>Your studio admin can choose a plan at any time from <b>Settings &#8594; Plan &amp; billing</b>, or by contacting Helm sales. When you upgrade you choose: keep the sample data, remove it and keep your own records, or start completely clean.</p>
<figure class="mshot" data-shot="m-checkout" data-alt="Choosing a plan."><figcaption>Choosing a plan.</figcaption></figure>
<h3>What changes when you pay</h3>
<div class="tbl"><table><tr><th>Free trial</th><th>Paid plan</th></tr><tr><td>2 new quotes, 2 new records per list</td><td>No limits</td></tr><tr><td>You + 2 teammates</td><td>Your whole team</td></tr><tr><td>Previews only &#8212; nothing leaves Helm</td><td>Real links, e-mails, WhatsApp and SMS to clients, guests, crew and vendors</td></tr><tr><td>Simulated payments (TEST receipts)</td><td>Real payment records and online payment links</td></tr><tr><td>3 layout templates</td><td>Your own templates, imports, downloads, prints and photo renders</td></tr><tr><td>This short manual</td><td>The full Helm user manual, every chapter for your role</td></tr></table></div>
<div class="note">One free trial per person. Helm may approve one extension of up to 7 days &#8212; ask Helm support.</div>$$)),
(public._r471_trial_put('t-faq', $$Free-trial questions$$, 950, array[]::text[], false, 1, $$Help$$,
$$<p><b>Why didn&#39;t my client get the e-mail?</b> In the free trial nothing leaves Helm. Every send opens a preview inside your studio. See <a class="inl" href="#t-preview">Sharing in test mode</a>.</p>
<p><b>I can&#39;t add a third quote or lead.</b> The trial allows 2 new records in each list. Sample records don&#39;t count, and deleting one does not free a slot. Keep working on the sample records, or choose a plan.</p>
<p><b>Can I change the sample data?</b> Yes &#8212; open, edit and re-price any sample record. See <a class="inl" href="#t-sample">The sample data</a>.</p>
<p><b>Why can&#39;t I add a dish or a menu package?</b> In the trial you can change menu prices, but dishes and packages can&#39;t be added, renamed or removed.</p>
<p><b>Why is there no download or print button?</b> Downloads and prints (PDF, CSV, run-sheet print, builder images) open with a paid plan.</p>
<p><b>What happens to my work when the trial ends?</b> It is kept for 60 days. Choose a plan and everything is there. See <a class="inl" href="#t-after">When the trial ends</a>.</p>
<p><b>Where is the full manual?</b> It opens for your whole team once your studio chooses a plan.</p>$$))
) v(k);
-- @gen:end

-- ---- 6) grants: helpers and kept bodies are server only ------------------------------------------------------------------------------
do $$
declare f text; r text;
begin
  foreach f in array array['public._r471_trial_put(text,text,integer,text[],boolean,integer,text,text)',
                           'public._r467_visible(text,uuid,text,boolean)', 'public._r467_visible__pre0471(text,uuid,text,boolean)',
                           'public._r467_hq_state()', 'public._r467_hq_state__pre0471()'] loop
    execute 'revoke all on function ' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      if exists (select 1 from pg_roles where rolname = r) then execute format('revoke all on function %s from %I', f, r); end if;
    end loop;
  end loop;
  if to_regclass('public.helm_schema_markers') is not null then
    insert into public.helm_schema_markers(num, name) values (471, '0471_r292_trial_manual') on conflict (num) do nothing;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ---- CHECK (read only): every row must say true ----------------------------------------------------------------------------------
select c.item, c.ok from (values
  ('01 the free-trial chapters are loaded', (select count(*) from public.manual_chapters where audience = 'trial' and edition = 'v6t' and key like 't-%') = 14 /*trial_n*/),
  ('02 the two trial-only v6 chapters left the paid manual, text kept', (select count(*) from public.manual_chapters
      where key in ('trial', 'after') and edition = 'v6' and audience = 'none' and char_length(body_html) > 0) = 2),
  ('03 the paid manual is untouched', (select count(*) from public.manual_chapters where edition = 'v6') >= 50
      and (select count(*) from public.manual_chapters where edition = 'v6' and audience = 'both') >= 48),
  ('04 wrapped once, kept bodies server only', to_regprocedure('public._r467_visible__pre0471(text,uuid,text,boolean)') is not null
      and to_regprocedure('public._r467_hq_state__pre0471()') is not null
      and position('r292-0471' in pg_get_functiondef('public._r467_visible(text,uuid,text,boolean)'::regprocedure)) > 0
      and not has_function_privilege('authenticated', 'public._r467_visible(text,uuid,text,boolean)', 'execute')
      and not has_function_privilege('anon', 'public._r471_trial_put(text,text,integer,text[],boolean,integer,text,text)', 'execute')),
  ('05 no trial chapter holds a script, handler, style or img', not exists (select 1 from public.manual_chapters
      where audience = 'trial' and body_html ~* '<script|<iframe|<img|<style|javascript:|\son[a-z]+=|\sstyle=')),
  ('06 the studio calls are still open to signed-in people only', has_function_privilege('authenticated', 'public.manual_chapter(text)', 'execute')
      and not has_function_privilege('anon', 'public.manual_chapter(text)', 'execute'))
) c(item, ok);
commit;
