// R332 caps: a price per chair / plate (Settings default prices, chair / plate types, quotes) can be at most 10,00,000 - ONE
// number (BPStore.limits.PRICE_MAX + the server's _r332_unit_price_max, 0505); a price already saved over it stays; a discount %
// stays 0..100 and a discount amount never more than the subtotal (server too now); round tables never more than Max guests
// (Settings, builder, wizard; server too). Store-api sandbox + pricing-form-core + source checks + the 0505 SQL shape.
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


t('BPStore.limits: one per-unit price ceiling 10,00,000; a NEW price over it is refused, a kept one stays', async () => {
  const { S } = await makeEnv(); const L = S.limits;
  assert.equal(L.PRICE_MAX, 1000000);
  assert.equal(L.priceMsg('Price / plate'), 'Price / plate can be at most 10,00,000.');
  assert.deepEqual({ ...L.priceCheck(1000000) }, { ok: true, kept: false });
  assert.deepEqual({ ...L.priceCheck(1000000000, { label: 'Price / plate' }) }, { ok: false, error: 'Price / plate can be at most 10,00,000.' });
  assert.equal(L.priceCheck(5000000, { keep: 5000000 }).kept, true, 'a price the record already holds stays');
  assert.equal(L.priceCheck(5000001, { keep: 5000000 }).ok, false, 'a changed big price is refused');
});
t('BPStore.limits.tablesFrom: Max round tables (1..1,00,000, 2,000 unset), never more than Max guests; reads keep it in step', async () => {
  const { S } = await makeEnv({ get_pricing_config: () => ({ data: { maxGuests: 500, maxRoundTables: 900 }, error: null }), set_pricing_config: (a) => ({ data: a.p, error: null }) });
  const L = S.limits;
  assert.equal(L.tablesFrom(null), 2000);
  assert.equal(L.tablesFrom({ maxRoundTables: 300 }), 300);
  assert.equal(L.tablesFrom({ maxGuests: 500, maxRoundTables: 900 }), 500, 'never more tables than guests');
  assert.equal(L.tablesFrom({ maxGuests: 1000 }), 1000, 'the 2,000 default is also held to Max guests');
  for (const bad of [0, -3, 'abc', '1e5', true]) assert.equal(L.tablesFrom({ maxRoundTables: bad }), 2000, String(bad));
  assert.equal(L.tablesFrom({ maxRoundTables: 500000, maxGuests: 100000 }), 100000);
  await L.get(); assert.equal(L.tablesNow(), 500);
  await S.config.setPricing({ maxGuests: 3000, maxRoundTables: 250 }); assert.equal(L.tablesNow(), 250);
});
t('pricing-form-core: chair / plate 0..10,00,000 (the same ceiling); a price already saved above it stays; coupon / layout fee unchanged', () => {
  const PF = require('../public/pricing-form-core.js');
  assert.equal(PF.LIMITS.UNIT_PRICE_MAX, 1000000); assert.equal(PF.LIMITS.MONEY_MAX, 10000000);
  const raws = (o) => Object.assign({ chairPrice: '200', platePrice: '500', gstPct: '18', cateringGstPct: '5', serviceChargePct: '', layoutBase: '', conflictBufferHours: '' }, o);
  assert.equal(PF.validatePricing(raws({ platePrice: '1000000' })).ok, true);
  assert.equal(PF.validatePricing(raws({ platePrice: '1000000000' })).errors.platePrice, 'Price / plate can be at most ₹10,00,000.');
  // kept: the box still holds the saved 50,00,000 -> the rest saves; a different big number is refused
  assert.equal(PF.validatePricing(raws({ platePrice: '5000000' }), {}, {}, { platePrice: 5000000 }).ok, true);
  assert.match(PF.validatePricing(raws({ platePrice: '5000001' }), {}, {}, { platePrice: 5000000 }).errors.platePrice, /at most ₹10,00,000/);
  assert.match(PF.validatePricing(raws({ chairPrice: '20000000' }), {}, {}, { chairPrice: 20000000 }).errors.chairPrice, /at most/, 'never above the old 1,00,00,000');
  assert.equal(PF.checkCouponValue('10000000', 'flat').ok, true, 'a flat coupon keeps its own 1,00,00,000');
  assert.equal(PF.validatePricing(raws({ layoutBase: '100000000' })).ok, true);
});
t('Settings: chair / plate types and Max round tables use the limits; the Default pricing card passes the saved prices', () => {
  const C = read('public/control.html');
  assert.match(C, /const pc=BPStore\.limits\.priceCheck\(r\.value,\{label:field\}\); if\(!pc\.ok\)\{ BPUI\.fieldError\(inp,pc\.error\); return null; \}/);
  assert.match(C, /PF\.validatePricing\(raws,ctx,flags,pricingLoaded\?pricingCfg:null\)/);
  assert.match(C, /if\(moved && patch\.maxRoundTables>patch\.maxGuests\)\{ fail\("Max round tables can't be more than Max guests \("\+L\.fmt\(patch\.maxGuests\)\+"\) — every table seats at least one guest\.","cap_tables"\); return; \}/);
});
t('builder + wizard: round tables at most the studio limit, never more than Max guests', () => {
  const B = read('public/builder.js'), W = read('public/layout-wizard.js');
  assert.match(B, /tables:\(BPStore\.limits && BPStore\.limits\.tablesFrom \? BPStore\.limits\.tablesFrom\(pc\) : Math\.min\(\+pc\.maxRoundTables\|\|CAPS\.tables, LIM\.guests\)\)/);
  assert.match(B, /tables:\(BPStore\.limits\.tablesNow\?BPStore\.limits\.tablesNow\(\):Math\.min\(CAPS\.tables, L\.guests\)\)/);
  assert.match(W, /'tables', 0, tablesCap\(\), 'Default = seats ÷ 8'\)/);
  assert.match(W, /const tablesCap = \(\) => \{ const c = g\('CAPS'\), n = c \? Math\.floor\(\+c\.tables\) : 0; return n > 0 \? n : 2000; \};/);
});
t('discount: % stays 0..100 and an amount over the subtotal is refused on the page (unchanged rules still in place)', () => {
  const ctx = { console }; vm.createContext(ctx); vm.runInContext(read('public/quote-state.js'), ctx);
  assert.equal(ctx.HelmDiscount.rawError('0', '150'), "Discount % can't be more than 100.");
  assert.equal(ctx.HelmPriceLines.discountProblem({ discount: 60000 }, { subtotal: 55000 }).message, 'Discount is more than the subtotal.');
  assert.equal(ctx.HelmPriceLines.discountProblem({ discount: 55000 }, { subtotal: 55000 }), null);
});
t('0505: ASCII, additive (no table / row change), one patch of set_pricing_config, three checks, registered everywhere', () => {
  const M = read('supabase/migrations/0505_r332_price_caps.sql');
  assert.ok(/^[\x00-\x7F]*$/.test(M), 'ASCII only');
  assert.doesNotMatch(M, /\b(alter table|delete from|truncate|update public\.|add constraint|create temp)/i);
  assert.match(M, /select 1000000::numeric;/);
  assert.equal((M.match(/select public\._a156_patch\(/g) || []).length, 1);
  assert.match(M, /create trigger ab_r332_price_caps before insert or update of pricing on public\.quotes/);
  assert.match(M, /create trigger ab_r332_type_price before insert or update of price on public\.chair_types/);
  assert.match(M, /create trigger ab_r332_type_price before insert or update of price on public\.plate_types/);
  assert.match(M, /_r332_tg_quote_prices\(\)\nreturns trigger language plpgsql security definer/);
  assert.match(read('supabase/migrations/MANIFEST'), /^forward  supabase\/migrations\/0505_r332_price_caps\.sql$/m);
  const A = read('supabase/APPLY-0505.sql'); assert.ok(A.includes(M.trim()), 'APPLY carries the migration verbatim'); assert.match(A, /^begin;$/m); assert.match(A, /^commit;$/m);
  assert.equal((A.match(/^(union all )?select '\d\d /gm) || []).length, 8);
  assert.match(read('scripts/db-test/run-all.sh'), /run "r332-price-caps-0505"/);
  assert.match(read('supabase/CHECK-PROD-MIGRATIONS.sql'), /0505/);
  // the client constant and the server constant are the same number
  assert.match(read('public/store-api.js'), /const PRICE_MAX = 1000000, TABLES_DEFAULT = 2000;/);
});

for (const [name, fn] of tests) { try { await fn(); n++; } catch (e) { console.error('FAIL', name); throw e; } }
console.log('r332-caps: ' + n + ' passed');
