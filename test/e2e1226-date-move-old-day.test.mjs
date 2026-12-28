// E2E-1226 (SYS-01): a date change moves only the tasks and shifts on (or right around) the OLD event day(s), and the
// question lists each one with its current and new date. Before, every open task/shift moved by the day difference even
// when it was months away from the event, so one "Leave them" made it drift further on every later change.
import assert from 'node:assert/strict'; import vm from 'node:vm'; import { readFileSync } from 'node:fs';
const r = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8'); let pass = 0, fail = 0;
const t = async (n, f) => { try { await f(); pass++; console.log('  ok  ' + n); } catch (e) { fail++; console.log('  FAIL ' + n + '\n       ' + e.message); } };
const W = {}; const G = { window: W, Intl, Date, Math, isNaN, isFinite, Array, String, Number, Object, Promise, encodeURIComponent };
vm.runInNewContext(r('public/studio-time.js'), G); vm.runInNewContext(r('public/event-date-move.js'), G); const M = W.HelmDateMove;
const T = (o) => Object.assign({ id: 'a', title: 'Stage', status: 'assigned', planned_start: '2026-12-28T04:30:00Z', planned_end: null, depends_on: null }, o);
const KOL = 'Asia/Kolkata';

await t('1 the lab case: a task left on 20 Mar is NOT moved when the event goes 28 Dec -> 29 Dec', () => {
  const p = M.plan([T({ id: 'far', planned_start: '2027-03-20T04:30:00Z' })], '2026-12-28', '2026-12-29', KOL);
  assert.equal(p.rows.length, 0); assert.equal(p.other, 1);
  const s = M.planShifts([{ id: 's', status: 'open', date: '2027-03-20' }], '2026-12-28', '2026-12-29', '2026-12-27');
  assert.equal(s.rows.length, 0); assert.equal(s.other, 1);
});
await t('2 on the day, the set-up days before (up to 3) and the day after move; farther ones do not', () => {
  const days = { on: '2026-12-28', d1: '2026-12-27', d3: '2026-12-25', d4: '2026-12-24', a1: '2026-12-29', a2: '2026-12-30' };
  const tasks = Object.entries(days).map(([id, d]) => T({ id, planned_start: d + 'T04:30:00Z' }));
  const p = M.plan(tasks, '2026-12-28', '2027-01-05', KOL);
  assert.equal(p.rows.map((x) => x.id).sort().join(), 'a1,d1,d3,on'); assert.equal(p.other, 2);
  const s = M.planShifts(Object.entries(days).map(([id, d]) => ({ id, status: 'open', date: d })), '2026-12-28', '2027-01-05', '2026-12-20');
  assert.equal(s.rows.map((x) => x.id).sort().join(), 'a1,d1,d3,on'); assert.equal(s.other, 2);
});
await t('3 the day is the studio wall-clock day (late night IST is still the event day)', () => {
  // 27 Dec 20:00 UTC = 28 Dec 01:30 IST -> on the day; 2026-12-30T20:00Z = 31 Dec IST -> 3 days after -> stays
  const p = M.plan([T({ id: 'x', planned_start: '2026-12-27T20:00:00Z' }), T({ id: 'y', planned_start: '2026-12-30T20:00:00Z' })], '2026-12-28', '2026-12-29', KOL);
  assert.deepEqual(p.rows.map((x) => x.id), ['x']); assert.equal(p.rows[0].from, '2026-12-27T20:00:00Z'); assert.equal(p.rows[0].start, '2026-12-28T20:00:00.000Z');
});
await t('4 a multi-day event: every old day counts (span), plus one after the last day', () => {
  const tasks = ['2026-12-28', '2026-12-30', '2026-12-31', '2027-01-01'].map((d, i) => T({ id: 'k' + i, planned_start: d + 'T04:30:00Z' }));
  assert.equal(M.plan(tasks, '2026-12-28', '2027-01-10', KOL).rows.length, 1);          // one-day event: 28 only (+29 if any)
  assert.equal(M.plan(tasks, '2026-12-28', '2027-01-10', KOL, 2).rows.length, 3);       // 28-30 + the day after (31)
  assert.equal(M.plan(tasks, '2026-12-28', '2027-01-10', KOL, 3).rows.length, 4);
  assert.equal(M.planShifts([{ id: 's', status: 'open', date: '2026-12-31' }], '2026-12-28', '2027-01-10', '2026-12-20', 2).rows.length, 1);
});
const world = (o) => { const calls = [], said = []; W.BPStore = { studioTimezone: () => KOL, todayLocal: () => '2026-12-20',
  fmtStudioDate: (v, x) => String(v).slice(0, 10) + (x && x.time && String(v).length > 10 ? ' ' + String(v).slice(11, 16) : ''),
  quotes: { get: async () => { if (o.qboom) throw new Error('x'); return { eventDate: o.to || '2026-12-29', eventEndDate: o.end || null }; } },
  auth: { canAssignTasks: async () => true, canEditArea: async () => false },
  ops: { listTasks: async () => o.tasks, setSchedule: async (...a) => { calls.push(a); }, setReminderTimes: async () => {},
    shifts: { forEvent: async () => ({ can_edit: true, shifts: o.shifts || [] }), move: async (...a) => { calls.push(['shift', ...a]); return { ok: true }; } } } };
  W.BPUI = { confirm: async (m, x) => { said.push(m); return o.yes !== false; }, toast: (m, x) => said.push(x.type + ':' + m) }; return { calls, said }; };
