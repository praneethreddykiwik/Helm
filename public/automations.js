/* automations.js - Settings -> Automations (r24 0269, r25 0274).
   1. THE ONE PLACE to switch automations on or off. Every automation that sends something by itself (e-mail /
      WhatsApp to clients, vendors or crew, an e-mail digest or a scheduled bell reminder for the team) is listed in
      plain words with a "Sends to" tag and ONE switch. Everything starts OFF (0274); switching one on asks first
      ("This will e-mail your clients..."). Switching off never asks. The switch calls automation_switch(key, on) -
      Settings edit, checked and logged in the database. Each feature's own card keeps its details (times,
      words, channels) but no longer has its own on / off - it links here.
   2. "Run-sheet reminders" card: the default reminder times + e-mail / WhatsApp (on / off is in the list).
   3. "Enquiry form" card: the studio's public link, the instant thank-you e-mail and its words, the bell.
   Reads / writes only through BPStore.automation. DOM API only (no HTML strings). */
(function (global) {
  "use strict";
  if (typeof document === "undefined") return;
  var doc = document, started = false;
  function h(tag, attrs, kids) {
    var el = doc.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      var v = attrs[k]; if (v === null || v === undefined || v === false) return;
      if (k === "text") el.textContent = String(v); else if (k === "cls") el.className = v; else el.setAttribute(k, v === true ? "" : String(v));
    });
    (kids || []).forEach(function (c) { if (c === null || c === undefined || c === false) return; el.appendChild(typeof c === "string" ? doc.createTextNode(c) : c); });
    return el;
  }
  function errText(e, action) { return (global.BPUI && BPUI.friendlyError) ? BPUI.friendlyError(e, { action: action }) : String((e && e.message) || e); }
  function chk(id, label, on) { var i = h("input", { type: "checkbox", id: id }); i.checked = !!on; return { input: i, el: h("label", { cls: "au-chk", for: id }, [i, " " + label]) }; }
  var TIMES = [[120, "2 hours"], [60, "1 hour"], [30, "30 min"], [15, "15 min"], [10, "10 min"], [5, "5 min"], [0, "At the start"]];
  function offText(a) {
    a = (Array.isArray(a) ? a : []).slice().sort(function (x, y) { return y - x; });
    return a.map(function (m) { return m === 0 ? "at the start" : m % 60 === 0 ? (m / 60) + (m === 60 ? " hour" : " hours") + " before" : m + " min before"; }).join(" + ");
  }
  function daysText(a) {
    a = (Array.isArray(a) ? a : []).slice().sort(function (x, y) { return y - x; });
    if (!a.length) return "";
    return a.map(function (d) { return d === 0 ? "on the last day" : d + (d === 1 ? " day" : " days"); }).join(" and ") + " before";
  }
  var SENDS = { clients: "Clients", team: "Team", vendors: "Vendors", crew: "Staff", nothing: "Sends nothing" };

  /* ---- the list: key = the database key (automation_switch); sends = who gets something; ask = the confirm text ---- */
  var GROUPS = [
    ["clients", "Messages to your clients"],
    ["team", "Reminders and alerts for your team"],
    ["outside", "Messages to vendors and staff"],
    ["nothing", "Helps by itself, sends nothing"]
  ];
  function registry() {
    return [
      { key: "pay_reminders", group: "clients", name: "Payment reminders", sends: ["clients"], how: "E-mail / WhatsApp",
        what: "Reminds a client before, on and after each payment is due. Stops as soon as it is paid.", hash: "#payment-reminders",
        ask: "This will e-mail (or WhatsApp) your clients before, on and after each payment is due.",
        detail: function (d) { var p = d.pay || {}; if (p.before_days == null) return "";
          return p.before_days + " days before" + (p.on_due ? " · on the day" : "") + (p.max_overdue ? " · up to " + p.max_overdue + " after" : ""); } },
      { key: "client_followups", group: "clients", name: "Client follow-ups", sends: ["clients"], how: "E-mail / WhatsApp",
        what: "Follows up when a client opened their quote or booklet but has not approved yet.", hash: "#client-messages",
        ask: "This will message your clients a few days after they open their quote, until they approve.",
        detail: function (d) { var f = d.followups || {}; return f.delay_days ? f.delay_days + " days after they open it · up to " + (f.max || 1) : ""; } },
      { key: "quote_expiry_client", group: "clients", name: "Quote expiry reminder", sends: ["clients"], how: "E-mail",
        what: "E-mails the client a few days before their quote stops being valid.", hash: "#quote-validity",
        ask: "This will e-mail your clients before their quote expires.",
        detail: function (d) { var q = d.quote_validity || {}; return q.enabled === false ? "Quote validity is off" : daysText(q.reminder_days); } },
      { key: "enquiry", group: "clients", name: "Enquiry form → Leads", sends: ["clients"], how: "E-mail",
        what: "Opens your public enquiry form. Every enquiry becomes a lead and gets an instant thank-you e-mail.", hash: "#enquiry-form",
        ask: "This will open your public enquiry form and e-mail a thank-you to everyone who fills it in." },
      { key: "viewed_alert", group: "team", name: "Viewed but not approved", sends: ["team"], how: "Bell",
        what: "Tells the event owner when a client opened the quote but has not approved after a few days.", hash: "#link-views",
        ask: "This will tell the event owner in the bell when a client viewed a quote but has not approved.",
        detail: function (d) { return d.viewed_days ? d.viewed_days + " days after they open it" : ""; } },
      { key: "quote_expiry_team", group: "team", name: "Quote expiry alert", sends: ["team"], how: "Bell",
        what: "Tells your team in the bell before a quote expires, and the day after it expired.", hash: "#quote-validity",
        ask: "This will tell your team in the bell before a quote expires." },
      { key: "overdue_bell", group: "team", name: "Overdue payment alert", sends: ["team"], how: "Bell",
        what: "Tells your team in the bell when a client payment is overdue.", hash: "#payment-schedules",
        ask: "This will tell your team in the bell the day after a client payment was due and not paid." },
      { key: "low_stock", group: "team", name: "Low stock warnings", sends: ["team"], how: "Bell",
        what: "Warns when events on the same date need more of an item than you own.", hash: "#client-messages",
        ask: "This will warn your team in the bell when events on the same date need more of an item than you own." },
      { key: "event_reminders", group: "team", name: "Event reminders", sends: ["team"], how: "Bell + event chat",
        what: "Reminds your team before each confirmed event, and again the day before.", hash: "#event-reminders",
        ask: "This will remind your whole team in the bell and the event chat before every confirmed event.",
        detail: function (d) { return d.event_days ? d.event_days + " days before + the day before" : ""; } },
      { key: "inbox_email", group: "team", name: "E-mail of missed notifications", sends: ["team"], how: "E-mail",
        what: "E-mails each team member the notifications they have not read - once a day, or instantly for important ones. Each person can change their own.", hash: "#notifications",
        ask: "This will e-mail your team members about notifications they have not read (once a day unless they choose otherwise).",
        detail: function (d) { var i = d.inbox || {}; return i.digest_default === "instant_important" ? "instant, important only" : i.digest_default === "daily" ? "daily at " + (i.digest_hour == null ? 8 : i.digest_hour) + ":00" : ""; } },
      { key: "wa_forward", group: "team", name: "WhatsApp copies of notifications", sends: ["team"], how: "WhatsApp",
        what: "Team members who opt in on their profile get their bell notifications on WhatsApp.", hash: "#whatsapp",
        ask: "This will send a WhatsApp copy of bell notifications to every team member who opted in.",
        detail: function (d) { return d.studio_whatsapp ? "" : "add your studio WhatsApp number first"; } },
      { key: "vendor_reminders", group: "outside", name: "Vendor request reminders", sends: ["vendors"], how: "E-mail / WhatsApp",
        what: "Reminds a vendor 24 and 48 hours after a request they have not answered yet.",
        ask: "This will e-mail (or WhatsApp) your vendors again when they have not answered a request." },
      { key: "vendor_invoice_ask", group: "outside", name: "Please send your invoice", sends: ["vendors"], how: "E-mail",
        what: "Asks a confirmed vendor for their invoice at 10:00 the day after the event, and again 3 and 7 days later. Stops when the invoice is in.",
        ask: "This will e-mail your confirmed vendors after each event and ask for their invoice." },
      { key: "eve_reminders", group: "outside", name: "Event tomorrow - vendors & crew", sends: ["vendors", "crew"], how: "E-mail · WhatsApp", hash: "#event-tomorrow",
        what: "The day before each confirmed event, tells every confirmed vendor what they confirmed (items, quantities, delivery time, place) and every crew member their tasks, with their link and a nudge to accept tasks still pending. One message per person per channel.",
        ask: "This will e-mail (and WhatsApp, from your studio number) your confirmed vendors and your crew the day before each confirmed event.",
        detail: function (d) { return d.eve_hour == null ? "" : "at " + (Number(d.eve_hour) % 12 || 12) + ":00 " + (Number(d.eve_hour) < 12 ? "AM" : "PM") + " the day before"; } },
      { key: "delivery", group: "outside", name: "Delivery & arrival reminders", sends: ["vendors", "crew"], how: "E-mail · event chat · bell",
        what: "Reminds a vendor or staff member before a delivery or arrival is due, and tracks their reply.", hash: "#delivery-reminders",
        ask: "This will e-mail your vendors and staff before each delivery or arrival is due.",
        detail: function (d) { return offText(d.delivery_offsets); } },
      { key: "runsheet", group: "outside", name: "Run-sheet reminders", sends: ["team", "crew", "vendors"], how: "Bell · e-mail · WhatsApp",
        what: "Reminds the person who owns a run-sheet line before it starts.", hash: "#runsheet-reminders",
        ask: "This will remind the owner of each run-sheet line before it starts - by bell and e-mail for your team, by WhatsApp and e-mail for staff and vendors.",
        detail: function (d) { return offText(d.runsheet_offsets); } },
      { key: "assign_whatsapp", group: "outside", name: "Tell staff about new work", sends: ["crew"], how: "WhatsApp",
        what: "Sends a WhatsApp to a staff member when they are given a run-sheet line or a task.",
        ask: "This will WhatsApp your staff each time they are given a run-sheet line or a task." },
      { key: "staff_email", group: "outside", name: "E-mail staff their tasks", sends: ["crew"], how: "E-mail",
        what: "E-mails a staff member their tasks when they are given work, their task reminders, and a short update when the office changes their tasks or the event (one e-mail per person per event, a few minutes after the last change). Every e-mail has their permanent task link. Needs an e-mail on their staff record (or a linked Helm login).",
        ask: "This will e-mail your staff their tasks each time they are given work, their task reminders, and an update when their tasks or the event change." },
      { key: "crew_shifts", group: "outside", name: "Open shift messages", sends: ["crew"], how: "WhatsApp",
        what: "Sends a WhatsApp to free staff when you post an open shift.", hash: "#crew",
        ask: "This will WhatsApp every free staff member each time you post an open shift." },
      { key: "auto_schedule", group: "nothing", name: "Payment schedule on approval", sends: ["nothing"], how: "",
        what: "Adds your default payment schedule to an event when the client approves (never changes one you made).", hash: "#payment-schedules" },
      { key: "quoteLead", group: "nothing", name: "Quotes → Leads", sends: ["nothing"], how: "", always: true,
        what: "Every quote with a client name is added to Leads and moves along with it.", href: "leads.html" }
    ];
  }

  function askFirst(it) {
    var msg = it.ask + " You can switch it off here at any time.";
    var opts = { title: "Switch on " + it.name + "?", okLabel: "Switch on" };
    try {
      if (global.BPUI && typeof BPUI.confirm === "function") return Promise.resolve(BPUI.confirm(msg, opts));
      if (global.HelmUI && typeof HelmUI.confirm === "function") return Promise.resolve(HelmUI.confirm({ title: opts.title, body: msg, confirmLabel: opts.okLabel }));
      if (typeof global.confirm === "function") return Promise.resolve(global.confirm(msg));
    } catch (e) { return Promise.resolve(false); }
    return Promise.resolve(false);   // nobody to ask: never switch on silently
  }

  function rowEl(it, state, A) {
    var sw = h("input", { type: "checkbox", cls: "au-sw", role: "switch", "aria-label": it.name + " on or off" });
    var st = h("span", { cls: "au-state" });
    var tags = h("span", { cls: "au-tags" }, [h("span", { cls: "au-tl", text: it.sends[0] === "nothing" ? "" : "Sends to:" })]
      .concat(it.sends.map(function (s) { return h("span", { cls: "au-tag au-t-" + s, text: SENDS[s] }); }))
      .concat(it.how ? [h("span", { cls: "au-how", text: it.how })] : []));
    var link = it.href ? h("a", { cls: "btn sm au-go", href: it.href, text: "Open Leads" })
      : it.hash ? h("a", { cls: "btn sm au-go", href: it.hash, text: "Settings" }) : null;
    // R285: a "#section" Settings link must open that Settings section. Another click handler on the page
    // rewrote the address without a hashchange, so the section never switched - set it the normal way.
    if (!it.href && it.hash && link) link.addEventListener("click", function (e) {
      e.preventDefault();
      if (location.hash === it.hash) { try { window.dispatchEvent(new HashChangeEvent("hashchange")); } catch (x) {} }
      else location.hash = it.hash;
    });
    var det = h("span", { cls: "au-det" });
    var row = h("li", { cls: "au-row", "data-auto": it.key }, [
      h("div", { cls: "au-txt" }, [h("b", { text: it.name }), h("span", { cls: "au-what", text: it.what }), tags, det]),
      h("div", { cls: "au-ctl" }, [st, sw, link])
    ]);
    function paint() {
      var ov = state.ov, on = !!(ov && ov.on && ov.on[it.key]);
      var d = it.detail && ov ? it.detail(ov.details || {}) : "";
      det.textContent = d || ""; det.hidden = !d;
      if (it.always) { st.textContent = "Always on"; st.className = "au-state au-on"; sw.hidden = true; return; }
      if (!ov || ((it.key === "vendor_invoice_ask" || it.key === "eve_reminders") && ov.on && !(it.key in ov.on))) { st.textContent = "Not set up yet"; st.className = "au-state au-na"; sw.hidden = true; row.classList.add("au-dim"); return; }
      row.classList.remove("au-dim");
      st.textContent = on ? "On" : "Off"; st.className = "au-state " + (on ? "au-on" : "au-off");
      sw.hidden = false; sw.checked = on; sw.disabled = !state.canEdit;
    }
    sw.addEventListener("change", function () {
      var on = sw.checked;
      sw.disabled = true;
      Promise.resolve(on ? askFirst(it) : true).then(function (yes) {
        if (!yes) { sw.checked = !on; sw.disabled = !state.canEdit; return; }
        st.textContent = "Saving…";
        return Promise.resolve().then(function () { return A.switchOn(it.key, on); }).then(function (ov) {
          if (ov && ov.on) state.ov = ov;
          state.repaint();
          if (state.onChange) state.onChange(it.key, on);
        }, function (e) {
          sw.checked = !on; sw.disabled = !state.canEdit; st.textContent = errText(e, "change this automation"); st.className = "au-state au-err";
        });
      });
    });
    return { el: row, paint: paint };
  }

  function overview(card, A, ov, onChange) {
    var state = { ov: ov, canEdit: !!(ov && ov.can_edit), onChange: onChange };
    var items = registry(), rows = [];
    while (card.firstChild) card.removeChild(card.firstChild);
    card.appendChild(h("h3", { text: "Automations" }));
    card.appendChild(h("p", { cls: "mnote", text: "Everything Helm can do by itself, in one place. Each one is off until you switch it on here - nothing is sent to your clients, team, vendors or staff before that." }));
    if (!ov) card.appendChild(h("p", { cls: "mnote au-warn", text: "These switches need the latest Helm update. Until it is installed, nothing on this list sends anything." }));
    else if (!state.canEdit) card.appendChild(h("p", { cls: "mnote", text: "Only people who can edit Settings can switch these on or off." }));
    if (ov && ov.trial_no_send) card.appendChild(h("p", { cls: "mnote", text: "Free trial: nothing is sent to clients during the trial - these automatic e-mails and WhatsApp messages stay off even when switched on, and every send button shows a preview instead." }));
    /* R311: a filter over the long list - words (name, what it does, who it sends to) and On / Off. Only hides rows on screen. */
    var fq = h("input", { type: "search", id: "au_q", cls: "au-fq", placeholder: "Find an automation", autocomplete: "off", maxlength: "60", "aria-label": "Find an automation" });
    var fs = h("select", { id: "au_show", cls: "au-fs", "aria-label": "Show" }, [["", "All"], ["on", "On only"], ["off", "Off only"]].map(function (o) { return h("option", { value: o[0], text: o[1] }); }));
    var fn = h("span", { cls: "au-fn", role: "status", "aria-live": "polite" });
    card.appendChild(h("div", { cls: "au-filter" }, [fq, fs, fn]));
    var blocks = [];
    GROUPS.forEach(function (g) {
      var mine = items.filter(function (it) { return it.group === g[0]; });
      if (!mine.length) return;
      var ul = h("ul", { cls: "au-list" });
      mine.forEach(function (it) { var r = rowEl(it, state, A); r.it = it; rows.push(r); ul.appendChild(r.el); });
      var hd = h("h4", { cls: "au-grp", text: g[1] });
      card.appendChild(hd);
      card.appendChild(ul);
      blocks.push({ hd: hd, ul: ul });
    });
    var none = h("p", { cls: "mnote au-none", text: "No automation matches. Clear the search to see them all." }); none.hidden = true; card.appendChild(none);
    function applyFilter() {
      var q = String(fq.value || "").trim().toLowerCase(), want = fs.value, ov = state.ov, shown = 0;
      rows.forEach(function (r) {
        var it = r.it, on = !!(ov && ov.on && ov.on[it.key]) || !!it.always;
        var txt = (it.name + " " + it.what + " " + it.sends.map(function (x) { return SENDS[x]; }).join(" ") + " " + (it.how || "")).toLowerCase();
        var ok = (!q || q.split(/\s+/).every(function (w) { return txt.indexOf(w) >= 0; })) && (!want || (want === "on") === on);
        r.el.hidden = !ok; if (ok) shown++;
      });
      blocks.forEach(function (b) { var any = Array.prototype.some.call(b.ul.children, function (li) { return !li.hidden; }); b.hd.hidden = !any; b.ul.hidden = !any; });
      none.hidden = shown > 0;
      fn.textContent = (q || want) ? shown + " of " + rows.length + " shown" : "";
    }
    fq.addEventListener("input", applyFilter); fs.addEventListener("change", applyFilter);
    filterReset = function () { fq.value = ""; fs.value = ""; applyFilter(); };
    state.repaint = function () { rows.forEach(function (r) { r.paint(); }); if (fq.value || fs.value) applyFilter(); };
    state.repaint();
    card.hidden = false;
    return state;
  }

  function runsheetCard(card, A, cfg, canEdit) {
    var picked = (cfg.runsheet_offsets || [15, 0]).slice();
    var chips = h("div", { cls: "au-chips", role: "group", "aria-label": "Default reminder times" });
    TIMES.forEach(function (t) {
      var b = h("button", { type: "button", cls: "au-chip", "aria-pressed": picked.indexOf(t[0]) >= 0 ? "true" : "false", text: t[0] === 0 ? t[1] : t[1] + " before" });
      b.addEventListener("click", function () {
        var i = picked.indexOf(t[0]);
        if (i >= 0) picked.splice(i, 1); else if (picked.length < 4) picked.push(t[0]); else { msg.textContent = "Pick up to 4 reminder times."; return; }
        b.setAttribute("aria-pressed", i >= 0 ? "false" : "true"); msg.textContent = "";
      });
      chips.appendChild(b);
    });
    var em = chk("au_rs_email", "Send e-mail reminders", cfg.runsheet_email);
    var wa = chk("au_rs_wa", "Send WhatsApp reminders to staff and vendors", cfg.runsheet_whatsapp);
    var msg = h("p", { cls: "mnote", role: "status", "aria-live": "polite" });
    var save = h("button", { type: "button", cls: "btn primary", id: "au_rs_save", text: "Save run-sheet reminders" });
    while (card.firstChild) card.removeChild(card.firstChild);
    card.appendChild(h("h3", { text: "Run-sheet reminders" }));
    card.appendChild(h("p", { cls: "mnote", text: "On the run-sheet, pick a real person as the Owner of a line. Once “Run-sheet reminders” is switched on in Automations, Helm reminds them at these times before the line starts: team members in the bell and by e-mail, staff and vendors by WhatsApp (and e-mail when they have one). Each line can choose its own time or switch its reminder off." }));
    card.appendChild(h("fieldset", { cls: "au-set" }, [h("legend", { text: "Default reminder times" }), chips]));
    card.appendChild(h("fieldset", { cls: "au-set" }, [h("legend", { text: "How" }), em.el, wa.el]));
    if (cfg.trial_no_send) card.appendChild(h("p", { cls: "mnote", text: "Free trial: reminders show in the bell and the event group only (no e-mail or WhatsApp)." }));
    card.appendChild(msg); card.appendChild(h("div", { cls: "actions" }, [save])); card.hidden = false;
    if (!canEdit) { Array.prototype.forEach.call(card.querySelectorAll("input,button"), function (x) { x.disabled = true; }); msg.textContent = "Only people who can edit Settings can change these."; return; }
    save.addEventListener("click", function () {
      if (!picked.length) { msg.textContent = "Pick at least one reminder time."; return; }
      // on / off is NOT sent from here: it lives in the Automations list (one place)
      var patch = { runsheet_email: em.input.checked, runsheet_whatsapp: wa.input.checked, runsheet_offsets: picked.slice() };
      var run = async function () {
        try { await A.save(patch); msg.textContent = "Saved. Default: " + offText(picked) + "."; }
        catch (e) { msg.textContent = errText(e, "save the run-sheet reminders"); }
      };
      return global.BPUI && BPUI.guard ? BPUI.guard(save, run, { busyLabel: "Saving…" }) : run();
    });
  }

  function enquiryCard(card, A, cfg, canEdit, ov, onSwitched) {
    var slug = String(cfg.public_slug || "");
    var url = slug ? (location.origin + "/" + encodeURIComponent(slug) + "/enquiry") : "";
    // R287: say plainly whether the form is open - the link shows "This link isn't available" while it is off
    var known = !!(ov && ov.on && ("enquiry" in ov.on)), isOn = !!(known && ov.on.enquiry), trial = !!(ov && ov.trial_no_send);
    var link = h("input", { type: "text", id: "au_eq_link", readonly: true, value: url || "Set your client link name in General first", "aria-label": "Your enquiry form link" });
    var copy = h("button", { type: "button", cls: "btn sm", text: "Copy link" }), open = h("a", { cls: "btn sm", href: url || "#", target: "_blank", rel: "noopener", text: "Open" });
    if (!url) { copy.disabled = true; open.hidden = true; }
    if (known && !isOn) open.hidden = true;
    var stLine = null;
    if (url && known) {
      var badge = h("span", { cls: "au-state " + (isOn ? "au-on" : "au-off"), text: isOn ? "On" : "Off" });
      var words = isOn ? (trial ? "Switched on - the form opens for clients once your studio is on a paid plan (free trial)." : "The form is open - anyone with the link can send you an enquiry.")
        : "The form is off - until you turn it on, the link shows \u201cThis link isn\u2019t available\u201d.";
      var kids = [badge, h("span", { cls: "au-eq-words", text: words })];
      if (!isOn && canEdit) {
        var turn = h("button", { type: "button", cls: "btn sm primary", id: "au_eq_turn", text: "Turn on form" });
        turn.addEventListener("click", function () {
          var it = registry().filter(function (x) { return x.key === "enquiry"; })[0] || { name: "Enquiry form", ask: "" };
          turn.disabled = true;
          Promise.resolve(askFirst(it)).then(function (yes) {
            if (!yes) { turn.disabled = false; return; }
            return Promise.resolve(A.switchOn("enquiry", true)).then(function (nov) { if (onSwitched) onSwitched(nov); },
              function (e) { turn.disabled = false; msg.textContent = errText(e, "turn on the enquiry form"); });
          });
        });
        kids.push(turn);
      }
      stLine = h("div", { cls: "au-eq-status", role: "status" }, kids);
    }
    copy.addEventListener("click", function () {
      var done = function () { msg.textContent = "Link copied. Put it on your website, Instagram or WhatsApp."; };
      try { navigator.clipboard.writeText(url).then(done, function () { link.select(); done(); }); } catch (e) { link.select(); done(); }
    });
    var rep = chk("au_eq_reply", "Send an instant thank-you e-mail", cfg.enquiry_reply);
    var txt = h("textarea", { id: "au_eq_text", rows: "3", maxlength: "600", placeholder: "Hi {name}, thank you for your enquiry with {studio}. We have your details and will get back to you shortly." });
    txt.value = cfg.enquiry_reply_text || "";
    var bell = chk("au_eq_bell", "Show new enquiries in the bell", cfg.enquiry_notify);
    var msg = h("p", { cls: "mnote", role: "status", "aria-live": "polite" });
    var save = h("button", { type: "button", cls: "btn primary", id: "au_eq_save", text: "Save enquiry form" });
    while (card.firstChild) card.removeChild(card.firstChild);
    card.appendChild(h("h3", { text: "Enquiry form" }));
    card.appendChild(h("p", { cls: "mnote", text: "Share one link and every enquiry lands in Leads by itself (source “Enquiry form”, stage New). The client sees only your studio name and a short form. The form opens when “Enquiry form → Leads” is switched on in Automations." }));
    if (stLine) card.appendChild(stLine);
    card.appendChild(h("div", { cls: "au-link" }, [link, copy, open]));
    card.appendChild(h("fieldset", { cls: "au-set" }, [h("legend", { text: "Instant reply" }), rep.el,
      h("label", { cls: "au-lbl", for: "au_eq_text", text: "Your words (leave empty for the default). You can use {name} {studio} {event}." }), txt]));
    card.appendChild(bell.el);
    if (typeof cfg.enquiries_7d === "number") card.appendChild(h("p", { cls: "mnote", text: "Enquiries in the last 7 days: " + cfg.enquiries_7d }));
    if (cfg.trial_no_send) card.appendChild(h("p", { cls: "mnote", text: "Free trial: enquiries become leads, but the thank-you e-mail is not sent." }));
    card.appendChild(msg); card.appendChild(h("div", { cls: "actions" }, [save])); card.hidden = false;
    if (!canEdit) { Array.prototype.forEach.call(card.querySelectorAll("input:not([readonly]),textarea,button:not(.btn.sm)"), function (x) { x.disabled = true; }); save.disabled = true; msg.textContent = "Only people who can edit Settings can change these."; return; }
    save.addEventListener("click", function () {
      var t = txt.value.trim();
      if (/[<>]/.test(t)) { msg.textContent = "The reply cannot contain < or >."; return; }
      var patch = { enquiry_reply: rep.input.checked, enquiry_reply_text: t || null, enquiry_notify: bell.input.checked };
      var run = async function () {
        try { await A.save(patch); msg.textContent = "Saved."; }
        catch (e) { msg.textContent = errText(e, "save the enquiry form"); }
      };
      return global.BPUI && BPUI.guard ? BPUI.guard(save, run, { busyLabel: "Saving…" }) : run();
    });
  }

  /* ---- R287: the overview is read ONCE per page load and shared (the list, the enquiry card, the status lines) ---- */
  var ovOnce = null;
  function overviewOnce(A) {
    if (!ovOnce) ovOnce = Promise.resolve().then(function () { return A && A.overview ? A.overview() : null; }).catch(function () { return null; });
    return ovOnce;
  }

  /* ---- R287: the cards of Team reminders and Client messages say whether their automation is on.
     A card (or a fieldset inside one) marked data-au-key="<automation key>" gets one line at its top:
     an On / Off pill + "Change in Automations" (opens Settings -> Automations). Read-only: it never saves anything.
     No overview (old database, error) or an unknown key = no line at all. Cards built later are caught by a
     MutationObserver; a toggle in the Automations list repaints the pills. ---- */
  var liveOn = null, stObs = null;
  function goAutomations(e) {
    if (e) e.preventDefault();
    if (location.hash === "#automations") { try { global.dispatchEvent(new HashChangeEvent("hashchange")); } catch (x) {} }
    else location.hash = "#automations";
  }
  /* R311: every "#automations" link that names one automation (data-au-go="<key>", or a "Change in Automations" line inside
     a [data-au-key] box) opens Settings -> Automations AND goes to that row: scrolled to the middle, briefly highlighted,
     its switch focused. Links that name no automation open the list at the top, as before. Never switches anything. */
  var rowSeq = 0;
  function goRow(key) {
    var my = ++rowSeq, n = 0;
    (function go() {
      if (my !== rowSeq) return;
      var row = doc.querySelector('#autoCard li.au-row[data-auto="' + String(key).replace(/[^a-z_]/gi, "") + '"]');
      if (row && row.hidden && filterReset) filterReset();
      if (row && row.offsetParent !== null) {
        try { row.scrollIntoView({ block: "center", behavior: "smooth" }); } catch (x) { row.scrollIntoView(); }
        row.classList.add("au-hit"); setTimeout(function () { row.classList.remove("au-hit"); }, 2600);
        var sw = row.querySelector(".au-sw");
        if (sw && !sw.hidden && !sw.disabled) { try { sw.focus({ preventScroll: true }); } catch (x) {} }
        return;
      }
      if (n++ < 40) setTimeout(go, 250);
    })();
  }
  if (typeof doc.addEventListener === "function") doc.addEventListener("click", function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[href="#automations"]') : null;
    if (!a || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    var box = a.closest("[data-au-key]"), key = a.getAttribute("data-au-go") || (a.classList.contains("au-ref-go") && box ? box.getAttribute("data-au-key") : "");
    goAutomations(e);
    if (key) goRow(key); else rowSeq++;
  });
  var filterReset = null;
  function statusPaint() {
    if (!liveOn) return;
    Array.prototype.forEach.call(doc.querySelectorAll("[data-au-key]"), function (box) {
      var key = box.getAttribute("data-au-key");
      if (!(key in liveOn)) return;
      var on = !!liveOn[key], line = null;
      for (var i = 0; i < box.children.length; i++) { if (box.children[i].classList.contains("au-ref")) { line = box.children[i]; break; } }
      if (!line) {
        var pill = h("span", { cls: "au-state" });
        var a = h("a", { cls: "au-ref-go", href: "#automations", text: "Change in Automations" });   // R311: the click is handled below (lands on this row)
        line = h("p", { cls: "au-ref" }, [pill, a]);
        var head = null;
        for (var j = 0; j < box.children.length; j++) { var t = box.children[j].tagName; if (t === "H3" || t === "LEGEND") { head = box.children[j]; break; } }
        if (head) box.insertBefore(line, head.nextSibling); else box.insertBefore(line, box.firstChild);
        box.classList.add("au-has-ref");   // R288: the pill says it now - hide the older "On / off: Automations -> ..." words
      }
      var p = line.firstChild;
      if (p.getAttribute("data-on") === String(on)) return;
      p.setAttribute("data-on", String(on));
      p.className = "au-state " + (on ? "au-on" : "au-off");
      p.textContent = on ? "On" : "Off";
      p.setAttribute("aria-label", (on ? "Switched on" : "Switched off") + " in Automations");
    });
  }
  function statusLines(ov) {
    if (!ov || !ov.on || typeof ov.on !== "object") return;
    liveOn = {}; Object.keys(ov.on).forEach(function (k) { liveOn[k] = !!ov.on[k]; });
    statusPaint();
    if (stObs || typeof MutationObserver === "undefined") return;
    var root = doc.getElementById("app") || doc.body, queued = false;
    stObs = new MutationObserver(function () {
      if (queued) return; queued = true;
      setTimeout(function () { queued = false; statusPaint(); }, 0);
    });
    stObs.observe(root, { childList: true, subtree: true });
  }
  function statusSet(key, on) { if (liveOn && key) { liveOn[key] = !!on; statusPaint(); } }

  async function init() {
    if (started) return; started = true;
    var S = global.BPStore, A = S && S.automation;
    var card = doc.getElementById("autoCard"), rs = doc.getElementById("rsrCard"), eq = doc.getElementById("enqCard");
    if (!card || !A) return;
    var ov = null, cfg = null;
    ov = await overviewOnce(A);
    statusLines(ov);
    try { cfg = await A.settings(); } catch (e) { cfg = null; }
    var canEdit = !!(ov && ov.can_edit) || !!(cfg && cfg.can_manage);
    // R287: the enquiry card follows the "Enquiry form -> Leads" switch (both ways)
    var drawEq = function (o) { if (cfg && eq) enquiryCard(eq, A, cfg, canEdit, o, function (nov) {
      if (nov && nov.on) { ov = nov; statusSet("enquiry", true); overview(card, A, ov, onSw); drawEq(ov); }
      else onSw("enquiry", true);
    }); };
    var onSw = function (key, on) { statusSet(key, on); if (key !== "enquiry") return; Promise.resolve(A.overview ? A.overview() : null).then(function (o) { if (o) { ov = o; drawEq(ov); } }, function () {}); };
    overview(card, A, ov, onSw);
    if (cfg && rs) runsheetCard(rs, A, cfg, canEdit);
    drawEq(ov);
  }
  global.HelmAutomations = { init: init, statusLines: statusLines, registry: registry, offText: offText, daysText: daysText, overview: overview, GROUPS: GROUPS };
})(window);
