// R324: Settings > Capacity limits (Max guests / plates / chairs / hall) drive every screen, the shared number guard tells the page
// when it corrects a box (and never cuts a box that says its own message, or a number nobody typed), the quote flow never prices /
// copies / saves a refused number, the Quotes window never saves a total nobody saw, the builder / wizard / classic window follow
// the limits and keep a quote's own numbers, Settings saves only their own keys, and the server checks the public forms (0497).
import assert from 'node:assert/strict'; import { readFileSync } from 'node:fs'; import vm from 'node:vm'; import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const read = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
let n = 0; const tests = [];
const t = (name, fn) => tests.push([name, fn]);

/* ---------------------------------------------------------------- store-api sandbox (as test/capacity-shortage.test.mjs) */
const SRC = read('public/store-api.js');
function memStore(init) { const m = new Map(Object.entries(init || {})); return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k), _m: m }; }
function makeClient(rpcs) {
  const rpcCalls = [];
  const user = { id: 'u-1', email: 'staff@a.test' }, session = { user, access_token: 'x' };
  return { rpcCalls,
    auth: { async getSession() { return { data: { session } }; }, onAuthStateChange() { return { data: { subscription: { unsubscribe() {} } } }; },
      async refreshSession() { return { data: { session }, error: null }; }, async signOut() { return { error: null }; },
      mfa: { async getAuthenticatorAssuranceLevel() { return { data: { currentLevel: 'aal1', nextLevel: 'aal1' }, error: null }; } } },
    rpc(name, args) {
      if (name === 'current_org_id') return Promise.resolve({ data: 'org-1', error: null });
      if (name === 'password_change_required') return Promise.resolve({ data: false, error: null });
      rpcCalls.push([name, args]);
      if (rpcs && rpcs[name]) return Promise.resolve(rpcs[name](args));
      return Promise.resolve({ data: null, error: null });
    },
    from() { const b = {}; ['select', 'insert', 'update', 'eq', 'in', 'order', 'limit', 'is', 'or'].forEach((m) => { b[m] = () => b; });
      b.single = () => Promise.resolve({ data: { role: 'admin' }, error: null }); b.maybeSingle = b.single; b.then = (res, rej) => Promise.resolve({ data: [], error: null }).then(res, rej); return b; } };
}
async function makeEnv(rpcs) {
  const client = makeClient(rpcs);
  const doc = { readyState: 'complete', addEventListener() {}, removeEventListener() {}, currentScript: { src: 'https://www.helm.events/store-api.js?v=450' },
    createElement: () => ({ style: {}, setAttribute() {}, appendChild() {}, addEventListener() {}, querySelector: () => null, remove() {} }),
    head: { appendChild() {} }, body: { appendChild() {}, removeChild() {}, children: [] },
    documentElement: { setAttribute() {}, getAttribute() { return 'light'; }, classList: { contains: () => false, add() {}, remove() {} } },
    querySelector: () => null, querySelectorAll: () => [], getElementById: () => null };
  const win = { SUPABASE_CONFIG: { url: 'https://abcdefghijklmnopqrst.supabase.co', anonKey: 'anon' }, supabase: { createClient: () => client },
    localStorage: memStore(), sessionStorage: memStore(),
    location: { pathname: '/dashboard', search: '', hash: '', origin: 'https://www.helm.events', href: '', hostname: 'www.helm.events', replace() {}, reload() {} },
    document: doc, navigator: { onLine: true }, fetch: async () => ({ ok: false, status: 503, json: async () => ({}) }),
    addEventListener() {}, removeEventListener() {}, setTimeout: (fn, ms) => { if (!ms || ms < 1000) { try { fn(); } catch (e) {} } return 0; }, clearTimeout() {},
    setInterval: () => 0, clearInterval() {}, atob: (b) => Buffer.from(b, 'base64').toString('binary'), console: { log() {}, info() {}, warn() {}, error() {} } };
  win.window = win; win.globalThis = win;
  vm.createContext(win); vm.runInContext(SRC, win, { filename: 'store-api.js' });
  await win.BPStore.init(); client.rpcCalls.length = 0;
  return { S: win.BPStore, win, rpc: client.rpcCalls };
}
const fakeInput = (attrs) => { const a = Object.assign({}, attrs || {}); return { attrs: a, getAttribute: (k) => (k in a ? a[k] : null), setAttribute: (k, v) => { a[k] = String(v); }, removeAttribute: (k) => { delete a[k]; } }; };

