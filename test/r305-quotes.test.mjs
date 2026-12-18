// R305 quotes team: one printed quotation / invoice for the Quotes list and the quote flow (quote-doc.js), approved extras
// in it, "Tax Invoice" only with a GSTIN, the price shown on Confirm = the price stored, Record payment while online pay is off.
// Runs the real store-api.js (no database, no browser) and the real document builder.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const Q = read('public/quotes.html'), F = read('public/flow.html');
const tests = []; const t = (n, f) => tests.push([n, f]);

const mem = () => { const m = new Map(); return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k), key: () => null, length: 0 }; };
function site() {
  const el = () => ({ style: {}, setAttribute() {}, getAttribute: () => null, appendChild() {}, addEventListener() {}, querySelector: () => null, remove() {}, classList: { add() {}, remove() {}, contains: () => false } });
  const tab = { closed: 0, printed: 0, html: '', opener: 'helm', focus() {}, print() { this.printed++; }, close() { this.closed++; } };
  const toasts = [];
  const win = { SUPABASE_CONFIG: {}, localStorage: mem(), sessionStorage: mem(), navigator: { onLine: true }, console: { log() {}, info() {}, warn() {}, error() {} },
    location: { pathname: '/quotes', search: '', hash: '', origin: 'http://localhost', href: 'http://localhost/quotes', hostname: 'localhost', host: 'localhost', replace() {}, reload() {} },
    document: { readyState: 'complete', addEventListener() {}, removeEventListener() {}, createElement: el, createTextNode: el, head: el(), body: el(), documentElement: el(), querySelector: () => null, querySelectorAll: () => [], getElementById: () => null },
    fetch: async () => { throw new Error('offline'); }, addEventListener() {}, removeEventListener() {}, setTimeout: (f) => { f(); return 0; }, clearTimeout() {}, setInterval: () => 0, clearInterval() {}, open: () => tab, URLSearchParams, URL, Intl };
  win.window = win; win.globalThis = win; vm.createContext(win);
  for (const f of ['event-name.js', 'country-profile.js', 'store-api.js', 'quote-state.js', 'quote-doc.js']) vm.runInContext(read('public/' + f), win, { filename: f });
  win.BPUI = { toast: (m) => toasts.push(m), friendlyError: (e, o) => 'Couldn’t ' + o.action + '. ' + e.message };
  win.HelmPrintDoc = (w, html) => { w.html = html; };
  return { win, S: win.BPStore, D: win.HelmQuoteDoc, tab, toasts };
}
const plain = (h) => h.replace(/<style>[\s\S]*?<\/style>/, '').replace(/<[^>]+>/g, ' ').replace(/&amp;/g, '&').replace(/\s+/g, ' ');
const pricing = (S, x) => { const p = { chairs: 100, chairPrice: 200, guests: 100, platePrice: 800, other: 0, gstPct: 18, placeOfSupply: 'intra', catering: { mode: 'inhouse' }, ...x }; return { ...p, total: S.pricing.quoteTotal(p).total }; };
const quote = (S, x, p) => ({ id: 'q1', code: '12172026-01', title: '', eventType: 'Wedding', status: 'confirmed', approvalStatus: 'approved', client: { name: 'Asha <b>Rao</b>' }, eventDate: '2027-02-18', eventTime: '19:00',
  confirmedAt: '2026-12-17T08:00:00Z', updatedAt: '2026-12-17T08:00:00Z', currentVersion: 1, pricing: pricing(S, p), ...x });
const IN = { name: 'Lotus Events', gst_number: '36ABCDE1234F1Z5', brand: { billing: { country: 'IN', legal_name: 'Lotus Events Pvt Ltd', city: 'Hyderabad', state: 'Telangana' } } };
const NOGST = { ...IN, gst_number: '' };
const EXTRA = [{ title: 'Stage <lights>', status: 'approved', price_delta: 23600 }, { title: 'Not agreed', status: 'requested', price_delta: 5000 }, { title: 'No price', status: 'approved', price_delta: 0 }];

