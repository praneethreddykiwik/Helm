// r282-trial-files.test.mjs - R282 (0463): the automatic clean-up of uploaded files of free-trial studios whose data the trial
// deletion has ALREADY deleted. planFileRemovals re-checks every row (defence in depth: uuid studio id, allowlisted bucket,
// name under <studio id>/, first folder exactly the studio id, no "..", never the template / sample master), batches of <= 100
// per bucket; removeTrialFiles removes ONLY planned names and records removed / left per studio; SQL 0463 + APPLY + MANIFEST +
// run-all wiring; the allowlist is the same in SQL and JS; HQ wording; legal pages + runbook say "automatically".
// The database side: tests/db/r282-trial-files-0463.sql (39 checks on a local cluster); the dispatcher: tests/edge/r282-trial-files.test.ts.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { planFileRemovals, checkFileRow, removeTrialFiles, removedNames, TRIAL_FILE_BUCKETS, SAMPLE_ORG_ID, SAMPLE_MASTER_ID, REMOVE_BATCH }
  from '../supabase/functions/comms-dispatch/trial-files.mjs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0463_r282_trial_files_cleanup.sql'), AP = rd('supabase/APPLY-0463.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh'), CHK = rd('supabase/CHECK-PROD-MIGRATIONS.sql');
const IDX = rd('supabase/functions/comms-dispatch/index.ts'), MOD = rd('supabase/functions/comms-dispatch/trial-files.mjs');
const J = rd('public/hq.js'), H = rd('public/hq.html'), D = rd('public/hq-demo.js'), RB = rd('supabase/TRIAL-DELETION-RUNBOOK.md');
const PRIV = rd('public/privacy.html'), DEL = rd('public/data-deletion.html');
let n = 0;
const tests = [];
const t = (name, fn) => tests.push([name, fn]);
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
const body = (src, fn) => { const i = src.indexOf('function public.' + fn + '('); assert.ok(i > 0, fn); return src.slice(i, src.indexOf('end $$;', i)); };

const ORG = 'd0000000-0000-4000-8000-000000000463', ORG2 = 'd0000000-0000-4000-8000-000000000464', OTHER = 'e0000000-0000-4000-8000-000000000001';
const row = (bucket, name, org = ORG) => ({ org_id: org, bucket, name });

