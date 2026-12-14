// r282-hq-trial-deletion.test.mjs - R282 (0461): Helm HQ -> Studios -> Free-trial deletion. Whether deletion is on, every studio in
// the deletion list (name, trial end, deletion date, 30 / 7 / 1-day warning e-mails, scheduled / on hold / deleted, rows deleted
// incl. by-hand deletions), search + filters, hold / release with a reason (confirmed first), and the studio page line.
// Static + pure-function checks; the database side: tests/db/r282-hq-trial-deletion-0461.sql (36 checks on a local cluster).
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0461_r282_hq_trial_deletion.sql'), AP = rd('supabase/APPLY-0461.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh'), CHK = rd('supabase/CHECK-PROD-MIGRATIONS.sql');
const J = rd('public/hq.js'), H = rd('public/hq.html'), D = rd('public/hq-demo.js'), PT = rd('public/page-tours.js'), CSS = rd('public/hq-responsive.css');
const ST = rd('public/hq-staff.js'), API = rd('public/store-api.js');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
const tableSrc = (name) => { const i = J.indexOf('var ' + name + ' = {'); assert.ok(i >= 0, name); return J.slice(i, J.indexOf('};', i) + 2); };
const body = (src, fn) => { const i = src.indexOf('function public.' + fn + '('); assert.ok(i > 0, fn); return src.slice(i, src.indexOf('end $$;', i)); };
// the trial-deletion block of hq.js (everything the feature added there)
const TDJS = J.slice(J.indexOf('/* ---------------- r282 (0461)'), J.indexOf('/* ---------------- r25: studio drawer'));

