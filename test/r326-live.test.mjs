// r326-live.test.mjs - R326 live / realtime round (e2e-1226 round 2 findings REALTIME-01..05, -07, CTL-05):
// the quote-flow draft only puts back what the person typed and never over a teammate's newer value, money pages and
// My tasks re-read on a poll + on return, the bell polls at ~30 s, the crew check-in time is 12-hour, and a tab's access
// snapshot is re-checked once when a page starts from it.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };
const cut = (src, from, to) => { const a = src.indexOf(from); assert.ok(a >= 0, 'missing ' + from); const b = src.indexOf(to, a); assert.ok(b > a, 'missing end ' + to); return src.slice(a, b); };

const FLOW = r('flow.html'), SA = r('store-api.js');

await t('REALTIME-01 three-way pick: only the person changed it -> restore; a teammate changed it -> clash (theirs kept)', () => {
  const ctx = {}; vm.runInNewContext(cut(FLOW, 'function draftPick(', '\n  function fieldName(') + '; this.draftPick = draftPick;', ctx);
  const P = ctx.draftPick;
  // the finding's run: manager loaded City=Old, owner saved City=A, manager typed Guests 175 (City untouched)
  assert.equal(P('150', '150', '175'), 'restore', 'guests: only the manager changed it');
  assert.equal(P('Old', 'A', 'Mine'), 'clash', 'both changed the city: the owner\'s A stays');
  assert.equal(P('Old', 'A', 'A'), 'same', 'typed the same value the teammate saved');
  assert.equal(P(undefined, 'A', 'Mine'), 'restore', 'an older draft without bases keeps the old rule');
  assert.equal(P('', '', 'x'), 'restore');
  assert.equal(P(null, 'A', 'x'), 'clash');
});
await t('REALTIME-01 draftSave keeps only boxes changed since load, with the loaded value; restore names the clashes', () => {
  assert.match(FLOW, /let draftBase=null;/);
  assert.match(FLOW, /if\(draftBase && \(k in draftBase\) && draftBase\[k\]===el\.value\) return; o\[k\]=el\.value; if\(draftBase && \(k in draftBase\)\) bv\[k\]=draftBase\[k\];/);
  assert.match(FLOW, /JSON\.stringify\(\{ at:Date\.now\(\), u:userId, b:discBase\(\), bv:bv, v:o \}\)/);
  assert.match(FLOW, /const pick=draftPick\(bv && Object\.prototype\.hasOwnProperty\.call\(bv,k\) \? bv\[k\] : undefined, el\.value, v\);/);
  assert.match(FLOW, /if\(pick==="clash"\)\{ clash\.push\(fieldName\(k\)\); return; \}/);
  assert.match(FLOW, /title:"Not restored: changed by a teammate"/);
  // the base is taken from the loaded page BEFORE an old draft is put back
  assert.match(FLOW, /draftBase=draftSnap\(\);[^\n]*\n\s*if\(canEdit\) draftRestore\(\);/);
  // the "older draft" check and the R305 discovery check stay
  assert.match(FLOW, /if\(isFinite\(srv\) && \+d\.at && srv>\+d\.at\+1000\)\{ draftClear\(\); return; \}/);
  assert.match(FLOW, /DISC_IDS\.forEach\(k=>\{ if\(k in d\.v && d\.b\[k\]!==undefined && d\.b\[k\]!==now\[k\]\) delete d\.v\[k\]; \}\);/);
});
await t('REALTIME-01 end to end (simulated boxes): the stale city never comes back, the guests do', () => {
  // loaded page (manager): city Old, guests 150. Manager types guests 175. Owner meanwhile saved city A.
  const base = { c_city: 'Old', c_guests: '150' }, boxes = { c_city: 'Old', c_guests: '175' };
  const o = {}, bv = {};
  Object.keys(boxes).forEach((k) => { if (base[k] === boxes[k]) return; o[k] = boxes[k]; bv[k] = base[k]; });
  assert.deepEqual(o, { c_guests: '175' }, 'the untouched city is not in the draft');
  const ctx = {}; vm.runInNewContext(cut(FLOW, 'function draftPick(', '\n  function fieldName(') + '; this.draftPick = draftPick;', ctx);
  const server = { c_city: 'A', c_guests: '150' };
  const out = Object.assign({}, server); Object.keys(o).forEach((k) => { if (ctx.draftPick(bv[k], server[k], o[k]) === 'restore') out[k] = o[k]; });
  assert.deepEqual(out, { c_city: 'A', c_guests: '175' });
});