// ---- planFileRemovals: the re-check -------------------------------------------------------------------------------------------------
t('plan: good rows in every allowlisted bucket are planned, grouped by bucket, counted per studio', () => {
  const rows = TRIAL_FILE_BUCKETS.map((b) => row(b, ORG + '/e1/' + b + '.png')).concat([row('event-docs', ORG2 + '/e/a.pdf', ORG2)]);
  const p = planFileRemovals(rows);
  assert.equal(p.planned, 8); assert.equal(p.refused, 0);
  assert.deepEqual(p.perOrg, { [ORG]: 7, [ORG2]: 1 });
  assert.deepEqual(p.batches.map((b) => b.bucket).sort(), [...TRIAL_FILE_BUCKETS].sort());
  assert.deepEqual(p.batches.find((b) => b.bucket === 'event-docs').names, [ORG + '/e1/event-docs.png', ORG2 + '/e/a.pdf']);
});
t('plan: the allowlist is exactly the 7 studio-upload buckets (no helm-manual, no upload-quarantine)', () => {
  assert.deepEqual([...TRIAL_FILE_BUCKETS], ['booklet-snapshots', 'chat-media', 'event-docs', 'invite-media', 'member-avatars', 'task-proof', 'vendor-invoices']);
  assert.ok(Object.isFrozen(TRIAL_FILE_BUCKETS));
  assert.equal(TRIAL_FILE_BUCKETS.length, 7);
});
t('plan: tampered rows are refused and counted, never planned', () => {
  const bad = [
    row('helm-manual', ORG + '/m.pdf'), row('upload-quarantine', ORG + '/q.png'), row('Chat-Media', ORG + '/x.png'), row('chat-media ', ORG + '/x.png'),
    row('chat-media', OTHER + '/x.png'),                        // another studio's folder
    row('chat-media', ORG + 'x/x.png'), row('chat-media', ORG + '-copy/x.png'),   // look-alikes
    row('chat-media', 'otherorg/' + ORG + '/x.png'),            // nested
    row('chat-media', '/' + ORG + '/x.png'),                    // leading slash
    row('chat-media', ORG + '/../' + OTHER + '/x.png'), row('chat-media', ORG + '/a..b/x.png'),   // ".." anywhere
    row('chat-media', ORG + '/./x.png'), row('chat-media', ORG + '//x.png'), row('chat-media', ORG + '/a/'),   // "." / empty folders
    row('chat-media', ORG + '/a\\b.png'), row('chat-media', ORG + '/a\nb.png'), row('chat-media', ORG + '/a\u0000.png'),
    row('chat-media', ORG + '/'), row('chat-media', ORG), row('chat-media', ''), row('chat-media', ORG + '/' + 'x'.repeat(1100)),
    row('chat-media', ORG.toUpperCase() + '/x.png', ORG.toUpperCase()),   // capitals (Postgres writes lower case)
    row('chat-media', SAMPLE_ORG_ID + '/x.png', SAMPLE_ORG_ID), row('chat-media', SAMPLE_MASTER_ID + '/x.png', SAMPLE_MASTER_ID),
    row('chat-media', 'nope/x.png', 'nope'), row('chat-media', ORG + '/x.png', ORG + ' '),
    { org_id: ORG, bucket: 'chat-media', name: 42 }, { org_id: ORG, bucket: null, name: ORG + '/x.png' }, { bucket: 'chat-media', name: ORG + '/x.png' },
    null, 'text', 7,
  ];
  const p = planFileRemovals(bad);
  assert.equal(p.planned, 0); assert.equal(p.refused, bad.length); assert.deepEqual(p.batches, []); assert.deepEqual(p.perOrg, {});
  for (const b of bad) assert.equal(checkFileRow(b), null, JSON.stringify(b));
});
t('plan: a row claiming studio A but naming studio B is refused (the name must start with its own studio id)', () => {
  assert.equal(checkFileRow(row('chat-media', ORG2 + '/x.png', ORG)), null);
  assert.deepEqual(checkFileRow(row('chat-media', ORG + '/x.png', ORG)), { org: ORG, bucket: 'chat-media', name: ORG + '/x.png' });
});
t('plan: mixed good + bad keeps only the good; duplicates planned once', () => {
  const rows = [row('chat-media', ORG + '/a.png'), row('chat-media', ORG + '/a.png'), row('helm-manual', ORG + '/a.png'), row('chat-media', ORG + 'x/a.png')];
  const p = planFileRemovals(rows);
  assert.equal(p.planned, 1); assert.equal(p.refused, 2); assert.deepEqual(p.batches, [{ bucket: 'chat-media', names: [ORG + '/a.png'] }]);
});
t('plan: batches hold at most 100 names of one bucket (250 -> 100 + 100 + 50)', () => {
  const rows = Array.from({ length: 250 }, (_, i) => row('chat-media', ORG + '/c/' + i + '.png'));
  const p = planFileRemovals(rows);
  assert.equal(REMOVE_BATCH, 100);
  assert.deepEqual(p.batches.map((b) => b.names.length), [100, 100, 50]);
  assert.ok(p.batches.every((b) => b.bucket === 'chat-media'));
  assert.equal(new Set(p.batches.flatMap((b) => b.names)).size, 250);
});
t('plan: a custom allowlist is honoured (and an empty / missing one refuses everything)', () => {
  assert.equal(planFileRemovals([row('chat-media', ORG + '/a.png')], ['event-docs']).planned, 0);
  assert.equal(planFileRemovals([row('chat-media', ORG + '/a.png')], []).planned, 0);
  assert.equal(planFileRemovals([row('chat-media', ORG + '/a.png')], null).planned, 0);
  assert.deepEqual(planFileRemovals(null), { batches: [], perOrg: {}, planned: 0, refused: 0 });
});
t('removedNames: only names of the batch count, whatever Storage answers', () => {
  assert.deepEqual(removedNames(['a', 'b'], [{ name: 'a' }, { name: 'zzz' }, null, { name: 3 }]), ['a']);
  assert.deepEqual(removedNames(['a'], null), []);
});

