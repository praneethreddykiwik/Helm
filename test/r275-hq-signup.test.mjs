// r275-hq-signup.test.mjs - R275 (0459): Helm HQ is told about every new studio sign-up (free trial, paid plan, Google) and the
// first paid plan, in Requests -> New sign-ups + a bell in the HQ top bar.
// Static + pure-function checks; the database side: tests/db/r275-hq-signup-0459.sql (30 checks on a local cluster).
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0459_r275_hq_signup_notices.sql'), AP = rd('supabase/APPLY-0459.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh');
const J = rd('public/hq.js'), H = rd('public/hq.html'), D = rd('public/hq-demo.js'), API = rd('public/store-api.js'), PT = rd('public/page-tours.js');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}

t('SQL 0459: ASCII, preflight STOPs, additive (no drop table / delete / truncate), idempotent create / on conflict', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII only');
  assert.match(SQL, /raise exception 'STOP 0459:/);
  assert.doesNotMatch(SQL, /\bdrop\s+table\b|\bdelete\s+from\b|\btruncate\b|\bdrop\s+column\b|\bdrop\s+policy\b/i);
  assert.match(SQL, /create table if not exists public\.hq_signup_notices/);
  assert.match(SQL, /create table if not exists public\.hq_signup_reads/);
  assert.match(SQL, /on conflict \(dedupe_key\) do nothing/);
  // the only drop is of this file's own triggers, before re-creating them
  const drops = SQL.match(/drop trigger if exists \w+/g) || [];
  assert.deepEqual(drops, ['drop trigger if exists zz_r459_hq_signup', 'drop trigger if exists zz_r459_hq_upgrade']);
});
t('SQL 0459: HQ only - RLS on, tables revoked from anon / authenticated, every function definer with search_path empty', () => {
  assert.match(SQL, /enable row level security/);
  assert.match(SQL, /revoke all on table public\.%I from %I/);
  const fns = SQL.match(/create or replace function public\.\w+\([^)]*\)\s*\nreturns[^\n]*/g) || [];
  assert.ok(fns.length >= 8, 'functions found: ' + fns.length);
  for (const f of fns) assert.match(f, /security definer set search_path = ''/, f);
});
t('SQL 0459: the four HQ calls check the HQ role first (See studios) and the feed masks e-mail + phone', () => {
  for (const f of ['hq_signup_feed', 'hq_signup_unread', 'hq_signup_mark', 'hq_signup_mark_all']) {
    const i = SQL.indexOf('function public.' + f + '('); assert.ok(i > 0, f);
    const b = SQL.slice(i, SQL.indexOf('end $$;', i));
    assert.match(b, /begin\n\s+perform public\._hq27_require\('studios\.read', false\);/, f + ' gate first');
  }
  assert.match(SQL, /'owner_email', public\._r57_mask_email\(v_email\)/);
  assert.match(SQL, /'phone', public\._r57_mask_phone\(/);
});
t('SQL 0459: triggers never block (every error -> WARNING) and skip the sample master / renewals / restarts', () => {
  for (const f of ['_r459_tg_org_signup', '_r459_tg_sub_upgrade']) {
    const i = SQL.indexOf('function public.' + f + '('); const b = SQL.slice(i, SQL.indexOf('end $$;', i));
    assert.match(b, /exception when others then raise warning 'r275-0459:/, f);
  }
  assert.match(SQL, /coalesce\(o\.is_sample_master, false\)\) then return false/);
  assert.match(SQL, /if old\.status = 'active' or old\.status = 'suspended' then return null; end if;/);
  assert.match(SQL, /if old\.current_period_end is not null then return null; end if;/);
});
t('SQL 0459: read state never deleted (unread = read_at null); trial-retention keep list edited by exact text only', () => {
  assert.match(SQL, /set read_at = case when coalesce\(p_read, true\) then coalesce\(public\.hq_signup_reads\.read_at, now\(\)\) end/);
  assert.match(SQL, /raise notice '0459: _tr184_keep_tables has an unexpected body - left unchanged'/);
});
t('APPLY-0459: one transaction, lock / statement timeouts, the migration verbatim, a CHECK grid of 8 rows, commit', () => {
  assert.match(AP, /^-- APPLY-0459 /);
  assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.ok(AP.includes(SQL), 'the migration is pasted verbatim');
  const rows = AP.match(/^\s+\('0\d [^']+'/gm) || [];
  assert.equal(rows.length, 8);
  assert.match(AP, /\) c\("check", ok\);\ncommit;\n$/);
  assert.ok(/^[\x00-\x7f]*$/.test(AP), 'ASCII only');
  assert.doesNotMatch(AP, /^\\|create temp/m, 'no psql meta / temp table');
});
t('MANIFEST + DB runner: 0459 listed once (forward), suite + APPLY twice wired into run-all.sh', () => {
  assert.equal((MAN.match(/^forward  supabase\/migrations\/0459_r275_hq_signup_notices\.sql$/gm) || []).length, 1);
  assert.match(RUN, /run "r275-hq-signup-0459" "R275-HQ-SIGNUP-0459: ALL PASS \\\(30\/30\\\)" psql -q -f tests\/db\/r275-hq-signup-0459\.sql/);
  assert.match(RUN, /run "r275-apply-0459" "APPLY-0459: ALL OK"/);
});
t('HQ page: bell in the top bar, a New sign-ups tab + pane under Requests, gated by See studios', () => {
  for (const id of ['btnSignBell', 'signBellCount', 'rt-signups', 'rp-signups', 'rcSign', 'fSign', 'btnSign', 'btnSignAll', 'tSign', 'btnSignMore', 'signCounts']) assert.ok(H.includes(`id="${id}"`), id);
  assert.match(H, /id="rt-signups" aria-selected="false" data-perm="studios\.read"/);
  assert.match(H, /id="btnSignBell"[^>]*hidden>/);
  assert.match(J, /var RTABS = \["plan", "sales", "sugg", "signups", "alerts"\];/);
  assert.match(fnSrc(J, 'canSign'), /can\("studios\.read"\) && canTab\("requests"\)/);
});
// r282 (0462): the bell now asks about once a minute while HQ is ON SCREEN (hq_signup_pulse); the idle sign-out still counts only
// clicks / keys and runs before the ask, so an untouched HQ still signs out (test/r282-hq-today.test.mjs checks the order)
t('HQ page: calls are hq_* names the store allows; the bell asks only while HQ is on screen and after the idle check', () => {
  const allow = /^hq_[a-z_]+$/;
  for (const f of ['hq_signup_feed', 'hq_signup_unread', 'hq_signup_mark', 'hq_signup_mark_all']) { assert.ok(allow.test(f), f); assert.ok(J.includes('"' + f + '"'), f + ' used'); }
  assert.ok(API.includes('hq: (fn, args) => (/^hq_[a-z_]+$/.test(fn)'), 'store-api hq() allow pattern unchanged');
  assert.match(J, /if \(document\.visibilityState !== "visible"\) return;\n\s+if \(Date\.now\(\) - lastInput < 120000\) beat\(curTab, false\);\n\s+pollSign\(false\);/);
  assert.match(fnSrc(J, 'pollSign'), /t - signPolled < 60000/);
});
t('HQ page: e-mail + phone shown masked with Show (hq_reveal member / studio phone) - never a raw value from the page', () => {
  const p = fnSrc(J, 'paintSignups');
  assert.match(p, /masked\(x\.owner_email, "email", "member", x\.owner_user_id, "email"\)/);
  assert.match(p, /masked\(x\.phone, "phone", "studio", x\.org_id, "phone"\)/);
  assert.match(p, /openStudio\(x\.org_id\)/);
});
t('pure: what / plan / method lines', () => {
  const cx = { String, Number, Date, isNaN, isFinite }; vm.createContext(cx);
  vm.runInContext([fnSrc(J, 'date'),
    'var SIGN_PLAN = { free_trial: "Free trial", paid: "Paid plan", not_chosen: "No plan chosen yet" };',
    'var SIGN_METHOD = { email: "E-mail and password", google: "Google", invite: "Invitation" };',
    'var SIGN_FROM = { free_trial: "was on the free trial", direct_signup: "chose this plan at sign-up", no_plan: "had no plan before" };',
    fnSrc(J, 'signupWhatText'), fnSrc(J, 'signupPlanText'), fnSrc(J, 'signupMethodText'),
    'this.w = signupWhatText; this.p = signupPlanText; this.m = signupMethodText;'].join('\n'), cx);
  assert.equal(cx.w({ kind: 'signup' }), 'New studio signed up');
  assert.equal(cx.w({ kind: 'upgraded', detail: { plan: 'Studio', interval: 'yearly', from: 'free_trial' } }), 'Paid plan started: Studio (yearly) - was on the free trial');
  assert.equal(cx.p({ plan_type: 'free_trial', trial_ends_on: '2026-12-09' }), 'Free trial - ends 9 Dec 2026');
  assert.equal(cx.p({ plan_type: 'paid', plan_name: 'Studio', interval: 'monthly', payment_pending: true }), 'Paid plan: Studio (monthly) - waiting for the first payment');
  assert.equal(cx.p({ plan_type: 'not_chosen' }), 'No plan chosen yet');
  assert.equal(cx.m({ method: 'google' }), 'Google');
  assert.equal(cx.m({ method: 'email', referral: { code: 'FRIEND26', via: 'typed' } }), 'E-mail and password - code FRIEND26');
  assert.equal(cx.m({ method: 'email', referral: { code: 'WED26', via: 'link', kind: 'partner', partner: 'Wed Planners' } }), 'E-mail and password - partner code WED26 (Wed Planners) via link');
});
t('demo (localhost only): made-up sign-ups, masked, read state in the tab only; page tour mentions New sign-ups', () => {
  for (const f of ['hq_signup_feed', 'hq_signup_unread', 'hq_signup_mark', 'hq_signup_mark_all']) assert.ok(D.includes(f + ': function'), f);
  assert.match(D, /function mEmail\(e\)/);
  assert.match(PT, /New sign-ups/);
});
console.log(`r275-hq-signup: ${n} checks OK`);
