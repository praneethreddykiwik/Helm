/* hq-demo.js - r28 HQ v2: a CLICK-THROUGH DEMO of Helm HQ with made-up data, for the owner's own computer only.
   Loaded by hq.js only when the page is on localhost / 127.0.0.1 / [::1] AND the address has ?demo=1. It checks the
   host again here and does nothing anywhere else. It is never deployed (.vercelignore).
   It swaps window.BPStore for an in-browser fake: no network call, no Supabase, no sign-in. Every name, e-mail, phone
   and amount below is invented. Changes are refused with a plain sentence ("Demo mode - nothing is saved").
   Preview a role: hq.html?demo=1&role=sales (owner | admin | sales | security | support | viewer). */
(function () {
  "use strict";
  var host = String((location && location.hostname) || "");
  if (!/^(localhost|127\.0\.0\.1|\[::1\])$/i.test(host)) return;
  if (!/(^|[?&])demo=1(&|$)/.test(String(location.search || "").replace(/^\?/, ""))) return;

  var DAY = 864e5, now = Date.now();
  function ago(d) { return new Date(now - d * DAY).toISOString(); }
  function ahead(d) { return new Date(now + d * DAY).toISOString(); }
  function day(d) { return new Date(now + d * DAY).toISOString().slice(0, 10); }
  function uuid(n) { var h = ("00000000" + n.toString(16)).slice(-8); return h + "-0000-4000-8000-00000000" + ("0000" + n.toString(16)).slice(-4); }
  var roleQ = /(?:^|[?&])role=([a-z]+)/.exec(String(location.search || "")), ROLE = roleQ ? roleQ[1] : "owner";
  var S = window.HelmHqStaff || null;
  if (!S || !S.ROLE_PERMS[ROLE]) ROLE = "owner";
  var ME_EMAIL = ROLE === "owner" ? "admin@helm.events" : ROLE + "@helm.events";

  var PLANS = [
    { code: "starter", name: "Starter", price_monthly: 1499, currency: "INR", active: true, studios: 4 },
    { code: "studio", name: "Studio", price_monthly: 3999, currency: "INR", active: true, studios: 5 },
    { code: "enterprise", name: "Enterprise", price_monthly: 9999, currency: "INR", active: true, studios: 1 },
    { code: "legacy", name: "Legacy 2025", price_monthly: 999, currency: "INR", active: false, studios: 0 }];
  var PLAN_BY = {}; PLANS.forEach(function (p) { PLAN_BY[p.code] = p; });
  // [name, slug, city, state, contact, email, phone, status, plan, people, paid, lastDays, joinedDays]
  var RAW = [
    ["Shaadi Squad Events", "shaadisquad", "Hyderabad", "Telangana", "Kavya Iyer", "kavya@shaadisquad.in", "+91 98490 11223", "active", "studio", 9, 47988, 0, 210],
    ["Mehndi & Co.", "mehndi-co", "Jaipur", "Rajasthan", "Arjun Mehta", "arjun@mehndico.in", "+91 99280 44551", "active", "starter", 4, 17988, 1, 160],
    ["Utsav Collective", "utsav", "Pune", "Maharashtra", "Neha Kulkarni", "neha@utsavcollective.com", "+91 98220 67810", "active", "enterprise", 23, 119988, 0, 300],
    ["Baraat Bureau", "baraat-bureau", "Lucknow", "Uttar Pradesh", "Rohit Srivastava", "rohit@baraatbureau.in", "+91 94150 90876", "past_due", "studio", 7, 31992, 12, 190],
    ["Gulmohar Weddings", "gulmohar", "Bengaluru", "Karnataka", "Ananya Rao", "ananya@gulmoharweddings.in", "+91 99000 31415", "trial", "", 3, 0, 0, 5],
    ["Marigold Moments", "marigold", "Chennai", "Tamil Nadu", "Karthik Subramaniam", "karthik@marigoldmoments.in", "+91 98400 27182", "trial", "", 2, 0, 2, 7],
    ["Desert Rose Events", "desert-rose", "Dubai", "Dubai", "Fatima Al Mansoori", "fatima@desertrose.ae", "+971 50 123 4567", "active", "studio", 6, 357, 3, 120],
    ["Rangoli Studio", "rangoli", "Ahmedabad", "Gujarat", "Hetal Shah", "hetal@rangolistudio.in", "+91 98250 88990", "active", "starter", 3, 8994, 21, 140],
    ["Sangeet Sutra", "sangeet-sutra", "Kolkata", "West Bengal", "Ishita Banerjee", "ishita@sangeetsutra.in", "+91 98300 55667", "suspended", "starter", 2, 4497, 45, 260],
    ["Royal Mandap", "royal-mandap", "Udaipur", "Rajasthan", "Vikram Singh", "vikram@royalmandap.com", "+91 94141 23456", "active", "studio", 11, 63984, 0, 330],
    ["Haldi House", "haldi-house", "Kochi", "Kerala", "Meera Nair", "meera@haldihouse.in", "+91 98470 14141", "trial", "", 1, 0, 4, 9],
    ["Phoolon Ki Baat", "phoolon", "Delhi", "Delhi", "Sana Qureshi", "sana@phoolonkibaat.in", "+91 98110 76543", "cancelled", "starter", 2, 2998, 70, 280],
    ["Tamarind Tales", "tamarind", "Goa", "Goa", "Leon D'Souza", "leon@tamarindtales.com", "+91 98220 33445", "active", "studio", 5, 23994, 6, 100],
    ["Kesar Celebrations", "kesar", "Indore", "Madhya Pradesh", "Pooja Jain", "pooja@kesarcelebrations.in", "+91 98260 12121", "trial", "", 2, 0, 1, 3]];
  var STUDIOS = RAW.map(function (r, i) {
    var p = PLAN_BY[r[8]] || null, st = r[7];
    return { org_id: uuid(100 + i), name: r[0], slug: r[1], city: r[2], state: r[3], country: r[2] === "Dubai" ? "AE" : "IN",
      primary_contact_name: r[4], primary_contact_email: r[5], primary_contact_phone: r[6], owner_email: r[5], status: st,
      plan_code: p ? p.code : null, plan_name: p ? p.name : null, users_count: r[9], total_paid: r[10], last_activity: ago(r[11]),
      created_at: ago(r[12]), current_period_end: st === "active" ? day(8 + i * 2) : st === "past_due" ? day(-12) : null,
      trial_ends_at: st === "trial" ? ahead(8 - Math.min(7, Math.floor(r[12] / 1.2))) : null,
      billing_currency: r[2] === "Dubai" ? "USD" : "INR", paid_currency: r[2] === "Dubai" ? "USD" : "INR",
      referral: { code: r[1].toUpperCase().replace(/[^A-Z]/g, "").slice(0, 6) + "26", referred_by: i % 4 === 1 ? "SHAADI26 (Shaadi Squad Events)" : i % 5 === 2 ? "Partner: WedPlanners India" : null,
        referred_count: [3, 0, 1, 0, 0, 0, 2, 0, 0, 1, 0, 0, 0, 0][i], credits: [3 * 1499, 0, 1499, 0, 0, 0, 2 * 1499, 0, 0, 1499, 0, 0, 0, 0][i], credits_currency: "INR" },
      active_days_30d: [27, 18, 29, 9, 5, 4, 15, 6, 0, 24, 3, 0, 12, 2][i], sign_ins_30d: [142, 37, 311, 22, 9, 6, 48, 7, 0, 96, 4, 0, 30, 3][i] };
  });
  var BY_ORG = {}; STUDIOS.forEach(function (s) { BY_ORG[s.org_id] = s; });
  function count(st) { return STUDIOS.filter(function (s) { return s.status === st; }).length; }
  var FIRST = ["Priya", "Rahul", "Aisha", "Dev", "Simran", "Nikhil", "Tara", "Kabir", "Riya", "Aman", "Zoya", "Varun"];
  var USERS = [];
  STUDIOS.forEach(function (s, i) {
    var dom = s.primary_contact_email.split("@")[1];
    for (var k = 0; k < Math.min(s.users_count, 4); k++) {
      var nm = k === 0 ? s.primary_contact_name : FIRST[(i * 3 + k) % FIRST.length];
      USERS.push({ user_id: uuid(1000 + USERS.length), email: k === 0 ? s.primary_contact_email : nm.toLowerCase() + "@" + dom, studio: s.name, org_id: s.org_id,
        role: k === 0 ? "admin" : ["planner", "supervisor", "sales"][k % 3], created_at: ago(30 + i * 9 + k), last_sign_in_at: ago((i + k) % 9),
        email_confirmed: k !== 3, mfa_enabled: (i + k) % 3 !== 0, display_name: nm });
    }
  });
  var PAYMENTS = [];
  STUDIOS.filter(function (s) { return s.total_paid > 0; }).forEach(function (s, i) {
    var p = PLAN_BY[s.plan_code] || PLANS[0], months = Math.max(1, Math.round(s.total_paid / (p.price_monthly * 1.18 || 1)));
    for (var m = 0; m < Math.min(months, 3); m++) {
      var amt = Math.round(p.price_monthly * 1.18), d = -(m * 30 + i * 2 + 1);
      PAYMENTS.push({ id: uuid(5000 + PAYMENTS.length), org_id: s.org_id, studio: s.name, paid_on: day(d), invoice_no: "HELM-2026-" + String(140 - PAYMENTS.length).padStart(4, "0"),
        method: ["upi", "bank", "upi", "card"][(i + m) % 4], period_start: day(d), period_end: day(d + 29), amount: s.country === "AE" ? 119 : amt,
        currency: s.country === "AE" ? "USD" : "INR", net_amount: s.country === "AE" ? 119 : p.price_monthly, gst_amount: s.country === "AE" ? 0 : amt - p.price_monthly,
        reference: "UTR" + (412000000000 + PAYMENTS.length * 7919), voided: false, tax_regime: s.country === "AE" ? "EXPORT_LUT" : "IN_GST_INTRA" });
    }
  });
  PAYMENTS.sort(function (a, b) { return a.paid_on < b.paid_on ? 1 : -1; });
  var AUDIT = [
    { at: ago(0.01), actor_email: "admin@helm.events", action: "hq.payment.record", entity: "quote_payment", entity_id: "HELM-2026-0139" },
    { at: ago(0.2), actor_email: "security@helm.events", action: "hq.reveal", entity: "studio", entity_id: STUDIOS[3].org_id, changed: { field: "phone" } },
    { at: ago(0.3), actor_email: "sales@helm.events", action: "hq.sales_enquiry.update", entity: "sales_enquiry", entity_id: uuid(7001) },
    { at: ago(1.1), actor_email: "admin@helm.events", action: "hq.trial.extend", entity: "organization", entity_id: STUDIOS[4].org_id },
    { at: ago(1.4), actor_email: "admin@helm.events", action: "hq.view", entity: "hq_studios", entity_id: null },
    { at: ago(2.2), actor_email: "security@helm.events", action: "hq.mfa.reset", entity: "user", entity_id: uuid(1004) },
    { at: ago(3.5), actor_email: "admin@helm.events", action: "hq.studio.suspend", entity: "organization", entity_id: STUDIOS[8].org_id },
    { at: ago(2), actor_email: "admin@helm.events", action: "hq.staff.invite", entity: "platform_admin", entity_id: "support@helm.events" },
    { at: ago(6), actor_email: "admin@helm.events", action: "hq.staff.invite", entity: "platform_admin", entity_id: "sales@helm.events" }];

  function list(v) { return v; }
  function page(rows, args) { var off = Number(args.p_offset) || 0, lim = Number(args.p_limit) || 25, out = rows.slice(off, off + lim); out.forEach(function (r) { r.total_count = rows.length; }); return out; }
  function match(q, fields) { q = String(q || "").toLowerCase(); return !q || fields.some(function (f) { return String(f || "").toLowerCase().indexOf(q) >= 0; }); }
  function inr(n) { return [{ amount: n, currency: "INR" }]; }
  var mrr = STUDIOS.filter(function (s) { return s.status === "active" || s.status === "past_due"; }).reduce(function (a, s) { return a + (s.country === "AE" ? 0 : (PLAN_BY[s.plan_code] || { price_monthly: 0 }).price_monthly); }, 0);

  var H = {
    hq_me: function () { return { email: ME_EMAIL, role: ROLE, role_label: S ? S.roleLabel(ROLE) : ROLE, perms: S ? S.ROLE_PERMS[ROLE] : ["*"], status: "active", has_2step: true, needs_2step: false, idle_minutes: 30 }; },
    hq_heartbeat: function () { return { ok: true }; },
    // R291: System health (0402 shape) and the user-manual card (0467 / 0470 shapes) - made-up numbers
    hq_ops_health: function () {
      var Q = ["Studio e-mails", "Client e-mails", "WhatsApp messages", "Staff e-mails", "Reminders", "Vendor requests", "Day-before reminders", "Helm e-mails (sales, trial, digests)",
        "Invoice e-mails", "Welcome e-mails", "Sign-up alerts", "Unsubscribe confirmations", "Trial notices", "Deletion notices", "Booklet shares", "Invitation e-mails", "Task proofs", "Chat alerts", "Payment links", "Security notices"];
      return { overall: "amber", checks: [
        { key: "sender", label: "E-mail sender running", level: "green" }, { key: "cron", label: "Scheduled jobs readable", level: "green" },
        { key: "refused", label: "Refused sender calls (24 h)", level: "amber", text: "3 calls were refused because WhatsApp is switched off for that studio." },
        { key: "provider", label: "E-mail provider", level: "green" }, { key: "wa", label: "WhatsApp provider", level: "green" }],
        jobs: [{ name: "trial-reminders", level: "amber", why: "late by 12 min" }],
        queues: Q.map(function (l, i) { return { name: "q" + i, label: l, level: i === 2 ? "amber" : "green", waiting: i === 2 ? 4 : 0, oldest_waiting: i === 2 ? ago(0.05) : null,
          failed_24h: i === 7 ? 1 : 0, sent_24h: i < 4 ? 12 + i * 7 : (i === 7 ? 3 : 0) }; }) };
    },
    // R294 (0472): Database & server - made-up numbers (Nano-sized server)
    hq_system_db_stats: function () {
      return { db_bytes: 61 * 1048576, connections: 24, max_connections: 60, at: new Date().toISOString(), marker: "r294-0472",
        tables: [["public.audit_log", 14.2, 182000], ["public.notifications", 9.8, 96000], ["public.chat_messages", 6.1, 41000], ["public.manual_reads", 3.4, 23000],
          ["auth.audit_log_entries", 2.9, 30500], ["public.quotes", 2.2, 3100], ["storage.objects", 1.6, 5200], ["public.tasks", 1.1, 8800], ["public.leads", 0.8, 2400], ["public.events", 0.5, 900]]
          .map(function (t) { return { name: t[0], bytes: Math.round(t[1] * 1048576), rows: t[2] }; }) };
    },
    hq_manual_admin: function () {
      var rec = []; for (var i = 0; i < 50; i++) rec.push({ at: ago(i * 0.21), studio: RAW[i % RAW.length][0], person: ["Asha", "Ravi", "Meera", "John"][i % 4], role: ["admin", "planner", "sales", "manager"][i % 4],
        chapter: ["leads", "quote", "builder", "money", "faq"][i % 5], outcome: i % 11 === 3 ? "limited" : i % 13 === 5 ? "hidden" : "ok", trial: i % 3 === 0 });
      return { enabled: false, open_limit: 30, window_minutes: 10, preview: [{ slug: "staging-demo", name: "Staging Demo" }], chapters: 50, trial_chapters: 7,
        week: { opens: 214, people: 37, studios: 9, limited: 2 }, recent: rec,
        flags: [{ kind: "shared_login", at: ago(0.4), studio: RAW[1][0], person: "Ravi", email: "r***@example.com", detail: { devices: 3, networks: 2, minutes: 60 } },
          { kind: "burst", at: ago(1.2), studio: RAW[2][0], person: "Meera", email: "m***@example.com", detail: { chapters: 7, seconds: 18 } }] };
    },
    hq_manual_reads: function (a) {
      var all = []; for (var i = 0; i < 230; i++) all.push({ at: ago(i * 0.12), studio: RAW[i % RAW.length][0], slug: RAW[i % RAW.length][1], person: ["Asha", "Ravi", "Meera", "John"][i % 4],
        email: ["a", "r", "m", "j"][i % 4] + "***@example.com", role: ["admin", "planner", "sales", "manager"][i % 4], chapter: ["leads", "quote", "builder", "money", "faq"][i % 5],
        title: ["Leads", "Quotes", "Layout builder", "Money", "Questions people ask"][i % 5], outcome: i % 11 === 3 ? "limited" : i % 13 === 5 ? "hidden" : "ok", trial: i % 3 === 0 });
      var st = String(a.p_studio || "").toLowerCase(), pe = String(a.p_person || "").toLowerCase();
      var f = all.filter(function (r) { return (!st || (r.studio + " " + r.slug).toLowerCase().indexOf(st) >= 0) && (!pe || (r.person + " " + r.email).toLowerCase().indexOf(pe) >= 0)
        && (!a.p_outcome || r.outcome === a.p_outcome) && new Date(r.at).getTime() > now - (a.p_days || 30) * DAY; });
      var off = a.p_offset || 0, lim = a.p_limit || 100;
      return { total: f.length, rows: f.slice(off, off + lim), limit: lim, offset: off, days: a.p_days || 30, marker: "r291-0470" };
    },
    hq_my_session: function () { var st = new Date(now - 47 * 60000).toISOString(); return { sid: "3f9a1c2e", started_at: st, last_seen_at: new Date().toISOString(), idle_minutes: 30, max_hours: 12,
      expires_at: new Date(now + 30 * 60000).toISOString(), hard_end_at: new Date(Date.parse(st) + 12 * 3600000).toISOString() }; },
    hq_studio_credits: function (a) {
      var s = BY_ORG[a.p_org] || {}, n = (s.referral && s.referral.referred_count) || 0, list = [];
      for (var k = 0; k < n; k++) list.push({ id: uuid(9000 + k), kind: "referral", months: 1, reason: "Referred a studio that paid (demo " + (k + 1) + ")", granted_by: "admin@helm.events", granted_at: ago(20 + k * 15) });
      return { credits: list, months_total: n };
    },
    hq_log_reveal: function (a) { AUDIT.unshift({ at: new Date().toISOString(), actor_email: ME_EMAIL, action: "hq.reveal", entity: a.p_entity, entity_id: a.p_entity_id, changed: { field: a.p_field } }); return { ok: true }; },
    hq_overview: function () {
      return { studios: { total: STUDIOS.length, new_7d: 3, new_30d: 5, by_status: { trial: count("trial"), active: count("active"), past_due: count("past_due"), suspended: count("suspended"), cancelled: count("cancelled"), none: 0 } },
        users: { total: USERS.length + 41, active_7d: 38 }, billing: { mrr: [{ amount: mrr, currency: "INR" }, { amount: 119, currency: "USD" }], paid_this_month: inr(38160), past_due_count: count("past_due"), reminders_pending: 2, suspended_count: count("suspended") },
        mfa: { pct: 64, users_with_mfa: 52, users_total: 81 }, auth_logins_7d: 212 };
    },
    hq_metrics: function () {
      var weeks = [], months = [];
      for (var w = 11; w >= 0; w--) weeks.push({ week: day(-w * 7 - ((new Date().getUTCDay() + 6) % 7)), studios: [1, 0, 2, 1, 3, 1, 2, 4, 2, 3, 5, 3][11 - w] });
      for (var m = 5; m >= 0; m--) { var d = new Date(now); d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() - m); months.push({ month: d.toISOString().slice(0, 7), mrr: [21000, 26500, 31000, 36500, 41990, mrr][5 - m], collected: [19800, 25100, 33600, 35400, 44300, 38160][5 - m] }); }
      return { studios: { total: STUDIOS.length, active_30d: 12, paying: count("active"), past_due: count("past_due"), suspended: count("suspended"), trial: count("trial"), new_30d: 5, new_prev_30d: 3 },
        conversion: { pct: 42, converted: 5, trials_ended: 12 },
        attention: { new_plan_requests: 2, new_sales_enquiries: 3, new_suggestions: 1, trials_ending_count: 2,
          past_due: [{ org_id: STUDIOS[3].org_id, name: STUDIOS[3].name, period_end: day(-12) }],
          trials_ending: [{ org_id: STUDIOS[4].org_id, name: STUDIOS[4].name, ends_at: STUDIOS[4].trial_ends_at }, { org_id: STUDIOS[5].org_id, name: STUDIOS[5].name, ends_at: STUDIOS[5].trial_ends_at }],
          at_risk: [{ org_id: STUDIOS[7].org_id, name: STUDIOS[7].name, last_sign_in: ago(21) }] },
        health: { queues: [{ name: "notice", label: "Helm notices (e-mail)", waiting: 0, failed_7d: 0, sent_24h: 14 }, { name: "client", label: "Studio e-mails to clients", waiting: 2, failed_7d: 1, sent_24h: 63, oldest_waiting: ago(0.004) },
            { name: "wa", label: "WhatsApp messages", waiting: 0, failed_7d: 0, sent_24h: 0 }],
          cron: { readable: true, jobs: [{ name: "billing-refresh", last_run: ago(0.02), last_status: "succeeded", failed_24h: 0 }, { name: "trial-reminders", last_run: ago(0.3), last_status: "succeeded", failed_24h: 0 }, { name: "outbox-sweep", last_run: ago(0.001), last_status: "succeeded", failed_24h: 0 }] } },
        signups_weekly: weeks, mrr_monthly: months,
        plan_mix: [{ plan: "Studio", studios: 5 }, { plan: "Starter", studios: 3 }, { plan: "Enterprise", studios: 1 }],
        funnel: { signed_up: 18, on_trial: 4, added_team: 11, paid: 6 },
        top_usage: STUDIOS.filter(function (s) { return s.status !== "cancelled"; }).slice(0, 6).map(function (s, i) { return { org_id: s.org_id, name: s.name, status: s.status, plan: s.plan_name, active_30d: Math.max(1, s.users_count - i % 3), people: s.users_count, last_sign_in: s.last_activity }; }) };
    },
    hq_studios: function (a) {
      var rows = STUDIOS.filter(function (s) { return (!a.p_status || s.status === a.p_status) && match(a.p_search, [s.name, s.slug, s.owner_email, s.primary_contact_name]); })
        .map(function (s) { return Object.assign({}, s); });
      return page(rows, a);
    },
    hq_studio_detail: function (a) {
      var s = BY_ORG[a.p_org]; if (!s) return null; var p = PLAN_BY[s.plan_code] || null;
      return { org_id: s.org_id, name: s.name, slug: s.slug, created_at: s.created_at, users_count: s.users_count, owner_email: s.owner_email, total_paid: s.total_paid, status: s.status,
        billing_currency: s.billing_currency, paid_currency: s.paid_currency, paid_by_currency: s.total_paid > 0 ? [{ currency: s.paid_currency, amount: s.total_paid }] : [], last_active_at: s.last_activity, referral: s.referral,
        subscription: { status: s.status, plan_name: s.plan_name, plan_code: s.plan_code, price_monthly: p ? p.price_monthly : null, currency: "INR", current_period_end: s.current_period_end,
          trial_ends_at: s.trial_ends_at, suspended_at: s.status === "suspended" ? ago(3.5) : null, suspend_reason: s.status === "suspended" ? "Payment pending for 30 days - studio asked for time" : null },
        account: { primary_contact_name: s.primary_contact_name, primary_contact_email: s.primary_contact_email, primary_contact_phone: s.primary_contact_phone,
          billing_contact_email: "accounts@" + s.primary_contact_email.split("@")[1], city: s.city, state: s.state, country: s.country, legal_business_name: s.name + " LLP",
          gstin: s.country === "IN" ? "36ABCDE1234F1Z5" : null, pan: s.country === "IN" ? "ABCDE1234F" : null, website: "https://" + s.primary_contact_email.split("@")[1], timezone: s.country === "AE" ? "Asia/Dubai" : "Asia/Kolkata", team_size_band: "6-15", billing_currency: s.billing_currency, referral_code: s.referral.code, referred_by: s.referral.referred_by },
        members: USERS.filter(function (u) { return u.org_id === s.org_id; }).map(function (u) { return { display_name: u.display_name, email: u.email, role: u.role, active: true, last_sign_in_at: u.last_sign_in_at, mfa_enabled: u.mfa_enabled }; }),
        payments: PAYMENTS.filter(function (x) { return x.org_id === s.org_id; }) };
    },
    hq_studio_usage: function (a) {
      var s = BY_ORG[a.p_org] || {}, pays = PAYMENTS.filter(function (x) { return x.org_id === a.p_org; });
      return { active_days_30d: s.active_days_30d, sign_ins_30d: s.sign_ins_30d, people: s.users_count, people_active_7d: Math.max(1, (s.users_count || 1) - 2), people_active_30d: s.users_count, last_sign_in: s.last_activity, payments_to_helm: pays.length,
        last_payment_on: pays[0] ? pays[0].paid_on : null, hq_changes: AUDIT.filter(function (x) { return x.entity_id === a.p_org && x.action !== "hq.view"; }) };
    },
    hq_trial_info: function (a) {
      var s = BY_ORG[a.p_org] || {};
      return { status: s.status, trial_ends_at: s.trial_ends_at, timezone: s.country === "AE" ? "Asia/Dubai" : "Asia/Kolkata", locked: s.status === "suspended", trial_mode: s.status === "trial" ? "demo" : null,
        extension: null, can_extend: s.status === "trial", why_not: s.status === "trial" ? null : "Only a studio on its free trial can get an extension." };
    },
    hq_studio_link_check: function (a) { return { ok: !/^(helm|admin|hq)/.test(String(a.p_slug || "")), reason: "reserved" }; },
    hq_plans: function () { return PLANS.map(function (p) { return Object.assign({}, p); }); },
    hq_plan_checkout: function () {
      return PLANS.filter(function (p) { return p.active; }).map(function (p) { return { code: p.code, name: p.name, description: p.name + " plan for event studios", features: ["Quotes & invoices", "Floor-plan builder", "Team chat"].slice(0, p.code === "starter" ? 2 : 3),
        prices: [{ currency: "INR", monthly: p.price_monthly, yearly: p.price_monthly * 10, razorpay_plan_id_monthly: "plan_DEMO" + p.code.toUpperCase() + "M", razorpay_plan_id_yearly: null }, { currency: "USD", monthly: Math.round(p.price_monthly / 83), yearly: Math.round(p.price_monthly / 8.3) }] }; });
    },
    hq_tax_rules: function () { return [{ country: "IN", region: null, regime: "IN_GST_INTRA", rate: 18, effective_from: "2025-04-01", effective_to: null, active: true, invoice_note: "" },
      { country: "AE", region: null, regime: "NO_TAX", rate: 0, effective_from: "2025-04-01", effective_to: null, active: true, invoice_note: "Export of services under LUT - IGST not charged" }]; },
    hq_users: function (a) { return page(USERS.filter(function (u) { return match(a.p_search, [u.email, u.studio]); }).map(function (u) { return Object.assign({}, u); }), a); },
    hq_billing: function (a) {
      var f = a.p_from || day(-30), t = a.p_to || day(0), rows = PAYMENTS.filter(function (p) { return p.paid_on >= f && p.paid_on <= t; });
      var tot = {}; rows.forEach(function (p) { tot[p.currency] = (tot[p.currency] || 0) + p.amount; });
      return { from: f, to: t, collected: Object.keys(tot).map(function (c) { return { amount: tot[c], currency: c }; }), payments_count: rows.length, voided_count: 0,
        mrr: [{ amount: mrr, currency: "INR" }, { amount: 119, currency: "USD" }], payments: rows,
        past_due: [{ name: STUDIOS[3].name, plan_code: "studio", current_period_end: day(-12), days_overdue: 12 }],
        reminders: [{ studio: STUDIOS[3].name, kind: "past_due", period_end: day(-12), sent_at: ago(10), channel: "email" }, { studio: STUDIOS[4].name, kind: "trial_ending", period_end: day(2), sent_at: null }] };
    },
    hq_unrealised_exports: function () { return PAYMENTS.filter(function (p) { return p.currency === "USD"; }).slice(0, 1); },
    hq_mfa_readiness: function () { return { hq_require_mfa: true, operators: [{ email: "admin@helm.events", has_login: true, has_2step: true, is_me: ROLE === "owner" }, { email: "support@helm.events", has_login: false, has_2step: false },
      { email: "security@helm.events", has_login: true, has_2step: true, is_me: ROLE === "security" }, { email: "sales@helm.events", has_login: true, has_2step: true, is_me: ROLE === "sales" }], studio_admins: { total: 14, with_2step: 9 } }; },
    hq_sales_requests: function (a) {
      var rows = [{ id: uuid(6001), created_at: ago(0.1), studio: STUDIOS[4].name, org_id: STUDIOS[4].org_id, subscription_status: "trial", source: "plan_page", contact_name: STUDIOS[4].primary_contact_name,
          contact_email: STUDIOS[4].primary_contact_email, contact_phone: STUDIOS[4].primary_contact_phone, plan_name: "Studio", billing_interval: "yearly", message: "We loved the floor-plan builder. Can we pay yearly by bank transfer? Our accountant needs a GST invoice.", status: "new" },
        { id: uuid(6002), created_at: ago(1.2), studio: STUDIOS[10].name, org_id: STUDIOS[10].org_id, subscription_status: "trial", source: "read_only_banner", contact_name: STUDIOS[10].primary_contact_name,
          contact_email: STUDIOS[10].primary_contact_email, contact_phone: STUDIOS[10].primary_contact_phone, plan_name: "Starter", billing_interval: "monthly", message: "Trial ended in the middle of a wedding season - please help us continue.", status: "new" },
        { id: uuid(6003), created_at: ago(9), studio: STUDIOS[12].name, org_id: STUDIOS[12].org_id, subscription_status: "active", source: "plan_page", contact_name: STUDIOS[12].primary_contact_name,
          contact_email: STUDIOS[12].primary_contact_email, contact_phone: null, plan_name: "Studio", billing_interval: "monthly", message: "Upgrade from Starter.", status: "won", hq_note: "Paid by UPI, activated", handled_at: ago(8) }];
      return { counts: { new: 2, contacted: 0, won: 1, lost: 0 }, rows: rows.filter(function (r) { return !a.p_status || r.status === a.p_status; }) };
    },
    hq_sales_enquiries: function (a) {
      var rows = [{ id: uuid(7001), created_at: ago(0.05), company: "Navratri Nights", city: "Vadodara", source: "contact", name: "Jignesh Patel", email: "jignesh@navratrinights.in", phone: "+91 98980 45612", plan: "studio", team_size: "6-15", events_per_year: "40", message: "We run 40 garba events a year. Do you support seating plans for 2,000 guests?", status: "new" },
        { id: uuid(7002), created_at: ago(0.8), company: "Coastal Vows", city: "Mangaluru", source: "home", name: "Divya Shetty", email: "divya@coastalvows.com", phone: "+91 99018 22334", plan: "not_sure", team_size: "2-5", events_per_year: "12", message: "Is there a discount for a small team?", status: "new" },
        { id: uuid(7003), created_at: ago(2), company: "Emirates Galas", city: "Abu Dhabi", source: "contact", name: "Omar Haddad", email: "omar@emiratesgalas.ae", phone: "+971 55 987 6543", plan: "enterprise", team_size: "16-50", events_per_year: "120", message: "Need USD invoices and an SLA.", status: "new" }];
      return { counts: { new: 3, contacted: 1, won: 0, lost: 1 }, settings: { notify_email: "notifications@helm.events", auto_reply: true, form_open: true }, rows: rows.filter(function (r) { return !a.p_status || r.status === a.p_status; }) };
    },
    hq_suggestions: function (a) {
      // R154e (0351): + reply / shared / +1 / in-app
      var rows = [{ id: uuid(8001), created_at: ago(0.4), who: "Priya (Shaadi Squad Events)", studio: STUDIOS[0].name, email: "priya@shaadisquad.in", source: "app", page: "builder", category: "idea", message: "Let us copy a floor plan from one event to another.", status: "new", shared: true, votes: 3, in_app: true },
        { id: uuid(8002), created_at: ago(3), who: "Arjun", studio: STUDIOS[1].name, email: "arjun@example.in", source: "app", page: "/quotes", category: "problem", message: "The quote PDF cuts long venue names.", status: "planned", shared: false, votes: 0, in_app: true,
          reply: "Thanks Arjun - a fix is planned for the next release.", replied_at: ago(2), reply_seen_at: ago(1.5) }];
      return { counts: { new: 1, planned: 1, done: 7, not_now: 1 }, rows: rows.filter(function (r) { return !a.p_status || r.status === a.p_status; }) };
    },
    // r275 (0459): New sign-ups + the HQ bell (made-up studios above; read / unread kept in this tab only)
    hq_signup_feed: function (a) {
      var show = (a && a.p_show) || "all", rows = SIGNUPS.filter(function (x) {
        return show === "all" || (show === "unread" && !SIGN_READ[x.id]) || x.kind === show; });
      var lim = (a && a.p_limit) || 50, off = (a && a.p_offset) || 0;
      return { unread: signUnread(), total: rows.length, limit: lim, offset: off,
        rows: rows.slice(off, off + lim).map(function (x) { var y = JSON.parse(JSON.stringify(x)); y.read = !!SIGN_READ[x.id]; return y; }) };
    },
    hq_signup_unread: function () { return { unread: signUnread(), latest_at: SIGNUPS[0].at }; },
    hq_signup_mark: function (a) { (a.p_ids || []).forEach(function (id) { if (a.p_read) SIGN_READ[id] = true; else delete SIGN_READ[id]; }); return { changed: (a.p_ids || []).length, unread: signUnread() }; },
    // r282 (0462): the bell asks about once a minute; on the 2nd ask a made-up studio "arrives" so the toast can be seen
    hq_signup_pulse: function (a) {
      pulses++;
      if (pulses === 2 && !SIGNUPS.some(function (x) { return x.id === LOTUS.id; })) { LOTUS.at = new Date().toISOString(); SIGNUPS.unshift(LOTUS); }
      var since = a && a.p_since ? Date.parse(a.p_since) : Date.now();
      var rec = SIGNUPS.filter(function (x) { return Date.parse(x.at) > since && !SIGN_READ[x.id]; });
      return { unread: signUnread(), latest_at: SIGNUPS[0].at, new_count: rec.length, now: new Date().toISOString(),
        recent: rec.slice(0, 5).map(brief) };
    },
    hq_today_panel: function () {
      var wk = SIGNUPS.filter(function (x) { return x.kind === "signup" && Date.parse(x.at) > now - 7 * DAY; }).length;
      var t3 = STUDIOS.filter(function (s) { return s.status === "trial" && s.trial_ends_at && Date.parse(s.trial_ends_at) - Date.now() <= 3 * DAY; });
      return { today: day(0),
        signups: { unread: signUnread(), day: 1, week: wk, paid_week: 0, recent: SIGNUPS.filter(function (x) { return !SIGN_READ[x.id]; }).slice(0, 5).map(brief) },
        trials_3d: { count: t3.length, rows: t3.map(function (s) { return { org_id: s.org_id, studio: s.name, ends_at: s.trial_ends_at, timezone: "Asia/Kolkata" }; }) },
        deletions: { enabled: true, soon_count: 1, held: 1, failed: 0, soon: [{ org_id: uuid(301), studio: "Neelam Events", delete_on: day(1), days_left: 1 }] } };
    },
    hq_find: function (a) {
      var q = String((a && a.p_q) || "").trim().toLowerCase(), lim = (a && a.p_limit) || 8;
      if (q.length < 2) return { total: 0, rows: [] };
      var rows = STUDIOS.map(function (s) {
        var why = s.name.toLowerCase().indexOf(q) >= 0 ? "name" : s.slug.indexOf(q) >= 0 ? "link"
          : [s.city, s.state, s.country].join(" ").toLowerCase().indexOf(q) >= 0 ? "place"
          : q.length >= 3 && s.primary_contact_email.toLowerCase().indexOf(q) >= 0 ? "email" : null;
        return why ? { org_id: s.org_id, name: s.name, slug: s.slug, status: s.status, city: s.city, state: s.state, country: s.country, why: why, created_at: s.created_at } : null;
      }).filter(Boolean);
      return { total: rows.length, rows: rows.slice(0, lim) };
    },
    hq_signup_mark_all: function () { var n = 0; SIGNUPS.forEach(function (x) { if (!SIGN_READ[x.id]) { SIGN_READ[x.id] = true; n++; } }); return { changed: n, unread: 0 }; },
    // r282 (0461): Studios -> Free-trial deletion (made-up; Hold / Release are refused like every demo change)
    hq_trial_deletion_list: function (a) {
      var q = String((a && a.p_search) || "").toLowerCase(), show = (a && a.p_show) || "all";
      var rows = TRIALDEL.filter(function (x) { return (!a.p_org || x.org_id === a.p_org) && (show === "all" || x.state === show || (show === "scheduled" && x.state === "deleting"))
        && (!q || x.studio.toLowerCase().indexOf(q) >= 0 || String(x.slug || "").toLowerCase().indexOf(q) >= 0); });
      var lim = (a && a.p_limit) || 100, off = (a && a.p_offset) || 0, c = function (st) { return TRIALDEL.filter(function (x) { return x.state === st; }).length; };
      return { settings: { delete_enabled: true, retention_days: 60, require_email_notice: true, max_deletes_per_run: 5, jobs: { check: true, "delete": true } },
        counts: { all: TRIALDEL.length, scheduled: c("scheduled"), held: c("held"), deleted: c("deleted"), failed: c("failed"), waiting: c("waiting"), cancelled: c("cancelled"), next_delete_on: day(9) },
        total: rows.length, limit: lim, offset: off, rows: rows.slice(off, off + lim) };
    },
    hq_billing_settings: function () { return { legal_name: "Helm Events Technologies Pvt Ltd", gstin: "36AAACH1234M1Z2", address: "Hitech City, Hyderabad 500081", seller_state: "Telangana", seller_country: "IN",
      lut_number: "AD360326000123X", lut_valid_from: "2026-04-01", lut_valid_to: "2027-03-31", gst_rate: 18, invoice_prefix: "HELM-", online_payments_live: false, allow_trial_bypass: false, terms_version: "2026-10" }; },
    hq_invoice: function (a) {
      var p = PAYMENTS.filter(function (x) { return x.id === a.p_payment_id; })[0] || PAYMENTS[0], s = BY_ORG[p.org_id] || {};
      return { invoice_no: p.invoice_no, paid_on: p.paid_on, amount: p.amount, net_amount: p.net_amount, gst_amount: p.gst_amount, gst_rate: p.currency === "INR" ? 18 : 0, currency: p.currency, method: p.method, reference: p.reference,
        period_start: p.period_start, period_end: p.period_end, plan_name: s.plan_name, seller: { legal_name: "Helm Events Technologies Pvt Ltd (DEMO)", gstin: "36AAACH1234M1Z2", address: "Hyderabad", state: "Telangana", country: "IN" },
        buyer: { legal_name: s.name, state: s.state, country: s.country } };
    },
    hq_audit: function () { return { rows: AUDIT.slice() }; },
    hq_security_alerts: function () {
      return { total: 9, by_studio: [{ label: "Sign-in locked after failed passwords", type: "lockout", studio: STUDIOS[1].name, count: 3, latest: ago(0.6) },
          { label: "Upload rejected (not an image)", type: "upload", studio: STUDIOS[0].name, count: 2, latest: ago(1.5) },
          { label: "Member removed", type: "member_removed", studio: STUDIOS[2].name, count: 1, latest: ago(2.1) },
          { label: "Studio suspended by Helm", type: "suspend", studio: STUDIOS[8].name, count: 1, latest: ago(3.5) }],
        latest: [{ at: ago(0.6), label: "Sign-in locked after failed passwords", studio: STUDIOS[1].name, subject_name: "Aman" },
          { at: ago(1.5), label: "Upload rejected (not an image)", studio: STUDIOS[0].name, actor_name: "Riya" },
          { at: ago(3.5), label: "Studio suspended by Helm", studio: STUDIOS[8].name, actor_name: "Helm HQ" }] };
    },
    hq_staff_list: function () {
      var mac = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/130 Safari/537.36", iph = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Safari/604.1";
      return { staff: [
          { email: "admin@helm.events", name: "Helm Admin", role: "owner", role_label: "Owner", status: "active", is_me: ROLE === "owner", has_login: true, last_sign_in_at: ago(0.02), has_2step: true, last_active_at: ago(0.001), views_7d: 64,
            sessions: [{ sid: "3f9a1c2e", device: mac, ip: "49.36.x.x", since: ago(0.03), seen: ago(0.001), hq_last: ago(0.001), current: ROLE === "owner" }, { sid: "b71e04d9", device: iph, ip: "106.51.x.x", since: ago(1), seen: ago(0.5), hq_last: ago(0.5) }], recent: [{ at: ago(0.01), action: "hq.payment.record" }, { at: ago(1.1), action: "hq.trial.extend" }] },
          { email: "support@helm.events", name: "Support", role: "owner", role_label: "Owner", status: "invited", has_login: false, has_2step: false, views_7d: 0, sessions: [], recent: [], invited_at: ago(2), invited_by: "admin@helm.events" },
          { email: "security@helm.events", name: "Security team", role: "security", role_label: "Security", status: "active", is_me: ROLE === "security", has_login: true, last_sign_in_at: ago(0.3), has_2step: true, last_active_at: ago(0.2), views_7d: 18,
            sessions: [{ sid: "5c0d77a1", device: mac, ip: "103.21.x.x", since: ago(0.3), seen: ago(0.2), hq_last: ago(0.2) }], recent: [{ at: ago(0.2), action: "hq.reveal" }, { at: ago(2.2), action: "hq.mfa.reset" }] },
          { email: "sales@helm.events", name: "Sales team", role: "sales", role_label: "Sales", status: "active", is_me: ROLE === "sales", has_login: true, last_sign_in_at: ago(0.4), has_2step: true, last_active_at: ago(0.3), views_7d: 27, sessions: [], recent: [{ at: ago(0.3), action: "hq.sales_enquiry.update" }] }],
        settings: { idle_minutes: 30, max_hours: 12, reauth_minutes: 15, ip_allowlist_on: false, ip_allowlist: [], my_ip: "49.36.x.x" },
        events: [{ kind: "invited", email: "support@helm.events", role: "owner", by: "admin@helm.events", at: ago(2) }, { kind: "invited", email: "sales@helm.events", role: "sales", by: "admin@helm.events", at: ago(6) }, { kind: "activated", email: "sales@helm.events", at: ago(5) }, { kind: "settings", by: "admin@helm.events", at: ago(4) }] };
    },
    hq_staff_access: function () {
      return { domains: [{ domain: "helm.events", include_subdomains: true, builtin: true }, { domain: "helm-events.com", include_subdomains: true, builtin: false, note: "look-alike", added_at: ago(20) }],
        allowlist: [{ email: "admin@helm.events", is_platform_admin: true, has_login: true }, { email: "sales@helm.events", is_platform_admin: true, has_login: true }, { email: "support@helm.events", is_platform_admin: true, has_login: false, note: "Support (Owner, invited)" }],
        accounts: [{ email: "admin@helm.events", studio: null, created_at: ago(300), last_sign_in_at: ago(0.02), allowlisted: true, is_platform_admin: true }, { email: "test@helm.events", studio: "Demo Studio", role: "admin", created_at: ago(200), last_sign_in_at: ago(90), allowlisted: false }] };
    },
    hq_operators: function () { return []; },
    // r123a (0332): Where you're logged in - made-up sign-ins of this demo person (12 rows -> two pages)
    hq_my_sessions: function (a) {
      var dv = ["Chrome (Mac OS X)", "Safari (iPhone)", "Claude Desktop (Mac OS X)", "Edge (Windows)", "Firefox (Linux)", "Safari (iPad)"],
        loc = ["Hyderabad, Telangana, India", "Mumbai, India", "Dubai, United Arab Emirates", "India", "Unknown", "Bengaluru, India"],
        st = ["active", "active", "active", "expired", "signed_out", "ended"], all = [];
      for (var k = 0; k < 12; k++) all.push({ sid: ("a1b2c3d" + k).slice(-8), device: dv[k % 6], location: loc[k % 6], ip: "49.36." + (10 + k) + ".x",
        signed_in: ago(0.03 + k), last_active: ago(k === 0 ? 0.001 : 0.1 * k), is_current: k === 0, status: k === 0 ? "current" : st[k % 6],
        revoked: st[k % 6] === "signed_out", can_sign_out: k !== 0 && (st[k % 6] === "active" || st[k % 6] === "expired") });
      var lim = (a && a.p_limit) || 10, off = (a && a.p_offset) || 0;
      return { rows: all.slice(off, off + lim), total: all.length, limit: lim, offset: off, other_active: 4, current_sid: all[0].sid, idle_minutes: 30, max_hours: 12 };
    }
  };
  // r275: made-up sign-ups (the trial studios + two paid ones); e-mail + phone masked like the real HQ
  function mEmail(e) { var i = e.indexOf("@"); return e.slice(0, 2) + "\u2022\u2022\u2022" + e.slice(i); }
  function mPhone(p) { var d = p.replace(/[^0-9]/g, ""); return "\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022" + d.slice(-2); }
  function istText(iso) { var d = new Date(Date.parse(iso) + 330 * 60000); return d.toISOString().slice(0, 16).replace("T", " "); }
  function signRow(i, kind, at, extra) {
    var s = STUDIOS[i];
    return Object.assign({ id: uuid(9100 + i + (kind === "upgraded" ? 50 : 0)), kind: kind, at: at, org_id: s.org_id, studio_exists: true, studio: s.name, slug: s.slug,
      signup_at: s.created_at, tz: s.country === "AE" ? "Asia/Dubai" : "Asia/Kolkata", signup_local: istText(s.created_at), signup_ist: istText(s.created_at),
      plan_type: s.status === "trial" ? "free_trial" : "paid", plan_code: s.plan_code, plan_name: s.plan_name, interval: s.plan_code ? "monthly" : null,
      payment_pending: false, status: s.status, trial_ends_on: s.trial_ends_at ? s.trial_ends_at.slice(0, 10) : null, owner_user_id: uuid(9000 + i),
      owner_name: s.primary_contact_name, owner_email: mEmail(s.primary_contact_email), phone: mPhone(s.primary_contact_phone),
      country: s.country, state: s.state, city: s.city, method: i % 3 === 0 ? "google" : "email",
      referral: s.referral.referred_by ? { code: s.referral.referred_by.split(" ")[0], via: "link", kind: /Partner/.test(s.referral.referred_by) ? "partner" : "studio" } : null,
      detail: {}, masked: true }, extra || {});
  }
  var SIGNUPS = [signRow(13, "signup", STUDIOS[13].created_at), signRow(4, "signup", STUDIOS[4].created_at),
    signRow(5, "signup", STUDIOS[5].created_at), signRow(10, "signup", STUDIOS[10].created_at),
    signRow(12, "upgraded", ago(9), { detail: { from: "free_trial", plan: "Studio", plan_code: "studio", interval: "monthly", period_start: day(-9), period_end: day(21) } })];
  SIGNUPS.sort(function (a, b) { return Date.parse(b.at) - Date.parse(a.at); });
  var SIGN_READ = {}; SIGN_READ[SIGNUPS[SIGNUPS.length - 1].id] = true;
  var pulses = 0;
  var LOTUS = Object.assign(signRow(4, "signup", ago(0)), { id: uuid(9199), org_id: uuid(199), studio: "Lotus Lane Events", slug: "lotus-lane", city: "Mysuru", state: "Karnataka",
    owner_name: "Rhea Kapoor", owner_email: "rh\u2022\u2022\u2022@lotuslane.in", plan_type: "free_trial", status: "trial", signup_ist: istText(new Date().toISOString()) });
  function brief(x) { return { id: x.id, kind: x.kind, org_id: x.org_id, at: x.at, studio: x.studio, studio_exists: true, plan_type: x.kind === "upgraded" ? "paid" : x.plan_type, read: !!SIGN_READ[x.id] }; }
  function signUnread() { return SIGNUPS.filter(function (x) { return !SIGN_READ[x.id]; }).length; }
  // r282: made-up free-trial deletion list (the demo's trial studios + a few ended ones; no e-mail or phone, like the real list)
  function tdNote(kind, d, email, sentAgo) { return { kind: kind, for_date: day(d), email: email, sent_at: sentAgo != null ? ago(sentAgo) : null, at: ago(sentAgo != null ? sentAgo : 0.2) }; }
  var TRIALDEL = [
    { org_id: uuid(301), studio: "Neelam Events", slug: "neelam", state: "scheduled", eligible: true, trial_last_day: day(-59), delete_on: day(1), days_left: 1, projected: false, wait: "not_due",
      notices: [tdNote("del30", 1, "sent", 29), tdNote("del7", 1, "sent", 6), tdNote("del1", 1, "pending", null)] },
    { org_id: uuid(300), studio: "Champa Decorators", slug: "champa", state: "scheduled", eligible: true, trial_last_day: day(-51), delete_on: day(9), days_left: 9, projected: false, wait: "not_due",
      notices: [tdNote("del30", 9, "sent", 21)] },
    { org_id: uuid(302), studio: "Sapphire Celebrations", slug: "sapphire", state: "scheduled", eligible: true, trial_last_day: day(-35), delete_on: day(25), days_left: 25, projected: false, wait: "no_warning_email_sent",
      notices: [tdNote("del30", 25, "failed", null)] },
    { org_id: uuid(303), studio: "Gulabi Weddings", slug: "gulabi", state: "held", eligible: true, trial_last_day: day(-40), delete_on: null, days_left: null, projected: false,
      hold_reason: "Studio is paying by bank transfer next week", held_at: ago(2), notices: [tdNote("del30", 20, "sent", 10)] },
    { org_id: uuid(304), studio: "Moti Mahal Events", slug: "moti-mahal", state: "deleted", eligible: false, trial_last_day: day(-70), delete_on: day(-1), deleted_at: ago(1),
      rows_deleted: 412, files_left: 3, manual: true, manual_note: "owner request, deleted before the 60 days", notices: [] },
    { org_id: uuid(305), studio: "Kalash Studio", slug: "kalash", state: "deleted", eligible: false, trial_last_day: day(-95), delete_on: day(-5), deleted_at: ago(5),
      rows_deleted: 1288, files_left: 0, files_removed: 37, files_checked_at: ago(4.9), manual: false, notices: [tdNote("del30", -5, "sent", 35), tdNote("del7", -5, "sent", 12), tdNote("del1", -5, "sent", 6)] },
    { org_id: uuid(110), studio: "Haldi House", slug: "haldi-house", state: "waiting", eligible: true, trial_last_day: day(-2), delete_on: day(58), days_left: 58, projected: true, notices: [] },
    { org_id: uuid(307), studio: "Jasmine Affairs", slug: "jasmine", state: "cancelled", eligible: false, why_not: "has_payment", trial_last_day: day(-20), delete_on: day(40), notices: [tdNote("del30", 40, "sent", 3)] }];
  function refuse() { return Promise.reject(new Error("Demo mode - nothing is saved. On the real HQ this change would be made now.")); }
  function hq(fn, args) {
    if (!/^hq_[a-z_]+$/.test(String(fn))) return Promise.reject(new Error("bad call"));
    var h = H[fn];
    if (!h) return refuse();
    try { return Promise.resolve(JSON.parse(JSON.stringify(list(h(args || {}))))); } catch (e) { return Promise.reject(e); }
  }
  var user = { id: uuid(1), email: ME_EMAIL };
  window.BPStore = {
    __helmHqDemo: true,   // r42: hq.js runs the demo only when this fake store is the one in place
    init: function () { return Promise.resolve(); },
    hq: hq,
    // R294: the edge function's answer (setup on) - memory amber like the real Nano server
    hqHealth: function () {
      var db = H.hq_system_db_stats(), G = 1073741824;
      return Promise.resolve({ ok: true, setup: "on", at: new Date().toISOString(), metrics: { overall: "amber", uptime_s: 23 * 86400, db_bytes: db.db_bytes, tables: db.tables,
        items: { memory: { pct: 82.4, used_bytes: 0.412 * G, total_bytes: 0.5 * G, level: "amber" }, swap: { pct: 41, used_bytes: 0.41 * G, total_bytes: G, level: "green" },
          cpu: { pct: 6.5, load1: 0.13, cores: 2, level: "green" }, disk: { pct: 9.5, used_bytes: 0.76 * G, total_bytes: 8 * G, level: "green" },
          connections: { pct: 40, used: 24, max: 60, level: "green" } } } });
    },
    auth: {
      enabled: function () { return true; }, required: function () {}, pendingUser: function () { return user; }, pendingStep: function () { return null; },
      user: function () { return user; }, signOut: function () { return Promise.resolve(); },
      mfa: { operatorStep: function () { return Promise.resolve("ok"); }, challenge: function () { return Promise.resolve(true); } }
    }
  };
  window.HelmHqDemo = { role: ROLE };
})();
