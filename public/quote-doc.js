/* quote-doc.js (R305) - the ONE printed quotation / invoice of an event. Used by "Download" on the Quotes list and by
   "Download quote PDF" in the quote flow, so the same quote always gives the same paper.
   It prints only what is SAVED: the quote is read again when the button is pressed, the total is the server-stamped
   pricing.total, and approved extras (change orders) are added as their own lines - the same total as Settlement.
   Reads only; saves nothing, sends nothing. window.HelmQuoteDoc / require() (build is pure, for the tests). */
(function (root) {
  "use strict";
  var esc = function (s) { return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]; }); };
  // pricing is jsonb the server doesn't type-check for every shape - only numbers reach the pop-up HTML
  var num = function (v) { var x = Number(v); return Number.isFinite(x) ? x : 0; };
  var r2 = function (n) { return Math.round((Math.abs(n) + 1e-9) * 100) / 100 * (n < 0 ? -1 : 1); };

  /* Only a tax-registered supplier issues a "Tax Invoice" (India: GSTIN, UAE Art. 59: TRN); the bilingual title is the
     common UAE practice. Without the number - and in other countries - it is an "Invoice". Fixed markup only. */
  function invTitle(qTax, sup) {
    var reg = !!(sup && sup.taxId);
    if (qTax.country === "AE") return reg ? 'Tax Invoice / <span lang="ar" dir="rtl">فاتورة ضريبية</span>' : "Invoice (supplier TRN not set - not a VAT tax invoice)";
    return qTax.country === "IN" && reg ? "Tax Invoice" : "Invoice";
  }
  // approved by the client (or paid) and not waiting for a new approval after a price change
  function isInvoice(q) { return q.status === "confirmed" && (q.approvalStatus === "approved" || q.approvalStatus === "paid") && !q.consentStale; }
  // the approved change orders that move the price: [{title, amount}] (the amounts include tax, as in Settlement)
  function extras(changes) {
    return (Array.isArray(changes) ? changes : []).filter(function (c) { return c && c.status === "approved" && num(c.price_delta) !== 0; })
      .map(function (c) { return { title: String(c.title || "Extra").slice(0, 160), amount: r2(num(c.price_delta)) }; });
  }
  // the client as saved on the quote now; the copy inside the pricing only fills what is missing there
  function clientOf(q) {
    var p = q.pricing || {}, out = Object.assign({}, p.client && typeof p.client === "object" ? p.client : {}), c = q.client || {};
    Object.keys(c).forEach(function (k) { if (c[k] != null && c[k] !== "") out[k] = c[k]; });
    if (q.eventDate) out.eventDate = String(q.eventDate).slice(0, 10);
    return out;
  }

  // o: { quote, ver, label ("Q2"), plan (BPStore.payPlan), org, cfg, changes (rows; null = this person may not see them) } -> the HTML
  function build(o, S) {
    var full = o.quote, p = full.pricing || {}, cl = clientOf(full), ver = o.ver, plan = o.plan || null;
    var qTax = S.quoteTax(full), pos = p.placeOfSupply;   // B11: this quote's own snapshot (India/INR when absent), never the studio's current country
    var inr = function (n) { return (n < 0 ? "− " : "") + (qTax.country !== "IN" ? S.tax.money(Math.abs(num(n)), qTax) : "₹" + Math.abs(num(n)).toLocaleString("en-IN")); };
    // The stored client-side `computed` breakdown is NOT trusted (same rule as approve.html): the total is the server-stamped
    // pricing.total; the line breakdown is re-derived from the raw inputs and shown ONLY when it adds up to that total.
    var base = num(p.total), t = null;
    var canonical = ("gstPct" in p) && ("chairs" in p || "guests" in p || "other" in p || "catering" in p || "platePrice" in p);
    if (canonical && Number.isFinite(Number(p.total))) { try { var c = S.pricing.quoteTotal(p); if (c && Math.round(c.total) === Math.round(base)) t = c; } catch (_) { t = null; } }
    var ex = base > 0 ? extras(o.changes) : [];
    var grand = ex.length ? S.invoiceTotal({ total: base }, ex.reduce(function (a, x) { return a + x.amount; }, 0)) : base;
    var unseen = o.changes === null && full.status === "confirmed";   // can't know about extras: then this is never called an invoice
    var isInv = isInvoice(full) && !unseen;
    var line = (l, a) => `<tr><td>${esc(l)}</td><td style="text-align:right">${esc(inr(a))}</td></tr>`;
    var tax = !t ? "" : S.tax.rows(Object.assign({}, t, { total: base }), p, qTax).map(r => `<tr><td>${esc(r.label + (r.pct ? " (" + Number(r.pct) + "%)" : ""))}</td><td style="text-align:right">${esc(r.text || inr(r.amount || 0))}</td></tr>`).join("");   // R246 Q-07: India parts at 2 decimals + Round-off
    // an extra's price includes tax: say how much of it, at the quote's own rate
    var exTax = a => { var rate = num(qTax.rate); return rate > 0 && !qTax.exempt ? " (includes " + qTax.name + " " + inr(r2(a * rate / (100 + rate))) + ")" : ""; };
    var sup = {}; try { sup = S.quoteSupplier(full, o.org) || {}; } catch (_) { sup = {}; }   // B15
    var date = d => qTax.country === "US" ? d : S.fmtDateIN(d), HC = root.HelmCountry, EN = root.HelmEventName;
    var time = full.eventTime && HC && HC.formatTime ? HC.formatTime(full.eventTime) : "";
    var title = ""; try { title = EN && EN.friendlyTitle ? EN.friendlyTitle(Object.assign({}, full, { client: cl })) : String(full.title || ""); } catch (_) { title = ""; }
    var terms = S.paymentTerms(o.cfg || {}, cl.eventDate);
    var note = S.payNote ? S.payNote(terms.note, !!plan) : terms.note, overdue = !!terms.balanceDue && terms.balanceDue < S.todayLocal();
    var planHtml = !plan ? "" : `<table style="margin-top:6px"><tr><th>Payment</th><th>Due</th><th style="text-align:right">Amount</th></tr>${plan.rows.map(r => `<tr><td>${esc(r.label)}</td><td>${r.paid ? "Paid" : r.when === "approval" ? "On approval" : r.when === "now" ? "Due now" : r.due ? esc(date(r.due)) : "To be agreed"}</td><td style="text-align:right">${esc(inr(r.amount))}${!r.paid && r.left < r.amount - 0.5 ? ` <span class=muted>(${esc(inr(r.left))} left)</span>` : ""}</td></tr>`).join("")}</table>`;
    var balTxt = plan || !terms.balanceDue ? "" : overdue ? "Balance due now. " : "Balance due by " + date(terms.balanceDue) + (terms.balanceDueDays ? " (" + terms.balanceDueDays + " days before the event)" : " (event day)") + ". ";
    var advTxt = !plan && terms.advancePct != null ? "Advance " + terms.advancePct + "% (" + inr(Math.round(grand * terms.advancePct / 100)) + ") to confirm the booking. " : "";
    var termsHtml = (plan || terms.advancePct != null || terms.balanceDue || terms.note) ? `<h3 style="font-size:13px;margin:18px 0 4px">${plan ? "Payment plan" : "Payment terms"}</h3>${planHtml}<p class=muted style="margin:${plan ? "6px 0 0" : "0"}">${esc(advTxt + balTxt + (note || ""))}</p>` : "";
    var cat = p.catering || {}, pkg = typeof p._packageName === "string" ? p._packageName.slice(0, 120) : "", conf = S.quoteDate(full.confirmedAt, qTax);
    var meta = [isInv ? (conf ? "Confirmed " + conf : "Confirmed") : (o.label ? "Quotation " + o.label : "Quote"), ver && String(ver) !== String(full.currentVersion) ? "layout v" + ver : "", S.quoteDate(full.updatedAt, qTax)].filter(Boolean).join(" · ");
    var foot = (qTax.exempt ? "Tax-exempt client: no " + qTax.name + " charged. " : "") +
      (qTax.country === "IN" ? "Taxes per Indian GST (event management SAC 998596)." : qTax.name + (qTax.inclusive ? " included in the prices above." : " as applicable in " + qTax.countryName + ".")) +
      (cat.vendor ? " Caterer: " + cat.vendor + "." : "") + (unseen ? " Extras approved after the quotation are not included here." : "") +
      (isInv ? "" : " This is a quotation, not a tax invoice.") + " This is a computer-generated document.";
    return `<!doctype html><meta charset=utf8><title>${isInv ? "Invoice" : "Quotation"} ${esc(full.code)}</title>
    <style>body{font-family:system-ui,sans-serif;max-width:720px;margin:32px auto;color:#141b2e;padding:0 20px}
    h1{font-size:20px;margin:0} .muted{color:#5b6475;font-size:12px} table{width:100%;border-collapse:collapse;margin-top:16px;font-size:13px}
    td,th{padding:8px;border-bottom:1px solid #e6ebf3;text-align:left} .tot td{border:0} .grand td{font-weight:700;font-size:16px;border-top:2px solid #141b2e}
    .head{display:flex;justify-content:space-between;align-items:flex-start;border-bottom:2px solid #141b2e;padding-bottom:14px}
    .badge{background:#eef1f0;color:#2f4a42;padding:3px 10px;border-radius:20px;font-size:11px;font-weight:700}</style>
    <div class=head><div>${sup.name ? `<h1>${esc(sup.name)}</h1>` : ""}${sup.tradeName && sup.tradeName !== sup.name ? `<div class=muted>${esc(sup.tradeName)}</div>` : ""}${sup.address ? `<div class=muted>${esc(sup.address)}</div>` : ""}${sup.taxId ? `<div class=muted>${esc(sup.taxIdLabel)}: ${esc(sup.taxId)}</div>` : ""}<div class=muted style="font-weight:700;margin-top:4px">${isInv ? invTitle(qTax, sup) : "Event Quotation"}</div></div>
      <div style="text-align:right"><div style="font-family:monospace;font-weight:700;font-size:16px">${esc(full.code)}</div>
      <div class=muted>${esc(meta)}</div>
      <span class=badge>${isInv ? "CONFIRMED" : "QUOTE"}</span></div></div>
    <table><tr><td class=muted>Client</td><td>${esc(cl.name || "—")}${cl.company ? " · " + esc(cl.company) : ""}</td></tr>
      ${cl.email ? `<tr><td class=muted>Email</td><td>${esc(cl.email)}</td></tr>` : ""}
      ${cl.phone ? `<tr><td class=muted>Phone</td><td>${esc(cl.phone)}</td></tr>` : ""}
      ${title ? `<tr><td class=muted>Event</td><td>${esc(title)}</td></tr>` : ""}
      ${cl.eventDate ? `<tr><td class=muted>Event date</td><td>${esc(date(cl.eventDate))}${time ? " · " + esc(time) : ""}</td></tr>` : ""}
      ${qTax.country === "IN" && (cl.state || pos) ? `<tr><td class=muted>Place of supply</td><td>${esc(cl.state || "—")}${pos === "inter" ? " (inter-state · IGST)" : pos === "intra" ? " (intra-state · CGST + SGST)" : ""}</td></tr>` : ""}
      ${qTax.country === "AE" && cl.state ? `<tr><td class=muted>Emirate</td><td>${esc(cl.state)}</td></tr>` : ""}
      ${qTax.country === "AE" && cl.trn ? `<tr><td class=muted>Client TRN</td><td>${esc(cl.trn)}</td></tr>` : ""}
      ${cl.venue ? `<tr><td class=muted>Venue</td><td>${esc(cl.venue)}${cl.address ? ", " + esc(cl.address) : ""}</td></tr>` : ""}</table>
    <table><tr><th>Item</th><th style="text-align:right">Amount</th></tr>
      ${t ? `${line(`Chairs (${num(p.chairs)} × ${inr(num(p.chairPrice))})`, num(p.chairs) * num(p.chairPrice))}
      ${num(p.other) ? line("Décor, equipment & setup", num(p.other)) : ""}
      ${cat.mode === "client" ? `<tr><td>Catering</td><td style="text-align:right">Client-provided</td></tr>` : line(`Catering${pkg ? " · " + pkg : ""} (${num(p.guests)} plates × ${inr(num(p.platePrice))}${num(cat.amount) ? " + " + inr(num(cat.amount)) : ""})`, t.cateringBucket || 0)}
      ${t.serviceCharge ? line(`Service charge (${num(p.serviceChargePct)}%)`, t.serviceCharge) : ""}
      <tr class=tot><td>Subtotal</td><td style="text-align:right">${esc(inr(t.subtotal || 0))}</td></tr>
      ${t.discount ? root.HelmPriceLines.discountLines(p, t).map(l => `<tr class=tot><td>${esc(l.label)}</td><td style="text-align:right">${esc(inr(-l.amount))}</td></tr>`).join("") + line("Taxable value (after discounts)", Math.max(0, (t.subtotal || 0) - (t.discount || 0))) : ""}
      ${tax}` : ""}
      ${ex.length ? line("Quotation total", base) + ex.map(x => line("Approved extra: " + x.title + exTax(x.amount), x.amount)).join("") : ""}
      <tr class=grand><td>Grand total</td><td style="text-align:right">${esc(inr(grand))}</td></tr>
      <tr><td colspan=2 style="padding-top:6px;font-style:italic;color:#555;font-size:12px;border:0">${qTax.country !== "IN" ? "" : esc(S.amountInWords(grand))}</td></tr></table>
    <p class=muted>${esc(foot)}</p>${termsHtml}`;
  }

  // everything build() needs, read fresh. Throws when the total or the studio's name can't be trusted (nothing is printed then).
  async function load(id, opts, S) {
    var soft = p => Promise.resolve(p).catch(() => null), quote = await S.quotes.get(id);
    var sees = S.auth && S.auth.canView ? await S.auth.canView("finance") : true;   // row security answers "no rows", not an error
    var r = await Promise.all([
      sees && S.budget ? S.budget.listChanges(id) : null,
      S.org.current(),
      soft(S.config.getPricing()),
      // r221: name the quote by its saved quotation (Q1, Q2 ...), not the floor-plan layout version
      soft(S.quotationVersions && S.quotationVersions.list(id)),
      // R257: a saved payment plan says how the client pays; the general advance % / "balance due by" only without one
      soft(S.paySchedule && S.payPlan && S.paySchedule.forQuote(id))]);
    var ps = r[4], plan = null; try { plan = ps && !ps.mismatch ? S.payPlan(ps.rows, { today: ps.today, held: ps.held === true }) : null; } catch (_) { plan = null; }
    return { quote: quote, ver: opts && opts.ver, changes: sees ? r[0] : null, org: r[1], cfg: r[2],
      label: Array.isArray(r[3]) && r[3][0] && r[3][0].label ? String(r[3][0].label) : "", plan: plan };
  }
  function empty(q) { var p = q.pricing || {}; return !(num(p.total) > 0 || num(p.chairs) > 0 || num(p.guests) > 0 || String(clientOf(q).name || "").trim() !== ""); }

  // opens the paper in a new tab with the print dialog ("Save as PDF"). Resolves true when it was opened.
  async function download(id, opts) {
    var S = root.BPStore, UI = root.BPUI;
    // the tab is opened first, straight from the click: after the reads below a browser may block it
    var w = root.open("", "_blank");
    if (!w) { UI.toast("Your browser blocked the new tab. Allow pop-ups for Helm, then try again.", { type: "err" }); return false; }
    w.opener = null;
    try {
      var d = await load(id, opts, S);
      if (!d.quote || empty(d.quote)) {
        try { w.close(); } catch (_) {}
        UI.toast(d.quote ? "This quote is empty — add the client, seating, catering or décor before downloading." : "This quote no longer exists.", { type: d.quote ? "info" : "err" }); return false;
      }
      var html = build(d, S);
      // No inline <script> in the pop-up (it inherits this page's CSP) - print from here instead, once.
      root.HelmPrintDoc(w, html);
      root.setTimeout(function () { try { w.focus(); w.print(); } catch (_) {} }, 250);
      return true;
    } catch (e) {
      try { w.close(); } catch (_) {}
      UI.toast(UI.friendlyError(e, { action: "prepare this document, so nothing was downloaded. Please try again" }), { type: "err" }); return false;
    }
  }
  var api = { download: download, build: build, load: load, invTitle: invTitle, extras: extras };
  root.HelmQuoteDoc = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof window !== "undefined" ? window : globalThis);
