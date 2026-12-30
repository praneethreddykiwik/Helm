// R305 (16 Dec 2026 review, team flow): the quote flow keeps what is on the quote, never overwrites a teammate, says what it does.
// Runs the shipping code cut out of public/flow.html and public/store-api.js. No network, made-up data.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const F = read('public/flow.html'), S = read('public/store-api.js');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok - ' + name); };
const cut = (src, from, to) => { const a = src.indexOf(from), b = src.indexOf(to, a + from.length); assert.ok(a >= 0 && b > a, from); return src.slice(a, b); };

// ---- the pricing pieces of the page with the real engine and the real tax rules
const block = (start) => { const i = S.indexOf(start), o = S.indexOf('{', i); assert.ok(i > 0, start); let d = 0, j = o;
  for (; j < S.length; j++) { if (S[j] === '{') d++; else if (S[j] === '}' && --d === 0) { j++; break; } } return S.slice(o, j); };
const canon = new Function('a', block('_canon(a)').slice(1, -1)), qtb = new Function('p', block('quoteTotal(p)').slice(1, -1));
const quoteTotal = (p) => qtb.call({ _canon: canon }, p);
const ti = S.indexOf('BPStore.tax = (function () {'), tax = new Function('BPStore', S.slice(ti, S.indexOf('})();', ti) + 5) + '; return BPStore.tax;')({ countries: () => [] });
function page({ pricing, rates, appliedPkg = null, taxSwitched = false, quoteKeep = false }) {
  const taxSrc = cut(F, 'const quotePriced=', '\n  // R305: one chair / plate rate'), caterSrc = cut(F, 'function keptCatering(', '  function currentInputs(){'), repSrc = cut(F, 'const nOrNull=v=>', '  const dismissKey=');
  return new Function('BPStore', 'ev', 'rates', 'appliedPkg', 'taxSwitched', 'quoteKeep', 'window', `const exemptOn=()=>false, quoteBlocked=()=>false, failed={}, layoutItems=[];
    ${taxSrc}\n${caterSrc}\n${repSrc}\nreturn { fTax, keptCatering, clientCaters, repriceDiff };`)(
    { tax, quoteTaxCfg: () => ({ taxCountry: 'IN' }), pricing: { quoteTotal, fromItems: () => ({ objectsCost: 0 }) }, todayLocal: () => '2026-12-16' },
    { status: 'quote', eventDate: '2027-02-18', client: {}, pricing }, rates, appliedPkg, taxSwitched, quoteKeep, {});
}
const base = { chairs: 100, chairPrice: 200, guests: 100, platePrice: 500, other: 10000, gstPct: 18, total: 94400 }, studio = { chairPrice: 200, platePrice: 500, gstPct: 18, serviceChargePct: 0, layoutBase: 0 };

