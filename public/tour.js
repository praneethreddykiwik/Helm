/* =========================================================================
   HELM — shared per-page guided tour engine (zero-dependency, vanilla JS)
   -------------------------------------------------------------------------
   One engine, many pages. Each page's steps live in page-tours.js (R46: the
   single source of truth, keyed by page and Settings section).
   A page opts in by including page-tours.js then tour.js; the app shell's
   "Tour this page" (the "?" menu, the sidebar) loads both on demand.

   • Injects its own spotlight CSS (pages need no markup).
   • Renders a floating "? Tour" button, or wires an existing #helpBtn.
   • Never auto-starts by itself (only the dashboard / builder first-run tours
     call start() once); remembers "seen" per page / section; always replayable.
   • Next / Back / Skip, arrow keys, Esc closes, focus stays in the card and
     returns to where it was; respects prefers-reduced-motion.
   • Robust: a step whose target is missing is SKIPPED, not fatal — this is
     the fix for the old "tour jumps straight to the end" bug.
   ========================================================================= */
(function () {
  "use strict";

  /* ---- per-page steps live in page-tours.js (window.HelmPageTours) ------
     R46: ONE data file holds every page's tour (and one per Settings
     section). This engine reads it; it never keeps steps of its own. Pages that
     include tour.js include page-tours.js just before it; anything else (the
     app shell's "Tour this page") loads it on demand (ensureData below). */
  const PT_V = "99";
  function PT() { return window.HelmPageTours || null; }
  function ensureData(cb) {
    if (PT()) { cb(); return; }
    try {
      let s = document.querySelector('script[data-helm-page-tours]');
      if (!s) {
        s = document.createElement("script"); s.src = "/page-tours.js?v=" + PT_V; s.async = true;
        s.setAttribute("data-helm-page-tours", "1"); document.head.appendChild(s);
      }
      s.addEventListener("load", () => cb());
      s.addEventListener("error", () => cb());
    } catch (_) { cb(); }
  }

  /* ---- optional form coaching: runs once when a page's create-modal opens -- */
  const FORMS = {
    "leads.html": {
      trigger: "#newBtn", modal: "#leadModal", key: "helm_tour_form_leads",
      steps: [
        { sel: "#f_name", title: "Who's enquiring", desc: "The contact's name — the only required field. Everything else is optional and can be added later." },
        { sel: "#f_type", title: "What & when", desc: "Event type and date. These help you prioritise and quote faster." },
        { sel: "#f_budget", title: "Budget & guests", desc: "A rough budget and headcount — they pre-fill the quote and the floor layout when you convert this lead." },
        { sel: "#f_source", title: "Where it came from", desc: "Website, referral, walk-in… useful later to see which channels bring the best events." },
        { sel: "#lm_save", title: "Save the lead", desc: "Adds it to the New column and snapshots it to the CRM archive automatically." },
      ],
    },
  };

  // Normalise the page key so it matches with or without the ".html" suffix
  // (the app is served under clean URLs, e.g. "/builder" as well as "/builder.html").
  // r20 (live QA): studio pretty URLs end in an id or "floor-plan" (/<studio>/events/<id>/floor-plan is the builder), so
  // the builder never found its steps there - no first-run tour, no "? Tour". HelmUrl (store-api.js) knows the real page.
  let routed = null;
  try { const H = window.HelmUrl; routed = H && typeof H.route === "function" && H.route() && typeof H.page === "function" ? H.page() : null; } catch (_) { routed = null; }
  const base = (routed || location.pathname.split("/").pop() || "index").toLowerCase().replace(/\.html$/, "");
  const page = base || "index";
  // Pages without steps of their own (e.g. the dashboard, which passes its own list to
  // HelmTour.start) still get the engine, just no "? Tour" button of our own.
  // A sectioned page (Settings) picks the section on screen at the moment the tour starts.
  function pageEntry() { const P = PT(); return P ? P.entry(page) : null; }
  function pageSection() { const P = PT(); return P ? P.sectionOf(page) : null; }
  function pageSteps() { const P = PT(); return P ? P.stepsFor(page) : []; }
  function pageKey() { const P = PT(); return P ? P.seenKey(page, pageSection()) : "helm_tour_seen_" + page; }

  /* ---- inject spotlight styles once ---------------------------------- */
  const css = `
  .htour{position:fixed;inset:0;z-index:9000;pointer-events:none;font-family:inherit}
  .htour .ring{position:absolute;box-sizing:border-box;border:3px solid var(--hb-acc,var(--accent,#2450f0));border-radius:12px;
    box-shadow:0 0 0 9999px rgba(20,18,40,.58)}
  .htour .arrow{position:absolute;color:var(--hb-acc,var(--accent,#2450f0));font-size:28px;line-height:1;
    filter:drop-shadow(0 2px 3px rgba(0,0,0,.25));animation:htbob 1s ease-in-out infinite}
  @keyframes htbob{0%,100%{transform:translateY(0)}50%{transform:translateY(-4px)}}
  @media (prefers-reduced-motion:reduce){.htour .arrow{animation:none}.htour .tip{transition:none}}
  .htour .tip{position:absolute;max-width:calc(100vw - 24px);box-sizing:border-box;max-height:calc(100vh - 24px);overflow:auto;background:var(--hb-bg,var(--panel,#fff));color:var(--hb-ink,var(--ink,#1b1930));
    border:1px solid var(--hb-line,var(--line,#e8e3db));border-radius:14px;box-shadow:0 10px 30px rgba(20,18,40,.22);
    padding:16px 18px;pointer-events:auto}
  .htour .tip .tstep{font-size:10px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;color:var(--hb-acc-text,var(--accent,#047857))}
  .htour .tip h4{margin:4px 0 6px;font-size:16px}
  .htour .tip p{margin:0 0 7px;font-size:13px;color:var(--hb-ink2,var(--ink-2,#4b475f));line-height:1.55}
  .htour .tip{transition:opacity .14s ease}
  .htour.htour-moving .tip,.htour.htour-moving .arrow{opacity:0;pointer-events:none}
  .htour .tip .trow{display:flex;gap:8px;align-items:center;position:sticky;bottom:-16px;margin:0 -18px -16px;padding:6px 18px 16px;background:var(--hb-bg,var(--panel,#fff))}
  .htour .tip .trow .sp{flex:1}
  .htour .tip button{height:32px;padding:0 13px;border-radius:8px;border:1px solid var(--hb-line,var(--line,#e8e3db));
    background:var(--hb-bg,var(--panel,#fff));font-family:inherit;font-size:12px;font-weight:600;cursor:pointer;color:var(--hb-ink2,var(--ink-2,#4b475f))}
  .htour .tip button.pri{background:var(--hb-acc,var(--accent,#047857));border-color:transparent;color:var(--hb-acc-ink,#fff)}
  .htour .tip button:focus-visible{outline:2px solid var(--hb-acc-text,var(--accent,#047857));outline-offset:2px}
  .htour .tip button.skip{border:0;background:transparent;color:var(--hb-ink3,var(--ink-3,#6b6577))}
  .htour-fab{position:fixed;left:16px;bottom:16px;z-index:8000;height:34px;padding:0 14px;border-radius:20px;
    border:1px solid var(--hb-line,var(--line,#e8e3db));background:var(--hb-bg,var(--panel,#fff));color:var(--hb-acc-text,var(--accent,#047857));font-family:inherit;
    font-weight:700;font-size:12px;cursor:pointer;box-shadow:0 4px 14px rgba(20,18,40,.14);display:inline-flex;align-items:center;gap:5px}
  @media print{.htour,.htour-fab{display:none!important}}
  .htour-fab:hover{border-color:var(--hb-acc-text,var(--accent,#047857));background:var(--hb-acc-soft,var(--accent-soft,#e3f4ed))}
  @media (max-width:767.98px){body.hmn-on:not(.hmn-kb) .htour-fab{bottom:calc(72px + env(safe-area-inset-bottom,0px))}}
  @media (min-width:820px){html.htour-tuck:not(.hb-pinned) .hb-rail{width:var(--hb-w)!important;box-shadow:none!important}
    html.htour-tuck:not(.hb-pinned) .hb-rail :is(.hb-lb,.hb-head,.hb-pin){opacity:0!important}}
  @media (max-width:819.98px){html.htour-tuck .hb-rail{transform:translateX(-100%)!important;box-shadow:none!important}}
  @media (min-width:820px){html.htour-rail:not(.hb-pinned) .hb-rail{width:var(--hb-wx)!important;transition:none!important;box-shadow:10px 0 30px rgba(0,0,0,.10)!important}
    html.htour-rail:not(.hb-pinned) .hb-rail :is(.hb-lb,.hb-head,.hb-pin){opacity:1!important;transition:none!important}}`;
  __helmAdoptCss(document, css);
  /* ---- R319 (HELM_FEATURES.tourCards): picture cards ------------------------------------------------------------
     Each step gets a small moving illustration on top of its card (drawn here with plain boxes - no pictures, no data),
     a progress bar instead of "Step n of N", Back / Next and a close button. Which picture: step.art when the step names
     one, else a guess from the step's target + title (artKind, pure). prefers-reduced-motion: everything stands still. */
  function cardsOn() { try { return !!(window.HELM_FEATURES && window.HELM_FEATURES.tourCards === true); } catch (_) { return false; } }
  const ARTS = ["welcome", "nav", "search", "privacy", "chat", "bell", "create", "chart", "list", "calendar", "floor", "theme", "account", "done"];
  // pure (unit-tested): step + its place in the tour -> one of ARTS
  function artKind(step, first, last) {
    if (step && typeof step.art === "string" && ARTS.indexOf(step.art) >= 0) return step.art;
    const sel = step ? [].concat(step.sel || []).join(" ") : "";
    const t = (sel + " " + ((step && step.title) || "")).toLowerCase();
    if (!sel) return last && !first ? "done" : "welcome";
    if (/privacy|hide the money|amounts?/.test(t)) return "privacy";
    if (/theme|colou?r/.test(t)) return "theme";
    if (/search/.test(t)) return "search";
    if (/bell|notif/.test(t)) return "bell";
    if (/chat|message/.test(t)) return "chat";
    if (/calendar|date|schedule/.test(t)) return "calendar";
    if (/builder|floor|layout|3d|canvas|stage|seat|venue/.test(t)) return "floor";
    if (/kpi|number|chart|insight|business|money|revenue|report|total|price|payment/.test(t)) return "chart";
    if (/account|profile|avatar|m-me/.test(t)) return "account";
    if (/new|create|add|m-add/.test(t)) return "create";
    if (/rail|nav|pin|sidebar|menu|manage|admin|tabs|home/.test(t)) return "nav";
    return "list";
  }
  // static markup only (no step text goes in here): a white "window" on the green panel, with parts that move
  function artHtml(kind) {
    const rows = (n, cls) => { let h = ""; for (let k = 0; k < n; k++) h += `<i class="ta-row k${k} ${cls || ""}"><b></b><u></u><s class="c${k % 4}"></s><em></em></i>`; return h; };
    const W = (inner, extra) => `<div class="ta ta-${extra}"><div class="ta-win">${inner}</div></div>`;
    switch (kind) {
      case "welcome": return W(`<i class="ta-hero"></i><span class="ta-cards"><i class="k0"></i><i class="k1"></i><i class="k2"></i></span>${rows(3)}`, "welcome");
      case "nav": return W(`<span class="ta-rail"><i class="k0"></i><i class="k1"></i><i class="k2"></i><i class="k3"></i><i class="k4"></i><i class="ta-hl"></i></span>${rows(4, "half")}`, "nav");
      case "search": return W(`<span class="ta-bar"><i class="ta-glass"></i><i class="ta-type"></i><i class="ta-caret"></i></span>${rows(3, "drop")}`, "search");
      case "privacy": return W(`<span class="ta-money"><i class="k0"></i><i class="k1"></i><i class="k2"></i></span><span class="ta-eye"><i></i></span>`, "privacy");
      case "chat": return W(`<i class="ta-msg l k0"></i><i class="ta-msg r k1"></i><i class="ta-msg l k2"></i><i class="ta-msg r short k3"></i>`, "chat");
      case "bell": return W(`<span class="ta-bell"><i></i><b></b></span>${rows(3, "drop")}`, "bell");
      case "create": return W(`<span class="ta-plus"><i></i></span><span class="ta-menu"><i class="k0"></i><i class="k1"></i><i class="k2"></i></span>`, "create");
      case "chart": return W(`<span class="ta-kpis"><i class="k0"></i><i class="k1"></i><i class="k2"></i></span><span class="ta-bars"><i class="k0 h45"></i><i class="k1 h70"></i><i class="k2 h55"></i><i class="k3 h90"></i><i class="k4 h75"></i></span>`, "chart");
      case "calendar": { let c = ""; for (let k = 0; k < 21; k++) c += `<i${[3, 8, 12, 17].indexOf(k) >= 0 ? ` class="ev k${[3, 8, 12, 17].indexOf(k)}"` : ""}></i>`; return W(`<span class="ta-cal">${c}</span>`, "calendar"); }
      case "floor": { let t = ""; for (let k = 0; k < 9; k++) t += `<i class="k${k}"></i>`; return W(`<span class="ta-floor"><b class="ta-stage"></b><span class="ta-tables">${t}</span></span>`, "floor"); }
      case "theme": return W(`<span class="ta-swatch"><i class="k0"></i><i class="k1"></i><i class="k2"></i><i class="k3"></i></span>${rows(3)}`, "theme");
      case "account": return W(`<span class="ta-avatar"><i></i></span><span class="ta-menu"><i class="k0"></i><i class="k1"></i><i class="k2"></i></span>`, "account");
      case "done": return W(`<span class="ta-check"><i></i></span><span class="ta-conf"><i class="k0"></i><i class="k1"></i><i class="k2"></i><i class="k3"></i><i class="k4"></i><i class="k5"></i></span>`, "done");
      default: return W(rows(5), "list");
    }
  }
  const cardCss = `
  .htour .tip.htc{padding:0;width:340px;border:0;border-radius:16px;overflow:hidden;box-shadow:0 18px 48px rgba(10,40,30,.28)}
  .htour .tip.htc .tstep{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
  .htour .tip.htc .skip{display:none}
  .htc .tart{position:relative;height:150px;background:var(--hb-acc,var(--accent,#047857));overflow:hidden}
  .htc .tart:before{content:"";position:absolute;inset:auto -40px -60px auto;width:180px;height:180px;border-radius:50%;background:rgba(255,255,255,.08)}
  .htc .tx{position:absolute;top:10px;right:10px;width:30px;height:30px;padding:0!important;border-radius:50%!important;border:0!important;background:rgba(255,255,255,.16)!important;color:#fff!important;font-size:18px!important;line-height:30px;z-index:2}
  .htc .tx:hover{background:rgba(255,255,255,.28)!important}
  .htc .tbody{padding:16px 20px 16px}
  .htour .tip.htc h4{margin:0 0 6px;font-size:17px;line-height:1.3}
  .htour .tip.htc p{margin:0;font-size:13.5px;line-height:1.55}
  .htour .tip.htc .trow{position:sticky;bottom:0;margin:6px -20px -16px;padding:10px 20px 16px;background:var(--hb-bg,var(--panel,#fff))}
  .htc.htc-short .tart{height:64px}.htc.htc-short .ta{inset:14px 0 0 18px}
  .htc .tbar{flex:0 0 96px;height:6px;border-radius:6px;background:var(--hb-line,var(--line,#e8e3db));overflow:hidden}
  .htc .tbar i{display:block;height:100%;width:0;border-radius:6px;background:var(--hb-acc,var(--accent,#047857));transition:width .45s cubic-bezier(.2,.8,.2,1)}
  .htour .tip.htc button.next{height:36px;padding:0 18px;font-size:13px}
  .htour .tip.htc button.back{border:0;background:transparent}
  .htc.htc-in .tbody{animation:htcUp .38s cubic-bezier(.2,.8,.2,1) both}
  .htc.htc-in .ta-win{animation:htcWin .5s cubic-bezier(.2,.8,.2,1) both}
  @keyframes htcUp{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:none}}
  @keyframes htcWin{from{opacity:0;transform:translateY(18px) scale(.97)}to{opacity:1;transform:none}}
  .ta{position:absolute;inset:26px 0 0 26px}
  .ta .k0{--k:0}.ta .k1{--k:1}.ta .k2{--k:2}.ta .k3{--k:3}.ta .k4{--k:4}.ta .k5{--k:5}.ta .k6{--k:6}.ta .k7{--k:7}.ta .k8{--k:8}.ta .k9{--k:9}.ta .h45{--h:45%}.ta .h55{--h:55%}.ta .h70{--h:70%}.ta .h75{--h:75%}.ta .h90{--h:90%}
  .ta-win{position:absolute;inset:0;background:#fff;border-radius:12px 0 0 0;box-shadow:0 8px 24px rgba(0,0,0,.18);padding:14px 0 0 14px;overflow:hidden;display:flex;flex-direction:column;gap:7px}
  .ta i,.ta b,.ta u,.ta s,.ta em{display:block;text-decoration:none;font-style:normal}
  .ta-row{display:flex!important;align-items:center;gap:6px;height:14px;opacity:0;animation:taIn .45s ease both;animation-delay:calc(.25s + var(--k) * .09s)}
  .ta-row b{width:56px;height:5px;border-radius:3px;background:#dfe5e2}
  .ta-row u{width:10px;height:10px;border-radius:50%;border:1.5px solid #c9d2ce}
  .ta-row s{width:44px;height:12px;border-radius:3px;transform-origin:left;animation:taGrow .5s ease both;animation-delay:calc(.45s + var(--k) * .09s)}
  .ta-row s.c0{background:#22a06b}.ta-row s.c1{background:#f5a524}.ta-row s.c2{background:#4c8bf5}.ta-row s.c3{background:#e5609b}
  .ta-row em{width:60px;height:5px;border-radius:3px;background:linear-gradient(90deg,var(--hb-acc,#047857) calc(30% + var(--k) * 14%),#e5ebe8 0)}
  .ta-row.half em{display:none}
  .ta-row.drop{animation-name:taDrop}
  @keyframes taIn{from{opacity:0;transform:translateX(16px)}to{opacity:1;transform:none}}
  @keyframes taDrop{from{opacity:0;transform:translateY(-10px)}to{opacity:1;transform:none}}
  @keyframes taGrow{from{transform:scaleX(0)}to{transform:scaleX(1)}}
  @keyframes taPop{0%{opacity:0;transform:scale(.4)}70%{opacity:1;transform:scale(1.12)}100%{opacity:1;transform:scale(1)}}
  .ta-hero{height:22px;width:85%;border-radius:6px;background:linear-gradient(90deg,#e3f4ed,#f4faf7);animation:taIn .4s ease both}
  .ta-cards{display:flex;gap:6px}.ta-cards i{width:58px;height:30px;border-radius:6px;background:#f1f5f3;border:1px solid #e3e9e6;opacity:0;animation:taPop .45s ease both;animation-delay:calc(.2s + var(--k) * .12s)}
  .ta-nav .ta-win{flex-direction:row;gap:12px}
  .ta-rail{position:relative;width:34px;display:flex;flex-direction:column;gap:9px;padding-top:2px}
  .ta-rail i:not(.ta-hl){width:18px;height:18px;border-radius:5px;background:#e3e9e6}
  .ta-rail .ta-hl{position:absolute;left:-4px;top:-2px;width:26px;height:22px;border-radius:7px;border:2px solid var(--hb-acc,#047857);animation:taHl 2.6s ease-in-out .3s infinite}
  @keyframes taHl{0%,15%{transform:translateY(0)}30%,50%{transform:translateY(27px)}65%,85%{transform:translateY(54px)}100%{transform:translateY(0)}}
  .ta-nav .ta-win>.ta-row{display:none!important}
  .ta-nav .ta-win:after{content:"";flex:1;margin:2px 0 0;border-radius:6px;background:repeating-linear-gradient(#fff 0 10px,#eef2f0 10px 12px)}
  .ta-bar{display:flex;align-items:center;gap:6px;height:24px;width:82%;border-radius:12px;border:1.5px solid var(--hb-acc,#047857);padding:0 8px;box-sizing:border-box}
  .ta-glass{width:9px;height:9px;border-radius:50%;border:2px solid #7d8a85}
  .ta-type{height:5px;border-radius:3px;background:#7d8a85;width:0;animation:taType .7s steps(6) .2s both}
  @keyframes taType{to{width:70px}}
  .ta-caret{width:2px;height:12px;background:var(--hb-acc,#047857);animation:taBlink 1s step-end infinite}
  @keyframes taBlink{50%{opacity:0}}
  .ta-search .ta-row{animation-delay:calc(.75s + var(--k) * .1s)}.ta-search .ta-row s{animation-delay:calc(.9s + var(--k) * .1s)}
  .ta-money{display:flex;flex-direction:column;gap:9px;padding-top:6px}
  .ta-money i{height:16px;width:110px;border-radius:4px;background:linear-gradient(90deg,#1b3a30 0 30%,transparent 0) 0 0/100% 100%,repeating-linear-gradient(90deg,#33493f 0 7px,transparent 7px 11px);background-size:100% 100%;opacity:1;animation:taHide 3s ease-in-out infinite;animation-delay:calc(.6s + var(--k) * .1s)}
  @keyframes taHide{0%,35%{filter:none;opacity:1}50%,85%{filter:blur(4px);opacity:.55}100%{filter:none;opacity:1}}
  .ta-eye{position:absolute;right:26px;top:22px;width:44px;height:26px;border-radius:50%/60%;border:3px solid var(--hb-acc,#047857);display:grid;place-items:center}
  .ta-eye i{width:12px;height:12px;border-radius:50%;background:var(--hb-acc,#047857);animation:taBlinkEye 3s ease-in-out .6s infinite}
  @keyframes taBlinkEye{0%,35%{transform:scaleY(1)}50%,85%{transform:scaleY(.1)}100%{transform:scaleY(1)}}
  .ta-msg{height:20px;border-radius:12px;opacity:0;animation:taPop .4s ease both;animation-delay:calc(.25s + var(--k) * .35s)}
  .ta-msg.l{width:120px;background:#eef2f0;border-bottom-left-radius:4px}
  .ta-msg.r{width:96px;margin-left:auto;margin-right:24px;background:var(--hb-acc,#047857);border-bottom-right-radius:4px}
  .ta-msg.short{width:60px}
  .ta-bell{position:relative;width:40px;height:44px;margin:0 0 6px 6px;flex:0 0 auto}
  .ta-bell i{position:absolute;inset:0 0 7px;border-radius:20px 20px 5px 5px;background:#f5a524;transform-origin:50% 0;animation:taRing 2.4s ease-in-out .4s infinite;box-shadow:inset -5px 0 0 rgba(0,0,0,.08)}
  .ta-bell:after{content:"";position:absolute;left:13px;bottom:0;width:14px;height:7px;border-radius:0 0 8px 8px;background:#d48806}
  .ta-bell b{position:absolute;right:-4px;top:-4px;width:13px;height:13px;border-radius:50%;background:#e5484d;border:2px solid #fff;opacity:0;animation:taPop .4s ease .5s both}
  @keyframes taRing{0%,40%,100%{transform:rotate(0)}5%{transform:rotate(14deg)}10%{transform:rotate(-12deg)}15%{transform:rotate(9deg)}20%{transform:rotate(-6deg)}25%{transform:rotate(3deg)}}
  .ta-bell~.ta-row{animation-delay:calc(.45s + var(--k) * .12s)}
  .ta-plus{width:40px;height:40px;border-radius:10px;background:var(--hb-acc,#047857);display:grid;place-items:center;animation:taPulse 1.8s ease-in-out infinite}
  .ta-plus i{width:16px;height:16px;background:linear-gradient(#fff,#fff) center/100% 3px no-repeat,linear-gradient(#fff,#fff) center/3px 100% no-repeat}
  @keyframes taPulse{0%,100%{box-shadow:0 0 0 0 rgba(4,120,87,.45)}60%{box-shadow:0 0 0 10px rgba(4,120,87,0)}}
  .ta-menu{display:flex;flex-direction:column;gap:6px;width:150px;padding:8px;border-radius:8px;box-shadow:0 6px 18px rgba(0,0,0,.12);background:#fff;transform-origin:top left;animation:taPop .4s ease .5s both}
  .ta-menu i{height:10px;border-radius:3px;background:#e9eeec;opacity:0;animation:taIn .35s ease both;animation-delay:calc(.75s + var(--k) * .1s)}
  .ta-menu i:first-child{background:#d3eee2}
  .ta-kpis{display:flex;gap:6px}.ta-kpis i{width:62px;height:28px;border-radius:6px;background:#f1f5f3;border-left:3px solid var(--hb-acc,#047857);opacity:0;animation:taPop .4s ease both;animation-delay:calc(.2s + var(--k) * .1s)}
  .ta-bars{display:flex;align-items:flex-end;gap:9px;height:56px;padding-left:4px}
  .ta-bars i{width:18px;height:var(--h);border-radius:4px 4px 0 0;background:linear-gradient(var(--hb-acc,#047857),#34b386);transform-origin:bottom;animation:taGrowY .6s cubic-bezier(.2,.8,.2,1) both;animation-delay:calc(.45s + var(--k) * .1s)}
  @keyframes taGrowY{from{transform:scaleY(0)}to{transform:scaleY(1)}}
  .ta-cal{display:grid;grid-template-columns:repeat(7,22px);gap:5px}
  .ta-cal i{height:16px;border-radius:3px;background:#f1f5f3}
  .ta-cal i.ev{background:var(--hb-acc,#047857);opacity:0;animation:taPop .4s ease both;animation-delay:calc(.35s + var(--k) * .18s)}
  .ta-cal i.ev:nth-child(4n){background:#f5a524}
  .ta-floor{position:relative;display:block!important;width:200px;height:96px;margin-top:2px;border-radius:6px;background:#eaf3ef;border:2px solid #cfe1d9;transform:perspective(320px) rotateX(0);animation:taTilt 3.2s ease-in-out .6s infinite alternate}
  @keyframes taTilt{to{transform:perspective(320px) rotateX(38deg)}}
  .ta-stage{position:absolute;left:50%;top:6px;width:70px;height:12px;margin-left:-35px;border-radius:3px;background:#1f5f4a}
  .ta-tables{position:absolute;left:22px;top:28px;display:grid;grid-template-columns:repeat(5,26px);gap:8px 6px}
  .ta-tables i{width:20px;height:20px;border-radius:50%;background:#fff;border:3px solid #6fae96;opacity:0;animation:taPop .35s ease both;animation-delay:calc(.2s + var(--k) * .07s)}
  .ta-swatch{display:flex;gap:8px}.ta-swatch i{width:26px;height:26px;border-radius:50%;opacity:0;animation:taPop .4s ease both;animation-delay:calc(.2s + var(--k) * .1s)}
  .ta-swatch i:nth-child(1){background:#047857;box-shadow:0 0 0 3px #fff,0 0 0 5px #047857}.ta-swatch i:nth-child(2){background:#2563eb}.ta-swatch i:nth-child(3){background:#db2777}.ta-swatch i:nth-child(4){background:#d97706}
  .ta-avatar{width:40px;height:40px;border-radius:50%;background:#d3eee2;display:grid;place-items:center;animation:taPop .4s ease .1s both}
  .ta-avatar i{width:16px;height:16px;border-radius:50%;background:var(--hb-acc,#047857);box-shadow:0 13px 0 4px var(--hb-acc,#047857);clip-path:inset(-2px -10px -6px -10px)}
  .ta-done .ta-win{align-items:center;justify-content:center;padding:0}
  .ta-check{width:62px;height:62px;border-radius:50%;background:var(--hb-acc,#047857);display:grid;place-items:center;animation:taPop .5s ease .15s both}
  .ta-check i{width:26px;height:13px;border-left:5px solid #fff;border-bottom:5px solid #fff;transform:translateY(-3px) rotate(-45deg);clip-path:inset(0 100% 0 0);animation:taDraw .4s ease .55s forwards}
  @keyframes taDraw{to{clip-path:inset(0 0 0 0)}}
  .ta-conf i{position:absolute;top:50%;left:50%;width:8px;height:12px;border-radius:2px;opacity:0;animation:taBurst 1s ease-out both;animation-delay:calc(.5s + var(--k) * .03s)}
  .ta-conf i:nth-child(1){background:#f5a524;--x:-80px;--y:-40px}.ta-conf i:nth-child(2){background:#4c8bf5;--x:70px;--y:-46px}.ta-conf i:nth-child(3){background:#e5609b;--x:-60px;--y:30px}
  .ta-conf i:nth-child(4){background:#22a06b;--x:84px;--y:24px}.ta-conf i:nth-child(5){background:#f5a524;--x:-20px;--y:-56px}.ta-conf i:nth-child(6){background:#4c8bf5;--x:30px;--y:44px}
  @keyframes taBurst{0%{opacity:1;transform:translate(0,0) rotate(0)}100%{opacity:0;transform:translate(var(--x),var(--y)) rotate(220deg)}}
  @media (max-width:480px){.htc .tart{height:118px}.ta{inset:20px 0 0 20px}.htour .tip.htc h4{font-size:16px}}
  @media (prefers-reduced-motion:reduce){.htc *,.htc *:before,.htc *:after{animation:none!important;transition:none!important;opacity:1!important}
    .htc .ta-check i{clip-path:none!important}.htc .ta-conf{display:none!important}.htc .ta-type{width:70px!important}}
  .htc .tx:focus-visible{outline-color:#fff!important}`;
  __helmAdoptCss(document, cardCss);

  /* ---- engine -------------------------------------------------------- */
  let list = [], i = 0, root = null, endKey = "helm_tour_seen_" + page;
  const seenKey = "helm_tour_seen_" + page;   // form coaching / custom lists; page tours use pageKey()

  // A target counts as "present" when it exists, isn't [hidden], isn't inside a
  // display:none / visibility:hidden / collapsed ancestor, and actually occupies
  // space. We use getBoundingClientRect (not offsetParent) because position:fixed
  // elements always report a null offsetParent even when fully visible.
  function present(sel) {
    const t = typeof sel === "string" ? document.querySelector(sel) : sel;
    if (!t || t.hidden || (t.closest && t.closest("[hidden]"))) return null;
    const cs = getComputedStyle(t);
    if (cs.display === "none" || cs.visibility === "hidden" || cs.visibility === "collapse") return null;
    if (typeof t.checkVisibility === "function" && !t.checkVisibility({ checkVisibilityCSS: true })) return null;
    const r = t.getBoundingClientRect();
    return (r.width > 1 && r.height > 1) ? t : null;
  }

  // A step's sel may be one selector or an ordered list of fallbacks (e.g. the
  // desktop rail first, then the phone bottom bar). The first VISIBLE match wins.
  // A step without sel is a centered card (welcome / wrap-up).
  function pick(step) {
    if (!step.sel) return null;
    const cands = Array.isArray(step.sel) ? step.sel : [step.sel];
    for (const c of cands) {
      let all; try { all = document.querySelectorAll(c); } catch (_) { continue; }
      for (const t of all) {
        if (!present(t)) continue;
        // an off-canvas drawer (phone sidebar) is "present" but parked off-screen: skip it
        const r = t.getBoundingClientRect(), vw = document.documentElement.clientWidth || window.innerWidth;
        // R157: ...unless it is only scrolled out of a horizontally scrolling bar that is itself on screen (the
        // builder's one-row toolbar on a landscape phone) - place() scrolls it into the bar's view before measuring
        if ((r.right <= 0 || r.left >= vw) && !xScroller(t, vw)) continue;
        return t;
      }
    }
    return null;
  }
  // R157: the nearest ancestor that scrolls sideways (overflow-x auto/scroll AND wider content than its box) and is
  // itself on screen; null when there is none. A plain desktop layout has no such bar, so nothing changes there.
  function xScroller(t, vw) {
    try {
      for (let a = t.parentElement; a && a !== document.body && a !== document.documentElement; a = a.parentElement) {
        const cs = getComputedStyle(a);
        if (/(auto|scroll)/.test(cs.overflowX) && a.scrollWidth > a.clientWidth + 1) {
          const ar = a.getBoundingClientRect();
          return (ar.right > 0 && ar.left < vw && ar.width > 1 && ar.height > 1) ? a : null;
        }
        if (cs.position === "fixed") return null;
      }
    } catch (_) {}
    return null;
  }
  function usable(step) { return !step.sel || !!pick(step); }

  // trial:false marks a step about something a FREE-TRIAL studio does not have
  // (studio set-up, branding, import, exports, photo renders, notification
  // settings, templates). html.helm-trial is set by trial-lock.js once the server
  // says the studio is on its free trial; such steps are never shown there.
  function inTrial() { try { return document.documentElement.classList.contains("helm-trial"); } catch (_) { return false; } }
  // r20 coord (b): role-aware steps. A step may carry need: "area" | "edit:area" | "create" (or a list,
  // all must pass) - it is skipped for a role without that access - and uses: [...] for the tokens its
  // alt(can) reads to pick role-appropriate wording (see wording()). Tokens resolve once
  // through BPStore.auth (canView / canEditArea / can) before the tour starts. An unresolved token
  // (no BPStore on the page, auth off) reads as allowed, so admins / owners keep the full wording.
  const access = {};
  function toks(v) { return v == null ? [] : [].concat(v).filter((x) => typeof x === "string" && x); }
  function can(tok) { return access[tok] !== false; }
  function needOk(step) { return toks(step && step.need).every(can); }
  function resolveTok(tok) {
    const A = window.BPStore && window.BPStore.auth;
    if (!A || typeof A.canView !== "function") return Promise.resolve(true);
    return Promise.resolve().then(() => {
      if (tok === "create") return typeof A.can === "function" ? A.can("create") : true;
      if (tok.indexOf("edit:") === 0) return typeof A.canEditArea === "function" ? A.canEditArea(tok.slice(5)) : true;
      return A.canView(tok.indexOf("view:") === 0 ? tok.slice(5) : tok);
    }).then((v) => v === true, () => false);
  }
  function prepare(list) {
    const want = [];
    (list || []).forEach((st) => { if (st) toks(st.need).concat(toks(st.uses)).forEach((t) => { if (!(t in access) && want.indexOf(t) < 0) want.push(t); }); });
    return Promise.all(want.map((t) => resolveTok(t).then((v) => { access[t] = v; })));
  }
  function allowed(step) { return !!step && !(step.trial === false && inTrial()) && needOk(step); }
  // step.alt(can) may return { title?, desc? } for a role that lacks something the admin wording names
  // (payments, revenue, Settings...); null / nothing = the step's own (admin) wording.
  function wording(step) {
    let o = null;
    try { o = typeof step.alt === "function" ? step.alt(can) : null; } catch (_) { o = null; }
    return { title: (o && o.title) || step.title, desc: (o && o.desc) || step.desc };
  }

  // The steps that would show RIGHT NOW, as indexes into list, in order: allowed,
  // target rendered + visible, and not the very same element as the step before
  // (on a phone two steps can fall back to one "More" button — show it once).
  // Re-evaluated as the tour moves, so an item hidden by trial-lock / the role, or
  // removed from the sidebar, is skipped instead of highlighting nothing, and the
  // "Step 3 of 9" counter only counts what is really on screen.
  function shown() {
    const out = []; let prev = null;
    for (let k = 0; k < list.length; k++) {
      const st = list[k];
      if (!allowed(st)) continue;
      const t = st.sel ? pick(st) : null;
      if (st.sel && !t) continue;
      if (t && t === prev) continue;
      out.push(k); prev = t;
    }
    return out;
  }
  let visCache = null, visAt = 0;
  function shownNow() {
    const now = Date.now();
    if (!visCache || now - visAt > 250) { visCache = shown(); visAt = now; }
    return visCache;
  }
  // next / previous shown step from index `from` (d = +1 / -1); -1 when none
  function nextShown(from, d) {
    const vis = shown(); visCache = vis; visAt = Date.now();
    if (d > 0) { for (const k of vis) if (k > from) return k; return -1; }
    for (let n = vis.length - 1; n >= 0; n--) if (vis[n] < from) return vis[n];
    return -1;
  }
  // "Step n of total" for index i, counting only shown steps
  function counter(idx) {
    const vis = shownNow(); let n = vis.indexOf(idx), total = vis.length;
    if (n < 0) { n = vis.filter(k => k < idx).length; total += 1; }   // current target just vanished: still count it
    return { n: n + 1, total, first: !vis.some(k => k < idx), last: !vis.some(k => k > idx) };
  }

  // ---- pure geometry (exported for tests via HelmTour._layout) -------------
  // r: target rect in VIEWPORT coords (getBoundingClientRect — matches the
  // position:fixed overlay, no scrollX/scrollY mixing); vw/vh: viewport size;
  // tw/th: tip size. Returns ring/tip/arrow boxes, all clamped into the viewport,
  // with the tip flipped to whichever side (below/above/right/left) has room.
  // r === null means "target not visible at this breakpoint" -> centered step.
  // prefer: a side to use when it has room (e.g. "right" for sidebar items, so the
  // card sits beside the rail instead of covering the next menu items).
  function layout(r, vw, vh, tw, th, prefer) {
    const M = 12, GAP = 18, pad = 6;
    tw = Math.min(tw || 320, vw - M * 2); th = th || 170;
    if (!r) return { centered: true, side: "center", ring: null, arrow: null,
      tip: { left: Math.max(M, (vw - tw) / 2), top: Math.max(M, (vh - th) / 2), width: tw } };
    // Target scrolled completely out of view (the user scrolled away mid-step):
    // no ring; the card sits at that edge with an arrow pointing toward the target.
    if (r.bottom <= 0 || r.top >= vh || r.right <= 0 || r.left >= vw) {
      const up = r.bottom <= 0, cx0 = Math.min(Math.max(M + 14, (r.left + r.right) / 2), vw - M - 14);
      return { centered: false, offscreen: true, side: up ? "above" : "below", ring: null,
        arrow: { left: cx0 - 14, top: up ? 2 : vh - 30, glyph: up ? "▲" : "▼" },
        tip: { left: Math.min(Math.max(M, cx0 - tw / 2), Math.max(M, vw - tw - M)), top: up ? 34 : Math.max(M, vh - th - 34), width: tw } };
    }
    // ring: target box + padding, clipped to the viewport (huge targets stay visible)
    const rl = Math.max(2, r.left - pad), rt = Math.max(2, r.top - pad);
    const rr = Math.min(vw - 2, r.right + pad), rb = Math.min(vh - 2, r.bottom + pad);
    const ring = { left: rl, top: rt, width: Math.max(0, rr - rl), height: Math.max(0, rb - rt) };
    const room = { below: vh - rb, above: rt, right: vw - rr, left: rl };
    const fits = { below: room.below >= th + GAP, above: room.above >= th + GAP, right: room.right >= tw + GAP, left: room.left >= tw + GAP };
    let side, maxH = 0;
    if (prefer && fits[prefer]) side = prefer;
    else if (fits.below) side = "below";
    else if (fits.above) side = "above";
    else if (fits.right) side = "right";
    else if (fits.left) side = "left";
    else {
      // nothing fits whole (tall target on a short phone screen): take the larger
      // gap and shrink the card to it (it scrolls; its buttons stay pinned) so the
      // card never covers its target. Only when even a short card cannot fit does it clamp over it.
      side = room.below >= room.above ? "below" : "above";
      const fitH = room[side] - GAP - M;
      if (fitH >= 96) { maxH = fitH; th = fitH; }
    }
    const cx = (rl + rr) / 2, cy = (rt + rb) / 2;
    let tx, ty;
    if (side === "below" || side === "above") {
      tx = cx - tw / 2;
      ty = side === "below" ? rb + GAP : rt - th - GAP;
    } else {
      ty = cy - th / 2;
      tx = side === "right" ? rr + GAP : rl - tw - GAP;
    }
    tx = Math.min(Math.max(M, tx), Math.max(M, vw - tw - M));
    ty = Math.min(Math.max(M, ty), Math.max(M, vh - th - M));
    const A = 14;   // arrow glyph half-size
    const arrow = side === "below" ? { left: cx - A, top: rb + 1, glyph: "▲" }
      : side === "above" ? { left: cx - A, top: rt - 28, glyph: "▼" }
      : side === "right" ? { left: rr + 1, top: cy - A, glyph: "◀" }
      : { left: rl - 26, top: cy - A, glyph: "▶" };
    arrow.left = Math.min(Math.max(2, arrow.left), vw - 28);
    arrow.top = Math.min(Math.max(2, arrow.top), vh - 30);
    const tip = { left: tx, top: ty, width: tw };
    if (maxH) tip.maxHeight = maxH;
    return { centered: false, side, ring, arrow, tip };
  }

  // The part of the target actually visible: its rect intersected with every
  // scrolling/clipping ancestor (e.g. a horizontally-scrolling nav bar on a phone,
  // where a pill's raw rect can sit outside the bar). null when fully clipped.
  function visibleRect(t) {
    const r = t.getBoundingClientRect();
    let l = r.left, tp = r.top, rt = r.right, b = r.bottom;
    for (let a = t.parentElement; a && a !== document.body && a !== document.documentElement; a = a.parentElement) {
      const cs = getComputedStyle(a);
      if (/(auto|scroll|hidden|clip)/.test(cs.overflow + cs.overflowX + cs.overflowY)) {
        const ar = a.getBoundingClientRect();
        l = Math.max(l, ar.left); tp = Math.max(tp, ar.top); rt = Math.min(rt, ar.right); b = Math.min(b, ar.bottom);
      }
      if (cs.position === "fixed") break;
    }
    if (rt - l < 2 || b - tp < 2) return null;
    return { left: l, top: tp, right: rt, bottom: b, width: rt - l, height: b - tp };
  }

  let ro = null, rafPending = false, opener = null, placeSeq = 0, cards = false, artAt = -1;
  // B30: a step that is NOT in the sidebar tucks the hover / focus-expanded sidebar (or the phone drawer) away, so
  // it no longer covers the dashboard cards the later steps point at. A pinned sidebar is left alone (it does not
  // cover the page). Undone on a sidebar step and when the tour ends.
  function tuckRail(on) {
    const h = document.documentElement; if (!h || !h.classList) return;
    try { h.classList.toggle("htour-tuck", !!on); } catch (_) { return; }
    if (on) { try { const a = document.activeElement, rail = document.getElementById("hbRail"); if (a && rail && rail.contains(a) && a.blur) a.blur(); } catch (_) {} }
  }
  // R19: a sidebar step opens a slim (unpinned) desktop rail while it shows, without the width animation, so the
  // ring is measured on the real control. Slim, the pin (opacity 0) sat on top of the logo, so the "Keep the
  // sidebar open" step outlined the LOGO instead of the pin; the labels are readable on every sidebar step too.
  function openRail(on) {
    const h = document.documentElement; if (!h || !h.classList) return;
    try { h.classList.toggle("htour-rail", !!on); } catch (_) {}
  }
  function end() {
    const had = !!root;
    tuckRail(false);
    openRail(false);
    if (root) { root.remove(); root = null; }
    visCache = null;
    document.removeEventListener("keydown", onKey, true);
    window.removeEventListener("resize", onView);
    window.removeEventListener("scroll", onView, true);
    window.removeEventListener("orientationchange", onView);
    if (window.visualViewport) { visualViewport.removeEventListener("resize", onView); visualViewport.removeEventListener("scroll", onView); }
    if (ro) { ro.disconnect(); ro = null; }
    if (had) { try { localStorage.setItem(endKey, "1"); } catch (_) {} }   // R46: only a tour that really ran is "seen"
    if (had && opener && opener.isConnected && !(otherModalOpen() && document.activeElement !== document.body)) { try { opener.focus({ preventScroll: true }); } catch (_) {} }
    opener = null;
  }
  function go(d) {
    // move to the next / previous step that is really on screen now, skipping any
    // whose target is missing, hidden or not part of this studio's plan
    const j = nextShown(i, d);
    if (j < 0) { if (d > 0) end(); return; }
    i = j; place();
    if (!otherModalOpen()) { try { root.querySelector(".next").focus({ preventScroll: true }); } catch (_) {} }
  }
  // keyboard while the tour is open: Esc closes, arrows step, Tab stays in the card
  function onKey(e) {
    if (!root) return;
    if (e.key === "Escape") { if (!otherModalOpen()) { e.preventDefault(); e.stopPropagation(); end(); } return; }
    if (otherModalOpen()) return;   // R305: the arrows and Tab belong to the form behind the card
    const tip = root.querySelector(".tip");
    const inTip = tip.contains(document.activeElement);
    if (e.key === "ArrowRight" && !e.altKey) { e.preventDefault(); go(1); }
    else if (e.key === "ArrowLeft" && !e.altKey) { e.preventDefault(); go(-1); }
    else if (e.key === "Tab") {
      const btns = Array.prototype.filter.call(tip.querySelectorAll("button"), b => b.offsetParent && getComputedStyle(b).visibility !== "hidden");
      if (!btns.length) return;
      const k = btns.indexOf(document.activeElement);
      if (!inTip) { e.preventDefault(); btns[0].focus(); }
      else if (e.shiftKey && k <= 0) { e.preventDefault(); btns[btns.length - 1].focus(); }
      else if (!e.shiftKey && k === btns.length - 1) { e.preventDefault(); btns[0].focus(); }
    }
  }
  // Re-glue the spotlight to its target whenever the viewport OR layout changes
  // (page/inner scroll, resize, orientation change, pinch-zoom, sidebar collapse,
  // late-loading content) WITHOUT starting a new scroll — so it never fights the
  // user. Coalesced to one position() per animation frame.
  function onView() {
    if (document.hidden) { position(); return; }   // rAF is paused in background tabs
    if (rafPending) return; rafPending = true;
    requestAnimationFrame(() => { rafPending = false; position(); });
  }
  function observe(tgt) {
    if (!ro) return;
    ro.disconnect();
    ro.observe(document.documentElement);
    if (document.body) ro.observe(document.body);
    if (tgt) ro.observe(tgt);
  }

  // role-aware steps (need / uses) resolve their access first; plain steps start right away
  function start(customSteps, key) {
    if (!customSteps && !PT()) { ensureData(() => { if (PT()) start(null, key); }); return; }
    if (!customSteps) key = key || pageKey();
    const src = customSteps || pageSteps();
    const pending = (src || []).some((st) => st && toks(st.need).concat(toks(st.uses)).some((t) => !(t in access)));
    if (pending) { const seq = ++startSeq; prepare(src).then(() => { if (seq === startSeq) startNow(customSteps, key); }); return; }
    startSeq++; startNow(customSteps, key);
  }
  let startSeq = 0;
  function startNow(customSteps, key) {
    end();
    endKey = key || seenKey;
    // Keep every step this studio's plan allows; whether its target is on screen
    // is decided step by step as the tour moves (shown()), so an element that
    // renders a moment later is still visited and a hidden one is skipped.
    list = (customSteps || pageSteps()).filter(allowed);
    visCache = null;
    const first = nextShown(-1, 1);
    if (first < 0) { list = []; return false; }
    opener = document.activeElement && document.activeElement !== document.body ? document.activeElement : null;
    i = first;
    root = document.createElement("div");
    root.className = "htour";
    cards = cardsOn(); artAt = -1;
    root.innerHTML = cards
      ? `<div class="ring"></div><div class="arrow">▼</div>
      <div class="tip htc" role="dialog" aria-modal="false" aria-label="Guided tour" aria-describedby="htourS htourT htourD"><div class="tart" aria-hidden="true"></div><button type="button" class="tx" aria-label="Close the tour">×</button>
        <div class="tbody"><div class="tstep" id="htourS" aria-live="polite" aria-atomic="true"></div><h4 id="htourT"></h4><p id="htourD"></p>
        <div class="trow"><button type="button" class="skip">Skip tour</button><span class="tbar" aria-hidden="true"><i></i></span><span class="sp"></span>
        <button type="button" class="back">Back</button><button type="button" class="pri next">Next</button></div></div></div>`
      : `<div class="ring"></div><div class="arrow">▼</div>
      <div class="tip" role="dialog" aria-modal="false" aria-label="Guided tour" aria-describedby="htourS htourT htourD"><div class="tstep" id="htourS" aria-live="polite" aria-atomic="true"></div><h4 id="htourT"></h4><p id="htourD"></p>
        <div class="trow"><button type="button" class="skip">Skip tour</button><span class="sp"></span>
        <button type="button" class="back">Back</button><button type="button" class="pri next">Next →</button></div></div>`;
    document.body.appendChild(root);
    root.querySelector(".skip").onclick = end;
    if (cards) root.querySelector(".tx").onclick = end;
    root.querySelector(".back").onclick = () => go(-1);
    root.querySelector(".next").onclick = () => go(1);
    document.addEventListener("keydown", onKey, true);
    window.addEventListener("resize", onView);
    window.addEventListener("scroll", onView, true);   // capture inner-scroll containers too
    window.addEventListener("orientationchange", onView);
    if (window.visualViewport) { visualViewport.addEventListener("resize", onView); visualViewport.addEventListener("scroll", onView); }
    if (typeof ResizeObserver === "function") ro = new ResizeObserver(onView);
    place();
    // R305: over an open form the card never takes the cursor - the form's focus guard then pulled it to Close, so typed
    // letters were lost and the next space closed the form. Pressing the card's buttons leaves the cursor in the field too.
    root.querySelector(".tip").addEventListener("mousedown", (e) => { if (otherModalOpen()) e.preventDefault(); });
    if (!otherModalOpen()) { try { root.querySelector(".next").focus({ preventScroll: true }); } catch (e) {} }
    return true;
  }

  // R46 "Tour this page": this page's tour (the section on screen for Settings). When the page has
  // none, or nothing of it is on screen for this role / plan right now, the fallback list runs instead
  // (the app shell passes its generic tour), so the button never does nothing.
  function startPage(fallback, fallbackKey) {
    ensureData(() => {
      const src = pageSteps(), key = pageKey();
      const run = (s, k) => { const seq = ++startSeq; return prepare(s).then(() => seq === startSeq ? startNow(s, k) : true); };
      (src.length ? run(src, key) : Promise.resolve(false)).then((ok) => {
        if (!ok && fallback && fallback.length) run(fallback, fallbackKey || "helm_tour_shell");
      });
    });
  }
  // has this page's (section's) tour been seen on this device?
  function pageSeen() { try { return !!localStorage.getItem(pageKey()); } catch (_) { return false; } }

  // Pure positioning from the target's CURRENT rect — no scrolling. Safe to call
  // on every scroll/resize frame.
  function position() {
    if (!root) return;
    if (i >= list.length) { end(); return; }
    const step = list[i], el = pick(step), vr = el ? visibleRect(el) : null, tgt = vr ? el : null;
    const de = document.documentElement;
    const vw = de.clientWidth || window.innerWidth, vh = window.innerHeight || de.clientHeight;
    const ring = root.querySelector(".ring");
    const tip = root.querySelector(".tip"), arrow = root.querySelector(".arrow");
    const C = counter(i);
    const stepTxt = `Step ${C.n} of ${C.total}`, tsEl = root.querySelector(".tstep");
    if (tsEl.textContent !== stepTxt) tsEl.textContent = stepTxt;
    const W = wording(step);
    root.querySelector("h4").textContent = W.title;
    root.querySelector("p").textContent = (tgt || !step.sel) ? W.desc
      : W.desc + " (This part isn't shown at the current screen size — widen the window or open the menu to see it.)";
    root.querySelector(".back").style.visibility = C.first ? "hidden" : "visible";
    root.querySelector(".next").textContent = C.last ? "Done" : (cards ? "Next" : "Next →");
    if (cards) {   // R319: the picture for this step (drawn again - so it moves again - only when the step changes) + progress
      const bar = root.querySelector(".tbar i"); if (bar) bar.style.width = Math.round((C.n / Math.max(1, C.total)) * 100) + "%";
      if (artAt !== i) {
        artAt = i;
        root.querySelector(".tart").innerHTML = artHtml(artKind(step, C.first, C.last));
        tip.classList.remove("htc-in"); void tip.offsetWidth; tip.classList.add("htc-in");
      }
    }
    tip.style.width = Math.min(cards ? 340 : 320, vw - 24) + "px";
    if (cards) tip.classList.remove("htc-short");   // R319: measure with the full picture, every time
    tip.style.maxHeight = "";   // measure the card's natural height, then let layout() shrink it if needed
    const L = layout(vr, vw, vh, tip.offsetWidth, tip.offsetHeight, step.side);
    tip.style.maxHeight = L.tip.maxHeight ? L.tip.maxHeight + "px" : "";
    if (cards) tip.classList.toggle("htc-short", !!L.tip.maxHeight);   // R319: a squeezed card keeps a short picture
    if (!L.ring) {
      // no visible target (hidden at this size, or scrolled out of view): dim the
      // page and collapse the ring instead of outlining the wrong spot
      ring.style.left = (vw / 2) + "px"; ring.style.top = (vh / 2) + "px";
      ring.style.width = "0px"; ring.style.height = "0px"; ring.style.borderWidth = "0px";
    } else {
      ring.style.borderWidth = "";
      ring.style.left = L.ring.left + "px"; ring.style.top = L.ring.top + "px";
      ring.style.width = L.ring.width + "px"; ring.style.height = L.ring.height + "px";
    }
    if (!L.arrow) arrow.style.display = "none";
    else {
      arrow.style.display = "";
      arrow.textContent = L.arrow.glyph;
      arrow.style.left = L.arrow.left + "px"; arrow.style.top = L.arrow.top + "px";
    }
    tip.style.left = L.tip.left + "px"; tip.style.top = L.tip.top + "px";
  }

  // R157: a target clipped by a sideways-scrolling bar (top-bar items on a landscape phone) is scrolled to the middle
  // of that bar - instantly, block:"nearest" so the page itself does not jump - BEFORE it is measured. A no-op when the
  // target is not inside such a bar or is already fully inside it (so desktop is unchanged).
  function revealInXScroller(t) {
    try {
      const vw = document.documentElement.clientWidth || window.innerWidth;
      const a = xScroller(t, vw); if (!a) return false;
      const r = t.getBoundingClientRect(), ar = a.getBoundingClientRect();
      if (r.left >= Math.max(0, ar.left) - 0.5 && r.right <= Math.min(vw, ar.right) + 0.5) return false;
      t.scrollIntoView({ block: "nearest", inline: "center", behavior: "auto" });
      return true;
    } catch (_) { return false; }
  }

  // r20 (live QA): a target inside a scrolled box (the sidebar list after you scrolled it) was ringed at its visible
  // 18px sliver. Bring it fully inside its nearest scrolling ancestor first - instantly, the box only - before the
  // page-level scrollIntoView below. A no-op when the target already fits.
  function revealInScroller(t) {
    try {
      for (let a = t.parentElement; a && a !== document.body && a !== document.documentElement; a = a.parentElement) {
        const cs = getComputedStyle(a);
        if (!/(auto|scroll)/.test(cs.overflowY) || a.scrollHeight <= a.clientHeight + 1) continue;
        const r = t.getBoundingClientRect(), ar = a.getBoundingClientRect(), pad = 12;
        if (r.height + 2 * pad > ar.height) return;
        if (r.top < ar.top + pad) a.scrollTop -= (ar.top + pad - r.top);
        else if (r.bottom > ar.bottom - pad) a.scrollTop += (r.bottom - (ar.bottom - pad));
        return;
      }
    } catch (_) {}
  }

  function place() {
    if (!root) return;
    if (i >= list.length) { end(); return; }
    const tgt = pick(list[i]), seq = ++placeSeq;
    visCache = null;
    tuckRail(!(tgt && tgt.closest && tgt.closest("#hbRail")));
    openRail(!!(tgt && tgt.closest && tgt.closest("#hbRail")));
    observe(tgt);
    let moving = false;
    if (tgt) {
      revealInScroller(tgt);
      // Scroll the target into view BEFORE measuring (only when not already fully on screen).
      revealInXScroller(tgt);   // R157: a top-bar item scrolled out of a sideways toolbar (landscape phone)
      const r = tgt.getBoundingClientRect();
      const vr = visibleRect(tgt);   // also catches a pill clipped inside a scrolling nav bar
      if (!vr || vr.width < r.width - 1 || vr.height < r.height - 1 ||
          r.top < 0 || r.bottom > window.innerHeight || r.left < 0 || r.right > window.innerWidth) {
        const reduce = window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches;
        const smooth = !(reduce || document.hidden);
        tgt.scrollIntoView({ block: "center", inline: "center", behavior: smooth ? "smooth" : "auto" });
        moving = smooth;
      }
    }
    // While the page scrolls the target into view the card + arrow stay hidden
    // (the ring stays glued to the target), so the card never flies across the
    // screen; it appears once the target has stopped moving.
    root.classList.toggle("htour-moving", moving);
    let replayed = false;
    const reveal = () => {
      if (!root || seq !== placeSeq) return; position();
      // R319: the card was hidden while the page scrolled - play its picture again now that it shows
      if (cards && moving && !replayed) { replayed = true; const tp = root.querySelector(".tip"); tp.classList.remove("htc-in"); void tp.offsetWidth; tp.classList.add("htc-in"); }
      root.classList.remove("htour-moving");
    };
    if (moving) setTimeout(reveal, 1200);   // safety net: rAF is throttled in background tabs
    // Position IMMEDIATELY so the ring is never left stranded, even where rAF is
    // throttled (a backgrounded tab) or the scroll jumps instantly. Then REFINE as
    // the smooth scroll progresses: the 'scroll' listener re-glues on every scroll
    // event, and the rAF settle below repositions once the rect stops moving
    // (3 stable frames, ~1s cap). position() is idempotent.
    position();
    if (!tgt) return;
    let lastTop = NaN, stable = 0, frames = 0;
    (function settle() {
      if (!root || seq !== placeSeq) return;
      const top = tgt.getBoundingClientRect().top;
      if (Math.abs(top - lastTop) < 0.5) { if (++stable >= 3) { position(); return reveal(); } }
      else { stable = 0; }
      lastTop = top;
      if (++frames > 60) { position(); return reveal(); }   // ~1s hard cap (60 frames)
      requestAnimationFrame(settle);
    })();
  }

  // another dialog (BPUI overlay, app modal) owns Escape while it is open
  function otherModalOpen() {
    try { return Array.prototype.some.call(document.querySelectorAll('.bpui-overlay, .modal:not([hidden]), .ov, .lightbox, [aria-modal="true"]:not([hidden])'),
      m => !m.closest(".htour") && !!present(m)); }
    catch (e) { return false; }
  }

  /* ---- mount: reuse #helpBtn if present, else a floating button ------- */
  function mount() {
    if (!PT()) return;   // page-tours.js is included just before tour.js wherever a page has its own button
    if (!pageSteps().length) return;   // engine-only page: the page wires its own button
    const ent = pageEntry();
    if (ent && ent.signedIn) {   // client-facing page (the booklet): the button only for a signed-in studio member
      let n = 0;
      (function wait() {
        let u = null; try { const A = window.BPStore && window.BPStore.auth; u = A && typeof A.user === "function" ? A.user() : null; } catch (_) { u = null; }
        // R290 (app audit #33): only once the page shows something the tour points at - the booklet's error page
        // ("This link isn't available") showed a "? Tour" that had nothing to tour
        if (u && pageSteps().some((st) => st && st.sel && pick(st))) { mountButton(); return; }
        if (++n < 40) setTimeout(wait, 250);
      })();
      return;
    }
    mountButton();
  }
  function mountButton() {
    // R325: never on a "page not found" screen (HQ shows one to anyone who is not HQ staff) - nothing to tour there
    const nf = document.getElementById("vNotFound"); if (nf && !nf.hidden) return;
    const existing = document.getElementById("helpBtn");
    if (existing) { existing.addEventListener("click", () => start()); }
    else {
      const fab = document.createElement("button");
      fab.className = "htour-fab"; fab.type = "button";
      fab.textContent = "? Tour"; fab.title = "Tour this page: a quick walk through what is on it";
      fab.setAttribute("aria-label", "Tour this page");
      fab.addEventListener("click", () => start());
      document.body.appendChild(fab);
    }

    // form coaching: when this page's create-modal opens, run the field tour once
    const form = FORMS[page + ".html"] || FORMS[page];
    if (form) {
      const btn = document.querySelector(form.trigger);
      if (btn) btn.addEventListener("click", () => {
        try { if (localStorage.getItem(form.key)) return; } catch (_) {}
        // wait for the modal to actually render, then coach the fields
        setTimeout(() => {
          const m = present(form.modal); if (!m) return;
          start(form.steps, form.key);
          // the field coach belongs to the modal: stop it as soon as the modal closes (save/cancel),
          // so it never lingers over the board or another dialog
          const mine = root;
          if (typeof MutationObserver === "function") {
            const mo = new MutationObserver(() => { if (root !== mine) { mo.disconnect(); return; } if (!present(form.modal)) { mo.disconnect(); end(); } });
            mo.observe(m, { attributes: true, attributeFilter: ["hidden", "class", "style"] });
          }
        }, 300);
      });
    }

    // NOTE: inner feature pages no longer auto-start a tour. The guided tour
    // auto-runs only on the dashboard (dashboard.html) at first login/signup. Every
    // page still exposes the manual "? Tour" button/FAB (see mount above), so
    // users can launch the tour on demand whenever they need it. (seenKey kept
    // for the form-coaching hints above, which remain click-triggered.)
  }

  window.HelmTour = { start, startPage, pageSeen, end, can, prepare, wording, get hasSteps() { return pageSteps().length > 0; },
    get page() { return page; }, get section() { return pageSection(); }, get seenKey() { return pageKey(); },
    _layout: layout, _artKind: artKind, _artHtml: artHtml, _ARTS: ARTS, _present: present, _pick: pick, get _steps() { const P = PT(); return P ? P.TOURS : {}; },
    _shown: (stepsList) => { const keep = list; list = stepsList || []; try { return shown(); } finally { list = keep; } },
    _state: () => ({ i, list }) };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mount);
  else mount();
})();

/* CSP: style-src-elem carries no 'unsafe-inline', so runtime CSS goes through a
   constructable stylesheet (CSSOM — not an inline <style>, not governed by CSP).
   Falls back to a <style> element only on browsers without adoptedStyleSheets. */
function __helmAdoptCss(doc, css) {
  try {
    var W = doc.defaultView || window;
    if (W.CSSStyleSheet && "adoptedStyleSheets" in doc && "replaceSync" in W.CSSStyleSheet.prototype) {
      var sh = new W.CSSStyleSheet(); sh.replaceSync(css);
      doc.adoptedStyleSheets = Array.prototype.slice.call(doc.adoptedStyleSheets).concat([sh]);
      return true;
    }
  } catch (e) {}
  var st = doc.createElement("style"); st.textContent = css;
  (doc.head || doc.documentElement).appendChild(st);
  return true;
}
