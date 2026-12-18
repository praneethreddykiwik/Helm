// R305 (review of the live site, 16 Dec 2026), team crew: the run-sheet after midnight, who is busy, the crew link (times, forgotten
// check-out, offline check-out), dead links for roles, deactivated run-sheet owners, crew home days. SQL side: tests/db/r305-crew.sql
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let pass = 0, fail = 0;
const t = async (name, fn) => { try { await fn(); pass++; console.log('  ok  ' + name); } catch (e) { fail++; console.log('  FAIL ' + name + '\n       ' + (e && e.message)); } };
const SA = read('public/store-api.js');
const cut = (s, a, b) => { const i = s.indexOf(a), j = s.indexOf(b, i); assert.ok(i >= 0 && j > i, 'found: ' + a); return s.slice(i, j); };
const plain = (x) => JSON.parse(JSON.stringify(x));
const base = { Intl, Date, Math, Number, String, Object, Array, JSON, isFinite, isNaN, Infinity, Promise, setInterval() {}, clearInterval() {}, setTimeout, clearTimeout };

const RS = new Function('const runsheet = {' + cut(SA, '    nextDay(eventTime, t) {', '    async list(quoteId) {') + '}; return runsheet;')();
const L = (title, start_time) => ({ title, start_time }), names = (a) => a.map((x) => x.title);
const NIGHT = [L('Vidaai', '00:45:00'), L('Pack up', '02:00:00'), L('Guests', '19:00:00'), L('Pheras', '23:30:00'), L('Any time', null)];

await t('1a run-sheet: an evening event keeps the night lines last; list() itself is unchanged', () => {
  assert.deepEqual(names(RS.ordered(NIGHT, '19:00')), ['Guests', 'Pheras', 'Vidaai', 'Pack up', 'Any time']);
  assert.deepEqual(names(RS.ordered(NIGHT, '7:00 PM')), ['Guests', 'Pheras', 'Vidaai', 'Pack up', 'Any time']);
  for (const et of ['9:00 AM', '', null, 'evening']) assert.deepEqual(names(RS.ordered(NIGHT, et)), names(NIGHT), 'clock order for ' + et);
  assert.equal(RS.nextDay('19:00', '06:00'), false); assert.equal(RS.nextDay('12:00 am', '00:45'), false); assert.equal(RS.nextDay('12:00 pm', '05:59'), true);
});
await t('1b print + PDF: the same order comes in, "(next day)" on those lines only', () => {
  const win = { BPStore: { runsheet: RS } }; vm.runInNewContext(read('public/runsheet-print.js'), { window: win, document: {}, setTimeout });
  const r = win.HelmRunsheetPrint.rowsOf([L('Guests', '19:00'), L('Vidaai', '00:45')], { eventTime: '7:00 PM' });
  assert.deepEqual([r[0].start, r[1].start], ['19:00', '00:45 (next day)']);
  assert.equal(win.HelmRunsheetPrint.rowsOf([L('Puja', '05:00')], { eventTime: '9:00 AM' })[0].start, '05:00');
});
const W = {}; vm.runInNewContext(read('public/task-status.js'), { window: W, ...base });
const W2 = { HelmTaskStatus: W.HelmTaskStatus }; vm.runInNewContext(read('public/ops-board.js'), { window: W2, ...base });
await t('1c Tasks & Crew now / next: after midnight the night line is now, the evening is done', () => {
  const run = (min) => plain(W2.OpsBoard._pure.runRows(NIGHT.slice(0, 4), min, 1140)).map((x) => [x.r.title, x.state]);
  assert.deepEqual(run(19 * 60 + 5), [['Guests', 'now'], ['Pheras', 'next'], ['Vidaai', 'later'], ['Pack up', 'later']]);
  assert.deepEqual(run(1440 + 50), [['Guests', 'done'], ['Pheras', 'done'], ['Vidaai', 'now'], ['Pack up', 'next']]);
  assert.deepEqual(plain(W2.OpsBoard._pure.runRows(NIGHT.slice(0, 4), 0)).map((x) => x.r.title), ['Vidaai', 'Pack up', 'Guests', 'Pheras'], 'no event time = as before');
});
await t('1c2 Tasks & Crew draws the run-sheet card on the event day (no name that does not exist)', () => {
  const src = cut(read('public/ops-board.js'), '  function renderRun() {', '\n  }\n') + '\n  }'; let drew = 0;
  const env = { card: () => ({ appendChild() { drew++; } }), S: { win: 'onday', rs: NIGHT, sigs: {} }, nowMinOnDay: () => 1440 + 50, runRows: W2.OpsBoard._pure.runRows, TS: W.HelmTaskStatus, G: () => ({ quote: { eventTime: '7:00 PM' } }),
    rowSig: JSON.stringify, clear() {}, clock: String, clock12: String, h: () => ({ appendChild() {} }), enc: String, qid: () => 'q1', hourLabel: String, dur: String };
  const scope = new Proxy(env, { has: (o, k) => !(k in globalThis), get: (o, k) => { if (k === Symbol.unscopables) return undefined; if (!(k in o)) throw new ReferenceError(String(k)); return o[k]; } });
  new Function('scope', 'with (scope) {' + src + '; renderRun(); }')(scope); assert.ok(drew > 0);
});
await t('1d the event day does not start the night before because of a 00:45 line', () => {
  const o = { eventDate: '2026-11-21', eventTime: '7:00 PM', stage: 'ready', status: 'confirmed', tz: 'Asia/Kolkata', tasks: [], runsheet: [L('Vidaai', '00:45')] };
  const at = (s) => W.HelmTaskStatus.opsMode({ ...o, now: Date.parse(s) }).mode;
  assert.equal(at('2026-11-21T01:00:00+05:30'), 'plan'); assert.equal(at('2026-11-21T20:00:00+05:30'), 'live'); assert.equal(at('2026-11-22T01:00:00+05:30'), 'live');
});
await t('1e Monitor + event-day pack use the rule', () => {
  assert.match(read('public/monitor.js'), /nx = m < 360 && TS\.hmMin\(e\.event_time\) >= 720/);
  assert.match(read('public/eventday-pack.js'), /D\.rs = RS\.ordered\(D\.rs, ev\.time\)/);
  assert.match(read('public/runsheet.html'), /BPStore\.runsheet\.ordered\(await BPStore\.runsheet\.list\(id\), EV&&EV\.eventTime\)/);
});

