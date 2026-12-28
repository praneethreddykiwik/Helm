#!/usr/bin/env node
/* R307 (the open review items on the pages): the shipping functions are lifted out of public/*.js / *.html and run with small
 * stand-ins. Pure Node, no browser, no network. */
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
const rd = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const require = createRequire(import.meta.url);
const HelmSizing = require('../public/event-sizing.js'), G = require('../public/reprice-guard.js'), FV = require('../public/flow-validate.js');
const js = rd('public/builder.js'), flow = rd('public/flow.html');
let n = 0; const t = async (name, f) => { await f(); n++; console.log('  ok - ' + name); };
const fn = (name, src = js) => {
  let start = src.indexOf('function ' + name + '('); assert.ok(start >= 0, name + ' exists');
  if (src.slice(start - 6, start) === 'async ') start -= 6;
  let i = src.indexOf('{', src.indexOf(')', start)), d = 0;
  for (; i < src.length; i++) { if (src[i] === '{') d++; else if (src[i] === '}' && --d === 0) break; }
  return src.slice(start, i + 1);
};
const J = (o) => JSON.parse(JSON.stringify(o));

/* ---------- gap_races-2: the floor builder and a teammate's price ---------- */
const total = (p) => ({ total: Math.round((p.chairs * p.chairPrice + p.guests * p.platePrice + (+p.other || 0) - (+p.discount || 0)) * (1 + (+p.gstPct || 0) / 100)) });
function builder({ approval = '', confirm = true, confirmHook = null, other = 1000, failRead = 0 } = {}) {
  const row = { id: 'q', status: 'quote', approvalStatus: approval, updatedAt: 1, client: { guests: 100, chairs: 70, chairsManual: false },
    pricing: { chairs: 70, chairPrice: 200, guests: 100, platePrice: 500, other: 1000, otherAuto: 1000, gstPct: 18, discount: 0, chairsManual: false } };
  row.pricing.total = total(row.pricing).total;
  const log = { save: 0, meta: 0, alerts: [], toasts: [], confirms: 0 };
  let reads = 0;
  const S = { quotes: { get: async () => { if (failRead && ++reads >= failRead) throw new Error('offline'); return J(row); },
      updateMeta: async (id, patch, lock) => { if (lock !== row.updatedAt) throw Object.assign(new Error('c'), { code: 'CONFLICT' }); log.meta++; Object.assign(row, J(patch)); row.updatedAt++; return J(row); } },
    quotationVersions: { save: async (id, p) => { log.save++; row.pricing = J(p); row.updatedAt++; return { label: 'Q2', total: p.total }; } },
    pricing: { quoteTotal: total, fromItems: () => ({ chairs: 70, objectsCost: B.env.other }) }, tax: { preserveSnapshot: (a, b) => b, snapshot: () => ({}), resolve: () => ({}) },
    plan: { get: async () => null } };
  const B = new Function('HelmSizing', 'G', 'BPStore', 'log', 'env', `const window={ HelmSizing, HelmRepriceGuard:G, BPUI:null }, RO=false, $=()=>null, inr=String, store={ items:[] };
    const PRICING={ chairPrice:200, platePrice:500, gstPct:18, layoutBase:0, serviceChargePct:0, guests:100, menuPlatePrice:null, packages:[] };
    let currentQuoteId='q', currentQuoteRow=null, currentQuoteGuard={}, pkgCleared=false, currentClient={}, currentPricing={}, _syncTimer=null, _lastAutoOther=null, _sizingBefore=null;
    const toast=m=>log.toasts.push(m), renderPrice=()=>{}, syncChairsPanel=()=>{}, updateQuoteBadge=()=>{}, buildMenuControls=()=>{}, layoutChairCount=()=>70, typedCap=n=>n, keptOk=()=>false, refreshQuoteKept=()=>{}, CAPS={}, syncQuotePricing=()=>{}, noteSizingBefore=()=>{};
    const BPUI=window.BPUI={ confirm:async()=>{ log.confirms++; if(env.hook) await env.hook(); return env.confirm; }, alert:async m=>{ log.alerts.push(m); }, toast:m=>log.toasts.push(m), friendlyError:e=>'ERR '+e.message };
    ${js.match(/let _repricePending=null, _repriceTold=false;/)[0]} ${js.match(/let _quoteSeen=null.*/)[0]} ${js.match(/const PRICE_CHANGED_MSG=.*/)[0]}
    ${['notePriceSeen', 'priceMoved', 'takeQuotePrice', 'syncQuotePricingNow', 'quotePricingNow', 'quoteChairsNow', 'eventGuests', 'keepQuoteSizing', 'saveClientFields', 'persistSizing', 'quoteHasNoChairs', 'setQuoteChairs', 'resetQuoteChairs', 'pkgNameKey', 'pkgFromQuoteName'].map((f) => fn(f)).join('\n')}
    return { env, sync:syncQuotePricingNow, PRICING, setQuoteChairs, persistSizing, resetQuoteChairs, panel:quotePricingNow, open:q=>{ currentClient=q.client; currentPricing=q.pricing; notePriceSeen(currentPricing); }, peek:()=>({ currentPricing, currentClient }) };`)(
    HelmSizing, G, S, log, { confirm, hook: confirmHook, other });
  B.open(J(row));
  const mate = (p) => { Object.assign(row.pricing, p); row.pricing.total = total(row.pricing).total; row.updatedAt++; };
  return { B, row, log, mate };
}

