/* event-date-move.js - R252: the event date changed -> ask to move the task times with it (owner: "everything must sync").
 * Task start times are real instants; changing the date of the event never moved them, so reminders went out on the old date.
 *   HelmDateMove.plan(tasks, from, to, tz[, span])   pure: { days, rows: [{ id, title, from, start, end, remindAt, depends }], other }
 *                                            open tasks with a start time (also started or sent back; not done / cancelled / turned down) ON OR
 *                                            NEAR the old event day(s) (E2E-1226: 3 days before .. 1 day after; others are counted in `other`
 *                                            and never move); the same wall clock on the studio's clock, D calendar days later or earlier
 *   R305: ask() also covers posted shifts, the date on the live invitation website, and names the vendors still on the old date (never changed or messaged).
 *   HelmDateMove.ask({ quoteId, from, to, label })   after the date was SAVED: asks first (nothing moves by itself), then uses the
 *                                            existing calls (ops.setSchedule keeps "Waits for"; ops.setReminderTimes for exact times).
 *                                            Only with Assign & send tasks. Resolves { asked, moved, failed, locked }; never throws.
 * Needs studio-time.js (DST-safe wall clock). DOM-free: BPUI.confirm / toast only. */
(function (global) {
  "use strict";
  // R253: started work and work sent back for rework move too (left behind, they fell under Wrap-up on the new date)
  var OPEN = { assigned: 1, accepted: 1, unassigned: 1, in_progress: 1 };
  function ymd(v) { var m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(v || "")); return m ? m[0] : ""; }
  function dayNo(v) { var t = Date.parse(v + "T00:00:00Z"); return isFinite(t) ? Math.round(t / 86400000) : NaN; }
  function addDays(v, d) { return new Date((dayNo(v) + d) * 86400000).toISOString().slice(0, 10); }
  function shift(iso, d, tz) {
    if (!iso) return null; var T = global.HelmStudioTime, w = T && T.utcToWall ? T.utcToWall(new Date(iso), tz) : null;
    if (!w) return null; var x = T.wallToUtc(addDays(w.ymd, d), w.hm, tz);
    return isNaN(x.getTime()) ? null : x.toISOString();
  }
  // E2E-1226 (SYS-01): only work that belongs to the OLD event moves - a row on the old day(s) or close to them (set-up the
  // days before, the clear-up the day after). Before, every open task/shift moved by the day difference wherever it was, so
  // a task left behind once ("Leave them", a closed tab) drifted further on every later date change. span = the number of
  // extra days of a multi-day event (0424 keeps its length when the first day moves); rows outside the window stay and are counted.
  var NEAR_BEFORE = 3, NEAR_AFTER = 1;
  function near(day, a, span) {
    var d = dayNo(day), lo = dayNo(a) - NEAR_BEFORE, hi = dayNo(a) + (span > 0 ? Math.min(span, 60) : 0) + NEAR_AFTER;
    return isFinite(d) && d >= lo && d <= hi;
  }
  function plan(tasks, from, to, tz, span) {
    var a = ymd(from), b = ymd(to), days = a && b ? dayNo(b) - dayNo(a) : NaN, T = global.HelmStudioTime;
    if (!isFinite(days) || days === 0) return { days: 0, rows: [], other: 0 };
    var other = 0, rows = (tasks || []).filter(function (t) { return t && OPEN[t.status] && t.planned_start; }).map(function (t) {
      var w = T && T.utcToWall ? T.utcToWall(new Date(t.planned_start), tz) : null;
      if (!w || !near(w.ymd, a, Number(span) || 0)) { other++; return null; }
      var s = shift(t.planned_start, days, tz), e = t.planned_end ? shift(t.planned_end, days, tz) : null;
      return s ? { id: t.id, title: t.title || "Task", from: t.planned_start, start: s, end: e, depends: t.depends_on || null,
        remindAt: Array.isArray(t.remind_at) && t.remind_at.length ? t.remind_at.map(function (x) { return shift(x, days, tz); }).filter(Boolean) : null } : null;
    }).filter(Boolean);
    return { days: days, rows: rows, other: other };
  }
  function words(d) { var n = Math.abs(d); return n + (n === 1 ? " day " : " days ") + (d > 0 ? "later" : "earlier"); }
  // R253 (owner: yes): the unpaid payment dates follow the event date too - asked first, one list, existing calls only.
  //   never: paid / invoiced / waived / voided rows, amounts, the advance (due on approval), a date before today (today instead).
  //   a plan row made "N days before / after the event" gets that day again; another row moves by the same number of days.
  function planPay(sched, from, to) {
    var a = ymd(from), b = ymd(to), days = a && b ? dayNo(b) - dayNo(a) : NaN, today = ymd(sched && sched.today);
    if (!sched || !sched.can_edit || !today || !isFinite(days) || days === 0) return { days: 0, rows: [] };
    var rows = (sched.rows || []).filter(function (r) {
      if (!r || !r.id || r.status !== "due" || !ymd(r.due_date) || !(Number(r.remaining == null ? r.amount : r.remaining) > 0)) return false;
      if (r.rule) return r.rule.anchor === "event";
      return !(r.on_approval || /\b(advance|booking|token|deposit)\b/i.test(String(r.label || "")));
    }).map(function (r) {
      var off = r.rule ? Number(r.rule.offset_days || 0) : NaN, to2 = isFinite(off) ? addDays(b, off) : addDays(ymd(r.due_date), days);
      if (dayNo(to2) < dayNo(today)) to2 = today;
      return { id: r.id, label: r.label || "Payment", from: ymd(r.due_date), to: to2 };
    }).filter(function (r) { return r.from !== r.to; });
    return { days: days, rows: rows };
  }
  async function askPay(o) {
    var B = global.BPStore, U = global.BPUI, out = { asked: false, moved: 0, failed: 0 };
    try {
      if (!B || !U || !B.paySchedule || !B.milestones || !ymd(o.from) || !ymd(o.to)) return out;
      var p = planPay(await B.paySchedule.forQuote(o.quoteId), o.from, o.to), k = p.rows.length; if (!k) return out;
      var day = function (d) { try { return (B.fmtStudioDate && B.fmtStudioDate(d, { style: "medium" })) || d; } catch (e) { return d; } };
      out.asked = true;
      var ok = await U.confirm((k === 1 ? "1 unpaid payment has" : k + " unpaid payments have") + " a due date set for the old event date. Change " + (k === 1 ? "it" : "them") + "?\n\n" +
        p.rows.map(function (r) { return r.label + ": " + day(r.from) + " \u2192 " + day(r.to); }).join("\n") +
        "\n\nAmounts and paid payments don't change. Payment reminders follow the new dates.",
        { title: "Move the payment dates too?", okLabel: k === 1 ? "Move 1 payment" : "Move " + k + " payments", cancelLabel: "Leave them" });
      if (!ok) { U.toast("The payment dates were left as they are. Change them in Logistics, Payments.", { type: "info", timeout: 8000 }); return out; }
      // read again: somebody may have paid or changed a date while the question was open - those rows are left alone
      var now = planPay(await B.paySchedule.forQuote(o.quoteId), o.from, o.to).rows, same = {};
      now.forEach(function (r) { same[r.id + "|" + r.from + "|" + r.to] = 1; });
      for (var i = 0; i < k; i++) {
        var r = p.rows[i]; if (!same[r.id + "|" + r.from + "|" + r.to]) { out.failed++; continue; }
        try { await B.milestones.update(r.id, { due_date: r.to }); out.moved++; } catch (e) { out.failed++; }
      }
      if (out.failed) U.toast("Moved " + out.moved + " of " + k + " payment dates. Check the rest in Logistics, Payments.", { type: "err", timeout: 10000 });
      else U.toast("Moved " + (k === 1 ? "1 payment date." : k + " payment dates."), { type: "ok" });
    } catch (e) { try { if (out.asked) U.toast("The payment dates could not be checked. Look at them in Logistics, Payments.", { type: "err" }); } catch (x) {} }
    return out;
  }
  function dayText(d) { var B = global.BPStore; try { return (B.fmtStudioDate && B.fmtStudioDate(d, { style: "medium" })) || d; } catch (e) { return d; } }
  // R305: open and full shifts of this event move by the same number of days; a shift that would land in the past is left
  // E2E-1226 (SYS-01): only shifts on or near the old event day(s) - see near()
  function planShifts(shifts, from, to, today, span) {
    var a = ymd(from), b = ymd(to), days = a && b ? dayNo(b) - dayNo(a) : NaN, t = ymd(today), out = { days: 0, rows: [], past: 0, other: 0 };
    if (!isFinite(days) || days === 0) return out; out.days = days;
    (shifts || []).forEach(function (s) {
      var d = s && (s.status === "open" || s.status === "filled") ? ymd(s.date) : ""; if (!d || (t && d < t)) return;   // a shift already worked stays
      if (!near(d, a, Number(span) || 0)) { out.other++; return; }
      var n = addDays(d, days); if (t && n < t) { out.past++; return; }
      out.rows.push({ id: s.id, title: s.title || "Shift", from: d, to: n, taken: (s.claims || []).filter(function (c) { return c && c.status === "approved"; }).length });
    });
    return out;
  }
  async function askShifts(o) {
    var B = global.BPStore, U = global.BPUI, out = { asked: false, moved: 0, failed: 0 };
    try {
      var sh = B && B.ops && B.ops.shifts; if (!sh || !sh.forEvent || !sh.move || !ymd(o.from) || !ymd(o.to)) return out;
      var r = await sh.forEvent(o.quoteId); if (!r || !r.can_edit) return out;
      var p = planShifts(r.shifts, o.from, o.to, B.todayLocal ? B.todayLocal() : "", o.span), k = p.rows.length; if (!k && !p.past) return out;
      out.asked = true; var past = p.past ? (p.past === 1 ? "1 shift" : p.past + " shifts") + " would be in the past on the new date. Change " + (p.past === 1 ? "it" : "them") + " by hand on Tasks & Crew." : "";
      if (!k) { U.toast(past, { type: "info", timeout: 10000 }); return out; }
      var taken = p.rows.reduce(function (a, x) { return a + x.taken; }, 0);
      var ok = await U.confirm((k === 1 ? "1 posted shift is" : k + " posted shifts are") + " " + oldDays(o) + ", and crew can still take " + (k === 1 ? "it" : "them") + ". Move " + (k === 1 ? "it " : "them ") + words(p.days) + "?\n\n" +
        p.rows.map(function (x) { return x.title + ": " + dayText(x.from) + " \u2192 " + dayText(x.to); }).join("\n") +
        (p.other ? "\n\n" + (p.other === 1 ? "1 other shift is" : p.other + " other shifts are") + " on other days and " + (p.other === 1 ? "stays" : "stay") + " as " + (p.other === 1 ? "it is." : "they are.") : "") +
        (taken ? "\n\n" + (taken === 1 ? "1 person has" : taken + " people have") + " already taken a shift. Please tell them about the new date yourself." : "") + (past ? "\n\n" + past : ""),
        { title: "Move the shifts too?", okLabel: k === 1 ? "Move 1 shift" : "Move " + k + " shifts", cancelLabel: "Leave them" });
      if (!ok) { U.toast("The shifts were left on their dates. Close or change them on Tasks & Crew.", { type: "info", timeout: 8000 }); return out; }
      for (var i = 0; i < k; i++) { try { var x = await sh.move(p.rows[i].id, p.rows[i].from, p.rows[i].to); if (x && x.ok) out.moved++; else out.failed++; } catch (e) { out.failed++; } }
      if (out.failed) U.toast("Moved " + out.moved + " of " + k + " shifts. Check the rest on Tasks & Crew.", { type: "err", timeout: 10000 });
      else U.toast("Moved " + (k === 1 ? "1 shift." : k + " shifts."), { type: "ok" });
    } catch (e) { try { if (out.asked) U.toast("The shifts could not be checked. Look at them on Tasks & Crew.", { type: "err" }); } catch (x) {} }
    return out;
  }
  // R305: the published invitation website still shows the old date -> offer to change the date there (only the date; the row is read again first)
  async function askInvite(o) {
    var B = global.BPStore, U = global.BPUI, out = { asked: false, changed: false }, a = ymd(o.from), b = ymd(o.to);
    var shows = function (s) { return !!(s && s.status === "published" && s.data && ymd(s.data.date) === a); };
    try {
      if (!B || !B.sites || !B.sites.forQuote || !a || !b || a === b || !shows(await B.sites.forQuote(o.quoteId))) return out;
      out.asked = true;
      if (!(await B.auth.canEditArea("quotes"))) { U.toast("The invitation website still shows " + dayText(a) + ". Ask someone who can edit it to change the date.", { type: "info", timeout: 10000 }); return out; }
      if (!(await U.confirm("Your invitation website is live and still shows " + dayText(a) + ". Change it to " + dayText(b) + "?\n\nGuests see the new date at once. Guests who already opened it are not told.", { title: "Update the invitation too?", okLabel: "Change the date", cancelLabel: "Leave it" }))) {
        U.toast("The invitation still shows " + dayText(a) + ". You can change it in the Invitation Studio.", { type: "info", timeout: 8000 }); return out; }
      var s = await B.sites.forQuote(o.quoteId); if (!shows(s)) { U.toast("The invitation was changed meanwhile. Check it in the Invitation Studio.", { type: "info", timeout: 8000 }); return out; }
      var d = Object.assign({}, s.data, s.private_data && typeof s.private_data === "object" ? s.private_data : {}, { date: b });   // the private fields are written back as the editor does
      if (ymd(d.rsvpBy) && ymd(d.rsvpBy) > b) { U.toast("Not changed: \u201cReply by\u201d on the invitation is after the new date. Change both in the Invitation Studio.", { type: "err", timeout: 10000 }); return out; }
      await B.sites.save(s.id, { data: d }); out.changed = true;
      try { global.dispatchEvent(new CustomEvent("helm:invite-date", { detail: { from: a, to: b } })); } catch (e) {}   // step 12 of the quote may be open with the old date in its form
      U.toast("The invitation now shows " + dayText(b) + ".", { type: "ok" });
    } catch (e) { try { if (out.asked) U.toast("The invitation could not be changed. Open the Invitation Studio to change its date.", { type: "err", timeout: 10000 }); } catch (x) {} }
    return out;
  }
  // R305: vendors asked (or booked) for a day nearer to the old date than the new one. Nothing is changed or sent - the office is told.
  function lateVendors(rows, from, to, tz) {
    var a = dayNo(ymd(from)), b = dayNo(ymd(to)), T = global.HelmStudioTime; if (!isFinite(a) || !isFinite(b) || a === b) return [];
    return (rows || []).filter(function (r) {
      if (!r || r.invoice_only || (r.status !== "sent" && r.status !== "accepted") || !r.when_at) return false;
      var w = T && T.utcToWall ? T.utcToWall(new Date(r.when_at), tz) : null, d = w ? dayNo(w.ymd) : NaN;
      return isFinite(d) && Math.abs(d - a) < Math.abs(d - b);
    }).map(function (r) { return { name: r.vendor_name || "Vendor", what: r.what || "", accepted: r.status === "accepted" }; });
  }
  async function tellVendors(o) {
    var B = global.BPStore, U = global.BPUI, out = { asked: false, vendors: 0 };
    try {
      if (!B || !B.vendorRequests || !B.vendorRequests.list) return out;
      var l = lateVendors(await B.vendorRequests.list(o.quoteId, null), o.from, o.to, B.studioTimezone ? B.studioTimezone() : "Asia/Kolkata"), k = l.length; if (!k) return out;
      out.asked = true; out.vendors = k;
      var go = await U.confirm((k === 1 ? "1 vendor request is" : k + " vendor requests are") + " still for the old date (" + dayText(ymd(o.from)) + "):\n\n" +
        l.map(function (v) { return v.name + (v.what ? " - " + v.what : "") + (v.accepted ? " (accepted)" : " (no answer yet)"); }).join("\n") +
        "\n\nHelm did not change " + (k === 1 ? "it" : "them") + " and did not tell the vendor" + (k === 1 ? "" : "s") + ". Call them, or cancel the request and ask again for " + dayText(ymd(o.to)) + ".",
        { title: "Tell your vendors about the new date", okLabel: "Open the requests", cancelLabel: "Later" });
      if (go && global.open) global.open("vendors.html?tab=requests&quote=" + encodeURIComponent(o.quoteId), "_blank", "noopener");
    } catch (e) { /* no right to see vendors, or an older database: nothing to say */ }
    return out;
  }
  // one question after the other: task times, payment dates, shifts, the live invitation, then the vendors (told only); never throws
  // E2E-1226 (SYS-01): the extra days of a multi-day event, read from the SAVED row (0424 moved its last day with the first,
  // so new last - new first = old last - old first). No 0424, no last day, or a failed read = a one-day event (0).
  async function spanOf(o) {
    var B = global.BPStore; if (isFinite(Number(o.span)) && o.span !== null && o.span !== "") return Math.max(0, Number(o.span));
    try { var q = B && B.quotes && B.quotes.get ? await B.quotes.get(o.quoteId) : null, s = ymd(q && q.eventDate), e = ymd(q && q.eventEndDate);
      var n = s && e && s === ymd(o.to) ? dayNo(e) - dayNo(s) : 0; return isFinite(n) && n > 0 ? Math.min(n, 60) : 0; } catch (e) { return 0; }
  }
  // "on the old event date (Sat, 20 Mar)" / "on the old event days (Sat, 20 Mar - Mon, 22 Mar)"
  function oldDays(o) { var a = ymd(o.from), n = Number(o.span) || 0; return n > 0 ? "around the old event days (" + dayText(a) + " - " + dayText(addDays(a, n)) + ")" : "around the old event date (" + dayText(a) + ")"; }
  async function ask(o) {
    o = Object.assign({}, o || {}); if (!ymd(o.from) || !ymd(o.to) || ymd(o.from) === ymd(o.to)) return { asked: false, moved: 0, failed: 0, locked: false };
    o.span = await spanOf(o); var t = await askTasks(o); t.pay = await askPay(o); t.shifts = await askShifts(o); t.invite = await askInvite(o); t.vendors = await tellVendors(o); return t;
  }
  async function askTasks(o) {
    o = o || {}; var B = global.BPStore, U = global.BPUI, out = { asked: false, moved: 0, failed: 0, locked: false };
    try {
      if (!B || !U || !ymd(o.from) || !ymd(o.to) || ymd(o.from) === ymd(o.to)) return out;
      if (!(await B.auth.canAssignTasks())) return out;
      var tz = B.studioTimezone ? B.studioTimezone() : "Asia/Kolkata", tasks = await B.ops.listTasks(o.quoteId), p = plan(tasks, o.from, o.to, tz, o.span);
      if (!p.rows.length) return out;
      out.asked = true;
      var when = function (iso) { try { return (B.fmtStudioDate && B.fmtStudioDate(iso, { style: "medium", time: true })) || iso; } catch (e) { return iso; } };
      var k = p.rows.length, ok = await U.confirm((k === 1 ? "1 task is" : k + " tasks are") + " " + oldDays(o) + ". Move " + (k === 1 ? "it " : "them ") + words(p.days) +
        " (same time of day)?\n\n" + p.rows.map(function (r) { return r.title + ": " + when(r.from) + " \u2192 " + when(r.start); }).join("\n") +
        (p.other ? "\n\n" + (p.other === 1 ? "1 other task is" : p.other + " other tasks are") + " on other days and " + (p.other === 1 ? "stays" : "stay") + " as " + (p.other === 1 ? "it is." : "they are.") : "") +
        "\n\nReminders follow the new time, and people already given the work may get a message about the change. If you don't, reminders go out at the old time.",
        { title: "Move the task times too?", okLabel: "Move " + (k === 1 ? "1 task" : k + " tasks"), cancelLabel: "Leave them" });
      if (!ok) { U.toast("The task times were left as they are. Change them on Tasks & Crew.", { type: "info", timeout: 8000 }); return out; }
      // R254: one person, two works at the same time on the new date (other events too) -> asked, never blocked
      if (global.HelmTaskClash && global.HelmTaskClash.ask) {
        var by = {}; tasks.forEach(function (t) { by[t.id] = t; });
        var items = p.rows.filter(function (r) { var t = by[r.id]; return t && t.crew_id && t.assignee_kind !== "outsourced" && /^(assigned|accepted|in_progress)$/.test(t.status); })
          .map(function (r) { var t = by[r.id]; return { id: r.id, crew_id: t.crew_id, name: t.assignee_name || "", title: r.title, start: r.start, end: r.end, duration_min: t.duration_min, depends_on: r.depends }; });
        if (items.length && !(await global.HelmTaskClash.ask(items, { quoteId: o.quoteId, tasks: tasks, exclude: items.map(function (x) { return x.id; }), question: "Move them anyway?", ok: "Move anyway" }))) {
          U.toast("The task times were left as they are. Change them on Tasks & Crew.", { type: "info", timeout: 8000 }); return out; }
      }
      // the earlier task first when moving forward would put it after the one that waits for it - the server has no order rule, so plain order is fine
      for (var i = 0; i < p.rows.length; i++) {
        var r = p.rows[i];
        try {
          await B.ops.setSchedule(r.id, r.start, r.end, r.depends);
          if (r.remindAt && r.remindAt.length) { try { await B.ops.setReminderTimes(r.id, r.remindAt); } catch (e) { /* a time that cannot be kept (already past): the start still moved */ } }
          out.moved++;
        } catch (e) {
          out.failed++;
          out.closed = String(e && e.hint || "") === "event_closed";
          if (out.closed || (B.ops.planLock && B.ops.planLock.isLockError && B.ops.planLock.isLockError(e))) { out.locked = true; out.failed = k - out.moved; break; }
        }
      }
      if (out.locked) U.toast((out.moved ? out.failed + " task times were" : "The task times were") + " not moved: " + (out.closed ? "this event is closed." : "the database still refuses changes on the event day (needs database update 0442)."), { type: "err", timeout: 10000 });
      else if (out.failed) U.toast("Moved " + out.moved + " of " + k + " tasks. Check the rest on Tasks & Crew.", { type: "err", timeout: 10000 });
      else U.toast("Moved " + (k === 1 ? "1 task" : k + " tasks") + " " + words(p.days) + ".", { type: "ok" });
    } catch (e) { try { if (out.asked) U.toast("The task times could not be checked. Look at them on Tasks & Crew.", { type: "err" }); } catch (x) {} }
    return out;
  }
  global.HelmDateMove = { plan: plan, planPay: planPay, planShifts: planShifts, lateVendors: lateVendors, ask: ask };
})(typeof window !== "undefined" ? window : globalThis);
