// R332 (live check P5 + speed): one bell row per event per day for overdue payment notices, and the Insights
// long-range reads (reportPaged: insights_event_costs / insights_events in 3-month pieces) asked together instead
// of one after another - with the same rows on screen.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const api = readFileSync(new URL('../public/store-api.js', import.meta.url), 'utf8');
let n = 0; const tests = [];
const t = (name, fn) => tests.push([name, fn]);
const fnSrc = (src, name) => {
  const at = src.indexOf(`function ${name}(`); assert.ok(at >= 0, name + ' missing');
  let i = src.indexOf('{', src.indexOf(')', at)), depth = 0;
  for (; i < src.length; i++) { if (src[i] === '{') depth++; else if (src[i] === '}' && --depth === 0) return src.slice(at, i + 1); }
  throw new Error(name + ' unterminated');
};
const labelsSrc = api.slice(api.indexOf('const BELL_TYPE_LABELS'), api.indexOf('};', api.indexOf('const BELL_TYPE_LABELS')) + 2);
const ctx = {};
vm.runInNewContext(labelsSrc + '\n' + ['notifLink', 'notifHref', 'bellTypeOf', 'bellLabel', 'bellChatKey', 'bellKeysOf', 'bellPanelView'].map((f) => fnSrc(api, f)).join('\n')
  + '\nglobalThis.view=bellPanelView; globalThis.label=bellLabel; globalThis.keysOf=bellKeysOf;', ctx);
const view = (items, filter, now, extra) => JSON.parse(JSON.stringify(ctx.view(items, Object.assign({ filter, now, label: ctx.label }, extra || {}))));
const keys = (html) => [...html.matchAll(/data-k="([^"]+)"/g)].map((m) => m[1]);

const NOW = new Date(2026, 11, 28, 15, 0, 0).getTime();
const at = (d, h, m = 0) => new Date(2026, 11, d, h, m).toISOString();
const Q1 = '11111111-1111-1111-1111-111111111111', Q2 = '22222222-2222-2222-2222-222222222222';
const id = (x) => '0000000' + x + '-0000-0000-0000-000000000000';
const late = (x, q, d, h, extra) => Object.assign({ id: id(x), kind: 'payment_followup', quote_id: q, event_code: 'C-1' + x, event_title: 'Rao wedding',
  detail: { label: 'Collect payment ' + x, slot: 'late', days: -3 }, created_at: at(d, h), unread: true }, extra || {});
const FEED = [
  late(1, Q1, 28, 9), late(2, Q1, 28, 9, { detail: { label: 'Second payment', slot: 'late', days: -2 } }),
  { id: id(3), kind: 'payment_overdue', quote_id: Q1, event_code: 'C-11', event_title: 'Rao wedding', detail: { label: 'Payment overdue: Final balance' }, created_at: at(28, 9, 5), unread: false },
  late(4, Q2, 28, 10),                                                       // another event, alone -> stays a plain row
  late(5, Q1, 27, 9),                                                        // same event, the day before -> its own row
  { id: id(6), kind: 'payment_followup', quote_id: Q1, detail: { label: 'Due in 3 days', slot: 'soon', days: 3 }, created_at: at(28, 9, 1), unread: true },   // not late
  { id: id(7), kind: 'task_assigned', quote_id: Q1, detail: { count: 2 }, created_at: at(28, 11), unread: true },
];

t('three late payments of one event on one day -> one row "3 payments overdue" linking to its payments', () => {
  const v = view(FEED, 'all', NOW);
  const k = keys(v.html);
  const grp = k.filter((x) => x.startsWith('grp:'));
  assert.equal(grp.length, 1, 'one combined row');
  assert.deepEqual(grp[0].slice(4).split('|').sort(), ['n:' + id(1), 'n:' + id(2), 'n:' + id(3)]);
  assert.match(v.html, />3 payments overdue</);
  assert.match(v.html, new RegExp('href="event\\.html\\?id=' + Q1 + '#paySchedCard" data-k="grp:'));
  // the others are unchanged single rows
  for (const x of [4, 5, 6, 7]) assert.ok(k.includes('n:' + id(x)), 'row ' + x + ' kept');
  assert.equal(k.length, 5);
});