await t('gap_races-2: a sent quote - a price a teammate changed is kept, nothing is saved, the planner is told, the panel shows their number', async () => {
  const x = builder({ approval: 'sent', other: 6000 });
  x.mate({ platePrice: 900 }); const theirs = J(x.row.pricing);
  assert.equal(await x.B.sync({ interactive: true }), 'changed');
  assert.deepEqual(x.row.pricing, theirs); assert.equal(x.log.save + x.log.meta + x.log.confirms, 0);
  assert.match(x.log.alerts[0], /Nothing was overwritten.*yours was not saved.*floor plan is safe/);
  assert.equal(x.B.panel().platePrice, 900);
  assert.equal(await x.B.sync({ interactive: true }), true, 'saving again asks and then works on THEIR price');
  assert.deepEqual([x.row.pricing.platePrice, x.row.pricing.other, x.log.save, x.log.confirms], [900, 6000, 1, 1]);
});
await t('gap_races-2: changed while the question was open (price, or the client approved meanwhile) = nothing saved', async () => {
  let x; x = builder({ approval: 'sent', other: 6000, confirmHook: () => x.mate({ discount: 500 }) });
  assert.equal(await x.B.sync({ interactive: true }), 'changed'); assert.equal(x.log.save, 0); assert.equal(x.row.pricing.discount, 500);
  let y; y = builder({ approval: 'sent', other: 6000, confirmHook: () => { y.row.approvalStatus = 'approved'; y.row.updatedAt++; } });
  assert.equal(await y.B.sync({ interactive: true }), 'changed'); assert.equal(y.log.save, 0);
  const z = builder({ approval: 'sent', other: 6000, failRead: 2 });
  assert.equal(await z.B.sync({ interactive: true }), false); assert.equal(z.log.save, 0, 'could not look = not saved');
});
await t('gap_races-2: a draft - the silent price write never puts old plates / plate rate over a teammate\'s; their discount simply stays', async () => {
  const x = builder({ other: 6000 }); x.mate({ guests: 250, platePrice: 900 }); const theirs = J(x.row.pricing);
  assert.equal(await x.B.sync(), 'changed'); assert.deepEqual(x.row.pricing, theirs); assert.match(x.log.toasts[0], /changed elsewhere/);
  assert.equal(await x.B.sync(), true); assert.deepEqual([x.row.pricing.guests, x.row.pricing.platePrice, x.row.pricing.other], [250, 900, 6000]);
  const y = builder({ other: 6000 }); y.mate({ discount: 700 });
  assert.equal(await y.B.sync(), true); assert.deepEqual([y.row.pricing.discount, y.row.pricing.other, y.log.toasts.length], [700, 6000, 0]);
  const z = builder({ failRead: 1 }); assert.equal(await z.B.sync(), false); assert.equal(z.log.meta, 0);
});
await t('gap_races-2: no false alarm - opening, drawing only, our own saves one after the other, a client name changed elsewhere', async () => {
  const x = builder({ approval: 'sent' });
  assert.equal(await x.B.sync({ interactive: true }), true); x.B.env.other = 3000; assert.equal(await x.B.sync({ interactive: true }), true);
  x.row.client.name = 'New name'; x.row.updatedAt++; x.B.env.other = 4000; assert.equal(await x.B.sync({ interactive: true }), true);
  assert.deepEqual([x.log.alerts.length, x.log.save, x.row.pricing.other, x.row.client.name], [0, 2, 4000, 'New name']);
  const y = builder(); y.B.env.other = 2000; const a = y.B.sync(); y.B.env.other = 2500; const b = y.B.sync({ interactive: true });
  assert.deepEqual([await a, await b, y.log.alerts.length + y.log.toasts.length], [true, true, 0], 'two saves at once wait for each other');
});
await t('gap_races-2: the price fields compared: empty = 0, rounding and worked-out copies do not count', () => {
  assert.deepEqual(G.moved({ chairs: '70', total: 100.4, otherAuto: 1 }, { chairs: 70, total: 100, discount: 0, coupon: null, computed: {}, catering: { mode: 'inhouse' } }), []);
  assert.deepEqual(G.moved({ chairs: 70 }, { chairs: 70, coupon: { kind: 'percent', value: 5 }, couponCode: 'X', catering: { mode: 'client' }, taxInclusive: true }), ['coupon', 'couponCode', 'catering', 'taxInclusive']);
});