await t('2 busy that day = the Tasks page answer; the raw rows only when the function is missing, with the same rule', async () => {
  const body = cut(SA, '    async suggest({ category, date, excludeQuote, limit } = {}) {', '\n  };\n\n  /* ---------------- in-house inventory');
  const crew = ['A', 'B', 'C'].map((id) => ({ id, name: id, department: '', skills: [] }));
  const make = (dayStatus, tables) => { const asked = []; const supa = { from(n) { asked.push(n); const q = { select: () => q, eq: () => q, in: () => q, not: () => q, then: (ok) => ok({ data: tables[n] }) }; return q; } };
    const s = new Function('ops', 'supa', 'mode', 'return {' + body + '}')({ shifts: { dayStatus } }, supa, 'supabase'); s.list = async () => crew; return { s, asked }; };
  const free = (r) => r.filter((x) => x.available).map((x) => x.id).sort().join('');
  let m = make(async () => [{ crew_id: 'A', booked: [{ code: 'EV1' }] }, { crew_id: 'B', unavailable: true, note: 'exam', booked: [] }], {});
  let r = await m.s.suggest({ category: 'x', date: '2026-12-20' });
  assert.equal(free(r), 'C'); assert.equal(m.asked.length, 0, 'no raw reads'); assert.equal(r.find((x) => x.id === 'B').offNote, 'exam');
  m = make(async () => null, { quotes: [{ id: 'q1', status: 'cancelled' }, { id: 'q2', status: 'confirmed', lifecycle_stage: 'planning' }], event_tasks: [{ crew_id: 'A', status: 'cancelled' }, { crew_id: 'C', status: 'accepted' }] });
  assert.equal(free(await m.s.suggest({ category: 'x', date: '2026-12-20' })), 'AB');
});