t('the combined row counts as one unread (N new, All and Billing tabs); read when every member is read', () => {
  const v = view(FEED, 'all', NOW);
  // unread: group (1) + 4 + 5 + 6 + 7 = 5 (was 6 before: members 1 and 2 both counted)
  assert.equal(v.unread, 5);
  assert.equal(v.tabs.find((x) => x.id === 'all').count, 5);
  assert.equal(v.tabs.find((x) => x.id === 'billing').count, 4);
  const allRead = view(FEED, 'all', NOW, { read: ['n:' + id(1), 'n:' + id(2)] });
  assert.equal(allRead.unread, 4);
  assert.doesNotMatch(allRead.html.match(/<a class="[^"]*"[^>]*data-k="grp:[^"]*"/)[0], /is-unread/);
  const oneLeft = view(FEED, 'all', NOW, { read: ['n:' + id(1)] });
  assert.match(oneLeft.html.match(/<a class="[^"]*"[^>]*data-k="grp:[^"]*"/)[0], /is-unread/);
});

t('one late payment alone stays a normal row; other kinds and filters unchanged; muted type hides the group', () => {
  const single = view([late(1, Q1, 28, 9), late(2, Q2, 28, 9)], 'all', NOW);
  assert.deepEqual(keys(single.html).sort(), ['n:' + id(1), 'n:' + id(2)]);
  assert.match(single.html, /Collect payment 1/);
  const tasks = view(FEED, 'tasks', NOW);
  assert.deepEqual(keys(tasks.html), ['n:' + id(7)]);
  const billing = view(FEED, 'billing', NOW);
  assert.equal(keys(billing.html).filter((x) => x.startsWith('grp:')).length, 1);
  const muted = view(FEED, 'all', NOW, { muted: ['other'] });   // the client maps both kinds to "other" (bellTypeOf)
  assert.equal(keys(muted.html).filter((x) => x.startsWith('grp:')).length, 0);
});

t('bellKeysOf: a combined key -> its members; a plain key -> itself; empty -> none', () => {
  assert.deepEqual(JSON.parse(JSON.stringify(ctx.keysOf('grp:n:a|n:b'))), ['n:a', 'n:b']);
  assert.deepEqual(JSON.parse(JSON.stringify(ctx.keysOf('n:a'))), ['n:a']);
  assert.deepEqual(JSON.parse(JSON.stringify(ctx.keysOf(''))), []);
});

