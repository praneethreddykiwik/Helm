/* shell-b.js - LOCAL PROTOTYPE: the new app layout (owner picked "B - icon rail").
 * Left rail: monochrome line icons in segments (Workspace / Manage / Admin), recent pages, theme toggle, profile at the bottom.
 * Top bar: page title, search, notifications, tour, New quote.
 * Existing widgets (bell, search, recent, avatar menu, theme toggle) are MOVED, never cloned, so their own JS keeps working.
 * DOM APIs only. Loaded by shell-proto.js. */
(function () {
  "use strict";
  if (/builder|floor-plan/.test(location.pathname)) return;
  if (document.getElementById("hbRail")) return;
  var PIN = "helm.shellb.pin";
  var page = (location.pathname.split("/").pop() || "dashboard.html").toLowerCase();
  if (page === "" || page === "index.html" || page === "dashboard") page = "dashboard.html";
  if (!/\.html$/.test(page)) page += ".html";
  if (page === "settings.html") page = "control.html";   /* R38: bare /settings serves control.html */
  try { if (window.HelmUrl && HelmUrl.route && HelmUrl.route()) page = HelmUrl.page() + ".html"; } catch (e) {}   /* pretty URLs: /<studio>/settings → control.html */
  function ls(k, v) { try { if (v === undefined) return localStorage.getItem(k); if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { return null; } }
  function el(tag, cls, text) { var n = document.createElement(tag); if (cls) n.className = cls; if (text != null) n.textContent = text; return n; }

  /* ---- monochrome line icons (24px grid, stroke = currentColor) ---- */
  var P = {
    dashboard: "M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z",
    quotes: "M7 3h7l5 5v12a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM14 3v5h5M9 13h6M9 17h6",
    leads: "M12 12m-8 0a8 8 0 1 0 16 0a8 8 0 1 0-16 0M12 12m-4 0a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 12h.01",
    calendar: "M4 6a1 1 0 0 1 1-1h14a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1zM4 10h16M8 3v4M16 3v4",
    chat: "M4 5h16v11H9l-5 4z",
    crm: "M4 4h16v5H4zM5 9v10a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9M10 13h4",
    nurture: "M12 21v-9M12 12c0-4 3-7 8-7 0 5-3 8-8 7zM12 15c0-3-2-5-7-5 0 4 2 6 7 5z",
    staff: "M9 8m-3 0a3 3 0 1 0 6 0a3 3 0 1 0-6 0M3 20c0-3 3-5 6-5s6 2 6 5M16 5a3 3 0 0 1 0 6M18 15c2 .5 3 2 3 5",
    inventory: "M3 7l9-4 9 4-9 4zM3 7v10l9 4 9-4V7M12 11v10",
    vendors: "M3 9l2-5h14l2 5M3 9v11h18V9M3 9h18M9 20v-6h6v6",
    templates: "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
    venues: "M3 21h18M5 21V8l7-5 7 5v13M9 21v-6h6v6",
    controls: "M12 12m-3 0a3 3 0 1 0 6 0a3 3 0 1 0-6 0M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1 7 17M17 7l2.1-2.1",
    insights: "M3 17l6-6 4 4 8-8M15 7h6v6",
    reports: "M7 3h7l5 5v12a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM14 3v5h5M9 18v-3M12 18v-6M15 18v-2",
    setup: "M15 4V2M15 16v-2M8 9h2M20 9h2M17.8 11.8 19 13M15 9h.01M17.8 6.2 19 5M3 21l9-9M12.2 6.2 11 5",
    business: "M4 8h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1zM9 8V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v3M3 13h18",
    audit: "M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z",
    integrations: "M9 2v6M15 2v6M6 8h12v4a6 6 0 0 1-12 0zM12 18v4",
    ops: "M9 3h6a1 1 0 0 1 1 1v1a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM8 5H6a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1h-2M9 14l2 2 4-4",   /* r26: clipboard-check (same as the quotes "Ops" button) */
    dot: "M12 12m-2 0a2 2 0 1 0 4 0a2 2 0 1 0-4 0",
    pin: "M15 4l5 5-3 1-4 4 1 4-2 2-4-4-4 4M9 11l4 4",
    moon: "M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z",
    sun: "M12 12m-4 0a4 4 0 1 0 8 0a4 4 0 1 0-8 0M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4",
    menu: "M4 6h16M4 12h16M4 18h16",
    history: "M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5M12 7v5l3 2",
    search: "M11 11m-7 0a7 7 0 1 0 14 0a7 7 0 1 0-14 0M20 20l-4-4",
    star: "M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z",
    help: "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6V14M12 17h.01",
    plus: "M12 5v14M5 12h14",
    sliders: "M4 7h9M17 7h3M4 12h3M11 12h9M4 17h11M19 17h1M15 5v4M9 10v4M17 15v4",
    gift: "M4 9h16v4H4zM5 13v7h14v-7M12 9v11M12 9c-1.5-3-5-3.5-5-1.2C7 9 9 9 12 9zM12 9c1.5-3 5-3.5 5-1.2C17 9 15 9 12 9z",   /* r29: Refer a studio */
    idea: "M9 18h6M10 21h4M12 3a6 6 0 0 0-3.5 10.9c.6.5 1 1.2 1 2.1h5c0-.9.4-1.6 1-2.1A6 6 0 0 0 12 3z",   /* R154e: Suggest an idea */
    approve: "M12 12m-9 0a9 9 0 1 0 18 0a9 9 0 1 0-18 0M8 12.5l2.7 2.7L16 9.5",   /* R253: Approvals */
    inbox: "M4 13l2.5-7h11l2.5 7v6H4zM4 13h5l1 2h4l1-2h5",   /* R154e: My suggestions */
    /* R321: the shared line icons (window.HelmIcons) - person-plus "Invite" and the getting-started checklist set */
    userPlus: "M9 8m-4 0a4 4 0 1 0 8 0a4 4 0 1 0-8 0M2 21c0-4 3.1-7 7-7s7 3 7 7M19 8v6M16 11h6",
    user: "M12 8m-4 0a4 4 0 1 0 8 0a4 4 0 1 0-8 0M4 21c0-4 3.6-7 8-7s8 3 8 7",
    building: "M5 21V4a1 1 0 0 1 1-1h8a1 1 0 0 1 1 1v17M15 9h3a1 1 0 0 1 1 1v11M3 21h18M8.5 7h3M8.5 11h3M8.5 15h3",
    tag: "M20.6 13.4l-7.2 7.2a2 2 0 0 1-2.8 0L3 13V3h10l7.6 7.6a2 2 0 0 1 0 2.8zM7.5 7.5h.01",
    plan: "M4 4h16v16H4zM4 10h7v10M14 4v6h6",
    send: "M21 3L10 14M21 3l-6.5 18-4.5-7-7-4.5z",
    lock: "M5 11h14v10H5zM8 11V7a4 4 0 0 1 8 0v4",
    check: "M5 12.5l4.5 4.5L19 7.5"
  };
  /* R321: one shared line-icon set for every page that has the shell (built with createElementNS + setAttribute only,
     no markup strings - CSP / Trusted Types safe). HelmIcons.el(name, cls) -> <svg>; HelmIcons.has(name). Unknown name -> null. */
  try {
    window.HelmIcons = Object.freeze({
      has: function (name) { return Object.prototype.hasOwnProperty.call(P, name); },
      el: function (name, cls) {
        if (!Object.prototype.hasOwnProperty.call(P, name)) return null;
        var s = document.createElementNS("http://www.w3.org/2000/svg", "svg");
        s.setAttribute("viewBox", "0 0 24 24"); s.setAttribute("aria-hidden", "true"); s.setAttribute("focusable", "false");
        s.setAttribute("class", "hb-svg" + (cls ? " " + cls : ""));
        var p = document.createElementNS("http://www.w3.org/2000/svg", "path"); p.setAttribute("d", P[name]); s.appendChild(p); return s;
      }
    });
  } catch (e) {}
  var NS = "http://www.w3.org/2000/svg";
  function icon(name) {
    var s = document.createElementNS(NS, "svg");
    s.setAttribute("viewBox", "0 0 24 24"); s.setAttribute("aria-hidden", "true"); s.setAttribute("class", "hb-svg");
    var p = document.createElementNS(NS, "path"); p.setAttribute("d", P[name] || P.dot); s.appendChild(p); return s;
  }
  var KEY_ICON = { crm: "crm", nurture: "nurture", staff: "staff", inventory: "inventory", vendors: "vendors", templates: "templates",
    venues: "venues", controls: "controls", insights: "insights", reports: "reports", setup: "setup", audit: "audit", ops: "ops", integrations: "integrations" };

  /* relative links break on pretty studio URLs (/<studio>/quotes → /<studio>/calendar.html = 404): always root them */
  function abs(h) { return (typeof h === "string" && h && !/^([a-z]+:|\/|#)/i.test(h)) ? "/" + h : h; }
  function item(iconName, label, href, key) {
    var a = el("a", "hb-item"); a.href = abs(href); a.setAttribute("aria-label", label);
    if (key) { a.setAttribute("data-key", key); a.setAttribute("data-nav", key); REG[key] = [iconName, label, href, key]; }
    var i = el("span", "hb-ic"); i.appendChild(icon(iconName)); a.appendChild(i);
    a.appendChild(el("span", "hb-lb", label));
    var sc = key && SC_HINT[key];
    if (sc) a.setAttribute("aria-keyshortcuts", sc);   /* no native title: the expanded rail already shows the label, and the OS tooltip overlapped the next row + pin star */
    if (key && COUNT_KEYS[key]) { var c = el("span", "hb-cnt"); c.hidden = true; c.setAttribute("aria-hidden", "true"); a.appendChild(c); }
    var target = href.toLowerCase().split("?")[0].replace(/^\//, "");
    if (target === page || (target === "quotes.html" && /^(event|flow|ops|closure|settlement|proposal|runsheet|budget|logistics|plan|design|client)\.html$/.test(page))) { a.classList.add("on"); a.setAttribute("aria-current", "page"); }
    return a;
  }
  var REG = {};   /* rail items by key, for the Pinned group */
  var GATE_AREA = { monitor: "staff" };   /* R181: nav keys that are pages, not areas - gate them on the area they read */
  var ALWAYS_NAV = { dashboard: 1, chat: 1 };   /* crew-1020: team chat is open to every signed-in member (no area gate) */
  var SC_HINT = { dashboard: "G D", quotes: "G Q", leads: "G L", calendar: "G C", chat: "G M", business: "G B" };
  var COUNT_KEYS = { leads: 1, quotes: 1, chat: 1, approvals: 1 };
  /* R253: Approvals is for the roles that check finished work (+ a supervisor, for their own departments) and needs the Staff area */
  var APPR_ROLES = { admin: 1, manager: 1, planner: 1, quality: 1, supervisor: 1 };
  function myRole() { try { var A = window.BPStore && BPStore.auth; return Promise.resolve(A && A.role ? A.role() : "").catch(function () { return ""; }); } catch (e) { return Promise.resolve(""); } }
  function approvalsOk() { var B = window.BPStore; if (!(B && B.ops && B.ops.approvals)) return Promise.resolve(false); return Promise.all([can("staff"), myRole()]).then(function (v) { return v[0] && APPR_ROLES[v[1]] === 1; }); }
  function group(title) {
    var g = el("div", "hb-group"); g.appendChild(el("div", "hb-head", title)); return g;
  }

  function startQuote() {
    if (page === "dashboard.html") { safe(dashCreate); return; }
    location.href = "/dashboard.html#hb-new";
  }

  /* move a widget into a slot as soon as it exists (auth-ui / bell / theme build theirs after load) */
  /* no deadline: one MutationObserver for the page's lifetime re-adopts widgets whenever a page re-renders #account
   * (auth-ui builds a fresh search trigger / recent / avatar menu inside the hidden #account). `dedupe` removes the stale copy. */
  var ADOPT = [], adoptQueued = false;
  function adoptRun() {
    adoptQueued = false;
    ADOPT.forEach(function (a) {
      var node = null; try { node = a.find(); } catch (e) {}
      if (!node || node.parentNode === a.slot || node.contains(a.slot)) return;
      try {
        if (a.dedupe) Array.prototype.slice.call(a.slot.querySelectorAll(a.dedupe)).forEach(function (o) { if (o !== node && o.parentNode === a.slot) a.slot.removeChild(o); });
        a.slot.appendChild(node); if (a.keep) a.keep(node);
      } catch (e) {}
    });
  }
  function adoptSoon() { if (adoptQueued) return; adoptQueued = true; setTimeout(adoptRun, 30); }
  function adopt(find, slot, keep, dedupe) {
    ADOPT.push({ find: find, slot: slot, keep: keep, dedupe: dedupe });
    adoptSoon();
    if (!adopt.mo && window.MutationObserver && document.body) {
      adopt.mo = new MutationObserver(function (muts) {
        for (var i = 0; i < muts.length; i++) if (muts[i].addedNodes && muts[i].addedNodes.length) { adoptSoon(); return; }
      });
      adopt.mo.observe(document.body, { childList: true, subtree: true });
    }
  }

  /* ---- guided tour: page steps when tour.js has them, else a generic tour of the shell ---- */
  /* on-screen reading order: the sidebar top to bottom, then the top bar left to right */
  var SHELL_TOUR = [
    { sel: "[data-tour='pin']", side: "right", title: "Keep it open", desc: "Pin the sidebar to keep the labels visible, or leave it slim (tucked away) and hover to expand." },
    { sel: "#hbRail .hb-group:not(.hb-fav)", side: "right", title: "Your workspace", desc: "Every area of Helm lives in this sidebar: Workspace for daily work, Manage and Admin below it. Scroll the list if it is taller than your screen. Press H (when you are not typing) to jump home to the dashboard." },
    { sel: ".hb-recent .htr-btn", side: "right", title: "Recently viewed", desc: "Jump back to the pages and events you opened last." },
    { sel: "[data-tour='theme']", side: "right", title: "Look and feel", desc: window.HELM_DARK_MODE === true ? "Switch dark mode and pick a colour theme." : "Pick a colour theme: Emerald, Cobalt, Graphite or Studio." },
    { sel: "[data-tour='account']", side: "right", title: "Your account", desc: (window.helmManualFor && window.helmManualFor()) ? "Your profile, account settings (password and two-step verification), the user manual and sign out." : "Your profile, account settings (password and two-step verification) and sign out." },
    { sel: "[data-tour='search']", title: "Search anything", desc: "Find quotes, leads, clients and pages from one box. Press / or Ctrl+K." },
    /* R154e (0351): the "?" menu holds the Suggestion box */
    { sel: "[data-tour='tour-top']", title: "Help and ideas", desc: "Tour this page, keyboard shortcuts, and Suggest an idea: send an idea or a problem to the Helm team. Their reply shows under My suggestions." },
    /* r20 coord (b): role-aware (tour.js resolves need / uses through BPStore.auth); null alt = this admin wording */
    { sel: "[data-tour='bell']", uses: "finance", alt: function (can) { return can("finance") ? null : { desc: "Approvals, reminders and mentions arrive here." }; }, title: "Notifications", desc: "Approvals, payments and mentions arrive here." },
    /* R321: studio admins only (the button is not drawn for anyone else, so the step is skipped for them); it sits just before "New quote" */
    { sel: "[data-tour='invite']", title: "Invite people", desc: "Invite your team from any page: they get an e-mail with a join link and pick their own password." },
    { sel: "[data-tour='new']", need: ["create", "edit:quotes"], title: "Create", desc: "Start a new quote, lead or event from any page." }
  ];
  /* R46 "Tour this page": this page's tour from page-tours.js (the section on screen for Settings); the generic
   * shell tour only when the page has none or none of it is on screen for this role. tour.js loads page-tours.js itself. */
  function startTour() {
    var hb = document.getElementById("helpBtn");
    if (hb && !hb.closest("#hbRail")) { hb.click(); return; }   /* the page's own tour (dashboard) */
    function go() {
      var T = window.HelmTour; if (!T || typeof T.start !== "function") return;
      var shell = SHELL_TOUR.filter(function (st) { return !/hb-recent/.test(st.sel) || document.querySelector(".hb-recent .htr-btn"); });
      if (typeof T.startPage === "function") T.startPage(shell, "helm_tour_shell");
      else if (T.hasSteps) T.start(); else T.start(shell, "helm_tour_shell");
    }
    if (window.HelmTour) { go(); return; }
    var sc = document.createElement("script"); sc.src = "/tour.js?v=" + (window.HELM_SHELL_V || "1"); sc.onload = go; document.head.appendChild(sc);
  }

  function build() {
    if (document.getElementById("hbRail")) return;
    var root = document.documentElement, body = document.body;
    /* labels-by-default: a brand-new user (no tour seen, no shell prefs yet) starts with the rail pinned open; existing users keep
       their stored choice (unset = slim). Unpinning stores "0" so the choice sticks. */
    if (ls(PIN) === null) safe(function () {
      var fresh = true; for (var i = 0; i < localStorage.length; i++) { var k = localStorage.key(i) || ""; if (k.indexOf("helm_tour") === 0 || k.indexOf("helm.shellb.") === 0) { fresh = false; break; } }
      if (fresh) ls(PIN, "1");
    });
    if (ls(PIN) === "1") root.classList.add("hb-pinned");

    /* ---------- rail ---------- */
    var rail = el("nav", "hb-rail"); rail.id = "hbRail"; rail.setAttribute("aria-label", "App navigation"); rail.setAttribute("data-tour", "nav");
    var top = el("div", "hb-top");
    var brand = el("a", "hb-brand"); brand.href = "/dashboard.html"; brand.setAttribute("aria-label", "Helm home");
    var logo = el("span", "hb-logo"); logo.setAttribute("aria-hidden", "true");
    /* Helm logo = brand-kit shape (compass-H + ELM), recoloured per theme: classes hl-ink / hl-acc / hl-ring read
       --hl-ink / --hl-acc / --hl-ring from shell-b.css, so a theme switch recolours it live. Collapsed rail = symbol only.
       Geometry = the R295 logo (docs/brand-2026-12/Helm_2.svg, Dec 2026); built with createElementNS (CSP-safe). */
    var HL = {"ring": ["M331.07,978.02c-17.04-2.98-33.69-7.89-49.68-14.65c-21.41-9.06-41.25-21.25-58.96-36.24l-5-4.24l-16,16.56l5.69,4.83c36.88,31.33,81.29,51.21,128.93,57.79L331.07,978.02zM520.6,926.5l-4.98,4.02c-16.61,13.42-35.07,24.47-54.86,32.85c-16.36,6.92-33.44,11.91-50.89,14.86l-4.63,23.95c45.97-6.2,89.27-24.91,125.45-54.3l5.92-4.81L520.6,926.5zM193.09,897.42c-7.06-8.57-13.47-17.61-19.2-27.08c-5.74-9.47-10.8-19.36-15.13-29.6c-6.48-15.33-11.26-31.28-14.26-47.59l-24.28-6c6.6,46.25,25.8,89.56,55.8,125.69l4.99,6.01l16.05-16.61L193.09,897.42zM184.93,578.96l-5.01,5.75c-32.37,37.17-52.91,82.12-59.74,130.54l24.25-5.86c2.99-16.45,7.79-32.54,14.33-48.01c9.41-22.23,22.19-42.76,38-61l4.19-4.84L184.93,578.96zM211.74,554.01l-5.93,4.8l16,16.59l4.99-4.01c16.56-13.34,34.93-24.32,54.6-32.64c16.54-7,33.84-12.02,51.55-14.96l4.96-23.97C291.66,505.86,248.17,524.52,211.74,554.01zM525.98,550.5c-34.04-26.32-74.17-43.5-116.51-49.94l4.66,24.11c15.96,3.01,31.6,7.73,46.63,14.08c18.05,7.64,35,17.51,50.39,29.35l4.96,3.81l16.05-16.63L525.98,550.5z", "M162.9,528.79l35.21,36.46c-2.2,2.03-4.37,4.11-6.5,6.22l-35.18-36.42L162.9,528.79z", "M578.13,958.7l-6.48,6.25l-27.55-28.52c2.19-2.06,4.34-4.15,6.45-6.28L578.13,958.7z", "M193.41,933.36l-30.51,31.59l-6.47-6.25l30.65-31.74C189.14,929.13,191.25,931.26,193.41,933.36z", "M578.13,535.05l-32.19,33.33c-2.16-2.09-4.37-4.13-6.61-6.13l32.32-33.46L578.13,535.05z"], "h": ["M291.48,576.66v130.58l-84.59,21.3V646.9c0-38.79,31.45-70.24,70.24-70.24H291.48z", "M206.89,773.62l84.59,21.3v36.18c0,46.72-37.87,84.59-84.59,84.59h0V773.62z", "M535.26,578.23v267.94c0,39.26-31.83,71.09-71.09,71.09h-13.49V784.97H343.9c0-38.61,31.3-69.91,69.9-69.91h36.88v-52.57c0-46.54,37.72-84.26,84.26-84.26H535.26z", "M535.26,719v127.17c0,39.26-31.83,71.09-71.09,71.09h-13.49V784.97C450.68,784.97,516.26,781.45,535.26,719z"], "pts": ["M429.67,694.74l-55.84-269.77L318,694.74l12.81,2.6l43.02-213.16l41.1,198.56L429.67,694.74z", "M373.83,694.74 L373.83,424.97 L429.66,694.74Z", "M327.9,751.08 L58.13,751.08 L327.9,813.99Z", "M291.48,794.92l-84.59-21.3l-89.54-22.54l89.54-22.54l84.59-21.3l39.33-9.9l-10.83-12.18l-28.5,7.18l-84.59,21.29L58.14,751.08l269.77,62.91v-9.93l-12-2.99L291.48,794.92z", "M427.61,805.26 L412.87,817.26 L371.77,1015.82 L327.97,804.08 L327.9,804.08 L327.9,804.06 L315.9,801.07 L117.34,751.08 L58.13,751.08 L318.28,816.57 L371.77,1075.03Z", "M371.77,805.26 L371.77,1075.03 L427.61,805.26Z"], "elm": ["M652.54,846.83h193.11c0,19.45-7.88,37.06-20.63,49.8c-12.75,12.75-30.35,20.63-49.8,20.63H641.54c-40.64,0-73.58-32.94-73.58-73.58v-200.9c0-35.65,28.9-64.55,64.54-64.55h213.15c0,19.45-7.88,37.06-20.63,49.8c-12.75,12.75-30.35,20.63-49.8,20.63H652.54v63.87h94.39c24.66,0,44.66,19.99,44.66,44.66v25.77H652.54V846.83z", "M845.65,578.23c0,19.45-7.88,37.06-20.63,49.8c-12.75,12.75-30.35,20.63-49.8,20.63H652.54c-59.39-0.5-84.58,46.08-84.58,46.08v-51.96c0-35.65,28.9-64.55,64.54-64.55H845.65z", "M1097,917.26H940.89c-37.49,0-67.87-30.39-67.87-67.87V578.23c23.35,0,44.5,9.47,59.81,24.77c15.3,15.31,24.77,36.45,24.77,59.81v184.02h68.97C1065.46,846.83,1097,878.36,1097,917.26z", "M1097,917.26H940.89c-37.49,0-67.87-30.39-67.87-67.87v-73.31c31.71,68.51,84.58,70.75,84.58,70.75h68.97C1065.46,846.83,1097,878.36,1097,917.26z", "M1441.87,580.9v338.81c0,0.08-0.07,0.15-0.16,0.15c-43.44,0-78.64-35.22-78.64-78.63v-0.24l0.45-149.39l-26.28,28.42l-61.37,66.34l-89.47-94.76v228.26c-21.83,0-41.58-8.84-55.88-23.15c-14.31-14.3-23.15-34.05-23.15-55.88V638.75c0-31.95,25.9-57.85,57.85-57.85c6.71,0,13.26,1.4,19.28,4.02c6.02,2.63,11.51,6.48,16.07,11.39l75.3,81.01l87.65-96.42H1441.87z", "M1441.87,580.9v338.81c0,0.08-0.07,0.15-0.16,0.15c-43.44,0-78.64-35.22-78.64-78.63v-0.24l0.45-149.39c13.39-13.7,28.1-30.58,42.61-50.92C1421.44,619.24,1433.06,598.79,1441.87,580.9z"]};
    function hlSvg(vb, cls) { var SN = "http://www.w3.org/2000/svg", sv = document.createElementNS(SN, "svg");
      sv.setAttribute("class", cls); sv.setAttribute("viewBox", vb); sv.setAttribute("focusable", "false"); sv.setAttribute("aria-hidden", "true");
      sv.mk = function (n, a, p) { var e = document.createElementNS(SN, n); for (var k in a) e.setAttribute(k, a[k]); (p || sv).appendChild(e); return e; }; return sv; }
    var sym = hlSvg("24 413 603 674", "hl-logo hb-sym"), mk = sym.mk;
    /* R295: the ring is a filled shape in the new logo; it is drawn as a mask over one wide stroke so .hl-ring { stroke } keeps colouring it */
    var msk = mk("mask", { id: "hlm-gap-rail", maskUnits: "userSpaceOnUse", x: 46, y: 413, width: 560, height: 674 });
    var mg = mk("g", { fill: "#fff" }, msk); HL.ring.forEach(function (d) { mk("path", { d: d }, mg); });
    mk("path", { "class": "hl-ring", d: "M46 750H606", fill: "none", stroke: "currentColor", "stroke-width": 674, mask: "url(#hlm-gap-rail)" });
    var hg = mk("g", { "class": "hl-ink", fill: "currentColor" }); HL.h.forEach(function (d) { mk("path", { d: d }, hg); });
    var pg = mk("g", { "class": "hl-acc", fill: "currentColor", stroke: "currentColor", "stroke-width": 0 }); HL.pts.forEach(function (d) { mk("path", { d: d }, pg); });
    logo.appendChild(sym);
    var elm = el("span", "hb-lb hb-name"); elm.setAttribute("aria-hidden", "true");
    var es = hlSvg("556 413 898 674", "hl-logo hb-elm"), eg = es.mk("g", { "class": "hl-ink", fill: "currentColor" }); HL.elm.forEach(function (d) { es.mk("path", { d: d }, eg); });
    elm.appendChild(es);
    brand.appendChild(logo); brand.appendChild(elm);
    var pin = el("button", "hb-pin"); pin.type = "button"; pin.setAttribute("data-tour", "pin"); pin.appendChild(icon("pin"));
    function syncPin() { var p = root.classList.contains("hb-pinned"); pin.setAttribute("aria-pressed", p ? "true" : "false"); pin.title = p ? "Unpin sidebar" : "Keep sidebar open"; pin.setAttribute("aria-label", pin.title); }
    pin.addEventListener("click", function () { root.classList.toggle("hb-pinned"); ls(PIN, root.classList.contains("hb-pinned") ? "1" : "0"); syncPin(); });
    syncPin();
    top.appendChild(brand); top.appendChild(pin); rail.appendChild(top);
    var studio = studioRow(); rail.appendChild(studio);   /* r19-studio-name: which studio you are in, under the Helm logo */
    safe(function () { studioFill(studio); });

    var scroll = el("div", "hb-scroll");
    var work = group("Workspace");
    [["dashboard", "Dashboard", "dashboard.html", "dashboard"], ["quotes", "Quotes", "quotes.html", "quotes"], ["leads", "Leads", "leads.html", "leads"],
     ["calendar", "Calendar", "calendar.html", "calendar"], ["insights", "Event day", "monitor.html", "monitor"], ["approve", "Approvals", "approvals.html", "approvals"], ["chat", "Chat", "chat.html", "chat"]].forEach(function (x) { var it = item(x[0], x[1], x[2], x[3]); if (!ALWAYS_NAV[x[0]]) it.hidden = true; work.appendChild(it); });   /* crew-1020: gated items start hidden (no Quotes/Leads flash) */
    var manage = group("Manage"); manage.hidden = true; manage.setAttribute("data-tour", "nav-manage");
    var admin = group("Admin"); admin.hidden = true; admin.setAttribute("data-tour", "nav-admin");
    var favs = group("Pinned"); favs.classList.add("hb-fav"); favs.hidden = true; favs.id = "hbFavs";
    scroll.appendChild(favs);
    scroll.appendChild(work); scroll.appendChild(manage); scroll.appendChild(admin);
    rail.appendChild(scroll);

    var bottom = el("div", "hb-bottom");
    // theme toggle: move the app's own toggle in, give it a label + line icon that follow the theme
    var themeSlot = el("div", "hb-slot hb-theme"); themeSlot.setAttribute("data-tour", "theme");
    var DARK_ON = window.HELM_DARK_MODE === true;   /* dark mode off (Oct 2026): no light/dark toggle in the rail, only the colour theme picker */
    if (DARK_ON) adopt(function () { return document.getElementById("bpThemeToggle"); }, themeSlot, function (b) {
      if (b.dataset.hbDone) return; b.dataset.hbDone = "1"; b.classList.add("hb-item");
      var paint = function () {
        var dark = root.getAttribute("data-theme") === "dark";
        while (b.firstChild) b.removeChild(b.firstChild);
        var i = el("span", "hb-ic"); i.appendChild(icon(dark ? "sun" : "moon")); b.appendChild(i);
        b.appendChild(el("span", "hb-lb", dark ? "Light mode" : "Dark mode"));
      };
      paint();
      new MutationObserver(paint).observe(root, { attributes: true, attributeFilter: ["data-theme"] });
    });
    var acctSlot = el("div", "hb-slot hb-acct"); acctSlot.setAttribute("data-tour", "account");
    var who = el("div", "hb-who hb-lb");
    var whoName = el("b", null, ""), whoRole = el("small", null, "");
    who.appendChild(whoName); who.appendChild(whoRole);
    adopt(function () { return document.querySelector("#account .hau-mw"); }, acctSlot, function (w) {
      acctSlot.appendChild(who); safe(function () { fillWho(whoName, whoRole); });
      safe(function () { acctMenuOut(w); });   /* r20 Safari: the menu lives on <body>, never inside the clipping rail */
    }, ".hau-mw");
    safe(function () { acctNameOpens(who, acctSlot); });
    /* FLAG (Oct 2026): "Recently viewed" in the rail is OFF until it is flicker-free (late adoption after auth moved the
     * footer, popover re-anchoring). Code kept; turn on with window.HELM_FLAGS = { recentViewed: true } before shell-b.js. */
    var RECENT_ON = !!(window.HELM_FLAGS && window.HELM_FLAGS.recentViewed === true);
    if (!RECENT_ON) root.classList.add("hb-no-recent");
    var recentSlot = el("div", "hb-slot hb-recent");
    if (RECENT_ON) adopt(function () { return document.querySelector("#account .htr-w") || document.querySelector(".htr-w:not(.hb-recent .htr-w)"); }, recentSlot, function (w) {
      var b = w.querySelector(".htr-btn"); if (!b || b.dataset.hbDone) return; b.dataset.hbDone = "1"; b.classList.add("hb-item");
      while (b.firstChild) b.removeChild(b.firstChild);
      var i = el("span", "hb-ic"); i.appendChild(icon("history")); b.appendChild(i); b.appendChild(el("span", "hb-lb", "Recently viewed")); b.title = "Recently viewed pages"; b.setAttribute("aria-label", "Recently viewed pages");
    }, ".htr-w");
    var tourSlot = el("div", "hb-slot hb-tour"); tourSlot.setAttribute("data-tour", "tour");
    /* v86: the rail owns ONE tour button from the first paint (no late adoption = no footer jump). It works on every app page:
     * a page's own #helpBtn (e.g. the dashboard's custom tour) wins; else tour.js steps for this page; else a generic shell tour.
     * tour.js is loaded on demand when the page does not include it. */
    var tourBtn = el("button", "hb-item hb-tourbtn"); tourBtn.type = "button";
    var ti = el("span", "hb-ic"); ti.appendChild(icon("help")); tourBtn.appendChild(ti); tourBtn.appendChild(el("span", "hb-lb", "Tour this page"));
    tourBtn.title = "Tour this page: a quick walk through what is on it"; tourBtn.setAttribute("aria-label", "Tour this page");
    tourBtn.addEventListener("click", function () { safe(startTour); });
    tourSlot.appendChild(tourBtn);
    /* accent theme picker: swatch button beside the dark-mode toggle, popover floats beside the rail */
    safe(function () {
      var TH = [["emerald", "Emerald", "#047857"], ["cobalt", "Cobalt", "#2450f0"], ["graphite", "Graphite", "#000000"], ["studio", "Studio", "#5B2A86"]];
      var cur = function () { return root.getAttribute("data-hb-theme") || "emerald"; };
      var sw;
      if (DARK_ON) { sw = el("button", "hb-swbtn"); sw.appendChild(el("span", "hb-swdot")); }
      else {   /* no dark toggle beside it: the picker is a full rail item ("Theme") so the footer row is never empty */
        sw = el("button", "hb-item hb-switem"); sw.id = "hbThemePick"; var si = el("span", "hb-ic"); si.appendChild(el("span", "hb-swdot")); sw.appendChild(si);
        sw.appendChild(el("span", "hb-lb", "Colour theme"));
      }
      sw.type = "button"; sw.title = "Colour theme"; sw.setAttribute("aria-label", "Colour theme");
      sw.setAttribute("aria-haspopup", "true"); sw.setAttribute("aria-expanded", "false");
      var pop = el("div", "hb-swpop"); pop.hidden = true; pop.setAttribute("role", "group"); pop.setAttribute("aria-label", "Colour theme");
      pop.appendChild(el("div", "hb-swhd", "Theme"));
      var opts = [];
      TH.forEach(function (t) {
        var o = el("button", "hb-swopt"); o.type = "button"; o.setAttribute("data-t", t[0]);
        var d = el("span", "hb-swchip"); d.style.background = t[2]; o.appendChild(d); o.appendChild(el("span", null, t[1]));
        o.addEventListener("click", function () {
          root.setAttribute("data-hb-theme", t[0]);
          try { localStorage.setItem("helm.shellb.theme", t[0]); } catch (e) {}
          mark(); close(); sw.focus();
        });
        opts.push(o); pop.appendChild(o);
      });
      function mark() { opts.forEach(function (o) { o.setAttribute("aria-pressed", o.getAttribute("data-t") === cur() ? "true" : "false"); }); }
      function close() { pop.hidden = true; sw.setAttribute("aria-expanded", "false"); root.classList.remove("hb-sw-open"); }
      sw.addEventListener("click", function (e) { e.stopPropagation(); var open = pop.hidden; mark(); pop.hidden = !open; sw.setAttribute("aria-expanded", open ? "true" : "false"); root.classList.toggle("hb-sw-open", open); if (open) { var on = pop.querySelector('[aria-pressed="true"]'); if (on) on.focus(); } });
      document.addEventListener("click", function (e) { if (!pop.hidden && !pop.contains(e.target)) close(); });
      document.addEventListener("keydown", function (e) { if (e.key === "Escape" && !pop.hidden) { close(); sw.focus(); } });
      themeSlot.appendChild(sw); document.body.appendChild(pop);
    });
    if (RECENT_ON) bottom.appendChild(recentSlot); bottom.appendChild(tourSlot); bottom.appendChild(themeSlot); bottom.appendChild(acctSlot);
    rail.appendChild(bottom);
    /* v86: short windows (< 1100px tall): Recently viewed + Tour move from the pinned footer to the END of the scrolling nav,
     * so the footer is only theme + account and Admin (Reports, Audit log, Studio setup) is never squeezed out of view.
     * A fade at the scroll edges shows there is more to scroll; the active item is scrolled into view. */
    /* r19 L4: its own name - build() later declares `var tools` for the header's tool row, and with one hoisted `var` the
     * first window resize moved the tour button into the header (and a tall window then HID the header's search/bell/New). */
    var ftools = el("div", "hb-group hb-ftools"); scroll.appendChild(ftools);
    function placeTools() {
      var short = window.innerHeight < 1100 && window.innerWidth >= 820;
      var host = short ? ftools : bottom;
      if (tourSlot.parentNode !== host) { if (RECENT_ON) host.insertBefore(recentSlot, short ? null : themeSlot); host.insertBefore(tourSlot, short ? null : themeSlot); }
      ftools.hidden = !short;
      edges();
    }
    function edges() {
      var t = scroll.scrollTop > 2, b = scroll.scrollTop + scroll.clientHeight < scroll.scrollHeight - 2;
      if (scroll.classList.contains("hb-more-t") !== t) scroll.classList.toggle("hb-more-t", t);
      if (scroll.classList.contains("hb-more-b") !== b) scroll.classList.toggle("hb-more-b", b);
    }
    var userNav = false;   /* keep the active page in view while items arrive, until the user scrolls/clicks the rail */
    ["wheel", "pointerdown", "touchstart", "keydown"].forEach(function (t) { rail.addEventListener(t, function () { userNav = true; }, { passive: true }); });
    scroll.addEventListener("scroll", edges, { passive: true });
    window.addEventListener("resize", placeTools);
    /* R331 S5: edges() toggles classes on the observed box; done inside the observer callback Safari reported
       "ResizeObserver loop completed with undelivered notifications" - run it on the next frame instead */
    if (window.ResizeObserver) { var edgesQ = 0; new ResizeObserver(function () { if (edgesQ) return; edgesQ = (window.requestAnimationFrame || setTimeout)(function () { edgesQ = 0; edges(); }); }).observe(scroll); }
    if (window.MutationObserver) new MutationObserver(function () { edges(); var on = scroll.querySelector(".hb-item.on"); if (on && !userNav && on.offsetParent && scroll.clientHeight) { var r = on.getBoundingClientRect(), s = scroll.getBoundingClientRect(); if (r.bottom > s.bottom) scroll.scrollTop += r.bottom - s.bottom + 12; else if (r.top < s.top) scroll.scrollTop += r.top - s.top - 12; } })
      .observe(scroll, { childList: true, subtree: true, attributes: true, attributeFilter: ["hidden"] });
    placeTools();
    var skip = document.querySelector("body > .skip-link, body > a[href='#main']:first-child");   /* skip link stays first in tab order */
    body.insertBefore(rail, skip ? skip.nextSibling : body.firstChild);
    /* <base href="/"> pages: keep in-page skip links on this page instead of jumping to the site root */
    document.addEventListener("click", function (e) { var a = e.target.closest && e.target.closest("a[href^='#']"); if (!a || a.getAttribute("href").length < 2) return; var t = document.getElementById(a.getAttribute("href").slice(1)); if (!t) return; e.preventDefault(); if (!t.hasAttribute("tabindex")) t.setAttribute("tabindex", "-1"); t.focus(); t.scrollIntoView(); });
    var scrim = el("div", "hb-scrim"); scrim.addEventListener("click", function () { drawer(root, false); }); body.appendChild(scrim);
    /* tour.js ignores Escape while any [aria-modal] exists - and the bell panel always does (just not visible): close the tour here */
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape") return;
      safe(function () { var sk = document.querySelector(".htour .skip"); if (!sk || !sk.offsetParent || document.querySelector(".hss-ov, .bpui-overlay")) return;
        var other = Array.prototype.some.call(document.querySelectorAll("[aria-modal='true']"), function (m) { return m.offsetParent && !m.closest(".htour"); });
        if (!other) sk.click(); });
    });
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && root.classList.contains("hb-drawer")) drawer(root, false); });

    /* ---------- top bar ---------- */
    var header = document.querySelector("body > header") || document.querySelector("header");
    if (header && !header.querySelector(".hb-tools")) {
      header.classList.add("hb-header");
      // older pages put the brand in <h1> and the page name in <small>: the bar shows the page name
      safe(function () {
        var h = header.querySelector("h1"), sm = header.querySelector("h1 + small");
        if (h && page === "dashboard.html") { h.textContent = "Dashboard"; return; }
        if (h && sm && /^\s*helm(\s+events)?\s*$/i.test(h.textContent) && sm.textContent.trim()) {
          var full = sm.textContent.trim(), short = String(sm.getAttribute("data-short") || "").trim();
          if (!short || short === full) h.textContent = full;
          else {   /* la-1018: a short name for phones ("Leads" instead of a clipped "Leads & …"); the full one stays for screen readers */
            h.textContent = ""; h.title = full;
            var lf = el("span", "hb-tl", full), ls = el("span", "hb-ts", short); ls.setAttribute("aria-hidden", "true");
            h.appendChild(lf); h.appendChild(ls);
          }
        }
      });
      safe(function () { navTrim(header); });
      safe(function () { studioCaption(header); });   /* r19-studio-name: phones show the studio under the page title */
      if (header.parentNode !== body) body.insertBefore(header, rail.nextSibling);
      safe(function () { var tr = document.getElementById("helmTrail"); if (tr) tr.classList.add("hb-trail"); });   // full-width bar, not inside the page column
      safe(trailWatch);   /* r22: hide breadcrumb rows that only repeat the page title */
      var burger = el("button", "hb-burger hb-ibtn"); burger.type = "button"; burger.setAttribute("aria-label", "Open menu"); burger.appendChild(icon("menu"));
      burger.addEventListener("click", function (e) { e.stopPropagation(); drawer(root, !root.classList.contains("hb-drawer"), burger); });
      header.insertBefore(burger, header.firstChild);
      var tools = el("div", "hb-tools");
      var searchSlot = el("div", "hb-tslot hb-search"); searchSlot.setAttribute("data-tour", "search");
      var chat = el("a", "hb-ibtn hb-chat"); chat.href = "/chat.html"; chat.title = "Chat"; chat.setAttribute("aria-label", "Chat"); chat.setAttribute("data-tour", "chat"); chat.appendChild(icon("chat"));
      if (page === "chat.html") { chat.classList.add("on"); body.classList.add("hb-chatpage"); }
      var bellSlot = el("div", "hb-tslot hb-bell"); bellSlot.setAttribute("data-tour", "bell");
      var chatBadge = el("span", "hb-badge"); chatBadge.hidden = true; chatBadge.setAttribute("aria-hidden", "true"); chat.appendChild(chatBadge);
      var split = el("div", "hb-split"); split.hidden = true; split.setAttribute("data-tour", "new");
      var nq = el("button", "hb-new"); nq.type = "button"; nq.setAttribute("aria-label", "New quote");
      nq.appendChild(icon("plus")); nq.appendChild(el("span", null, "New quote"));
      nq.addEventListener("click", startQuote);
      split.appendChild(nq);
      tools.appendChild(searchSlot); tools.appendChild(chat); tools.appendChild(bellSlot); tools.appendChild(split);
      /* r20 (owner QA): the tour is easy to find - a "?" button in the top bar beside the bell (the sidebar's
       * tour item sits at the foot of the rail and needed scrolling at 1440 x 900).
       * R46: the "?" is the shared help menu - "Tour this page" (same start as the rail button) and "Keyboard shortcuts". */
      var tourTop = el("button", "hb-ibtn hb-ttour"); tourTop.type = "button"; tourTop.title = "Help: tour this page, keyboard shortcuts";
      tourTop.setAttribute("aria-label", "Help"); tourTop.setAttribute("data-tour", "tour-top"); tourTop.appendChild(icon("help"));
      var helpWrap = el("div", "hb-hwrap"); helpWrap.appendChild(tourTop);
      safe(function () { helpMenu(helpWrap, tourTop); });
      tools.insertBefore(helpWrap, bellSlot);
      header.appendChild(tools);
      adopt(function () { return document.getElementById("helm-topbar-search"); }, searchSlot);
      (function hint(n) {   /* subtle "jump to" hint + ⌘K chip in the header search field */
        var tl = document.querySelector(".hb-search .hss-tl"), tr = document.querySelector(".hb-search .hss-trig");
        if (!tl || !tr) { if (n < 40) setTimeout(function () { hint(n + 1); }, 150); return; }
        tl.textContent = "Search or jump to…"; tr.classList.add("hb-hint");
        var kb = tr.querySelector(".hss-kbd"); if (kb) kb.textContent = MAC ? "⌘K" : "Ctrl K";
      })(0);
      if (!document.getElementById("bell") && !document.getElementById("bpBellBtn")) safe(function () { autoBell(bellSlot); });
      adopt(function () { return document.getElementById("bell"); }, bellSlot);
      var ms = el("button", "hb-ibtn hb-msearch"); ms.type = "button"; ms.setAttribute("aria-label", "Search"); ms.title = "Search"; ms.setAttribute("data-tour", "search-m"); ms.appendChild(icon("search"));
      ms.addEventListener("click", function () { safe(openSearch); });
      tools.insertBefore(ms, chat);
      safe(function () { quickCreate(split, nq); });
      safe(function () { inviteTop(tools, split); });   /* R321: person-plus "Invite" for studio admins */
      safe(function () { chatUnread(chat, chatBadge); });
    }
    safe(function () { bottomBar(root, body); });
    safe(function () { watchPopovers(root); });
    safe(function () { favsInit(favs, [work]); });
    /* data-nav-ready: the role-gated Manage / Admin items are in (the dashboard's first-run tour waits for it) */
    fillMore(manage, admin, function () { safe(function () { favsInit(favs, [manage, admin]); }); rail.setAttribute("data-nav-ready", "1"); });
    safe(railCounts);
    safe(shortcuts);
    if (location.hash === "#hb-new") {
      safe(function () { history.replaceState(null, "", location.pathname + location.search); });
      if (page === "dashboard.html") safe(dashCreate);
      else {
        var tries = 0, t = setInterval(function () {
          try {
            var b = document.getElementById("newBtn");   /* .click() works without layout: no offsetParent check */
            if (b && !b.hidden) { clearInterval(t); b.click(); }
            else if (++tries > 60) clearInterval(t);
          } catch (e) { clearInterval(t); }
        }, 250);
      }
    }
    safe(function () { gateWork(work); });
    safe(adminExtras.bind(null, admin));
    safe(gateOldNav);
  }

  /* R326 (ROLES-05): the older pages still carry a small header nav (<nav class="nav">: Home | Quotes | Builder | Settings).
   * Its links follow the SAME access check as the left menu (BPStore.auth.canView), so crew never sees a Settings or
   * Quotes link that ends on "Your role can't open ...". Home + Chat are open to everyone (as in the menu); a link to a
   * page with no known area is left alone. A link is only hidden once the check says no - never on a slow or failed load. */
  /* "a|b" = either area opens the page (the floor builder opens with Quotes OR Layouts, as its own page gate) */
  var OLD_NAV_AREA = { "quotes.html": "quotes", "builder.html": "quotes|layouts", "builder": "quotes|layouts", "control.html": "controls",
    "onboarding.html": "controls", "integrations.html": "controls", "calendar.html": "calendar", "insights.html": "insights",
    "inventory.html": "inventory", "vendors.html": "vendors", "staff.html": "staff", "leads.html": "leads", "design.html": "design" };
  function oldNavArea(href) {
    var p = String(href || "").split("#")[0].split("?")[0].replace(/^\/+/, "").replace(/^.*\//, "").toLowerCase();
    return Object.prototype.hasOwnProperty.call(OLD_NAV_AREA, p) ? OLD_NAV_AREA[p] : null;
  }
  function gateOldNav() {
    var links = Array.prototype.slice.call(document.querySelectorAll("nav.nav a[href]")).filter(function (a) { return !(a.closest && a.closest("#hbRail")); });
    if (!links.length) return;
    waitAuth(function () {
      links.forEach(function (a) {
        var area = oldNavArea(a.getAttribute("href")); if (!area) return;
        navCan(area).then(function (ok) { if (ok === false) { a.hidden = true; a.style.setProperty("display", "none"); } });
      });
    });
  }
  /* R326 review: true / false only when the access check really answered; null = it could not tell (BPStore.auth missing, the
     check failed or threw) - the link then stays. "a|b": true when any area says yes, false only when every one says no */
  function navCan(area) {
    var a = window.BPStore && BPStore.auth;
    if (!a || typeof a.canView !== "function") return Promise.resolve(null);
    var one = function (x) {
      try { return Promise.resolve(a.canView(x)).then(function (v) { return v === true ? true : v === false ? false : !!v; }, function () { return null; }); }
      catch (e) { return Promise.resolve(null); }
    };
    return Promise.all(String(area).split("|").map(one)).then(function (r) {
      if (r.indexOf(true) >= 0) return true;
      return r.length && r.every(function (v) { return v === false; }) ? false : null;
    });
  }

  function waitAuth(cb) {
    var n = 0; (function poll() {
      if (window.BPStore && BPStore.auth && typeof BPStore.auth.areas === "function") return safe(cb);
      if (++n < 200) setTimeout(poll, 150);   /* ~30s: slow auth / MFA / cold start */
    })();
  }
  function safe(fn) { try { fn(); } catch (e) { try { console.warn("[shell-b]", e); } catch (x) {} } }
  /* r22 headers: the breadcrumb row (nav-trail.js #helmTrail) only shows when it adds context, i.e. an open record
     ("Quotes / SMP-1004 · Kapoor Family Sangeet / Budget"). A trail that just repeats the page ("Calendar", "Settings",
     "Reports / Insights", "Quotes / Settlement") is the top-bar title again: it gets .hb-trail-lone (hidden in shell-b.css).
     nav-trail re-renders the same <nav> in place, so one observer per trail element keeps the class current. */
  function trailBase() { try { var T = window.HelmTrail; if (T && !T._stub && typeof T.trail === "function") return T.trail().length; } catch (e) {} return 1; }
  function trailTidy() {
    var tr = document.getElementById("helmTrail"); if (!tr) return;
    var lone = tr.querySelectorAll("li").length <= trailBase();
    if (tr.classList.contains("hb-trail-lone") !== lone) tr.classList.toggle("hb-trail-lone", lone);
    var r = document.documentElement; if (r.classList.contains("hb-has-trail") === lone) r.classList.toggle("hb-has-trail", !lone);
  }
  var trailEl = null, trailObs = null, trailQ = false;
  function trailWatch() {
    if (!window.MutationObserver) return;
    function check() {
      trailQ = false;
      var tr = document.getElementById("helmTrail");
      if (tr !== trailEl) { if (trailObs) trailObs.disconnect(); trailEl = tr; if (tr) { trailObs = new MutationObserver(trailTidy); trailObs.observe(tr, { childList: true, subtree: true }); } }
      trailTidy();
    }
    new MutationObserver(function () { if (!trailQ) { trailQ = true; setTimeout(check, 0); } }).observe(document.body, { childList: true });
    var wrap = document.querySelector("body > .wrap"); if (wrap) new MutationObserver(function () { if (!trailQ) { trailQ = true; setTimeout(check, 0); } }).observe(wrap, { childList: true });
    check();
  }
  function can(area, edit) {
    var a = window.BPStore && BPStore.auth; if (!a) return Promise.resolve(false);
    var fn = edit ? (a.canEditArea || a.canView) : a.canView;
    if (typeof fn !== "function") return Promise.resolve(false);
    try { return Promise.resolve(fn.call(a, area)).then(function (x) { return !!x; }, function () { return false; }); } catch (e) { return Promise.resolve(false); }
  }

  function capOk(cap) {   /* BPStore.auth.can(cap): role capability (+ the quote_create switch for "create") */
    var a = window.BPStore && BPStore.auth; if (!a || typeof a.can !== "function") return Promise.resolve(false);
    try { return Promise.resolve(a.can(cap)).then(function (x) { return !!x; }, function () { return false; }); } catch (e) { return Promise.resolve(false); }
  }

  /* ---- quick-create split button ---- */
  var CREATE = [
    /* r20 planner: "New quote" also needs the "Create new quotes" switch (can("create") = server can_create()); a role
     * without it (a planner with quote_create off) saw the button and was silently sent to the Quotes list. */
    { label: "New quote", icon: "quotes", area: "quotes", edit: true, cap: "create", run: startQuote },
    { label: "New lead", icon: "leads", area: "leads", edit: true, href: "leads.html#hb-new" },
    { label: "Checklist template", icon: "templates", area: "templates", edit: true, href: "templates.html" },
    { label: "Inventory item", icon: "inventory", area: "inventory", edit: true, href: "inventory.html#hb-new" },
    { label: "Vendor", icon: "vendors", area: "vendors", edit: true, href: "vendors.html#hb-new" },
    { label: "Staff member", icon: "staff", area: "staff", edit: true, href: "staff.html#hb-new" }
  ];
  function go(href) {
    var target = href.split("#")[0].replace(/^\//, "");
    if (target === page && /#hb-new$/.test(href)) { var b = document.getElementById("newBtn"); if (b && !b.hidden) { b.click(); return; } }
    location.href = abs(href);
  }
  /* R46: the "?" help menu in the top bar. Tour this page (marked "New" until this page's / section's tour was seen on
   * this device) and Keyboard shortcuts. Arrow keys move, Esc closes and returns focus to the "?". */
  function helpMenu(wrap, btn) {
    var menu = el("div", "hb-menu hb-hmenu"); menu.setAttribute("role", "menu"); menu.hidden = true; menu.id = "hbHelpMenu";
    menu.setAttribute("aria-label", "Help");
    btn.setAttribute("aria-haspopup", "menu"); btn.setAttribute("aria-expanded", "false"); btn.setAttribute("aria-controls", menu.id);
    var tourMi = el("button", "hb-mi"); tourMi.type = "button"; tourMi.setAttribute("role", "menuitem"); tourMi.tabIndex = -1; tourMi.id = "hbTourPage";
    tourMi.appendChild(icon("help")); tourMi.appendChild(el("span", null, "Tour this page"));
    var nw = el("span", "hb-mi-new", "New"); nw.hidden = true; tourMi.appendChild(nw);
    var keysMi = el("button", "hb-mi"); keysMi.type = "button"; keysMi.setAttribute("role", "menuitem"); keysMi.tabIndex = -1;
    keysMi.appendChild(icon("sliders")); keysMi.appendChild(el("span", null, "Keyboard shortcuts")); keysMi.appendChild(el("kbd", "hb-mi-kbd", "?"));
    /* R154e (0351): the Suggestion box - every signed-in role. "My suggestions" shows a count of unread Helm replies
     * (asked when this menu opens, never on page load). */
    var sep = el("div", "hb-msep"); sep.setAttribute("role", "separator");
    var ideaMi = el("button", "hb-mi"); ideaMi.type = "button"; ideaMi.setAttribute("role", "menuitem"); ideaMi.tabIndex = -1; ideaMi.id = "hbSuggest";
    ideaMi.appendChild(icon("idea")); ideaMi.appendChild(el("span", null, "Suggest an idea"));
    var mineMi = el("button", "hb-mi"); mineMi.type = "button"; mineMi.setAttribute("role", "menuitem"); mineMi.tabIndex = -1; mineMi.id = "hbMySuggest";
    mineMi.appendChild(icon("inbox")); mineMi.appendChild(el("span", null, "My suggestions"));
    var rep = el("span", "hb-mi-new"); rep.hidden = true; mineMi.appendChild(rep);
    menu.appendChild(tourMi); menu.appendChild(keysMi); menu.appendChild(sep); menu.appendChild(ideaMi); menu.appendChild(mineMi); wrap.appendChild(menu);
    function mis() { return [tourMi, keysMi, ideaMi, mineMi]; }
    function replies() {
      try {
        var S = window.BPStore && window.BPStore.suggestions;
        if (!S || typeof S.unread !== "function") return;
        S.unread().then(function (n) { n = Number(n) || 0; rep.hidden = n < 1; rep.textContent = n === 1 ? "1 reply" : n + " replies"; }, function () {});
      } catch (e) {}
    }
    function open(idx) {
      try { var T = window.HelmTour; nw.hidden = !(T && typeof T.pageSeen === "function" && !T.pageSeen()); } catch (e) { nw.hidden = true; }
      replies();
      try { var hc = document.querySelector(".hbp-hint"); if (hc && hc.parentNode) hc.parentNode.removeChild(hc); } catch (e) {}   /* the one-time "Amounts hidden" chip sits right where this menu opens */
      menu.hidden = false; btn.setAttribute("aria-expanded", "true"); document.documentElement.classList.add("hb-pop-open");
      mis()[idx < 0 ? mis().length - 1 : 0].focus();
    }
    function close(restore) {
      if (menu.hidden) return;
      menu.hidden = true; btn.setAttribute("aria-expanded", "false"); document.documentElement.classList.remove("hb-pop-open");
      if (restore) btn.focus();
    }
    btn.addEventListener("click", function (e) { e.stopPropagation(); if (menu.hidden) open(0); else close(true); });
    btn.addEventListener("keydown", function (e) { if (e.key === "ArrowDown") { e.preventDefault(); open(0); } else if (e.key === "ArrowUp") { e.preventDefault(); open(-1); } });
    tourMi.addEventListener("click", function () { close(true); safe(startTour); });
    keysMi.addEventListener("click", function () { close(true); safe(helpOpen); });
    ideaMi.addEventListener("click", function () { close(true); suggestOpen("send"); });
    mineMi.addEventListener("click", function () { close(true); rep.hidden = true; suggestOpen("mine"); });
    menu.addEventListener("keydown", function (e) {
      var l = mis(), i = l.indexOf(document.activeElement);
      if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); close(true); }
      else if (e.key === "ArrowDown") { e.preventDefault(); l[(i + 1) % l.length].focus(); }
      else if (e.key === "ArrowUp") { e.preventDefault(); l[(i - 1 + l.length) % l.length].focus(); }
      else if (e.key === "Home") { e.preventDefault(); l[0].focus(); }
      else if (e.key === "End") { e.preventDefault(); l[l.length - 1].focus(); }
      else if (e.key === "Tab") close(false);
    });
    document.addEventListener("click", function (e) { if (!menu.hidden && !wrap.contains(e.target)) close(false); });
    try { window.HelmHelpMenu = { open: function () { open(0); }, close: close, tour: function () { safe(startTour); } }; } catch (e) {}
  }

  /* R154e: suggest.js (the Suggestion box dialog) is loaded on first use only */
  function suggestOpen(view) {
    function go() { if (window.HelmSuggest) window.HelmSuggest.open({ view: view }); }
    if (window.HelmSuggest) { go(); return; }
    var sc = document.createElement("script"); sc.src = "/suggest.js?v=11"; sc.onload = go; document.head.appendChild(sc);
  }

  /* R321: a person-plus "Invite" button in the top bar, beside "New quote" - only for a studio admin (the same people who
     can use Settings -> Users & invites; the server checks again when the invite is sent). Opens the invite form there. */
  function inviteTop(tools, split) {
    if (!(window.HELM_FEATURES && window.HELM_FEATURES.inviteIcons === true)) return;
    if (page === "dashboard.html") return;   /* owner 2026-12-23: not on the home page (the dashboard has its own invite card) */
    if (page === "control.html") {   /* already on Settings: its own Users & invites section is right there - give its buttons the icon */
      safe(function () {
        var b = document.getElementById("um_invite_btn"), plus = b && b.querySelector("span[aria-hidden]");
        if (plus && plus.textContent.trim() === "+") { plus.textContent = ""; plus.className = "hb-uic"; plus.appendChild(icon("userPlus")); }
        var h = document.getElementById("inv_h");
        if (h && !h.querySelector(".hb-uic")) { var w = el("span", "hb-uic hb-uic-h"); w.setAttribute("aria-hidden", "true"); w.appendChild(icon("userPlus")); h.insertBefore(w, h.firstChild); }
      });
      return;
    }
    waitAuth(function () {
      var A = window.BPStore && BPStore.auth;
      Promise.resolve().then(function () { return A && typeof A.role === "function" ? A.role() : null; }).then(function (rl) {
        if (String(rl || "") !== "admin" || tools.querySelector(".hb-invite")) return;
        var a = el("a", "hb-ibtn hb-invite"); a.href = abs("control.html?cs=Invite%20by%20email%20link#users");
        a.title = "Invite people to your studio"; a.setAttribute("aria-label", "Invite people"); a.setAttribute("data-tour", "invite");
        a.appendChild(icon("userPlus")); a.appendChild(el("span", "hb-invl", "Invite"));
        tools.insertBefore(a, split);
      }, function () {});
    });
  }

  function quickCreate(split, nq) {
    waitAuth(function () {
      Promise.all(CREATE.map(function (c) { return c.cap ? Promise.all([can(c.area, c.edit), capOk(c.cap)]).then(function (r) { return r[0] && r[1]; }) : can(c.area, c.edit); })).then(function (ok) {
        // free trial (0181): no "Checklist template" (Templates is not part of the trial)
        var trial = document.documentElement.classList.contains("helm-trial");
        var items = CREATE.filter(function (c, i) { return ok[i] && !(trial && c.area === "templates"); });
        /* r20 planner: the dashboard tour's "Create something new" step names exactly these (not the dashboard's own menu) */
        try { window.__helmTopNewMenu = items.filter(function (c) { return c.run !== startQuote; }).map(function (c) { return c.label; }); } catch (e) {}
        if (!items.length) return;
        split.hidden = false;
        if (!ok[0]) { nq.hidden = true; }
        if (items.length < 2 && ok[0]) return;   // only "New quote": plain button
        var chev = el("button", "hb-new hb-chev"); chev.type = "button";
        chev.setAttribute("aria-label", "More create options"); chev.setAttribute("aria-haspopup", "menu"); chev.setAttribute("aria-expanded", "false");
        var cs = document.createElementNS(NS, "svg"); cs.setAttribute("viewBox", "0 0 24 24"); cs.setAttribute("class", "hb-svg"); cs.setAttribute("aria-hidden", "true");
        var cp = document.createElementNS(NS, "path"); cp.setAttribute("d", "M6 9l6 6 6-6"); cs.appendChild(cp); chev.appendChild(cs);
        if (!ok[0]) { chev.classList.add("hb-solo"); chev.insertBefore(icon("plus"), cs); chev.insertBefore(el("span", null, "New"), cs);
          chev.setAttribute("aria-label", "New - open the create menu"); chev.title = "New"; }   // r20-coord: icon-only on phones
        var menu = el("div", "hb-menu"); menu.setAttribute("role", "menu"); menu.hidden = true; menu.id = "hbCreateMenu";
        chev.setAttribute("aria-controls", menu.id);
        items.forEach(function (c) {
          var b = el("button", "hb-mi"); b.type = "button"; b.setAttribute("role", "menuitem"); b.tabIndex = -1; b.setAttribute("data-area", c.area);
          b.appendChild(icon(c.icon)); b.appendChild(el("span", null, c.label));
          b.addEventListener("click", function () { close(false); if (c.run) c.run(); else go(c.href); });
          menu.appendChild(b);
        });
        split.appendChild(chev); split.appendChild(menu);
        function mis() { return Array.prototype.slice.call(menu.querySelectorAll(".hb-mi")); }
        function open(focusIdx) {
          menu.hidden = false; chev.setAttribute("aria-expanded", "true"); document.documentElement.classList.add("hb-pop-open");
          var l = mis(); if (l.length) l[(focusIdx < 0 ? l.length - 1 : 0)].focus();
        }
        function close(restore) {
          if (menu.hidden) return;
          menu.hidden = true; chev.setAttribute("aria-expanded", "false"); document.documentElement.classList.remove("hb-pop-open");
          if (restore) chev.focus();
        }
        chev.addEventListener("click", function (e) { e.stopPropagation(); if (menu.hidden) open(0); else close(true); });
        chev.addEventListener("keydown", function (e) {
          if (e.key === "ArrowDown") { e.preventDefault(); open(0); } else if (e.key === "ArrowUp") { e.preventDefault(); open(-1); }
        });
        menu.addEventListener("keydown", function (e) {
          var l = mis(), i = l.indexOf(document.activeElement);
          if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); close(true); }
          else if (e.key === "ArrowDown") { e.preventDefault(); l[(i + 1) % l.length].focus(); }
          else if (e.key === "ArrowUp") { e.preventDefault(); l[(i - 1 + l.length) % l.length].focus(); }
          else if (e.key === "Home") { e.preventDefault(); l[0].focus(); }
          else if (e.key === "End") { e.preventDefault(); l[l.length - 1].focus(); }
          else if (e.key === "Tab") close(false);
        });
        document.addEventListener("click", function (e) { if (!split.contains(e.target)) close(false); });
      });
    });
  }

  /* ---- chat unread badge (same source as the bell: BPStore.chat.notifications) ---- */
  function chatUnread(link, badge) {
    var busy = false;
    function set(n) {
      badge.hidden = !n; badge.textContent = n > 9 ? "9+" : n ? String(n) : "";
      link.setAttribute("aria-label", n ? "Chat, " + n + " unread" : "Chat"); link.title = link.getAttribute("aria-label");
    }
    function poll() {
      if (busy || document.hidden) return;
      var c = window.BPStore && BPStore.chat;
      if (!c || typeof c.notifications !== "function") return;
      if (BPStore.auth && typeof BPStore.auth.user === "function") { try { if (!BPStore.auth.user()) return; } catch (e) { return; } }
      busy = true;
      Promise.resolve().then(function () { return c.notifications(50); }).then(function (rows) {
        var n = 0; (Array.isArray(rows) ? rows : []).forEach(function (r) { n += (r && Number(r.count)) || 1; });
        set(page === "chat.html" ? 0 : n); railCount("chat", page === "chat.html" ? 0 : n);
      }, function () {}).then(function () { busy = false; }, function () { busy = false; });
    }
    /* perf: first poll once the page has loaded and gone idle (chat reads never compete with the page's own data) */
    waitAuth(function () {
      var idle = function () { if (window.requestIdleCallback) window.requestIdleCallback(poll, { timeout: 4000 }); else setTimeout(poll, 1200); };
      if (page === "chat.html") setTimeout(poll, 300);
      else if (document.readyState === "complete") setTimeout(idle, 1500); else window.addEventListener("load", function () { setTimeout(idle, 1500); }, { once: true });
    });
    setInterval(poll, 45000);
    /* r52: the bell's chat count changed (a chat opened, "Mark all read") - re-check now, not up to 45 s later */
    var lastBellChat = null;
    window.addEventListener("helm:bell-count", function (e) { var c = e && e.detail ? e.detail.chat : null; if (c === lastBellChat) return; var first = lastBellChat === null; lastBellChat = c; if (!first) poll(); });
    // manager-1019: a quick hide/show (tab switch) re-polled every time - at most once per 30s now
    var lastVis = 0;
    document.addEventListener("visibilitychange", function () { if (!document.hidden && Date.now() - lastVis > 30000) { lastVis = Date.now(); poll(); } });
  }

  /* R305: the phone menu takes the cursor with it - open = the first menu item, closed = back on the button that opened it */
  var drawerFrom = null;
  function drawer(root, open, from) {
    root.classList.toggle("hb-drawer", open);
    safe(function () {
      if (open) {
        drawerFrom = from || null;
        var first = Array.prototype.filter.call(document.querySelectorAll("#hbRail a[href], #hbRail button"), function (n) { return n.offsetParent && !n.disabled; })[0];
        if (first) first.focus({ preventScroll: true });
      } else {
        var b = drawerFrom && drawerFrom.isConnected && drawerFrom.offsetParent ? drawerFrom : document.querySelector(".hb-burger");
        drawerFrom = null; if (b && b.offsetParent) b.focus({ preventScroll: true });
      }
    });
  }

  /* ---- mobile bottom tab bar (replaces mobile-nav.js's bar under shell B) ---- */
  function bottomBar(root, body) {
    if (document.getElementById("hbTabs")) return;
    var bar = el("nav", "hb-tabs"); bar.id = "hbTabs"; bar.setAttribute("aria-label", "Quick navigation"); bar.setAttribute("data-tour", "tabs");
    [["dashboard", "Home", "dashboard.html"], ["quotes", "Quotes", "quotes.html"], ["leads", "Leads", "leads.html"], ["chat", "Chat", "chat.html"]].forEach(function (x) {
      var a = el("a", "hb-tab"); a.href = abs(x[2]); a.setAttribute("data-key", x[0]);
      if (!ALWAYS_NAV[x[0]]) { a.hidden = true; can(x[0]).then(function (ok) { a.hidden = !ok; }); }
      a.appendChild(icon(x[0])); a.appendChild(el("span", null, x[1]));
      if (x[2] === page) { a.classList.add("on"); a.setAttribute("aria-current", "page"); }
      bar.appendChild(a);
    });
    /* R253: on site, a supervisor / quality engineer approves from the phone: their own tab (they have no Leads) */
    var ap = el("a", "hb-tab"); ap.href = abs("approvals.html"); ap.setAttribute("data-key", "approvals"); ap.hidden = true; ap.appendChild(icon("approve")); ap.appendChild(el("span", null, "Approvals"));
    if (page === "approvals.html") { ap.classList.add("on"); ap.setAttribute("aria-current", "page"); }
    bar.appendChild(ap);
    waitAuth(function () { Promise.all([approvalsOk(), myRole()]).then(function (v) { ap.hidden = !(v[0] && (v[1] === "supervisor" || v[1] === "quality")); }); });
    var more = el("button", "hb-tab"); more.type = "button"; more.setAttribute("aria-label", "More: open menu"); more.setAttribute("data-tour", "tabs-more");
    more.appendChild(icon("menu")); more.appendChild(el("span", null, "More"));
    more.addEventListener("click", function (e) { e.stopPropagation(); drawer(root, !root.classList.contains("hb-drawer"), more); });
    bar.appendChild(more);
    body.appendChild(bar);
    /* the on-screen keyboard: hide the tab bar so it never sits over inputs */
    function field(t) { return !!(t && t.tagName && (/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName) || t.isContentEditable) && !/^(checkbox|radio|button|submit|range|color|file)$/i.test(t.type || "")); }
    var vv = window.visualViewport;
    function kb() { var open = !!(vv && window.innerHeight - vv.height > 150); if (!open && window.innerWidth < 820) open = field(document.activeElement); root.classList.toggle("hb-kb", open); }
    if (vv) vv.addEventListener("resize", kb);
    document.addEventListener("focusin", kb); document.addEventListener("focusout", function () { setTimeout(kb, 60); });
  }

  /* ---- r20 (Safari): the profile menu ----
   * auth-ui builds the avatar button + its menu (.hau-menu, position:fixed BESIDE the rail) and the rail adopts both.
   * Inside the rail the menu sat in a position:fixed, overflow:hidden box: Chrome lets a fixed child escape that clip,
   * WebKit (Safari) clips it to the rail - and the menu lies wholly outside the rail, so in Safari a click on the avatar
   * "did nothing" (the menu opened, fully clipped). Same pattern as the colour-theme picker: the menu moves to <body>.
   * auth-ui keeps its own references (menu.pop), so open / close / keyboard / click-outside are unchanged. */
  function acctMenuOut(w) {
    var pop = w && w.querySelector ? w.querySelector(".hau-menu") : null;
    if (!pop || !document.body || pop.parentNode === document.body) return;
    /* a rebuilt menu replaces the old copy (closed ones only: an open menu is never pulled away) */
    Array.prototype.slice.call(document.querySelectorAll("body > .hau-menu.hb-acct-pop")).forEach(function (o) {
      if (o !== pop && o.hidden && o.parentNode) o.parentNode.removeChild(o);
    });
    pop.classList.add("hb-acct-pop");
    document.body.appendChild(pop);
  }
  /* the name beside the avatar opens the same menu (mouse convenience; the avatar button stays the keyboard control).
   * A press that started while the menu was open only closes it (auth-ui closes on that press already). */
  function acctNameOpens(who, slot) {
    var wasOpen = false;
    function btn() { return slot.querySelector("#hauAccountBtn"); }
    who.style.cursor = "pointer";
    /* window capture runs before auth-ui's document-level "press outside closes" listener */
    window.addEventListener("mousedown", function (e) {
      var b = btn(); wasOpen = !!(b && who.contains(e.target) && b.getAttribute("aria-expanded") === "true");
    }, true);
    who.addEventListener("click", function () { var b = btn(); if (!b || wasOpen) { wasOpen = false; return; } b.click(); });
  }

  /* ---- keep the hover-expanded rail open while a popover inside it is open ---- */
  function watchPopovers(root) {
    var rail = document.getElementById("hbRail"); if (!rail || !window.MutationObserver) return;
    function check() {
      var open = false;
      try {
        var pops = rail.querySelectorAll(".hau-menu, .htr-pop");
        for (var i = 0; i < pops.length; i++) {
          var p = pops[i];
          if (!p.hidden && p.getAttribute("aria-hidden") !== "true" && getComputedStyle(p).display !== "none" && getComputedStyle(p).visibility !== "hidden") { open = true; if (p.classList.contains("htr-pop")) placePop(p); break; }
        }
      } catch (e) {}
      /* r20: the profile menu lives on <body> now - auth-ui marks <html class="hau-menu-open"> while it is open */
      if (!open && root.classList.contains("hau-menu-open")) open = true;
      if (root.classList.contains("hb-rail-hold") !== open) root.classList.toggle("hb-rail-hold", open);
    }
    /* Recently viewed: anchor the popover to its button (it moves between footer and nav), clamped inside the window */
    function placePop(p) {
      var btn = p.parentNode && p.parentNode.querySelector(".htr-btn"); if (!btn || window.innerWidth < 820) return;
      var r = btn.getBoundingClientRect(), h = Math.min(p.offsetHeight || 320, window.innerHeight - 16);
      var top = Math.max(8, Math.min(r.top, window.innerHeight - h - 8));
      if (p.style.getPropertyValue("top") !== top + "px") { p.style.setProperty("top", top + "px", "important"); p.style.setProperty("bottom", "auto", "important"); }
    }
    new MutationObserver(check).observe(rail, { subtree: true, attributes: true, attributeFilter: ["hidden", "class", "style", "aria-hidden", "open"], childList: true });
    new MutationObserver(check).observe(root, { attributes: true, attributeFilter: ["class"] });
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape" || !root.classList.contains("hb-rail-hold")) return;
      // the widgets own their close logic; nudge them with an outside click, then drop the hold
      try { document.body.dispatchEvent(new MouseEvent("click", { bubbles: true })); } catch (x) {}
      setTimeout(check, 50);
    });
  }
  function fillMore(manage, admin, done) {
    waitAuth(function () {
      var skip = { dashboard: 1, quotes: 1, leads: 1, calendar: 1, chat: 1, users: 1 }, seen = {};
      /* FLAG (Oct 2026, trial-data-v3): the "Templates" rail item is hidden for now. The page (templates.html) stays
       * reachable from its own links (Settings, search, "Checklist template" quick action). Turn the rail item
       * back on with window.HELM_FLAGS = { navTemplates: true } before shell-b.js. */
      if (!(window.HELM_FLAGS && window.HELM_FLAGS.navTemplates === true)) skip.templates = 1;
      var areas = BPStore.auth.areas().filter(function (a) {
        if (!a || !a.page || skip[a.key] || seen[a.page]) return false; seen[a.page] = 1; return true;
      });
      Promise.all(areas.map(function (a) { return Promise.resolve(BPStore.auth.canView(a.key)).catch(function () { return false; }); }))
        .then(function (vis) {
          areas.forEach(function (a, i) {
            if (!vis[i] || document.querySelector('#hbRail .hb-group:not(.hb-fav) [data-key="' + a.key + '"]')) return;
            var isAdmin = a.group === "Admin" || a.key === "controls";
            var label = a.key === "controls" ? "Settings" : a.label;
            (isAdmin ? admin : manage).appendChild(item(KEY_ICON[a.key] || "dot", label, a.page, a.key));
          });
          /* Business: the studio's money, moved off the client-facing dashboard. r20 / 0239: its own "business" area
             (admin only by default; Settings -> Roles & access), no longer every role with finance */
          Promise.resolve(BPStore.auth.canView("business")).catch(function () { return false; }).then(function (fin) {
            if (fin && !document.querySelector('#hbRail .hb-group:not(.hb-fav) [data-key="business"]')) { /* planner-1023: the first item may sit inside an .hb-row wrapper — insert before the admin group's own child, never a grandchild (that threw and left Manage hidden) */
              var ref = admin.querySelector(".hb-item"); while (ref && ref.parentNode !== admin) ref = ref.parentNode;
              admin.insertBefore(item("business", "Business", "business.html", "business"), ref || null); }
            /* r29 referrals (phase 1, UI only): "Refer a studio" for the people who see the studio's money (same gate as Business) */
            if (fin && !document.querySelector('#hbRail .hb-group:not(.hb-fav) [data-key="refer"]')) admin.appendChild(item("gift", "Refer a studio", "refer.html", "refer"));
            manage.hidden = !manage.querySelector(".hb-item");
            admin.hidden = !admin.querySelector(".hb-item");
            if (done) done();
          });
        });
    });
  }


  /* ---- Workspace items: dashboard always; the rest only when the role can view that area ---- */
  function gateWork(work) {
    Array.prototype.forEach.call(work.querySelectorAll("a.hb-item[data-key]"), function (a) {
      var k = a.getAttribute("data-key"); if (ALWAYS_NAV[k]) return;
      var row = a.parentNode && a.parentNode.classList.contains("hb-row") ? a.parentNode : a;
      row.hidden = true;
      waitAuth(function () { (k === "approvals" ? approvalsOk() : can(GATE_AREA[k] || k)).then(function (ok) { var r = a.parentNode && a.parentNode.classList.contains("hb-row") ? a.parentNode : a; r.hidden = !ok; if (ok) a.hidden = false; if (!ok) favDrop(k); }); });
    });
  }
  function favDrop(k) { try { var f = document.querySelector('#hbFavs [data-fkey="' + k + '"]'); if (f) f.hidden = true; } catch (e) {} }

  /* QA B4: is this studio on its free trial? The server's answer through trial-lock.js (my_trial_status status
     'trial' -> html.helm-trial), else the subscription itself, else start_trial()'s my_trial_org. false when unknown. */
  function trialKnown() {
    return Promise.resolve().then(function () {
      var L = window.HelmTrialLock;
      if (L && typeof L.whenKnown === "function") return L.whenKnown();
      var B = window.BPStore;
      if (B && B.subscription && typeof B.subscription.trial === "function")
        return Promise.resolve(B.subscription.trial()).then(function (t) { return !!(t && (t.status === "trial" || t.state === "trial")); });
      return B && B.trialOrg && B.trialOrg.inTrial ? B.trialOrg.inTrial() : document.documentElement.classList.contains("helm-trial");
    }).then(function (v) { return v === true; }, function () { return false; });
  }
  /* ---- Admin extras that have no area page: Insights, Reports, Audit log, Studio setup (same gates as their pages) ---- */
  function adminExtras(admin) {
    waitAuth(function () {
      var A = BPStore.auth;
      var role = Promise.resolve().then(function () { return typeof A.role === "function" ? A.role() : null; }).catch(function () { return null; });
      // 0177: no "Studio setup" for a free-trial studio (it uses the 2-step welcome); 0203: no Audit log either.
      // QA B4: "free trial" = the subscription's answer (trial-lock.js / html.helm-trial), not only a start_trial()
      // studio - a trial studio made another way showed Audit log + Studio setup. QA B23: no Reports (exports) either.
      var trial = trialKnown();
      Promise.all([role, can("controls"), can("insights"), trial]).then(function (r) {
        var rl = String(r[0] || ""), ctl = r[1], ins = r[2], inTrial = r[3] === true;
        var add = [
          [ins, "insights", "Insights", "insights.html", "insights"],
          [(ctl || /^(admin|manager|planner)$/.test(rl)) && !inTrial, "reports", "Reports", "reports.html", "reports"],   // QA B23: CSV / PDF exports only
          [(ctl || rl === "admin") && !inTrial, "audit", "Audit log", "audit.html", "audit"],   // 0203: no activity log in the free trial
          [ctl && !inTrial, "setup", "Studio setup", "onboarding.html", "setup"],
          [ctl && !!(window.HELM_FEATURES && window.HELM_FEATURES.integrationsPage === true), "integrations", "Integrations", "integrations.html", "integrations"]
        ];
        add.forEach(function (x) {
          if (!x[0] || admin.querySelector('[data-key="' + x[4] + '"]')) return;
          var a = item(x[1], x[2], x[3], x[4]); admin.appendChild(a); safe(function () { favInit_star(a); });
        });
        admin.hidden = !admin.querySelector(".hb-item");
        safe(favRender);
      });
    });
  }

  /* R19: the profile menu no longer gets a "Customize dashboard" item - the dashboard's own Customize button
     (shell-b-dash.js, data-tour="customize") is the one way in; the menu keeps to account items only. */

  /* ---- r19-studio-name: which studio you are in. Rail: initials (or logo) tile + name + plan chip under the Helm logo
   * (collapsed rail = the tile only; full name in the tooltip). Phones: a small line under the page title in the top bar.
   * Data: BPStore.org.identity() (per-tab cached studio row + cached trial answer), repainted on "helm:studio" (rename). */
  function studioAv(cls) {
    var a = el("span", cls); a.setAttribute("aria-hidden", "true"); a.appendChild(el("span", "hb-st-i"));
    var img = document.createElement("img"); img.alt = ""; img.hidden = true; img.decoding = "async";
    try { img.referrerPolicy = "no-referrer"; } catch (e) {}
    img.addEventListener("load", function () { if (img.getAttribute("src")) { img.hidden = false; a.classList.add("hb-st-logo"); } });
    img.addEventListener("error", function () { img.hidden = true; img.removeAttribute("src"); a.classList.remove("hb-st-logo"); });   /* blocked / broken logo: initials */
    a.appendChild(img); return a;
  }
  function studioAvSet(a, d) {
    a.querySelector(".hb-st-i").textContent = d.initials || "";
    var img = a.querySelector("img"), want = d.logo || "";
    if ((img.getAttribute("src") || "") === want) return;
    img.hidden = true; a.classList.remove("hb-st-logo");
    if (want) img.setAttribute("src", want); else img.removeAttribute("src");
  }
  function studioRow() {
    var row = el("div", "hb-studio"); row.hidden = true; row.setAttribute("data-studio", "rail");
    row.appendChild(studioAv("hb-st-av"));
    var t = el("span", "hb-st-t hb-lb"), k = el("span", "hb-st-k");
    k.appendChild(el("span", null, "Studio")); var chip = el("span", "hb-plan"); chip.hidden = true; k.appendChild(chip);
    t.appendChild(k); t.appendChild(el("b", "hb-st-n")); row.appendChild(t);
    return row;
  }
  function studioCaption(header) {
    if (header.querySelector(".hb-mstudio")) return;
    var h = header.querySelector("h1"); if (!h || !h.parentNode || h.parentNode === header) return;   /* needs a title block to sit in */
    var c = el("span", "hb-mstudio"); c.hidden = true; h.parentNode.appendChild(c);
  }
  function studioFill(row) {
    var last = null, plan = null;
    function paint(d) {
      if (!d || !d.name) return;
      if (d.plan) plan = d.plan;
      var key = [d.name, d.initials, d.logo || "", plan ? plan.key + plan.title : ""].join("\n"); if (key === last) return; last = key;
      var tip = d.name + (plan ? " \u00b7 " + plan.label : "");
      studioAvSet(row.querySelector(".hb-st-av"), d);
      row.querySelector(".hb-st-n").textContent = d.name;
      var chip = row.querySelector(".hb-plan");
      chip.hidden = !plan; chip.textContent = plan ? plan.label : ""; chip.className = "hb-plan" + (plan ? " is-" + plan.key : ""); chip.title = plan ? plan.title : "";
      row.title = tip; row.hidden = false;
      var c = document.querySelector("header.hb-header .hb-mstudio");
      if (c) { c.textContent = d.name; c.title = tip; c.hidden = false; c.parentNode.classList.add("hb-has-studio"); }
    }
    window.addEventListener("helm:studio", function (e) { safe(function () { paint(e.detail); }); });
    var n = 0;
    waitAuth(function poll() {
      var B = window.BPStore, u = null;
      try { u = B.auth.user ? B.auth.user() : null; } catch (e) { u = null; }
      if (!u) { if (++n < 200) setTimeout(function () { safe(poll); }, 150); return; }   /* signed out: nothing to show */
      if (!B.org || typeof B.org.identity !== "function") return;
      Promise.resolve(B.org.identity()).then(function (d) { safe(function () { paint(d); }); }, function () {});
    });
  }

  /* ---- rail profile: from the auth/profile APIs (pages render #account differently) ---- */
  function fillWho(nameEl, roleEl) {
    var B = window.BPStore, u = null;
    try { u = B && B.auth && typeof B.auth.user === "function" ? B.auth.user() : null; } catch (e) { u = null; }
    var w = document.querySelector("#account .who") || document.querySelector("#account span:not(.role)");
    nameEl.textContent = (u && u.email) || (w && w.textContent.trim()) || "Your account";
    var r = document.querySelector("#account .role"); roleEl.textContent = (r && r.textContent.trim()) || "";
    if (!B || !u) return;
    try { if (B.profile && typeof B.profile.mine === "function") Promise.resolve(B.profile.mine()).then(function (p) { var n = p && String(p.full_name || "").trim(); if (n) { nameEl.textContent = n; nameEl.title = u.email || ""; } }, function () {}); } catch (e) {}
    try { if (typeof B.auth.role === "function") Promise.resolve(B.auth.role()).then(function (x) { if (x) roleEl.textContent = String(x).charAt(0).toUpperCase() + String(x).slice(1); }, function () {}); } catch (e) {}
  }

  /* ---- header nav: hide only links the rail already has; keep page-specific ones (Builder, Event, Booklet, Design) ---- */
  var DUP = /^(dashboard|index|chat|control|quotes|leads|calendar|insights|reports|audit|onboarding|templates|staff|inventory|vendors|crm|nurture)\.html$/;
  function navTrim(header) {
    Array.prototype.forEach.call(header.querySelectorAll("nav.nav"), function (nav) {
      var keep = 0;
      Array.prototype.forEach.call(nav.querySelectorAll("a"), function (a) {
        var h = (a.getAttribute("href") || "").split(/[?#]/)[0].replace(/^\//, "").toLowerCase();
        if (DUP.test(h) || (h === "" && !a.id)) a.classList.add("hb-dup");
        else if (h + ".html" !== page && h !== page) keep++;
      });
      nav.classList.toggle("hb-navkeep", keep > 0);
    });
  }

  /* ---- New quote on the dashboard: the hidden #createBtn (or the same create flow if it is missing) ---- */
  var creating = false;
  function dashCreate() {
    if (creating) return; creating = true;
    var n = 0;
    (function poll() {
      var B = window.BPStore, u = null;
      try { u = B && B.auth && typeof B.auth.user === "function" ? B.auth.user() : null; } catch (e) { u = null; }
      if (!B || !B.auth || (B.auth.user && !u && n < 120)) { if (++n < 160) return void setTimeout(poll, 250); creating = false; return; }
      Promise.all([can("quotes", true), capOk("create")]).then(function (r) { var ok = r[0] && r[1];
        if (!ok) { creating = false; location.href = "/quotes.html"; return; }
        var b = document.getElementById("createBtn");
        if (b) { setTimeout(function () { creating = false; try { if (!b.hidden) b.click(); else location.href = "/quotes.html"; } catch (e) {} }, 400); return; }
        var Q = B.quotes;
        /* r19: "New quote" opens the flow directly (no dialog); no create API on this page -> the Quotes list */
        if (!Q || typeof Q.startBlank !== "function") { creating = false; location.href = "/quotes.html"; return; }
        var code = null; try { code = typeof Q.nextCode === "function" ? Q.nextCode([]) : null; } catch (e) { code = null; }
        Promise.resolve(Q.startBlank(code)).then(function (q) {
          if (!q || !q.id) throw new Error("no quote");
          var meta = (q.code && q.code !== q.title && typeof Q.updateMeta === "function") ? Promise.resolve(Q.updateMeta(q.id, { title: q.code })).catch(function () {}) : null;
          return Promise.resolve(meta).then(function () { var h = "flow.html?quote=" + encodeURIComponent(q.id); try { if (window.HelmUrl && HelmUrl.upgrade) h = HelmUrl.upgrade(h); } catch (e) {} location.href = h.charAt(0) === "/" ? h : "/" + h; });
        }).catch(function (err) {
          creating = false;
          try {
            /* r20 (0238): the free trial's 2 new quotes are used - say so, with the "Choose a plan" link */
            if (window.BPUI && BPUI.capToast && BPUI.capToast(err, "new quotes", "You can still open and edit your quotes and the sample events.")) return;
            if (window.BPUI && BPUI.toast) BPUI.toast("Could not start a quote. Try again.", { type: "err" });
          } catch (e) {}
        });
      });
    })();
  }

  /* ---- bell on every page: pages without span#bell get one, mounted once auth is ready ---- */
  function autoBell(slot) {
    var span = el("span"); span.id = "bell"; slot.appendChild(span);
    var n = 0;
    (function poll() {
      try {
        if (document.getElementById("bpBellBtn")) return;   // someone else mounted it
        var B = window.BPStore, u = null;
        try { u = B && B.auth && typeof B.auth.user === "function" ? B.auth.user() : null; } catch (e) { u = null; }
        if (u && B.bell && typeof B.bell.mount === "function") { Promise.resolve(B.bell.mount(span)).catch(function () {}); return; }
      } catch (e) {}
      if (++n < 80) setTimeout(poll, 250);
    })();
  }

  /* ---- search palette (mobile icon + shortcuts) ---- */
  function openSearch() {
    var S = window.HelmStudioSearch;
    if (S && typeof S.open === "function") { S.open(); return; }
    var t = document.getElementById("hssTrigger") || document.querySelector(".hss-trig"); if (t) t.click();
  }

  /* la-1018: ONE "not contacted yet" rule, shared with the dashboard (Follow-ups, Needs attention, New leads tile):
     the lead is still in "New" and has not been turned into a quote. */
  window.HelmLeadRules = window.HelmLeadRules || { uncontacted: function (l) { return !!l && String(l.status || "new") === "new" && !l.quote_id; } };
  /* r20 planner: ONE "lead became a quote" rule for the dashboard (New leads tile + Pipeline) AND Business (Pipeline):
     linked to a quote, or marked won / converted; conv(list) -> { n, conv, pct } (they disagreed: 47% vs "45% moved on") */
  (function (R) {
    if (typeof R.converted !== "function") R.converted = function (l) { return !!l && (!!l.quote_id || ["won", "converted"].indexOf(String(l.status || "")) >= 0); };
    if (typeof R.conv !== "function") R.conv = function (list) { list = Array.isArray(list) ? list : []; var c = 0; list.forEach(function (l) { if (R.converted(l)) c++; });
      return { n: list.length, conv: c, pct: list.length ? Math.round(100 * c / list.length) : null }; };
  })(window.HelmLeadRules);

  /* ---- sidebar count badges (dot when collapsed, pill when expanded) ---- */
  var CNT_KEY = "helm.shellb.counts";
  function readCounts() { try { var v = JSON.parse(sessionStorage.getItem(CNT_KEY) || "{}"); return v && typeof v === "object" ? v : {}; } catch (e) { return {}; } }
  function railCount(key, n) {
    try {
      n = Math.max(0, Number(n) || 0);
      var c = readCounts(); c[key] = n; try { sessionStorage.setItem(CNT_KEY, JSON.stringify(c)); } catch (e) {}
      var nodes = document.querySelectorAll('#hbRail [data-key="' + key + '"] .hb-cnt, #hbRail [data-fkey="' + key + '"] .hb-cnt');
      Array.prototype.forEach.call(nodes, function (b) {
        b.hidden = !n; b.textContent = n > 9 ? "9+" : n ? String(n) : "";
        var a = b.parentNode, base = a.getAttribute("data-label") || a.getAttribute("aria-label") || "";
        if (!a.getAttribute("data-label")) a.setAttribute("data-label", base);
        var why = key === "chat" ? (n === 1 ? "1 unread message" : n + " unread messages")
          : key === "approvals" ? (n === 1 ? "1 finished task waiting for approval" : n + " finished tasks waiting for approval")
          : key === "leads" ? (n === 1 ? "1 new lead not yet contacted" : n + " new leads not yet contacted")
          : (n === 1 ? "1 quote sent, waiting for client approval" : n + " quotes sent, waiting for client approval");
        b.title = n ? why : ""; a.removeAttribute("title");
        a.setAttribute("aria-label", n ? base + ", " + why : base);
      });
    } catch (e) {}
  }
  var CNT_AT_KEY = "helm.shellb.cnt.at";
  // ms before the first rail count of this page: 1.5 s, or - when this tab counted less than 55 s ago - until a minute after that
  function railBootDelay(lastAt, now) { var age = now - (Number(lastAt) || 0); return age >= 0 && age < 55000 ? Math.max(1500, 60000 - age) : 1500; }
  try { window.__helmRailBootDelay = railBootDelay; } catch (e) {}
  function railCounts() {
    var c = readCounts(); Object.keys(c).forEach(function (k) { if (COUNT_KEYS[k]) railCount(k, c[k]); });
    var busy = false;
    function run() {
      if (busy || document.hidden) return;
      var B = window.BPStore; if (!B) return;
      try { if (B.auth && typeof B.auth.user === "function" && !B.auth.user()) return; } catch (e) { return; }
      busy = true;
      var jobs = [];
      if (B.leads && typeof B.leads.list === "function") jobs.push(can("leads").then(function (ok) {
        if (!ok) return railCount("leads", 0);
        // la-fetch (audit 25): a HEAD count when the store has one - no lead rows downloaded for a badge
        if (typeof B.leads.countNew === "function") return Promise.resolve(B.leads.countNew()).then(function (n) { railCount("leads", n); });
        return Promise.resolve(B.leads.list()).then(function (rows) {
          railCount("leads", (Array.isArray(rows) ? rows : []).filter(window.HelmLeadRules.uncontacted).length);
        });
      }).catch(function () {}));
      if (B.quotes && typeof B.quotes.list === "function") jobs.push(can("quotes").then(function (ok) {
        if (!ok) return railCount("quotes", 0);
        if (typeof B.quotes.countAwaiting === "function") return Promise.resolve(B.quotes.countAwaiting()).then(function (n) { railCount("quotes", n); });
        return Promise.resolve(B.quotes.list()).then(function (rows) {
          railCount("quotes", (Array.isArray(rows) ? rows : []).filter(function (q) { return q && q.status === "quote" && (q.approvalStatus === "sent" || q.approvalStatus === "viewed"); }).length);
        });
      }).catch(function () {}));
      /* R253: at most once every 3 minutes (the Approvals page itself is live) */
      var apAt = 0; try { apAt = Number(sessionStorage.getItem(CNT_AT_KEY + ".ap")) || 0; } catch (e) {}
      if (B.ops && B.ops.approvals && Date.now() - apAt > 175000) jobs.push(approvalsOk().then(function (ok) {
        try { sessionStorage.setItem(CNT_AT_KEY + ".ap", String(Date.now())); } catch (e) {}
        return ok ? B.ops.approvals.count().then(function (n) { railCount("approvals", n); }) : railCount("approvals", 0);
      }).catch(function () {}));
      Promise.all(jobs).then(function () { busy = false; try { sessionStorage.setItem(CNT_AT_KEY, String(Date.now())); } catch (e) {} }, function () { busy = false; });
    }
    // R257: the Approvals page says its own number (same rows); a check made anywhere else on this page counts again at once
    window.addEventListener("helm:approvals", function (e) { var n = e && e.detail ? Number(e.detail.count) : NaN; if (!isFinite(n)) return;
      railCount("approvals", n); try { sessionStorage.setItem(CNT_AT_KEY + ".ap", String(Date.now())); } catch (x) {} });
    window.addEventListener("helm:approvals-changed", function () { try { sessionStorage.removeItem(CNT_AT_KEY + ".ap"); } catch (x) {} setTimeout(run, 400); });
    // R249 (prod: quotes HEAD count 570 ms, called on EVERY page view): the badges already paint from this tab's stored counts,
    // so a page opened less than a minute after the last count waits for the regular 60 s run instead of counting again at once
    var lastAt = 0; try { lastAt = Number(sessionStorage.getItem(CNT_AT_KEY)) || 0; } catch (e) { lastAt = 0; }
    waitAuth(function () { setTimeout(run, railBootDelay(lastAt, Date.now())); });
    setInterval(run, 60000);
    var lastVisRun = 0;   // manager-1019: same 30s cap for the rail counts on tab show
    document.addEventListener("visibilitychange", function () { if (!document.hidden && Date.now() - lastVisRun > 30000) { lastVisRun = Date.now(); run(); } });
  }

  /* ---- favourites: "Pinned" group at the top of the rail ---- */
  var FAV_KEY = "helm.shellb.favs";
  function favList() { try { var v = JSON.parse(ls(FAV_KEY) || "[]"); return Array.isArray(v) ? v.filter(function (x) { return typeof x === "string"; }) : []; } catch (e) { return []; } }
  function favInit_star(a) {
    var key = a.getAttribute("data-key"); if (!key || a.parentNode.classList.contains("hb-row")) return;
    var row = el("div", "hb-row"); a.parentNode.insertBefore(row, a); row.appendChild(a);
    var st = el("button", "hb-star"); st.type = "button"; st.setAttribute("data-star", key); st.appendChild(icon("star"));
    st.addEventListener("click", function (e) {
      e.preventDefault(); e.stopPropagation();
      var l = favList(), i = l.indexOf(key);
      if (i === -1) l.push(key); else l.splice(i, 1);
      ls(FAV_KEY, l.length ? JSON.stringify(l) : null);
      favRender();
    });
    row.appendChild(st);
  }
  var favBox = null;
  function favRender() {
    if (!favBox) return;
    var l = favList();
    Array.prototype.forEach.call(document.querySelectorAll("#hbRail .hb-star"), function (st) {
      var k = st.getAttribute("data-star"), on = l.indexOf(k) !== -1, lb = (REG[k] && REG[k][1]) || k;
      st.setAttribute("aria-pressed", on ? "true" : "false");
      st.setAttribute("aria-label", (on ? "Unpin " : "Pin ") + lb); st.title = on ? "Remove from Pinned" : "Add to Pinned";
    });
    Array.prototype.slice.call(favBox.querySelectorAll(".hb-item")).forEach(function (n) { favBox.removeChild(n); });
    l.forEach(function (k) {
      var r = REG[k]; if (!r) return;
      var a = item(r[0], r[1], r[2], null);
      a.setAttribute("data-fkey", k);
      if (COUNT_KEYS[k]) { var c = el("span", "hb-cnt"); c.hidden = true; c.setAttribute("aria-hidden", "true"); a.appendChild(c); }
      favBox.appendChild(a);
    });
    favBox.hidden = !favBox.querySelector(".hb-item");
    var c = readCounts(); Object.keys(c).forEach(function (k) { if (COUNT_KEYS[k]) railCount(k, c[k]); });
  }
  function favsInit(box, groups) {
    favBox = box;
    groups.forEach(function (g) { Array.prototype.forEach.call(g.querySelectorAll("a.hb-item[data-key]"), favInit_star); });
    favRender();
  }

  /* ---- keyboard shortcuts: H home, G then D/Q/L/C/M, N new, ? help ---- */
  var GO = { d: ["dashboard.html", "Dashboard"], q: ["quotes.html", "Quotes"], l: ["leads.html", "Leads"], c: ["calendar.html", "Calendar"], m: ["chat.html", "Messages (chat)"], b: ["business.html", "Business (money)"], i: ["inbox.html", "Inbox (notifications)"] };
  function modalOpen() {
    try {
      if (document.querySelector(".hss-ov, .bpui-overlay, .hb-help:not([hidden])")) return true;
      return Array.prototype.some.call(document.querySelectorAll("[aria-modal='true'], dialog[open]"), function (m) { return !!m.offsetParent || m.getClientRects().length > 0; });
    } catch (e) { return false; }
  }
  function typing(t) {
    if (!t || !t.tagName) return false;
    var tag = t.tagName; return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || !!t.isContentEditable;
  }
  var helpEl = null, helpPrev = null, helpAt = 0;   /* helpAt: when "?" opened the sheet (for "? then T") */
  var MAC = /Mac|iPhone|iPad/.test(navigator.platform || ""), MOD = MAC ? "⌘" : "Ctrl";
  function helpGroups() {
    var go = Object.keys(GO).map(function (k) { return ["G " + k.toUpperCase(), "Go to " + GO[k][1]]; });
    return [
      ["Search", [[MOD + " K", "Open search and commands"], ["/", "Open search (when not typing)"]]],
      ["Navigate", [["H", "Go home (Dashboard)"]].concat(go)],
      ["Create", [["N", "New quote / create menu"]]],
      ["General", [["?", "Show keyboard shortcuts"], ["? T", "Tour this page"], ["Esc", "Close dialogs and menus"]]]
    ];
  }
  function helpSheet() {
    if (helpEl) return helpEl;
    var ov = el("div", "hb-help"); ov.hidden = true;
    var dlg = el("div", "hb-help-dlg"); dlg.setAttribute("role", "dialog"); dlg.setAttribute("aria-modal", "true"); dlg.setAttribute("aria-labelledby", "hbHelpT"); dlg.tabIndex = -1;
    var hd = el("div", "hb-help-hd"); var h = el("h2", null, "Keyboard shortcuts"); h.id = "hbHelpT"; hd.appendChild(h);
    var x = el("button", "hb-ibtn hb-help-x", "✕"); x.type = "button"; x.setAttribute("aria-label", "Close shortcuts"); x.addEventListener("click", helpClose); hd.appendChild(x);
    dlg.appendChild(hd);
    var q = el("input", "hb-help-q"); q.type = "search"; q.placeholder = "Filter shortcuts…"; q.setAttribute("aria-label", "Filter shortcuts"); q.autocomplete = "off";
    dlg.appendChild(q);
    var body = el("div", "hb-help-body"), rows = [], secs = [];
    helpGroups().forEach(function (g) {
      var sec = el("section", "hb-help-sec"); var gh = el("h3", "hb-help-gh", g[0]); sec.appendChild(gh);
      var dl = el("dl", "hb-help-list");
      g[1].forEach(function (r) {
        var row = el("div", "hb-help-row"), dt = el("dt");
        r[0].split(" ").forEach(function (k, i) { if (i && /^[G?]/.test(r[0])) dt.appendChild(el("span", "hb-help-then", "then")); dt.appendChild(el("kbd", null, k)); });
        row.appendChild(el("dd", null, r[1])); row.appendChild(dt); dl.appendChild(row);
        rows.push({ n: row, t: (r[0] + " " + r[1] + " " + g[0]).toLowerCase(), s: sec });
      });
      sec.appendChild(dl); body.appendChild(sec); secs.push(sec);
    });
    var none = el("p", "hb-help-none", "No shortcut matches."); none.hidden = true; body.appendChild(none);
    dlg.appendChild(body);
    q.addEventListener("input", function () {
      var v = q.value.trim().toLowerCase(), any = false;
      rows.forEach(function (r) { r.n.hidden = !!v && r.t.indexOf(v) === -1; });
      secs.forEach(function (s) { var vis = Array.prototype.some.call(s.querySelectorAll(".hb-help-row"), function (n) { return !n.hidden; }); s.hidden = !vis; if (vis) any = true; });
      none.hidden = any;
    });
    var ft = el("p", "hb-help-ft"); ft.appendChild(document.createTextNode("Press ")); ft.appendChild(el("kbd", null, "?")); ft.appendChild(document.createTextNode(" anywhere to open this sheet."));
    /* R46: the same "Tour this page" item as the "?" menu, here too */
    var tb = el("button", "hb-help-tour", "Tour this page"); tb.type = "button"; tb.id = "hbHelpTour";
    tb.addEventListener("click", function () { helpClose(); safe(startTour); });
    ft.appendChild(document.createTextNode(" ")); ft.appendChild(tb);
    dlg.appendChild(ft);
    ov.appendChild(dlg);
    ov.addEventListener("click", function (e) { if (e.target === ov) helpClose(); });
    dlg.addEventListener("keydown", function (e) {
      /* R46: "?" then "T" (within 1.5 s, filter still empty) starts this page's tour instead of filtering */
      if ((e.key === "t" || e.key === "T") && !e.metaKey && !e.ctrlKey && !e.altKey && !q.value && helpAt && Date.now() - helpAt < 1500) {
        e.preventDefault(); e.stopPropagation(); helpAt = 0; helpClose(); safe(startTour); return;
      }
      helpAt = 0;
      if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); if (q.value) { q.value = ""; q.dispatchEvent(new Event("input")); } else helpClose(); }
      else if (e.key === "Tab") { e.preventDefault(); var ring = [q, x, tb], k = ring.indexOf(document.activeElement); ring[(k + (e.shiftKey ? ring.length - 1 : 1) + ring.length) % ring.length].focus(); }
    });
    document.body.appendChild(ov); helpEl = ov; return ov;
  }
  function helpOpen() { var ov = helpSheet(); helpPrev = document.activeElement; ov.hidden = false; var q = ov.querySelector(".hb-help-q"); if (q) { q.value = ""; q.dispatchEvent(new Event("input")); q.focus(); } }
  function helpClose() { if (!helpEl || helpEl.hidden) return; helpEl.hidden = true; try { if (helpPrev && helpPrev.focus) helpPrev.focus(); } catch (e) {} }
  try { window.HelmShortcuts = { open: function () { safe(helpOpen); }, close: helpClose }; } catch (e) {}
  function shortcuts() {
    var gAt = 0;
    document.addEventListener("keydown", function (e) {
      try {
        if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey || e.isComposing) return;
        if (typing(e.target) || modalOpen()) { gAt = 0; return; }
        var k = (e.key || "").toLowerCase();
        if (gAt && Date.now() - gAt < 1500) {
          gAt = 0;
          if (GO[k]) { e.preventDefault(); if (GO[k][0] !== page) location.href = abs(GO[k][0]); }
          return;
        }
        gAt = 0;
        if (k === "g" && !e.shiftKey) { gAt = Date.now(); return; }
        /* r20: H = home (the dashboard) from any app page - never while typing, in a dialog or with a modifier key */
        if (k === "h" && !e.shiftKey) { e.preventDefault(); if (!/^dashboard(\.html)?$/.test(page)) location.href = abs("dashboard.html"); return; }
        if (e.key === "?") { e.preventDefault(); helpOpen(); helpAt = Date.now(); return; }
        if (k === "n" && !e.shiftKey) {
          var chev = document.querySelector(".hb-split:not([hidden]) .hb-chev"), nq = document.querySelector(".hb-split:not([hidden]) .hb-new:not(.hb-chev):not([hidden])");
          if (chev) { e.preventDefault(); chev.click(); } else if (nq) { e.preventDefault(); nq.click(); }
        }
      } catch (x) {}
    });
  }

  /* add-on modules (built in parallel): global monochrome style, dashboard, skeletons, search */
  (function addons() {
    if (window.HELM_SHELL_ADDONS) return;   /* shell-proto.js already injected these in parallel */
    var v = window.HELM_SHELL_V || "1";
    function css(f) { var l = document.createElement("link"); l.rel = "stylesheet"; l.href = "/" + f + "?v=" + v; document.head.appendChild(l); }
    function js(f) { var s = document.createElement("script"); s.src = "/" + f + "?v=" + v; s.defer = true; document.head.appendChild(s); }
    css("shell-b-style.css"); js("shell-b-style.js");
    js("shell-b-search.js");
    if (page === "dashboard.html") { css("shell-b-dash.css"); js("shell-b-dash.js"); }
  })();
  function boot() { safe(build); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot); else boot();
})();
/* tour: dashboard tour targets [data-nav=*]; hidden #modnav pills must not win over rail items */
(function () {
  function strip() {
    var n = document.querySelectorAll("#modnav [data-nav]");
    for (var i = 0; i < n.length; i++) { n[i].setAttribute("data-modnav", n[i].getAttribute("data-nav")); n[i].removeAttribute("data-nav"); }
  }
  /* close the notifications panel when the search overlay opens (no stacked popovers) */
  try {
    new MutationObserver(function (ms) {
      for (var i = 0; i < ms.length; i++) for (var j = 0; j < ms[i].addedNodes.length; j++) {
        var nd = ms[i].addedNodes[j];
        if (nd.nodeType === 1 && nd.classList && nd.classList.contains("hss-ov")) {
          var bb = document.getElementById("bpBellBtn");
          if (bb && bb.getAttribute("aria-expanded") === "true") bb.click();
          return;
        }
      }
    }).observe(document.body || document.documentElement, { childList: true });
  } catch (e) {}
  strip();
  try { new MutationObserver(strip).observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {}
})();
