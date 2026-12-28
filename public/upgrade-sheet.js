/* upgrade-sheet.js - R322 (upgradeSheet switch, monday-style trial plan round 8, no SQL):
   on "Choose a plan" (checkout.html) a free-trial studio's admin sees, above the plans:
     - What you keep: their own work counted by the server (my_trial_limits - sample data is not counted)
     - A suggested plan from the team size they gave at sign-up (studio_account.team_size_band)
     - After "Contact sales": "Requested 23 Dec: Studio plan. We'll be in touch within one working day."
       (remembered on this browser per studio; the server already keeps the request and refuses duplicates for a day)
   DOM is built with createElement/textContent only. Pure helpers are exported for tests. */
(function (global) {
  "use strict";

  var KEEP = [["quotes", "quote", "quotes"], ["leads", "lead", "leads"], ["inventory_items", "inventory item", "inventory items"],
    ["vendors", "vendor", "vendors"], ["crew_members", "staff member", "staff members"], ["venues", "venue", "venues"]];

  // lim = my_trial_limits() -> ["2 quotes", "1 lead"] (own work only, zero counts left out)
  function keepItems(lim) {
    var used = lim && typeof lim === "object" && lim.used && typeof lim.used === "object" ? lim.used : {};
    var out = [];
    KEEP.forEach(function (k) {
      var n = Math.floor(Number(used[k[0]]));
      if (isFinite(n) && n > 0) out.push(n + " " + (n === 1 ? k[1] : k[2]));
    });
    return out;
  }
  // one sentence for the panel. The counts are what the trial MADE (the server's trial log - a deleted record still
  // counts), so they are never called "kept"; what stays is everything in the studio at the moment of upgrading.
  var STAYS = "Everything in your studio stays when you upgrade: your work, prices, settings and team. Afterwards you choose whether to keep the sample data.";
  function keepText(items) {
    if (!items || !items.length) return STAYS;
    var list = items.length === 1 ? items[0] : items.slice(0, -1).join(", ") + " and " + items[items.length - 1];
    return "You made " + list + " in your trial. " + STAYS;
  }
  // team size band (sign-up) + the plan codes on offer -> { code, why } | null
  var BAND_TEXT = { "1": "just you", "2-5": "2-5 people", "6-15": "6-15 people", "16-50": "16-50 people", "51+": "51+ people" };
  function suggestPlan(band, codes) {
    var b = String(band || ""), have = {};
    (Array.isArray(codes) ? codes : []).forEach(function (c) { have[String(c)] = 1; });
    var want = b === "1" || b === "2-5" ? "starter" : b === "6-15" ? "studio" : b === "16-50" || b === "51+" ? "enterprise" : "";
    if (!want || !have[want]) return null;
    var why = "You told us your team is " + BAND_TEXT[b] + ".";
    if (want === "starter") why += b === "2-5" ? " Starter fits up to 3 team members; choose Studio if you will be more than 3." : " Starter fits up to 3 team members.";
    else if (want === "studio") why += " Studio fits up to 15 team members.";
    else why += " Enterprise has unlimited team members.";
    return { code: want, why: why };
  }
  // the remembered request -> "Requested 23 Dec: Studio plan. ..." ('' when none / older than 30 days / bad data)
  function statusText(req, now) {
    if (!req || typeof req !== "object") return "";
    var at = Date.parse(req.at), t = typeof now === "number" ? now : Date.now();
    if (!isFinite(at) || at > t + 60000 || t - at > 30 * 86400000) return "";
    var d = "";
    try { d = new Intl.DateTimeFormat("en-IN", { day: "numeric", month: "short", timeZone: "Asia/Kolkata" }).format(new Date(at)); }
    catch (e) { d = new Date(at).toISOString().slice(0, 10); }
    var plan = String(req.plan || "").replace(/[\u0000-\u001f\u007f<>]/g, "").trim().slice(0, 40);
    if (t - at <= 86400000) return "Requested " + d + (plan ? ": " + plan + " plan" : "") + ". We'll be in touch within one working day.";
    return "You asked for " + (plan ? "the " + plan + " plan" : "a plan") + " on " + d + ". Haven't heard from us? Use Contact sales again or write to sales@helm.events.";
  }
  function keyFor(org) { return /^[0-9a-f-]{36}$/i.test(String(org || "")) ? "helm_plan_request_" + String(org).toLowerCase() : ""; }

  var api = { keepItems: keepItems, keepText: keepText, suggestPlan: suggestPlan, statusText: statusText, keyFor: keyFor };
  if (typeof module !== "undefined" && module.exports) { module.exports = api; return; }
  if (!global || !global.document) return;

  function on() { return !!(global.HELM_FEATURES && global.HELM_FEATURES.upgradeSheet === true); }
  function el(tag, cls, text) { var n = global.document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = String(text); return n; }
  function read(k) { try { var v = k && global.localStorage.getItem(k); return v ? JSON.parse(v) : null; } catch (e) { return null; } }

  // render into #coKeep. o = { lim, band, codes, org, onPick(code) } -> the suggested code (or null)
  function render(o) {
    var box = global.document.getElementById("coKeep");
    if (!box || !on()) return null;
    while (box.firstChild) box.removeChild(box.firstChild);
    var hd = el("h2", null, "Before you choose"); hd.id = "ukH"; box.appendChild(hd);
    var keep = el("div", "uk-row");
    keep.appendChild(el("b", null, "What you keep"));
    keep.appendChild(el("p", null, keepText(keepItems(o && o.lim))));
    box.appendChild(keep);
    var sug = suggestPlan(o && o.band, o && o.codes);
    if (sug) {
      var s = el("div", "uk-row");
      s.appendChild(el("b", null, "Suggested for you"));
      var p = el("p"); p.appendChild(global.document.createTextNode(sug.why + " "));
      var name = (o.names && o.names[sug.code]) || sug.code;
      var pick = el("button", "linkbtn uk-pick", "Show " + name); pick.type = "button";
      pick.addEventListener("click", function () { if (o && typeof o.onPick === "function") o.onPick(sug.code); });
      p.appendChild(pick); s.appendChild(p); box.appendChild(s);
    }
    var stLine = el("p", "uk-status"); stLine.id = "coReqStatus"; stLine.setAttribute("role", "status");
    stLine.textContent = statusText(read(keyFor(o && o.org)));
    stLine.hidden = !stLine.textContent;
    box.appendChild(stLine);
    box.hidden = false;
    return sug ? sug.code : null;
  }
  // after a saved "Contact sales" request
  function noteRequest(org, planName) {
    var k = keyFor(org); if (!k || !on()) return;
    var rec = { at: new Date().toISOString(), plan: String(planName || "").slice(0, 40) };
    var old = read(k);   /* the same plan asked again within a day: the server keeps the first request (duplicate) - so do we */
    if (old && old.plan === rec.plan && Date.now() - Date.parse(old.at) < 86400000) rec.at = old.at;
    try { global.localStorage.setItem(k, JSON.stringify(rec)); } catch (e) {}
    var line = global.document.getElementById("coReqStatus");
    if (line) { line.textContent = statusText(rec); line.hidden = !line.textContent; }
  }
  global.HelmUpgradeSheet = { render: render, noteRequest: noteRequest, on: on, keepItems: keepItems, keepText: keepText, suggestPlan: suggestPlan, statusText: statusText };
})(typeof window !== "undefined" ? window : globalThis);
