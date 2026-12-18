// r296-dispatch-due.test.mjs - R296 (0473): the message sender opens only the queues that have something waiting.
// No network, no database. The pure plan helpers (fail open), the sender's gating (every claim behind its lane, nothing
// else changed), the migration + APPLY (additive, ASCII, paste-safe, service role only) and the wiring.
// Behaviour with the real handler: tests/edge/r296-dispatch-due.test.ts. The database side: tests/db/r296-dispatch-due-0473.sql.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const P = await import(new URL('../supabase/functions/comms-dispatch/due-plan.mjs', import.meta.url));
const FN = rd('supabase/functions/comms-dispatch/index.ts');
const SQL = rd('supabase/migrations/0473_r296_dispatch_due.sql'), APPLY = rd('supabase/APPLY-0473.sql'), MF = rd('supabase/migrations/MANIFEST');
const RA = rd('scripts/db-test/run-all.sh'), EDGE = rd('tests/edge/r296-dispatch-due.test.ts'), DBT = rd('tests/db/r296-dispatch-due-0473.sql');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

await t('plan: only a complete, understood "not a sweep" answer narrows the run; everything else = every queue', () => {
  const ok = P.planFrom({ marker: 'r296-0473', sweep: false, lanes: ['comms', 'task_wa'] });
  assert.equal(ok.full, false); assert.deepEqual([...ok.lanes].sort(), ['comms', 'task_wa']);
  assert.ok(P.laneOn(ok, 'comms') && !P.laneOn(ok, 'welcome') && P.anyLane(ok));
  const idle = P.planFrom({ marker: 'r296-0473', sweep: false, lanes: [] });
  assert.ok(idle.full === false && !P.anyLane(idle) && !P.laneOn(idle, 'comms'));
  const full = [null, undefined, 0, '', 'x', [], {}, { marker: 'r296-0473', sweep: true, lanes: [] }, { marker: 'r296-0473', lanes: [] },
    { marker: 'r296-0473', sweep: 0, lanes: [] }, { marker: 'r296-0473', sweep: 'false', lanes: [] }, { marker: 'r296-0472', sweep: false, lanes: [] },
    { marker: 'r296-0473', sweep: false }, { marker: 'r296-0473', sweep: false, lanes: 'comms' }, { marker: 'r296-0473', sweep: false, lanes: [null] },
    { marker: 'r296-0473', sweep: false, lanes: ['comms', 'brand_new_queue'] }, { marker: 'r296-0473', sweep: false, lanes: [['comms']] }];
  for (const a of full) { const p = P.planFrom(a); assert.equal(p.full, true, JSON.stringify(a)); for (const l of P.LANES) assert.ok(P.laneOn(p, l)); assert.ok(P.anyLane(p)); }
  assert.ok(P.laneOn(null, 'comms') && P.laneOn(undefined, 'x') && P.anyLane(null), 'no plan at all = every queue');
});

await t('sweep minutes: 1..60 whole numbers, anything else 10', () => {
  for (const [v, w] of [[undefined, 10], [null, 10], ['', 10], ['1', 1], ['2', 2], [' 10 ', 10], ['60', 60], ['61', 10], ['0', 10], ['-1', 10], ['5.5', 10], ['1e1', 10], ['abc', 10], ['007', 10]])
    assert.equal(P.sweepMinutes(v), w, String(v));
});

await t('duePlan: asks comms_dispatch_due once with the minutes; minutes 1 -> no call; error / throw -> every queue', async () => {
  const calls = [];
  const admin = (answer) => ({ rpc: async (name, args) => { calls.push([name, args]); if (answer instanceof Error) throw answer; return answer; } });
  const a = await P.duePlan(admin({ data: { marker: 'r296-0473', sweep: false, lanes: ['welcome'] }, error: null }), 10);
  assert.deepEqual(calls, [['comms_dispatch_due', { p_sweep_minutes: 10 }]]); assert.ok(a.full === false && a.lanes.has('welcome'));
  calls.length = 0;
  const b = await P.duePlan(admin({ data: { marker: 'r296-0473', sweep: false, lanes: [] }, error: null }), 1);
  assert.equal(calls.length, 0); assert.equal(b.full, true);
  assert.equal((await P.duePlan(admin({ data: null, error: { code: 'PGRST202' } }), 10)).full, true);
  assert.equal((await P.duePlan(admin(new Error('network')), 10)).full, true);
  assert.equal((await P.duePlan(admin({ data: { marker: 'r296-0473', sweep: false, lanes: [] }, error: { code: 'X' } }), 10)).full, true, 'an error wins over data');
});

