// R305 team stock: stock rows, the moved event date (shifts, invitation, vendors), the invitation's venue, changed-since lines on vendor requests
import { test } from 'node:test'; import assert from 'node:assert/strict'; import vm from 'node:vm'; import { readFileSync } from 'node:fs'; import { createRequire } from 'node:module';
const r = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8'), J = (x) => JSON.parse(JSON.stringify(x));
const SF = createRequire(import.meta.url)('../public/stock-flow.js');
const INV = r('public/inventory.html'), TD = r('public/teardown.html'), RES = r('public/resources.html'), WORK = r('public/work.html'), IS = r('public/invite-studio.html');
const cut = (s, a, b) => { const i = s.indexOf(a), j = s.indexOf(b, i + a.length); assert.ok(i >= 0 && j > i, a); return s.slice(i, j); };

test('a crew line nobody finished is still Given out; one the office finished is not', () => {
  const stuck = { item_id: 'i', qty_out: 20, qty_in: 12, status: 'partial', confirmed_by: null, written_off: 0, qty_damaged: 0, qty_used: 0 };
  assert.deepEqual(J(SF.coParts(stuck)), { out: 8, back: 12, missing: 0, damaged: 0, used: 0, cancelled: false });
  assert.equal(SF.coState({ ...stuck, confirmed_by: 'u' }), 'missing'); assert.equal(SF.coState({ ...stuck, written_off: 8 }), 'missing');
  assert.equal(SF.coState({ ...stuck, qty_in: 20, status: 'returned' }), 'back');
  for (const c of [stuck, { ...stuck, status: 'out' }, { ...stuck, confirmed_by: 'u', written_off: 8 }]) { const p = SF.coParts(c); assert.equal(p.out + p.back + p.missing + p.damaged + p.used, 20); }
});
test('give out: the rest of a reservation can go out after the first part is back', () => {
  const giveLeft = new Function(cut(INV, 'function giveLeft(r){', 'function giveHtml') + ';return giveLeft')();
  const row = (res, cos) => giveLeft(SF.eventItems({ reservations: res, checkouts: cos })[0]);
  const R = (status) => [{ id: 'r', item_id: 'i', qty: 100, status }], C = (o) => ({ id: 'c', item_id: 'i', qty_out: 20, qty_in: 20, status: 'returned', ...o });
  assert.equal(row(R('reserved'), [C()]), 80); assert.equal(row(R('reserved'), [C({ qty_in: 0, status: 'out' })]), 80); assert.equal(row(R('returned'), [C()]), 0); assert.equal(row(R('reserved'), []), 100);
  assert.match(INV, /r\.state==="reserved"\|\|\(r\.state!=="out"&&!r\.alloc\)/);   // the part still held can be released here too
});
test('teardown: opening the page never passes "today"; the button asks first', () => {
  const load = cut(TD, 'async function renderInventory(){', 'const [res, items, cos]'); assert.match(load, /releaseUnused\(id, false\)/); assert.doesNotMatch(load, /releaseUnused\(id, true\)/);
  const b = cut(TD, '$("#relUnused").addEventListener', 'await re(); }'); assert.ok(b.indexOf('BPUI.confirm(') > 0 && b.indexOf('BPUI.confirm(') < b.indexOf('releaseUnused(id, true)'));
});

// the promised-stock question and the in-use words, run from the page's own source
const okToGive = (o) => { const said = []; const env = { SF, quoteId: o.quoteId || null, allItems: [{ id: 'm', name: 'Mics', total_qty: 100 }], quotesById: { W: { title: 'Wedding' } }, num: String, optName: (x) => x,
  BPUI: { confirm: async (t) => { said.push(t); return o.yes === true; } }, BPStore: { todayLocal: () => '2026-12-16', quotes: { get: async () => null }, inventory: { reservations: async () => { if (o.boom) throw new Error('x'); return o.res; }, checkouts: { list: async () => o.cos || [] },
    _quoteMeta: async () => ({ W: { date: '2026-12-16', active: o.active !== false }, L: { date: '2026-12-26', active: true }, S: { date: '2026-12-15', from: '2026-12-14', to: '2026-12-18', active: true } }) } } };
  const k = Object.keys(env); return { said, run: (n) => new Function(...k, cut(INV, 'async function okToGive(lines){', '  async function giveLines') + ';return okToGive')(...k.map((x) => env[x]))([{ itemId: 'm', qty: n }]) }; };
