// R329: pre-release regression findings (round-4 lab run, 30 Dec 2026). Static checks + small runtime checks of the shared
// date window check. The database side (0503) is proven by tests/db/r329-regression-0503.sql (run-all.sh).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };
const store = rd('public/store-api.js'), ev = rd('public/event.html'), cal = rd('public/calendar.html');

// ---- 1  event date box: a refused / cleared box never saves --------------------------------------------------------------------
// the shared window check, run for real: the date hardener's helpers lifted out of store-api.js with a fixed "today"
function windowCheck(today) {
  const a = store.indexOf('  var DATE_MIN = "2000-01-01"'), b = store.indexOf('  function hardenDate(el) {');
  assert.ok(a > 0 && b > a, 'hardener helpers found');
  const g = {};
  const BPStore = { todayLocal: () => today, fmtStudioDate: (v) => 'D' + v };
  const negs = []; const negHint = (el, text) => negs.push(text);
  new Function('global', 'BPStore', 'negHint', store.slice(a, b))(g, BPStore, negHint);
  return { W: g.HelmDateWindow, negs };
}
const box = (attrs, defaultValue = '') => ({ defaultValue, getAttribute: (k) => (k in attrs ? attrs[k] : null), hasAttribute: (k) => k in attrs });
t('1 the shared date window check: a past / far-future event date is refused, today .. +5 years and the saved value pass', () => {
  const { W, negs } = windowCheck('2026-12-30');
  assert.equal(typeof W.check, 'function'); assert.equal(typeof W.say, 'function');
  const evBox = box({ 'data-min-today': '' }, '2027-01-20');
  assert.match(W.check(evBox, '2026-12-22'), /^Pick a date between D2026-12-30 and D2031-12-30$/);
  assert.match(W.check(evBox, '2032-01-01'), /^Pick a date between/);
  assert.equal(W.check(evBox, '2026-12-30'), '');
  assert.equal(W.check(evBox, '2027-01-24'), '');
  assert.equal(W.check(box({ 'data-min-today': '' }, '2025-03-01'), '2025-03-01'), '', 'an old saved date is kept');
  assert.match(W.check(evBox, ''), /^Pick a date/, 'an empty value is never "fine to save"');
  assert.match(W.check(box({ 'data-date-window': 'recent' }), '2020-01-01'), /^Pick a date between D2024-12-30 and D2027-12-30$/);
  assert.equal(W.check(box({ min: '2026-01-01', max: '2026-12-31' }), '2026-06-01'), '', 'a field\'s own min / max win');
  W.say(evBox, 'msg'); assert.deepEqual(negs, ['msg']);
});
t('1 the hardener keeps a value the page put back (the box\'s saved value=) - no clear / re-dispatch loop', () => {
  assert.match(store, /if \(el\.defaultValue && v === el\.defaultValue\) return false;/);
  assert.match(store, /global\.HelmDateWindow = \{ check: dateRefusal, say:/);
});
t('1 event.html commitDate: checks the window BEFORE saving, puts the stored date back, never sends null', () => {
  const i = ev.indexOf('const commitDate=(fromBlur)=>{'), j = ev.indexOf('di.addEventListener("change",()=>commitDate(false));');
  assert.ok(i > 0 && j > i); const c = ev.slice(i, j);
  assert.match(c, /const why=window\.HelmDateWindow \? HelmDateWindow\.check\(di,raw\) : "";\s*if\(why\) return putBack\(why\);\s*return BPUI\.guard/);
  assert.match(c, /if\(raw===""\)\{[^]*?return putBack\(/);
  assert.match(c, /const nd=raw;/);
  assert.doesNotMatch(c, /raw\|\|null/);
  assert.match(ev, /const putBack=\(why\)=>\{ di\.value=d;[^\n]*HelmDateWindow\.say\(di,why\)/);
  // the whole commit, run: a past date, then a blur on the cleared box -> no save at all, the box shows the stored date
  const saves = []; const msgs = [];
  const di = { value: '2027-01-20', validity: { badInput: false }, removeAttribute() {}, hasAttribute: () => false };
  const d = '2027-01-20';
  const W = { check: (el, v) => (v && v >= '2026-12-30' ? '' : 'Pick a date between ...'), say: (el, m) => msgs.push(m) };
  const BPUI = { guard: (el, fn) => { saves.push(di.value); return fn(); } };
  const dateOk = (v) => /^\d{4}-\d{2}-\d{2}$/.test(v);
  const pb = /const putBack=[^\n]*\n/.exec(ev)[0];
  const run = new Function('di', 'd', 'window', 'HelmDateWindow', 'BPUI', 'dateOk', pb + c.replace(/return BPUI\.guard\(di,async\(\)=>\{[^]*$/, 'return BPUI.guard(di,async()=>{});};') + 'return commitDate;');
  const commit = run(di, d, { HelmDateWindow: W }, W, BPUI, dateOk);
  di.value = '2026-12-22'; commit(false);
  assert.equal(di.value, d); assert.deepEqual(saves, []); assert.equal(msgs.length, 1);
  di.value = ''; commit(true);
  assert.equal(di.value, d, 'a cleared box gets the stored date back'); assert.deepEqual(saves, []);
  di.value = '2027-01-24'; commit(false); assert.deepEqual(saves, ['2027-01-24'], 'a good date still saves');
});
t('1 calendar "set date" (No date set list) runs the same window check before asking / saving', () => {
  assert.match(cal, /const why=window\.HelmDateWindow \? HelmDateWindow\.check\(inp,inp\.value\) : ""; if\(why\)\{ inp\.value=""; HelmDateWindow\.say\(inp,why\); return; \}/);
  const i = cal.indexOf('HelmDateWindow.check(inp,inp.value)'), j = cal.indexOf('BPUI.confirm("Set the date of');
  assert.ok(i > 0 && j > i, 'checked before the confirm');
});

// ---- 2  the unread-chat read is shared by the bell and the chat badge ----------------------------------------------------------
t('2 chat.notifications shares one read (in flight or < 5 s old); markRead and realtime chat changes drop it', () => {
  assert.match(store, /let chatNotifMemo = null;\s*const CHAT_NOTIF_TTL = 5000, CHAT_NOTIF_CAP = 50;/);
  assert.match(store, /memo\.p = this\.__notificationsRead\(me, muted, Math\.max\(cap, CHAT_NOTIF_CAP\)\)/);
  assert.match(store, /return rows\.slice\(0, cap\)\.map\(\(x\) => Object\.assign\(\{\}, x\)\);/);
  assert.match(store, /out\.__ok = true; return out;/);
  assert.match(store, /chatNotifMemo = null;   \/\/ R329: the next unread read is fresh/);
  assert.match(store, /cspec\("chat_messages"\), \(p\) => \{ chatNotifMemo = null; fan\(p\); \}\)/);
  assert.match(store, /cspec\("chat_conversations"\), \(p\) => \{ chatNotifMemo = null; fan\(p\); \}\)/);
  // still exactly one chat_messages "newest from others" read in the file
  assert.equal(store.split('.neq("sender_id", me).eq("deleted", false).order("created_at", { ascending: false }).limit(60)').length - 1, 1);
});

// ---- 4  Today "No events" links to Calendar only when the role can open it ------------------------------------------------------
t('4 dashboard Today tile: Calendar link only with vCal, else plain text', () => {
  const d = rd('public/shell-b-dash.js');
  assert.match(d, /seg\(tEv\.length === 1 \? evHref\(tEv\[0\]\.id\) : \(vCal \? "calendar\.html" : null\), IC\.cal,/);
  assert.doesNotMatch(d, /seg\(tEv\.length === 1 \? evHref\(tEv\[0\]\.id\) : "calendar\.html"/);
  assert.match(d, /var a = href \? link\(href, cls\) : el\("span", cls\);/);
});

// ---- 5  No access: skeletons + create buttons hidden -------------------------------------------------------------------------
t('5 the No access / offline panel hides the page\'s loading skeletons and create buttons', () => {
  const i = store.indexOf('function gatePanel(kind) {'), j = store.indexOf('const box = document.createElement("div");', i);
  const g = store.slice(i, j);
  assert.match(g, /pg\.querySelectorAll\('\[aria-busy="true"\]'\)\.forEach\(\(e\) => \{ e\.setAttribute\("aria-busy", "false"\); off\(e\); \}\);/);
  assert.match(g, /pg\.querySelectorAll\("\.sb-skel, \.q-skel, \.l-skel"\)\.forEach\(off\);/);
  assert.match(g, /#newBtn, #firstRunBtn, #emptyAdd, #vrqNew, \[data-newquote\], \[data-gate-hide\]/);
  assert.match(g, /const pg = document\.querySelector\("main"\) \|\| document\.body;/);
  assert.match(g, /pg\.querySelectorAll\("div, p, span, td, tbody, section"\)\.forEach\(\(e\) => \{ if \(e\.children\.length <= 2 && LOADING\.test/);
  // the shell's "Loading..." -> skeleton swap does nothing once a No access / offline panel is on the page
  assert.match(rd('public/shell-b-style.js'), /function skel\(el\) \{\n    if \(el\.closest\("\.viewport"\)\) return;\n    if \(document\.getElementById\("__noaccess"\) \|\| document\.getElementById\("__noreach"\)\) return;/);
  const LOADING = new RegExp(/const LOADING = (\/.*\/i);/.exec(g)[1].slice(1, -2), 'i');
  assert.ok(LOADING.test('Loading\u2026') && LOADING.test('Loading quotes...') && !LOADING.test('Loading bay A'), 'the placeholder rule');
  for (const [f, area] of [['quotes', 'quotes'], ['leads', 'leads'], ['crm', 'crm'], ['staff', 'staff'], ['vendors', 'vendors']])
    assert.match(rd('public/' + f + '.html'), new RegExp('requireView\\("' + area + '"\\)'), f + ' gates through requireView');
});

// ---- 6  no 406 for a quote without a saved layout ----------------------------------------------------------------------------
t('6 quotes.getVersion reads at most one row (no .single() -> no HTTP 406); the event page asks for null', () => {
  const i = store.indexOf('async getVersion(quoteId, versionNo, opts) {'); assert.ok(i > 0);
  const g = store.slice(i, store.indexOf('\n    },', i));
  assert.match(g, /\.eq\("version_no", versionNo\)\.limit\(1\);/);
  assert.doesNotMatch(g, /\.single\(\)|\.maybeSingle\(\)/);
  assert.match(g, /if \(opts && opts\.orNull\) return null;/);
  assert.match(ev, /BPStore\.quotes\.getVersion\(id, ev\.currentVersion, \{ orNull:true \}\)/);
});

// ---- 2 / 3  the SQL -----------------------------------------------------------------------------------------------------------
t('2/3 0503: chat_can_see COST 1000; client_timeline 42501 not allowed; paste file / MANIFEST / run-all / checker', () => {
  const m = rd('supabase/migrations/0503_r329_regression.sql'), a = rd('supabase/APPLY-0503.sql');
  assert.match(m, /^ALTER FUNCTION public\.chat_can_see\(uuid\) COST 1000;$/m);
  assert.match(m, /CREATE OR REPLACE FUNCTION public\.client_timeline\(p_ref uuid, p_limit integer DEFAULT 300\)/);
  assert.match(m, /if not coalesce\(v_leads, false\) and not coalesce\(v_quotes, false\) then\s*raise exception 'not allowed' using errcode = '42501';/);
  assert.match(m, /raise exception 'not found' using errcode = 'P0002';/);
  assert.match(m, /helm-0478-same-name/); assert.match(m, /helm-0503-not-allowed/);
  assert.doesNotMatch(m, /\b(drop|delete|truncate|update)\s+(table|from|public\.)/i);
  assert.ok(/^[\x00-\x7F]*$/.test(m), '0503 is ASCII only');
  assert.ok(a.includes(m), 'APPLY-0503 carries the migration text');
  assert.match(a, /^begin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/m);
  assert.equal((a.match(/^(select|union all select) '0[1-4] /gm) || []).length, 4);
  assert.match(rd('supabase/migrations/MANIFEST'), /^forward  supabase\/migrations\/0503_r329_regression\.sql$/m);
  const ra = rd('scripts/db-test/run-all.sh');
  assert.match(ra, /run "r329-regression-0503" "R329-REGRESSION-0503: ALL PASS \\\(29\/29\\\)"/);
  assert.match(ra, /run "r329-apply-0503" "APPLY-0503: ALL OK"/);
  assert.match(rd('supabase/CHECK-PROD-MIGRATIONS.sql'), /0503_r329_regression/);
  assert.match(rd('supabase/check-prod-overrides.json'), /"0503": \{ "note": "R329:/);
});
console.log('r329-regression: ' + n + ' passed');
