// R305 client team: the client pages (approval, portal, booklet, proposal) and the package review. The database side (ask again after
// the advance, totals with change requests, expired link, package Accept, cancelled event) is proven in tests/db/r305-client.sql.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const plain = (x) => JSON.parse(JSON.stringify(x));
const api = r('public/client-api.js');
const pricing = vm.runInNewContext('(' + api.slice(api.indexOf('const pricing = {') + 16, api.indexOf('\n  };', api.indexOf('const pricing = {')) + 4) + ')', {});
function booklet(extra) {
  const ctx = vm.createContext(Object.assign({ Intl, URLSearchParams, console, BPStore: { pricing } }, extra)); ctx.window = undefined; ctx.globalThis = ctx;
  vm.runInContext(r('public/booklet.js'), ctx); vm.runInContext(r('public/booklet-pkg.js'), ctx); return ctx;
}

test('booklet: the currency decides the grouping when the server sends no locale; a locale still wins; INR as before', () => {
  const B = booklet().HelmBooklet, sp = (s) => s.replace(/\s/g, ' ');
  B.setFormat(undefined, 'AED'); assert.equal(sp(B.money(913501)), 'AED 913,501');
  B.setFormat(undefined, 'USD'); assert.equal(B.money(1026600), '$1,026,600'); assert.equal(B.shortDate('2026-12-16'), 'Dec 16, 2026');
  B.setFormat(undefined, 'INR'); assert.equal(B.money(913501), '₹9,13,501'); assert.equal(B.shortDate('2026-12-16'), '16 Dec 2026');
  assert.deepEqual(plain(B.setFormat('en-IN', 'USD')), { locale: 'en-IN', currency: 'USD' });
  const P = booklet({ HelmBooklet: undefined });
  P.HelmBookletPkg.setFormat(undefined, 'AED'); P.HelmBooklet = undefined; assert.equal(sp(P.HelmBookletPkg.money(913501)), 'AED 913,501');
});
test('booklet: a quote without a stored breakdown still shows Subtotal, CGST and SGST - only when they add up to the total', () => {
  const B = booklet().HelmBooklet, q = { chairs: 100, chairPrice: 126, other: 137400, guests: 300, platePrice: 600, gstPct: 18, total: 389400, cateringMode: 'inhouse' };
  const l = B.quoteLines(q).lines.map((x) => [x.label, x.amount]);
  assert.deepEqual(plain(l.slice(-3)), [['Subtotal', 330000], ['CGST', 29700], ['SGST', 29700]]);
  assert.ok(!B.quoteLines({ ...q, total: 380000 }).lines.some((x) => x.label === 'Subtotal'), 'a coupon the booklet does not know: no guessed lines');
  const own = B.quoteLines({ ...q, cateringMode: 'client', total: 177000 }).lines; assert.ok(own.some((x) => x.label === 'Subtotal' && x.amount === 150000));
  assert.equal(B.quoteLines({ ...q, computed: { subtotal: 5 } }).lines.find((x) => x.label === 'Subtotal').amount, 5, 'a stored breakdown is used as it is');
});
test('approval page: the planned payments show only before the approval and only when no plan is saved', () => {
  const M = require('../public/approve-plan.js').model;
  const row = (label, amount, on) => ({ label, amount, due_date: '2027-01-10', state: 'due', paid: 0, remaining: amount, on_approval: on });
  const planned = [row('Advance (30%)', 300, true), row('Balance (70%)', 700, false)], s = { total: 1000, paid: 0, today: '2026-12-16', rows: [], planned };
  const m = M(s, false); assert.deepEqual(m.rows.map((x) => [x.name, x.amount, x.when]), [['Advance', 300, 'approval'], ['Balance', 700, 'date']]);
  assert.equal(M(s, true).rows.length, 0); assert.equal(M({ ...s, rows: [row('Own plan', 1000, false)] }, false).rows[0].name, 'Own plan');
  assert.equal(M({ ...s, planned: null }, false).rows.length, 0);
});
test('package review: the toast says the total that was saved', () => {
  const ctx = vm.createContext({ Intl, URLSearchParams }); ctx.globalThis = ctx; vm.runInContext(r('public/pkg-review.js'), ctx);
  assert.match(ctx.HelmPkgReview.reviewOutcome({ ok: true, status: 'accepted', total: 250000 }, 'accept', 'INR').msg, /^Package accepted — updated quote created: ₹2,50,000\./);
  assert.match(ctx.HelmPkgReview.reviewOutcome({ ok: true, status: 'accepted' }, 'accept').msg, /^Package accepted — updated quote created\./);
});
test('share dialog: the approval step comes back when the price changed after the approval; a mobile number is needed', () => {
  const ctx = vm.createContext({ Intl, URLSearchParams }); ctx.globalThis = ctx;
  try { vm.runInContext(r('public/booklet-share.js'), ctx); } catch (e) { /* DOM wiring at the end */ }
  const D = ctx.HelmBookletShare && ctx.HelmBookletShare.approvalDone; assert.ok(D);
  assert.equal(D({ approvalStatus: 'paid' }), true); assert.equal(D({ approvalStatus: 'paid', consentStale: true }), false);
  assert.equal(D({ approvalStatus: 'paid', consentStale: true, status: 'cancelled' }), true); assert.equal(D({ approvalStatus: 'paid', consentStale: true, lifecycleStage: 'closed' }), true);
  assert.match(r('public/booklet-share.js'), /< 8 && !\(trial && String\(c\.email/, 'a free trial sends no code: an e-mail address is enough');
  assert.match(r('public/booklet-share.js'), /Add the client's mobile number first - the approval code needs it\./);
});
test('pages: no SMS button on the live site while SMS is off; the portal asks again; proposal catering lines; closed packages', () => {
  const a = r('public/approve.html');
  assert.match(a, /const smsOff=AP_PROD && !\(window\.SUPABASE_CONFIG && SUPABASE_CONFIG\.liveChannels && SUPABASE_CONFIG\.liveChannels\.sms===true\);/);
  assert.match(r('public/portal.html'), /\|\|d\.reapproval_required===true\)\{ const c=\$\("#approveCta"\)/);
  assert.match(r('public/proposal-view.html'), /if\(cat\.mode==="client"\)\s+rows\.push\(\["Catering", "Client-provided"\]\)/);
  assert.doesNotMatch(r('public/booklet-pkg.js'), /this close to the event/);
});