await t('sender: every claim sits behind its lane; nothing else about a claim changed', () => {
  assert.match(FN, /import \{ anyLane, duePlan, laneOn, sweepMinutes \} from "\.\/due-plan\.mjs";/);
  assert.match(FN, /const plan = await duePlan\(admin, sweepMinutes\(Deno\.env\.get\("COMMS_FULL_SWEEP_MIN"\)\)\);/);
  assert.match(FN, /const on = \(lane: string\) => laneOn\(plan, lane\);/);
  const LANE_OF = { comms_outbox_claim: 'comms', trial_reminder_email_claim: 'trial_reminder', trial_retention_email_claim: 'trial_retention',
    trial_followup_email_claim: 'trial_retention', assign_notify_claim: 'assign_notify', task_wa_claim: 'task_wa', delivery_reminder_claim: 'delivery_reminder',
    vendor_request_claim: 'vendor_request', vendor_flow_claim: 'vendor_request', vendor_bill_reminder_claim: 'vendor_bill', runsheet_reminder_claim: 'runsheet',
    staff_email_claim: 'staff_email', staff_update_claim: 'staff_update', cantwork_email_claim: 'cantwork', enquiry_reply_claim: 'enquiry_reply',
    helm_notice_outbox_claim: 'helm_notice' };
  // every claim the handler makes itself: one call each, and the same statement names its lane before the call
  const claims = [...FN.matchAll(/admin\.rpc\("([a-z_]+_claim)"/g)].map((m) => m[1]);
  assert.deepEqual([...claims].sort(), [...Object.keys(LANE_OF), 'eve_reminder_claim'].sort(), 'the claims of the handler (a new claim needs a lane here + in 0473)');
  for (const [fn, lane] of Object.entries(LANE_OF)) {
    const line = FN.split('\n').find((l) => l.includes('admin.rpc("' + fn + '"'));
    const before = line.slice(0, line.indexOf('admin.rpc("' + fn + '"'));
    assert.ok(before.includes('on("' + lane + '")'), fn + ' behind lane ' + lane + ': ' + before.trim());
    assert.ok(before.includes('NOCLAIM') || line.includes(': NOCLAIM'), fn + ' not opened -> NOCLAIM (no call)');
  }
  assert.match(FN, /!on\("eve_" \+ ch\) \|\| overBudget\(\) \? NOCLAIM : await admin\.rpc\("eve_reminder_claim", \{ p_limit: batch, p_channel: ch \}\)/);
  assert.match(FN, /if \(on\("welcome"\) && mailOn && !overBudget\(\) && welcomeLaneOn\(/);
  // lanes used in the handler = the lanes the helper knows = the lanes 0473 answers
  const used = new Set([...FN.matchAll(/\bon\("([a-z_]+)"\)/g)].map((m) => m[1])); used.add('eve_email'); used.add('eve_whatsapp');
  assert.deepEqual([...used].sort(), [...P.LANES].sort());
  const sqlLanes = [...SQL.matchAll(/^\s+\('([a-z_]+)',\s+'[a-z_]+',\s+'/gm)].map((m) => m[1]);
  assert.deepEqual([...sqlLanes].sort(), [...P.LANES].sort(), '0473 lanes = sender lanes');
  // the replay ledger is read whenever anything is opened; the file clean-ups run with the full sweep; the heartbeat is written on every run
  assert.match(FN, /const sentBefore = anyLane\(plan\) \? await ledgerOpen\(admin\) : new Set<string>\(\);/);
  assert.equal((FN.match(/if \(plan\.full && !overBudget\(\)\) \{/g) || []).length, 2);
  assert.match(FN, /await beat\(admin, mailOn \? "ok" : "no_provider", \{ \.\.\.counts, replayed: sentBefore\.size, full_run: plan\.full \? 1 : 0, lanes_due: plan\.full \? 0 : plan\.lanes\.size \}\);/);
  // the claim / mark / send code itself is untouched: the same RPC arguments as before
  assert.match(FN, /await admin\.rpc\("comms_outbox_claim", \{ p_limit: batch \}\)/);
  assert.match(FN, /await admin\.rpc\("vendor_request_claim", \{ p_limit: batch, p_channel: "email" \}\)/);
  assert.ok(!/rpc\("comms_dispatch_due"/.test(FN), 'the call lives in due-plan.mjs only');
});

await t('migration + APPLY: ASCII, additive, paste-safe, service role only, fail open; APPLY = the migration + 5 checks', () => {
  for (const [f, s] of [['0473', SQL], ['APPLY-0473', APPLY]]) assert.ok(/^[\x09\x0a\x0d\x20-\x7e]*$/.test(s), f + ' ASCII');
  assert.ok(!/\b(drop|truncate|delete\s+from|alter\s+table\s+\S+\s+drop|unschedule)\b/i.test(SQL.replace(/^\s*--.*$/gm, '')), 'nothing dropped / deleted');
  assert.ok(!/\bupdate\s+public\.(?!comms_dispatch_state\b)/i.test(SQL), 'the only table written is the clock row');
  assert.ok(!/\binsert\s+into\s+public\.(?!comms_dispatch_state\b|helm_schema_markers\b)/i.test(SQL));
  assert.ok(!/\bcreate\s+(temp|temporary)\s+table\b/i.test(SQL + APPLY));
  for (const l of (SQL + APPLY).split('\n').filter((x) => /^\s*--/.test(x))) assert.ok(!/['";]/.test(l), 'paste-safe comment: ' + l);
  assert.match(SQL, /create table if not exists public\.comms_dispatch_state/);
  assert.match(SQL, /alter table public\.comms_dispatch_state enable row level security;/);
  assert.match(SQL, /create or replace function public\.comms_dispatch_due\(p_sweep_minutes integer default 10\)\s+returns jsonb language plpgsql volatile security definer set search_path = ''/);
  assert.match(SQL, /if coalesce\(auth\.jwt\(\) ->> 'role', ''\) <> 'service_role' then\s+raise exception 'not authorized' using errcode = '42501';/);
  assert.match(SQL, /exception when others then\s+v_hit := true;/, 'a queue whose check fails is named (fail open)');
  assert.match(SQL, /if to_regclass\('public\.' \|\| q\.tbl\) is null then\s+v_hit := true;/, 'a missing queue table is named');
  assert.match(SQL, /grant execute on function public\.comms_dispatch_due\(integer\) to service_role/);
  assert.ok(!/grant[^;]*to (anon|authenticated)/i.test(SQL));
  assert.match(SQL, /'marker', 'r296-0473'/); assert.match(SQL, /values \(473, '0473_r296_dispatch_due'\)/);
  assert.match(APPLY, /^-- APPLY-0473 /); assert.ok(APPLY.includes(SQL.trim()), 'APPLY carries the migration unchanged');
  assert.match(APPLY, /\nbegin;\n/); assert.match(APPLY, /\ncommit;\n$/);
  assert.equal((APPLY.match(/^\s*\('0[1-5] /gm) || []).length, 5);
});

await t('wiring: MANIFEST once (last), DB suite + APPLY in run-all, edge test + DB test cover every lane', () => {
  assert.equal((MF.match(/^forward  supabase\/migrations\/0473_r296_dispatch_due\.sql$/gm) || []).length, 1);
  assert.ok(MF.trimEnd().endsWith('forward  supabase/migrations/0473_r296_dispatch_due.sql') || /0473_r296_dispatch_due\.sql\n(#|forward  supabase\/migrations\/04(7[4-9]|[89]))/.test(MF));
  assert.match(RA, /run "r296-dispatch-due-0473" "R296-DISPATCH-DUE-0473: ALL PASS \\\(16\/16\\\)" psql -q -f tests\/db\/r296-dispatch-due-0473\.sql/);
  assert.match(RA, /run "r296-apply-0473" "APPLY-0473: ALL OK"/); assert.match(RA, /\[ "\$n" = 5 \]/);
  for (const l of P.LANES) { assert.ok(EDGE.includes(l + ':') || EDGE.includes('"' + l + '"'), 'edge test lane ' + l); assert.ok(DBT.includes("('" + l + "'"), 'db test lane ' + l); }
  const pkg = JSON.parse(rd('package.json'));
  assert.ok(pkg.scripts.test.includes('node test/r296-dispatch-due.test.mjs'));
});

if (process.exitCode) console.error('r296-dispatch-due: FAILED'); else console.log('r296-dispatch-due: ' + n + ' passed');
