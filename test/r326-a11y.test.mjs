// r326-a11y.test.mjs - R326 (round-2 E2E, devices + accessibility + roles + e-mail layout): source checks and small
// logic tests for the a11y group fixes. No browser, no network.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
const root = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };

const lum = (h) => { const c = [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255).map((v) => v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4); return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; };
const ratio = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };

await t('DEVICES_A11Y-01: the phone price bar hides while typing (keyboard classes + focused text field)', () => {
  const css = r('flow-polish.css');
  assert.match(css, /html\.hb-kb #mPriceBar, body\.hmn-kb #mPriceBar\{display:none!important\}/);
  assert.match(css, /body:has\(:is\(input:not\(\[type=checkbox\][^)]*\),textarea,\[contenteditable="true"\]\):focus\) #mPriceBar\{display:none!important\}/);
  // the flow page itself is untouched for this fix: the bar keeps its id
  assert.match(r('flow.html'), /<div class="mbar" id="mPriceBar"/);
});

await t('DEVICES_A11Y-02: touch screens get "Tap a tool to add it" (builder, capture and try are in sync)', () => {
  for (const f of ['builder.html', 'capture.html', 'try.html']) {
    const h = r(f);
    assert.match(h, /<span class="hint-txt"><span class="hint-mouse">Click or drag a tool onto the floor\.<\/span><span class="hint-touch">Tap a tool to add it\.<\/span><\/span>/, f);
  }
  const css = r('builder.css');
  assert.match(css, /\.hint-txt \.hint-touch\{display:none\}/);
  assert.match(css, /@media \(hover:none\) and \(pointer:coarse\)\{\.hint-txt \.hint-mouse\{display:none\}\.hint-txt \.hint-touch\{display:inline\}\}/);
  assert.match(r('page-tours.js'), /Drag any item onto the floor, or click \/ tap it: it lands/);
});

await t('DEVICES_A11Y-04: bell badge, search shortcut, list end and date placeholder reach 4.5:1', () => {
  assert.ok(ratio('#ffffff', '#c9373c') >= 4.5 && ratio('#5f6f69', '#ffffff') >= 4.5 && ratio('#5f6f69', '#f5f7fc') >= 4.5);
  const sa = r('store-api.js');
  assert.match(sa, /\.bpb-dot\{[^"]*background:#c9373c;color:#fff;/);
  assert.match(sa, /"\.bpui-pager \.bpui-pager-end\{font-size:12px;color:#5f6f69\}"/);
  assert.match(r('client-api.js'), /"\.bpui-pager \.bpui-pager-end\{font-size:12px;color:#5f6f69\}"/);
  assert.match(r('shell-b.css'), /\.hb-badge \{ background: #c9373c; color: #fff; \}/);
  assert.match(r('studio-search.js'), /\.hss-kbd\{[^"]*color:#5f6f69;/);
  const sb = r('shell-b-style.css').split('\n').find((l) => l.includes('.hss-trig.hb-hint .hss-kbd {'));
  assert.ok(sb && /color: #5f6f69;/.test(sb) && !/opacity: \.85/.test(sb));
  assert.match(r('ui-pickers.css'), /\.uip-date-face\.uip-empty \.uip-date-text \{ color: #5f6f69; \}/);
});

await t('DEVICES_A11Y-05: named hint button, no stray roles, charts as groups, notices + steps with a role', () => {
  const pv = r('shell-b-privacy.js');
  assert.match(pv, /chip\.setAttribute\("aria-label", "Amounts hidden \\u2014 tap the eye to show"\)/);
  assert.doesNotMatch(pv, /chip\.setAttribute\("role", "status"\)/);
  const st = r('studio-templates.js');
  assert.match(st, /id: "st_saveBtn", hidden: true,/); assert.match(st, /id: "st_mgrBtn", hidden: true,/);
  const ic = r('insights-costs.js');
  assert.equal((ic.match(/role: "group", "aria-label": "(Revenue|Cost)/g) || []).length, 3);
  assert.doesNotMatch(ic, /role: "img", "aria-label": "(Revenue|Cost)/);
  const au = r('auth-ui.js');
  assert.match(au, /class: "hau-notes is-inline", role: "region", "aria-label": "Notices"/);
  assert.match(au, /class: "hau-notes", role: "region", "aria-label": "Notices"/);
  assert.match(r('monitor.js'), /h\("span", \{ cls: "mon-steps", role: "img", label: "Progress: " \+ s\.label \}\)/);
});

await t('DEVICES_A11Y-07: 24px checkboxes and taller inline link taps on touch screens', () => {
  const css = r('theme.css');
  assert.match(css, /input\[type="checkbox"\], input\[type="radio"\] \{ min-width: 24px; min-height: 24px; \}/);
  assert.match(css, /\.crumb a, a\.qcode \{ padding-block: 10px; \}/);
});

await t('DEVICES_A11Y-08: bigger search close button; focus falls back to the visible search button', () => {
  const s = r('studio-search.js');
  assert.match(s, /@media \(pointer:coarse\),\(max-width:600px\)\{button\.hss-x\{min-width:44px;height:40px\}\}/);
  assert.match(s, /const t = returnTarget\(r\);/);
  // run the fallback picker on a tiny fake document
  const src = s.slice(s.indexOf('  function visibleEl(n)'), s.indexOf('    return null;', s.indexOf('  function returnTarget(r)')) + '    return null;\n  }'.length);
  const mk = (vis) => ({ focus() {}, offsetParent: vis ? {} : null, getClientRects: () => (vis ? [1] : []) });
  const body = mk(true), trig = mk(true), hidden = mk(false);
  const doc = { body, documentElement: {}, contains: () => true, getElementById: (id) => (id === 'hssTrigger' ? trig : null), querySelectorAll: () => [] };
  const ctx = { doc }; vm.runInNewContext(src + '\nthis.rt = returnTarget;', ctx);
  assert.equal(ctx.rt(body), trig, 'body -> search button');
  assert.equal(ctx.rt(hidden), trig, 'hidden opener -> search button');
  const opener = mk(true); assert.equal(ctx.rt(opener), opener, 'a visible opener keeps focus');
});

await t('DEVICES_A11Y-09: the trial strip goes after the skip link (skip link stays the first Tab stop)', () => {
  const s = r('trial.js');
  assert.match(s, /var skipL = doc\.querySelector\("body > \.skip-link, body > a\[href='#main'\]"\);/);
  assert.match(s, /doc\.body\.insertBefore\(bar, skipL \? skipL\.nextSibling : doc\.body\.firstChild\);/);
});

await t('DEVICES_A11Y-11: account + bell names start with their visible text', () => {
  const au = r('auth-ui.js');
  const fn = au.slice(au.indexOf('  function avLabel(m)'), au.indexOf('\n', au.indexOf('  function avLabel(m)')));
  const ctx = {}; vm.runInNewContext(fn + '\nthis.f = avLabel;', ctx);
  assert.equal(ctx.f({ initials: 'KG', name: 'Koushik Goud' }), 'KG, open profile menu for Koushik Goud');
  assert.equal(ctx.f({ initials: '', name: 'X' }), 'Open profile menu for X');
  assert.ok(!/"aria-label": "Open profile menu for "/.test(au) && !/setAttribute\("aria-label", "Open profile menu for "/.test(au));
  const sa = r('store-api.js');
  assert.match(sa, /total > 9 \? `9\+ unread notifications \(\$\{total\}\)` : `\$\{total\} unread notification\$\{total === 1 \? "" : "s"\}`/);
  // review fix: the tooltip is its own statement again (it was swallowed by a // comment on the same line)
  assert.match(sa, /\n\s+btn\.title = total > 0 \? `\$\{total\} unread notification\$\{total === 1 \? "" : "s"\}` : "Notifications";/);
  assert.doesNotMatch(sa, /\/\/[^\n]*btn\.title = total/);
  const line = sa.slice(sa.indexOf('btn.setAttribute("aria-label", total > 0 ? (total > 9'), sa.indexOf('\n', sa.indexOf('btn.setAttribute("aria-label", total > 0 ? (total > 9')));
  const bc = { btn: { attrs: {}, setAttribute(k, v) { this.attrs[k] = v; } } };
  for (const [total, want] of [[1, '1 unread notification'], [3, '3 unread notifications'], [12, '9+ unread notifications (12)'], [0, 'Notifications']]) {
    vm.runInNewContext('var total = ' + total + ';' + line, bc); assert.equal(bc.btn.attrs['aria-label'], want);
  }
});

await t('ROLES-05: the older header nav follows the same access check as the left menu', () => {
  const s = r('shell-b.js');
  assert.match(s, /safe\(gateOldNav\);/);
  assert.match(s, /document\.querySelectorAll\("nav\.nav a\[href\]"\)/);
  assert.match(s, /navCan\(area\)\.then\(function \(ok\) \{ if \(ok === false\) \{ a\.hidden = true; a\.style\.setProperty\("display", "none"\); \} \}\)/);
  const src = s.slice(s.indexOf('  var OLD_NAV_AREA'), s.indexOf('  function gateOldNav()'));
  const ctx = {}; vm.runInNewContext(src + '\nthis.f = oldNavArea;', ctx);
  assert.equal(ctx.f('control.html'), 'controls'); assert.equal(ctx.f('/builder'), 'quotes|layouts'); assert.equal(ctx.f('builder.html?new=1'), 'quotes|layouts');
  assert.equal(ctx.f('quotes.html'), 'quotes'); assert.equal(ctx.f('onboarding.html'), 'controls'); assert.equal(ctx.f('insights.html'), 'insights');
  assert.equal(ctx.f('dashboard.html'), null, 'Home stays'); assert.equal(ctx.f('chat.html'), null, 'Chat stays (open to everyone)');
});

await t('ROLES-05 review: a link is hidden only on a real "no"; a failed check or no BPStore.auth keeps it; builder = quotes OR layouts', async () => {
  const s = r('shell-b.js');
  const src = s.slice(s.indexOf('  function navCan(area) {'), s.indexOf('\n  }\n', s.indexOf('  function navCan(area) {')) + 4);
  const run = (auth) => { const ctx = { window: {}, Promise }; ctx.window.BPStore = auth === undefined ? undefined : { auth }; ctx.BPStore = ctx.window.BPStore;
    vm.runInNewContext(src + '\nthis.f = navCan;', ctx); return ctx.f; };
  assert.equal(await run(undefined)('quotes'), null, 'BPStore missing: keep the link');
  assert.equal(await run(null)('quotes'), null, 'BPStore.auth missing: keep the link');
  assert.equal(await run({ canView: () => Promise.reject(new Error('net')) })('quotes'), null, 'the check failed: keep the link');
  assert.equal(await run({ canView: () => { throw new Error('x'); } })('quotes'), null, 'the check threw: keep the link');
  assert.equal(await run({ canView: async () => false })('quotes'), false, 'a real no: hide');
  assert.equal(await run({ canView: async () => true })('quotes'), true);
  const only = (yes) => ({ canView: async (a) => a === yes });
  assert.equal(await run(only('layouts'))('quotes|layouts'), true, 'builder opens with Layouts alone');
  assert.equal(await run(only('quotes'))('quotes|layouts'), true, 'builder opens with Quotes alone');
  assert.equal(await run(only('none'))('quotes|layouts'), false, 'neither: hide');
  assert.equal(await run({ canView: async (a) => (a === 'quotes' ? false : Promise.reject(new Error('x'))) })('quotes|layouts'), null, 'one no + one failed: keep');
});

await t('ROLES-09: no "No access" KPI tiles; money + live calls only for roles the server allows', () => {
  const d = r('shell-b-dash.js');
  assert.doesNotMatch(d, /sub: "No access to quotes"/);
  assert.match(d, /else kpiHide\(tiles\[1\]\);/); assert.match(d, /else kpiHide\(tiles\[2\]\);/);
  assert.match(d, /var vFin = !signedOut && \(await canView\("finance"\)\);/);
  assert.match(d, /money: \(vQuotes \|\| vFin\) && !signedOut && S\(\)\.dashboard/);
  const lb = r('live-board.js');
  const fn = lb.slice(lb.indexOf('  function mayReadLive('), lb.indexOf('  function liveAccess()'));
  const ctx = {}; vm.runInNewContext(fn + '\nthis.f = mayReadLive;', ctx);
  assert.equal(ctx.f('sales', { staff: false, calendar: false, quotes: false }), false);
  assert.equal(ctx.f('sales', { quotes: true }), true);
  assert.equal(ctx.f('crew', { staff: true, calendar: true, quotes: true }), false);
  assert.equal(ctx.f('worker', { calendar: true }), false);
  assert.equal(ctx.f('manager', { calendar: true }), true);
  assert.match(lb, /if \(!ok\) \{ stopped = true; if \(timer\) clearInterval\(timer\); busy = false; render\(null\); return; \}/);
});

await t('MAIL_INPUTS-01: e-mail cells wrap long addresses / words (light-only, no dark CSS)', async () => {
  const L = await import('../supabase/functions/_shared/email-layout.mjs');
  assert.equal(L.WRAP, 'word-break:break-word;overflow-wrap:anywhere;-ms-word-break:break-all;');
  assert.ok(L.para('x').includes(L.WRAP) && L.strong('x').includes(L.WRAP) && L.h1('x').includes(L.WRAP) && L.note('x').includes(L.WRAP));
  const f = L.facts([['Email', 'priya.sharma.events.manager@auroraeventsandweddings.co.in']]);
  assert.equal((f.match(/overflow-wrap:anywhere/g) || []).length, 2, 'label + value cells');
  const { designFromText } = await import('../supabase/functions/_shared/email-from-text.mjs');
  const html = designFromText('Hi', 'Hi Priya,\n\nVenue: SriVenkateswaraGrandConventionHallKalyanaMandapam\nEmail: priya.sharma.events.manager@auroraeventsandweddings.co.in\n\nA plain paragraph.', { app: 'https://www.helm.events' });
  assert.ok((html.match(/overflow-wrap:anywhere/g) || []).length >= 4);
  assert.doesNotMatch(root('supabase/functions/_shared/email-layout.mjs') + root('supabase/functions/_shared/email-from-text.mjs'), /prefers-color-scheme/);
  for (const tpl of ['confirm-signup', 'reset-password', 'invite-user']) assert.match(root('docs/ops/email-templates/' + tpl + '.html'), /overflow-wrap:anywhere/, tpl);
});

console.log(`r326-a11y: ${n} checks passed`);