t('BPStore.limits.from: one rule (1..1,00,000, 20,000 when unset, plates >= guests, chairs >= 70% of guests, hall 20..2,000)', async () => {
  const { S } = await makeEnv(); const L = S.limits;
  assert.deepEqual({ ...L.from(null) }, { guests: 20000, plates: 20000, chairs: 20000, hall: 1000 });
  assert.deepEqual({ ...L.from({ maxGuests: 50000, maxPlates: 10000, maxChairs: 100, maxHallFt: 5000 }) }, { guests: 50000, plates: 50000, chairs: 35000, hall: 2000 });
  for (const bad of ['0', 0, -5, 'abc', true, '1e5', null]) assert.equal(L.from({ maxGuests: bad }).guests, 20000, String(bad));
  assert.equal(L.from({ maxGuests: 500000 }).guests, 100000); assert.equal(L.from({ maxGuests: 12345.7 }).guests, 12345); assert.equal(L.from({ maxGuests: '12000' }).guests, 12000);
  assert.equal(L.from({ maxHallFt: 10 }).hall, 1000, 'a hall below 20 ft is not a limit');
});
t('BPStore.limits: one sentence, the kept note, check() keeps a saved number and refuses a NEW one, apply() opts the box out of the cut', async () => {
  const { S } = await makeEnv(); const L = S.limits;
  assert.equal(L.msg('guests', 20000), "Guests can be at most 20,000 \u2014 your studio's limit (Settings \u2192 Floor plan prices & limits).");
  assert.match(L.msg('plates', 100000), /^Plates can be at most 1,00,000 /); assert.match(L.msg('hall', 1000, 'Hall breadth'), /^Hall breadth can be at most 1,000 ft /);
  assert.equal(L.keptMsg('guests', 50000, 20000), "Kept as saved: 50,000 is over your studio's limit of 20,000 guests. A new number must be 20,000 or less.");
  const lim = { guests: 20000, plates: 20000, chairs: 20000, hall: 1000 };
  assert.equal(L.check('guests', 20000, { lim }).ok, true); assert.equal(L.check('guests', 20001, { lim }).error, L.msg('guests', 20000));
  assert.equal(L.check('guests', 25000, { lim, keep: 25000 }).kept, true); assert.equal(L.check('guests', 24000, { lim, keep: 25000 }).ok, false);
  assert.equal(L.check('guests', 150000, { lim, keep: 150000 }).ok, false, 'never kept above Helm\'s ceiling');
  const box = fakeInput({ max: '100000' }); L.apply(box, 'guests', { keep: 25000, lim });
  assert.equal(box.attrs['data-limit-keep'], '25000'); assert.equal(box.attrs['data-no-clamp'], ''); assert.equal(box.attrs.max, '100000');
  assert.equal(L.check('guests', 25000, { input: box, lim }).kept, true);
  L.apply(box, 'guests', { keep: null, lim }); assert.equal(box.attrs['data-limit-keep'], undefined);
});
t('BPStore.limits: unknown until read (Helm ceilings, never a default refusal); every read and save keeps it in step; a save stamps the browser', async () => {
  const { S, win } = await makeEnv({ get_pricing_config: () => ({ data: { maxGuests: 5000 }, error: null }), set_pricing_config: (a) => ({ data: a.p, error: null }) });
  const L = S.limits;
  assert.equal(L.known(), false); assert.deepEqual({ ...L.safe() }, { guests: 100000, plates: 100000, chairs: 100000, hall: 2000 });
  const got = await L.get(); assert.equal(got.guests, 5000); assert.equal(L.known(), true);
  await S.config.setPricing({ maxGuests: 3000, maxPlates: 3000, maxChairs: 2100 });
  assert.equal(L.now().guests, 3000); assert.ok(Number(win.localStorage.getItem('helm.pricingSavedAt')) > 0);
});
t('config.patchPricing: only the card\'s own keys, on the copy the server holds now; a key someone else changed is refused', async () => {
  let stored = { platePrice: 650, maxGuests: 20000, assetPrices: { stage: 1 } };
  const { S, rpc } = await makeEnv({ get_pricing_config: () => ({ data: stored, error: null }), set_pricing_config: (a) => { stored = a.p; return { data: a.p, error: null }; } });
  const base = { platePrice: 500, maxGuests: 20000, assetPrices: {} };   // the page's older copy
  const out = await S.config.patchPricing({ maxGuests: 50000 }, base);
  assert.equal(out.platePrice, 650, 'a price saved elsewhere is never put back'); assert.equal(out.maxGuests, 50000); assert.deepEqual(out.assetPrices, { stage: 1 });
  await assert.rejects(S.config.patchPricing({ platePrice: 400 }, base), (e) => e.code === 'SETTINGS_MOVED');
  assert.ok(rpc.some(([n]) => n === 'set_pricing_config'));
});
t('the per-tab caches ignore a pricing copy older than the last save (also at page start); a stamp far ahead is ignored', () => {
  assert.match(SRC, /!\(name === "pricing" && o\.ts < pricingSavedAt\(\)\)/);
  assert.match(SRC, /age <= SWR_REVAL && !\(n === "pricing" && o\.ts < pricingSavedAt\(\)\)/);
  assert.match(SRC, /return t > Date\.now\(\) \+ 60000 \? 0 : t;/);
  assert.match(SRC, /approval, ops, config, limits: guestLimits, vendors/);
});