await t('REALTIME-01 review: after this page saves a section, the base moves to what it sent (own save + more typing = restore, not clash)', () => {
  const src = cut(FLOW, '  function secSnap(s){', '\n  function draftSave(){');
  const box = {}, $ = (q) => box[q.slice(1)] || null;
  const IDS = { client: ['c_city', 'c_guests'], venue: ['v_name'] };
  const ctx = { $, IDS, DRAFT_EXTRA: ['g_len'], Object, draftBase: null };
  vm.runInNewContext('var draftBase = this.draftBase;' + src + '; this.rebase = draftRebase; this.secSnap = secSnap; this.base = () => draftBase; this.setBase = (b) => { draftBase = b; };', ctx);
  ['c_city', 'c_guests', 'g_len', 'v_name'].forEach((k) => { box[k] = { value: '' }; });
  Object.assign(box.c_city, { value: 'Old' }); Object.assign(box.c_guests, { value: '150' }); Object.assign(box.g_len, { value: '60' }); Object.assign(box.v_name, { value: 'Hall' });
  ctx.setBase({ c_city: 'Old', c_guests: '150', g_len: '60', v_name: 'Hall' });
  assert.deepEqual(JSON.parse(JSON.stringify(ctx.secSnap('client'))), { c_city: 'Old', c_guests: '150', g_len: '60' }, 'step 1 carries the hall size');
  // the person changes the city to A; the autosave reads A; while it is on its way they type B
  box.c_city.value = 'A'; const sent = ctx.secSnap('client'); box.c_city.value = 'B';
  ctx.rebase('client', sent);
  assert.equal(ctx.base().c_city, 'A', 'the base is what this page saved, not what is typed now');
  assert.equal(ctx.base().v_name, 'Hall', 'another section is untouched');
  const pk = {}; vm.runInNewContext(cut(FLOW, 'function draftPick(', '\n  function fieldName(') + '; this.draftPick = draftPick;', pk);
  assert.equal(pk.draftPick(ctx.base().c_city, 'A', 'B'), 'restore', 'after the reload the server has A (own save): B comes back');
  assert.equal(pk.draftPick('Old', 'A', 'B'), 'clash', 'the bug: with the load-time base it was a false clash');
  ctx.rebase('venue'); assert.equal(ctx.base().v_name, 'Hall');
  box.v_name.value = 'Hall 2'; ctx.rebase('venue'); assert.equal(ctx.base().v_name, 'Hall 2', 'no snapshot given: the boxes as they are now');
  ctx.setBase(null); ctx.rebase('client', sent); assert.equal(ctx.base(), null, 'before the page loaded: nothing to move');
  // wired into every section save
  assert.match(FLOW, /if\(state==="saved"\)\{ edited\.delete\(s\); draftRebase\(s,sent\);/);
  assert.match(FLOW, /function saved\(which,sent\)\{ paintBadge\(which,"saved",undefined,sent\); \}/);
  for (const sec of ['client', 'discovery', 'venue', 'menu', 'proposal']) assert.match(FLOW, new RegExp('saved\\("' + sec + '",sentSnap\\)'), sec);
  assert.match(FLOW, /sentSnap\.c_type=\$\("#c_type"\)\.value;/);
});
await t('CTL-03 review: a locked menu is saved with its STORED package / menu (flow + plan page)', () => {
  const g = cut(FLOW, '  function gatherPlan(which){', '\n  async function saveProposal(');
  const box = { v_name: 'Hall', v_addr: '', v_contact: '', v_access: '', p_menu: 'typed notes' };
  const $ = (q) => { const k = q.slice(1); return { value: box[k] || '', dataset: { pkg: 'Typed pkg' } }; };
  const FV = { clean: (x) => String(x || '').trim() };
  const run = (plan, planRow, appliedPkg) => { const c = { $, FV, plan, planRow, appliedPkg }; vm.runInNewContext(g + '; this.f = gatherPlan;', c); return c.f; };
  let f = run({ menu_locked: true, package: 'Gold', menu: 'Stored' }, { package: 'Gold', menu: 'Stored' }, { name: 'Gold Deluxe ' });
  assert.deepEqual([f('venue').package, f('venue').menu, f('menu').package, f('menu').menu, f('venue').venue_name], ['Gold', 'Stored', 'Gold', 'Stored', 'Hall']);
  f = run({ menu_locked: true, package: 'Gold', menu: null }, null, { name: 'X' });
  assert.equal(f('venue').package, 'Gold', 'no planRow yet: the plan row as read');
  f = run({ menu_locked: false }, { package: 'Gold', menu: 'Stored' }, { name: 'Silver' });
  assert.deepEqual([f('menu').package, f('menu').menu], ['Silver', 'typed notes'], 'unlocked: as before');
  const PL = r('plan.html');
  const pg = cut(PL, '  function gather(){', '\n\n');
  const pbox = { v_name: 'Hall', v_addr: '', v_contact: '', v_access: '', p_pkg: 'Typed pkg ', p_menu: 'typed' };
  const prun = (locked, planRow) => { const c = { $: (q) => ({ value: pbox[q.slice(1)] || '' }), locked, planRow }; vm.runInNewContext(pg + '; this.f = gather;', c); return c.f(); };
  assert.deepEqual([prun(true, { package: 'Gold', menu: 'Stored' }).package, prun(true, { package: 'Gold', menu: 'Stored' }).menu], ['Gold', 'Stored']);
  assert.deepEqual([prun(false, { package: 'Gold' }).package, prun(false, null).menu], ['Typed pkg', 'typed']);
  assert.match(PL, /planRow=p\?Object\.assign\(\{\}, p\):null; planFailed=false;/);
  assert.match(PL, /const g=gather\(\); await BPStore\.plan\.save\(id, g\); planRow=Object\.assign\(\{\}, planRow\|\|\{\}, g\); await BPStore\.plan\.setLock\(id, v\);/);
});

function loadRefresher() {
  const timers = [], L = {}, win = { listeners: {}, addEventListener(k, f) { this.listeners[k] = f; }, removeEventListener(k) { delete this.listeners[k]; } };
  const doc = { hidden: false, listeners: {}, addEventListener(k, f) { this.listeners[k] = f; }, removeEventListener(k) { delete this.listeners[k]; } };
  win.document = doc;
  const ctx = { global: win, setInterval: (f) => { timers.push(f); return timers.length; }, clearInterval() {}, Promise, Math, Number, Date };
  vm.runInNewContext(cut(SA, 'function pageRefresher(', '\n  // 0108 dashboard_money') + '; this.pageRefresher = pageRefresher;', ctx);
  return Object.assign(L, { R: ctx.pageRefresher, timers, doc, win });
}
const tick = () => new Promise((x) => setTimeout(x, 5));
await t('REALTIME-02/03 shared page refresher: poll while visible, on focus / tab shown, never hidden, never busy, never twice', async () => {
  const L = loadRefresher(); let n2 = 0, busy = false;
  const h = L.R(() => { n2++; }, 60000, { busy: () => busy });
  assert.equal(L.timers.length, 1);
  L.timers[0](); await tick(); assert.equal(n2, 0, 'not before 60 s');
  assert.equal(typeof L.doc.listeners.visibilitychange, 'function'); assert.equal(typeof L.win.listeners.focus, 'function');
  L.win.listeners.focus(); await tick(); assert.equal(n2, 0, 'focus within 10 s of the last read asks nothing');
  h.now(); await tick(); assert.equal(n2, 1);
  busy = true; h.now(); await tick(); assert.equal(n2, 1, 'busy (typing / dialog): no read');
  busy = false; L.doc.hidden = true; L.win.listeners.pageshow({ persisted: true }); await tick(); assert.equal(n2, 1, 'hidden: no read');
  L.doc.hidden = false; L.win.listeners.pageshow({ persisted: true }); await tick(); assert.equal(n2, 2, 'Back/Forward restore reads');
  h.stop(); assert.equal(L.doc.listeners.visibilitychange, undefined); assert.equal(L.win.listeners.focus, undefined);
  assert.match(SA, /refresher: pageRefresher,/);
});
await t('REALTIME-02 settlement + dashboard money re-read on the refresher', () => {
  const st = r('settlement.html');
  assert.match(st, /if\(BPStore\.refresher\) BPStore\.refresher\(\(\)=>load\(\),60000,\{ busy \}\);/);
  assert.match(st, /const busy=\(\)=>paying\|\|!!\(window\.HelmFlowLine&&HelmFlowLine\.inUse\(\$\("#app"\)\)\);/);
  const d = r('shell-b-dash.js');
  assert.match(d, /drawRev\(M, true\);/);
  assert.match(d, /S\(\)\.refresher\(function \(\) \{\n\s*if \(!document\.body\.contains\(cRev\)\) return;\n\s*return S\(\)\.dashboard\.money\(12\)\.then\(function \(x\) \{ var m2 = revMoney\(x\); if \(!m2\) return; var sg = JSON\.stringify\(m2\); if \(sg === revSig\) return; revSig = sg; drawRev\(m2, false\); \}/);
  assert.match(d, /function drawRev\(M, first\) \{/);
  assert.match(d, /if \(first\) countUp\(big, tot, cmpM\); else big\.textContent = cmpM\(tot\);/);
  // currency rule kept: an answer in another currency is never drawn
  const ctx = { CUR: 'INR' }; vm.runInNewContext(cut(d, 'function revMoney(x) {', '\n    if (isMoney && vQuotes') + '; this.revMoney = revMoney;', ctx);
  assert.equal(ctx.revMoney({ months: [], currency: 'usd' }), null);
  assert.ok(ctx.revMoney({ months: [], currency: 'inr' }));
  assert.equal(ctx.revMoney(null), null);
});
await t('REALTIME-02 review: settlement "in use" also sees a changed list, tick box or radio (not only text boxes)', () => {
  const FL = r('event-flow-line.js');
  const doc = { body: {}, activeElement: null, querySelectorAll: () => [], addEventListener() {} };
  const win = { document: doc, addEventListener() {}, Promise, Date, encodeURIComponent, module: undefined }; win.window = win;
  vm.createContext(win); vm.runInContext(FL, win); const F = win.HelmFlowLine;
  const vis = { getClientRects: () => [1] }, root = (...b) => ({ querySelectorAll: (q) => { assert.match(q, /select/); return b; } });
  const opt = (sel, def) => ({ selected: sel, defaultSelected: def });
  const sel = (opts, multiple) => Object.assign({ tagName: 'SELECT', type: multiple ? 'select-multiple' : 'select-one', multiple: !!multiple, options: opts }, vis);
  const tick = (type, c, d) => Object.assign({ tagName: 'INPUT', type, checked: c, defaultChecked: d, value: 'on', defaultValue: 'on' }, vis);
  assert.equal(F.inUse(root(sel([opt(true, false), opt(false, false)]))), false, 'a list on its first option (no default) is not a change');
  assert.equal(F.inUse(root(sel([opt(false, false), opt(true, false)]))), true, 'another option picked');
  assert.equal(F.inUse(root(sel([opt(false, true), opt(true, false)]))), true, 'moved off the drawn default');
  assert.equal(F.inUse(root(sel([opt(false, true), opt(true, true)], true))), true, 'multi list: one default un-picked');
  assert.equal(F.inUse(root(sel([opt(true, true), opt(false, false)]))), false, 'on its default');
  assert.equal(F.inUse(root(tick('checkbox', true, false))), true, 'a ticked box');
  assert.equal(F.inUse(root(tick('checkbox', false, false))), false);
  assert.equal(F.inUse(root(tick('radio', false, true))), true, 'a radio moved off its default');
  assert.equal(F.inUse(root(Object.assign({ tagName: 'INPUT', type: 'checkbox', getClientRects: () => [] }, { checked: true, defaultChecked: false }))), false, 'a hidden box is ignored');
  assert.equal(F.inUse(root(Object.assign({ tagName: 'INPUT', type: 'text', value: 'x', defaultValue: '' }, vis))), true, 'text kept');
});
await t('REALTIME-03 dashboard My tasks re-reads my_tasks and redraws only on change', () => {
  const d = r('dashboard.html');
  assert.match(d, /watchMyTasks\(\);\s+\/\/ R326/);
  assert.match(d, /let r; try \{ r = await BPStore\.myTasks\(\); \} catch \(e\) \{ return false; \}/);
  assert.match(d, /const sig = JSON\.stringify\(r \|\| null\); if \(sig === tasksSig\) return; tasksSig = sig;/);
  assert.match(d, /_feed\.tasks = Promise\.resolve\(r\);\n\s*await renderMyTasks\(\); renderRoleBoard\(\);/);
});
await t('REALTIME-04 bell: 5 s tick (no read per tick), polls once ~30 s after the LAST refresh, a slow poll is never queued twice', () => {
  assert.match(SA, /const BELL_TICK_MS = 5000;/);
  assert.match(SA, /let pollBusy = false;/);
  assert.match(SA, /\}, BELL_TICK_MS\);/);
  assert.doesNotMatch(SA, /otherTabPolled\(pollMs\(\) - 2000\)\) refresh\(\); \}, 30000\);/);
  // timing: load at 0, first refresh 2.5 s (kick); a new notice at 3 s now shows by ~32.5 s (was ~62.5 s)
  let lastRf = 2500, shown = null; const pollMs = 30000;
  for (let now = 0; now <= 70000; now += 5000) if (now - lastRf >= pollMs - 1000) { lastRf = now; if (shown == null && now > 3000) shown = now; }
  assert.ok(shown <= 35000, 'shown at ' + shown);
});
await t('REALTIME-05 flow: soft "changed by a teammate" bar from one tiny lock-token read', () => {
  assert.match(SA, /async detailsChanged\(id, expectedUpdatedAt\) \{/);
  assert.match(SA, /select\(rev != null \? "updated_at,meta_rev" : "updated_at"\)\.eq\("id", id\)\.maybeSingle\(\);\n\s*if \(error \|\| !data\) return null;\n\s*return rev != null \? String\(data\.meta_rev\) !== String\(rev\) : !sameStamp\(data\.updated_at, expectedUpdatedAt\);/);
  assert.match(FLOW, /<div id="liveChanged" class="banner reprice" role="status" hidden>/);
  assert.match(FLOW, /if\(AS && AS\.pending && AS\.pending\(\)\) return;/);
  assert.match(FLOW, /watchDetails\(\);\s+\/\/ R326 \(REALTIME-05\)/);
  assert.match(FLOW, /draftSave\(\); leaving=true; location\.reload\(\); \}\);/);
  assert.doesNotMatch(cut(FLOW, 'id="liveChanged"', '<div id="reminder"'), /[\u{1F300}-\u{1FAFF}]/u, 'no emoji');
});
await t('REALTIME-07 crew page check-in / check-out times use the 12-hour clock (as the monitor)', () => {
  const c = r('crew-self.js');
  assert.match(c, /"You checked in at " \+ t12\(ci\.check_in\)/);
  assert.match(c, /"Checked in " \+ t12\(ci\.check_in\) \+ " · checked out " \+ t12\(ci\.check_out\)/);
  assert.match(c, /\("Checked in at " \+ \(r && r\.check_in \? t12\(r\.check_in\) : "now"\)/);
  assert.match(c, /\("Checked out at " \+ \(r && r\.check_out \? t12\(r\.check_out\) : "now"\)\)/);
  assert.doesNotMatch(c, /"You checked in at " \+ ci\.check_in \}/);
});
await t('CTL-05 access snapshot: one background re-check when a page starts from an older snapshot; changed -> replaced', () => {
  assert.match(SA, /if \(csnap\.age > ACCESS_RECHECK_AFTER\) accessRecheck\(currentUser\.id, csnap\.val\);/);
  assert.match(SA, /const ACCESS_RECHECK_AFTER = 60000, ACCESS_RELOAD_KEY = "bp_access_reloaded";/);
  const blk = cut(SA, 'function accessRecheck(', '\n  // Load this user\'s access matrix');
  assert.equal((blk.match(/supa\.from\(/g) || []).length, 1, 'one small query');
  assert.match(blk, /if \(accessRechecked \|\| !supa/);
  assert.match(blk, /sessSet\("bp_sess_access", uid, fresh\);/);
  assert.match(blk, /young && !\(at - recent < 30000\) && accessReloadSet\(at\)/, 'reload at most once per 30 s, only right after the page opened, only when the mark was stored');
  assert.doesNotMatch(blk, /sessionStorage\.setItem/, 'the mark is written only through accessReloadSet');
  const ctx = {}; vm.runInNewContext(cut(SA, 'function accessSame(', '\n  function accessRecheck(') + '; this.accessSame = accessSame;', ctx);
  const S = ctx.accessSame, a = { role: 'sales', map: { vendors: { view: false, edit: false }, leads: { view: true, edit: true } } };
  assert.equal(S(a, { role: 'sales', map: { leads: { view: true, edit: true }, vendors: { view: false, edit: false } } }), true, 'key order does not matter');
  assert.equal(S(a, { role: 'sales', map: { vendors: { view: true, edit: true }, leads: { view: true, edit: false } } }), false);
  assert.equal(S(a, { role: 'manager', map: a.map }), false);
  assert.equal(S(a, null), false);
});
await t('CTL-05 review: the reload mark lives in memory + sessionStorage + localStorage; no stored mark = no reload (no loop)', () => {
  const src = cut(SA, '  function accessReloadGet() {', '\n  // pure (exported for tests): two access snapshots');
  const store = (fail) => { const m = {}; return { getItem: (k) => { if (fail) throw new Error('blocked'); return k in m ? m[k] : null; },
    setItem: (k, v) => { if (fail) throw new Error('blocked'); m[k] = String(v); } }; };
  const mk = (ss, ls) => { const ctx = { sessionStorage: ss, localStorage: ls, Math, Number, String, ACCESS_RELOAD_KEY: 'bp_access_reloaded' };
    vm.runInNewContext('var accessReloadAt = 0;' + src + '; this.get = accessReloadGet; this.set = accessReloadSet;', ctx); return ctx; };
  let c = mk(store(false), store(false));
  assert.equal(c.set(1000), true); assert.equal(c.get(), 1000);
  c = mk(store(true), store(false));
  assert.equal(c.set(2000), true, 'sessionStorage blocked: localStorage keeps the mark'); assert.equal(c.get(), 2000);
  c = mk(store(true), store(true));
  assert.equal(c.set(3000), false, 'no storage at all: the caller does not reload');
  assert.equal(c.get(), 3000, 'the in-memory mark still answers in this page');
  // a fresh page (memory empty) with only localStorage holding the mark still sees it
  const ls = store(false); mk(store(true), ls).set(4000); assert.equal(mk(store(true), ls).get(), 4000);
});

console.log(`r326-live: ${n} passed`);
