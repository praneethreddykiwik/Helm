// R290: public website polish (WEBSITE-AUDIT-PUBLIC.md) - source checks.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const r = (f) => readFileSync(new URL("../" + f, import.meta.url), "utf8");
const p = (f) => r("public/" + f);
let n = 0; const t = (name, fn) => { fn(); n++; console.log("ok - " + name); };
const rule = (css, sel) => { const i = css.indexOf(sel + "{") >= 0 ? css.indexOf(sel + "{") : css.indexOf(sel + " {"); assert.ok(i >= 0, sel); return css.slice(i, css.indexOf("}", i) + 1); };

t("pricing: cards centre for 2 or 3 live plans; owner removed the proposal banner; no role count", () => {
  const css = p("marketing-pricing.css"), html = p("pricing.html");
  assert.match(css, /\.pr-grid \{[^}]*repeat\(auto-fit, minmax\(0, 340px\)\)[^}]*justify-content: center/);
  assert.match(css, /\.pr-grid > \[hidden\] \{ display: none; \}/);
  assert.doesNotMatch(html, /class="pr-note"/);
  assert.doesNotMatch(css, /\.pr-note/);
  assert.doesNotMatch(html, /10 built-in roles/);
  assert.match(html, /Everything in Starter, the same tools/);   // R307: Starter has roles, inventory and the portal too; team size is the difference
  for (const c of ["starter", "studio", "enterprise"]) assert.ok(html.includes('data-plan="' + c + '"'), c);
});
t("heading full stops sit tight (no 'size .' gap)", () => {
  assert.match(p("marketing-features.css"), /\.mf-dot\{margin-left:-\.12em\}/);
  assert.ok(p("pricing.html").includes('studios of every size<span class="mf-dot">.</span></em>'));
  assert.ok(p("about.html").includes('event management<span class="mf-dot">.</span></em>'));
  assert.ok(p("services.html").includes('cover a piece<span class="mf-dot">.</span> Helm'));
});
t("footer e-mails never split mid-word; wider contact column", () => {
  for (const f of ["home.css", "legal.css"]) {
    const css = p(f);
    assert.match(css, /\.foot \.fgr a\[href\^="mailto:"\]\{overflow-wrap:normal;word-break:normal\}/, f);
    assert.match(css, /\.fgr\{display:grid;grid-template-columns:1\.5fr repeat\(3,1fr\) 1\.4fr;gap:30px\}/, f);
  }
  assert.match(p("index.html"), /notifications<wbr>@helm\.events<\/a>/);
  assert.match(p("terms.html"), /notifications<wbr>@helm\.events<\/a>/);
});
t("one footer on the marketing pages, one copyright line everywhere", () => {
  const sf = p("site-footer.css");
  assert.match(sf, /\.sfoot \.sfoot-grid a\[href\^="mailto:"\]\{overflow-wrap:normal;word-break:normal\}/);
  for (const f of ["pricing", "about", "services", "contact-sales", "suggest"]) {
    const h = p(f + ".html");
    assert.ok(h.includes('<footer class="sfoot">'), f);
    assert.ok(h.includes('href="/site-footer.css?v='), f + " loads site-footer.css");
    assert.ok(!h.includes('class="cs-foot"') && !h.includes('class="flinks"'), f + " old footer gone");
    assert.ok(h.includes("© 2026 Helm Events, a product of Kiwik Consulting Services. All rights reserved."), f);
  }
  for (const f of ["index", "terms", "privacy", "subprocessors", "try"]) assert.match(p(f + ".html"), /(©|&copy;) (<span id="yr">)?2026(<\/span>)? Helm Events, a product of Kiwik Consulting Services\. All rights reserved\./, f);
  for (const f of ["index", "pricing", "about", "services", "contact-sales", "suggest", "terms"]) {
    const h = p(f + ".html");
    assert.ok(!/© Helm\. All rights reserved|© Helm Events<\/span>|Helm, a product of Kiwik/.test(h), f + " no old copyright");
  }
});
t("/try phone: the 2D/3D/Measure bar sits above the legal text (safe-area aware)", () => {
  const css = p("try.css");
  assert.match(css, /\.try-modes\{top:auto;bottom:calc\(62px \+ env\(safe-area-inset-bottom\)\)/);
  assert.match(css, /\.try-legal\{left:10px;right:10px;bottom:calc\(4px \+ env\(safe-area-inset-bottom\)\)/);
});
t("/services phone table: Helm column pinned right with a scroll shadow", () => {
  assert.match(p("marketing-features.css"), /@media \(max-width:700px\)\{[\s\S]*\.mf-cmp \.mf-h\{position:sticky;right:0;[^}]*box-shadow/);
});
t("enquiry 'not available': branded centred card, Helm font, a way home, never says why", () => {
  const h = p("enquiry.html"), js = p("enquiry.js"), css = p("enquiry.css");
  assert.ok(h.includes('href="/fonts/g/plus-jakarta-sans-879c6e23.css"'));
  assert.match(h, /<p class="eq-brand" id="eq-brand" hidden><img src="\/brand\/helm-logo-emerald\.svg/);
  assert.match(h, /<p class="eq-out" id="eq-out" hidden><a class="eq-btn eq-btn-link" href="\/">Go to helm\.events<\/a><\/p>/);
  assert.match(js, /function closed\(title, msg\) \{[^}]*\$\("eq-brand"\)\.hidden = false; \$\("eq-out"\)\.hidden = false;/);
  assert.match(css, /body\{[^}]*font:400 16px\/1\.6 "Plus Jakarta Sans"/);
  assert.match(css, /body\.eq-is-closed \.eq-wrap\{align-items:center\}/);
  assert.doesNotMatch(js, /closed\([^)]*(paused|switched off|disabled|turned off)/i);
});
t("unsubscribe + demo use the Helm font; buttons have valid font rules", () => {
  assert.match(p("unsubscribe.css"), /font:400 16px\/1\.6 "Plus Jakarta Sans"/);
  assert.ok(p("unsubscribe.html").includes("/fonts/g/plus-jakarta-sans-879c6e23.css"));
  assert.doesNotMatch(p("unsubscribe.css"), /font:\d[^;]*inherit/);
  assert.doesNotMatch(p("contact-sales.css"), /font:\d[^;]*inherit/);
  assert.match(p("demo.css"), /--font:"Plus Jakarta Sans"/);
  assert.ok(p("demo.html").includes("/fonts/g/plus-jakarta-sans-879c6e23.css") && !p("demo.html").includes("ibm-plex-sans"));
  assert.match(p("demo.html"), /<a class="dm-logo" href="\/" aria-label="Helm home"><img src="\/brand\/helm-logo-emerald\.svg/);
});
t("demo dates are relative to today; month labels are HTML (not squashed SVG text)", () => {
  const js = p("demo.js");
  assert.doesNotMatch(js, /'2026-1[01]-\d\d'|November 2026|Nov 2026/);
  assert.match(js, /var E1 = addDays\(TODAY, 5\); while \(E1\.getDay\(\) !== 6\) E1 = addDays\(E1, 1\);/);
  assert.match(js, /date: isoOf\(E1\), guests: 320/);
  assert.match(js, /head\('Calendar · ' \+ MONTH\[mo\] \+ ' ' \+ y,/);
  assert.doesNotMatch(js, /s\('text'/);
  assert.match(p("demo.css"), /\.dm-chart-x span \{ position: absolute;/);
});
t("404 shows the HELM wordmark, not the old 'Event Management Platform' lockup", () => {
  const h = p("404.html");
  assert.doesNotMatch(h, /Event Management Platform/);
  assert.match(h, /<a class="logo" href="\/" aria-label="Helm home"><img class="nf-lockup" src="\/brand\/helm-logo-emerald\.svg/);
});
t("client pages: Privacy link in brand emerald; sales/suggestion buttons green", () => {
  assert.match(p("public-pages-v2.css"), /footer a\[href="\/privacy"\]:not\(\[class\]\) \{ color:#047857;/);
  assert.match(rule(p("contact-sales.css"), ".cs-btn"), /background:var\(--acc\)/);
});
t("no purple on the home page crew avatars", () => {
  assert.doesNotMatch(p("home.css"), /#6b4fbb/i); assert.match(p("home.css"), /\.a2\{background:#2f8f6b\}/);
});
t("tap targets: login Home link whole, consent rows 44px on phones, legal contents rows 44px", () => {
  const v2 = p("public-v2.css");
  assert.match(v2, /\.card \.foot a\[href="\/"\]\{white-space:nowrap\}/);
  assert.match(v2, /@media \(max-width:720px\)\{ label\.agree, label\.rfs-consent \{ min-height:44px;/);
  assert.match(rule(p("contact-sales.css"), ".cs-consent"), /min-height:44px/);
  assert.match(p("legal.css"), /\.lg-toc a\{min-height:44px;display:flex;align-items:center;padding:6px 10px\}/);
});
t("invitation error states credit Helm with a link home; /status and /health go to the health JSON", () => {
  assert.equal((p("invite.html").match(/<p class="state-foot"><a href="\/"/g) || []).length, 2);
  const v = JSON.parse(r("vercel.json"));
  for (const s of ["/status", "/health"]) assert.ok(v.redirects.some((x) => x.source === s && x.destination === "/api/health" && x.statusCode === 302), s);
});
t("wide legal tables become cards on desktop too", () => {
  assert.match(p("legal.css"), /\.lg-table:has\(thead th:nth-child\(5\)\) tr\{display:grid;grid-template-columns:repeat\(2,minmax\(0,1fr\)\)/);
});
console.log("r290-public-polish: " + n + " checks passed");
