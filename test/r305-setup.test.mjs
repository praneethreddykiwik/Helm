// r305-setup.test.mjs - R305: setup wizard tax + currency, smart import, Excel reader, HQ renewal dates, sample clean-up texts, account form lists.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
globalThis.HelmCountry = require('../public/country-profile.js');
const W = require('../public/onboarding-wizard.js'), O = require('../public/onboarding-core.js'), C = require('../public/smart-import-core.js'), X = require('../public/xlsx-lite.js');
let n = 0; const ok = async (name, fn) => { await fn(); n++; console.log('ok  - ' + name); };
// one named function out of a page script
const fnSrc = (src, name) => { const s = src.indexOf('function ' + name + '('); assert.ok(s >= 0, name); let d = 0, i = src.indexOf('{', s); for (; i < src.length; i++) { if (src[i] === '{') d++; else if (src[i] === '}' && --d === 0) break; } return src.slice(s, i + 1); };
// BPStore.tax as the pages see it (only what is needed here)
const KNOWN = { IN: ['INR', 18], AE: ['AED', 5], US: ['USD', null], GB: ['GBP', 20], CA: ['CAD', null] };
const profile = (cc) => (KNOWN[cc] ? { code: cc, known: true, currency: KNOWN[cc][0], rate: KNOWN[cc][1], tax: 'T' } : { code: cc, known: false, currency: '', rate: null, tax: 'Tax' });