await t('quote-2: a priced quote keeps its own "prices include tax"; only re-pricing offers the studio one', () => {
  const p = page({ pricing: base, rates: { ...studio, taxInclusive: true } });
  assert.equal(p.fTax().inclusive, false);
  const d = p.repriceDiff(); assert.deepEqual([d.oldTotal, d.newTotal, d.next.taxInclusive], [94400, 80000, true]);
  // still offered after a save at today's other rates (the snapshot does not hold the tax mode)
  const snap = { chairPrice: 200, platePrice: 500, gstPct: 18, serviceChargePct: 0, layoutBase: 0, assets: '[]', pkg: null, pkgPrice: null };
  assert.equal(page({ pricing: { ...base, _ratesAt: snap }, rates: { ...studio, taxInclusive: true } }).repriceDiff().next.taxInclusive, true);
  assert.equal(page({ pricing: { ...base, _ratesAt: snap }, rates: studio }).repriceDiff(), null);
  assert.equal(page({ pricing: base, rates: { ...studio, taxInclusive: true }, taxSwitched: true }).fTax().inclusive, true);
  assert.equal(page({ pricing: {}, rates: { ...studio, taxInclusive: true } }).fTax().inclusive, true, 'a new quote follows the studio');
  assert.match(F, /if\(d\.next\.taxInclusive!=null\) taxSwitched=true;/);
  assert.doesNotMatch(F, /if\(priceDiff\(BPStore\.pricing\.quoteTotal\(currentInputs\(\)\)\.total\)\) return;/);
});
await t('quote-3: client-provided catering and the extra charge stay on the quote', () => {
  const own = page({ pricing: { ...base, catering: { mode: 'client', vendor: 'V', gstPct: 5 } }, rates: studio });
  assert.deepEqual(own.keptCatering(18), { mode: 'client', vendor: 'V', gstPct: 18 }); assert.equal(own.clientCaters(), true);
  assert.equal(quoteTotal({ ...base, catering: own.keptCatering(18) }).total, 35400);
  const ext = page({ pricing: { ...base, catering: { mode: 'inhouse', amount: 60000 } }, rates: studio });
  assert.equal(quoteTotal({ ...base, catering: ext.keptCatering(18) }).total, 165200);
  assert.deepEqual(page({ pricing: base, rates: studio }).keptCatering(18), { mode: 'inhouse', gstPct: 18 });
  assert.match(F, /catering:keptCatering\(gstPct\),/);
});
await t('quote-6: no re-price offer across currencies', () => {
  const r = { ...studio, taxCountry: 'AE', chairPrice: 20, platePrice: 50, gstPct: 5 };
  assert.equal(page({ pricing: base, rates: r, quoteKeep: true }).repriceDiff(), null);
  assert.equal(page({ pricing: base, rates: { ...studio, chairPrice: 250 } }).repriceDiff().newTotal, 100300);
});
await t('quote-9 / 10 / 11: service charge line, unit rates with paise, no unknown coupon', () => {
  assert.match(cut(F, 'function renderPrice(){', '/* ---------- save helpers'), /t\.serviceCharge>0\) rows\+=/);
  const u = new Function('fTax', 'inr', 'BPStore', cut(F, 'const inrU=', '\n') + ' return inrU;');
  const inr = (x) => '₹' + Math.round(x).toLocaleString('en-IN');
  const IN = u(() => ({ country: 'IN' }), inr, { tax }); assert.equal(IN(449.5), '₹449.50'); assert.equal(IN(1500), '₹1,500');
  const ae = tax.resolve({ taxCountry: 'AE' }); assert.equal(u(() => ae, (x) => tax.money(Math.round(x), ae), { tax })(55.25), 'AED 55.25');
  assert.match(F, /couponsLoaded && !couponsFailed && !appliedCoupon\)\{/);
});
await t('gap_uae-8: the budget speaks the currency of the quote', () => {
  const V = createRequire(import.meta.url)('../public/flow-validate.js');
  assert.equal(V.fmt(1000000), '10,00,000'); assert.equal(V.words(1000000), '10 lakh'); assert.match(V.budgetWarning(900, 10), /lakh or crore/);
  V.setCurrency('AED', 'AED ', 'en-AE');
  assert.equal(V.cash(1000000), 'AED 1,000,000'); assert.equal(V.words(1000000), ''); assert.doesNotMatch(V.budgetWarning(900, 10), /lakh|₹/);
  for (const [x, v] of [['$20,000', 20000], ['AED 20000', 20000], ['US$ 1.5k', 1500], ['500 Dhs', 500]]) assert.equal(V.budget(x).value, v, x);
  V.setCurrency('INR'); assert.equal(V.budget('₹ 2 crore').value, 2e7); assert.equal(V.budgetExample(), 'e.g. 5,00,000 or 2 crore');
});
await t('gap_uae-9: the state list is filled after the rates (the country is known then)', () => {
  const l = cut(F, 'async function loadAll(){', 'mountDishEditor();');
  assert.ok(l.indexOf('fillClientStates(cl)') > l.indexOf('await runSection("rates")')); assert.equal(l.split('fillClientStates(').length, 2);
});
await t('gap_content-2: only what was changed here is written; a real clash is refused, nothing lost', async () => {
  const src = cut(F, 'const DISC_COL=', '  async function saveClient(quiet){') + cut(F, 'async function saveDiscovery(quiet){', '  async function saveVenue');
  const els = { '#d_date': '', '#d_mode': '', '#d_att': '', '#d_notes': 'First' }; for (const k in els) els[k] = { value: els[k] };
  let row = { notes: 'First', location: 'Cafe', budget_max: 5 }, fail = false;
  const env = { $: (s) => els[s], FV: { clean: (v) => String(v || '').trim() }, BPStore: { discovery: { get: async () => { if (fail) throw new Error('net'); return row; }, save: async (_i, r) => { row = { ...r }; } } } };
  const api = new Function('$', 'FV', 'BPStore', `let discRow={notes:"First",location:"Cafe",budget_max:5}; const id="q", failed={}, persisted={}, saved=()=>{}, secSnap=()=>({}), check=()=>({}), firstErr=()=>null, blockedError=(x)=>new Error(x);
    ${cut(F, 'function discFields(d){', '  const DISC_COL=')} ${src} return { saveDiscovery, discBase };`)(env.$, env.FV, env.BPStore);
  row = { notes: 'LONG NEWER', attendees: 'Meera', location: 'Cafe', budget_max: 9 };
  els['#d_mode'].value = 'call'; await api.saveDiscovery();
  assert.deepEqual([row.notes, row.attendees, row.mode, row.location, row.budget_max], ['LONG NEWER', 'Meera', 'call', 'Cafe', 9]);
  assert.equal(els['#d_notes'].value, 'LONG NEWER', 'the form shows the newer notes');
  els['#d_notes'].value = ''; await api.saveDiscovery(); assert.equal(row.notes, null, 'clearing on purpose still works');
  row = { ...row, notes: 'theirs' }; els['#d_notes'].value = 'mine';
  const r = await api.saveDiscovery(); assert.match(r.invalid, /someone else changed “Notes”/); assert.equal(row.notes, 'theirs');
  fail = true; await assert.rejects(() => api.saveDiscovery(), /net/);
});
await t('gap_content-8: a failed read never empties colours and pictures; five fields need no read', async () => {
  const src = 'async save(quoteId, p) ' + block('async save(quoteId, p) {\n      // Preserve any field');
  const sent = []; const mk = (get) => new Function('mode', 'rpc', `return { ${src} };`)('supabase', async (f, a) => { sent.push(a); return 1; }) && Object.assign(new Function('mode', 'rpc', `return { ${src} };`)('supabase', async (f, a) => { sent.push(a); return 1; }), { get });
  await assert.rejects(() => mk(async () => { throw new Error('net'); }).save('q', { concept: 'a', theme: 'b', scope: [] }), /net/); assert.equal(sent.length, 0);
  await mk(async () => ({ palette: ['#7c5cff'], images: ['u'] })).save('q', { concept: 'a', theme: 'b', scope: [] }); assert.deepEqual([sent[0].p_palette, sent[0].p_images], [['#7c5cff'], ['u']]);
  await mk(async () => null).save('q', { concept: 'a', theme: null, scope: [] }); assert.deepEqual(sent[1].p_palette, []);
  await mk(async () => { throw new Error('not asked'); }).save('q', { concept: null, theme: null, scope: [], palette: [], images: [] }); assert.equal(sent.length, 3);
});
await t('gap_races-2: the lock token only follows this tab\'s own change; Save asks the server first', async () => {
  const relock = (rev, own, state) => { const ev = { updatedAt: 'old' };
    return new Function('BPStore', 'ev', 'id', cut(F, 'async function relock(state, own){', '  // Explicit "Save quotation"') + ' return relock;')({ quotes: { get: async () => ({ updatedAt: 'new', status: 'confirmed' }), revMoved: () => rev } }, ev, 'q')(state, own).then(() => ev); };
  assert.equal((await relock(1, 1)).updatedAt, 'new'); assert.equal((await relock(2, 1)).updatedAt, 'old'); assert.equal((await relock(0)).updatedAt, 'new'); assert.equal((await relock(1)).updatedAt, 'old');
  assert.equal((await relock(null)).updatedAt, 'new', 'an older database: as before'); assert.equal((await relock(2, undefined, true)).status, 'confirmed');
  assert.equal((await relock(1, undefined, true)).updatedAt, 'new', 'the first payment confirms the booking: our own change');
  // a later payment does not move the counter: a move of 1 is a teammate's
  const later = { updatedAt: 'old', status: 'confirmed' };
  await new Function('BPStore', 'ev', 'id', cut(F, 'async function relock(state, own){', '  // Explicit "Save quotation"') + ' return relock;')({ quotes: { get: async () => ({ updatedAt: 'new', status: 'confirmed' }), revMoved: () => 1 } }, later, 'q')(true);
  assert.equal(later.updatedAt, 'old');
  const sv = cut(F, 'async function saveQuotation(){', '/* ---------- live history'); assert.ok(sv.indexOf('await AS.flush()') > 0 && sv.indexOf('await AS.flush()') < sv.indexOf('quotes.changedSince(id'), 'own saves land first'); assert.ok(sv.indexOf('quotes.changedSince(id, ev.updatedAt)') > 0 && sv.indexOf('quotes.changedSince(id') < sv.indexOf('quotationVersions.save(id, pricing)'));
  const ch = (row, rev) => new Function('supa', 'metaRevFor', 'sameStamp', `return { ${'async changedSince(quoteId, stamp) ' + block('async changedSince(quoteId, stamp)')} };`)({ from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: row }) }) }) }) }, () => rev, (a, b) => a === b).changedSince('q', 's');
  assert.equal(await ch({ meta_rev: 4 }, 4), false); assert.equal(await ch({ meta_rev: 5 }, 4), true); assert.equal(await ch({ updated_at: 'x' }, null), true); assert.equal(await ch({ updated_at: 's' }, null), false);
});
await t('websec-2: unsaved quote typing goes at log out and is never given to another person', () => {
  const mk = (o) => { const k = () => Object.keys(o); return { get length() { return k().length; }, key: (i) => k()[i], removeItem: (x) => { delete o[x]; } }; };
  const ss = { 'helm_flow_draft_1': 'a', 'helm_flow_other:1': 'b', helm_ss_hs: 'c', keep: 'd' };
  const clear = new Function('localStorage', 'sessionStorage', 'USER_LOCAL_KEYS', 'USER_LOCAL_PREFIXES', 'keepDrafts', block('function userLocalClear(keepDrafts)').slice(1, -1));
  clear(mk({}), mk(ss), [], [], true); assert.deepEqual(Object.keys(ss), ['helm_flow_draft_1', 'helm_flow_other:1', 'keep'], 'a session that ran out keeps the typing for the same person');
  clear(mk({}), mk(ss), [], []); assert.deepEqual(Object.keys(ss), ['keep']);
  assert.match(cut(S, 'async function limitLogout(', 'let page = "dashboard.html"'), /userLocalClear\(true\)/); assert.match(cut(S, 'async signOut() {', '\n    },'), /userLocalClear\(\)/);
  assert.match(F, /if\(d\.u && d\.u!==userId\)\{ draftClear\(\); return; \}/); assert.match(F, /if\(d && d\.u && d\.u!==userId\) return null;/);
});
await t('gap_ripple-2 / 6 / 7, gap_content-6, gap_uae-3: the page says it, and changes nothing by itself', () => {
  const w = cut(F, 'function warnPlates(g){', '  // LA-9/11'); assert.match(w, /!committedQuote\(\)\) return;/); assert.doesNotMatch(w, /saveQuotation/);
  assert.match(cut(F, 'async function clearPackage(btn){', 'async function applyPackage'), /if\(!\(await menuGate\(null,false\)\)\) return;/);
  assert.match(cut(F, 'async function askOldBooklet(c){', 'function oldBookletDone'), /booklet\.current\(id\)/); assert.equal(F.split('BPStore.booklet.revoke(').length, 2, 'only the button switches it off');
  assert.match(F, /\$\("#pr_live"\)\.hidden=!\(pr&&pr\.published===true\)/); assert.match(F, /id="q_sampleRates" role="status" hidden/);
});
await t('gap_roles-4 / 7: view only is said and locked', () => {
  assert.match(F, /function markDirty\(e\)\{ if\(loading \|\| !canEdit\) return;/); assert.match(F, /<div id="viewOnly" class="banner[^>]*role="status" hidden>/);
  assert.match(F, /el\.disabled=!!failed\[k\]\|\|!canEdit;/); const v = cut(F, 'const VIEW_SECS=', ';'); assert.doesNotMatch(v, /pay|approve|after|invite/);
  assert.match(read('public/role-defaults.js'), /area: "quotes",\s+help: "Open events and their quotes, including the client's price;/);
});
await t('money-7 / gap_races-1 / client-6: how it was paid, a cancelled event, the mobile number', () => {
  for (const m of ['cash', 'upi', 'bank', 'card', 'cheque', 'online']) assert.ok(F.includes(`<option value="${m}">`), m);
  const note = (ref, claim, method) => new Function('$', 'FV', 'window', 'HelmPayFollow', 'id', cut(F, 'function payNoteText(amount,method){', '  function syncPayMethod') + ' return payNoteText;')(() => ({ value: ref }), { clean: (v) => v.trim() }, { HelmPayFollow: 1 }, { refNote: () => claim }, 'q')(100, method);
  assert.equal(note(' UTR 7 ', null, 'upi'), 'Reference UTR 7'); assert.equal(note('UTR 7', 'Client paid by UPI, reference UTR 7', 'upi'), 'Client paid by UPI, reference UTR 7'); assert.equal(note('x', null, 'cash'), null);
  const rp = cut(F, 'async function recordPayment(){', '  // QA1026 #13'); assert.match(rp, /The event stays cancelled - to bring it back, use Restore event on the event page\./); assert.match(rp, /ev\.status==="cancelled"\?" The event stays cancelled\."/);
  // R327 (QUOTE-14): all problems are collected, the first field on the page gets the focus
  assert.match(F, /else if\(!pr && !\(window\.HelmTrialTestNote && HelmTrialTestNote\.approvalTestMode===true\)\) flag\("#c_phone"/);
});
await t('gap_content-9: text waiting in an Add box is added by Save / Publish', () => {
  const p = read('public/proposal.html'), d = read('public/discovery.html');
  assert.equal(p.split('if(!pendingScope())').length + p.split('if(v && !pendingScope())').length, 4);
  assert.ok(d.indexOf('await addReq(); if($("#r_service").value.trim())') > d.indexOf('async function saveDiscovery(){'));
});
console.log('r305-flow: ' + n + ' passed');