t('mount: every read path marks all the notices of a combined row (existing inbox_act / local read keys only)', () => {
  const mount = api.slice(api.indexOf('async mount(el)'), api.indexOf('async mount(el)') + 40000);
  assert.match(mount, /const sids = bellKeysOf\(it\.getAttribute\("data-k"\)\)\.map\(serverIdOf\)\.filter\(Boolean\);/);
  assert.match(mount, /const p = inbox\.act\(sids, "read"\)/);
  assert.match(mount, /const markRead = \(k, on\) => \{ const ks = bellKeysOf\(k\);/);
  assert.match(mount, /if \(sids\.length\) inbox\.act\(sids, "read"\)/);
  assert.match(mount, /const ids = Array\.isArray\(id\) \? id : \[id\];/);
  assert.match(mount, /bellKeysOf\(it\.getAttribute\("data-k"\)\)\.forEach\(\(k\) => \{ if \(readKeys\.indexOf\(k\) === -1\) readKeys\.push\(k\); \}\)/);
  // display only: nothing deletes / merges notification rows
  assert.doesNotMatch(mount, /from\("notifications"\)\.(delete|update)/);
});

// ---- Insights: reportPaged asks its pieces together ----
const rctx = vm.createContext({ Date, Math, Set, Object, Array, Promise });
vm.runInContext('const REPORT_WINDOW_MONTHS = 3, REPORT_MAX_WINDOWS = 48;\n' + fnSrc(api, 'reportWindows') + '\nasync ' + fnSrc(api, 'reportPaged')
  + '\nthis.w = reportWindows; this.p = reportPaged;', rctx);
// the R247 one-after-another version, kept here as the reference for "same output"
async function sequentialRef(one, from, to, rowCap) {
  const w = rctx.w(from, to);
  if (w.length < 2) return one(from, to);
  const parts = []; for (const [f, tt] of w) parts.push(await one(f, tt));
  const seen = new Set(), events = []; let finance = true, capped = false, base = null;
  for (const p of parts) {
    if (!p || typeof p !== 'object') continue; if (!base) base = p; if (p.finance === false) finance = false;
    const ev = Array.isArray(p.events) ? p.events : []; if (rowCap && ev.length >= rowCap) capped = true;
    for (const r of ev) { const i = r && r.id; if (i != null) { if (seen.has(i)) continue; seen.add(i); } events.push(r); }
  }
  if (!base) return parts[0] || null;
  return Object.assign({}, base, { from, to, finance, events: finance ? events : [], paged: true, capped, pieces: w.length });
}
const mock = (log) => async (f, tt) => {
  log.started.push(f); log.inFlight++; log.max = Math.max(log.max, log.inFlight);
  // later pieces answer FIRST (reverse delays): the joined order must still be by date
  await new Promise((res) => setTimeout(res, 5 + (40 - log.started.length * 6)));
  log.inFlight--;
  return { from: f, to: tt, finance: true, events: [{ id: 'e-' + f, date: f, profit: f.length }, { id: 'dup', date: f }] };
};

t('Insights cost read: 15 months = 5 pieces, 3 at a time (not one after another); same rows as one-after-another', async () => {
  const a = { started: [], inFlight: 0, max: 0 }, b = { started: [], inFlight: 0, max: 0 };
  const par = await rctx.p(mock(a), '2025-10-01', '2026-12-31', 500);
  const seq = await sequentialRef(mock(b), '2025-10-01', '2026-12-31', 500);
  assert.equal(a.started.length, 5);
  assert.equal(a.max, 3, '3 pieces in flight at once');
  assert.equal(b.max, 1, 'the reference is one at a time');
  assert.deepEqual(JSON.parse(JSON.stringify(par)), JSON.parse(JSON.stringify(seq)));
  assert.deepEqual(JSON.parse(JSON.stringify(par.events.map((e) => e.date))), ['2025-10-01', '2025-10-01', '2026-01-01', '2026-04-01', '2026-07-01', '2026-10-01']);
});

t('Insights: at most 3 pieces at a time on very long ranges; capped / finance:false / short range unchanged; a failed piece fails the read', async () => {
  const a = { started: [], inFlight: 0, max: 0 };
  const r = await rctx.p(mock(a), '2020-01-01', '2026-12-31', 500);
  assert.equal(a.started.length, 28); assert.equal(a.max, 3);
  const r2 = await sequentialRef(mock({ started: [], inFlight: 0, max: 0 }), '2020-01-01', '2026-12-31', 500);
  assert.deepEqual(JSON.parse(JSON.stringify(r)), JSON.parse(JSON.stringify(r2)));
  const capOne = async (f) => ({ finance: f !== '2026-04-01', events: Array.from({ length: f === '2026-01-01' ? 2 : 1 }, (_, i) => ({ id: f + i })) });
  assert.deepEqual(JSON.parse(JSON.stringify(await rctx.p(capOne, '2025-10-01', '2026-12-31', 2))),
    JSON.parse(JSON.stringify(await sequentialRef(capOne, '2025-10-01', '2026-12-31', 2))));
  const calls = []; const short = await rctx.p(async (f, tt) => { calls.push(f); return { one: true }; }, '2026-12-01', '2026-12-31', 500);
  assert.equal(calls.length, 1); assert.equal(short.one, true);
  await assert.rejects(rctx.p(async (f) => { if (f === '2026-04-01') throw Object.assign(new Error('boom'), { code: 'x' }); return { events: [] }; }, '2025-10-01', '2026-12-31', 500), /boom/);
});

for (const [name, fn] of tests) { await fn(); n++; console.log('ok -', name); }
console.log(`\nr332-bell-insights: ${n} passed`);
