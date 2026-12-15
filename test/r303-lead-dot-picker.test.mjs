// R303: (1) the blue "not opened yet" dot on Leads, (2) "Fill from a lead" in step 1 of the quote flow.
// The database side (one client never becomes two leads) is proven in tests/db/r303-lead-pick.sql.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const P = require('../public/flow-lead-pick.js');

test('picking a lead fills only what it has', () => {
  const o = { today: '2026-12-15', canonType: (t) => (t === 'wedding' ? 'Wedding' : t), fmtMoney: (n) => 'M' + n };
  assert.deepEqual(P.plan({ name: ' Asha ', phone: '9899898999', event_type: 'wedding', event_date: '2027-02-18', guest_count: 300, budget: 500000 }, o),
    { values: { c_name: 'Asha', c_phone: '9899898999', c_type: 'Wedding', c_date: '2027-02-18', c_guests: '300', d_bmax: 'M500000' }, notes: [] });
  assert.deepEqual(P.plan({ name: 'Only name' }, o), { values: { c_name: 'Only name' }, notes: [] });
  assert.deepEqual(P.plan(null, o), { values: {}, notes: [] });
});
test('what step 1 would refuse is left empty and explained: past date, too many guests, zero budget', () => {
  const x = P.plan({ name: 'A', event_date: '2026-09-30', guest_count: 200000, budget: 0 }, { today: '2026-12-15', fmtDate: () => '30/09/2026' });
  assert.deepEqual(x.values, { c_name: 'A' });
  assert.equal(x.notes.length, 2); assert.match(x.notes[0], /30\/09\/2026.*has passed/);
  assert.equal(P.plan({ event_date: '2026-12-15' }, { today: '2026-12-15' }).values.c_date, '2026-12-15', 'today is fine');
});
test('the list line under a lead', () => {
  assert.equal(P.line({ event_type: 'Birthday', event_date: '2027-01-02', guest_count: 80, phone: '99' }, { fmtDate: () => '02/01/2027' }), 'Birthday · 02/01/2027 · 80 guests · 99');
  assert.equal(P.line({}, {}), '');
});
test('the picker builds nodes only and its typing never counts as an edit of the quote', () => {
  const s = r('public/flow-lead-pick.js');
  assert.doesNotMatch(s, /innerHTML|insertAdjacentHTML|document\.write/);
  assert.match(s, /\["input", "change"\]\.forEach\(function \(t\) \{ host\.addEventListener\(t, function \(e\) \{ e\.stopPropagation\(\); \}\); \}\);/);
});
test('flow.html: offered only on a quote without a saved client, to people who may edit leads; the lead is linked BEFORE the client is saved', () => {
  const f = r('public/flow.html');
  assert.match(f, /!canEdit \|\| persisted\.client\.name\) return;/);
  assert.match(f, /canEditArea\("leads"\); \}catch\(_\)\{ ok=false; \} if\(!ok\) return;/);
  const save = f.slice(f.indexOf('async function saveClient('), f.indexOf('async function saveDiscovery('));
  const link = save.indexOf('leads.linkQuote('), un = save.indexOf('leads.unlinkQuote('), upd = save.indexOf('quotes.updateMeta(');
  assert.ok(link > 0 && un > link && upd > un, 'link, let the old one go, then save the client');
  assert.match(save, /LEAD_TAKEN/);
});
test('store: only an unlinked lead is ever taken, only the exact pair is ever let go', () => {
  const s = r('public/store-api.js');
  assert.match(s, /update\(\{ quote_id: quoteId \}\)\.eq\("id", id\)\.is\("quote_id", null\)\.select\("id"\)/);
  assert.match(s, /update\(\{ quote_id: null, status: st \}\)\.eq\("id", id\)\.eq\("quote_id", quoteId\)/);
  assert.match(s, /if \(o\.unquoted\) q = q\.is\("quote_id", null\)\.or\("status\.is\.null,status\.neq\.lost"\)/);
});
test('blue dot: new + not opened by this person; opening it, moving it or adding it yourself clears it', () => {
  const ls = new Map(); let uid = 'u1';
  globalThis.localStorage = { getItem: (k) => (ls.has(k) ? ls.get(k) : null), setItem: (k, v) => ls.set(k, String(v)) };
  globalThis.BPStore = { auth: { user: () => ({ id: uid }) } };
  const O = require('../public/lead-opened.js');
  const a = { id: 'a', status: 'new' }, q = { id: 'q', status: 'quoted' };
  assert.equal(O.isNew(a), true); assert.equal(O.isNew(q), false, 'only the New stage');
  assert.equal(O.mark('a'), true); assert.equal(O.mark('a'), false); assert.equal(O.isNew(a), false);
  uid = 'u2'; assert.equal(O.isNew(a), true, 'each person has their own dots');
  assert.equal([...ls.values()].join(), '["a"]', 'ids only, nothing about the client');
  for (let i = 0; i < 1600; i++) O.mark('x' + i); assert.equal(O.list().length, 1500);
  ls.set('helm.leads.opened:u2', 'not json'); assert.doesNotThrow(() => O.isNew(a));
  delete globalThis.localStorage; delete globalThis.BPStore;
  const l = r('public/leads.html');
  assert.match(l, /detailId=id; markOpened\(id\);/); assert.match(l, /act==="client"\)\{ markOpened\(id\);/);
  assert.match(l, /HelmLeadOpened\.mark\(nl\.id\)/); assert.match(l, /aria-label="Not opened yet:"/);
  assert.match(r('public/client.js'), /HelmLeadOpened\.mark\(id\)/);
});