/* ---------- quote-8: 0 chairs ---------- */
await t('quote-8: 0 chairs typed on purpose stays 0 through the flow and the builder; empty = 70%; drawing seats never prices them', async () => {
  const cl = HelmSizing.merge({ guests: 100 }, { chairs: '0', chairsManual: true });
  assert.equal(HelmSizing.quoteChairs(cl, {}, 70), 0); assert.equal(HelmSizing.quoteChairs(HelmSizing.merge(cl, { chairs: '' }), {}, null), 70);
  assert.equal(FV.quote({ q_chairs: '0' }).errors.q_chairs, undefined); assert.match(FV.quote({ q_chairs: '-2' }).errors.q_chairs, /negative/);
  assert.match(flow, /value!=="" && !\(\+\$\("#q_chairs"\)\.value>=0\)/); assert.match(flow, /label:"Chairs",min:0/);
  const x = builder(); await x.B.setQuoteChairs('0'); assert.equal(await x.B.sync(), true);
  assert.deepEqual([x.row.pricing.chairs, x.row.client.chairs, x.row.client.chairsManual], [0, 0, true]);
  await x.B.persistSizing({ chairs: 140, chairsManual: false, guests: 200, hallLen: 90 });   // a layout drawn with 140 seats
  assert.deepEqual([x.B.panel().chairs, x.row.client.guests, x.row.client.hallLen], [0, 200, 90]);
  await x.B.resetQuoteChairs(); assert.equal(x.B.panel().chairs, 140, '"reset to 70%" still works');
  const k = builder({ approval: 'sent', confirm: false }); Object.assign(k.row.pricing, { chairs: 0, chairsManual: true }); Object.assign(k.row.client, { chairs: 0, chairsManual: true }); k.row.pricing.total = total(k.row.pricing).total; k.B.open(J(k.row));
  await k.B.setQuoteChairs(50); assert.equal(await k.B.sync({ interactive: true }), 'kept'); assert.deepEqual([k.row.client.chairs, k.B.panel().chairs, k.row.pricing.chairs], [0, 0, 0], '"Keep quote" brings the 0 back');
  const y = builder(); await y.B.setQuoteChairs(-3); assert.equal(y.log.meta, 0);
});
await t('quote-8: a quote the client has with 0 chairs shows its own 0, not 70%', () => {
  const run = (pr) => new Function('pr', `let chairsManual=false, chairsPriced=false, ev={pricing:pr}; const box={value:'70'}, $=()=>box, committedQuote=()=>true, savedTotal=()=>pr.total, syncChairsUi=()=>{};
    ${fn('seedPricedChairs', flow)} seedPricedChairs(false); return box.value;`)(pr);
  assert.equal(run({ chairs: 0, total: 500 }), 0); assert.equal(run({ total: 500 }), '70'); assert.equal(run({ chairs: 80, total: 500 }), 80);
});
/* ---------- reliability-5: one event reads only its own day ---------- */
const STORE = rd('public/store-api.js');
async function storeOver(db) {
  const { default: vm } = await import('node:vm');
  const read = { rows: 0, calls: 0 }, mem = () => { const m = new Map(); return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k), key: () => null, length: 0 }; };
  const session = { user: { id: 'u-1', email: 'a@a.test' }, access_token: 'x' };
  const from = (table) => { const f = [], ord = []; let rng = null;
    const run = () => { let d = (db[table] || []).filter((r) => f.every((x) => x(r)));
      ord.slice().reverse().forEach(([c, asc]) => { d = d.slice().sort((a, b) => (String(a[c]) < String(b[c]) ? -1 : String(a[c]) > String(b[c]) ? 1 : 0) * (asc ? 1 : -1)); });
      if (rng) d = d.slice(rng[0], rng[1] + 1); read.calls++; read.rows += d.length; return Promise.resolve({ data: J(d), error: null }); };
    const b = { select: () => b, eq: (c, v) => { f.push((r) => r[c] === undefined || r[c] === v); return b; }, neq: (c, v) => { f.push((r) => r[c] !== v); return b; },
      is: (c, v) => { f.push((r) => (r[c] === undefined ? null : r[c]) === v); return b; }, not: (c, op, v) => { f.push((r) => (r[c] === undefined ? null : r[c]) !== v); return b; },
      in: (c, v) => { assert.ok(v.length <= 100); f.push((r) => v.includes(r[c])); return b; }, order: (c, o) => { ord.push([c, !(o && o.ascending === false)]); return b; },
      range: (x, y) => { rng = [x, y]; return b; }, limit: (x) => { rng = [0, x - 1]; return b; }, or: () => b, ilike: () => b, gte: () => b, lte: () => b, lt: () => b, gt: () => b,
      single: () => run().then((r) => ({ data: r.data[0] || null, error: null })), then: (a, z) => run().then(a, z) };
    b.maybeSingle = b.single; return b; };
  const client = { from, rpc: (n) => Promise.resolve({ data: n === 'current_org_id' ? 'org-1' : n === 'password_change_required' ? false : null, error: null }),
    auth: { getSession: async () => ({ data: { session } }), onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }), refreshSession: async () => ({ data: { session }, error: null }), signOut: async () => ({ error: null }),
      mfa: { getAuthenticatorAssuranceLevel: async () => ({ data: { currentLevel: 'aal1', nextLevel: 'aal1' }, error: null }) } } };
  const el = () => ({ style: {}, setAttribute() {}, appendChild() {}, addEventListener() {}, querySelector: () => null, remove() {} });
  const win = { SUPABASE_CONFIG: { url: 'https://abcdefghijklmnopqrst.supabase.co', anonKey: 'anon' }, supabase: { createClient: () => client }, localStorage: mem(), sessionStorage: mem(),
    location: { pathname: '/event', search: '', hash: '', origin: 'https://x.test', href: '', hostname: 'x.test', replace() {}, reload() {} }, navigator: { onLine: true },
    document: { readyState: 'complete', addEventListener() {}, removeEventListener() {}, currentScript: { src: 'https://x.test/store-api.js' }, createElement: el, head: { appendChild() {} }, body: { appendChild() {}, removeChild() {}, children: [] },
      documentElement: { setAttribute() {}, getAttribute: () => 'light', classList: { contains: () => false, add() {}, remove() {} } }, querySelector: () => null, querySelectorAll: () => [], getElementById: () => null },
    fetch: async () => ({ ok: false, status: 503, json: async () => ({}) }), addEventListener() {}, removeEventListener() {}, setTimeout: (fn, ms) => { if (!ms || ms < 1000) { try { fn(); } catch (e) {} } return 0; }, clearTimeout() {}, setInterval: () => 0, clearInterval() {},
    atob: (x) => Buffer.from(x, 'base64').toString('binary'), console: { log() {}, info() {}, warn() {}, error() {} } };
  win.window = win; win.globalThis = win; vm.createContext(win); vm.runInContext(STORE, win, { filename: 'store-api.js' }); await win.BPStore.init();
  return { S: win.BPStore, read };
}
// a made-up studio: many events a day, closed / cancelled / archived / undated ones, shared crew, vendors, stock and venues
function studio(seed, events, days) {
  let s = seed; const rnd = (n) => { s = (s * 1103515245 + 12345) % 2147483648; return Math.floor(s / 65536) % n; }, id = (p, i) => p + '0000000-0000-4000-8000-' + String(i).padStart(12, '0');
  const db = { quotes: [], event_tasks: [], event_plan: [], event_resources: [], inventory_reservations: [], inventory_items: [], crew: [], vendors: [], profiles: [{ id: 'u-1', role: 'admin' }], pricing_config: [] };
  for (let i = 0; i < 30; i++) { db.inventory_items.push({ id: id('1', i), name: 'Item ' + i, total_qty: rnd(40), unit: 'pcs', active: i % 7 !== 0 }); db.vendors.push({ id: id('2', i), name: 'Vendor ' + i, active: true }); db.crew.push({ id: id('3', i), name: 'Crew ' + i, active: true }); }
  for (let i = 0; i < events; i++) { const q = id('a', i), dd = rnd(days + 1);
    db.quotes.push({ id: q, code: 'C' + i, title: 'E' + i, status: ['quote', 'confirmed', 'confirmed', 'cancelled'][rnd(4)], lifecycle_stage: ['planning', 'planning', 'planning', 'closed'][rnd(4)], event_date: dd === days ? null : '2026-11-' + String(dd + 1).padStart(2, '0'),
      event_time: [null, '10:00', '11:30', '18:00', '6:30 PM'][rnd(5)], updated_at: '2026-10-' + String(10 + rnd(20)), archived_at: rnd(9) ? null : '2026-10-01', deleted_at: rnd(15) ? null : '2026-10-01', client: { venue: rnd(3) ? '' : 'Hall ' + rnd(3) } });
    if (rnd(3)) db.event_plan.push({ quote_id: q, org_id: 'org-1', venue_name: rnd(4) ? 'Hall  ' + rnd(4) : '', venue_address: rnd(2) ? 'Road ' + rnd(3) : '' });
    for (let k = rnd(4); k > 0; k--) { const n = db.event_tasks.length;
      db.event_tasks.push({ id: id('b', n), org_id: 'org-1', quote_id: q, crew_id: rnd(6) ? id('3', rnd(12)) : null, title: 't', status: ['pending', 'done', 'pending'][rnd(3)] });
      db.event_resources.push({ id: id('c', n), org_id: 'org-1', quote_id: q, vendor_id: rnd(6) ? id('2', rnd(12)) : null, label: 'x', status: ['booked', 'cancelled', 'booked'][rnd(3)] });
      db.inventory_reservations.push({ id: id('d', n), org_id: 'org-1', quote_id: q, item_id: id('1', rnd(30)), qty: rnd(30), status: ['reserved', 'allocated', 'released'][rnd(3)], created_at: '2026-10-' + String(10 + rnd(20)) }); } }
  return db;
}
await t('reliability-5: for every event of made-up studios the one-day read gives exactly the clashes the whole history gives', async () => {
  let clashes = 0, checked = 0; const types = new Set();
  for (const [seed, ev, days] of [[7, 160, 20], [99, 90, 4], [2026, 60, 28], [5, 320, 2]]) {
    const db = studio(seed, ev, days), { S } = await storeOver(db), all = J((await S.calendar.load()).conflicts);
    for (const q of db.quotes) { const mine = J(await S.calendar.conflictsForEvent(q.id)), was = all.filter((c) => c.events.some((e) => e.id === q.id));
      const key = (l) => l.map((c) => JSON.stringify(Object.assign({}, c, { events: c.events.map((e) => e.id).sort() }))).sort();
      assert.deepEqual(key(mine), key(was), q.code); clashes += was.length; checked++; was.forEach((c) => types.add(c.type)); } }
  assert.ok(checked === 630 && clashes > 400 && types.size === 4, checked + ' events, ' + clashes + ' clashes');
});
await t('reliability-5: "would this clash?" gives the same answer as before, and both read a small part of a big studio', async () => {
  const db = studio(31, 900, 28), { S, read } = await storeOver(db), live = (e) => e.status !== 'cancelled' && e.lifecycle_stage !== 'closed' && !e.archived_at && !e.deleted_at;
  let yes = 0; for (let i = 0; i < 40; i++) { const date = '2026-11-' + String(1 + i % 28).padStart(2, '0'), crewId = db.crew[i % 12].id, ex = db.quotes[i * 3].id;
    const want = db.event_tasks.some((x) => x.crew_id === crewId && x.quote_id !== ex && db.quotes.some((e) => e.id === x.quote_id && e.event_date === date && live(e)));
    assert.equal((await S.calendar.wouldClash({ date, crewId, excludeQuote: ex })).clash, want); yes += want; }
  assert.ok(yes > 3 && yes < 40);
  const dated = db.quotes.find((e) => e.event_date && live(e));
  read.rows = 0; await S.calendar.conflictsForEvent(dated.id); const small = read.rows; read.rows = 0; await S.calendar.load(); const big = read.rows;
  assert.ok(small * 8 < big, small + ' rows instead of ' + big); console.log('     (' + small + ' rows read instead of ' + big + ')');
  const none = db.quotes.find((e) => !e.event_date); assert.equal((await S.calendar.conflictsForEvent(none.id)).length, 0);
});
/* ---------- client-6 ---------- */
await t('client-6: the Quotes list asks for the mobile number before it makes an approval link; a trial needs an e-mail only; an approved quote is not stopped', async () => {
  const run = async ({ client, trial = false, status = 'none', stale = false, answer = false }) => { const log = { asked: 0, url: '' };
    const ok = await new Function('log', 'a', `const BPStore={ quotes:{ get:async()=>({ client:a.client, approvalStatus:a.status }) }, trialOrg:{ status:async()=>({ is_trial_org:a.trial }) } }, BPUI={ confirm:async()=>{ log.asked++; return a.answer; } },
      quotes=[], staleSet=new Set(a.stale?['q']:[]), location={ set href(v){ log.url=v; } }; ${fn('clientCanApprove', rd('public/quotes.html'))} return clientCanApprove('q');`)(log, { client, trial, status, stale, answer }); return [ok, log.asked, log.url]; };
  assert.deepEqual(await run({ client: { phone: '+91 98998 98999' } }), [true, 0, '']);
  assert.deepEqual(await run({ client: { email: 'a@b.in' } }), [false, 1, '']);
  assert.deepEqual(await run({ client: { email: 'a@b.in' }, answer: true }), [false, 1, 'flow.html?quote=q#sec-client']);
  assert.deepEqual(await run({ client: { email: 'a@b.in' }, trial: true }), [true, 0, '']); assert.deepEqual(await run({ client: {}, trial: true }), [false, 1, '']);
  assert.deepEqual(await run({ client: {}, status: 'approved' }), [true, 0, '']); assert.deepEqual(await run({ client: {}, status: 'approved', stale: true }), [false, 1, '']);
  assert.match(rd('public/quotes.html'), /async function sendApprovalLink\(id, fresh\)\{\s*if\(!\(await clientCanApprove\(id\)\)\) return;/);
});
/* ---------- a11y-4 ---------- */
await t('a11y-4: contact sales and suggestions ask only while something typed is not sent; an e-mail link never asks', () => {
  for (const [file, form, box] of [['public/contact-sales.js', 'cs-form', 'cs-city'], ['public/suggest.js', 'sg-form', 'sg-message']]) {
    const src = rd(file), at = src.indexOf('  // R307: something is typed'), cut = src.slice(at, src.indexOf('})();', at) + 5), on = {}, els = {};
    const $ = (id) => (els[id] = els[id] || { value: '', hidden: false }); $(form);
    new Function('$', 'form', 'window', 'document', cut)($, els[form], { addEventListener: (k, f) => { on[k] = f; } }, { addEventListener: (k, f) => { on[k] = f; } });
    const asks = () => { let p = false; on.beforeunload({ preventDefault() { p = true; } }); return p; };
    assert.equal(asks(), false); $(box).value = '  '; assert.equal(asks(), false); $(box).value = 'Pune'; assert.equal(asks(), true);
    els[form].hidden = true; assert.equal(asks(), false, 'sent'); els[form].hidden = false;
    on.click({ target: { closest: () => ({ getAttribute: () => 'mailto:sales@helm.events' }) } }); assert.equal(asks(), false, 'mail link');
  }
  assert.match(rd('public/settlement.html'), /typed\(\["#e_who","#e_desc"\],"#e_amt"\)/); assert.match(rd('public/runsheet.html'), /g\.isDirty=\(\)=>canEdit && !!\$\("#r_title"\)/);
  assert.equal((rd('public/vendor-bills-ui.js').match(/td\.vbTyped = null/g) || []).length, 2, 'payout and void: no question after a save');
});
/* ---------- gap_uae-6 / gap_uae-3 ---------- */
await t('gap_uae-6: outside India the cash card has no TDS / tax return sentence; India unchanged', async () => {
  const { default: vm } = await import('node:vm');
  const rows = (country) => { const w = { BPStore: { studioTax: () => ({ country }), taxWord: (s) => (country === 'IN' ? s : s.replace(/\bGST\b/g, 'VAT')) } }; w.window = w; w.document = { addEventListener() {}, readyState: 'complete', querySelectorAll: () => [] };
    const c = vm.createContext(Object.assign(w, { console })); vm.runInContext(rd('public/money-cash-ui.js'), c); const A = Object.values(c).find((v) => v && v.explainRows); return J(A.explainRows({ profit: 1, client_tds: 100, vendor_tds: 50 }, String)).map((r) => r.label + ' / ' + r.sub).join('\n'); };
  assert.match(rows('IN'), /TDS kept by the client.*Claim it back in your tax return\./); assert.doesNotMatch(rows('AE'), /TDS|tax return/); assert.match(rows('AE'), /Tax kept by the client.*Ask your accountant/);
});
await t('gap_uae-3: the Item prices step says the prices are rupee samples - outside India, until the studio sets its own', () => {
  const W = require('../public/onboarding-wizard.js'), A = { country: 'AE', currency: 'AED' }, base = { chairPrice: 200, platePrice: '500' };
  assert.match(W.sampleNote(base, A, false), /chair and plate prices.*not real AED prices/); assert.equal(W.sampleNote(base, { country: 'IN', currency: 'INR' }, false), '');
  assert.match(W.sampleNote({ chairPrice: 12, platePrice: 90 }, A, false), /item prices behind/); assert.equal(W.sampleNote({ chairPrice: 12, platePrice: 90 }, A, true), ''); assert.equal(W.sampleNote({ chairPrice: 12, platePrice: 90 }, A, null), '');
});
/* ---------- public-5 / admin-4 ---------- */
await t('public-5: GST is on top of the plan price everywhere, as checkout works it out', () => {
  for (const f of ['public/index.html', 'public/pricing.html', 'public/llms.txt', 'public/checkout.js', 'public/plan-cards.js', 'public/signup-flow.js', 'public/login.html']) assert.doesNotMatch(rd(f), /(Studios in India|price)[^.<]{0,60}incl(\.|uding|udes) GST/i, f);
  assert.match(rd('public/pricing.html'), /billed in &#8377;, plus GST\./); assert.match(rd('public/index.html'), /billed in &#8377;, plus GST\./);
});
await t('admin-4: Starter is said to have roles, inventory and the portal; the stated difference is the team size; three lists agree', () => {
  const list = (f) => [...rd(f).matchAll(/code: "(starter|studio)"[\s\S]*?features: (\[[^\]]*\])/g)].slice(0, 2).map((m) => JSON.parse(m[2])), a = list('public/plan-cards.js');
  assert.deepEqual(a, list('public/checkout.js'));
  const html = rd('public/pricing.html'), card = (c) => [...html.slice(html.indexOf('data-plan="' + c + '"')).split('</ul>')[0].matchAll(/<li>([^<]*)<\/li>/g)].map((m) => m[1]);
  assert.deepEqual(a, [card('starter'), card('studio')]);
  assert.match(a[0].join(), /roles and access.*Inventory.*Client portal/); assert.deepEqual(a[1], ['Everything in Starter, the same tools', 'Up to 15 team members instead of 3']); assert.ok(a[0].length <= 8, 'the sign-up cards show at most 8 lines');
});
console.log('r307ui: ' + n + ' passed');
