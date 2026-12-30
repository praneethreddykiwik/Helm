// r305-money.test.mjs - R305 money fixes on the pages (database side: tests/db/r305-money.sql). Every figure is worked out by hand.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../public/' + p, import.meta.url), 'utf8');
const API = read('store-api.js'), SET = read('settlement.html'), LOG = read('logistics.html'), BUD = read('budget.html'), REP = read('reports.html'), RES = read('resources.html'), CLO = read('closure.html');
const X = require('../public/extras-bill.js')._pure;

// the real settlement.summary with made-up data: o = { total, status, pays, refs, tds, payErr, refErr }
function summary(o) {
  const a = API.indexOf('  const settlement = {'), b = API.indexOf('    // Vendor bills overlay (one rule', a);
  const ctx = { console,
    budget: { summary: async () => ({ revenue: o.total, revenueExTax: o.total, status: o.status || 'confirmed' }) }, bookings: { list: async () => [] }, expenses: { list: async () => [] },
    milestones: { list: async () => o.ms || [], payments: async () => { if (o.payErr) throw o.payErr; return (o.pays || []).map((n) => ({ status: 'paid', amount: n })); } },
    refunds: { list: async () => { if (o.refErr) throw o.refErr; return o.refs || []; } }, moneyLock: { tds: async () => ({ total: o.tds || 0 }) } };
  vm.createContext(ctx); vm.runInContext(API.slice(a, b) + '};\nthis.S = settlement;', ctx);
  return ctx.S.summary('q');
}
const refund = (amount, settles_overpaid, status = 'processed') => ({ kind: 'refund', status, amount, settles_overpaid });