t('quote-5: the paper names the studio, its GSTIN, the tax split, the event and its time - and never "Helm Events"', () => {
  const { S, D } = site(), h = plain(D.build({ quote: quote(S), org: IN, changes: [] }, S));
  for (const x of ['Lotus Events Pvt Ltd', 'Hyderabad', 'GSTIN: 36ABCDE1234F1Z5', 'Tax Invoice', 'CGST (9%) ₹9,000', 'SGST (9%) ₹9,000', 'Grand total ₹1,18,000', 'Rupees One Lakh Eighteen Thousand only', '7:00 PM', 'Wedding for Asha']) assert.ok(h.includes(x), x + ' in ' + h);
  assert.doesNotMatch(h, /Helm Events/); assert.doesNotMatch(h, /Quotation total|Approved extra/);
  assert.doesNotMatch(D.build({ quote: quote(S), org: null, changes: [] }, S), /Helm Events/);
});
t('quote-5: coupon and discount are separate lines; the package is named; an exempt client is told why', () => {
  const { S, D } = site();
  const q = quote(S, { status: 'quote', approvalStatus: 'none' }, { discountPct: 5, couponCode: 'WELCOME10', coupon: { kind: 'percent', value: 10 }, placeOfSupply: 'inter', _packageName: 'Gold menu' });
  const h = plain(D.build({ quote: q, org: IN, changes: [], label: 'Q2' }, S));
  for (const x of ['Event Quotation', 'Quotation Q2', 'Coupon WELCOME10 (10%) − ₹10,000', 'Discount 5% − ₹5,000', 'Taxable value (after discounts) ₹85,000', 'IGST (18%) ₹15,300', 'Catering · Gold menu (100 plates', 'This is a quotation, not a tax invoice.']) assert.ok(h.includes(x), x + ' in ' + h);
  assert.match(plain(D.build({ quote: quote(S, {}, { taxExempt: true }), org: IN, changes: [] }, S)), /Tax-exempt client: no GST charged/);
});
t('money-4 / gap_uae-5: approved extras are their own lines with their tax, and the grand total is the Settlement total', () => {
  const { S, D } = site(), q = quote(S), raw = D.build({ quote: q, org: IN, changes: EXTRA, cfg: { advancePct: 50 } }, S), h = plain(raw);
  for (const x of ['Quotation total ₹1,18,000', 'Approved extra: Stage &lt;lights&gt; (includes GST ₹3,600) ₹23,600', 'Grand total ₹1,41,600', 'Rupees One Lakh Forty One Thousand Six Hundred only', 'Advance 50% (₹70,800)']) assert.ok(h.includes(x), x + ' in ' + h);
  assert.equal(S.invoiceTotal(q, 23600), 141600); assert.doesNotMatch(h, /Not agreed|No price/); assert.doesNotMatch(raw, /<lights>|<b>Rao/);
  assert.match(plain(D.build({ quote: q, org: IN, changes: [{ title: 'Fewer chairs', status: 'approved', price_delta: -1180 }] }, S)), /Fewer chairs \(includes GST − ₹180\) − ₹1,180 Grand total ₹1,16,820/);
  // UAE, with the figures of the finding
  const ae = { name: 'Z', gst_number: '100123456700003', brand: { billing: { country: 'AE', legal_name: 'Z FZ-LLC', city: 'Dubai' } } };
  const u = plain(D.build({ quote: quote(S, {}, { taxCountry: 'AE', taxName: 'VAT', currency: 'AED', gstPct: 5, chairs: 1, chairPrice: 870001, guests: 0, total: 0 }), org: ae, changes: [{ title: 'Extra', status: 'approved', price_delta: 1050.53 }] }, S));
  assert.match(u, /Tax Invoice \/ /); assert.match(u, /includes VAT AED 50\.03\) AED 1,050\.53/); assert.match(u, /Grand total AED 914,551\.53/);
});
t('money-4: "Tax Invoice" in India only with a GSTIN; a stale approval is a quotation, not an invoice', () => {
  const { S, D } = site();
  const h = plain(D.build({ quote: quote(S), org: NOGST, changes: [] }, S)); assert.match(h, / Invoice 12172026-01/); assert.doesNotMatch(h, /Tax Invoice/);
  assert.match(plain(D.build({ quote: quote(S, { consentStale: true }), org: IN, changes: [] }, S)), /Event Quotation/);
});
t('someone who may not see change orders never gets a paper called an invoice', () => {
  const { S, D } = site(), h = plain(D.build({ quote: quote(S), org: IN, changes: null }, S));
  assert.match(h, /Event Quotation/); assert.match(h, /Extras approved after the quotation are not included here/);
});
t('download: reads the saved quote again, prints once; a failed read of the extras prints nothing', async () => {
  const a = site(); let reads = 0; a.S.quotes.get = async () => { reads++; return quote(a.S); };
  a.S.budget.listChanges = async () => EXTRA; a.S.org.current = async () => IN;
  assert.equal(await a.D.download('q1', {}), true); assert.equal(reads, 1); assert.equal(a.tab.printed, 1); assert.equal(a.tab.opener, null); assert.match(a.tab.html, /1,41,600/);
  const b = site(); b.S.quotes.get = async () => quote(b.S); b.S.org.current = async () => IN; b.S.budget.listChanges = async () => { throw new Error('No connection.'); };
  assert.equal(await b.D.download('q1', {}), false); assert.equal(b.tab.html, ''); assert.equal(b.tab.printed, 0); assert.equal(b.tab.closed, 1); assert.match(b.toasts[0], /nothing was downloaded/);
  const c = site(); c.S.quotes.get = async () => quote(c.S, { client: {}, pricing: {} }); c.S.org.current = async () => IN;
  assert.equal(await c.D.download('q1'), false); assert.equal(c.tab.closed, 1); assert.match(c.toasts[0], /empty/);
});
t('quote-4: the flow button prints the saved quotation only, and both pages use the one file', () => {
  for (const s of [Q, F]) { assert.match(s, /<script src="quote-doc\.js\?v=\d+"><\/script>/); assert.doesNotMatch(s, /HelmPrintDoc\(|Generated by Helm Events/); }
  const fn = F.slice(F.indexOf('async function downloadQuotePDF(){'), F.indexOf('async function saveForPdf(){'));
  const run = async (o) => {
    const log = []; const ctx = { window: {}, id: 'q1', ev: { pricing: o.saved }, canEdit: o.canEdit !== false, quoteBlocked: () => false, savedTotal: () => (o.saved && o.saved.total) || 0, committedQuote: () => !!o.committed, clientApproved: () => !!o.committed,
      currentInputs: () => o.live, BPStore: { pricing: { quoteTotal: () => ({ total: o.live.total }) } }, priceDiff: (x) => (o.saved && Math.abs(x - o.saved.total) > 0.5 ? {} : null), quoteEmptyReason: () => '', inr: String,
      BPUI: { toast: (m) => log.push('toast ' + m), confirm: async () => { log.push('ask'); return o.answer; } }, saveForPdf: async () => { log.push('save'); return o.saveOk !== false; }, HelmQuoteDoc: { download: async () => log.push('print') } };
    vm.createContext(ctx); await vm.runInContext('(' + fn.slice(0, fn.lastIndexOf('}') + 1) + ')()', ctx); return log.map((x) => x.split(' ')[0]).join(',');
  };
  const L = (total, other) => ({ chairs: 1, chairPrice: 1, guests: 1, platePrice: 1, other: other || 0, total });
  return (async () => {
    assert.equal(await run({ saved: L(94400), live: L(94400) }), 'print');
    assert.equal(await run({ saved: L(94400), live: L(103840), committed: true }), 'toast,print');           // approved: never a question, the approved numbers
    assert.equal(await run({ saved: L(94400), live: L(103840), answer: false }), 'ask,print');
    assert.equal(await run({ saved: L(94400), live: L(103840), answer: true }), 'ask,save,print');
    assert.equal(await run({ saved: L(94400), live: L(103840), answer: true, saveOk: false }), 'ask,save');
    assert.equal(await run({ saved: L(94400, 10), live: L(94400, 500), answer: false }), 'ask,print');       // same total, other lines
    assert.equal(await run({ saved: null, live: L(94400), answer: false }), 'ask');                          // never saved: nothing to print
    assert.equal(await run({ saved: null, live: L(94400), canEdit: false }), 'toast');
  })();
});
t('quote-4: "Save and download" also works when these numbers are already saved, and never saves them twice', async () => {
  const at = F.indexOf('async function saveForPdf(){'), fn = F.slice(at, F.indexOf('\n  }\n', at) + 4);
  const run = async (sig, save) => { let n = 0; const c = { ev: { pricing: { total: 94400 } }, lastSavedSig: sig, clientReady: () => true, savedTotal: () => c.ev.pricing.total, currentInputs: () => ({ a: 1 }), BPStore: { pricing: { quoteTotal: () => ({ total: 80000 }) } },
    saveQuotation: async () => { n++; await save(c); } }; vm.createContext(c); return [await vm.runInContext('(' + fn + ')()', c), n].join(); };
  assert.equal(await run('[{"a":1},80000]', async () => {}), 'true,0');
  assert.equal(await run(null, async (c) => { c.ev.pricing = { total: 80000 }; }), 'true,1');
  assert.equal(await run(null, async () => {}), 'false,1');                                   // refused: not downloaded
  assert.equal(await run(null, async () => { throw new Error('x'); }), 'false,1');
});
t('quote-1: Confirm prices with the quote\'s own "prices include tax", so shown = stored, both ways', () => {
  const { S } = site(), src = /curTax = (cmKeep \? qT : priced \? .*? : sT);/.exec(Q); assert.ok(src, 'curTax rule');
  for (const was of [false, true]) {
    const prev = pricing(S, { chairs: 0, guests: 100, platePrice: 800, ...(was ? { taxInclusive: true } : {}) });
    const sT = S.tax.resolve({ gstPct: 18, taxInclusive: !was }), qT = S.quoteTax({ pricing: prev });
    const curTax = new Function('cmKeep', 'priced', 'qT', 'sT', 'return ' + src[1])(false, true, qT, sT);
    const { taxInclusive, total, ...raw } = prev, p = { ...raw, currency: 'INR', ...S.tax.snapshot(curTax) }, shown = S.pricing.quoteTotal(p).total;
    const stored = S.pricing.quoteTotal(S.tax.preserveSnapshot(prev, { ...p, total: shown }, { switch: false })).total;
    assert.equal(shown, was ? 80000 : 94400); assert.equal(stored, shown);
    const old = S.pricing.quoteTotal({ ...raw, ...S.tax.snapshot(sT) }).total; assert.notEqual(old, stored, 'the studio setting showed another price than the one stored');
  }
  const save = Q.slice(Q.indexOf('async function savePricing')); const i = save.indexOf('const ft=calcPricing(pricing)'); assert.ok(i > 0 && i < save.indexOf('await BPStore.quotes.confirm('), 'checked before anything is stored');
});
t('money-12: while online payment is off the row says Record payment and opens Settlement', () => {
  assert.match(Q, /const payLive=!!\(window\.SUPABASE_CONFIG&&SUPABASE_CONFIG\.liveChannels&&SUPABASE_CONFIG\.liveChannels\.pay===true\);/);
  assert.match(Q, /\$\{payLive\?"Mark paid":"Record payment"\}<\/button>/);
  assert.match(Q, /if\(payLive\) markPaid\(id, b\); else location\.href="settlement\.html\?quote="\+encodeURIComponent\(id\)\+"#payments";/);
  assert.match(read('public/settlement.html'), /id="payments"/);
});

let fail = 0; for (const [n, f] of tests) { try { await f(); console.log('  ✓ ' + n); } catch (e) { fail++; console.error('  ✗ ' + n + '\n    ' + e.message); } }
console.log(fail ? fail + ' failed' : 'r305-quotes: ' + tests.length + ' passed'); if (fail) process.exit(1);
