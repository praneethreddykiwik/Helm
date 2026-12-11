// r284-chat-retention.test.mjs - R284 (0465, owner decision 10 Dec 2026: "Studio opts in"), no database:
//  * 0465 + APPLY-0465 are additive, ASCII, paste-safe (no doubled quotes but search_path, no temp tables / session state),
//    MANIFEST / run-all / package wired;
//  * the comms-dispatch module chat-files.mjs with a FAKE Supabase client: only chat-media, only the studio's own folder, only
//    names the database accepted BEFORE the delete, <= 100 per Storage call, 'removed' / 'failed' recorded AFTER, gone rows
//    recorded only, hostile rows refused, errors never throw, the time budget stops cleanly;
//  * index.ts runs the step inside try / catch, counts only in the log;
//  * UI: the Settings card (admins only, hidden without 0465), the confirm text, the chat shows "File removed after N days",
//    the bell link, the page tour, the Settings search words.
// The database side: tests/db/r284-chat-retention-0465.sql.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { checkChatRow, planChatRemovals, removedNames, removeChatFiles, CHAT_BUCKET, REMOVE_BATCH, MAX_ROWS, SAMPLE_ORG_ID } from '../supabase/functions/comms-dispatch/chat-files.mjs';

const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const MIG = rd('supabase/migrations/0465_r284_chat_file_retention.sql'), APPLY = rd('supabase/APPLY-0465.sql');
const MF = rd('supabase/migrations/MANIFEST'), RA = rd('scripts/db-test/run-all.sh'), PK = JSON.parse(rd('package.json'));
const SA = rd('public/store-api.js'), CH = rd('public/control.html'), CS = rd('public/control-split.js'), PT = rd('public/page-tours.js');
const CHAT = rd('public/chat.html'), UI = rd('public/chat-retention-settings.js'), IDX = rd('supabase/functions/comms-dispatch/index.ts');
const MOD = rd('supabase/functions/comms-dispatch/chat-files.mjs');
let n = 0;
const pend = [];
const fails = (name, e) => { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; };
const t = (name, fn) => { try { const r = fn(); if (r && typeof r.then === 'function') pend.push(r.then(() => { n++; console.log('  ok ' + name); }, (e) => fails(name, e))); else { n++; console.log('  ok ' + name); } } catch (e) { fails(name, e); } };
const code = (s) => s.replace(/^\s*--.*$/gm, '');

const A = 'a0000000-0000-4000-8000-000000000001', B = 'b0000000-0000-4000-8000-000000000001';
const CONV = 'c0000000-0000-4000-8000-000000000001';
let seq = 0;
const uuidN = (i) => `d${String(i).padStart(7, '0')}-0000-4000-8000-000000000000`;
const row = (o) => Object.assign({ org_id: A, message_id: uuidN(++seq), bucket: 'chat-media', name: `${A}/${CONV}/f${seq}.jpg`, size_bytes: 10, days: 30, planned: false, in_storage: true }, o || {});

// a fake service-role client: rpc + storage, every call logged in order
function fakeAdmin({ due = [], accept = (org, stage, items) => items, removeOk = (names) => names, dueError = null, recordError = null, removeError = null, throwRemove = false } = {}) {
  const calls = [];
  return {
    calls,
    async rpc(fn, args) {
      calls.push({ fn, args: JSON.parse(JSON.stringify(args)) });
      if (fn === 'chat_file_retention_due') return dueError ? { data: null, error: dueError } : { data: due, error: null };
      if (fn === 'chat_file_retention_record') {
        if (recordError) return { data: null, error: recordError };
        return { data: accept(args.p_org, args.p_stage, args.p_items).map((x) => ({ message_id: x.message_id, name: x.name })), error: null };
      }
      return { data: null, error: { code: 'PGRST202' } };
    },
    storage: {
      from(bucket) {
        return {
          async remove(names) {
            calls.push({ fn: 'remove', bucket, names: names.slice() });
            if (throwRemove) throw new Error('network');
            if (removeError) return { data: null, error: removeError };
            return { data: removeOk(names).map((nm) => ({ name: nm, bucket_id: bucket })), error: null };
          },
        };
      },
    },
  };
}