test('balance: plain, part paid, goodwill refund, TDS - as before', async () => {
  assert.equal((await summary({ total: 118000 })).balance, 118000);
  assert.equal((await summary({ total: 118000, pays: [59000] })).balance, 59000);
  let s = await summary({ total: 118000, pays: [118000], refs: [refund(11800)] }); assert.deepEqual([s.balance, s.received, s.refundSettled], [0, 106200, 0]);
  assert.equal((await summary({ total: 118000, pays: [116000], tds: 2000 })).balance, 0);
  assert.equal((await summary({ total: 118000, pays: [130000] })).balance, -12000, 'really overpaid stays overpaid');
  assert.equal((await summary({ total: 118000, pays: [118000], refs: [{ kind: 'recovery', status: 'approved', amount: 5000 }] })).balance, 5000);
});
test('money-0: a refund after a price cut: nothing owed; a later extra is due; old rows without the note too', async () => {
  let s = await summary({ total: 106200, pays: [118000], refs: [refund(11800, 0)] }); assert.deepEqual([s.balance, s.refundSettled, s.received], [0, 11800, 106200]);
  assert.equal((await summary({ total: 118000, pays: [118000], refs: [refund(11800, 11800)] })).balance, 11800);
  assert.equal((await summary({ total: 106200, pays: [118000], refs: [refund(11800, 0, 'approved')] })).balance, -11800, 'approved but not paid out yet: still to give back');
  s = await summary({ total: 106200, pays: [116000], tds: 2000, refs: [refund(11800, 0)] }); assert.deepEqual([s.balance, s.refundSettled], [0, 11800]);
});
test('money-2: a cancelled event owes nothing, only an approved recovery', async () => {
  const s = await summary({ total: 118000, status: 'cancelled', pays: [59000], refs: [refund(59000)] }); assert.deepEqual([s.balance, s.received, s.cancelled], [0, 0, true]);
  assert.equal((await summary({ total: 118000, status: 'cancelled', pays: [59000], refs: [{ kind: 'recovery', status: 'approved', amount: 700 }] })).balance, 700);
  assert.match(SET, /Event cancelled <span class="muted">\(the rest of the bill is not owed\)/);
});
test('reliability-0: a failed read of payments or refunds is an error, a missing refunds table is not', async () => {
  const e = Object.assign(new Error('timeout'), { code: '57014' });
  await assert.rejects(summary({ total: 100, payErr: e })); await assert.rejects(summary({ total: 100, refErr: e }));
  assert.equal((await summary({ total: 100, refErr: Object.assign(new Error('x'), { code: '42P01' }) })).balance, 100);
  assert.match(CLO, /could not check the client's balance just now\. Close anyway\?/);
});
test('uisweep-5 + gap_uae-6: 2 paise digits, the minus before the rupee sign, the studio\'s own tax word', () => {
  const pick = (n) => { const s = API.indexOf('BPStore.' + n + ' = function'), e = API.indexOf('\n  };\n', s); return API.slice(s, e + 5); };
  const ts = API.indexOf('    function money(n, res) {'), te = API.indexOf('\n    }\n', ts);
  const ctx = { BPStore: {} }; vm.createContext(ctx);
  vm.runInContext('function resolve(){return R}; var R={country:"IN",symbol:"\\u20b9",locale:"en-IN",name:"GST",currency:"INR"};' + API.slice(ts, te + 6) + 'BPStore.tax={money:money,resolve:resolve}; BPStore.studioTax=function(){return R}; BPStore.quoteTax=BPStore.studioTax; BPStore.studioCurrency=function(){return R.currency};'
    + pick('studioMoney') + pick('quoteMoney') + pick('moneyIn') + pick('taxWord'), ctx);
  const M = (s) => vm.runInContext(s, ctx);
  assert.equal(M('BPStore.studioMoney(845000.5)'), '₹8,45,000.50'); assert.equal(M('BPStore.studioMoney(-96033.9)'), '− ₹96,033.90');
  assert.equal(M('BPStore.studioMoney(100000)'), '₹1,00,000'); assert.equal(M('BPStore.quoteMoney(845000.5, {})'), '₹8,45,000.50'); assert.equal(M('BPStore.moneyIn(12.5, "INR")'), '₹12.50');
  assert.equal(M('BPStore.taxWord("Quoted (with GST)")'), 'Quoted (with GST)');
  M('R={country:"AE",symbol:"AED ",locale:"en-AE",name:"VAT",currency:"AED"}'); assert.equal(M('BPStore.taxWord("GST you owe. GSTAAD")'), 'VAT you owe. GSTAAD');
  for (const f of ['money-lock-ui.js', 'vendor-bills-ui.js']) assert.match(read(f), /function india\(\)/);
  // the word and country helpers really run in each file (a file without a `global` parameter must not use it: the error was swallowed)
  for (const f of ['money-lock-ui.js', 'vendor-bills-ui.js', 'money-ledger-ui.js', 'money-cash-ui.js', 'money-header-ui.js']) {
    const src = read(f), iife = /^\(function \((global)?\) \{/m.exec(src), one = (n) => (new RegExp('^  function ' + n + '\\(.*$', 'm').exec(src) || [''])[0];
    const c = vm.createContext({}); c.window = { BPStore: { taxWord: () => 'VAT', studioTax: () => ({ country: 'AE' }) } };
    assert.equal(vm.runInContext('(function(' + (iife[1] || '') + '){' + one('TW') + one('india') + ';return TW("GST") + (typeof india === "function" ? india() : "");})(window)', c), 'VAT' + (one('india') ? 'false' : ''), f);
    if (!iife[1]) assert.doesNotMatch(src, /\bglobal\./, f);
  }
  assert.match(read('money-lock-ui.js'), /\(!d\.enabled \|\| !india\(\)\) && !\(d\.rows \|\| \[\]\)\.length/, 'existing TDS rows stay visible');
});
test('gap_ripple-1: a cancelled extra that is still on the bill is shown and warned about', () => {
  const x = { id: 'abcdef12-0000-4000-8000-000000000001', what: 'Plates', decision: 'bill' }, gone = { ...x, cancelled_at: 'x' }, ch = (status) => [{ detail: 'Extra ref ' + X.ref(x), status }];
  assert.equal(X.rows({ items: [x] }, ch('approved'))[0].state, 'billed');
  const r = X.rows({ items: [gone] }, ch('approved')); assert.equal(r[0].state, 'cancelled_billed'); assert.equal(X.open(r).length, 1); assert.match(X.warnText(r), /1 extra was cancelled but is still on the bill - add a change request of minus the amount/);
  assert.equal(X.rows({ items: [gone] }, ch('requested'))[0].state, 'cancelled_billed');
  assert.deepEqual([X.rows({ items: [gone] }, ch('rejected')).length, X.rows({ items: [gone] }, []).length, X.rows({ items: [{ ...x, decision: 'our_cost' }] }, []).length], [0, 0, 0]);
  assert.match(read('event-extras.js'), /extras\.onBill\(env\.q, x\.id\)/);
});
test('money-1 + money-7: the question names what is left and asks how it was paid', () => {
  assert.match(LOG, /A receipt for \$\{inr\(left\)\}\$\{part\?` \(what is left of/); assert.match(LOG, /milestones\.setStatus\(s\.dataset\.mst,s\.value,how\)/);
  assert.match(API, /async setStatus\(id, status, method\) \{\n\s*if \(status === "paid" && mode === "supabase"\) return this\.settle\(id, method\);/);
  assert.match(SET, /<select id="pay_how" aria-label="How the client paid"><option value="">/); assert.doesNotMatch(SET, /"cash", (null|"Settlement payment")/);
  assert.match(SET, /const paySig=id\+"\|"\+amt, payScope/, 'the same amount tried again after a lost answer is never recorded twice, also when another method is picked');
});
test('money-9: the same bill is asked about, a different one is not', () => {
  const V = read('vendor-bills-ui.js'), a = V.indexOf('    function sameBill(bill) {'), b = V.indexOf('\n    }\n', a);
  const f = new Function('known', V.slice(a, b + 6) + 'return sameBill;')([{ id: 1, bill_no: 'F-1', booking_id: 'b1', amount: 20000, status: 'open' }, { id: 2, bill_no: 'F-9', booking_id: 'b1', amount: 5, status: 'void' }, { id: 3, bill_no: null, booking_id: 'b2', amount: 700, bill_date: '2026-12-01', status: 'open' }]);
  assert.equal(f({ bill_no: ' f - 1', booking_id: 'b1', amount: 1 }).id, 1); assert.equal(f({ bill_no: 'F-1', booking_id: 'b2', amount: 1 }), null); assert.equal(f({ bill_no: 'F-9', booking_id: 'b1' }), null);
  assert.equal(f({ bill_no: '', booking_id: 'b2', amount: 700, bill_date: '2026-12-01' }).id, 3); assert.equal(f({ bill_no: '', booking_id: 'b2', amount: 701, bill_date: '2026-12-01' }), null);
});
test('reports: the studio\'s own day, skipped and archived events are said, button names', () => {
  const a = REP.indexOf('  const studioDay='), b = REP.indexOf('  // archived (not deleted)', a);
  const day = (tz) => new Function('BPStore', REP.slice(a, b) + 'return studioDay;')({ studioTimezone: () => tz });
  assert.equal(day('Asia/Kolkata')('2026-11-30T20:15:00Z'), '2026-12-01'); assert.equal(day('America/New_York')('2026-12-01T03:00:00Z'), '2026-11-30'); assert.equal(day('bad/zone')('2026-11-30T20:15:00Z'), '2026-11-30');
  assert.match(REP, /builders\.skipped=Number\(d&&d\.margins&&d\.margins\.skipped\)\|\|0/); assert.match(API, /skipped: pls\.length - mlist\.length/);
  for (const n of ['Leads', 'Events', 'Inventory', 'P&amp;L', 'Settlements']) assert.ok(REP.includes('aria-label="Download CSV: ' + n + '"'), n);
  assert.match(REP, /All events \(not archived\)/); assert.match(API, /async archivedDays\(\)/);
});
test('small ones: Reject asks, plain zero, the first page waits for the currency, advance returned?, invoice before tax', () => {
  assert.match(BUD, /Reject “\$\{b\.dataset\.name\|\|""\}”\? It is locked afterwards\./); assert.doesNotMatch(SET, /greater than "\+BPStore\.studioMoney\(0\)/); assert.equal(SET.split(/(?:greater|more) than zero\./).length, 4);   // R327: payment, the shared amount check (expense) and the refund check
  for (const f of ['shell-b-dash.js', 'shell-b-money.js']) assert.match(read(f), /await S\(\)\.studioTaxReady\(\);[^\n]*\n\s*try \{ CUR = S\(\)\.studioCurrency\(\)/);
  assert.match(RES, /Was the advance returned\?/); assert.match(read('vendor-requests-ui.js'), /var over = exSoFar \+ exTax\(i\) > Number\(r\.agreed_amount/); assert.match(read('vendor-request.js'), /p\.taxable > Number\(ag\) \+ 0\.005/);
  assert.match(read('settlement-polish.css'), /#invBody td\.num\{overflow-wrap:normal;white-space:nowrap\}/); assert.match(read('budget-polish.css'), /minmax\(190px,1fr\)/);
});