await t('3 offline: a check-out saved before midnight is sent after it; an old one and yesterday\'s check-in are not', async () => {
  const run = async (action, savedAt, now) => {
    let clock = Date.parse(savedAt); const D = class extends Date { constructor(...a) { a.length ? super(...a) : super(clock); } static now() { return clock; } };
    const m = new Map(), win = { localStorage: { getItem: (k) => m.get(k) ?? null, setItem: (k, v) => m.set(k, v), removeItem: (k) => m.delete(k) }, crypto: globalThis.crypto, navigator: { onLine: true } };
    vm.runInNewContext(read('public/crew-offline.js'), { window: win, navigator: win.navigator, ...base, Date: D, TextEncoder, Uint8Array, crypto: globalThis.crypto, setTimeout: () => 0, clearTimeout() {} });
    const Q = win.HelmCrewQueue, sent = []; await Q.use('tok'); Q.sender('check', async (it) => { sent.push(it.action); });
    Q.add({ kind: 'check', action }); clock = Date.parse(now); await Q.run(); return [sent.join(), Q.state().expired.length];
  };
  assert.deepEqual(await run('out', '2026-12-16T23:50:00', '2026-12-17T00:10:00'), ['out', 0]);
  assert.deepEqual(await run('out', '2026-12-16T23:50:00', '2026-12-17T07:00:00'), ['', 1]);
  assert.deepEqual(await run('in', '2026-12-16T23:50:00', '2026-12-17T00:10:00'), ['', 1]);
  assert.deepEqual(await run('in', '2026-12-16T09:50:00', '2026-12-16T10:10:00'), ['in', 0]);
});

await t('4 crew link: a check-in forgotten on an earlier work day leaves today open', () => {
  const src = read('public/crew-self.js'), f = new Function('home', cut(src, '  function forgot(ci) {', '  function renderCheck() {') + 'return forgot;')({ today: '2026-12-17' });
  const ci = { today_ok: true, check_in: '22:06', check_out: null, work_day: '2026-12-16', check_in_hours: 28 };
  assert.deepEqual(f(ci), { work_day: '2026-12-16', recent: false });
  assert.equal(f({ ...ci, check_in_hours: 7 }).recent, true, 'a shift through the night can still be closed');
  assert.equal(f({ ...ci, today_ok: false }), null); assert.equal(f({ ...ci, check_out: '23:00' }), null);
  assert.equal(f({ ...ci, day: '2026-12-16' }), null, 'after midnight the work day is still the evening before');
  assert.match(src, /Working again today\? Tell the office, they can add the hours\./);
});
await t('5 crew link: time and venue on the card, kept offline; never the office note', () => {
  const s = read('public/work.html'), whenOf = new Function(cut(s, '  const whenOf=', '  function renderRunsheet(){') + 'return whenOf;')();
  assert.equal(whenOf({ start: '6:00 PM', end: '11:30 PM', day: '20 Dec 2026' }), '20 Dec 2026 · 6:00 PM – 11:30 PM'); assert.equal(whenOf({ title: 'x' }), '');
  assert.match(s, /esc\(whenOf\(t\)\)/); assert.match(s, /esc\(data\.event\.venue\)/); assert.match(s, /start:t\.start\|\|null,end:t\.end\|\|null,day:t\.day\|\|null/);
  const card = cut(s, 'ts.map(t0=>{', 'const byId={}'); assert.ok(!/t\.note/.test(card));
});