// ---- SQL ---------------------------------------------------------------------------------------------------------------------------
t('0465: additive only - no drop table / column, no truncate, no row delete, ASCII, no doubled quotes but search_path', () => {
  const c = code(MIG);
  assert.doesNotMatch(c, /\bdrop\s+(table|column|schema|index|function)\b/i);
  assert.doesNotMatch(c, /\btruncate\b/i);
  assert.doesNotMatch(c, /\bdelete\s+from\b/i);
  assert.ok(/^[\x00-\x7f]*$/.test(MIG), 'ASCII');
  assert.equal(MIG.split('\n').filter((l) => l.includes("''") && !/search_path = ''/.test(l)).length, 0, 'no doubled quotes');
  assert.match(c, /insert into public\.helm_schema_markers\(num, name\) values \(465, '0465_r284_chat_file_retention'\)/);
  assert.match(c, /add column if not exists media_removed_at timestamptz/);
  assert.match(c, /create table if not exists public\.chat_file_retention/);
  assert.match(c, /check \(days in \(0, 30, 90, 365\)\)/);
  assert.match(c, /bucket = 'chat-media'/);
  assert.match(c, /split_part\(m\.media_path, '\/', 1\) = p_org::text/);
  assert.doesNotMatch(c, /media_path like|name like/i, 'never LIKE / prefix');
  assert.match(c, /interval '7 days'/);
  assert.match(c, /00000000-0000-4000-8000-000000000001/);
  assert.match(c, /chat_file_cleanup_stop/);
  // only signed-in people get the admin calls; the job calls are service role only
  assert.match(c, /grant execute on function public\.chat_file_retention_set\(integer,boolean\) to authenticated/);
  assert.match(c, /grant execute on function public\.chat_file_retention_due\(integer\) to service_role/);
  assert.doesNotMatch(c, /chat_file_retention_(due|record)\([^)]*\) to authenticated/);
  assert.match(c, /revoke all on public\.chat_file_retention from public, anon, authenticated/);
  assert.match(c, /revoke all on public\.chat_media_removals from public, anon, authenticated/);
  for (const m of c.matchAll(/create or replace function (public\.[a-z0-9_]+)\(/g)) assert.ok(m[1]);
  assert.ok(!/security definer(?! set search_path = '')/.test(c.replace(/\n\s*/g, ' ')), 'every definer has an empty search_path');
});
t('APPLY-0465: begin, lock_timeout 5s, statement_timeout, the migration verbatim, one item / ok check grid, commit', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(APPLY), 'ASCII');
  assert.match(APPLY, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.ok(APPLY.includes(MIG.trimEnd()), 'verbatim');
  assert.equal((APPLY.match(/^select item, ok from \(values$/gm) || []).length, 1);
  assert.match(APPLY, /\) v\(item, ok\) order by item;\ncommit;\n$/);
  assert.equal((APPLY.match(/^  \('0\d /gm) || []).length, 8, '8 check rows');
  assert.doesNotMatch(APPLY, /^\\/m);
  assert.doesNotMatch(APPLY, /create temp|temporary table|set session|set role/i);
  assert.match(APPLY, /STAGING first, then\s*(-- )?production/i);
  assert.equal(APPLY.split('\n').filter((l) => l.includes("''") && !/search_path = ''/.test(l)).length, 0, 'no doubled quotes');
});
t('MANIFEST lists 0465 once, after 0459 and in number order (R284 combined release: other 046x may follow), run-all runs the suite + APPLY twice, package runs this test', () => {
  const nums = [...MF.matchAll(/^forward  supabase\/migrations\/(\d{4})_/gm)].map((m) => m[1]);
  assert.equal(nums.filter((x) => x === '0465').length, 1);
  const at = nums.indexOf('0465');
  assert.ok(nums.indexOf('0459') < at && nums.slice(at + 1).every((x) => x > '0465'), 'number order around 0465');
  assert.match(RA, /run "r284-chat-retention-0465" "R284-CHAT-RETENTION-0465: ALL PASS \\\(44\/44\\\)" psql -q -f tests\/db\/r284-chat-retention-0465\.sql/);
  assert.match(RA, /run "r284-apply-0465" "APPLY-0465: ALL OK" bash -c 'for k in 1 2;/);
  assert.ok(PK.scripts.test.includes('test/r284-chat-retention.test.mjs'));
});

// ---- the edge module --------------------------------------------------------------------------------------------------------------
t('checkChatRow: a good row passes; every hostile shape is refused', () => {
  const good = row();
  assert.deepEqual(checkChatRow(good), { org: A, message: good.message_id, name: good.name, gone: false });
  const bad = [
    null, 'x', {}, row({ bucket: 'event-docs' }), row({ bucket: 'Chat-Media' }), row({ bucket: 'helm-manual' }),
    row({ org_id: SAMPLE_ORG_ID, name: `${SAMPLE_ORG_ID}/${CONV}/a.jpg` }), row({ org_id: 'a5a5a5a5-0166-4000-8000-000000000001', name: `a5a5a5a5-0166-4000-8000-000000000001/${CONV}/a.jpg` }),
    row({ name: `${B}/${CONV}/a.jpg` }), row({ name: `${A}x/${CONV}/a.jpg` }), row({ name: `${A.toUpperCase()}/${CONV}/a.jpg` }),
    row({ name: `other/${A}/${CONV}/a.jpg` }), row({ name: `${A}/${CONV}/../a.jpg` }), row({ name: `${A}/${CONV}/sub/a.jpg` }), row({ name: A }),
    row({ name: `${A}/${CONV}/a.jpg\n` }), row({ name: `${A}/${CONV}/a b.jpg` }), row({ name: `${A}\\${CONV}\\a.jpg` }),
    row({ org_id: A.toUpperCase() }), row({ message_id: 'nope' }), row({ days: 7 }), row({ days: null }),
    row({ in_storage: false, planned: false }),
  ];
  for (const b of bad) assert.equal(checkChatRow(b), null, JSON.stringify(b));
  assert.equal(checkChatRow(row({ in_storage: false, planned: true })).gone, true);
  assert.equal(CHAT_BUCKET, 'chat-media');
});
t('planChatRemovals: groups by studio, drops duplicates, counts refused, caps the rows', () => {
  const r1 = row(), r2 = row({ org_id: B, name: `${B}/${CONV}/x.jpg` }), dup = Object.assign({}, r1), gone = row({ in_storage: false, planned: true });
  const p = planChatRemovals([r1, r2, dup, gone, row({ bucket: 'event-docs' })]);
  assert.equal(p.planned, 3); assert.equal(p.refused, 1);
  assert.deepEqual(p.byOrg.get(A).remove.map((x) => x.name), [r1.name]);
  assert.deepEqual(p.byOrg.get(A).gone.map((x) => x.name), [gone.name]);
  assert.equal(p.byOrg.get(B).remove.length, 1);
  const many = Array.from({ length: MAX_ROWS + 5 }, () => row());
  const q = planChatRemovals(many);
  assert.equal(q.planned, MAX_ROWS); assert.equal(q.refused, 5);
  assert.deepEqual(removedNames(['a', 'b'], [{ name: 'a' }, { name: 'zzz' }, null, { name: 'a' }]), ['a']);
});
t('removeChatFiles: planned BEFORE, only accepted names removed from chat-media, removed AFTER', async () => {
  const r1 = row(), r2 = row(), r3 = row();
  const admin = fakeAdmin({ due: [r1, r2, r3], accept: (org, stage, items) => (stage === 'planned' ? items.filter((x) => x.name !== r2.name) : items) });
  const out = await removeChatFiles(admin);
  assert.deepEqual(admin.calls.map((c) => c.fn + (c.args ? ':' + (c.args.p_stage || '') : '')), ['chat_file_retention_due:', 'chat_file_retention_record:planned', 'remove', 'chat_file_retention_record:removed']);
  const rm = admin.calls.find((c) => c.fn === 'remove');
  assert.equal(rm.bucket, 'chat-media');
  assert.deepEqual(rm.names.sort(), [r1.name, r3.name].sort(), 'the name the database refused is never removed');
  const after = admin.calls[3].args;
  assert.equal(after.p_org, A); assert.deepEqual(after.p_items.map((x) => x.name).sort(), [r1.name, r3.name].sort());
  assert.equal(out.removed, 2); assert.equal(out.accepted, 2); assert.equal(out.recorded, 2); assert.equal(out.failed, 0); assert.equal(out.errors.length, 0);
});
t('removeChatFiles: hostile rows are never planned or removed; nothing to do = no Storage call', async () => {
  const admin = fakeAdmin({ due: [row({ bucket: 'event-docs' }), row({ name: `${B}/${CONV}/a.jpg` }), row({ org_id: SAMPLE_ORG_ID, name: `${SAMPLE_ORG_ID}/${CONV}/a.jpg` })] });
  const out = await removeChatFiles(admin);
  assert.equal(out.refused, 3); assert.equal(out.removed, 0);
  assert.ok(!admin.calls.some((c) => c.fn === 'remove' || c.fn === 'chat_file_retention_record'));
  const none = fakeAdmin({ due: [] }); await removeChatFiles(none); assert.deepEqual(none.calls.map((c) => c.fn), ['chat_file_retention_due']);
});
t('removeChatFiles: the database accepts nothing -> Storage is never called', async () => {
  const admin = fakeAdmin({ due: [row(), row()], accept: (org, stage) => (stage === 'planned' ? [] : []) });
  const out = await removeChatFiles(admin);
  assert.ok(!admin.calls.some((c) => c.fn === 'remove')); assert.equal(out.accepted, 0);
});
t('removeChatFiles: a "planned" record error -> nothing removed (fail closed)', async () => {
  const admin = fakeAdmin({ due: [row()], recordError: { code: 'XX000', message: 'boom' } });
  const out = await removeChatFiles(admin);
  assert.ok(!admin.calls.some((c) => c.fn === 'remove')); assert.equal(out.errors.length, 1);
});
t('removeChatFiles: <= 100 names per Storage call, one studio per call', async () => {
  const rows = Array.from({ length: 150 }, () => row()).concat(Array.from({ length: 30 }, (_, i) => row({ org_id: B, name: `${B}/${CONV}/b${i}.jpg` })));
  const admin = fakeAdmin({ due: rows });
  const out = await removeChatFiles(admin);
  const removes = admin.calls.filter((c) => c.fn === 'remove');
  assert.ok(removes.every((c) => c.names.length <= REMOVE_BATCH && c.bucket === 'chat-media'));
  for (const c of removes) assert.equal(new Set(c.names.map((x) => x.split('/')[0])).size, 1);
  assert.equal(out.removed, 180); assert.equal(out.studios, 2);
});
t('removeChatFiles: Storage removes only some -> the rest recorded as failed (listed again next run)', async () => {
  const r1 = row(), r2 = row();
  const admin = fakeAdmin({ due: [r1, r2], removeOk: (names) => names.filter((x) => x === r1.name) });
  const out = await removeChatFiles(admin);
  const failed = admin.calls.find((c) => c.args && c.args.p_stage === 'failed');
  assert.deepEqual(failed.args.p_items.map((x) => x.name), [r2.name]);
  assert.equal(out.removed, 1); assert.equal(out.failed, 1);
});
t('removeChatFiles: Storage error or throw -> failed recorded, never throws', async () => {
  for (const opt of [{ removeError: { message: 'denied' } }, { throwRemove: true }]) {
    const admin = fakeAdmin(Object.assign({ due: [row()] }, opt));
    const out = await removeChatFiles(admin);
    assert.equal(out.removed, 0); assert.equal(out.failed, 1); assert.equal(out.errors.length, 1);
    assert.ok(admin.calls.some((c) => c.args && c.args.p_stage === 'failed'));
  }
});
t('removeChatFiles: planned + gone rows are only recorded, never removed again', async () => {
  const g = row({ in_storage: false, planned: true });
  const admin = fakeAdmin({ due: [g] });
  const out = await removeChatFiles(admin);
  assert.ok(!admin.calls.some((c) => c.fn === 'remove'));
  assert.equal(admin.calls[1].args.p_stage, 'removed'); assert.equal(out.recorded, 1);
});
t('removeChatFiles: database without 0465 -> missing, quiet; other due error -> returned; a throwing client never throws', async () => {
  const m = await removeChatFiles(fakeAdmin({ dueError: { code: 'PGRST202' } })); assert.equal(m.missing, true); assert.equal(m.errors.length, 0);
  const e = await removeChatFiles(fakeAdmin({ dueError: { code: 'XX000' } })); assert.equal(e.errors.length, 1);
  const x = await removeChatFiles({ rpc: () => { throw new Error('down'); } }); assert.equal(x.errors.length, 1);
});
t('removeChatFiles: over the time budget -> stops before the next studio / batch', async () => {
  const admin = fakeAdmin({ due: [row(), row({ org_id: B, name: `${B}/${CONV}/z.jpg` })] });
  const out = await removeChatFiles(admin, { overBudget: () => true });
  assert.ok(!admin.calls.some((c) => c.fn === 'remove')); assert.equal(out.removed, 0);
});
t('chat-files.mjs never names another bucket, never lists / empties a folder', () => {
  const js = MOD.replace(/^\s*\/\/.*$/gm, '');
  assert.equal((js.match(/storage\.from\(/g) || []).length, 1);
  assert.match(MOD, /storage\.from\(CHAT_BUCKET\)\.remove\(/);
  assert.doesNotMatch(js, /\.list\(|emptyBucket|deleteBucket|\.move\(/);
});
t('index.ts: the step is imported, guarded by the budget and try / catch, counts only in the log', () => {
  assert.match(IDX, /import \{ removeChatFiles \} from "\.\/chat-files\.mjs";/);
  assert.match(IDX, /const c = await removeChatFiles\(admin, \{ overBudget \}\);/);
  assert.match(IDX, /\} catch \(e\) \{ log\.error\("chat files step failed", errTag\(e\)\); report\.error\(e\); \}/);
  assert.match(IDX, /log\.info\("chat files", \{ due: c\.due, planned: c\.planned, accepted: c\.accepted, removed: c\.removed, recorded: c\.recorded, failed: c\.failed, refused: c\.refused, studios: c\.studios \}\)/);
});

// ---- UI -----------------------------------------------------------------------------------------------------------------------------
t('Settings: the Chat files card (hidden until the admin view loads), its script, Data & compliance, search words, #chat-files', () => {
  assert.match(CH, /<div class="card" id="cfrCard" hidden aria-label="Chat files">/);
  for (const v of ['0', '30', '90', '365']) assert.match(CH, new RegExp(`<option value="${v}">`));
  assert.match(CH, /<option value="0">Off<\/option><option value="30">30 days<\/option><option value="90">90 days<\/option><option value="365">1 year<\/option>/);
  assert.match(CH, /<script src="chat-retention-settings\.js\?v=\d+"><\/script>/);
  assert.match(CS, /id==="cfrCard"\) return "compliance"/);
  assert.match(CS, /"#chat-files":"compliance"/);
  assert.match(CS, /kw:"gdpr dpdp export archive download privacy security chat files photos voice notes auto delete/);
  assert.match(PT, /sel: "#cfrCard", title: "Chat files"/);
  assert.match(PT, /"#chat-files": "compliance"/);
});
t('store-api: chatRetention get / preview / set (null for non-admins / old databases) + the bell opens the card', () => {
  assert.match(SA, /chatRetention: \{/);
  assert.match(SA, /rpc\("chat_file_retention_get", \{\}\)/);
  assert.match(SA, /rpc\("chat_file_retention_set", \{ p_days: \[0, 30, 90, 365\]\.indexOf\(Number\(days\)\) >= 0 \? Number\(days\) : -1, p_confirm: confirm === true \}\)/);
  assert.match(SA, /if \(ev === "chat_file_retention"\) return "control\.html#chat-files";/);
});
t('chat-retention-settings.js: confirm text, status lines, admins only (hidden without a view)', () => {
  const ctx = { console };
  vm.createContext(ctx); vm.runInContext(UI, ctx);
  const H = ctx.HelmChatRetention;
  const ask = H._askText(30, { files: 12, bytes: 5 * 1048576, first_cleanup_date: '17 Dec 2026' });
  assert.match(ask, /^Files older than 30 days in team chat will be permanently deleted\. This can't be undone\./);
  assert.match(ask, /About 12 files, 5 MB would be removed at the first clean-up on 17 Dec 2026\./);
  assert.match(ask, /Nothing is deleted for 7 days/);
  assert.match(H._askText(365, null), /older than 1 year in team chat/);
  const off = H._lines({ days: 0 }); assert.match(off.state, /^Off:/); assert.equal(off.preview, '');
  const on = H._lines({ days: 90, grace: true, first_cleanup_date: '17 Dec 2026', preview_files: 3, preview_bytes: 2048, removed_files: 0 });
  assert.match(on.state, /First clean-up on 17 Dec 2026/); assert.match(on.preview, /^About 3 files, 2 KB would be removed/);
  const held = H._lines({ days: 30, grace: false, held: 'suspended', preview_files: 1, preview_bytes: 1, removed_files: 4, removed_bytes: 3145728 });
  assert.match(held.state, /Paused/); assert.equal(held.done, 'Removed so far: 4 files, 3 MB.');
  // the card stays hidden for anyone the server does not answer (not an admin / old database), and it asks before turning on
  assert.match(UI, /if \(!v \|\| v\.days == null\) return;\s+\/\/ older database \/ not an admin: keep hidden/);
  assert.match(UI, /if \(days > 0 && \(old === 0 \|\| days < old\)\)/);
  assert.match(UI, /return Promise\.resolve\(false\);   \/\/ nobody to ask: never turn it on silently/);
  assert.doesNotMatch(UI, /innerHTML/);
});
t('chat.html: a removed file shows "File removed after N days (studio setting)", the caption stays, no forward', () => {
  assert.match(CHAT, /function mediaRemoved\(m\)\{ return !!\(m&&\(m\.kind==="image"\|\|m\.kind==="voice"\)&&m\.media_removed_at\); \}/);
  assert.match(CHAT, /"File removed after "\+\(d===365\?"1 year":d>0\?d\+" days":"some time"\)\+" \(studio setting\)"/);
  assert.match(CHAT, /if\(mediaRemoved\(m\)\)\{ inner\+=`<div class="removed-file">🗑️ \$\{esc\(removedText\(m\)\)\}<\/div>`; if\(m\.body\) inner\+=`<div class="cap txt">\$\{esc\(m\.body\)\}<\/div>`; \}/);
  assert.match(CHAT, /if\(mine&&!mediaRemoved\(msg\)\) html\+=`<button data-fwd="1"/);
  const fn = new Function('return ' + CHAT.match(/function removedText\(m\)\{[^\n]*\}/)[0])();
  assert.equal(fn({ media_removed_days: 30 }), 'File removed after 30 days (studio setting)');
  assert.equal(fn({ media_removed_days: 365 }), 'File removed after 1 year (studio setting)');
});

await Promise.all(pend);
console.log(`r284-chat-retention: ${n} passed${process.exitCode ? ' (with failures)' : ''}`);
