/* manual.js — the signed-in User Manual (/manual). R284 (0467): the per-role manual.
 * The chapters live in the DATABASE (manual_chapters), never in a public file or a storage URL. This page:
 *   - gates on sign-in like every app page, then asks manual_status() for MY contents list (my role's chapters only;
 *     the short manual on a free trial). R287: while Helm HQ keeps the new manual switched off (or the call fails) the page
 *     shows the OLD manual as before R284 (manual-old.js), and "isn't available yet" when that was never published.
 *   - loads ONE chapter when it is opened (manual_chapter) - the server checks the switch, role, trial / paid and the rate
 *     limit, logs the opening and bakes the reader's name, studio, time and a reference into the chapter text.
 *   - paints a faint repeated watermark over the chapter (put back if it is removed), turns printing into a blank page
 *     (manual.css @media print) and swaps copied text for a short note. Keyboard + screen readers are untouched: no key is
 *     blocked, no right-click blocking, the watermark is aria-hidden.
 *   - the studio admin also gets "Reading log" (who opened which chapter, own studio only).
 *   R289: the SAME watermark, print block and copy note also cover the OLD / full manual (manual-old.js) - the watermark
 *   there is fixed over the screen and built in the browser (name, studio, date-time, a short reference); see protectOld().
 *   R289 (0469): ONE manual - once HQ turns the new manual on, /manual shows the FULL v6 manual as database chapters (grouped by
 *   part). Pictures: the chapter text only carries a token <figure class="mshot" data-shot="NAME">; this page asks the server for a
 *   short-lived signed URL of the private manual bucket, screenshots/NAME.webp (BPStore.manual.shots) and adds the <img> itself - a chapter can
 *   never point an image anywhere else. Each chapter call also sends this browser's random device id (the server keeps a hash).
 *   Screenshot deterrents on BOTH manuals (guardScreen; honest limit: a browser cannot stop an OS screenshot): no text selection
 *   (CSS), no dragging, a solid "Manual hidden" panel while the window is not in front, a short blank on PrintScreen / Cmd+Shift+3-5
 *   / Win+Shift+S (where the browser sees them) - never a blocked key, never a trap; the watermark keeps any photo traceable.
 * External file so the strict hash-based CSP needs no new inline-script hash. Text only (textContent / DOM nodes). */