await ok('gap_uae-0: the starting tax rate is never India\'s 18 outside India', () => {
  const cfg = { gstPct: 18, cateringGstPct: 18, currency: 'INR', chairPrice: 200 }, go = (cc, region, currency) => W.taxPatch(cfg, { cc, region, profile: profile(cc), currency });
  const us = go('US', 'New York'); assert.equal(us.gstPct, 0); assert.equal(us.cateringGstPct, 0); assert.equal(us.currency, 'USD'); assert.equal(us.taxRegion, 'New York'); assert.equal(us.chairPrice, 200, 'other settings kept');
  assert.equal(go('AE', 'Dubai').gstPct, 5); assert.equal(go('GB').gstPct, 20); assert.equal(go('CA').gstPct, 0);
  const inn = W.taxPatch({ gstPct: 5, taxCountry: 'AE', taxRegion: 'Dubai' }, { cc: 'IN', region: 'Telangana', profile: profile('IN') }); assert.equal(inn.gstPct, 18); assert.ok(!('taxRegion' in inn));
  assert.equal(W.taxPatch({ gstPct: 18 }, { cc: 'US', profile: profile('US') }).cateringGstPct, 0, 'no saved catering rate: not shown as 18 later');
  assert.equal(W.taxPatch({ gstPct: 5, cateringGstPct: 5 }, { cc: 'IN', profile: profile('IN') }).cateringGstPct, 18); assert.equal(W.taxPatch({ gstPct: 18, cateringGstPct: 5 }, { cc: 'IN', profile: profile('IN') }).cateringGstPct, 5, 'a typed catering rate is kept');
  assert.deepEqual(cfg, { gstPct: 18, cateringGstPct: 18, currency: 'INR', chairPrice: 200 }, 'the saved config is not changed in place');
});
await ok('gap_setup-3: a country without a fixed currency uses the typed one', () => {
  const sa = W.taxPatch({ gstPct: 18, currency: 'INR' }, { cc: 'SA', profile: profile('SA'), currency: 'SAR' }); assert.equal(sa.currency, 'SAR'); assert.equal(sa.gstPct, 0);
  assert.equal(W.currencyPatch({ currency: 'INR', taxCountry: 'SA' }, profile('SA'), 'sar').currency, 'SAR');
  assert.equal(W.currencyPatch({ currency: 'SAR' }, profile('SA'), 'SAR'), null); assert.equal(W.currencyPatch({ currency: 'AED' }, profile('AE'), 'USD'), null, 'a fixed currency stays fixed');
  const cd = W.countryDefaults('SA', { tax: { profile } }); assert.equal(cd.currency, ''); assert.equal(cd.taxRate, null); assert.notEqual(cd.taxName, 'GST');
  assert.equal(W.countryDefaults('GB', { tax: { profile } }).currency, 'GBP', 'the UK is not given rupees');
  assert.equal(W.followCountry({ currency: 'INR', timezone: 'Asia/Riyadh' }, {}, cd).currency, '', 'asked, not assumed');
  assert.equal(W.followCountry({ currency: 'SAR' }, {}, cd).currency, 'SAR'); assert.equal(W.followCountry({ currency: 'INR' }, {}, W.countryDefaults('IN', null)).currency, 'INR');
});
const table = (rows, entity) => { const hd = C.detectHeader(rows, entity); return C.buildRows(entity, rows, hd.index, C.autoMap(entity, hd.headers, rows.slice(hd.index + 1), null)); };
await ok('gap_setup-2: a price-only sheet never changes veg / non-veg; new dishes are worked out', () => {
  const up = table([['Dish', 'Price'], ['Chicken 65', '180'], ['Mutton Curry', '250'], ['Paneer Tikka', '150']], 'menu').rows;
  C.markDuplicates('menu', up, [{ id: 'a', name: 'Chicken 65' }, { id: 'b', name: 'Mutton Curry' }]); up.slice(0, 2).forEach((r) => C.setAction('menu', r, 'update'));
  const sent = C.payloads('menu', up, []).batches[0]; assert.ok(!('kind' in sent[0].fields) && !('kind' in sent[1].fields)); assert.equal(sent[2].fields.kind, 'veg');
  const nw = table([['Dish name', 'Course', 'Price'], ['Sixty Five', 'Non-Veg Starters', '150'], ['Fish Fry', 'Starters', '150'], ['Eggless Cake', 'Desserts', '90'], ['Gobi 65', 'Veg Starters', '90']], 'menu').rows;
  C.markDuplicates('menu', nw, []); assert.deepEqual(C.payloads('menu', nw, []).batches[0].map((r) => r.fields.kind), ['nonveg', 'nonveg', 'veg', 'veg']);
  const given = table([['Dish', 'Veg/Non-veg', 'Price'], ['Chicken 65', 'Veg', '1'], ['Egg Curry', 'egg', '1']], 'menu').rows; assert.deepEqual(given.map((r) => r.fields.kind), ['veg', 'nonveg'], 'what the sheet says wins');
});
await ok('gap_setup-4: a phone number Excel cut short is refused, not guessed', () => {
  const bad = C.parsePhone('9.19848E+11'); assert.equal(bad.value, null); assert.match(bad.error, /Excel shortened/); assert.equal(C.parsePhone('9.84801E+09').value, null);
  assert.equal(C.parsePhone('9.87654321E9').value, '9876543210'); assert.equal(C.parsePhone('9.19848012345E+11').value, '919848012345'); assert.equal(C.parsePhone('98480 12345').value, '9848012345');
});
await ok('gap_setup-9: "50 m" is not 50 million, money shortcuts still work', () => {
  const r = table([['Item name', 'Quantity', 'Unit cost'], ['White cloth', '50 m', '1.5k'], ['Oil', '10 l', '2 lakh'], ['Chair', '1,200', '₹90']], 'inventory').rows;
  assert.ok(r[0].errors.length && r[1].errors.length && r[0].fields.total_qty == null); assert.equal(r[2].fields.total_qty, 1200);
  assert.equal(C.parseAmount('2 lakh'), 200000); assert.ok([r[0].fields.unit_cost, r[0].attributes.unit_cost].includes(1500));
});
const sheet = (rows) => '<worksheet><sheetData>' + rows.join('') + '</sheetData></worksheet>', row = (r, v) => `<row r="${r}"><c r="A${r}"><v>${v}</v></c></row>`;
await ok('gap_setup-5: more rows than the limit is said, empty formatted rows are not counted', () => {
  const many = []; for (let i = 1; i <= 5003; i++) many.push(row(i, i));
  const a = X.parseSheet(sheet(many), []); assert.equal(a.length, 5001); assert.equal(a.truncated, true);
  const b = X.parseSheet(sheet(many.slice(0, 5001).concat(['<row r="5002"><c r="A5002" s="1"/></row>'])), []); assert.equal(b.length, 5001); assert.equal(b.truncated, false);
  assert.match(read('public/smart-import.js'), /if \(st\.table\.truncated\) st\.built\.truncated = true/);
});
// a tiny .xlsx with a date style (stored, not deflated)
function xlsx(parts) {
  const enc = new TextEncoder(), files = Object.entries(parts).map(([k, v]) => [enc.encode(k), enc.encode(v)]), out = [], dir = []; let off = 0;
  const num = (v, b) => { const a = []; for (let i = 0; i < b; i++) a.push((v >>> (8 * i)) & 255); return a; };
  files.forEach(([k, v]) => { const h = [...num(0x04034b50, 4), ...num(20, 2), ...num(0, 2), ...num(0, 2), ...num(0, 4), ...num(0, 4), ...num(v.length, 4), ...num(v.length, 4), ...num(k.length, 2), ...num(0, 2), ...k, ...v];
    dir.push(...num(0x02014b50, 4), ...num(20, 2), ...num(20, 2), ...num(0, 2), ...num(0, 2), ...num(0, 4), ...num(0, 4), ...num(v.length, 4), ...num(v.length, 4), ...num(k.length, 2), ...num(0, 2), ...num(0, 2), ...num(0, 2), ...num(0, 2), ...num(0, 4), ...num(off, 4), ...k); out.push(...h); off += h.length; });
  return Uint8Array.from([...out, ...dir, ...num(0x06054b50, 4), ...num(0, 4), ...num(files.length, 2), ...num(files.length, 2), ...num(dir.length, 4), ...num(off, 4), ...num(0, 2)]);
}
const book = (pr) => ({ 'xl/workbook.xml': `<workbook>${pr || ''}<sheets><sheet name="S" sheetId="1" r:id="rId1"/></sheets></workbook>`,
  'xl/styles.xml': '<styleSheet><numFmts count="3"><numFmt numFmtId="164" formatCode="dd\\-mmm\\-yyyy"/><numFmt numFmtId="165" formatCode="0.00&quot; days&quot;"/><numFmt numFmtId="166" formatCode="[Red]#,##0"/></numFmts><cellStyleXfs count="1"><xf numFmtId="14"/></cellStyleXfs><cellXfs count="7"><xf numFmtId="0"/><xf numFmtId="14"/><xf numFmtId="164"/><xf numFmtId="165"/><xf numFmtId="166"/><xf numFmtId="20"/><xf numFmtId="22"/></cellXfs></styleSheet>',
  'xl/worksheets/sheet1.xml': '<worksheet><sheetData><row r="1">' + [[0, 46037], [1, 46037], [2, 46037], [3, 46037], [4, 46037], [5, 0.5], [6, 46037.604166666664]].map(([s, v], i) => `<c r="${'ABCDEFG'[i]}1" s="${s}"><v>${v}</v></c>`).join('') + '</row></sheetData></worksheet>' });