const res = (q, n) => [{ item_id: 'm', quote_id: q, qty: n, status: 'reserved' }];
test('promised to an event today: asked before giving out; enough left, other days or a failed read = not asked', async () => {
  let w = okToGive({ res: res('W', 100) }); assert.equal(await w.run(100), false); assert.match(w.said[0], /100 Mics for Wedding/);
  w = okToGive({ res: res('W', 100), yes: true }); assert.equal(await w.run(5), true); assert.equal(w.said.length, 1);
  w = okToGive({ res: res('W', 100), quoteId: 'L' }); await w.run(100); assert.equal(w.said.length, 1);
  w = okToGive({ res: res('S', 60) }); await w.run(50); assert.equal(w.said.length, 1, 'stock dates around today count');
  for (const o of [{ res: res('W', 40) }, { res: res('L', 100) }, { res: res('W', 100), active: false }, { res: res('W', 100), quoteId: 'W' }, { boom: 1 },
    { res: res('W', 40), cos: [{ item_id: 'm', quote_id: 'W', qty_out: 40, qty_in: 0, status: 'out' }] }]) { w = okToGive(o); assert.equal(await w.run(60), true); assert.equal(w.said.length, 0, JSON.stringify(o)); }
});
test('item edit: an untouched quantity is never sent, a changed one is checked against the stored number', () => {
  const s = cut(INV, 'async function saveItemOnce(){', 'function openLogin'); assert.match(s, /Number\(editingItem\.total_qty\|\|0\)===rec\.total_qty\) delete rec\.total_qty;/);
  assert.ok(s.indexOf('The quantity changed to') < s.indexOf('BPStore.inventory.updateItem(editingId,rec)'));
  assert.match(INV, /\$\{await inUseText\(id\)\}/); assert.equal((INV.match(/const byId=Object\.fromEntries\(allItems\.concat\(items\)/g) || []).length, 2);
});
test('crew link asks for the total back so far', () => { assert.match(WORK, /are back in total\? \(\$\{had\} already counted, \$\{max\} went out\)/); assert.match(WORK, /r\.value<had/); });
test('resource plan: the vendor request is cancelled before the booking is cancelled or removed', () => {
  assert.equal((RES.match(/await cancelWithVendor\(/g) || []).length, 2);
  const d = cut(RES, 'B.querySelectorAll("[data-bkdel]")', 'Vendor removed'); assert.ok(d.indexOf('cancelWithVendor') < d.indexOf('BPStore.bookings.remove('));
});
const cwv = (o) => { const calls = []; const k = ['reqFor', 'canVend', 'BPStore', 'BPUI'], v = [() => o.rq, o.canVend !== false, { vendorRequests: { cancel: async (...a) => { calls.push(a); if (o.err) throw new Error(o.err); } } }, { prompt: async () => o.why, confirm: async () => o.yes, toast: () => {} }];
  return { calls, run: () => new Function(...k, cut(RES, 'async function cancelWithVendor(b){', '  // R261: where the vendor is') + ';return cancelWithVendor')(...v)({ id: 'b' }) }; };
test('resource plan: no request = nothing asked; "keep" stops; an invoice already sent stops with plain words', async () => {
  const rq = { id: 'q', status: 'accepted', vendor_name: 'Tent Co' };
  let w = cwv({ rq: null }); assert.equal(await w.run(), true); w = cwv({ rq: { ...rq, status: 'rejected' } }); assert.equal(await w.run(), true);
  w = cwv({ rq, why: null }); assert.equal(await w.run(), false); assert.equal(w.calls.length, 0);
  w = cwv({ rq, why: ' Rain ' }); assert.equal(await w.run(), true); assert.deepEqual(w.calls, [['q', 'Rain']]);
  w = cwv({ rq, why: 'Rain', err: 'this vendor has already invoiced - settle or reject the invoice first' }); await assert.rejects(w.run, /^Error: This vendor has already sent an invoice\./);
  w = cwv({ rq, canVend: false, yes: false }); assert.equal(await w.run(), false); assert.equal(w.calls.length, 0);
});

// ---- the event date moved
const W = {}; vm.runInNewContext(r('public/studio-time.js'), { window: W, Intl, Date, Math, isNaN, isFinite, Array, String, Number, Object, Promise });
vm.runInNewContext(r('public/event-date-move.js'), { window: W, Intl, Date, Math, isNaN, isFinite, Array, String, Number, Object, Promise, encodeURIComponent }); const M = W.HelmDateMove;
const SHIFTS = [{ id: 's1', title: 'Waiter', date: '2026-12-20', status: 'open', claims: [] }, { id: 's2', title: 'Set-up', date: '2026-12-19', status: 'filled', claims: [{ status: 'approved' }] }, { id: 's3', title: 'Old', date: '2026-12-20', status: 'cancelled' }];
const world = (o) => { const said = [], calls = [], opened = []; let n = 0; W.open = (u) => opened.push(u);
  W.BPStore = { todayLocal: () => '2026-12-16', studioTimezone: () => 'Asia/Kolkata', auth: { canAssignTasks: async () => false, canEditArea: async () => o.edit !== false },
    ops: { shifts: { forEvent: async () => (o.shifts ? { can_edit: o.edit !== false, shifts: o.shifts } : null), move: async (...a) => { calls.push(['shift', ...a]); return o.old ? null : { ok: true }; } } },
    sites: { forQuote: async () => { n++; return o.site ? (n > 1 && o.site2 ? o.site2 : o.site) : null; }, save: async (...a) => { calls.push(['site', ...J(a)]); } }, vendorRequests: { list: async () => { if (o.noVend) throw new Error('not authorized'); return o.vend || []; } } };
  W.BPUI = { confirm: async (m) => { said.push(m); return o.yes !== false; }, toast: (m, x) => said.push(x.type + ':' + m) }; return { said, calls, opened }; };
const move = (to = '2026-12-30') => M.ask({ quoteId: 'q', from: '2026-12-20', to });
test('shifts: open and full ones move by the same days after asking; No, no right or an old database = nothing moves', async () => {
  let w = world({ shifts: SHIFTS }); let x = await move(); assert.deepEqual(w.calls, [['shift', 's1', '2026-12-20', '2026-12-30'], ['shift', 's2', '2026-12-19', '2026-12-29']]); assert.equal(x.shifts.moved, 2); assert.match(w.said[0], /2 posted shifts.*1 person has already taken/s);
  w = world({ shifts: SHIFTS, yes: false }); await move(); assert.equal(w.calls.length, 0);
  w = world({ shifts: SHIFTS, edit: false }); await move(); assert.equal(w.said.length, 0);
  w = world({ shifts: SHIFTS, old: 1 }); x = await move(); assert.equal(x.shifts.failed, 2); assert.match(w.said.at(-1), /^err:Moved 0 of 2/);
  const p = M.planShifts([{ id: 'a', date: '2026-12-19', status: 'open' }, { id: 'b', date: '2026-12-10', status: 'open' }], '2026-12-20', '2026-12-16', '2026-12-16'); assert.equal(p.rows.length, 0); assert.equal(p.past, 1);
});
test('invitation: only a published one on the old date, asked first, only the date changes, read again before saving', async () => {
  const site = { id: 'i', status: 'published', data: { date: '2026-12-20', venue: 'Grand Hall' }, private_data: { hostPhone: '98' } };
  let w = world({ site }); let x = await move(); assert.deepEqual(w.calls, [['site', 'i', { data: { date: '2026-12-30', venue: 'Grand Hall', hostPhone: '98' } }]]); assert.equal(x.invite.changed, true);
  for (const o of [{ site, yes: false }, { site, edit: false }, { site, site2: { ...site, data: { date: '2026-12-25' } } }, { site: { ...site, data: { ...site.data, rsvpBy: '2026-12-31' } } }]) { w = world(o); await move(); assert.equal(w.calls.length, 0); assert.ok(w.said.length > 0); }
  for (const s of [{ ...site, status: 'draft' }, { ...site, data: { date: '2026-11-01' } }]) { w = world({ site: s }); await move(); assert.equal(w.said.length, 0); }
});
test('vendors: only named, never changed; nearer to the old date only; no right = silent', async () => {
  const v = (o) => ({ vendor_name: 'Tent Co', what: 'Tent', status: 'accepted', when_at: '2026-12-19T04:00:00Z', ...o });
  let w = world({ vend: [v(), v({ vendor_name: 'New', when_at: '2026-12-29T04:00:00Z' }), v({ vendor_name: 'Off', status: 'cancelled' })] }); let x = await move(); assert.equal(x.vendors.vendors, 1); assert.match(w.said[0], /Tent Co - Tent \(accepted\)/); assert.doesNotMatch(w.said[0], /New|Off/); assert.equal(w.calls.length, 0); assert.deepEqual(w.opened, ['vendors.html?tab=requests&quote=q']);
  w = world({ noVend: 1 }); await move(); assert.equal(w.said.length, 0);
});

// ---- the invitation's venue
const G = {}; vm.runInNewContext(r('public/flow-after.js'), { window: G, module: undefined }); const A = G.HelmFlowAfter;
test('quote step 12: another venue or address is offered; same words, no plan, or a place left out = not', () => {
  const ev = { eventDate: '2026-12-20', client: { venue: 'Grand Hall', address: '1 MG Road' } }, f = { date: '2026-12-20', venue: 'Grand Hall', address: '1 MG Road' };
  assert.equal(A.whenOff(ev, f, {}, {}), null); assert.equal(A.whenOff(ev, { ...f, venue: 'grand  hall.' }, {}, {}), null); assert.equal(A.whenOff(ev, { ...f, venue: '', address: '' }, {}, { venue_name: 'Sea Palace' }), null);
  assert.deepEqual(J(A.whenOff(ev, f, {}, { venue_name: 'Sea Palace', venue_address: '9 Beach Road' })), { venue: 'Sea Palace', address: '9 Beach Road', mapUrl: '' });
  assert.deepEqual(J(A.whenOff(ev, f, {}, { venue_name: 'Grand Hall', venue_address: '9 Beach Road' })), { address: '9 Beach Road' });
  assert.deepEqual(J(A.whenOff({ ...ev, eventDate: '2026-12-21' }, f, {})), { date: '2026-12-21' });
});
test('a new venue never keeps the old map link; a normal save keeps it', () => {
  const site = { data: { mapUrl: 'https://maps/old', photos: [1] } }; assert.equal(A.merge(site, { names: 'A' }).data.mapUrl, 'https://maps/old');
  const d = A.merge(site, { names: 'A', venue: 'Sea Palace', mapReset: true }).data; assert.equal(d.mapUrl, ''); assert.deepEqual(J(d.photos), [1]);
  assert.equal(A.merge({ data: { venue: 'Grand Hall', mapUrl: 'https://maps/old' } }, { venue: 'Grand Hall', mapReset: true }).data.mapUrl, 'https://maps/old', 'the old venue typed back keeps its map');
  assert.match(r('public/flow-after.js'), /addEventListener\("helm:invite-date"/); assert.match(r('public/event-date-move.js'), /dispatchEvent\(new CustomEvent\("helm:invite-date"/);   // an open form can not save the old date again
  const u = cut(IS, 'function useEventWhen(){', 'function gather(){'); assert.match(u, /pOff\.venue\)\{ \$\("#f_venue"\)\.value=e\.venue; \$\("#f_address"\)\.value=e\.address; \$\("#f_mapUrl"\)\.value=/);
});

// ---- vendor requests: the event changed since they were asked
const D = {}; vm.runInNewContext(r('public/vendor-requests-ui.js'), { window: Object.assign(D, { location: { search: '', href: 'http://x/' }, document: { readyState: 'loading', addEventListener() {}, getElementById: () => null } }), URLSearchParams, Intl, Date });
test('vendor request card: another date, venue or head count is said; set-up days and the same venue are not', () => {
  const drift = (q, ev) => J(D.HelmVendorRequests.drift({ status: 'accepted', what: 'Food for guests', qty: 200, when_at: '2026-12-20T04:00:00Z', where_text: 'Grand Hall, 1 MG Road', ...q }, { date: '2026-12-20', venue: 'Grand Hall', guests: 200, ...ev }, 'Asia/Kolkata')).map((x) => x.k);
  assert.deepEqual(drift({}, {}), []); assert.deepEqual(drift({ when_at: '2026-12-18T04:00:00Z' }, {}), []); assert.deepEqual(drift({}, { date: '2026-12-30', venue: 'Sea Palace', guests: 320 }), ['date', 'venue', 'guests']);
  assert.deepEqual(drift({ what: 'Tent', qty: 2 }, { guests: 320 }), []); assert.deepEqual(drift({ status: 'cancelled' }, { venue: 'Sea Palace' }), []); assert.deepEqual(drift({}, { date: '2026-12-18', end: '2026-12-21' }), []);
  const ui = r('public/vendor-requests-ui.js'); assert.match(ui, /was not told automatically - call or message them/); assert.match(r('public/event.html'), /Tell the vendors/);
});
