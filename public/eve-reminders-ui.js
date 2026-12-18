/* eve-reminders-ui.js - R280 (0460): "your event is tomorrow" to the confirmed vendors and the crew of an event, the day before.
   On / off lives in Settings -> Automations ("Event tomorrow - vendors & crew", key eve_reminders, OFF until switched on there).
   API (window.HelmEveReminders):
     settingsCard(host[, { store }])   Settings -> Team reminders: the hour (studio time), vendors / crew, WhatsApp to crew / vendors.
                                       Reads BPStore.eveReminders.settings(), writes saveSettings() (Settings edit, checked in the database).
                                       Hidden on a server without 0460.
     line(host, quoteId[, { store }])  the Day before checklist line: "Reminders sent to 3 vendors and 5 crew at 10:05 AM" /
                                       "Go out at 10:00 AM the day before" / "Off". One read per event per 2 minutes. Counts only.
     statusText(st) -> string          the words of that line (pure, tested)
     hourText(h) -> "10:00 AM"         (pure)
   DOM by createElement / textContent only (CSP / Trusted Types safe). */
(function (global) {
  "use strict";
  var doc = global.document, KEEP_MS = 120000, CACHE = {};
  function hourText(h) { var n = Number(h); if (!isFinite(n) || n < 0 || n > 23) return ""; return ((n % 12) || 12) + ":00 " + (n < 12 ? "AM" : "PM"); }
  function people(n, one, many) { n = Number(n) || 0; return n + " " + (n === 1 ? one : many); }
  function part(a, one, many) {
    a = a || {}; var p = Number(a.people) || 0; if (!p) return "";
    var s = Number(a.sent) || 0, w = Number(a.waiting) || 0, f = Number(a.failed) || 0, x = Number(a.not_sent) || 0;
    var bits = [s + " of " + people(p, one, many) + " reminded"];
    if (w) bits.push(w + " waiting"); if (f) bits.push(f + " failed"); if (x) bits.push(x + " not sent");
    return bits.join(", ");
  }
  // the words of the Day before line
  function statusText(st) {
    if (!st || typeof st !== "object") return "";
    if (st.trial_no_send) return "Event tomorrow reminders to vendors and crew: not sent during the free trial.";
    var v = part(st.vendor, "vendor", "vendors"), c = part(st.crew, "crew member", "crew");
    if (v || c) return "Event tomorrow reminders: " + [v, c].filter(Boolean).join(" · ") + (st.first_sent_text ? " (first at " + st.first_sent_text + ")" : "") + ".";
    if (st.enabled !== true) return "Event tomorrow reminders to vendors and crew are off - switch them on in Settings → Automations.";
    var who = st.to_vendors !== false && st.to_crew !== false ? "vendors and crew" : st.to_vendors !== false ? "vendors" : st.to_crew !== false ? "crew" : "";
    if (!who) return "Event tomorrow reminders are on, but neither vendors nor crew are ticked in Settings.";
    return "Confirmed " + who + " get an event tomorrow reminder at " + hourText(st.send_hour) + " the day before.";
  }
  function el(tag, cls, text) { var e = doc.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = String(text); return e; }
  function clear(n) { while (n && n.firstChild) n.removeChild(n.firstChild); }
  function checkbox(id, label, on) {
    var w = el("label", "evr-chk"), i = el("input"); i.type = "checkbox"; i.id = id; i.checked = !!on; w.htmlFor = id;
    w.appendChild(i); w.appendChild(doc.createTextNode(" " + label)); return { wrap: w, input: i };
  }
  function errText(e, action) { return (global.BPUI && global.BPUI.friendlyError) ? global.BPUI.friendlyError(e, { action: action }) : String((e && e.message) || e); }

  function settingsCard(host, opts) {
    var S = (opts && opts.store) || global.BPStore, R = S && S.eveReminders;
    if (!host || !R || typeof R.settings !== "function") { if (host) host.hidden = true; return Promise.resolve(false); }
    return Promise.resolve().then(function () { return R.settings(); }).then(function (s) {
      if (!s || typeof s !== "object") { host.hidden = true; return false; }
      clear(host); host.hidden = false; host.classList.add("evr-card");
      host.appendChild(el("h3", null, "Event tomorrow - vendors & crew"));
      host.appendChild(el("p", "mnote", "The day before each confirmed event, Helm tells every confirmed vendor what they confirmed (items, quantities, delivery time and place, the event start and their link) and every crew member their tasks with times and their task link, asking them to accept any task still pending. One message per person, never twice. Prices are never in it, and vendors see the event type, not your client's name."));
      var onP = el("p", "mnote au-onoff"); onP.appendChild(doc.createTextNode("These reminders are ")); onP.appendChild(el("b", null, s.enabled === true ? "on" : "off"));
      onP.appendChild(doc.createTextNode(" - switch them in ")); var a = el("a", null, "Settings → Automations"); a.href = "#automations"; a.setAttribute("data-au-go", "eve_reminders"); onP.appendChild(a); onP.appendChild(doc.createTextNode("."));
      host.appendChild(onP);
      if (s.trial_no_send) host.appendChild(el("p", "mnote", "Free trial: these reminders are not sent during the trial, even when switched on."));
      var row = el("div", "evr-row"), lab = el("label", null, "Send at "), sel = el("select"); sel.id = "evr_hour"; lab.htmlFor = "evr_hour";
      for (var hh = 6; hh <= 21; hh++) { var o = el("option", null, hourText(hh)); o.value = String(hh); sel.appendChild(o); }
      sel.value = String(s.send_hour == null ? 10 : s.send_hour);
      row.appendChild(lab); row.appendChild(sel); row.appendChild(el("span", "mnote", " the day before (your studio's time zone; nothing after 10 PM)")); host.appendChild(row);
      var fs = el("fieldset", "evr-set"); fs.appendChild(el("legend", null, "Who gets it"));
      var tv = checkbox("evr_vendors", "Confirmed vendors (by e-mail)", s.to_vendors !== false), tc = checkbox("evr_crew", "Crew with tasks on the event (by e-mail)", s.to_crew !== false);
      fs.appendChild(tv.wrap); fs.appendChild(el("br")); fs.appendChild(tc.wrap); host.appendChild(fs);
      var fw = el("fieldset", "evr-set"); fw.appendChild(el("legend", null, "WhatsApp (from your studio's own number)"));
      var wc = checkbox("evr_wa_crew", "Also on WhatsApp to crew", s.wa_crew !== false), wv = checkbox("evr_wa_vendors", "Also on WhatsApp to vendors", s.wa_vendors === true);
      fw.appendChild(wc.wrap); fw.appendChild(el("br")); fw.appendChild(wv.wrap);
      fw.appendChild(el("p", "mnote", s.wa_ready ? "Your studio WhatsApp number is connected." : "Your studio WhatsApp number is not connected yet (Integrations) - until then these go by e-mail only."));
      host.appendChild(fw);
      var msg = el("p", "mnote"); msg.setAttribute("role", "status"); msg.setAttribute("aria-live", "polite");
      var save = el("button", "btn primary", "Save event tomorrow settings"); save.type = "button"; save.id = "evr_save";
      host.appendChild(msg); var foot = el("div", "actions"); foot.appendChild(save); host.appendChild(foot);
      var can = s.can_edit === true;
      [sel, tv.input, tc.input, wc.input, wv.input, save].forEach(function (x) { x.disabled = !can; });
      if (!can) { msg.textContent = "Only people who can edit Settings can change these."; return true; }
      save.addEventListener("click", function () {
        var patch = { send_hour: Number(sel.value), to_vendors: tv.input.checked, to_crew: tc.input.checked, wa_crew: wc.input.checked, wa_vendors: wv.input.checked };
        var run = function () {
          return Promise.resolve().then(function () { return R.saveSettings(patch); })
            .then(function () { msg.textContent = "Saved."; }, function (e) { msg.textContent = errText(e, "save these settings"); });
        };
        return global.BPUI && global.BPUI.guard ? global.BPUI.guard(save, run, { busyLabel: "Saving…" }) : run();
      });
      return true;
    }, function () { host.hidden = true; return false; });
  }

  // the Day before checklist line (never blocks the checklist: any problem -> the line stays empty)
  function line(host, quoteId, opts) {
    var S = (opts && opts.store) || global.BPStore, R = S && S.eveReminders;
    if (!host || !quoteId || !R || typeof R.status !== "function") return;
    var c = CACHE[quoteId], now = Date.now();
    var paintIt = function (st) { if (!host.isConnected && host.parentNode == null) return; var t = statusText(st); host.textContent = t; host.hidden = !t; };
    if (c && c.st !== undefined) paintIt(c.st);
    if (c && (c.busy || now - c.at < KEEP_MS)) { if (c.busy) c.busy.then(function () { paintIt(CACHE[quoteId].st); }); return; }
    c = CACHE[quoteId] = { at: now, st: c ? c.st : undefined, busy: null };
    c.busy = Promise.resolve().then(function () { return R.status(quoteId); }).then(function (st) { c.st = st || null; }, function () { c.st = null; })
      .then(function () { c.busy = null; paintIt(c.st); });
  }

  global.HelmEveReminders = { settingsCard: settingsCard, line: line, statusText: statusText, hourText: hourText, _cache: CACHE };
})(typeof window !== "undefined" ? window : globalThis);
