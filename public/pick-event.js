/* QA1026 #10: event-scoped pages (settlement / budget / closure) opened WITHOUT ?quote=
   (e.g. the bare /<studio>/settlement route) show a friendly "Pick an event" list instead
   of "Event not found, or your role can't open it". Read-only: lists the quotes this
   role can already read (RLS) and links each to <page>?quote=<id>. Builds DOM with
   textContent only (no innerHTML of data). */
(function (global) {
  "use strict";
  var doc = global.document;
  function el(tag, cls, text) { var e = doc.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
  function href(page, id) {
    var h = page + ".html?quote=" + encodeURIComponent(String(id));
    try { if (global.HelmUrl && global.HelmUrl.upgrade) h = global.HelmUrl.upgrade(h); } catch (e) {}
    return h;
  }
  function pickable(q) {
    var s = String((q && q.status) || "").toLowerCase();
    return !!(q && q.id) && s !== "lost" && s !== "cancelled";
  }
  function render(box, page, what, list) {
    while (box.firstChild) box.removeChild(box.firstChild);
    box.appendChild(el("h2", "pick-ev-h", "Pick an event"));
    box.appendChild(el("p", "muted", "Choose the event whose " + what + " you want to open."));
    if (list === null) { box.appendChild(el("p", "muted", "Loading events…")); return; }
    // R327 (MONEY-07): every event can be reached - sorted by event date (upcoming first, soonest on top; then past ones,
    // latest first; undated last), a search box when the list is long, and "Show more" instead of a hard cut at 30
    var all = sortRows((list || []).filter(pickable));
    if (!all.length) {
      var p = el("p", "muted", "No events yet. ");
      var a = el("a", null, "Go to Quotes"); a.href = "quotes.html"; p.appendChild(a);
      box.appendChild(p); return;
    }
    var shown = PAGE, q = "";
    var inp = null;
    if (all.length > 8) {
      inp = el("input", "pick-ev-q"); inp.type = "search"; inp.placeholder = "Search events (code, name, client)";
      inp.setAttribute("aria-label", "Search events"); inp.autocomplete = "off";
      inp.style.width = "100%"; inp.style.maxWidth = "420px"; inp.style.marginTop = "6px";
      box.appendChild(inp);
    }
    var ul = el("ul", "pick-ev-list"); ul.style.listStyle = "none"; ul.style.padding = "0"; ul.style.margin = "8px 0 0";
    var none = el("p", "muted", "No event matches that search."); none.hidden = true;
    var more = el("button", "btn", ""); more.type = "button"; more.style.marginTop = "6px";
    box.appendChild(ul); box.appendChild(none); box.appendChild(more);
    function draw() {
      while (ul.firstChild) ul.removeChild(ul.firstChild);
      var toks = q.toLowerCase().split(/\s+/).filter(Boolean);
      var hits = all.filter(function (r) { var h = hay(r); return toks.every(function (t) { return h.indexOf(t) !== -1; }); });
      hits.slice(0, shown).forEach(function (r) {
        var li = el("li"); li.style.padding = "6px 0";
        var a = el("a", null, (r.code ? r.code + " · " : "") + (r.title || (r.client && r.client.name) || "Event"));
        a.href = href(page, r.id); li.appendChild(a);
        var d = dateOf(r); if (d) li.appendChild(el("span", "muted", "  " + d));
        ul.appendChild(li);
      });
      none.hidden = hits.length > 0;
      var left = hits.length - Math.min(shown, hits.length);
      more.hidden = left <= 0; more.textContent = "Show more (" + left + " more)";
    }
    more.addEventListener("click", function () { shown += PAGE; draw(); });
    if (inp) inp.addEventListener("input", function () { q = inp.value; shown = PAGE; draw(); });
    draw();
  }
  var PAGE = 30;
  function dateOf(r) { return String((r && (r.eventDate || r.event_date)) || "").slice(0, 10); }
  function hay(r) { return [r.code, r.title, r.client && r.client.name, r.clientName, r.client_name, dateOf(r)].filter(Boolean).join(" ").toLowerCase(); }
  function sortRows(rows, today) {
    today = today || new Date().toISOString().slice(0, 10);
    var rank = function (r) { var d = dateOf(r); return !d ? 2 : d >= today ? 0 : 1; };
    return rows.slice().sort(function (a, b) {
      var ra = rank(a), rb = rank(b); if (ra !== rb) return ra - rb;
      var da = dateOf(a), db = dateOf(b);
      if (ra === 0) return da < db ? -1 : da > db ? 1 : 0;
      if (ra === 1) return da > db ? -1 : da < db ? 1 : 0;
      return String(a.code || "").localeCompare(String(b.code || ""));
    });
  }
  // show(box, "settlement", "settlement") — always resolves; never throws
  function show(box, page, what) {
    if (!box) return Promise.resolve();
    box.hidden = false;
    render(box, page, what || page, null);
    var st = global.BPStore;
    if (!st || !st.quotes || typeof st.quotes.list !== "function") { render(box, page, what || page, []); return Promise.resolve(); }
    return Promise.resolve().then(function () { return st.quotes.list(); })
      .then(function (list) { render(box, page, what || page, Array.isArray(list) ? list : []); })
      .catch(function () { render(box, page, what || page, []); });
  }
  var api = { show: show, _href: href, _pickable: pickable, _sort: sortRows };
  global.HelmPickEvent = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof window !== "undefined" ? window : globalThis);