(function () {
  "use strict";
  var $ = function (s) { return document.querySelector(s); };
  var ST = { list: [], current: null, viewer: null, busy: false, isAdmin: false };
  function clear(n) { while (n && n.firstChild) n.removeChild(n.firstChild); }
  function el(tag, cls, text) { var n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; }
  function state(title, text, link) {
    var box = $("#mState"); box.hidden = false; $("#mApp").hidden = true; clear(box);
    box.appendChild(el("h1", null, title)); box.appendChild(el("p", null, text));
    if (link) { var a = el("a", null, link.text); a.href = link.href; box.appendChild(a); }
  }
  function say(t) { var m = $("#mMsg"); if (m) m.textContent = t || ""; }
  // defence in depth: the chapter text is Helm's own, but nothing that runs code or loads from elsewhere is ever kept
  function sanitize(root) {
    root.querySelectorAll("script,style,iframe,frame,object,embed,link,meta,base,form,noscript,template,img,svg,video,audio").forEach(function (n) { n.remove(); });
    root.querySelectorAll("*").forEach(function (node) {
      Array.prototype.slice.call(node.attributes).forEach(function (at) {
        var n = at.name.toLowerCase(), v = String(at.value || "").trim().toLowerCase();
        if (n.indexOf("on") === 0 || n === "style" || n === "srcset" || n === "formaction" ||
            ((n === "href" || n === "src" || n === "xlink:href" || n === "action") && /^(javascript|data|vbscript):/.test(v))) node.removeAttribute(at.name);
      });
    });
  }
  // pure (unit-tested): the watermark line shown over the chapter
  function wmLabel(v) {
    v = v || {};
    return [v.name, v.studio, v.at, v.ref ? "ref " + v.ref : ""].map(function (x) { return String(x || "").replace(/\s+/g, " ").trim().slice(0, 60); })
      .filter(Boolean).join("  ·  ");
  }
  // the repeated overlay watermark: 60 copies over the chapter; repainted when someone removes, hides or empties it.
  // WM = where it lives: the new manual's chapter (#mMain > #mWm), or - R289 - the whole old manual page (body > #mWmOld).
  var WM_COPIES = 60;
  var WM = { host: "#mMain", id: "mWm" };
  function paintWatermark() {
    var main = $(WM.host); if (!main || !ST.viewer) return;
    var layer = document.getElementById(WM.id);
    if (!layer) { layer = el("div", "mwm-layer"); layer.id = WM.id; main.appendChild(layer); }
    layer.setAttribute("aria-hidden", "true"); if (layer.className !== "mwm-layer") layer.className = "mwm-layer";
    if (layer.hasAttribute("style")) layer.removeAttribute("style");
    if (layer.hidden) layer.hidden = false;
    var label = wmLabel(ST.viewer);
    if (layer.childNodes.length === WM_COPIES && layer.firstChild && layer.firstChild.textContent === label) return;
    clear(layer);
    for (var i = 0; i < WM_COPIES; i++) layer.appendChild(el("span", null, label));
  }
  var guard = null;
  function watchWatermark() {
    if (guard || typeof MutationObserver === "undefined") return;
    var main = $(WM.host); if (!main) return;
    var t = null;
    guard = new MutationObserver(function () { clearTimeout(t); t = setTimeout(function () {
      var layer = document.getElementById(WM.id);
      if (!layer || layer.hidden || layer.hasAttribute("style") || layer.className !== "mwm-layer" || layer.childNodes.length !== WM_COPIES) paintWatermark();
    }, 30); });
    guard.observe(main, { childList: true, subtree: true, attributes: true, attributeFilter: ["style", "class", "hidden"] });
  }
  function setCurrent(key) {
    ST.current = key;
    $("#mToc").querySelectorAll("button[data-key]").forEach(function (b) {
      if (b.getAttribute("data-key") === key) b.setAttribute("aria-current", "true"); else b.removeAttribute("aria-current");
    });
  }
  function heading(text) { var h = el("h1", null, text); h.id = "mTitle"; h.tabIndex = -1; return h; }
  async function openChapter(key, focus) {
    if (ST.busy || !key) return;
    var known = ST.list.some(function (c) { return c.key === key; });
    if (!known) key = ST.list.length ? ST.list[0].key : null;
    if (!key) return;
    ST.busy = true; say("");
    var r = null;
    try { r = await BPStore.manual.chapter(key); }
    catch (e) {
      ST.busy = false;
      var hint = String((e && (e.hint || e.message)) || "");
      if (/manual_off|not available/i.test(hint)) { oldManual(); return; }
      say("Couldn't open that chapter. Please check your connection and try again."); return;
    }
    ST.busy = false;
    if (!r || !r.ok) {
      say(r && r.reason === "rate_limited"
        ? "Slow down a little: " + (r.message || "please wait a few minutes.") + (r.retry_after ? " (about " + Math.max(1, Math.ceil(r.retry_after / 60)) + " min)" : "")
        : (r && r.message) || "This chapter is not available.");
      return;
    }
    var doc = new DOMParser().parseFromString("<!doctype html><body>" + String(r.html || ""), "text/html");
    sanitize(doc);
    var host = $("#mDoc"); clear(host);
    host.appendChild(heading(r.title || ""));
    Array.prototype.slice.call(doc.body.childNodes).forEach(function (n) { host.appendChild(document.importNode(n, true)); });
    pictures(host);
    ST.viewer = r.viewer || null;
    setCurrent(r.key);
    paintWatermark(); watchWatermark();
    if (location.hash !== "#" + r.key) { try { history.replaceState(null, "", "#" + r.key); } catch (e) {} }
    document.title = (r.title ? r.title + " — " : "") + "User Manual — Helm Events";
    if (focus) { var h = $("#mTitle"); if (h) h.focus(); }
  }
  // R289: the picture tokens -> <img> from a short-lived signed URL of the private bucket (names checked here AND in store-api).
  // A picture that cannot be signed (not uploaded yet) is left out - its figure removed. Never throws.
  var SHOT_RE = /^[a-z0-9][a-z0-9-]{0,59}$/;
  function shotNames(root) {
    var out = [];
    try { root.querySelectorAll("figure.mshot[data-shot]").forEach(function (f) { var n = f.getAttribute("data-shot"); if (SHOT_RE.test(n || "") && out.indexOf(n) < 0) out.push(n); }); } catch (e) {}
    return out;
  }
  function fillPictures(root, urls) {
    var shown = 0;
    try {
      root.querySelectorAll("figure.mshot[data-shot]").forEach(function (f) {
        var n = f.getAttribute("data-shot"), u = urls && SHOT_RE.test(n || "") ? urls[n] : null;
        if (!u || !/^https:\/\/[^\s"'<>]+$/.test(String(u))) { if (f.parentNode) f.parentNode.removeChild(f); return; }
        var img = document.createElement("img");
        img.className = "screen"; img.setAttribute("src", String(u)); img.setAttribute("alt", f.getAttribute("data-alt") || "");
        img.setAttribute("referrerpolicy", "no-referrer"); img.setAttribute("loading", "lazy"); img.setAttribute("decoding", "async");
        img.setAttribute("draggable", "false");
        f.insertBefore(img, f.firstChild); shown++;
      });
    } catch (e) {}
    return shown;
  }
  async function pictures(host) {
    var names = shotNames(host); if (!names.length) return 0;
    var urls = {};
    try { urls = (BPStore.manual && typeof BPStore.manual.shots === "function") ? await BPStore.manual.shots(names) : {}; } catch (e) { urls = {}; }
    return fillPictures(host, urls || {});
  }
  async function showLog() {
    var r; try { r = await BPStore.manual.readLog(100, 0); } catch (e) { say("Couldn't load the reading log."); return; }
    setCurrent(null); say("");
    var host = $("#mDoc"); clear(host);
    host.appendChild(heading("Reading log"));
    host.appendChild(el("p", null, "Who in your studio opened which chapter, newest first. Only studio admins see this. " +
      (r && r.total ? r.total + " opening" + (r.total === 1 ? "" : "s") + " in all." : "Nobody has opened the manual yet.")));
    var rows = (r && r.rows) || [];
    if (rows.length) {
      var wrap = el("div", "tbl"), t = el("table", "mlog"), hr = el("tr");
      ["When", "Person", "Role", "Chapter", "Result", "Ref"].forEach(function (x) { var th = el("th", null, x); th.scope = "col"; hr.appendChild(th); });
      t.appendChild(hr);
      rows.forEach(function (x) {
        var tr = el("tr"), when = x.at ? new Date(x.at) : null;
        [when && !isNaN(when) ? when.toLocaleString() : "", x.person, x.role, x.title || x.chapter,
         x.outcome === "ok" ? "Opened" : x.outcome === "limited" ? "Paused (too fast)" : "Not for their role", x.ref].forEach(function (v) { tr.appendChild(el("td", null, String(v || ""))); });
        t.appendChild(tr);
      });
      wrap.appendChild(t); host.appendChild(wrap);
    }
    var h = $("#mTitle"); if (h) h.focus();
  }
  // R292 (0471): pure (unit-tested) - the manual's name for this reader and the free-trial note
  var TRIAL_NOTE = "You're on the free trial \u2014 this manual covers what the trial includes. The full Helm user manual opens once your studio chooses a plan.";
  function editionName(st) { return st && st.trial ? "Free-trial manual" : "Helm user manual"; }
  function buildToc(st) {
    var toc = $("#mToc"); clear(toc);
    ST.list = Array.isArray(st.chapters) ? st.chapters : [];
    var lastPart = null;
    ST.list.forEach(function (c) {
      // R289: the full manual's contents are grouped by part (Start here, Leads & sales, ...)
      if (c.part && c.part !== lastPart) { lastPart = c.part; toc.appendChild(el("li", "mtoc-part", c.part)); }
      var li = el("li"), b = el("button", null, c.title || c.key);
      b.type = "button"; b.setAttribute("data-key", c.key);
      b.addEventListener("click", function () { openChapter(c.key, true); });
      li.appendChild(b); toc.appendChild(li);
    });
    var who = [];
    try { var lab = BPStore.auth.admin && BPStore.auth.admin.roleLabel ? BPStore.auth.admin.roleLabel(st.role) : st.role; if (lab) who.push("For your role: " + lab); } catch (e) {}
    if (st.preview) who.push("Preview - not switched on for everyone yet");
    $("#mWho").textContent = who.join(" · ");
    var tn = $("#mTrial");
    // R292 (0471): a free-trial studio gets its OWN manual (the trial edition) - the name and a short note say so
    var brand = document.querySelector(".mbrand");
    if (brand) brand.textContent = editionName(st);
    if (st.trial) { tn.hidden = false; tn.textContent = TRIAL_NOTE; }
    else tn.hidden = true;
    ST.isAdmin = !!st.is_admin;
    $("#mLogBtn").hidden = !ST.isAdmin;
  }
  // copying: the copied text becomes a short note (keyboard selection + screen readers keep working)
  // R289: the old / full manual (#mOld, while it is showing) counts as manual text too
  function inManual(n) {
    var doc = $("#mDoc"), old = $("#mOld");
    return !!n && (!!(doc && doc.contains(n)) || !!(old && !old.hidden && old.contains(n)));
  }
  function onCopy(e) {
    var s = window.getSelection ? window.getSelection() : null;
    if (!s || !s.rangeCount || !inManual(s.anchorNode)) return;
    try { e.clipboardData.setData("text/plain", "Copying from the Helm user manual is turned off."); e.preventDefault(); } catch (x) {}
    say("Copying from the manual is turned off.");
  }
  function onDrag(e) { if (e.target && inManual(e.target)) e.preventDefault(); }
  // r20 coord (e) / R284: HELM_FEATURES.manual false = nobody; "admin" = studio admin; "hq" / true = the server decides (HQ switch)
  function manualEnabled() { var f = window.HELM_FEATURES && window.HELM_FEATURES.manual; return f === true || f === "admin" || f === "hq"; }
  function comingSoon() {
    state("The user manual is coming soon.", "We're still writing it. Everything in Helm works as usual in the meantime.", { href: "dashboard", text: "← Back to the dashboard" });
  }
  // R287: while HQ keeps the new manual OFF (or the server can't say), /manual shows the OLD manual exactly as before R284
  // (manual-old.js: the private bucket copy, sanitised, signed screenshot URLs, per-role chapters; "isn't available yet"
  // when it was never published). R289: once it is showing it gets the same protections as the new manual (protectOld).
  async function oldManual() {
    var O = window.HelmOldManual;
    if (!O || typeof O.render !== "function") { comingSoon(); return; }
    var shown = await O.render();
    if (shown === true) await protectOld();
  }
  // pure (unit-tested): "11 Dec 2026 14:05" in the reader's own clock, and a short random reference for this opening
  var MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  function stamp(d) {
    var p = function (x) { return (x < 10 ? "0" : "") + x; };
    return p(d.getDate()) + " " + MON[d.getMonth()] + " " + d.getFullYear() + " " + p(d.getHours()) + ":" + p(d.getMinutes());
  }
  function shortRef() {
    var a = new Uint8Array(4);
    try { window.crypto.getRandomValues(a); } catch (e) { for (var i = 0; i < 4; i++) a[i] = Math.floor(Math.random() * 256); }
    return Array.prototype.map.call(a, function (b) { return (b < 16 ? "0" : "") + b.toString(16); }).join("");
  }
  // who is reading the old manual: profile name (else the e-mail's first part), studio name, now, a short reference.
  // Read from the app's own calls (no new server call, nothing logged - the old manual has no reading log).
  async function oldViewer() {
    var name = "", studio = "", email = "";
    try { var u = BPStore.auth.user(); email = (u && u.email) || ""; } catch (e) {}
    try { var p = BPStore.profile && BPStore.profile.mine ? await BPStore.profile.mine() : null; name = (p && p.full_name) || ""; } catch (e) {}
    try { var o = BPStore.org && BPStore.org.current ? await BPStore.org.current() : null; studio = (o && o.name) || ""; } catch (e) {}
    if (!name) name = String(email).split("@")[0] || "Helm user";
    return { name: name, studio: studio, at: stamp(new Date()), ref: shortRef() };
  }
  // R289: the old / full manual gets the new manual's protections - the repeated watermark (fixed over the screen, put
  // back if removed), printing = one blank page with a note (manual.css, both manuals), copying = a note on the clipboard.
  async function protectOld() {
    ST.viewer = await oldViewer();
    if (guard) { guard.disconnect(); guard = null; }
    WM.host = "body"; WM.id = "mWmOld";
    paintWatermark(); watchWatermark();
    document.addEventListener("copy", onCopy);
    document.addEventListener("dragstart", onDrag);
    guardScreen();
  }
  // R289: screenshot deterrents for BOTH manuals. A browser cannot block an operating-system screenshot - these only make the
  // easy ways capture nothing, and the watermark makes any photo traceable. No key is ever blocked (no preventDefault), the
  // panel is a normal button that goes away on focus / click, and every handler swallows its own errors.
  var COPY_NOTE = "Copying from the Helm user manual is turned off.";
  // pure (unit-tested): which screenshot shortcut is this key event? "print" (PrintScreen), "snip" (Cmd+Shift+3/4/5, Win+Shift+S) or null
  function shotKey(e) {
    if (!e) return null;
    var k = String(e.key || ""), c = String(e.code || "");
    if (k === "PrintScreen" || c === "PrintScreen" || k === "Snapshot") return "print";
    if (e.shiftKey && e.metaKey && (/^Digit[345]$/.test(c) || /^[345#$%]$/.test(k))) return "snip";
    if (e.shiftKey && e.metaKey && (c === "KeyS" || k === "s" || k === "S")) return "snip";
    return null;
  }
  var blankTimer = null;
  function blank(ms) {
    try {
      document.body.classList.add("mblank");
      clearTimeout(blankTimer);
      blankTimer = setTimeout(function () { try { document.body.classList.remove("mblank"); } catch (e) {} }, ms || 2000);
    } catch (e) {}
  }
  function cover(on) {
    try {
      var c = document.getElementById("mCover");
      if (!c) {
        if (!on) return;
        c = el("button", "mcover", "Manual hidden - click to continue"); c.id = "mCover"; c.type = "button";
        c.addEventListener("click", function () { cover(false); });
        document.body.appendChild(c);
      }
      c.hidden = !on;
    } catch (e) {}
  }
  function onShotKey(e) {
    try {
      var k = shotKey(e); if (!k) return;
      blank(k === "print" ? 2000 : 1500);
      if (k === "print" && navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
        navigator.clipboard.writeText(COPY_NOTE).catch(function () {});
      }
    } catch (x) {}
  }
  var guarded = false;
  function guardScreen() {
    if (guarded) return; guarded = true;
    try {
      document.addEventListener("keydown", onShotKey);
      document.addEventListener("keyup", onShotKey);   // Windows often reports PrintScreen on key up only
      window.addEventListener("blur", function () { cover(true); });
      window.addEventListener("focus", function () { cover(false); });
      document.addEventListener("visibilitychange", function () { cover(document.visibilityState === "hidden"); });
    } catch (e) {}
  }
  async function boot() {
    if (!manualEnabled()) { comingSoon(); return; }
    try { await BPStore.init(); } catch (e) {}
    // Same gate as every app page: signed-out visitors go to sign-in, then come back here.
    if (BPStore.auth.enabled() && BPStore.auth.required() && !BPStore.auth.user()) {
      location.replace("login.html?next=" + encodeURIComponent("manual"));
      return;
    }
    if (!BPStore.auth.enabled()) { state("Sign-in required", "The manual is only available to signed-in Helm users.", { href: "login.html?next=manual", text: "Sign in →" }); return; }
    // r20 coord: "admin" = only the studio admin reads it; everyone else sees "coming soon" (nothing loaded)
    if (window.HELM_FEATURES && window.HELM_FEATURES.manual === "admin") {
      var r = null; try { r = await BPStore.auth.role(); } catch (e) { r = null; }
      if (r !== "admin") { comingSoon(); return; }
    }
    var st = null;
    try { st = await BPStore.manual.status(); } catch (e) { st = null; }
    if (!st || !st.enabled) { await oldManual(); return; }
    if (!Array.isArray(st.chapters) || !st.chapters.length) {
      state("Nothing to read for your role yet", "Ask your studio admin if you think you should see the manual.", { href: "dashboard", text: "← Back to Helm" }); return;
    }
    buildToc(st);
    $("#mState").hidden = true; $("#mApp").hidden = false;
    document.addEventListener("copy", onCopy);
    document.addEventListener("dragstart", onDrag);
    guardScreen();
    $("#mLogBtn").addEventListener("click", showLog);
    window.addEventListener("hashchange", function () { var k = location.hash.slice(1); if (k && k !== ST.current) openChapter(k, true); });
    await openChapter(location.hash.slice(1) || ST.list[0].key, false);
  }
  // unit tests load this file in a sandbox and receive the pure helpers instead of booting
  if (typeof window !== "undefined" && typeof window.__helmManualTest === "function") { window.__helmManualTest({ editionName: editionName, TRIAL_NOTE: TRIAL_NOTE, wmLabel: wmLabel, sanitize: sanitize, manualEnabled: manualEnabled, stamp: stamp, shortRef: shortRef, inManual: inManual, oldViewer: oldViewer, protectOld: protectOld, oldManual: oldManual, WM: WM, ST: ST,
    shotKey: shotKey, shotNames: shotNames, fillPictures: fillPictures, pictures: pictures, guardScreen: guardScreen, cover: cover, blank: blank, onShotKey: onShotKey, buildToc: buildToc }); return; }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot); else boot();
})();
