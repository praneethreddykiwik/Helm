/* flow-lead-pick.js (R303) - quote flow, step 1: "Fill from a lead".
   A searchable dropdown of the studio's leads that have no quote yet. Picking one fills the boxes the lead has an answer
   for (name, e-mail, phone, event type, date, guests, budget); everything else is typed by hand as before, and every
   filled box can still be changed. Nothing is written when a lead is picked: the lead is linked to this quote when step 1
   itself is saved (see flow.html saveClient), so one person never becomes two leads.
   Shown only while the quote has no saved client. DOM nodes only, no HTML strings. window.HelmLeadPick / require(). */
(function (root) {
  "use strict";
  var FIELDS = ["c_name", "c_email", "c_phone", "c_type", "c_date", "c_guests", "d_bmax"];
  var NEED = [["c_name", "Client name"], ["c_email", "Email"], ["c_phone", "Phone"], ["c_type", "Event type"], ["c_date", "Event date"]];

  // lead row -> { values: {field id: text}, notes: [plain sentences] }. Only what the lead really has, and only what step 1 accepts.
  function plan(lead, o) {
    o = o || {}; var v = {}, notes = [], l = lead || {};
    var t = function (x) { return String(x == null ? "" : x).trim(); };
    if (t(l.name)) v.c_name = t(l.name);
    if (t(l.email)) v.c_email = t(l.email);
    if (t(l.phone)) v.c_phone = t(l.phone);
    if (t(l.event_type)) v.c_type = o.canonType ? o.canonType(t(l.event_type)) : t(l.event_type);
    var d = t(l.event_date).slice(0, 10);
    if (/^\d{4}-\d{2}-\d{2}$/.test(d)) {
      if (o.today && d < o.today) notes.push("The lead's date (" + (o.fmtDate ? o.fmtDate(d) : d) + ") has passed, so pick a new one.");
      else v.c_date = d;
    }
    var g = Number(l.guest_count);
    // R324: the studio's Max guests (o.maxGuests from the flow, never above Helm's 1,00,000): a bigger count is left empty and
    // explained with the sentence every screen uses (o.overMsg); without it, Helm's 1,00,000 as before
    var gmax = o.maxGuests >= 1 ? Math.min(Math.floor(o.maxGuests), 100000) : 100000;
    if (t(l.guest_count) && isFinite(g) && g >= 1) { if (g <= gmax) v.c_guests = String(Math.round(g));
      else notes.push(o.overMsg && g <= 100000 ? "The lead's guest count is " + (o.fmtCount ? o.fmtCount(g) : String(g)) + ". " + o.overMsg : "The lead's guest count is over 100,000, so type it again."); }
    var b = Number(l.budget);
    if (t(l.budget) && isFinite(b) && b > 0) v.d_bmax = o.fmtMoney ? o.fmtMoney(b) : String(b);
    return { values: v, notes: notes };
  }
  // "Wedding · 18/12/2026 · 300 guests · 98998 98999"
  function line(l, o) {
    var p = []; if (l.event_type) p.push(l.event_type); if (l.event_date) p.push(o && o.fmtDate ? o.fmtDate(String(l.event_date).slice(0, 10)) : String(l.event_date).slice(0, 10));
    if (l.guest_count) p.push(l.guest_count + " guests"); if (l.phone) p.push(l.phone); return p.join(" · ");
  }

  // opts: { host, quoteId, search(term) -> Promise<{rows, hasMore}>, today, canonType, fmtDate, fmtMoney, onPick()?,
  //         maxGuests, overMsg, fmtCount (R324: the studio's Max guests and its sentence) }
  function create(opts) {
    var doc = opts.doc || root.document, host = opts.host, store = opts.storage;
    if (store === undefined) { try { store = root.sessionStorage; } catch (e) { store = null; } }
    var KEY = "helm_flow_lead:" + opts.quoteId, chosen = null, linked = null, before = null, rows = [], act = -1, seq = 0, timer = null, isOpen = false, done = false;
    var $ = function (id) { return doc.getElementById(id); };
    function h(tag, attrs, kids) { var e = doc.createElement(tag); Object.keys(attrs || {}).forEach(function (k) { if (k === "text") e.textContent = attrs[k]; else if (k === "cls") e.className = attrs[k]; else e.setAttribute(k, attrs[k]); });
      (kids || []).forEach(function (c) { if (c) e.appendChild(c); }); return e; }

    var input = h("input", { id: "lp_q", type: "text", role: "combobox", autocomplete: "off", spellcheck: "false", maxlength: "80", "aria-expanded": "false", "aria-controls": "lp_list", "aria-autocomplete": "list", "aria-describedby": "lp_note", placeholder: "Pick or search a lead…" });
    var clear = h("button", { type: "button", cls: "lp-clear", text: "Clear" }); clear.hidden = true;
    var arrow = h("span", { cls: "lp-arrow", "aria-hidden": "true" });
    var list = h("div", { id: "lp_list", cls: "lp-list", role: "listbox", "aria-label": "Leads without a quote" }); list.hidden = true;
    var note = h("p", { id: "lp_note", cls: "lp-note", "aria-live": "polite" });
    var box = h("div", { cls: "lp-box" }, [input, arrow, clear, list]);
    var HINT = "Fills in what the lead already has. You type the rest.";
    while (host.firstChild) host.removeChild(host.firstChild);
    host.appendChild(h("label", { "for": "lp_q", text: "Fill from a lead (optional)" })); host.appendChild(box); host.appendChild(note); note.textContent = HINT;
    // typing in the search box is not an edit of the quote: it never reaches the page's "unsaved changes" listeners
    ["input", "change"].forEach(function (t) { host.addEventListener(t, function (e) { e.stopPropagation(); }); });

    function setField(id, v) { var el = $(id); if (!el) return; el.value = v; el.dispatchEvent(new root.Event("input", { bubbles: true })); el.dispatchEvent(new root.Event("change", { bubbles: true })); }
    function snapshot() { var o = {}; FIELDS.forEach(function (k) { var el = $(k); o[k] = el ? el.value : ""; }); return o; }
    function keepTied(l) { try { if (!store) return; if (l) store.setItem(KEY + ":tied", JSON.stringify(l)); else store.removeItem(KEY + ":tied"); } catch (e) {} }
    function missing() { return NEED.filter(function (n) { var el = $(n[0]); return el && !String(el.value || "").trim(); }).map(function (n) { return n[1]; }); }
    function remember() { try { if (!store) return; if (chosen) store.setItem(KEY, JSON.stringify(Object.assign({ before: before }, chosen))); else store.removeItem(KEY); } catch (e) {} }

    function pick(l) {
      if (done) return;
      if (before) FIELDS.forEach(function (k) { var el = $(k); if (el && el.value !== before[k]) setField(k, before[k]); });   // another lead was picked first: its answers go
      else before = snapshot();
      var p = plan(l, opts);
      chosen = { id: String(l.id), name: String(l.name || "Lead"), source: l.source || null, status: l.status || "new" }; remember();
      Object.keys(p.values).forEach(function (k) { setField(k, p.values[k]); });
      close(); input.value = chosen.name; clear.hidden = false;
      var m = missing();
      note.textContent = "Filled from " + chosen.name + ". " + p.notes.concat(m.length ? "Still needed: " + m.join(", ") + "." : "Check it and carry on.").join(" ");
      if (opts.onPick) { try { opts.onPick(l); } catch (e) {} }
      var first = NEED.filter(function (n) { var el = $(n[0]); return el && !String(el.value || "").trim(); })[0], f = first && $(first[0]);
      if (f && f.offsetParent) { try { f.focus(); } catch (e) {} }
    }
    function reset() {
      if (done) return;
      if (before) FIELDS.forEach(function (k) { var el = $(k); if (el && el.value !== before[k]) setField(k, before[k]); });
      before = null; chosen = null; remember(); input.value = ""; clear.hidden = true; note.textContent = HINT; input.focus();
    }

    function paint(msg) {
      while (list.firstChild) list.removeChild(list.firstChild);
      if (msg) list.appendChild(h("div", { cls: "lp-empty", text: msg }));
      rows.forEach(function (l, i) {
        var o = h("div", { id: "lp_o" + i, cls: "lp-opt" + (i === act ? " on" : ""), role: "option", "aria-selected": i === act ? "true" : "false" },
          [h("span", { cls: "lp-nm", text: l.name || "No name" }), h("span", { cls: "lp-mt", text: line(l, opts) || "No event details yet" })]);
        o.addEventListener("mousedown", function (e) { e.preventDefault(); });     // keep the caret in the box until the click lands
        o.addEventListener("click", function () { pick(l); });
        list.appendChild(o);
      });
      if (act >= 0 && rows[act]) input.setAttribute("aria-activedescendant", "lp_o" + act); else input.removeAttribute("aria-activedescendant");
    }
    function move(n) { if (!rows.length) return; act = (act + n + rows.length) % rows.length; paint(); var el = $("lp_o" + act); if (el && el.scrollIntoView) el.scrollIntoView({ block: "nearest" }); }
    function load() {
      var my = ++seq, term = chosen && input.value === chosen.name ? "" : input.value.trim();
      rows = []; act = -1; paint("Loading leads…");
      return Promise.resolve().then(function () { return opts.search(term); }).then(function (r) {
        if (my !== seq || !isOpen) return; rows = (r && r.rows) || [];
        paint(rows.length ? "" : term ? "No lead without a quote matches “" + term + "”." : "No leads are waiting for a quote.");
        if (rows.length && r.hasMore) list.appendChild(h("div", { cls: "lp-empty", text: "Type a name or phone to find more." }));
      }, function () { if (my !== seq || !isOpen) return; rows = []; paint("The leads couldn't be loaded. Type the details yourself, or try again."); });
    }
    function open() { if (isOpen || done) return; isOpen = true; list.hidden = false; input.setAttribute("aria-expanded", "true"); load(); }
    function close() { isOpen = false; seq++; clearTimeout(timer); list.hidden = true; input.setAttribute("aria-expanded", "false"); input.removeAttribute("aria-activedescendant"); rows = []; act = -1; }
    function settle() { close(); input.value = chosen ? chosen.name : ""; }

    input.addEventListener("click", function () { var was = isOpen; open(); if (!was && chosen) { try { input.select(); } catch (e) {} } });   // typing then replaces the picked name
    input.addEventListener("input", function () { if (!isOpen) { isOpen = true; list.hidden = false; input.setAttribute("aria-expanded", "true"); } clearTimeout(timer); timer = setTimeout(load, 250); });
    input.addEventListener("blur", function () { settle(); });
    input.addEventListener("keydown", function (e) {
      if (e.key === "ArrowDown" || e.key === "ArrowUp") { e.preventDefault(); if (!isOpen) open(); else move(e.key === "ArrowDown" ? 1 : -1); }
      else if (e.key === "Enter") { if (isOpen) { e.preventDefault(); if (rows[act]) pick(rows[act]); else if (rows.length === 1) pick(rows[0]); } }
      else if (e.key === "Escape" && isOpen) { e.preventDefault(); e.stopPropagation(); settle(); }
    });
    clear.addEventListener("click", reset);

    return {
      chosen: function () { return done ? null : chosen; },
      pick: pick, reset: reset,
      // the page was reloaded with unsaved typing: the draft brought the boxes back, this brings back WHICH lead they came from
      restore: function () { var v = null, t = null; try { t = store && JSON.parse(store.getItem(KEY + ":tied") || "null"); } catch (e) {} if (t && t.id) linked = { id: String(t.id), name: String(t.name || "Lead"), source: t.source || null, status: t.status || "new", maybe: true };
        try { v = store && JSON.parse(store.getItem(KEY) || "null"); } catch (e) {}
        var el = $("c_name"); if (!v || !v.id || !el || !String(el.value || "").trim()) { chosen = null; remember(); return false; }
        chosen = { id: String(v.id), name: String(v.name || "Lead"), source: v.source || null, status: v.status || "new" }; input.value = chosen.name; clear.hidden = false; note.textContent = "Filled from " + chosen.name + ".";
        if (v.before && typeof v.before === "object") { before = {}; FIELDS.forEach(function (k) { before[k] = String(v.before[k] == null ? "" : v.before[k]); }); }   // R309: Clear after a reload empties the lead's answers too
        return true; },
      // step 1 is saved. No lead picked = the quote has made its own, nothing left to pick. A picked lead is now linked; it
      // can still be swapped (or cleared) while the page is open - the next save of step 1 lets the old one go.
      linked: function () { return linked; },
      // R309: the pair (lead, this quote) the page is about to write, or null when it was let go - kept over a reload, so a save that
      // failed half-way never leaves a lead on a quote for someone else. { maybe: true } = not confirmed yet
      tied: function (l) { linked = l || null; keepTied(linked); },
      saved: function (used) {
        linked = used || null; keepTied(null);
        if (!linked) { if (!chosen) { done = true; close(); host.hidden = true; remember(); } return; }
        if (chosen && chosen.id === linked.id && !isOpen) note.textContent = "Linked to the lead " + linked.name + ". Wrong one? Pick another, or press Clear.";
      },
    };
  }
  var api = { create: create, plan: plan, line: line };
  root.HelmLeadPick = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof window !== "undefined" ? window : globalThis);