await ok('gap_setup-14: date cells are read as dates, numbers and times are left alone', async () => {
  assert.deepEqual((await X.readXlsx(xlsx(book()))).rows[0], ['46037', '2026-01-15', '2026-01-15', '46037', '46037', '0.5', '2026-01-15 14:30']);
  assert.equal((await X.readXlsx(xlsx(book('<workbookPr date1904="1"/>')))).rows[0][1], '2030-01-16');
  assert.equal(C.parseDate('2026-01-15 14:30').value, '2026-01-15', 'a known date field takes the new form');
  const own = X.buildXlsx([['Name'], ['Chair']], 'T'); assert.deepEqual((await X.readXlsx(own)).rows, [['Name'], ['Chair']]);
});
await ok('gap_setup-6: after Undo the same list is really added again', async () => {
  const made = [], api = { create: async (k, p) => { made.push(p.name); return { id: 'id' + made.length }; }, deactivate: async () => true }, ledger = { entries: {} };
  const rows = [{ line: 2, status: 'new', action: 'add', data: { name: 'ZZ Chair', total_qty: 2 } }, { line: 3, status: 'new', action: 'add', data: { name: 'ZZ Table', total_qty: 1 } }];
  const run = (rr) => O.applyBatch({ kind: 'inventory', rows: rr, batchKey: 'b', ledger, api });
  assert.equal((await run(rows)).counts.ok, 2); assert.equal((await run(rows)).counts.ok, 2); assert.equal(made.length, 2, 'a repeat without undo sends nothing');
  await O.undoBatch({ kind: 'inventory', batchKey: 'b', ledger, api });
  const again = rows.map((r) => Object.assign({}, r, { status: 'dup-existing', action: 'rename', renamedTo: r.data.name + ' (2)' }));
  assert.equal((await run([Object.assign({}, again[0]), Object.assign({}, again[1], { action: 'skip' })])).counts.ok, 1, 'only the row really saved is counted'); assert.deepEqual(made.slice(2), ['ZZ Chair (2)']);
});
await ok('gap_setup-8 / 10: a failed check stops the import, Cancel does not finish the step', () => {
  const s = read('public/smart-import.js'); assert.ok(!/existing\(entity\)\.catch\(\(\) => \[\]\)/.test(s)); assert.match(s, /We could not check who or what is already in Helm/);
  const body = /onDone: \((res)\) => \{ (if \(!res[^;]*return;)/.exec(read('public/onboarding.js')); assert.ok(body);
  const stops = new Function('res', body[2] + ' return true;'); assert.equal(stops(null), undefined); assert.equal(stops({ created: 0, updated: 0 }), undefined); assert.equal(stops({ created: 1 }), true); assert.equal(stops({ updated: 2 }), true);
});
await ok('admin-0: a renewal starts the day after the paid period', () => {
  const ctx = {}; const H = read('public/hq.js'); vm.runInNewContext(fnSrc(H, 'renewFrom') + fnSrc(H, 'paidDaysLost') + ';this.r = renewFrom; this.l = paidDaysLost;', ctx);
  const s = { status: 'active', current_period_end: '2026-12-21' };
  assert.equal(ctx.r(s, '2026-12-16'), '2026-12-22'); assert.equal(ctx.r(s, '2026-12-21'), '2026-12-22'); assert.equal(ctx.r(s, '2026-12-22'), ''); assert.equal(ctx.r({ status: 'active', current_period_end: '2026-12-31' }, '2026-12-16'), '2027-01-01');
  ['trial', 'past_due', 'cancelled'].forEach((st) => assert.equal(ctx.r({ status: st, current_period_end: '2026-12-21' }, '2026-12-16'), '')); assert.equal(ctx.r({ status: 'active' }, '2026-12-16'), '');
  assert.equal(ctx.l(s, '2026-12-16', '2026-12-16'), 6); assert.equal(ctx.l(s, '2026-12-22', '2026-12-16'), 0); assert.equal(ctx.l({ status: 'trial' }, '2026-12-16', '2026-12-16'), 0);
});
await ok('gap_setup-1: the clean-up message says what was kept', () => {
  const ctx = {}; vm.runInNewContext(fnSrc(read('public/trial-demo.js'), 'keptText') + ';this.k = keptText;', ctx);
  assert.equal(ctx.k(0), ''); assert.equal(ctx.k(undefined), ''); assert.match(ctx.k(1), /1 sample event you used was kept/); assert.match(ctx.k(2), /2 sample events you used were kept/);
});
await ok('admin-2: the account form offers lists and names a refused field', () => {
  const A = read('public/auth-ui.js'); assert.ok(!/true \/ false|2 letters, e\.g\. IN/.test(A)); const ctx = { errText: () => 'generic' }; vm.runInNewContext(fnSrc(A, 'accErr') + ';this.e = accErr;', ctx);
  assert.equal(ctx.e({ code: '22023', message: 'business_type is not valid' }), 'Business type is not valid.'); assert.equal(ctx.e({ code: '42501', message: 'x' }), 'generic'); assert.equal(ctx.e(null), 'generic');
});
await ok('admin-3 / admin-5 / gap_setup-13 / websec-1: the texts say what really happens', () => {
  const D = require('../public/access-deps.js'), lines = (cells) => D.summary('manager', (a) => cells[a] || 'none', false);
  assert.ok(!/team members/.test(JSON.stringify(D.summary('manager', () => 'none', false)))); assert.ok(lines({}).length >= 11);
  assert.ok(!/Add or remove team members/.test(read('public/role-defaults.js'))); assert.ok(!/trial days are not lost/.test(read('public/checkout.js')));
  // R307 (0486): the file now holds them - both texts say so and name what is still not in it
  assert.match(read('public/data-deletion.html'), /payments, costs, leads, staff, vendors, stock and price lists[^]{0,200}does <b>not<\/b> include pictures/); assert.match(read('public/control.html'), /Not in the file: pictures/);
  assert.match(read('public/onboarding.js'), /It shows on the client portal, proposal and booklet/);
});
await ok('gap_uae-12: price labels carry the studio\'s own currency', () => {
  const run = (sym) => { const ctx = { global: { BPStore: { studioSymbol: () => sym } } }; vm.runInNewContext(fnSrc(read('public/item-pricing.js'), 'cur') + ';this.c = cur;', ctx); return ctx.c; };
  assert.equal(run('AED')('Per unit (₹)'), 'Per unit (AED)'); assert.equal(run('$')('Height surcharge (₹ per m² per extra m)'), 'Height surcharge ($ per m² per extra m)'); assert.equal(run('₹')('Base (₹)'), 'Base (₹)');
});
console.log(`r305-setup: ${n} passed`);