await t('6 Settings link only for who can open Settings', () => {
  const s = read('public/crew-shifts.js'); assert.match(s, /ccOk = await B\.auth\.canView\("controls"\) === true/); assert.match(s, /!ccOk \? h\("span", \{ text: "Settings \(ask an admin\)" \}\)/);
});
await t('7 a deactivated owner: listed as open work, and an old line never loses the name', () => {
  const T = {}; vm.runInNewContext(read('public/team-safety.js'), { window: T, document: {}, ...base });
  const l = plain(T.HelmTeam.workLinks({ runsheet: [{ id: 'i', title: 'Cake cutting', quote_id: 'q/1', code: 'EV3' }] }));
  assert.equal(l.length, 1); assert.equal(l[0].text, 'Cake cutting - EV3'); assert.equal(l[0].href, 'runsheet.html?quote=q%2F1');
  // a tiny select: options keep value / selected
  const mk = (tag) => ({ tag, kids: [], value: '', attrs: {}, classList: { add() {} }, setAttribute(k, v) { this.attrs[k] = v; if (k === 'value') this.value = v; }, get firstChild() { return this.kids[0]; }, removeChild(c) { this.kids = this.kids.filter((x) => x !== c); },
    appendChild(c) { this.kids.push(c); if (c.selected) this.value = c.value; c.kids && c.kids.forEach((o) => { if (o.selected) this.value = o.value; }); } });
  const sel = mk('select'), other = mk('input'), ids = { e_owner: sel, e_owner_other: other };
  const R = {}; vm.runInNewContext(read('public/runsheet-remind.js'), { window: Object.assign(R, { document: { getElementById: (i) => ids[i] || null, createElement: mk } }), document: { createElement: mk, getElementById: (i) => ids[i] || null }, ...base });
  const X = R.HelmRsRemind; X.state.ready = true; X.state.team = [{ id: 'u1', name: 'Asha' }]; X.state.people = [];
  X.fillOwner('e', { owner: 'Leaver', owner_kind: 'user', owner_user_id: 'u9' });
  assert.equal(sel.value, 'user:u9');
  assert.deepEqual(plain(X.readOwner('e')), { owner: 'Leaver', owner_kind: 'user', owner_user_id: 'u9', owner_crew_id: null, owner_vendor_id: null });
  X.fillOwner('e', { owner: 'Asha', owner_user_id: 'u1' }); assert.equal(plain(X.readOwner('e')).owner, 'Asha'); assert.ok(!JSON.stringify(sel.kids).includes('no longer active'));
});
await t('8 crew home + crew calendar: the studio day of a 4:30 am start, not the UTC one', () => {
  const s = read('public/shell-b-dash.js'); assert.match(s, /ds = nextEv \? nextEv\.date : tAt \? todayOf\(tAt\) : ""/); assert.ok(!/planned_start \|\| nextT\.planned_end \|\| ""\)\.slice\(0, 10\)/.test(s));
  assert.match(s, /if \(isCrew && !events\.length && tasks\)/); assert.match(s, /crewLinks \? "runsheet\.html\?id=" : "event\.html\?id="/);
  assert.match(read('public/calendar.html'), /BPStore\.todayLocal\(new Date\(t\.planned_start\)\)/);
});
await t('9 keyboard: the focus comes back to the same button of the redrawn row, never stolen', async () => {
  const src = cut(SA, '  function focusBack(el) {', '  // guard(el, asyncFn, {busyLabel})'), body = {};
  const doc = { body, documentElement: {}, activeElement: null };
  const box = { isConnected: true, list: [], querySelectorAll() { return this.list; } };
  const btn = (attrs) => ({ tagName: 'BUTTON', attrs, isConnected: true, disabled: false, parentElement: { closest: () => box }, getAttributeNames: () => Object.keys(attrs), getAttribute: (k) => attrs[k] ?? null, getClientRects: () => [1], focus() { doc.activeElement = this; } });
  const fb = new Function('doc', src + 'return focusBack;')(doc);
  const a = btn({ 'data-gin': 'g1', 'data-d': '1', 'data-full': '0' }); doc.activeElement = a; let back = fb(a);
  a.isConnected = false; doc.activeElement = body; const n = [btn({ 'data-gin': 'g1', 'data-d': '-1' }), btn({ 'data-gin': 'g1', 'data-d': '1', 'data-full': '1' }), btn({ 'data-gin': 'g2', 'data-d': '1', 'data-full': '0' })];
  box.list = n; back(); assert.equal(doc.activeElement, n[1], 'same group, same button');
  doc.activeElement = a; back = fb(a); const field = {}; doc.activeElement = field; back(); assert.equal(doc.activeElement, field, 'a focus set by the page stays');
  doc.activeElement = body; back = fb(a); back(); assert.equal(doc.activeElement, body, 'it never had the focus: nothing moves');
});
console.log(`\nr305-crew: ${pass} ok, ${fail} failed`);
process.exit(fail ? 1 : 0);
