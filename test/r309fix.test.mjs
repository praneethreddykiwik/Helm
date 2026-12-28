// R309: the last small problems (behaviour where the page allows it, else the line that does it). SQL part: tests/db/r309-leftovers.sql
import test from 'node:test'; import assert from 'node:assert/strict'; import { readFileSync } from 'node:fs'; import vm from 'node:vm'; import { createRequire } from 'node:module';
const R = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8'), require = createRequire(import.meta.url);
const FLOW = R('public/flow.html'), STORE = R('public/store-api.js'), SETTLE = R('public/settlement.html');

test('Settings: a section or card scrolled to the top stops below the sticky header', () => {
  assert.match(R('public/control-split.css'), /\.cs-main,\.cs-main \.card\{scroll-margin-top:calc\(var\(--hb-top,60px\) \+ /);
});

test('pages with <base href="/">: an in-page link stays on the page', () => {
  const src = R('public/public-theme.js'), h = {}, main = { attrs: {}, hasAttribute(k) { return k in this.attrs; }, setAttribute(k, v) { this.attrs[k] = v; }, focus() { this.f = 1; }, scrollIntoView() {} };
  const doc = { documentElement: { setAttribute() {}, style: {}, getAttribute: () => 'light' }, addEventListener: (t, f) => { h[t] = f; }, querySelector: (s) => (s === 'base[href]' ? {} : null), getElementById: (i) => (i === 'main' ? main : null) };
  vm.runInNewContext(src, { document: doc, window: {}, localStorage: { getItem: () => null, setItem() {} }, MutationObserver: class { observe() {} } });
  const click = (href, x) => { const e = Object.assign({ target: { closest: () => ({ getAttribute: () => href }) }, preventDefault() { this.p = 1; } }, x); h.click(e); return !!e.p; };
  assert.equal(click('#main'), true); assert.equal(main.f, 1); assert.equal(main.attrs.tabindex, '-1');
  assert.equal(click('#nothing'), false, 'an unknown place is left alone'); assert.equal(click('#main', { ctrlKey: true }), false); assert.equal(click('#'), false);
  // every page with a base tag that has a # link loads this rule or the one in store-api.js
  const D = R('public/demo.html'); assert.doesNotMatch(D, /class="dm-nav[^"]*" href="#/); assert.equal((D.match(/href="\/demo#/g) || []).length, 7); assert.match(R('public/demo.js'), /a\.href = '\/demo#' \+ hash/);
  for (const p of ['demo', 'try', 'booklet', 'builder']) assert.match(R('public/' + p + '.html'), /public-theme\.js/);
});

test('/demo: no focus ring around the whole page part', () => { assert.match(R('public/demo.css'), /\.dm-main:focus-visible \{ outline: none; \}/); });

test('step 9 says when the client is asked again, and shows the state after a price is saved', () => {
  assert.doesNotMatch(FLOW, /Nothing here asks for approval again/);
  assert.match(FLOW, /real&&stale\?"The price changed after the client approved\./); assert.match(FLOW, /If the price "\+\(taken\?"goes up":"changes"\)\+" later, the client has to approve again\./);
  assert.match(FLOW, /await relock\(true,1\);/);
});

test('a new date never puts saved plates back to the guest count', () => {
  const a = FLOW.indexOf('  function syncClientMem(){'), body = FLOW.slice(a, FLOW.indexOf('\n  }\n', a) + 4);
  const run = (over, was, now, plates) => { const v = { c_guests: now, q_guests: plates, g_guests: '', q_guestsRo: '' }, el = new Proxy({}, { get: (t, k) => t[k] || (t[k] = { get value() { return v[k] ?? ''; }, set value(x) { v[k] = String(x); } }) });
    // R324: syncClientMem asks the studio's limits (guestsVerdict / hallVerdict / chairsVerdict) and reads boxes through boxVal
    const f = new Function('$', 'ev', 'qGuestsOverridden', 'budgetTouched', 'budgetFromRange', 'HelmSizing', 'chairsManual', 'chairsPriced', 'autoChairs', 'syncChairsUi', 'guestsVerdict', 'hallVerdict', 'chairsVerdict', 'boxVal', body + ';syncClientMem();return ev;');
    f((s) => el[s.slice(1)], { client: { guests: was } }, over, false, () => ({ v: null }), { merge: (c) => c }, true, true, () => null, () => {},
      (x) => ({ ok: true, value: x === '' ? null : +x }), () => ({ ok: true }), () => ({ ok: true }), (k) => v[k] ?? ''); return v.q_guests; };
  assert.equal(run(false, 200, '200', '180'), '180', 'only the date moved'); assert.equal(run(false, 200, '250', '180'), '250', 'the guest count moved: plates follow, as before');
  assert.equal(run(true, 200, '250', '180'), '180', 'typed by hand'); assert.equal(run(false, 200, '200', ''), '200', 'empty = the guest count');
});

test('a lead is let go when step 1 could not be saved', async () => {
  const a = FLOW.indexOf('  async function letLeadGo('), body = FLOW.slice(a, FLOW.indexOf('\n  }\n', a) + 4);
  const go = async (server, old, fail) => { const log = []; const S = { quotes: { get: async () => server }, leads: { unlinkQuote: async (l, q, s) => { if (fail) throw new Error('offline'); log.push('free ' + l + ' ' + s); }, linkQuote: async (l) => log.push('link ' + l) } }, L = { tied: (x) => log.push('tied ' + (x ? x.id : null)) };
    await new Function('BPStore', 'LEADP', 'id', body + ';return letLeadGo;')(S, L, 'Q')({ id: 'A', status: 'qualified' }, old, { name: 'Asha', email: 'a@x.in' }); return log; };
  assert.deepEqual(await go({ client: {} }, null), ['free A qualified', 'tied null']);
  assert.deepEqual(await go({ client: { name: 'Old' } }, { id: 'B', status: 'new' }), ['free A qualified', 'tied null', 'link B', 'tied B']);
  assert.deepEqual(await go({ client: { name: 'asha', email: 'A@x.in' } }, null), [], 'the save did land');
  assert.deepEqual(await go({ client: {} }, null, true), [], 'offline: the pair stays remembered');
  assert.match(FLOW, /catch\(e\)\{\s*if\(undoLead\) await undoLead\(\);/);
});

test('the remembered pair survives a reload, and is gone once step 1 is saved', () => {
  const { create } = require('../public/flow-lead-pick.js'), mem = {}, store = { getItem: (k) => mem[k] ?? null, setItem: (k, v) => { mem[k] = v; }, removeItem: (k) => { delete mem[k]; } };
  const mk = () => { const node = () => ({ children: [], setAttribute() {}, appendChild(c) { this.children.push(c); }, addEventListener() {}, removeChild() {}, removeAttribute() {}, dispatchEvent() {}, value: '' }); const f = { c_name: Object.assign(node(), { value: 'Asha' }) }, doc = { createElement: node, getElementById: (i) => f[i] || null }; globalThis.Event ??= class {}; return create({ doc, host: node(), quoteId: 'Q', storage: store, search: async () => ({ rows: [] }) }); };
  const p = mk(); p.pick({ id: 'A', name: 'Asha', status: 'new' }); p.tied({ id: 'A', name: 'Asha', status: 'new', maybe: true });
  const q = mk(); q.restore(); assert.equal(q.linked().id, 'A'); assert.equal(q.linked().maybe, true); assert.equal(q.chosen().id, 'A');
  q.saved(q.chosen()); assert.equal(mem['helm_flow_lead:Q:tied'], undefined); assert.equal(q.linked().maybe, undefined);
});

test('a vendor that was just paid shows "Updating…", not "Not paid"', () => {
  assert.match(SETTLE, /if\(r\)\{ payWait\(b\.dataset\.vpay\); moneyChanged\(\); \}/); assert.equal((SETTLE.match(/if\(my!==payNo\) return;/g) || []).length, 2);
  assert.match(R('public/vendor-bills-ui.js'), /helm:vendor-paid/); assert.match(SETTLE, /label\[for="e_amt"\],label\[for="r_amt"\]/);
});

test('Event day expects the same guests as Logistics', async () => {
  const a = STORE.indexOf('    async pullFromLogistics(quoteId, ask) {'), b = STORE.indexOf('return added;\n    },', a), body = STORE.slice(a, b) + 'return added;\n    }';
  const run = async (have, rows, ask) => { const out = have.map((x) => ({ ...x })), o = new Function('checklist', 'return {' + body + '}')({ list: async () => rows });
    Object.assign(o, { list: async () => out, add: async (q, g) => out.push({ id: 'n' + out.length, arrived: 0, ...g }), update: async (id, p) => Object.assign(out.find((x) => x.id === id), p) }); await o.pullFromLogistics('Q', ask); return out; };
  const sum = (l) => l.reduce((n, g) => n + g.expected, 0), L = [{ title: 'Family', qty: 80, status: 'open' }, { title: 'Friends', qty: 24, status: 'open' }, { title: 'Office', qty: 2, status: 'na' }];
  assert.equal(sum(await run([], L)), 104, 'a declined group is not expected');
  const typed = [{ id: '1', label: 'Family', expected: 80, arrived: 7 }, { id: '2', label: 'friends', expected: 20, arrived: 3 }, { id: '3', label: 'Office', expected: 2, arrived: 0 }], yes = async () => true;
  assert.deepEqual((await run(typed, L)).map((g) => g.expected), [80, 20, 2], 'opening the page never changes a number that is already there');
  assert.deepEqual((await run(typed, L, async () => false)).map((g) => g.expected), [80, 20, 2], 'No keeps the numbers');
  let seen; const later = await run(typed, L, async (d) => { seen = d; return true; });
  assert.deepEqual(seen.map((d) => [d.label, d.from, d.to, d.declined]), [['friends', 20, 24, false], ['Office', 2, 0, true]], 'the question lists every change');
  assert.equal(sum(later), 104); assert.deepEqual(later.map((g) => g.arrived), [7, 3, 0], 'who has arrived is never touched');
  assert.equal((await run([{ id: '1', label: 'VIP', expected: 20, arrived: 0 }], [{ title: 'VIP', qty: 0, status: 'open' }], yes))[0].expected, 20, 'no headcount there = the number here stays');
  assert.deepEqual((await run([{ id: '1', label: 'A', expected: 1 }, { id: '2', label: 'A', expected: 2 }], [{ title: 'A', qty: 9, status: 'open' }], yes)).map((g) => g.expected), [1, 2], 'two groups with one name are left alone');
});

test('client pages and forms', () => {
  for (const p of ['approve', 'portal']) assert.match(R('public/' + p + '.html'), /BPStore\._studioTax=/);
  assert.match(R('public/calendar.html'), /String\(c\.date\|\|""\)<BPStore\.todayLocal\(\)\?" past"/);
  const E = R('public/enquiry.js'), a = E.indexOf('  function today() {'), fn = E.slice(a, E.indexOf('\n\n', a)), at = (iso, off) => new Function('window', 'Date', fn + ';return today();')({ HelmCountry: { todayIn: () => iso } }, class { getFullYear() { return 2026; } getMonth() { return 11; } getDate() { return off; } });
  assert.equal(at('2026-12-18', 17), '2026-12-17'); assert.equal(at('2026-12-18', 18), '2026-12-18'); assert.equal(at('2026-12-17', 18), '2026-12-17');
  for (const [f, i] of [['index', 'ctForm'], ['contact-sales', 'cs-form'], ['suggest', 'sg-form']]) assert.match(R('public/' + f + '.html'), new RegExp('<form[^>]*id="' + i + '"[^>]*method="post"'), f + ': typed details never land in the address bar');
  for (const f of ['contact-sales', 'suggest']) assert.match(R('public/' + f + '.html'), /<body>\s*<a class="skip-link" href="#main">/);
  const v = JSON.parse(R('vercel.json')); for (const [s, d] of [['/contact', '/contact-sales'], ['/privacy-policy', '/privacy'], ['/tos', '/terms']]) assert.equal(v.redirects.find((x) => x.source === s).destination, d);
});

test('e-mail money: paise always as two digits, whole rupees unchanged', async () => {
  let M; try { M = await import('../supabase/functions/_shared/money.ts'); } catch (e) { assert.match(R('supabase/functions/_shared/money.ts'), /"en-IN", paise\)/); return; }
  assert.equal(M.symMoney(1000.5, 'INR'), '₹1,000.50'); assert.equal(M.symMoney(100000, 'INR'), '₹1,00,000'); assert.equal(M.symMoney(12500.5, 'AED'), 'AED 12,500.50');
});

test('0488 is listed once and runs after the migrations it needs', () => {
  const m = R('supabase/migrations/MANIFEST'); assert.equal((m.match(/forward  supabase\/migrations\/0488_r309_leftovers\.sql/g) || []).length, 1); assert.ok(m.indexOf('0488_r309') > m.indexOf('forward  supabase/migrations/0487_'));
  const s = R('supabase/migrations/0488_r309_leftovers.sql'); assert.doesNotMatch(s.replace(/^\s*--.*$/gm, ''), /\b(delete from|drop |truncate|alter table)\b/i); assert.match(s, /^[\x00-\x7F]*$/);
});