// ---- removeTrialFiles: removes only the plan, marks per studio, never throws ----------------------------------------------------------
function fakeAdmin({ due, dueErr, removeErr = {}, keep = new Set(), throwRemove = false, empty = { data: 0, error: null } }) {
  const calls = { rpc: [], remove: [], mark: [] };
  return {
    calls,
    rpc: async (name, args) => {
      calls.rpc.push(name);
      if (name === 'trial_retention_files_mark_empty') { assert.equal(args, undefined, 'no arguments'); if (empty === 'throw') throw new Error('x'); return empty; }
      if (name === 'trial_retention_files_due') return dueErr ? { data: null, error: dueErr } : { data: due, error: null };
      if (name === 'trial_retention_files_mark') { calls.mark.push(args); return { data: true, error: null }; }
      return { data: null, error: null };
    },
    storage: { from: (bucket) => ({ remove: async (names) => {
      calls.remove.push({ bucket, names: names.slice() });
      if (throwRemove) throw new Error('network');
      if (removeErr[bucket]) return { data: null, error: removeErr[bucket] };
      return { data: names.filter((x) => !keep.has(x)).map((x) => ({ name: x })), error: null };
    } }) },
  };
}
t('run: removes ONLY planned names; marks removed + left per studio', async () => {
  const good = [row('chat-media', ORG + '/a.png'), row('event-docs', ORG + '/b.pdf'), row('invite-media', ORG2 + '/c.png', ORG2)];
  const a = fakeAdmin({ due: [...good, row('helm-manual', ORG + '/m.pdf'), row('chat-media', OTHER + '/x.png')], keep: new Set([ORG + '/b.pdf']) });
  const r = await removeTrialFiles(a);
  assert.deepEqual(a.calls.remove.flatMap((c) => c.names).sort(), good.map((g) => g.name).sort());
  assert.ok(a.calls.remove.every((c) => TRIAL_FILE_BUCKETS.includes(c.bucket)));
  assert.deepEqual(a.calls.mark.sort((x, y) => x.p_org.localeCompare(y.p_org)), [{ p_org: ORG, p_removed: 1, p_left: 1 }, { p_org: ORG2, p_removed: 1, p_left: 0 }]);
  assert.deepEqual({ due: r.due, planned: r.planned, refused: r.refused, removed: r.removed, left: r.left, studios: r.studios, marked: r.marked, failed: r.failed },
    { due: 5, planned: 3, refused: 2, removed: 2, left: 1, studios: 2, marked: 2, failed: 0 });
});
t('run: a Storage error / throw -> those files left for the next run, still marked, never throws', async () => {
  const a = fakeAdmin({ due: [row('chat-media', ORG + '/a.png'), row('event-docs', ORG + '/b.pdf')], removeErr: { 'chat-media': { statusCode: '500' } } });
  const r = await removeTrialFiles(a);
  assert.equal(r.failed, 1); assert.equal(r.removed, 1); assert.equal(r.errors.length, 1);
  assert.deepEqual(a.calls.mark, [{ p_org: ORG, p_removed: 1, p_left: 1 }]);
  const b = fakeAdmin({ due: [row('chat-media', ORG + '/a.png')], throwRemove: true });
  const r2 = await removeTrialFiles(b);
  assert.equal(r2.failed, 1); assert.deepEqual(b.calls.mark, [{ p_org: ORG, p_removed: 0, p_left: 1 }]);
});
t('run: nothing due, an older database (function missing), a refused call, a throwing client -> no remove, no mark', async () => {
  for (const o of [{ due: [] }, { due: null }, { dueErr: { code: 'PGRST202' } }, { dueErr: { code: '42883' } }, { dueErr: { code: '42501' } }]) {
    const a = fakeAdmin(o); const r = await removeTrialFiles(a);
    assert.equal(a.calls.remove.length, 0); assert.equal(a.calls.mark.length, 0);
    assert.equal(r.errors.length, o.dueErr && o.dueErr.code === '42501' ? 1 : 0, JSON.stringify(o));
  }
  const r = await removeTrialFiles({ rpc: () => { throw new Error('x'); } });
  assert.equal(r.errors.length, 2, 'mark_empty + due both reported, never thrown');
});
t('run: studios due but with no file left are recorded first (mark_empty), then the list; it removes nothing itself', async () => {
  const a = fakeAdmin({ due: [], empty: { data: 3, error: null } });
  const r = await removeTrialFiles(a);
  assert.deepEqual(a.calls.rpc, ['trial_retention_files_mark_empty', 'trial_retention_files_due'], 'mark_empty before the list');
  assert.equal(r.empty, 3); assert.equal(a.calls.remove.length, 0); assert.equal(a.calls.mark.length, 0); assert.equal(r.errors.length, 0);
  // with files due: mark_empty first, then the usual remove + mark
  const b = fakeAdmin({ due: [row('chat-media', ORG + '/a.png')], empty: { data: 1, error: null } });
  const rb = await removeTrialFiles(b);
  assert.equal(b.calls.rpc[0], 'trial_retention_files_mark_empty'); assert.equal(rb.empty, 1); assert.equal(rb.removed, 1);
  assert.deepEqual(b.calls.mark, [{ p_org: ORG, p_removed: 1, p_left: 0 }]);
  // an older database without the function: skipped quietly; other errors / a throw: reported, the run goes on
  for (const [empty, nErr] of [[{ data: null, error: { code: 'PGRST202' } }, 0], [{ data: null, error: { code: '42883' } }, 0],
                               [{ data: null, error: { code: '42501' } }, 1], ['throw', 1], [{ data: 'x', error: null }, 0], [{ data: -4, error: null }, 0]]) {
    const c = fakeAdmin({ due: [row('chat-media', ORG + '/a.png')], empty });
    const rc = await removeTrialFiles(c);
    assert.equal(rc.errors.length, nErr, JSON.stringify(empty)); assert.equal(rc.empty, 0); assert.equal(rc.removed, 1, 'the clean-up still runs');
  }
});
t('run: over the time budget -> stops between Storage calls (the rest stays for the next run)', async () => {
  const due = Array.from({ length: 150 }, (_, i) => row('chat-media', ORG + '/c/' + i + '.png'));
  const a = fakeAdmin({ due }); let calls = 0;
  const r = await removeTrialFiles(a, { overBudget: () => calls++ >= 1 });
  assert.equal(a.calls.remove.length, 1); assert.equal(r.removed, 100);
  assert.deepEqual(a.calls.mark, [{ p_org: ORG, p_removed: 100, p_left: 50 }]);
});

