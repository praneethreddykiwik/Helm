// R307 (0486): the page side of the last review items. The database side is proven in tests/db/r307-finish.sql, the edge functions in
// tests/edge/r307-finish.test.ts. Behaviour where practical: the real functions are cut out of the shipped files and run.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const ROOT = new URL('..', import.meta.url).pathname, R = (p) => readFileSync(ROOT + p, 'utf8');
let n = 0; const t = async (name, f) => { await f(); n++; console.log('  ok ' + name); };
// cuts one function / method out of a file by its first line (brackets counted)
const cut = (src, start) => { const i = src.indexOf(start); assert.ok(i >= 0, start); let d = 0, j = src.indexOf('{', i + start.length - 1); for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}' && --d === 0) return src.slice(i, k + 1); } throw new Error('unbalanced ' + start); };
const store = R('public/store-api.js'), approve = R('public/approve.html');

await t('full download: every part of every section, one valid JSON file, nothing twice', async () => {
  const src = cut(store, 'async exportFull(onStep) {');
  const db = { organizations: [[{ id: 'o', name: 'A "B"' }]], leads: [[{ id: 1 }, { id: 2 }], [{ id: 3 }]], coupons: [[]] }, calls = [];
  const rpc = async (f, a) => { calls.push(f); if (f === 'export_studio_start') return { export: 'x', org_id: 'o', exported_at: 'now', sections: Object.keys(db).map((k) => ({ key: k, group: k })) };
    const i = a.p_after ? Number(a.p_after) : 0; assert.equal(a.p_export, 'x'); return { rows: db[a.p_section][i], next: db[a.p_section][i + 1] ? String(i + 1) : null }; };
  const make = (r, missing) => new Function('rpc', 'rpcMissing', 'return {' + src + '}')(r, () => missing);
  const seen = [], out = await make(rpc, false).exportFull((i, m, g) => seen.push([i, m, g].join()));
  const file = JSON.parse(out.parts.join(''));
  assert.deepEqual(file.leads, [{ id: 1 }, { id: 2 }, { id: 3 }]); assert.deepEqual(file.organizations, { id: 'o', name: 'A "B"' }); assert.deepEqual(file.coupons, []);
  assert.deepEqual(file.row_counts, { organizations: 1, leads: 3, coupons: 0 }); assert.equal(seen.length, 3); assert.equal(out.organizations.id, 'o');
  assert.equal(await make(async () => { throw new Error('x'); }, true).exportFull(), null, 'a database without 0486 -> the older download');
  await assert.rejects(make(async (f) => { if (f === 'export_studio_start') return { export: 'x', sections: [{ key: 'leads' }] }; throw new Error('cut'); }, false).exportFull(), /cut/);   // never half a file
});
await t('the download card and the data-deletion page say what is in the file', () => {
  for (const f of ['public/control.html', 'public/data-deletion.html']) { const s = R(f); assert.ok(!/not<?\/?b?>? include payments, leads/.test(s), f); assert.match(s, /payments, costs, leads, staff, vendors, stock and price lists/); assert.match(s, /floor plans/); }
  assert.match(R('public/control.html'), /exportFull\(/);
});
await t('rating text', () => {
  const f = new Function('return {' + cut(store, 'ratingText(r) {') + '}')().ratingText;
  assert.equal(f({ avg: 3.5, count: 2 }), '★ 3.5 · 2 ratings'); assert.equal(f({ avg: 5, count: 1 }), '★ 5 · 1 rating'); assert.equal(f(undefined), ''); assert.equal(f({ avg: 0, count: 0 }), '');
  for (const [p, k] of [['public/vendors.html', 'vendor'], ['public/staff.html', 'staff']]) { assert.ok(R(p).includes(`ratingAverages("${k}")`)); assert.match(R(p), /\$\{esc\(t\)\}/); }
});
await t('the approval page: studio terms as plain text above the standard clauses, the mark goes back, the clauses are untouched', () => {
  // a tiny page: elements only know their tag, their own text and their children (no HTML is ever read)
  const el = (tag) => ({ tag, kids: [], text: '', set textContent(v) { this.text = String(v); this.kids = []; }, get textContent() { return this.text + this.kids.map((k) => k.textContent).join(''); },
    get firstChild() { return this.kids[0] || null; }, appendChild(k) { this.kids.push(k); return k; }, insertBefore(k, at) { this.kids.splice(this.kids.indexOf(at), 0, k); return k; }, set innerHTML(v) { throw new Error('HTML written'); } });
  const box = el('div'), std = el('p'); std.textContent = 'std'; box.appendChild(std); const document = { createElement: el };
  const run = (q) => new Function('document', '$', 'q', 'let shownTerms={v:"v3-2026-10",html:"h"};' + cut(approve, 'function studioTerms(q){') + ';studioTerms(q);return shownTerms.v;')(document, () => box, q);
  assert.equal(run({}), 'v3-2026-10'); assert.equal(box.textContent, 'std');
  assert.equal(run({ studio_terms: 'Keep 50% <img src=x onerror=alert(1)>\n\nSecond', studio_terms_mark: 'bad' }), 'v3-2026-10');
  assert.equal(run({ studio_terms: 'Keep 50% <img src=x onerror=alert(1)>\n\nSecond', studio_terms_mark: '0123456789ab' }), 'v3-2026-10+st-0123456789ab');
  assert.deepEqual(box.kids[0].kids.map((k) => k.tag + ':' + k.text).slice(0, 4), ['h4:Terms of your event studio', 'p:Keep 50% <img src=x onerror=alert(1)>', 'p:Second', 'h4:Standard terms']); assert.equal(box.kids[1], std);
  assert.match(approve, /<h4>3\. Cancellation<\/h4><p>Cancellations must be made in writing\. Refunds, if any, are governed by the timeline agreed with your event manager/);
  assert.match(approve, /const TERMS_VERSION="v3-2026-10"/);
});
await t('damage money has its own line on every profit view, only when there is some', () => {
  assert.match(R('public/money-ledger-ui.js'), /if \(num\(m\.recovered_client\) > 0\) plRow\(pl, "Damage recovered from client"/);
  assert.match(R('public/money-header-ui.js'), /if \(num\(h\.recovered\) > 0\) step\("\+ Damage recovered from client"/);
  assert.match(R('public/closure-checklist.js'), /Damage recovered from client/); assert.match(R('public/vendor-bills-ui.js'), /Damage recovered from client/); assert.match(R('public/insights-costs.js'), /Damage recovered from client/);
});
await t('the refusals are written for people and shown as they are', () => {
  const src = R('public/store-api.js'), sql = R('supabase/migrations/0486_r307_finish.sql');
  const tech = eval(src.match(/var TECHNICAL = (\/.+\/[a-z]*);/)[1]);
  for (const m of ['Please use the name of your studio, not a web address (Dream Events, not dreamevents.com).', 'Please enter the name of a person, not a web address.', 'The studio changed its terms while this page was open. Reload the page, read them again and then approve.']) {
    assert.ok(sql.includes(m), m); assert.ok(/^[A-Z][^]*[.!?]$/.test(m) && !tech.test(m), m); }
});
await t('SQL file rules: ASCII, no bulk change of stored rows, undo + paste file, the old e-mail file changes nothing as it is', () => {
  const sql = R('supabase/migrations/0486_r307_finish.sql'); assert.ok(/^[\x00-\x7f]*$/.test(sql)); assert.ok(!/drop table|truncate/i.test(sql));
  assert.match(R('supabase/migrations/MANIFEST'), /^forward {2}supabase\/migrations\/0486_r307_finish\.sql$/m);
  const ap = R('supabase/APPLY-0486.sql'), un = R('supabase/UNDO-0486.sql'); assert.match(ap, /run APPLY-0482-0485 first/); assert.match(ap, /nothing was changed/); assert.ok(!/drop table|drop column/i.test(un));
  const own = R('supabase/OWNER-R307-OLD-EMAILS.sql').split('\n').filter((l) => !/^\s*--/.test(l)).join('\n'); assert.match(own, /^\s*select/); assert.ok(!/\b(update|insert|delete|alter)\b/i.test(own));
});
console.log(`r307db: ${n} passed`);
