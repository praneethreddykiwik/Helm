/* vendor-requests-ui.js - Vendors page, "Requests & invoices" tab (0256, r23).
   Assign a vendor to an event (what / when / where / details / agreed amount) -> the vendor answers from a one-tap
   link (or a planner records the answer) -> reassign / cancel; the vendor's invoices arrive from the same link and
   Finance approves (-> vendor bill = Actual cost in Budget / Closure / Insights), queries or rejects them; payments
   go through the existing vendor-bill payout (paid / partial / due). Every call is an RPC that checks the studio and
   the Vendors / Finance areas in the database. DOM built with textContent only (no innerHTML of data).
   R259 (0447): products with prices, the vendor's offer (approve / ask to change / decline), "Ask for the invoice", invoice products - vendor-flow.js.
   Amounts are in the event's currency. A server without 0447 keeps the older request form and answers. */
(function (global) {
  "use strict";
  var doc = global.document;
  if (!doc) return;
  var S = function () { return global.BPStore; }, U = function () { return global.BPUI; };
  var qs = new URLSearchParams(global.location.search);
  var quoteId = qs.get("quote") || qs.get("id") || null;
  var wantReq = /^[0-9a-f-]{36}$/i.test(qs.get("req") || "") ? qs.get("req") : null;   // R261: a notice opens its own request
  var state = { q: "", rows: [], filter: wantReq ? "all" : "open", pay: {}, arr: {}, ev: {}, seeMoney: false, canAssign: false, canReview: false, vendors: null, events: null, loaded: false };

  function h(tag, attrs, kids) {
    var el = doc.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      var v = attrs[k]; if (v === null || v === undefined || v === false) return;
      if (k === "text") el.textContent = String(v); else if (k === "cls") el.className = v;
      else if (k === "on") Object.keys(v).forEach(function (e) { el.addEventListener(e, v[e]); });
      else el.setAttribute(k, v === true ? "" : String(v));
    });
    (kids || []).forEach(function (c) { if (c === null || c === undefined || c === false) return; el.appendChild(typeof c === "string" ? doc.createTextNode(c) : c); });
    return el;
  }
  function clear(el) { while (el && el.firstChild) el.removeChild(el.firstChild); }
  function toast(msg, type) { try { U().toast(msg, { type: type || "info" }); } catch (e) { /* ignore */ } }
  // R327 VEND-01: the server's own reason first ("TDS cannot be more than the invoice"), never only "Something went wrong"
  function friendly(e, action) { var t = F() && F()._pure && F()._pure.said ? F()._pure.said(e) : ""; if (t) return t; try { return U().friendlyError(e, { action: action }); } catch (x) { return (e && e.message) || "Something went wrong."; } }
  // R327 VEND-06: a message under the field itself (red box, aria-invalid, scrolled to and focused) plus the line at the bottom
  function fieldFail(errEl, el, msg) {
    errEl.textContent = msg; errEl.hidden = false;
    var root = errEl.parentNode; if (root) Array.prototype.forEach.call(root.querySelectorAll(".vrq-ferr"), function (n) { var f = n._for; if (f) { f.removeAttribute("aria-invalid"); f.classList.remove("fv-error"); } n.parentNode.removeChild(n); });
    if (!el || !el.isConnected) return false;
    var m = h("p", { cls: "fv-msg vrq-ferr", id: "vrqE" + (++ferrN), text: msg }); m._for = el;
    el.setAttribute("aria-invalid", "true"); el.setAttribute("aria-describedby", m.id); el.classList.add("fv-error");
    (el.closest(".fld") || el.parentNode).appendChild(m);
    var off = function () { if (m.parentNode) m.parentNode.removeChild(m); el.removeAttribute("aria-invalid"); el.removeAttribute("aria-describedby"); el.classList.remove("fv-error"); try { el.closest(".uip-date-wrap").querySelector(".uip-date-face").classList.remove("uip-invalid"); } catch (e) { /* not a calendar box */ } el.removeEventListener("input", off); el.removeEventListener("change", off); };
    el.addEventListener("input", off); el.addEventListener("change", off);
    var w = el.closest && el.closest(".uip-date-wrap"), face = w && w.querySelector(".uip-date-face"), tg = face && el.offsetParent === null ? face : el;   // a calendar box: its visible button
    if (face) face.classList.add("uip-invalid");
    try { tg.scrollIntoView({ block: "center" }); tg.focus({ preventScroll: true }); } catch (e) { /* ignore */ }
    return false;
  }
  var ferrN = 0;
  // R327 VEND-03: a short reason is refused inside the prompt (it stays open and keeps the text), not after it closed
  function reason3(v) { v = String(v || "").replace(/\s+/g, " ").trim(); if (v.length < 3) return "Write at least 3 characters."; if (/[<>]/.test(v)) return "Leave out < and >."; return null; }
  // R327 VEND-01: the invoice's date "DD/MM/YYYY" (or "YYYY-MM-DD") -> "YYYY-MM-DD" | ""
  function isoDay(t) { var m = /^(\d\d)\/(\d\d)\/(\d{4})$/.exec(t || ""); if (m) return m[3] + "-" + m[2] + "-" + m[1]; return /^\d{4}-\d\d-\d\d$/.test(t || "") ? t : ""; }
  function plusDays(d, n) { var m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(d || ""); return m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3] + n)).toISOString().slice(0, 10) : ""; }
  function inr(n, cur) { var v = Number(n); if (!isFinite(v)) return ""; try { if (F() && F().money) return F().money(v, cur); if (S() && S().moneyIn) return S().moneyIn(v, cur || S().studioCurrency()); } catch (e) { /* older store */ } return "₹" + v.toLocaleString("en-IN", { maximumFractionDigits: 2 }); }
  function F() { return global.HelmVendorFlow || null; }
  // the invoice is asked from the event day on (the e-mail thanks them for their work)
  function eventHere(r) { var m = /^(\d\d)\/(\d\d)\/(\d{4})$/.exec(r.event_date || ""), t = ""; try { t = S().todayLocal(); } catch (e) { t = new Date().toISOString().slice(0, 10); } return !m || m[3] + "-" + m[2] + "-" + m[1] <= t; }
  function isFlow(r) { return !!(F() && r && Number(r.flow) === 447); }
  function tz() { try { return S().studioTimezone() || "Asia/Kolkata"; } catch (e) { return "Asia/Kolkata"; } }
  function pill(text, kind) { return h("span", { cls: "vrq-pill vrq-" + kind, text: text }); }
  var PILL = { sent: "wait", accepted: "ok", rejected: "bad", cancelled: "off", reassigned: "off",
    submitted: "wait", queried: "warn", approved: "ok", superseded: "off" };

  /* ---------------------------------------------------------------- tab switch */
  function setView(v) {
    var reqs = v === "requests";
    var pv = doc.getElementById("partnersView"), rv = doc.getElementById("requestsView");
    if (pv) pv.hidden = reqs; if (rv) rv.hidden = !reqs;
    Array.prototype.forEach.call(doc.querySelectorAll("#viewTabs [data-view]"), function (b) {
      var on = b.getAttribute("data-view") === v; b.classList.toggle("on", on); b.setAttribute("aria-pressed", String(on)); });
    try { var u = new URL(global.location.href); if (reqs) u.searchParams.set("tab", "requests"); else u.searchParams.delete("tab"); global.history.replaceState(null, "", u.toString()); } catch (e) { /* ignore */ }
    if (reqs && !state.loaded) load();
  }

  /* ---------------------------------------------------------------- data */
  function load() {
    var box = doc.getElementById("vrqList"); if (!box) return Promise.resolve();
    state.loaded = true;
    clear(box); box.appendChild(h("div", { cls: "empty", text: "Loading requests…" }));
    return S().vendorRequests.list(quoteId, null).then(function (rows) { state.rows = rows || []; render(); show(); return extras(); },
      function (e) { clear(box); box.appendChild(h("div", { cls: "err", role: "alert", text: friendly(e, "load vendor requests") })); });
  }
  // R261: per event the bookings, bills and arrival rows behind the requests (what is really paid, who has left). Best effort: without them the card says what the request says.
  function extras() {
    events();
    var ids = []; state.rows.forEach(function (r) { if (r.quote_id && ids.indexOf(r.quote_id) < 0) ids.push(r.quote_id); });
    return Promise.all(ids.slice(0, 12).map(function (q) {
      var none = function () { return null; };
      return Promise.all([S().bookings.list(q).catch(none), state.seeMoney ? S().vendorBills.list(q).catch(none) : null, S().dayops ? S().dayops.list(q, "arrival").catch(none) : null]).then(function (x) {
        var bk = x[0], st = bk && x[1] ? S().vendorBills.settle(bk, x[1]).byBooking : null;
        (bk || []).forEach(function (b) {
          var s = st && st[b.id]; if (s) { state.pay[b.id] = Object.assign(S().settlement.vendorState(Object.assign({}, b, { _out: s.owed, _billed: s.billed, _cost: s.cost, _paid: s.paid })), { billed: s.billed, reason: b.settled_reason || "", cost: s.cost, settled: !!b.settled }); }
          if (global.HelmVendorState && x[2]) state.arr[b.id] = global.HelmVendorState.of(b, x[2]);
        });
      });
    })).then(function () { state.rows.forEach(function (r) { if (r.booking_id && state.pay[r.booking_id]) r.pay = state.pay[r.booking_id]; }); render(); }, function () {});
  }
  // R305: the events as they are now (date, venue, guests) for the "changed since" lines. Best effort, at most 12 events with an open request.
  function events() {
    var st = S(), ids = []; state.rows.forEach(function (r) { if ((r.status === "sent" || r.status === "accepted") && r.quote_id && ids.indexOf(r.quote_id) < 0) ids.push(r.quote_id); });
    if (!ids.length || !st.quotes) return Promise.resolve(); ids = ids.slice(0, 12);
    return (quoteId ? st.quotes.get(quoteId).then(function (q) { return [q]; }) : st.quotes.list()).then(function (l) {
      return Promise.all(ids.map(function (id) {
        var q = (l || []).filter(function (x) { return x && x.id === id; })[0]; if (!q) return null;
        return Promise.resolve().then(function () { return st.plan && st.plan.get ? st.plan.get(id) : null; }).catch(function () { return null; }).then(function (p) {
          var c = q.client || {}; state.ev[id] = { date: String(q.eventDate || "").slice(0, 10), end: String(q.eventEndDate || "").slice(0, 10), venue: String((p && p.venue_name) || c.venueName || c.venue || "").trim(), guests: Number(c.guests) || 0 }; });
      }));
    }).then(function () { render(); }).catch(function () { /* the cards stay as they were */ });
  }
  // a notice ("sent a price") opens the request it is about
  function show() {
    if (!wantReq) return; var id = wantReq; wantReq = null;
    setTimeout(function () { var n = doc.querySelector('#vrqList [data-id="' + id + '"]'); if (!n) return; n.classList.add("is-seen"); n.setAttribute("tabindex", "-1"); try { n.scrollIntoView({ block: "start", behavior: "smooth" }); n.focus({ preventScroll: true }); } catch (e) { /* ignore */ } }, 80);
  }
  // not paid in full yet: agreed (with or without a bill or an invoice), never a declined / cancelled one or one closed with a reason
  function unpaid(r) {
    if (r.status !== "accepted") return false;
    if (r.pay) return r.pay.k === "owed" || r.pay.k === "unrecorded" || ((r.invoices || []).some(function (i) { return i.status === "submitted" || i.status === "queried"; }));
    var inv = r.invoices || [], ap = inv.filter(function (i) { return i.status === "approved"; });
    if (ap.length && ap.every(function (i) { return i.pay_status === "paid"; }) && !inv.some(function (i) { return i.status === "submitted" || i.status === "queried"; })) return false;
    return !(r.invoice_only && !inv.length && !Number(r.agreed_amount));
  }
  function matches(r, filter) {
    var f = filter || state.filter;
    if (f === "all") return true;
    if (f === "open") return r.status === "sent" || r.status === "accepted";
    if (f === "offers") return r.offer_open === true;
    if (f === "review") return (r.invoices || []).some(function (i) { return i.status === "submitted"; });
    if (f === "unpaid") return unpaid(r);
    if (f === "closed") return r.status === "rejected" || r.status === "cancelled" || r.status === "reassigned";
    return true;
  }
  // R327 VEND-11: the search box of Requests & invoices: vendor, product, event code / name, invoice number (any order of words)
  function found(r, q) {
    // R327: each word must START a word in the card ("Partner D" used to match every card through the "d" inside other words)
    var w = String(q || "").toLowerCase().split(/\s+/).filter(Boolean); if (!w.length) return true;
    var t = " " + [r.vendor_name, r.what, r.event_code, r.event_title, r.where_text].concat((r.lines || []).map(function (l) { return l && l.name; })).concat((r.invoices || []).map(function (i) { return i && i.invoice_no; })).join(" ").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ");
    return w.every(function (x) { x = x.replace(/[^\p{L}\p{N}]+/gu, " ").trim(); return !x || t.indexOf(" " + x) >= 0; });
  }
  function render() {
    var box = doc.getElementById("vrqList"); clear(box);
    var rows = state.rows.filter(function (r) { return matches(r) && found(r, state.q); });
    box.classList.toggle("is-one", rows.length === 1);
    Array.prototype.forEach.call(doc.querySelectorAll("#vrqFilters [data-f]"), function (b) {   // R261: how many in each filter
      var k = b.getAttribute("data-f"), c = state.rows.filter(function (r) { return matches(r, k); }).length, n = b.querySelector(".vrq-fn"); if (!n) { n = h("span", { cls: "vrq-fn" }); b.appendChild(n); }
      n.textContent = c ? String(c) : ""; n.hidden = !c; });
    var cnt = doc.getElementById("vrqCount");
    if (cnt) cnt.textContent = state.rows.length ? rows.length + " of " + state.rows.length : "";
    if (!state.rows.length) {
      box.appendChild(h("div", { cls: "empty" }, [
        h("p", { text: quoteId ? "No vendor requests for this event yet." : "No vendor requests yet." }),
        h("p", { cls: "meta", text: "Ask a vendor for what you need. They say if they are available, give their price from a link (no sign-in), and send their invoice the same way." }),
        state.canAssign ? h("button", { type: "button", cls: "btn primary", text: "＋ New request", on: { click: function () { openForm(); } } }) : null]));
      return;
    }
    if (!rows.length) { box.appendChild(h("div", { cls: "empty", text: state.q ? "No request matches the search." : "Nothing in this filter." })); return; }
    rows.forEach(function (r) { box.appendChild(card(r)); });
  }

  /* R305: the event changed after this vendor was asked (pure). ev = { date, end, venue, guests } of the event now, tz = the studio's clock.
     Said on the card only: nothing is sent and nothing changes by itself. Set-up up to three days before the event is normal. */
  function drift(r, ev, tz) {
    if (!r || !ev || r.invoice_only || (r.status !== "sent" && r.status !== "accepted")) return [];
    var out = [], day = "", k = function (v) { return String(v || "").toLowerCase().replace(/[\s,.-]+/g, " ").trim(); };
    try { var d = r.when_at ? new Date(r.when_at) : null; if (d && !isNaN(d.getTime())) day = new Intl.DateTimeFormat("en-CA", { timeZone: tz || "Asia/Kolkata", year: "numeric", month: "2-digit", day: "2-digit" }).format(d); } catch (e) { day = ""; }
    if (day && /^\d{4}-\d{2}-\d{2}$/.test(ev.date || "")) {
      var n = function (x) { return Date.parse(x + "T00:00:00Z") / 86400000; };
      if (n(day) < n(ev.date) - 3 || n(day) > n(ev.end || ev.date) + 3) out.push({ k: "date", date: ev.date });
    }
    var a = k(r.where_text), b = k(ev.venue);
    if (a && b && a.indexOf(b) < 0 && b.indexOf(a) < 0) out.push({ k: "venue", text: "The event is at " + ev.venue + ". This vendor was asked for " + r.where_text + "." });
    if (Number(ev.guests) > 0 && Number(r.qty) > 0 && Number(ev.guests) !== Number(r.qty) && /guest|people|person|\bpax\b|plate|meal|buffet|cater|lunch|dinner/i.test(String(r.what || "")))
      out.push({ k: "guests", text: "The event is for " + Number(ev.guests) + " guests. This vendor was asked for " + Number(r.qty) + "." });
    return out;
  }
  /* ---------------------------------------------------------------- one request card */
  function card(r) {
    var fl = isFlow(r), item = r.what + (Number(r.qty) > 0 ? " × " + Number(r.qty).toLocaleString("en-IN") : "");
    var st = [pill(r.invoice_only ? "Invoice only" : r.offer_open ? "Available" : S().vendorRequests.statusLabel(r.status), PILL[r.status] || "off")];
    if (r.offer_open) st.push(pill("Price to approve", "warn"));
    if (r.overdue_reply) st.push(pill("Reply overdue", "bad"));
    if (r.invoices_open) st.push(pill(r.invoices_open + " invoice" + (r.invoices_open === 1 ? "" : "s") + " to review", "warn"));
    if (r.over_agreed) st.push(pill("Billed above agreed", "bad"));
    if (r.pay && r.status === "accepted") st.push(r.pay.k === "paid" ? pill("Paid", "ok") : r.pay.k === "closed" ? pill("Closed without payment", "off") : r.pay.k === "unrecorded" ? pill(r.pay.paid > 0.005 ? "Marked settled - not paid in full" : "Marked settled - no payment recorded", "warn") : r.pay.k === "owed" ? pill(r.pay.paid > 0.005 ? "Part paid" : "Not paid", "wait") : null);
    var here = r.booking_id ? state.arr[r.booking_id] : null;
    var c = h("article", { cls: "vrq-card vrq-s-" + r.status, "data-id": r.id }, [
      h("div", { cls: "vrq-head" }, [h("span", { cls: "nm", text: r.vendor_name }), h("span", { cls: "vrq-pills" }, st)]),
      h("div", { cls: "vrq-what", text: item }),
      h("div", { cls: "meta" }, [
        quoteId ? null : h("a", { href: "event.html?id=" + encodeURIComponent(r.quote_id), cls: "vrq-ev", text: (r.event_code || "Event") + (r.event_title ? " · " + r.event_title : "") }),
        quoteId ? null : " · ",
        "When " + (r.when_text || "-"), r.where_text ? " · " + r.where_text : ""]),
      r.details ? h("div", { cls: "meta vrq-det", text: r.details }) : null,
      h("div", { cls: "meta" }, [
        r.agreed_amount != null && !(r.invoice_only && !Number(r.agreed_amount)) ? h("b", { text: "Agreed " + inr(r.agreed_amount, r.currency) }) : r.price_open && r.status === "sent" && !r.offer_open ? h("b", { text: "The vendor tells the price" }) : null,
        r.agreed_amount != null || (r.price_open && r.status === "sent" && !r.offer_open) ? " · " : null,
        r.status === "sent" && !r.offer_open ? "Reply by " + (r.respond_by_text || "-") : (r.responded_text ? (r.status === "accepted" ? "Accepted " : "Answered ") + r.responded_text + (r.responded_via === "studio" ? " (recorded by the studio)" : "") : ""),
        r.emails_sent ? " · " + r.emails_sent + " e-mail" + (r.emails_sent === 1 ? "" : "s") + " sent" : (r.emails_queued ? " · e-mail queued" : "")]),
      here && here.state !== "expected" ? h("div", { cls: "meta", text: "On the event day: " + here.text }) : null,
      r.pay && r.pay.reason && r.pay.k === "closed" ? h("div", { cls: "vrq-note", text: "Closed without payment: " + r.pay.reason }) : null,
      r.response_note && !(fl && r.offer && r.offer.note === r.response_note) ? h("div", { cls: "vrq-note", text: "“" + r.response_note + "”" }) : null]);
    var ds = drift(r, state.ev[r.quote_id], S().studioTimezone ? S().studioTimezone() : "Asia/Kolkata");
    if (ds.length) c.appendChild(h("div", { cls: "vrq-note vrq-warn", role: "note" }, ds.map(function (x) { var day = x.date; if (x.date) { try { day = (S().fmtStudioDate && S().fmtStudioDate(x.date, { style: "medium" })) || x.date; } catch (e) { /* as it is */ } }
      return h("div", { text: x.text || "The event is on " + day + ". This vendor was asked for " + (r.when_text || "another day") + "." }); })
      .concat([h("div", { text: "Check it with the vendor - Helm has not told them." })])));
    if (fl) {
      if (Array.isArray(r.lines) && r.lines.length > 1 && !r.offer) c.appendChild(h("ul", { cls: "vrq-lines" }, r.lines.map(function (l) { return h("li", { text: l.name + " × " + Number(l.qty).toLocaleString("en-IN") + (l.unit ? " " + l.unit : "") + (l.price != null ? " · " + inr(l.price, r.currency) + " each" : "") }); })));
      var st2 = F().steps(r); if (st2) c.appendChild(st2);
    }
    var nx = nextStep(r, fl); if (nx) c.appendChild(nx);   // R261: what to do now, as the main button
    var cols = h("div", { cls: "vrq-cols" });
    var ob = fl && r.offer && r.status !== "cancelled" && r.status !== "reassigned" ? F().offerBox(r, { canAssign: state.canAssign, reload: load }) : null;
    if (ob && r.offer_open) cols.appendChild(ob);   // R262: an answer that waits for the studio comes first; an approved one is a closed line under the invoice
    // invoices
    var inv = (r.invoices || []).filter(function (i) { return i.status !== "superseded"; });
    if (inv.length) {
      var ul = h("ul", { cls: "vrq-inv" });
      inv.forEach(function (i) { ul.appendChild(invoiceRow(r, i)); });
      cols.appendChild(ul);
    }
    if (cols.firstChild) c.appendChild(cols);
    if (ob && !r.offer_open) c.appendChild(ob);
    // R261 (0450): what they charge for missing / broken items
    if (r.booking_id && r.status === "accepted" && global.HelmVendorCharges) { var vc = h("div"), viS = global.HelmVendorItems && global.HelmVendorItems.get ? global.HelmVendorItems.get(r.quote_id) : null; vc.hidden = true; c.appendChild(vc);
      global.HelmVendorCharges.paint(vc, { quoteId: r.quote_id, bookingId: r.booking_id, vendor: r.vendor_name, items: viS && viS.vendors && viS.vendors[r.booking_id] ? viS.vendors[r.booking_id].problems : [], onDone: function () { extras(); } }); }
    // actions
    var acts = h("div", { cls: "acts" });
    if (state.canAssign && (r.status === "sent" || r.status === "accepted")) {
      acts.appendChild(h("button", { type: "button", cls: "ic", text: "Share link", on: { click: function () { share(r); } } }));
    }
    if (state.canAssign && r.status === "sent") {
      acts.appendChild(h("button", { type: "button", cls: "ic", text: "Record answer", on: { click: function () { if (fl && r.can_money) F().record(r, { reload: load }); else recordAnswer(r); } } }));
    }
    if (state.canAssign && fl && r.status === "accepted" && eventHere(r) && (r.ask_block === null || (r.state === "invoice_query"))) {
      acts.appendChild(h("button", { type: "button", cls: "ic vrq-ok", text: r.invoice_asked_text ? "Ask for the invoice again" : "Ask for the invoice", on: { click: function () { F().askInvoice({ requestId: r.id, name: r.vendor_name, onDone: function (x) { if (x) load(); } }); } } }));
    }
    if (state.canAssign && (r.status === "sent" || r.status === "accepted" || (r.status === "rejected" && !r.replaced_by)) && !r.invoice_only && !(r.invoices_open || r.invoices_queried || r.invoices_approved)) {
      acts.appendChild(h("button", { type: "button", cls: "ic", text: "Reassign", on: { click: function () { openReassign(r); } } }));
    }
    if (state.canAssign && (r.status === "sent" || r.status === "accepted") && !(r.invoices_open || r.invoices_queried || r.invoices_approved)) {
      acts.appendChild(h("button", { type: "button", cls: "ic vrq-danger", text: "Cancel", on: { click: function () { cancel(r); } } }));
    }
    acts.appendChild(h("button", { type: "button", cls: "ic", text: "History", on: { click: function () { history(r); } } }));
    c.appendChild(acts);
    return c;
  }
  // the one thing to do now (null = nothing for this person). Its words say where the vendor is paid and when it is closed.
  function nextStep(r, fl) {
    if (r.status !== "accepted" && !r.offer_open) return null;
    var inv = r.invoices || [], sub = inv.filter(function (i) { return i.status === "submitted"; })[0], due = inv.filter(function (i) { return i.status === "approved" && i.pay_status !== "paid" && i.bill_id; })[0], p = r.pay || null, say = "", acts = [];
    var main = function (t, fn, label) { acts.push(h("button", { type: "button", cls: "btn primary", text: t, "aria-label": label || null, on: { click: fn } })); }, more = function (t, fn, label) { acts.push(h("button", { type: "button", cls: "btn", text: t, "aria-label": label || null, on: { click: fn } })); };
    if (r.offer_open) { say = state.canAssign ? "Next: approve their price below." : ""; if (!say) return null; }
    else if (sub) { say = "Next: check their invoice, then approve it."; if (state.canReview) main("Review invoice", function () { openApprove(r, sub); }, "Review invoice " + sub.invoice_no + " of " + r.vendor_name); else say = "Their invoice waits for someone with Finance."; }
    else if (due) { say = "Next: pay it and record the payment here."; if (state.canReview) main("Record payment", function () { openPay(due, r); }, "Record a payment to " + r.vendor_name); }
    else if (p && p.k === "paid") say = "Paid in full. Nothing left to do.";
    else if (p && p.k === "closed") { say = "Closed without payment."; if (state.canReview) more("Undo", function (e) { undoClose(r, e.currentTarget); }, "Undo: " + r.vendor_name + " closed without payment"); }
    else if (p && p.billed && (p.k === "owed" || p.k === "unrecorded")) { say = "Next: pay their bill. Payments are recorded on Payments & invoice, Vendor bills."; acts.push(h("a", { cls: "btn primary", href: "settlement.html?quote=" + encodeURIComponent(r.quote_id) + "#vendorBills", text: "Pay the bill" })); }
    else if (p && (p.k === "owed" || p.k === "unrecorded") && r.booking_id) {
      say = p.k === "unrecorded" ? "Marked settled, but no payment is recorded." : inv.length ? "Waiting for their invoice." : fl && !eventHere(r) ? "Nothing to do until the event. You can pay before the invoice comes." : "No invoice yet. Ask for it below, or record the payment.";
      if (state.canReview && !inv.some(function (i) { return i.status === "queried"; })) { more("Record payment", function (e) { F().payBooking({ bookingId: r.booking_id, name: r.vendor_name, due: p.owed, currency: r.currency, returnFocus: e.currentTarget, onDone: function (x) { if (x) load(); } }); }, "Record a payment to " + r.vendor_name + " without an invoice");
        if (p.k === "unrecorded") more("Undo", function (e) { undoClose(r, e.currentTarget); }, "Undo: " + r.vendor_name + " marked settled"); else more("Close without payment", function (e) { F().closeNoPay({ bookingId: r.booking_id, name: r.vendor_name, returnFocus: e.currentTarget, onDone: function (x) { if (x) load(); } }); }, "Close " + r.vendor_name + " without a payment"); }
    } else return null;
    return h("div", { cls: "vrq-next" }, [h("p", { text: say })].concat(acts.length ? [h("div", { cls: "vrq-nacts" }, acts)] : []));
  }
  function undoClose(r, b) { b.disabled = true; S().bookings.setSettled(r.booking_id, false).then(function () { toast("Open again.", "ok"); return load(); }, function (e) { b.disabled = false; toast(friendly(e, "undo it"), "err"); }); }
  function invoiceRow(r, i) {
    var pay = i.status === "approved" && i.pay_status ? (i.pay_status === "paid" ? pill("Paid", "ok") : i.pay_status === "partial" ? pill("Part paid · " + inr(i.balance, r.currency) + " due", "warn") : pill(inr(i.balance, r.currency) + " due", "wait")) : null;
    var gst = Number(i.cgst) > 0 ? "CGST " + inr(i.cgst, r.currency) + " + SGST " + inr(i.sgst, r.currency) : Number(i.igst) > 0 ? "IGST " + inr(i.igst, r.currency) : Number(i.tax_amount) > 0 ? "tax " + inr(i.tax_amount, r.currency) : r.gst === false ? "no tax" : "no GST";
    var li = h("li", { cls: "vrq-inv-row" }, [
      h("div", { cls: "vrq-inv-top" }, [h("b", { text: "Invoice " + i.invoice_no }), h("span", { text: inr(i.total_amount, r.currency) }),
        pill(S().vendorRequests.invoiceLabel(i.status), PILL[i.status] || "off"), pay,
        i.possible_duplicate ? pill("Same number as a typed bill", "bad") : null]),
      h("div", { cls: "meta", text: (i.invoice_date || "") + (r.gst === false ? " · before tax " : " · taxable ") + inr(i.taxable_amount, r.currency) + " · " + gst + (i.vendor_gstin ? " · GSTIN " + i.vendor_gstin : "")
        + (i.tds_amount ? " · TDS " + inr(i.tds_amount, r.currency) + " (" + i.tds_section + ")" : "") }),
      F() && F().invoiceLines ? F().invoiceLines(i, r.currency) : null,
      i.notes ? h("div", { cls: "meta", text: "Vendor: " + i.notes }) : null,
      i.review_note ? h("div", { cls: "vrq-note", text: "Studio: " + i.review_note }) : null]);
    // R260: what was missing on arrival / broken at return (vendor-items.js; nothing = no line)
    if (r.booking_id && r.quote_id && global.HelmVendorItems && global.HelmVendorItems.lines) { var vi = h("div"); vi.setAttribute("data-vi", r.booking_id); li.appendChild(vi); global.HelmVendorItems.lines(r.quote_id, li); }
    var acts = h("div", { cls: "acts" });
    if (i.has_file) acts.appendChild(h("button", { type: "button", cls: "ic", text: "View invoice", on: { click: function () { viewFile(i); } } }));
    if (state.canReview && i.status === "submitted") {
      acts.appendChild(h("button", { type: "button", cls: "ic vrq-ok", text: "Approve", on: { click: function () { openApprove(r, i); } } }));
      acts.appendChild(h("button", { type: "button", cls: "ic", text: "Query", on: { click: function () { reviewNote(i, "query"); } } }));
      acts.appendChild(h("button", { type: "button", cls: "ic vrq-danger", text: "Reject", on: { click: function () { reviewNote(i, "reject"); } } }));
    }
    if (state.canReview && i.status === "approved" && i.bill_id && Number(i.balance) > 0.004) {
      acts.appendChild(h("button", { type: "button", cls: "ic vrq-ok", text: "Record payment", on: { click: function () { openPay(i, r); } } }));
    }
    if (acts.firstChild) li.appendChild(acts);
    return li;
  }

  /* ---------------------------------------------------------------- actions */
  function share(r) {
    S().vendorRequests.issueLink(r.id).then(function (l) {
      var url = S().vendorRequests.linkUrl(l && l.token);
      if (!url) throw new Error("No link");
      var text = r.status === "accepted" ? "Hello " + r.vendor_name + ", your booking (" + r.what + ") and the place to send your invoice: " + url
        : isFlow(r) ? F().waRequest(r, url) : "Hello " + r.vendor_name + ", please confirm " + r.what + (Number(r.qty) > 0 ? " x" + r.qty : "") + " for our event (" + (r.when_text || "") + "). Accept or decline here, and send your invoice the same way: " + url;
      sheet("Share the request link", [
        h("p", { cls: "meta", text: "The link opens only this request, without signing in. It expires " + (l.expires_text || "after the event") + "." }),
        h("input", { cls: "vrq-link", value: url, readonly: true, "aria-label": "Request link", on: { focus: function (e) { e.target.select(); } } }),
        h("div", { cls: "foot" }, [
          h("a", { cls: "btn", href: "https://wa.me/" + String(r.contact_phone || "").replace(/\D/g, "") + "?text=" + encodeURIComponent(text), target: "_blank", rel: "noopener noreferrer", text: "Open in WhatsApp" }),
          h("button", { type: "button", cls: "btn primary", text: "Copy link", on: { click: function () {
            try { global.navigator.clipboard.writeText(url).then(function () { toast("Link copied.", "ok"); }); } catch (e) { toast("Select the link and copy it.", "info"); } } } })])]);
    }).catch(function (e) { toast(friendly(e, "make a link"), "err"); });
  }
  function recordAnswer(r) {
    U().confirm("Did " + r.vendor_name + " accept this request? Choose Accepted or Declined (you will be asked for the reason).",
      { title: "Record the vendor's answer", okLabel: "Accepted", cancelLabel: "Declined" }).then(function (yes) {
      var go = function (status, note) {
        return S().vendorRequests.setStatus(r.id, status, note).then(function () { toast(status === "accepted" ? "Recorded: accepted." : "Recorded: declined.", "ok"); return load(); },
          function (e) { toast(friendly(e, "record the answer"), "err"); });
      };
      if (yes) return U().prompt("Note (optional)", { title: "Accepted", label: "Note (optional)", maxLength: 500, validate: function (v) { return /[<>]/.test(String(v || "")) ? "Leave out < and >." : null; } }).then(function (n) { if (n === null) return; return go("accepted", n); });
      return U().prompt("Why did they decline?", { title: "Declined", label: "Reason", maxLength: 500, required: true, validate: reason3 }).then(function (n) {
        if (n === null) return; if (String(n).trim().length < 3) { toast("Say why the vendor declined.", "err"); return; } return go("rejected", n); });
    });
  }
  function cancel(r) {
    U().prompt("Why is this request cancelled?\n\nHelm does not message the vendor about it. Please call or message them yourself.", { title: "Cancel the request to " + r.vendor_name, label: "Reason", maxLength: 500, required: true, okLabel: "Cancel request", cancelLabel: "Keep it", validate: reason3 }).then(function (n) {
      if (n === null) return; if (String(n).trim().length < 3) { toast("Say why it is cancelled.", "err"); return; }
      return S().vendorRequests.cancel(r.id, n).then(function () { toast("Request cancelled. " + r.vendor_name + " was not told automatically - call or message them.", "ok"); return load(); },
        function (e) { toast(friendly(e, "cancel the request"), "err"); });
    });
  }
  function history(r) {
    S().vendorRequests.history(r.id).then(function (hst) {
      var ul = h("ul", { cls: "vrq-hist" });
      (hst.log || []).forEach(function (l) { ul.appendChild(h("li", {}, [h("b", { text: l.at_text + " · " + l.event.replace(/_/g, " ") }), " ", l.actor ? "(" + l.actor + ")" : "", l.note ? h("div", { cls: "meta", text: l.note }) : null])); });
      (hst.sends || []).forEach(function (s) { ul.appendChild(h("li", { cls: "meta", text: s.at_text + " · " + s.kind + " " + s.channel + ": " + s.status + (s.reason ? " (" + s.reason.replace(/_/g, " ") + ")" : "") })); });
      sheet("History · " + r.vendor_name, [ul]);
    }).catch(function (e) { toast(friendly(e, "load the history"), "err"); });
  }
  function viewFile(i) {
    if (F() && F().openFile) return F().openFile(function () { return S().vendorRequests.fileUrl(i.storage_path); }, { name: "invoice " + i.invoice_no });   // R261: the tab opens inside the click
    S().vendorRequests.fileUrl(i.storage_path).then(function (u) { if (!u) throw new Error("not available"); global.open(u, "_blank", "noopener"); })
      .catch(function (e) { toast(friendly(e, "open the invoice file"), "err"); });
  }
  function reviewNote(i, action) {
    U().prompt(action === "query" ? "What should the vendor fix or add?" : "Why is this invoice rejected?",
      { title: (action === "query" ? "Query invoice " : "Reject invoice ") + i.invoice_no, label: "Message to the vendor", maxLength: 500, required: true, multiline: true, validate: reason3,
        okLabel: action === "query" ? "Send query" : "Reject invoice" }).then(function (n) {
      if (n === null) return; if (String(n).trim().length < 3) { toast("Tell the vendor what is wrong.", "err"); return; }
      return S().vendorRequests.review(i.id, action, n, {}).then(function () { toast(action === "query" ? "Query sent - the vendor sees it on their link." : "Invoice rejected.", "ok"); return load(); },
        function (e) { toast(friendly(e, "review the invoice"), "err"); });
    });
  }
  function openApprove(r, i) {
    var approvedSoFar = (r.invoices || []).filter(function (x) { return x.status === "approved"; }).reduce(function (a, x) { return a + Number(x.total_amount || 0); }, 0);
    // R305 (0480): the agreed price is before tax, so the invoice's amount before tax is compared with it
    var exTax = function (x) { return Number(x.taxable_amount != null ? x.taxable_amount : x.total_amount) || 0; }, invTax = Math.round((Number(i.total_amount || 0) - exTax(i)) * 100) / 100;
    var exSoFar = (r.invoices || []).filter(function (x) { return x.status === "approved"; }).reduce(function (a, x) { return a + exTax(x); }, 0);
    var over = exSoFar + exTax(i) > Number(r.agreed_amount || 0) + 0.005;
    var claim = h("select", { id: "vrqClaim" }, [h("option", { value: "", text: r.gst === false ? "No - the tax is a cost" : "Default (yes, except food / catering)" }), h("option", { value: "yes", text: r.gst === false ? "Yes" : "Yes - claim input credit" }), r.gst === false ? null : h("option", { value: "no", text: "No - GST is a cost" })]);
    var tdsS = h("select", { id: "vrqTdsS" }, ["", "194C", "194J", "194I", "194H", "194Q"].map(function (x) { return h("option", { value: x, text: x || "No TDS" }); }));
    var tdsA = h("input", { id: "vrqTdsA", type: "number", inputmode: "decimal", min: "0", step: "0.01" });
    var due = h("input", { id: "vrqDue", type: "date" });
    var allow = h("input", { id: "vrqOver", type: "checkbox" });
    var errEl = h("div", { cls: "err", role: "alert", hidden: true });
    var go = h("button", { type: "button", cls: "btn primary", text: "Approve invoice" });
    var india = r.gst !== false, lines = F() && F().invoiceLines ? F().invoiceLines(i, r.currency) : null;
    var body = [
      h("p", { cls: "meta", text: "Approving adds this invoice as the vendor's actual cost for the event (Budget, Closure and Insights margins update). Payments are recorded against it." }),
      h("div", { cls: "vrq-match" }, [
        h("div", {}, [h("span", { cls: "meta", text: "Agreed" }), h("b", { text: (r.invoice_only && !Number(r.agreed_amount) ? "Not agreed" : inr(r.agreed_amount, r.currency)) })]),
        h("div", {}, [h("span", { cls: "meta", text: "Approved so far" }), h("b", { text: inr(approvedSoFar, r.currency) })]),
        h("div", {}, [h("span", { cls: "meta", text: "This invoice" }), h("b", { text: inr(i.total_amount, r.currency) }), invTax > 0.005 ? h("span", { cls: "meta", text: inr(exTax(i), r.currency) + " + " + inr(invTax, r.currency) + (r.gst === false ? " tax" : " GST") }) : null])]),
      lines, i.has_file ? h("p", {}, [h("button", { type: "button", cls: "ic", text: "View invoice", on: { click: function () { viewFile(i); } } })]) : null,
      h("div", { cls: "fgrid" }, [
        h("div", { cls: "fld" }, [h("label", { for: "vrqClaim", text: india ? "GST input credit" : "Tax can be claimed back" }), claim]),
        h("div", { cls: "fld" }, [h("label", { for: "vrqDue", text: "Pay by (optional)" }), due]),
        india ? h("div", { cls: "fld" }, [h("label", { for: "vrqTdsS", text: "TDS section (optional)" }), tdsS]) : null,
        india ? h("div", { cls: "fld" }, [h("label", { for: "vrqTdsA", text: "TDS amount (₹)" }), tdsA]) : null]),
      over ? h("label", { cls: "vrq-over" }, [allow, h("span", { text: "Approve above the agreed amount (" + inr(exSoFar + exTax(i) - Number(r.agreed_amount || 0), r.currency) + " more than agreed, before tax)" })]) : null,
      errEl, h("div", { cls: "foot" }, [go])];
    var close = sheet("Approve invoice " + i.invoice_no + " · " + r.vendor_name, body);
    go.addEventListener("click", function () {
      var opts = {};
      if (claim.value) opts.gst_claimable = claim.value === "yes";
      if (tdsS.value) opts.tds_section = tdsS.value;
      if (tdsA.value !== "" || (tdsA.validity && tdsA.validity.badInput)) { var t = Number(tdsA.value); if (tdsA.value === "" || !isFinite(t) || t < 0) return fieldFail(errEl, tdsA, "TDS must be 0 or more.");
        if (t > Number(i.total_amount || 0) + 0.004) return fieldFail(errEl, tdsA, "TDS cannot be more than the invoice (" + inr(i.total_amount, r.currency) + ")."); opts.tds_amount = Math.round(t * 100) / 100; }   // R327 VEND-01
      if (due.value) { var iv = isoDay(i.invoice_date); if (iv && (due.value < iv || due.value > plusDays(iv, 365))) return fieldFail(errEl, due, "Pay by must be within a year of the invoice date (" + i.invoice_date + ")."); opts.due_date = due.value; }
      if (over) { if (!allow.checked) return fieldFail(errEl, allow, "Tick “Approve above the agreed amount” to go ahead."); opts.allow_over = true; }
      go.disabled = true;
      S().vendorRequests.review(i.id, "approve", null, opts).then(function () { close(true); toast("Invoice approved - it is now in the event's costs.", "ok"); return load(); },
        function (e) { go.disabled = false; errEl.textContent = friendly(e, "approve the invoice"); errEl.hidden = false; });
    });
  }
  function openPay(i, r) {
    var cur = r && r.currency, india = !r || r.gst !== false;
    var amt = h("input", { id: "vrqPayAmt", type: "number", inputmode: "decimal", min: "0", step: "0.01", value: String(Number(i.balance).toFixed(2)) });
    var method = h("select", { id: "vrqPayM" }, ["UPI", "Bank transfer", "Cheque", "Cash"].concat(india || Number(i.tds_amount) > 0 ? ["TDS deducted"] : []).map(function (x) { return h("option", { value: x.toLowerCase(), text: x }); }));
    var ref = h("input", { id: "vrqPayRef", maxlength: "120", autocomplete: "off" });
    var day = h("input", { id: "vrqPayDay", type: "date" });
    try { var d = new Date(); day.value = (window.BPStore && window.BPStore.todayLocal && window.BPStore.todayLocal()) || new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10); } catch (e) { /* ignore */ }   // r37: the studio's day
    var errEl = h("div", { cls: "err", role: "alert", hidden: true });
    var go = h("button", { type: "button", cls: "btn primary", text: "Record payment" });
    var close = sheet("Pay invoice " + i.invoice_no, [
      h("p", { cls: "meta", text: "Left to pay " + inr(i.balance, cur) + (i.tds_amount ? " (TDS " + inr(i.tds_amount, cur) + " - record it as “TDS deducted”)" : "") + "." + (india ? " Cash above ₹10,000 to one person in a day is not deductible for income tax." : "") }),
      h("div", { cls: "fgrid" }, [
        h("div", { cls: "fld" }, [h("label", { for: "vrqPayAmt", text: "Amount (" + (cur && cur !== "INR" ? cur : "₹") + ")" }), amt]),
        h("div", { cls: "fld" }, [h("label", { for: "vrqPayDay", text: "Paid on" }), day]),
        h("div", { cls: "fld" }, [h("label", { for: "vrqPayM", text: "Method" }), method]),
        h("div", { cls: "fld" }, [h("label", { for: "vrqPayRef", text: "Reference (UTR / cheque no.)" }), ref])]),
      errEl, h("div", { cls: "foot" }, [go])]);
    var key = "vrq-" + i.id + "-" + Date.now();
    go.addEventListener("click", function () {
      var a = Number(amt.value);
      if (!(a > 0) || a > Number(i.balance) + 0.004) return fieldFail(errEl, amt, "Enter an amount above 0 and up to " + inr(i.balance, cur) + ".");
      var td = ""; try { td = S().todayLocal(); } catch (e) { td = new Date().toISOString().slice(0, 10); }
      if (!day.value || day.value > td) return fieldFail(errEl, day, "Pick the day it was paid, today or before.");   // R327 VEND-11: no silent "today"
      go.disabled = true;
      // R239 (0404, PAY-02): the key is kept in sessionStorage until the server answers (a reload + retry reuses it)
      var MK = S().moneySafety && S().moneySafety.key, ks = "vrq-pay:" + i.id; if (MK) key = MK.get(ks, [a, day.value || "", method.value].join("|"));
      S().vendorBills.pay(i.bill_id, a, day.value || null, method.value, ref.value.trim() || null, key).then(function () { if (MK) MK.done(ks); close(true); toast("Payment recorded.", "ok"); return load(); },
        function (e) { go.disabled = false; errEl.textContent = friendly(e, "record the payment"); errEl.hidden = false; });
    });
  }

  /* ---------------------------------------------------------------- new request / reassign */
  function vendorsList() {
    if (state.vendors) return Promise.resolve(state.vendors);
    return S().vendors.listAll(false).then(function (v) { state.vendors = (v || []).filter(function (x) { return x.active !== false; }); return state.vendors; });
  }
  function eventsList() {
    if (quoteId) return Promise.resolve(null);
    if (state.events) return Promise.resolve(state.events);
    return S().quotes.list().then(function (l) {
      state.events = (l || []).filter(function (q) { var s = String(q.status || "").toLowerCase(); return q.id && s !== "lost" && s !== "cancelled"; }).slice(0, 200);
      return state.events; });
  }
  function vendorSelect(id, list, exclude) {
    return h("select", { id: id }, [h("option", { value: "", text: "Choose a vendor…" })].concat(list.filter(function (v) { return v.id !== exclude; }).map(function (v) {
      return h("option", { value: v.id, text: v.name + (v.category ? " · " + v.category : "") + (v.email ? "" : " (no e-mail - share the link)") }); })));
  }
  function openForm() {
    if (F()) { F().ask({ quoteId: quoteId || null }).then(function (row) { if (row) load(); }); return; }
    Promise.all([vendorsList(), eventsList()]).then(function (res) {
      var vend = res[0], evs = res[1];
      if (!vend.length) { toast("Add the vendor in Partners first.", "info"); return; }
      var ev = evs ? h("select", { id: "vrqEv" }, [h("option", { value: "", text: "Choose the event…" })].concat(evs.map(function (q) {
        return h("option", { value: q.id, text: (q.code || "") + " · " + (q.title || "Event") + (q.eventDate ? " · " + String(q.eventDate).slice(0, 10).split("-").reverse().join("/") : "") }); }))) : null;
      var vs = vendorSelect("vrqV", vend, null);
      var what = h("input", { id: "vrqWhat", maxlength: "200", placeholder: "e.g. Chairs (white chiavari)", autocomplete: "off" });
      var qty = h("input", { id: "vrqQty", type: "number", inputmode: "decimal", min: "0", step: "1" });
      var dt = h("input", { id: "vrqDate", type: "date" }), tm = h("input", { id: "vrqTime", type: "time", value: "10:00" });
      var where = h("input", { id: "vrqWhere", maxlength: "300", placeholder: "e.g. Lawn gate 2, unload by the stage", autocomplete: "off" });
      var det = h("textarea", { id: "vrqDet", maxlength: "1000", rows: "3", placeholder: "Specs, contact on site, anything they must know" });
      var amt = h("input", { id: "vrqAmt", type: "number", inputmode: "decimal", min: "0", step: "1" });
      var send = h("input", { id: "vrqSend", type: "checkbox", checked: true });
      var errEl = h("div", { cls: "err", role: "alert", hidden: true });
      var go = h("button", { type: "button", cls: "btn primary", text: "Send request" });
      var fail = function (m, el) { errEl.textContent = m; errEl.hidden = false; try { if (el) el.focus(); } catch (e) { /* ignore */ } };
      var close = sheet("＋ New vendor request", [
        h("div", { cls: "fgrid" }, [
          ev ? h("div", { cls: "fld full" }, [h("label", { for: "vrqEv", text: "Event *" }), ev]) : null,
          h("div", { cls: "fld full" }, [h("label", { for: "vrqV", text: "Vendor *" }), vs]),
          h("div", { cls: "fld" }, [h("label", { for: "vrqWhat", text: "What *" }), what]),
          h("div", { cls: "fld" }, [h("label", { for: "vrqQty", text: "Quantity" }), qty]),
          h("div", { cls: "fld" }, [h("label", { for: "vrqDate", text: "When - date *" }), dt]),
          h("div", { cls: "fld" }, [h("label", { for: "vrqTime", text: "Time *" }), tm]),
          h("div", { cls: "fld full" }, [h("label", { for: "vrqWhere", text: "Where" }), where]),
          h("div", { cls: "fld full" }, [h("label", { for: "vrqDet", text: "Details" }), det]),
          h("div", { cls: "fld" }, [h("label", { for: "vrqAmt", text: "Agreed amount (₹) *" }), amt]),
          h("label", { cls: "fld vrq-chk" }, [send, " E-mail the request when e-mail is switched on"])]),
        h("p", { cls: "meta", text: "A booking is added to the event at this amount (Estimated). When the vendor accepts it becomes Committed; their approved invoice becomes the Actual cost." }),
        errEl, h("div", { cls: "foot" }, [go])]);
      go.addEventListener("click", function () {
        var q = quoteId || (ev && ev.value);
        if (!q) return fail("Choose the event.", ev);
        if (!vs.value) return fail("Choose the vendor.", vs);
        var w = what.value.trim(); if (!w || /[<>]/.test(w)) return fail("Say what is needed (no < or >).", what);
        var qn = qty.value === "" ? null : Number(qty.value); if (qn !== null && !(qn > 0)) return fail("Quantity must be above 0.", qty);
        if (!dt.value || !tm.value) return fail("Pick the date and time.", dt.value ? tm : dt);
        var iso = global.HelmDelivery && global.HelmDelivery.zonedToIso ? global.HelmDelivery.zonedToIso(dt.value, tm.value, tz()) : new Date(dt.value + "T" + tm.value).toISOString();
        if (!iso) return fail("Pick the date and time.", dt);
        var a = Number(amt.value); if (amt.value === "" || !(a >= 0)) return fail("Enter the agreed amount (0 or more).", amt);
        if (/[<>]/.test(where.value + det.value)) return fail("Where / details may not contain < or >.", where);
        go.disabled = true;
        S().vendorRequests.save({ quote_id: q, vendor_id: vs.value, what: w, qty: qn, when_at: iso, where_text: where.value.trim() || null,
          details: det.value.trim() || null, agreed_amount: Math.round(a * 100) / 100, send: !!send.checked }).then(function (row) {
          close(true); toast((send.checked ? "Request sent to " : "Request saved for ") + row.vendor_name + ".", "ok");
          load().then(function () { if (row.link && row.link.token) shareFromRow(row, !!send.checked); });
        }, function (e) { go.disabled = false; fail(friendly(e, "send the request")); });
      });
      setTimeout(function () { try { (ev || vs).focus(); } catch (e) { /* ignore */ } }, 30);
    }).catch(function (e) { toast(friendly(e, "load vendors"), "err"); });
  }
  // right after sending: the fresh link is shown once so it can go on WhatsApp too
  function shareFromRow(row, mailed) {
    var url = S().vendorRequests.linkUrl(row.link.token);
    if (!url) return;
    // R327 VEND-02: the same words as vendor-flow (nothing e-mailed when the box was unticked)
    var st = F() && F()._pure && F()._pure.sentText ? F()._pure.sentText(row, mailed) : { title: "Request sent", text: row.contact_email ? "The request e-mail is queued for " + row.contact_email + " (sent when studio e-mail is switched on). You can also share the link yourself:" : row.vendor_name + " has no e-mail on file - share this link with them:" };
    sheet(st.title, [
      h("p", { cls: "meta", text: st.text }),
      h("input", { cls: "vrq-link", value: url, readonly: true, "aria-label": "Request link", on: { focus: function (e) { e.target.select(); } } }),
      h("div", { cls: "foot" }, [
        h("a", { cls: "btn", href: "https://wa.me/" + String(row.contact_phone || "").replace(/\D/g, "") + "?text=" + encodeURIComponent("Hello " + row.vendor_name + ", please confirm " + row.what + " for our event (" + (row.when_text || "") + "): " + url), target: "_blank", rel: "noopener noreferrer", text: "Open in WhatsApp" }),
        h("button", { type: "button", cls: "btn primary", text: "Copy link", on: { click: function () { try { global.navigator.clipboard.writeText(url).then(function () { toast("Link copied.", "ok"); }); } catch (e) { /* ignore */ } } } })])]);
  }
  function openReassign(r) {
    vendorsList().then(function (vend) {
      var vs = vendorSelect("vrqRV", vend, r.vendor_id);
      var amt = h("input", { id: "vrqRA", type: "number", inputmode: "decimal", min: "0", step: "1", value: r.agreed_amount != null ? String(r.agreed_amount) : "" });
      var note = h("input", { id: "vrqRN", maxlength: "500", autocomplete: "off", placeholder: "e.g. Deccan is fully booked" });
      var errEl = h("div", { cls: "err", role: "alert", hidden: true });
      var go = h("button", { type: "button", cls: "btn primary", text: "Reassign" });
      var close = sheet("Reassign " + r.what + " from " + r.vendor_name, [
        h("p", { cls: "meta", text: "The request to " + r.vendor_name + " is closed (kept in the history), the booking moves to the new vendor and a fresh request goes to them." }),
        h("div", { cls: "fgrid" }, [
          h("div", { cls: "fld full" }, [h("label", { for: "vrqRV", text: "New vendor *" }), vs]),
          r.agreed_amount != null ? h("div", { cls: "fld" }, [h("label", { for: "vrqRA", text: "Agreed amount (" + (r.currency && r.currency !== "INR" ? r.currency : "₹") + ")" }), amt]) : null,
          h("div", { cls: "fld full" }, [h("label", { for: "vrqRN", text: "Note (optional)" }), note])]),
        errEl, h("div", { cls: "foot" }, [go])]);
      go.addEventListener("click", function () {
        if (!vs.value) return fieldFail(errEl, vs, "Choose the new vendor.");
        var a = r.agreed_amount != null && amt.value !== "" ? Number(amt.value) : null;
        if (a !== null && !(a >= 0)) return fieldFail(errEl, amt, "Enter the agreed amount (0 or more).");
        if (/[<>]/.test(note.value)) return fieldFail(errEl, note, "Leave out < and > in the note.");   // R327 VEND-01
        go.disabled = true;
        S().vendorRequests.reassign(r.id, vs.value, a, note.value.trim() || null).then(function (row) {
          close(true); toast("Reassigned to " + row.vendor_name + ".", "ok");
          load().then(function () { if (row.link && row.link.token) shareFromRow(row); });
        }, function (e) { go.disabled = false; errEl.textContent = friendly(e, "reassign"); errEl.hidden = false; });
      });
    }).catch(function (e) { toast(friendly(e, "load vendors"), "err"); });
  }

  /* ---------------------------------------------------------------- a simple sheet (the page's own modal look) */
  function sheet(title, body) {
    var prev = doc.activeElement;
    var ov = h("div", { cls: "lmodal vrq-modal", role: "dialog", "aria-modal": "true", "aria-label": title });
    var closeBtn = h("button", { type: "button", cls: "close", "aria-label": "Close", text: "×" });
    var sh = h("div", { cls: "sheet" }, [h("h3", {}, [h("span", { text: title }), closeBtn])].concat(body));
    ov.appendChild(sh); doc.body.appendChild(ov);
    var close = function () { if (ov.parentNode) ov.parentNode.removeChild(ov); doc.removeEventListener("keydown", onKey); try { if (prev && prev.focus) prev.focus(); } catch (e) { /* ignore */ } };
    // R327 VEND-04: Esc, × and a click outside ask "Discard changes?" once something was typed (close() after a save does not ask)
    var typed = false, asking = false, mark = function (e) { var t = e.target; if (t && t.type !== "checkbox" && !t.readOnly) typed = true; };
    sh.addEventListener("input", mark); sh.addEventListener("change", mark);
    var ask = function () {
      if (asking || !ov.parentNode) return; if (!typed || !U() || !U().confirmDiscard) return close();
      asking = true; Promise.resolve(U().confirmDiscard(function () { return typed; })).then(function (ok) { asking = false; if (ok) close(); }, function () { asking = false; });
    };
    var onKey = function (e) { if (e.key !== "Escape" || asking || doc.querySelector('.bpui-overlay[data-bpui="dialog"]') || doc.querySelector(".uip-pop")) return; ask(); };
    closeBtn.addEventListener("click", ask);
    ov.addEventListener("click", function (e) { if (e.target === ov) ask(); });
    doc.addEventListener("keydown", onKey);
    setTimeout(function () { var f = sh.querySelector("input:not([type=checkbox]),select,textarea,button.btn"); try { (f || closeBtn).focus(); } catch (e) { /* ignore */ } }, 30);
    return close;
  }

  /* ---------------------------------------------------------------- boot */
  function boot() {
    var tabs = doc.getElementById("viewTabs"); if (!tabs) return;
    tabs.addEventListener("click", function (e) { var b = e.target.closest("[data-view]"); if (b) setView(b.getAttribute("data-view")); });
    Array.prototype.forEach.call(doc.querySelectorAll("#vrqFilters [data-f]"), function (b) {
      var on0 = b.getAttribute("data-f") === state.filter; b.classList.toggle("on", on0); b.setAttribute("aria-pressed", String(on0));
      b.addEventListener("click", function () { state.filter = b.getAttribute("data-f");
        Array.prototype.forEach.call(doc.querySelectorAll("#vrqFilters [data-f]"), function (x) { x.classList.toggle("on", x === b); x.setAttribute("aria-pressed", String(x === b)); });
        render(); }); });
    var nb = doc.getElementById("vrqNew"); if (nb) nb.addEventListener("click", function () { openForm(); });
    var sq = doc.getElementById("vrqSearch"), sqT = null; if (sq) sq.addEventListener("input", function () { clearTimeout(sqT); sqT = setTimeout(function () { state.q = sq.value.trim(); render(); }, 200); });
    var st = S(); if (!st || !st.vendorRequests) { tabs.hidden = true; return; }
    st.init().then(function () { return Promise.all([st.auth.canEditArea("vendors").catch(function () { return false; }), st.auth.canEditArea("finance").catch(function () { return false; }), st.auth.canView("finance").catch(function () { return false; })]); })
      .then(function (r) { state.canAssign = !!r[0]; state.canReview = !!r[1]; state.seeMoney = !!r[2]; if (nb) nb.hidden = !state.canAssign;
        if (qs.get("tab") === "requests") setView("requests"); })
      .catch(function () { /* the page's own boot shows sign-in / access problems */ });
  }
  if (doc.readyState === "loading") doc.addEventListener("DOMContentLoaded", boot); else boot();
  global.HelmVendorRequests = { drift: drift, reload: load, open: function () { setView("requests"); } };
})(typeof window !== "undefined" ? window : this);
