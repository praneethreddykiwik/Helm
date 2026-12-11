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
  // the repeated overlay watermark: 60 copies over the chapter; repainted when someone removes, hides or empties it
  var WM_COPIES = 60;
  function paintWatermark() {
    var main = $("#mMain"); if (!main || !ST.viewer) return;
    var layer = $("#mWm");
    if (!layer) { layer = el("div", "mwm-layer"); layer.id = "mWm"; main.appendChild(layer); }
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
    var main = $("#mMain"); if (!main) return;
    var t = null;
    guard = new MutationObserver(function () { clearTimeout(t); t = setTimeout(function () {
      var layer = $("#mWm");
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
    ST.viewer = r.viewer || null;
    setCurrent(r.key);
    paintWatermark(); watchWatermark();
    if (location.hash !== "#" + r.key) { try { history.replaceState(null, "", "#" + r.key); } catch (e) {} }
    document.title = (r.title ? r.title + " — " : "") + "User Manual — Helm Events";
    if (focus) { var h = $("#mTitle"); if (h) h.focus(); }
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
  function buildToc(st) {
    var toc = $("#mToc"); clear(toc);
    ST.list = Array.isArray(st.chapters) ? st.chapters : [];
    ST.list.forEach(function (c) {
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
    if (st.trial) { tn.hidden = false; tn.textContent = "Free trial: this is the short manual (" + ST.list.length + " of " + (st.full_count || ST.list.length) + " chapters). The full manual opens once your studio chooses a plan."; }
    else tn.hidden = true;
    ST.isAdmin = !!st.is_admin;
    $("#mLogBtn").hidden = !ST.isAdmin;
  }
  // copying: the copied text becomes a short note (keyboard selection + screen readers keep working)
  function onCopy(e) {
    var s = window.getSelection ? window.getSelection() : null, doc = $("#mDoc");
    if (!s || !doc || !s.rangeCount || !doc.contains(s.anchorNode)) return;
    try { e.clipboardData.setData("text/plain", "Copying from the Helm user manual is turned off."); e.preventDefault(); } catch (x) {}
    say("Copying from the manual is turned off.");
  }
  function onDrag(e) { var doc = $("#mDoc"); if (doc && e.target && doc.contains(e.target)) e.preventDefault(); }
  // r20 coord (e) / R284: HELM_FEATURES.manual false = nobody; "admin" = studio admin; "hq" / true = the server decides (HQ switch)
  function manualEnabled() { var f = window.HELM_FEATURES && window.HELM_FEATURES.manual; return f === true || f === "admin" || f === "hq"; }
  function comingSoon() {
    state("The user manual is coming soon.", "We're still writing it. Everything in Helm works as usual in the meantime.", { href: "dashboard", text: "← Back to the dashboard" });
  }
  // R287: while HQ keeps the new manual OFF (or the server can't say), /manual shows the OLD manual exactly as before R284
  // (manual-old.js: the private bucket copy, sanitised, signed screenshot URLs, per-role chapters; "isn't available yet"
  // when it was never published). No watermark / print block / copy note there - those are for the new manual only.
  function oldManual() {
    var O = window.HelmOldManual;
    if (!O || typeof O.render !== "function") { comingSoon(); return; }
    return O.render();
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
    $("#mLogBtn").addEventListener("click", showLog);
    window.addEventListener("hashchange", function () { var k = location.hash.slice(1); if (k && k !== ST.current) openChapter(k, true); });
    await openChapter(location.hash.slice(1) || ST.list[0].key, false);
  }
  // unit tests load this file in a sandbox and receive the pure helpers instead of booting
  if (typeof window !== "undefined" && typeof window.__helmManualTest === "function") { window.__helmManualTest({ wmLabel: wmLabel, sanitize: sanitize, manualEnabled: manualEnabled }); return; }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot); else boot();
})();