await t('5 the question names the old date, lists each task current -> new, and says how many stay', async () => {
  const w = world({ tasks: [T(), T({ id: 'far', title: 'Far', planned_start: '2027-03-20T04:30:00Z' })] });
  const x = await M.ask({ quoteId: 'q', from: '2026-12-28', to: '2026-12-29' });
  assert.equal(x.moved, 1); assert.deepEqual(w.calls.map((c) => c[0]), ['a']);
  assert.match(w.said[0], /1 task is around the old event date \(2026-12-28\)\. Move it 1 day later/);
  assert.match(w.said[0], /Stage: 2026-12-28 04:30 \u2192 2026-12-29 04:30/);
  assert.match(w.said[0], /1 other task is on other days and stays as it is\./);
  assert.doesNotMatch(w.said[0], /for the old date/);
});
await t('6 only far-away work = no question at all, nothing written', async () => {
  const w = world({ tasks: [T({ planned_start: '2027-03-20T04:30:00Z' })], shifts: [{ id: 's', title: 'W', status: 'open', date: '2027-03-20', claims: [] }] });
  const x = await M.ask({ quoteId: 'q', from: '2026-12-28', to: '2026-12-29' }); assert.equal(x.asked, false); assert.equal(w.calls.length, 0); assert.equal(w.said.length, 0);
});
await t('7 multi-day span is read from the saved event (end - start); a failed read = one day', async () => {
  const tasks = [T({ id: 'd3', planned_start: '2026-12-30T04:30:00Z' })];
  let w = world({ tasks, to: '2027-01-04', end: '2027-01-06' }); await M.ask({ quoteId: 'q', from: '2026-12-28', to: '2027-01-04' });
  assert.equal(w.calls.length, 1); assert.match(w.said[0], /around the old event days \(2026-12-28 - 2026-12-30\)/);
  w = world({ tasks, qboom: 1 }); await M.ask({ quoteId: 'q', from: '2026-12-28', to: '2027-01-04' }); assert.equal(w.calls.length, 0);
});
await t('8 shifts: listed with dates, far ones counted, the words name the old date', async () => {
  const w = world({ tasks: [], shifts: [{ id: 's1', title: 'Waiter', status: 'open', date: '2026-12-28', claims: [] }, { id: 's2', title: 'Far', status: 'open', date: '2027-03-20', claims: [] }] });
  const x = await M.ask({ quoteId: 'q', from: '2026-12-28', to: '2026-12-29' });
  assert.deepEqual(w.calls, [['shift', 's1', '2026-12-28', '2026-12-29']]); assert.equal(x.shifts.moved, 1);
  assert.match(w.said[0], /1 posted shift is around the old event date \(2026-12-28\)/); assert.match(w.said[0], /Waiter: 2026-12-28 \u2192 2026-12-29/);
  assert.match(w.said[0], /1 other shift is on other days and stays as it is\./);
});
console.log(`e2e1226-date-move-old-day: ${pass} passed, ${fail} failed`); if (fail) process.exit(1);