/* ---------------------------------------------------------------- the number guard */
t('number guard: listens first (document capture), corrects only what was typed, never cuts data-no-clamp, tells the page with input (+change)', () => {
  const g = SRC.slice(SRC.indexOf('function guardTell(el, changeToo)'), SRC.indexOf('// ---- phone hardener'));
  assert.match(g, /var e = new Event\("input", \{ bubbles: true \}\); try \{ e\.helmGuard = true; \} catch \(_\) \{\} el\.dispatchEvent\(e\);/);
  assert.match(g, /if \(!st\.typed \|\| st\.busy\) return;/); assert.match(g, /if \(el\.value === st\.atFocus\) return;/);
  assert.match(g, /if \(el\.hasAttribute\("data-no-clamp"\)\) return;/);
  assert.match(g, /el\.addEventListener\("focus", function \(\) \{ st\.typed = false; st\.atFocus = el\.value;/);   // R327: the focus handler also lifts a stale typed "-"
  assert.match(g, /addEventListener\("wheel", function \(\) \{ if \(document\.activeElement === el\)/);
  assert.match(g, /el\.setAttribute\("data-rejected", "negative"\)/);
  assert.match(SRC, /document\.addEventListener\("input", function \(e\) \{ var t = e\.target, st = t && t\.__helmNum; if \(st && st\.input\) st\.input\(e\); \}, true\);/);
  assert.match(SRC, /document\.addEventListener\("change", function \(e\) \{ var t = e\.target, st = t && t\.__helmNum; if \(st && st\.change\) st\.change\(e\); \}, true\);/);
  // the client pages carry the same guard (generated copy)
  const CA = read('public/client-api.js'); assert.ok(CA.includes('function guardTell(el, changeToo)') && CA.includes('if (el.hasAttribute("data-no-clamp")) return;'));
});
t('number guard (behaviour): typed 150000 in a max=100000 box -> 100000 + an input event the page hears; an untyped saved number is never rewritten', () => {
  const ctx = { listeners: {} };
  const mk = (val, attrs) => { const a = Object.assign({ max: '100000', min: '1', step: '1' }, attrs || {}), ev = [], ls = {};
    const el = { value: val, validity: { badInput: false }, tagName: 'INPUT', type: 'number', attrs: a, events: ev,
      getAttribute: (k) => (k in a ? a[k] : null), setAttribute: (k, v) => { a[k] = String(v); }, removeAttribute: (k) => { delete a[k]; }, hasAttribute: (k) => k in a,
      addEventListener: (ty, fn) => { (ls[ty] = ls[ty] || []).push(fn); }, dispatchEvent: (e) => { ev.push([e.type, el.value, !!e.helmGuard]); (ls[e.type] || []).forEach((f) => f(e)); (ctx.listeners[e.type] || []).forEach((f) => f(Object.assign(e, { target: el }))); return true; },
      fire: (ty, extra) => { const e = Object.assign({ type: ty, isTrusted: true, target: el }, extra || {}); (ctx.listeners[ty] || []).forEach((f) => f(e)); (ls[ty] || []).forEach((f) => f(e)); } };
    return el; };
  // run the guard IIFE with a fake document that collects its capture listeners
  const docL = {}; const doc = { readyState: 'loading', addEventListener: (ty, fn) => { (docL[ty] = docL[ty] || []).push(fn); }, querySelectorAll: () => [], documentElement: {}, activeElement: null };
  ctx.listeners = docL;
  const sand = { document: doc, window: {}, BPStore: { config: {}, tax: {}, validate: {} }, Event: class { constructor(ty) { this.type = ty; } }, MutationObserver: class { observe() {} }, setTimeout: (f) => f(), localStorage: memStore(), sessionStorage: memStore(), console };
  sand.window = sand; sand.globalThis = sand; sand.__helmAdoptCss = () => {};
  const block = SRC.slice(SRC.indexOf('(function (global) {\n  var BPStore = global.BPStore; if (!BPStore) return;'), SRC.indexOf('/* CSP: style-src-elem carries'));
  vm.createContext(sand); vm.runInContext(block.replace(/^\(function \(global\) \{/, '(function (global) { global.__harden = function (el) { harden(el); };'), sand);
  (docL.DOMContentLoaded || []).forEach((f) => f());
  const a = mk('100'); sand.__harden(a);
  a.fire('focus'); a.value = '150000'; a.fire('input'); a.fire('change'); a.fire('blur');
  assert.equal(a.value, '100000'); assert.ok(a.events.some(([ty, v, g]) => ty === 'input' && v === '100000' && g), 'the page hears the correction as input');
  const b = mk('120000'); sand.__harden(b); b.fire('focus'); b.fire('blur');
  assert.equal(b.value, '120000', 'clicking in and out never rewrites a saved number'); assert.equal(b.events.length, 0);
  const c = mk('100', { 'data-no-clamp': '' }); sand.__harden(c); c.fire('focus'); c.value = '150000'; c.fire('input'); c.fire('change'); c.fire('blur');
  assert.equal(c.value, '150000', 'a box with its own message keeps what was typed');
});

/* ---------------------------------------------------------------- flow-validate */
t('flow-validate: studio limit + its sentence, the kept number (one or a list), unreadable boxes, hall in ft', () => {
  const F = require('../public/flow-validate.js');
  assert.match(F.guests('100001').error, /at most 1,00,000/);
  assert.equal(F.guests('20001', { max: 20000, over: 'X' }).error, 'X');
  assert.deepEqual({ ...F.guests('25000', { max: 20000, keep: '25000', over: 'X' }) }, { ok: true, value: 25000, kept: true });
  assert.equal(F.guests('24000', { max: 20000, keep: '25000', over: 'X' }).error, 'X');
  assert.equal(F.guests('150000', { max: 20000, keep: '150000', over: 'X' }).ok, false);
  assert.equal(F.count('17500', { max: 14000, keep: ['', '17500'], over: 'C' }).kept, true, 'a list of kept numbers');
  assert.match(F.count(F.BAD, { label: 'Chairs' }).error, /plain number/);
  const q = F.quote({ q_chairs: '4000', q_guests: '8000' }, { chairs: { max: 3500, keep: '', over: 'C' }, plates: { max: 5000, keep: '8000', over: 'P', kept: 'K' } });
  assert.equal(q.errors.q_chairs, 'C'); assert.equal(q.errors.q_guests, undefined); assert.equal(q.warnings.q_guests, 'K');
  const l = F.layout({ g_len: '1500', g_wid: '800' }, { len: { max: 1000, over: 'L' }, wid: { max: 1000, over: 'W' } }); assert.equal(l.errors.g_len, 'L');
  assert.match(F.layout({ g_len: '2500', g_wid: '800' }).errors.g_len, /at most 2,000 ft/);
});

/* ---------------------------------------------------------------- quote flow */
const FLOW = read('public/flow.html');
t('flow: the R324 limits block, the price fix-state and the gates', () => {
  for (const s of ['function limRule(fid)', 'function guestsVerdict(raw)', 'function chairsVerdict(raw)', 'function platesVerdict(raw)', 'function hallVerdict(fid)', 'function qtyBad(withHall)', 'function paintPriceFix(bad)', 'function keepQty(fromSaved)', 'function qtyGate()', 'function payTotal()'])
    assert.ok(FLOW.includes(s), s);
  assert.match(FLOW, /function renderPrice\(\)\{ syncQtyHints\(\); syncCurLabels\(\);/);
  assert.match(FLOW, /\{ const bad=qtyBad\(\); if\(bad\)\{ paintPriceFix\(bad\); t\._refused=true;/);
  assert.match(FLOW, /guests:limRule\("c_guests"\) \}\);/); assert.match(FLOW, /chairs:limRule\("q_chairs"\), plates:limRule\("q_guests"\) \}\);/);
  assert.match(FLOW, /FV\.layout\(vals\(IDS\.layout\),\{ len:limRule\("g_len"\), wid:limRule\("g_wid"\) \}\)/);
  assert.match(FLOW, /LIMS=BPStore\.limits\.from\(rates\);/); assert.match(FLOW, /seedQuote\(\);\n    keepQty\(\);/);
  assert.equal((FLOW.match(/if\(!qtyGate\(\)\) return;/g) || []).length, 2, 'Open floor builder + Generate default layout');
  assert.match(FLOW, /const tot=payTotal\(\), nx=payNext/); assert.match(FLOW, /tot=payTotal\(\), bal=/);
  assert.match(FLOW, /  const GUESTS_MAX=100000;/);
  assert.match(FLOW, /const vals=\(ids\)=>\{ const o=\{\}; ids\.forEach\(k=>\{ o\[k\]=boxVal\(k\); \}\); return o; \};/);
});
t('flow: a refused guest count is never copied into the record, plates or 70% chairs; clearing guests clears auto chairs (vm)', () => {
  const a = FLOW.indexOf('  function syncClientMem(){'), body = FLOW.slice(a, FLOW.indexOf('\n  }\n', a) + 4);
  const run = (now, was, plates, ok) => { const v = { c_guests: now, q_guests: plates, g_guests: '', q_guestsRo: '', q_chairs: '140', g_len: '', g_wid: '' };
    const el = new Proxy({}, { get: (t2, k) => t2[k] || (t2[k] = { get value() { return v[k] ?? ''; }, set value(x) { v[k] = String(x); } }) });
    const ev = { client: { guests: was } };
    const f = new Function('$', 'ev', 'qGuestsOverridden', 'budgetTouched', 'budgetFromRange', 'HelmSizing', 'chairsManual', 'chairsPriced', 'autoChairs', 'syncChairsUi', 'guestsVerdict', 'hallVerdict', 'chairsVerdict', 'boxVal', body + ';syncClientMem();return ev;');
    const out = f((s) => el[s.slice(1)], ev, false, false, () => ({ v: null }), { merge: (c, p) => Object.assign({}, c, p) }, false, false, () => (ok && now !== '' ? Math.ceil(+now * 0.7) : (ok ? null : Math.ceil(was * 0.7))), () => {},
      (x) => (ok ? { ok: true, value: x === '' ? null : +x } : { ok: false, error: 'E' }), () => ({ ok: true }), () => ({ ok: true }), (k) => v[k] ?? '');
    return { v, out }; };
  const r1 = run('2000000', 200, '200', false);
  assert.equal(r1.out.client.guests, 200, 'the record keeps the last accepted count'); assert.equal(r1.v.q_guests, '200'); assert.equal(r1.v.g_guests, '200');
  const r2 = run('300', 200, '200', true); assert.equal(r2.out.client.guests, 300); assert.equal(r2.v.q_guests, '300');
  const r3 = run('', 200, '200', true); assert.equal(r3.v.q_chairs, '', 'automatic chairs follow a cleared guest count (FL-08)');
});
t('flow: the venue save writes only the venue on the server copy; saves keep newer typing; the quotation carries the saved client', () => {
  const sv = FLOW.slice(FLOW.indexOf('async function saveVenue(quiet){'), FLOW.indexOf('async function saveMenuNotes'));
  assert.match(sv, /const cur=persistedClient\|\|\(ev&&ev\.client\)\|\|\{\};/); assert.match(sv, /const client=Object\.assign\(\{\}, \(fresh&&fresh\.client\)\|\|cur, vkeys\);/);
  const sc = FLOW.slice(FLOW.indexOf('async function saveClient(quiet){'), FLOW.indexOf('// R305: the e-mail / phone was corrected'));
  assert.match(sc, /syncClientMem\(\);   \/\/ R324/); assert.match(sc, /ev\.client=Object\.assign\(\{\}, client, moved\);/); assert.match(sc, /persistedClient=Object\.assign\(\{\}, client\);/);
  assert.match(FLOW, /pricing\.client=persistedClient\|\|ev\.client\|\|\{\};   \/\/ R324/);
  assert.match(FLOW, /keepRates=quoteKeep \|\| \(quoteHasPrice\(\) && !taxSwitched && !repricing\);/);
  assert.match(FLOW, /o\.__chairsManual=chairsManual\?"1":""/); assert.match(FLOW, /platesManual:qGuestsOverridden\|\|undefined/); assert.match(FLOW, /id="q_platesReset"/);
  assert.match(FLOW, /if\(byHand\(e\)\)\{ chairsManual=true; chairsPriced=false; \}/);
});
t('flow: Fill from a lead follows Max guests; the capacity window uses the accepted count and the flow\'s own words', () => {
  const { plan } = require('../public/flow-lead-pick.js');
  if (typeof plan === 'function') {
    const p1 = plan({ guest_count: 50000 }, { maxGuests: 20000, overMsg: 'X', fmtCount: (x) => '#' + x });
    assert.equal(p1.values.c_guests, undefined); assert.ok(p1.notes.some((m) => m === "The lead's guest count is #50000. X"));
    assert.equal(plan({ guest_count: 15000 }, { maxGuests: 20000, overMsg: 'X' }).values.c_guests, '15000');
    assert.equal(plan({ guest_count: 90000 }, {}).values.c_guests, '90000', 'no studio limit passed = Helm\'s 1,00,000 as before');
  } else assert.match(read('public/flow-lead-pick.js'), /var gmax = o\.maxGuests >= 1 \? Math\.min\(Math\.floor\(o\.maxGuests\), 100000\) : 100000;/);
  const C = read('public/capacity-shortage.js');
  assert.match(C, /hh\.guestsError === "function" \? hh\.guestsError\(n\) : ""; if \(le\) \{ fail\(le\);/); assert.ok(C.indexOf('guestsError(n)') < C.indexOf('setField("c_guests", n);'));
});

/* ---------------------------------------------------------------- staff screens */
t('Quotes window: studio limits, never a total nobody saw, plates never copy chairs, display keys kept', () => {
  const Q = read('public/quotes.html');
  assert.match(Q, /<input id="p_discountPct"[^>]*data-no-clamp/); assert.match(Q, /<input id="p_chairs"[^>]*data-no-clamp/);
  assert.match(Q, /const CM_CHECKS=\[\["p_chairs","Chairs","count","chairs"\],\["p_guests","Guests \/ plates","count","plates"\]/);
  assert.match(Q, /const sp=\$\("#cm_savePricing"\); if\(sp && !cmSaving\) sp\.disabled=!ok;/);
  assert.match(Q, /if\(shown==null \|\| Math\.abs\(tn-shown\)>0\.5\)/);
  assert.match(Q, /\["input","change"\]\.forEach\(ty=>\$\("#confirmModal"\)\.addEventListener\(ty,/);
  assert.doesNotMatch(Q, /\$\("#p_guests"\)\.value=\$\("#p_chairs"\)\.value/);
  assert.match(Q, /_packageName: cmPkgName \|\| \(cmRates && cmRates\.plateSrc==="locked" \? prevPr\._packageName : undefined\) \|\| undefined/);
  assert.match(read('public/quotes-polish.css'), /\.cm-ferr\.cm-fkept\{/);
});
t('Leads, Logistics, Event day: Max guests (a lead keeps its saved count; convert keeps only Helm\'s 1,00,000)', () => {
  const L = read('public/leads.html');
  assert.match(L, /id="f_guests"[^>]*max="100000"/); assert.match(L, /BPStore\.limits\.check\("guests",gv\.value,\{ input:\$\("#f_guests"\)/);
  assert.match(L, /if\(cl&&Number\(cl\.guest_count\)>100000\)/);
  assert.match(read('public/logistics.html'), /b\.disabled=true; let lim; try\{ lim=await BPStore\.limits\.get\(\); \} finally\{ b\.disabled=false; \}[\s\S]{0,80}BPStore\.limits\.check\("guests",gr\.value,\{ lim \}\)/);
  assert.match(read('public/command.html'), /b\.disabled=true; let lim; try\{ lim=await BPStore\.limits\.get\(\); \} finally\{ b\.disabled=false; \}[\s\S]{0,80}BPStore\.limits\.check\("guests",er\.value,\{ lim \}\)/);
});
t('Settings: Capacity limits card - real min / max, the plates / chairs rules, only its own keys; every Settings save patches', () => {
  const C = read('public/control.html');
  const card = C.slice(C.indexOf('<div class="card" id="capCard">'), C.indexOf('<!-- ==== Floor plans > Layout rules ==== -->'));
  assert.match(card, /<h3>Capacity limits<\/h3>/); assert.ok(card.indexOf('cap_guests') < card.indexOf('cap_plates') && card.indexOf('cap_plates') < card.indexOf('cap_chairs'));
  assert.equal((card.match(/<h4 class="cs-gh">/g) || []).length, 2);
  assert.match(C, /const r=V\.num\(raw,\{integer:true,min,max\}\);/);
  assert.match(C, /Max plates can't be lower than Max guests/); assert.match(C, /70% of Max guests, the chairs Helm fills in by itself/);
  assert.match(C, /pricingCfg=await BPStore\.config\.patchPricing\(patch, pricingCfg\);/);
  assert.match(C, /const nextCfg=await BPStore\.config\.patchPricing\(ppatch, pricingCfg\);/);
  assert.match(C, /pricingCfg=await BPStore\.config\.patchPricing\(ipatch, pricingCfg\);/);
  assert.match(C, /save:async\(patch\)=>\{[^}]*pricingCfg=await BPStore\.config\.patchPricing\(patch, pricingCfg\); \}/);
  assert.match(read('public/search-catalog.js'), /\["floorprices", "Capacity limits", /);
  const d = /key:"floorprices"[^}]*desc:"([^"]+)"/.exec(read('public/control-split.js'))[1]; assert.ok(d.length >= 20 && d.length <= 170 && /any screen/.test(d));
  assert.match(read('public/page-tours.js'), /sel: "#capCard", title: "Limits", desc: "The most any screen accepts\./);
  assert.match(read('public/layout-rules.js'), /top = L \? L\.safe\(\)\.guests : 20000/);
});

/* ---------------------------------------------------------------- builder + wizard */
const BJS = read('public/builder.js');
t('builder: CAPS by the shared rule, the one sentence, kept numbers stay, refusals instead of silent cuts, old cards cleared', () => {
  assert.match(BJS, /const LIM=\(BPStore\.limits && BPStore\.limits\.from\(pc\)\)/);
  const tc = BJS.slice(BJS.indexOf('function typedCap(n, max, kind)'), BJS.indexOf('async function setQuoteChairs'));
  const cap = new Function('toast', 'BPStore', tc + ';return typedCap;')((m) => { cap.last = m; }, { limits: { msg: (k, m) => k + '|' + m } });
  assert.equal(cap(25000, 20000, 'guests'), 20000); assert.equal(cap.last, 'guests|20000'); assert.equal(cap(100, 20000, 'guests'), 100);
  assert.match(BJS, /function keptOk\(kind, n\)/); assert.match(BJS, /QUOTE_KEPT=\{ guests:num\(cl\.guests\)/);
  assert.match(BJS, /if\(!capsOk\(o\)\) return;   \/\/ R324: guests \/ chairs \/ hall over the studio's limit/);
  assert.match(BJS, /if\(!wasOpen\) \$\('#c_results'\)\.innerHTML='';/); assert.match(BJS, /try\{ applyCapHints\(\); \}catch\(e\)\{\}   \/\/ R324: after the prefill/);
  assert.match(BJS, /if\(!el\.dataset\.capWired\)\{ el\.dataset\.capWired='1';/);
  assert.match(BJS, /if\(!\(e && e\.isTrusted\) \|\| !ceChairsManual\) return;/);
  assert.match(BJS, /\['input','change'\]\.forEach\(t=>\{ \$\('#c_guests'\)\.addEventListener\(t,ceAutoFill\);/);
  assert.match(BJS, /const cap=\+CAPS\.chairs\|\|0, top=\(n\)=>cap>0&&n>cap\?cap:n;/);
  assert.match(BJS, /persistSizing\(sizingPatch\(og\)\)/);
  assert.match(BJS, /if\(n>\+CAPS\.chairs && !keptOk\('chairs', n\)\)/, 'Use layout count never saves chairs over Max chairs');
  assert.match(BJS, /if\(!\(\+PRICING\.guests>=1\)\)/, '0 plates never makes the event 0 guests');
});
t('wizard: CAPS, change listener, notes, refuses to move on over a limit (a kept number stays), guests from the event head count', () => {
  const W = read('public/layout-wizard.js');
  assert.match(W, /CAPS: \(\) => \(typeof CAPS !== 'undefined' \? CAPS : undefined\),/);
  assert.match(W, /i\.addEventListener\('input', on\); i\.addEventListener\('change', on\);/);
  assert.match(W, /wizCap_/); assert.match(W, /const k = step > 0 \? overCap\(\) : ''; if \(k\) step = 0;/);
  assert.match(W, /if \(overCap\(\)\) \{ go\(0\); return; \}   \/\/ R324: never places/);
  assert.match(W, /const guests = posInt\(cl\.guests\) \|\| posInt\(PR\.guests\);/);
});

/* ---------------------------------------------------------------- public pages + server */
t('enquiry form and booklet: the studio limit from the server, public wording, unreadable numbers said', () => {
  const E = read('public/enquiry.js');
  assert.match(E, /var maxGuests = 100000, maxText = "";/); assert.match(E, /"Guests: a number from 1 to " \+ \(maxText \|\| maxGuests\.toLocaleString\("en-IN"\)\) \+ "\."/);
  assert.match(E, /validity\.badInput\) return err\("Guests: numbers only, without commas/);
  const B = read('public/booklet-pkg.js'); assert.match(B, /S\.cap = d && d\.guest_limit;/); assert.match(B, /\["Catering estimate", money\(estimate\(p, guests\), p\.currency\)\]/);
});
t('0497: ASCII, private helpers, 6 in-place patches + the quote safety net, no data change, registered everywhere', () => {
  const M = read('supabase/migrations/0497_r324_guest_limits.sql');
  assert.match(M, /_r324_tg_quote_counts\(\)\s+returns trigger language plpgsql security definer/, 'the safety net runs for signed-in staff (the parser is closed to them)');
  assert.ok(/^[\x00-\x7F]*$/.test(M), 'ASCII only');
  assert.equal((M.match(/select public\._a156_patch\(/g) || []).length, 6, 'enquiry info 1 + submit 2 + packages 1 + choose 2');
  assert.match(M, /create or replace function public\._studio_guest_limits\(p_org uuid\)\nreturns jsonb language plpgsql stable security definer set search_path = ''/);
  assert.match(M, /'guest_limit', \(public\._studio_guest_limits\(q\.org_id\) ->> 'guests'\)::integer/, 'the booklet follows Max guests');
  assert.match(M, /create trigger ab_r324_count_ceiling before insert or update of client, pricing on public\.quotes/);
  assert.doesNotMatch(M, /\b(alter table|delete from|truncate|update public\.)/i);
  assert.match(read('supabase/migrations/MANIFEST'), /^forward  supabase\/migrations\/0497_r324_guest_limits\.sql$/m);
  const A = read('supabase/APPLY-0497.sql'); assert.ok(A.includes(M.trim()), 'APPLY carries the migration verbatim'); assert.match(A, /^begin;$/m); assert.match(A, /^commit;$/m);
  assert.equal((A.match(/^(union all )?select '\d\d /gm) || []).length, 11);   // R324 review: + the safety net runs for signed-in staff
  assert.match(read('supabase/check-prod-overrides.json'), /"0497":/);
  assert.match(read('scripts/db-test/run-all.sh'), /run "r324-guest-limits-0497"/);
});

for (const [name, fn] of tests) { try { await fn(); n++; } catch (e) { console.error('FAIL', name); throw e; } }
console.log('r324-guest-limits: ' + n + ' passed');