t('run: a full list (limit reached) counts again, so a studio with more files is never recorded as 0 left', async () => {
  // limit 3: ORG2 has 5 files, only 2 came in the first list; Storage removes them; the second (read-only) list still shows 3
  const first = [row('chat-media', ORG + '/a.png'), row('chat-media', ORG2 + '/1.png', ORG2), row('chat-media', ORG2 + '/2.png', ORG2)];
  const second = [row('chat-media', ORG2 + '/3.png', ORG2), row('chat-media', ORG2 + '/4.png', ORG2), row('chat-media', ORG2 + '/5.png', ORG2)];
  let k = 0; const calls = { remove: [], mark: [] };
  const admin = { rpc: async (name, args) => {
      if (name === 'trial_retention_files_mark_empty') return { data: 0, error: null };
      if (name === 'trial_retention_files_due') { assert.equal(args.p_limit, 3); return { data: k++ === 0 ? first : second, error: null }; }
      calls.mark.push(args); return { data: true, error: null }; },
    storage: { from: (bucket) => ({ remove: async (names) => { calls.remove.push(names.slice()); return { data: names.map((name) => ({ name })), error: null }; } }) } };
  const r = await removeTrialFiles(admin, { limit: 3 });
  assert.equal(k, 2, 'listed twice (the second is read only)');
  assert.deepEqual(calls.remove.flat().sort(), first.map((x) => x.name).sort(), 'removes only the first plan');
  assert.deepEqual(calls.mark.sort((x, y) => x.p_org.localeCompare(y.p_org)), [{ p_org: ORG, p_removed: 1, p_left: 0 }, { p_org: ORG2, p_removed: 2, p_left: 3 }]);
  assert.equal(r.left, 3);
  // the second list fails: the last studio is still kept on the list (left >= 1)
  let j = 0; const marks = [];
  const admin2 = { rpc: async (name, args) => {
      if (name === 'trial_retention_files_mark_empty') return { data: 0, error: null };
      if (name === 'trial_retention_files_due') return j++ === 0 ? { data: first, error: null } : { data: null, error: { code: '57014' } };
      marks.push(args); return { data: true, error: null }; },
    storage: { from: () => ({ remove: async (names) => ({ data: names.map((name) => ({ name })), error: null }) }) } };
  await removeTrialFiles(admin2, { limit: 3 });
  assert.deepEqual(marks.sort((x, y) => x.p_org.localeCompare(y.p_org)), [{ p_org: ORG, p_removed: 1, p_left: 0 }, { p_org: ORG2, p_removed: 2, p_left: 1 }]);
});