t('SQL 0461: ASCII, preflight STOPs, additive only (no drop / delete / truncate / alter table), functions only', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII only');
  assert.match(SQL, /raise exception 'STOP 0461:/);
  const code = SQL.replace(/--.*$/gm, '');
  assert.doesNotMatch(code, /\bdrop\s+(table|function|trigger|policy|column|index)\b|\bdelete\s+from\b|\btruncate\b|\balter\s+table\b|\bcreate\s+table\b/i);
  const fns = SQL.match(/create or replace function public\.\w+\([^)]*\)\s*\nreturns[^\n]*/g) || [];
  assert.equal(fns.length, 4, 'four functions');
  for (const f of fns) assert.match(f, /security definer set search_path = ''/, f);
});
t('SQL 0461: never calls or exposes the purge; hold goes through the 0184 trial_retention_set_hold only', () => {
  assert.doesNotMatch(SQL.replace(/^--.*$/gm, ''), /_trial_retention_purge_org|trial_retention_purge_due|trial_retention_tick/);
  assert.match(body(SQL, 'hq_trial_deletion_hold'), /v_r := public\.trial_retention_set_hold\(p_org, v_hold, v_reason\);/);
  assert.doesNotMatch(SQL, /grant execute on function public\.(_trial|trial_retention)/);
});
t('SQL 0461: HQ gate first (list = See studios, hold = Change a studio), reason 5-300, refusals, HQ log row', () => {
  assert.match(body(SQL, 'hq_trial_deletion_list'), /begin\n\s+perform public\._hq27_require\('studios\.read', false\);/);
  const h = body(SQL, 'hq_trial_deletion_hold');
  assert.match(h, /begin\n\s+perform public\._hq27_require\('studios\.edit', true\);/);
  assert.match(h, /char_length\(v_reason\) < 5 or char_length\(v_reason\) > 300/);
  assert.match(h, /already deleted/); assert.match(h, /already on hold/); assert.match(h, /not on hold/); assert.match(h, /not in the free-trial deletion list/);
  assert.match(h, /'hq\.trial_deletion\.hold' else 'hq\.trial_deletion\.release'/);
});
t('SQL 0461: the list returns no e-mail / phone / business data and logs one hq.view', () => {
  const r = body(SQL, '_r461_row');
  assert.doesNotMatch(r, /owner_email|contact_email|phone|studio_account|profiles|auth\.users|auth\.identities/i);
  assert.match(r, /'manual', v_state = 'deleted' and coalesce\(v_run\.counts \? 'manual', false\)/);
  assert.match(body(SQL, 'hq_trial_deletion_list'), /'hq\.view', 'hq_trial_deletion'/);
});
t('SQL 0461: grants - anon / authenticated revoked from all four, then only the two HQ calls to authenticated', () => {
  assert.match(SQL, /revoke all on function ' \|\| f \|\| ' from public/);
  assert.match(SQL, /grant execute on function public\.hq_trial_deletion_list\(text,text,uuid,integer,integer\) to authenticated/);
  assert.match(SQL, /grant execute on function public\.hq_trial_deletion_hold\(uuid,boolean,text\) to authenticated/);
  assert.equal((SQL.match(/grant execute/g) || []).length, 2);
});
t('APPLY-0461: one transaction, timeouts, the migration verbatim, a CHECK grid of 6 rows, commit, paste-safe', () => {
  assert.match(AP, /^-- APPLY-0461 /);
  assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.ok(AP.includes(SQL), 'the migration is pasted verbatim');
  assert.equal((AP.match(/^\s+\('0\d [^']+'/gm) || []).length, 6);
  assert.match(AP, /\) c\("check", ok\);\ncommit;\n$/);
  assert.ok(/^[\x00-\x7f]*$/.test(AP), 'ASCII only');
  assert.doesNotMatch(AP, /^\\|create temp/m, 'no psql meta / temp table');
});
t('MANIFEST + prod checker + DB runner: 0461 listed once, checked, suite + APPLY twice wired', () => {
  assert.equal((MAN.match(/^forward  supabase\/migrations\/0461_r282_hq_trial_deletion\.sql$/gm) || []).length, 1);
  assert.match(CHK, /\('0461_r282_hq_trial_deletion', 'fn', 'public', 'hq_trial_deletion_list', 'text,text,uuid,integer,integer'\)/);
  assert.match(RUN, /run "r282-hq-trial-deletion-0461" "R282-HQ-TRIAL-DELETION-0461: ALL PASS \\\(36\/36\\\)" psql -q -f tests\/db\/r282-hq-trial-deletion-0461\.sql/);
  assert.match(RUN, /run "r282-apply-0461" "APPLY-0461: ALL OK"/);
});
t('HQ page: Studios gets two tabs (All studios / Free-trial deletion) - no new top-level page, same Studios permission', () => {
  for (const id of ['st-all', 'st-trialdel', 'sp-all', 'sp-trialdel', 'tdCnt', 'tdSwitch', 'tdHint', 'tdJobs', 'tdCards', 'qTrialDel', 'fTrialDel', 'tdCount', 'tTrialDel', 'btnTdMore']) assert.ok(H.includes(`id="${id}"`), id);
  assert.match(H, /id="sp-trialdel" aria-labelledby="hTd" hidden>/);
  for (const v of ['all', 'scheduled', 'held', 'deleted']) assert.ok(new RegExp(`<select id="fTrialDel"[^\n]*<option value="${v}">`).test(H), v);
  assert.match(J, /var TABS = \["overview", "studios", "billing", "requests", "plans", "people", "activity", "staff", "settings", "privacy", "account"\];/);
  assert.match(ST, /studios: "studios\.read"/);
  assert.match(J, /else if \(location\.hash === "#trial-deletion" && canTab\("studios"\)\) \{ showTab\("studios"\); studioTab\("trialdel"\); \}/);
});
t('HQ page: no "delete now" anywhere, no jargon ("purge") on screen; Hold / Release asks a reason AND confirms first', () => {
  const onScreen = H.replace(/<!--[\s\S]*?-->/g, '') + TDJS.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');   // text, not comments
  assert.doesNotMatch(onScreen, /delete now|delete this studio|purge/i);
  assert.doesNotMatch(TDJS, /"hq_trial_deletion_(purge|delete)|_purge_org|purge_due/);
  const h = fnSrc(J, 'tdHold');
  assert.ok(h.indexOf('ask(') >= 0 && h.indexOf('window.confirm(') > h.indexOf('ask('), 'reason then confirm');
  assert.ok(h.indexOf('call("hq_trial_deletion_hold"') > h.indexOf('window.confirm('), 'the call only after the confirm');
  assert.match(h, /if \(why\.length < 5\)/);
  assert.match(fnSrc(J, 'tdHoldButton'), /can\("studios\.edit"\) \? tdHoldKind\(x\) : null/);
});
t('HQ page: calls are hq_* names the store allows; search waits 300 ms; the studio page shows its deletion status', () => {
  for (const f of ['hq_trial_deletion_list', 'hq_trial_deletion_hold']) { assert.ok(/^hq_[a-z_]+$/.test(f)); assert.ok(J.includes('"' + f + '"'), f); }
  assert.ok(API.includes('hq: (fn, args) => (/^hq_[a-z_]+$/.test(fn)'), 'store-api hq() allow pattern unchanged');
  assert.match(J, /on\("#qTrialDel", "input", function \(\) \{ clearTimeout\(tdTimer\); tdTimer = setTimeout\(function \(\) \{ loadTrialDel\(false\)\.catch\(tdErr\); \}, 300\); \}\);/);
  assert.match(J, /var tdBox = el\("div", \{ cls: "card", id: "dTrialDel", hidden: "hidden" \}\); wrap\.appendChild\(tdBox\);/);
  assert.match(fnSrc(J, 'loadDetailTrialDel'), /p_org: org/);
  assert.doesNotMatch(TDJS, /innerHTML|insertAdjacentHTML|outerHTML|document\.write/, 'DOM built with el() only (CSP / Trusted Types)');
});
t('pure: the plain-English hint (days, warnings, paying cancels, switched off)', () => {
  const cx = { String, Number, isFinite }; vm.createContext(cx);
  vm.runInContext('function num(v) { var n = Number(v); return isFinite(n) ? n : 0; }\n' + fnSrc(J, 'tdHintText') + '\nthis.h = tdHintText;', cx);
  const on = cx.h({ delete_enabled: true, retention_days: 60 });
  assert.match(on, /keeps its data for 60 days/); assert.match(on, /30, 7 and 1 day before/); assert.match(on, /Paying at any time cancels the deletion/);
  assert.match(on, /on hold is never deleted/); assert.doesNotMatch(on, /purge/i);
  assert.match(cx.h({ delete_enabled: false, retention_days: 90 }), /^Deletion is switched OFF: nothing is scheduled.*for 90 days/);
});
t('pure: status words, warnings, dates, deleted line, which button', () => {
  const cx = { String, Number, Date, isNaN, isFinite }; vm.createContext(cx);
  vm.runInContext(['function num(v) { var n = Number(v); return isFinite(n) ? n : 0; } function int(v) { return String(num(v)); }',
    fnSrc(J, 'plural'), fnSrc(J, 'date'), tableSrc('TD_STATE'), tableSrc('TD_WHY'),
    fnSrc(J, 'tdState'), fnSrc(J, 'tdNoticeText'), fnSrc(J, 'tdDateText'), fnSrc(J, 'tdDeletedText'), fnSrc(J, 'tdHoldKind'),
    'this.s = tdState; this.nt = tdNoticeText; this.dt = tdDateText; this.del = tdDeletedText; this.hk = tdHoldKind;'].join('\n'), cx);
  assert.deepEqual({ ...cx.s({ state: 'scheduled', wait: 'not_due' }) }, { label: 'Scheduled', tone: 'warn', sub: '' });
  assert.equal(cx.s({ state: 'scheduled', wait: 'no_warning_email_sent' }).sub, 'Waits until a warning e-mail has really gone out.');
  assert.equal(cx.s({ state: 'held', hold_reason: 'Paying next week' }).label, 'On hold');
  assert.equal(cx.s({ state: 'held', hold_reason: 'Paying next week' }).sub, 'Reason: Paying next week');
  assert.equal(cx.s({ state: 'deleted' }).label, 'Deleted');
  assert.equal(cx.s({ state: 'cancelled', why_not: 'has_payment' }).sub, 'Not deleted: they paid.');
  assert.match(cx.s({ state: 'failed', failures: 3 }).sub, /^The deletion did not finish \(3 tries\)\. Nothing was deleted/);
  assert.equal(cx.s({ state: 'waiting' }, { delete_enabled: false }).sub, 'Deletion is off.');
  const N = [{ kind: 'del30', email: 'sent', sent_at: '2026-12-01T06:00:00Z' }, { kind: 'del7', email: 'pending' }, { kind: 'del1', email: 'failed' }];
  assert.equal(cx.nt(N, 'del30'), 'sent 1 Dec 2026'); assert.equal(cx.nt(N, 'del7'), 'waiting to send'); assert.equal(cx.nt(N, 'del1'), 'not sent');
  assert.equal(cx.nt([], 'del30'), 'not yet');
  assert.equal(cx.dt({ state: 'scheduled', delete_on: '2027-01-07', days_left: 30 }, { delete_enabled: true }), '7 Jan 2027 · in 30 days');
  assert.equal(cx.dt({ state: 'scheduled', delete_on: '2027-01-07', days_left: 1 }, {}), '7 Jan 2027 · in 1 day');
  assert.equal(cx.dt({ state: 'waiting', delete_on: '2027-02-06', days_left: 60, projected: true }, { delete_enabled: false }), 'about 6 Feb 2027 (if switched on) · in 60 days');
  assert.equal(cx.dt({ state: 'held', delete_on: null }, {}), 'Paused (on hold)');
  assert.equal(cx.del({ state: 'deleted', deleted_at: '2026-12-08', rows_deleted: 12, manual: true }), '8 Dec 2026 · 12 rows · by hand');
  assert.equal(cx.del({ state: 'deleted', deleted_at: '2026-12-08', rows_deleted: 1, manual: false }), '8 Dec 2026 · 1 row · automatic');
  assert.equal(cx.del({ state: 'scheduled' }), '');
  assert.equal(cx.hk({ state: 'scheduled' }), true); assert.equal(cx.hk({ state: 'waiting' }), true); assert.equal(cx.hk({ state: 'held' }), false);
  assert.equal(cx.hk({ state: 'deleted' }), null); assert.equal(cx.hk({ state: 'deleting' }), null);
  assert.equal(cx.hk({ state: 'cancelled', eligible: false }), null); assert.equal(cx.hk({ state: 'cancelled', eligible: true }), true);
});
t('HQ log: plain words for the new list and the hold / release rows', () => {
  assert.match(J, /hq_trial_deletion: "Free-trial deletion list"/);
  assert.match(J, /"hq\.trial_deletion\.hold": "put a trial deletion on hold", "hq\.trial_deletion\.release": "released a trial deletion hold"/);
});
t('demo (localhost only): a made-up list with every status, no e-mail / phone; page tour + CSS + cache versions', () => {
  assert.ok(D.includes('hq_trial_deletion_list: function'), 'demo list');
  assert.ok(!D.includes('hq_trial_deletion_hold: function'), 'demo refuses hold / release like every demo change');
  const i = D.indexOf('var TRIALDEL = ['); const blk = D.slice(i, D.indexOf('];', i));
  for (const s of ['scheduled', 'held', 'deleted', 'waiting', 'cancelled']) assert.ok(blk.includes('state: "' + s + '"'), s);
  assert.doesNotMatch(blk, /@|\+91/);
  assert.match(PT, /\{ sel: "#gSearch", title: "Search studios and people", desc: "[^"]*an HQ page \(billing, sign-ups, trial deletion\)[^"]*" \}/);   // r282 (0462): one box for pages too
  assert.match(CSS, /#vApp button\.lnk\{/);
  assert.match(H, /<script src="hq\.js\?v=51"><\/script>/); assert.match(H, /hq-responsive\.css\?v=5/); assert.match(J, /hq-demo\.js\?v=10/);   // r282 (0462) bumped
});
console.log(`r282-hq-trial-deletion: ${n} checks OK`);