// ---- static: module, dispatcher wiring, SQL, APPLY, MANIFEST, run-all ---------------------------------------------------------------
t('module: no imports, no network, no database writes except the three RPCs and storage remove', () => {
  assert.doesNotMatch(MOD, /^\s*import\s/m);
  assert.doesNotMatch(MOD, /fetch\(|Deno\.|\.from\(['"][a-z_]+['"]\)\.(delete|update|insert|upsert)/);
  assert.deepEqual([...new Set([...MOD.matchAll(/admin\.rpc\("([a-z_]+)"/g)].map((m) => m[1]))], ['trial_retention_files_mark_empty', 'trial_retention_files_due', 'trial_retention_files_mark']);
  assert.equal((MOD.match(/\.remove\(/g) || []).length, 1);
  assert.match(MOD, /admin\.storage\.from\(b\.bucket\)\.remove\(b\.names\.slice\(\)\)/);
});
t('dispatcher: one step after the retention mails, guarded by overBudget, try / catch, counts-only log, report on errors', () => {
  const i = IDX.indexOf('// R282 (0463): uploaded files'), j = IDX.indexOf('// 0132: "you\'ve been assigned');
  assert.ok(i > IDX.indexOf('"trial_retention_email_mark"') && j > i, 'after the retention mails, before the next lane');
  const step = IDX.slice(i, j);
  assert.match(step, /if \(plan\.full && !overBudget\(\)\) \{[^\n]*\n\s+try \{/);   // R296 (0473): with the full sweep, still guarded by overBudget
  assert.match(step, /const f = await removeTrialFiles\(admin, \{ overBudget \}\);/);
  assert.match(step, /log\.error\("trial files step failed", errTag\(e\)\); report\.error\(e\);/);
  assert.match(step, /report\.fail\("trial_files_refused"\)/);
  assert.match(step, /\} catch \(e\) \{ log\.error\("trial files step failed", errTag\(e\)\); report\.error\(e\); \}/);
  assert.doesNotMatch(step, /org_id|\.name|f\.errors\[0\]\.message/);
  assert.match(IDX, /import \{ removeTrialFiles \} from "\.\/trial-files\.mjs";/);
  assert.equal((IDX.match(/\.remove\(/g) || []).length, 0, 'the dispatcher itself never calls remove()');
});
t('SQL 0463: ASCII, STOPs first, additive only (add column if not exists; no drop / delete / truncate / create table)', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII only');
  for (const s of ['0184 (free-trial retention tables)', '0461 (HQ free-trial deletion list)', 'storage.objects is missing']) assert.ok(SQL.includes(s), s);
  const code = SQL.replace(/--.*$/gm, '');
  assert.doesNotMatch(code, /\bdrop\s+(table|function|trigger|policy|column|index)\b|\bdelete\s+from\b|\btruncate\b|\bcreate\s+table\b|\binsert\s+into\s+public\.(?!helm_schema_markers)/i);
  assert.deepEqual([...code.matchAll(/alter table ([\w.]+) add column if not exists (\w+) (\w+)/g)].map((m) => m.slice(1).join(' ')),
    ['public.trial_retention_schedule files_removed integer', 'public.trial_retention_schedule files_left integer', 'public.trial_retention_schedule files_checked_at timestamptz']);
  assert.equal((code.match(/alter table/g) || []).length, 3);
  assert.doesNotMatch(SQL.replace(/--.*$/gm, '').replace(/search_path = ''/g, ''), /''/, 'no doubled quotes');
});
t('SQL 0463: files_due = switch on + deleted + already_deleted + not template / sample + allowlist + exact first folder (no LIKE)', () => {
  const b = body(SQL, 'trial_retention_files_due');
  assert.match(b, /if not coalesce\(cfg\.delete_enabled, false\) then return; end if;/);
  assert.match(b, /where s\.status = 'deleted'/);
  assert.match(b, /and public\._trial_retention_block\(s\.org_id\) = 'already_deleted';/);
  assert.match(b, /and s\.org_id <> '00000000-0000-4000-8000-000000000001'::uuid/);
  assert.match(b, /and not coalesce\(o\.is_sample_master, false\)/);
  assert.match(b, /join storage\.objects so on split_part\(so\.name, '\/', 1\) = x\.id::text/);
  assert.doesNotMatch(b, /\blike\b|\bilike\b|~|starts_with|left\(/i);
  const list = /so\.bucket_id in \(([^)]+)\)/.exec(b)[1].split(',').map((s) => s.trim().replace(/'/g, ''));
  assert.deepEqual(list, [...TRIAL_FILE_BUCKETS], 'SQL allowlist = JS allowlist');
  assert.match(SQL, /returns table\(org_id uuid, bucket text, name text\)\nlanguage plpgsql stable security definer set search_path = '' as \$\$/);
});
t('SQL 0463: files_mark touches only the three columns on deleted rows', () => {
  const b = body(SQL, 'trial_retention_files_mark');
  assert.match(b, /update public\.trial_retention_schedule t\n\s+set files_removed = coalesce\(t\.files_removed, 0\) \+ greatest\(0, least\(coalesce\(p_removed, 0\), 1000000\)\),\n\s+files_left = greatest\(0, least\(coalesce\(p_left, 0\), 1000000\)\),\n\s+files_checked_at = now\(\)\n\s+where t\.org_id = p_org and t\.status = 'deleted';/);
  assert.equal((b.match(/\bupdate\b/gi) || []).length, 1);
  assert.match(SQL, /returns boolean language plpgsql volatile security definer set search_path = '' as \$\$/);
});
t('SQL 0463: mark_empty - same filters as files_due, only files_left = 0 + files_checked_at, only when no file is left; switch off = 0', () => {
  const b = body(SQL, 'trial_retention_files_mark_empty');
  assert.match(SQL, /function public\.trial_retention_files_mark_empty\(\)\nreturns integer language plpgsql volatile security definer set search_path = '' as \$\$/);
  assert.match(b, /if not coalesce\(cfg\.delete_enabled, false\) then return 0; end if;/);
  assert.match(b, /update public\.trial_retention_schedule t\n\s+set files_left = 0,\n\s+files_checked_at = now\(\)\n\s+from public\.organizations o\n/);
  assert.equal((b.match(/\bupdate\b/gi) || []).length, 1);
  for (const f of ["and t.status = 'deleted'", "and t.org_id <> '00000000-0000-4000-8000-000000000001'::uuid", 'and not coalesce(o.is_sample_master, false)',
                   "and public._trial_retention_block(t.org_id) = 'already_deleted'",
                   "and (t.files_checked_at is null or coalesce(t.files_left, 1) > 0 or t.files_checked_at < now() - interval '1 day')",
                   "and split_part(so.name, '/', 1) = t.org_id::text"]) assert.ok(b.includes(f), f);
  assert.match(b, /and not exists \(select 1 from storage\.objects so/);
  const list = /so\.bucket_id in \(([^)]+)\)/.exec(b)[1].split(',').map((s) => s.trim().replace(/'/g, ''));
  assert.deepEqual(list, [...TRIAL_FILE_BUCKETS], 'SQL allowlist = JS allowlist');
  assert.doesNotMatch(b.replace(/--.*$/gm, ''), /\bdelete\b|\btruncate\b|\binsert\b|files_removed|\bstatus =(?! 'deleted')/i);
});
t('SQL 0463: grants - revoked from public / anon / authenticated, granted to service_role only; HQ list untouched, helper only', () => {
  assert.match(SQL, /execute 'grant execute on function public\.trial_retention_files_due\(integer\) to service_role';/);
  assert.match(SQL, /execute 'grant execute on function public\.trial_retention_files_mark\(uuid,integer,integer\) to service_role';/);
  assert.match(SQL, /execute 'grant execute on function public\.trial_retention_files_mark_empty\(\) to service_role';/);
  assert.match(SQL, /'public\.trial_retention_files_mark_empty\(\)', 'public\._r461_row/);
  assert.equal((SQL.match(/grant execute/g) || []).length, 3);
  assert.doesNotMatch(SQL, /to authenticated|to anon/);
  assert.doesNotMatch(SQL, /function public\.hq_trial_deletion_list\(/, 'the HQ list call (and its gate) is not re-issued');
  const r = body(SQL, '_r461_row');
  assert.match(r, /'files_removed', case when v_state = 'deleted' then sch\.files_removed end/);
  assert.match(r, /'files_checked_at', case when v_state = 'deleted' then sch\.files_checked_at end/);
  assert.doesNotMatch(r, /owner_email|contact_email|phone|studio_account|profiles|auth\.users/i);
});
t('APPLY-0463 = header + begin + the migration + 6 CHECK rows + commit; MANIFEST, checker, run-all wired', () => {
  assert.ok(AP.includes(SQL), 'APPLY carries the migration unchanged');
  assert.match(AP, /^-- APPLY-0463 [^\n]*\n(?:-- [^\n]*\n){2,10}begin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.match(AP, /\ncommit;\n$/);
  assert.equal((AP.match(/^\s+\('0\d /gm) || []).length, 6);
  const grid = AP.slice(AP.indexOf('-- ---- CHECK'));
  assert.doesNotMatch(grid, /''/, 'no doubled quotes in the CHECK grid');
  assert.match(MAN, /\nforward  supabase\/migrations\/0463_r282_trial_files_cleanup\.sql\n/);
  assert.ok(MAN.indexOf('0462_r282_hq_today_and_find.sql') < MAN.indexOf('0463_r282_trial_files_cleanup.sql'));
  assert.match(CHK, /\('0463_r282_trial_files_cleanup', 'fn', 'public', 'trial_retention_files_due', 'integer'\)/);
  assert.match(CHK, /\('0463_r282_trial_files_cleanup', 'col', 'public\.trial_retention_schedule', 'files_checked_at', null\)/);
  assert.match(RUN, /run "r282-trial-files-0463" "R282-TRIAL-FILES-0463: ALL PASS \\\(39\/39\\\)" psql -q -f tests\/db\/r282-trial-files-0463\.sql/);
  assert.match(RUN, /run "r282-apply-0463" "APPLY-0463: ALL OK"[^\n]*APPLY-0463\.sql[^\n]*\[ "\$n" = 6 \]/);
  assert.ok(RUN.indexOf('r282-apply-0462') < RUN.indexOf('r282-trial-files-0463'));
});

// ---- HQ + wording ----------------------------------------------------------------------------------------------------------------------
t('HQ: "Files: X removed automatically, Y left" with the last check; no "remove by hand" left; CSP-safe (el() only)', () => {
  const cx = { String, Number, Date, isNaN, isFinite }; vm.createContext(cx);
  vm.runInContext([fnSrc(J, 'num'), fnSrc(J, 'int'), fnSrc(J, 'date'), fnSrc(J, 'hhmm'), fnSrc(J, 'dateTime'), fnSrc(J, 'tdFilesText'), 'this.f = tdFilesText;'].join('\n'), cx);
  assert.match(cx.f({ state: 'deleted', files_removed: 7, files_left: 0, files_checked_at: '2026-12-09T08:35:00Z' }), /^Files: 7 removed automatically, 0 left · checked 9 Dec 2026, 2:05\s?pm$/i);
  assert.match(cx.f({ state: 'deleted', files_removed: 7, files_left: 2, files_checked_at: '2026-12-09T08:35:00Z' }, true), /^7 removed automatically, 2 left · checked /);
  assert.equal(cx.f({ state: 'deleted', files_left: 3 }), 'Files: 3 left, not checked by the automatic removal yet');
  assert.equal(cx.f({ state: 'deleted', files_left: 0 }), '');
  assert.equal(cx.f({ state: 'scheduled', files_left: 3 }), '');
  assert.doesNotMatch(J, /still to remove by hand|Files to remove by hand/);
  assert.match(J, /el\("td", null, \[tdDeletedText\(x\) \|\| "—", tdFilesText\(x\) \? el\("div", \{ cls: "muted", text: tdFilesText\(x\) \}\) : null\]\)/);
  assert.match(J, /\["Uploaded files", tdFilesText\(x, true\) \|\| null\]/);
  assert.match(J, /its uploaded files are removed automatically soon after/);
  assert.match(D, /files_removed: 37, files_checked_at: ago\(4\.9\)/);
  assert.match(H, /<script src="hq\.js\?v=56"><\/script>/); assert.match(J, /hq-demo\.js\?v=11/);
});
t('legal pages + runbook: uploaded files are deleted automatically with the data, normally within a day', () => {
  const s = "Uploaded files (photos, documents and other attachments) are deleted automatically together with the data, normally within a day.";
  for (const [name, h] of [['privacy', PRIV], ['data-deletion', DEL]]) {
    assert.ok(h.includes(s), name);
    assert.doesNotMatch(h, /removed by our team/, name);
    // privacy: new date since the data moved to Mumbai (21 Dec 2026)
    assert.match(h, name === 'privacy' ? /Last updated: <time datetime="2026-12-21">December 21, 2026<\/time>/ : /Last updated: <time datetime="2026-12-09">December 9, 2026<\/time>/, name);
  }
  assert.match(RB, /4\. \*\*Uploaded files\*\* \(automatic since R282 \/ 0463\)/);
  assert.match(RB, /\*\*Fallback check \(read-only\)\*\*/);
  assert.match(RB, /join storage\.objects o on split_part\(o\.name, '\/', 1\) = s\.org_id::text/);
  assert.doesNotMatch(RB, /The pages say "uploaded files are removed by our team"/);
});

for (const [name, fn] of tests) {
  try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; }
}
console.log(`r282-trial-files: ${n} checks OK`);
