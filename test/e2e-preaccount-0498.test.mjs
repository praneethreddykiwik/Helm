// e2e-preaccount-0498.test.mjs - E2E-1226 AUTH-01 (HIGH): pre-account takeover. A stranger who signs up first with someone
// else's e-mail kept their password after the real owner confirmed. Now (0498) the confirm drops every password and sign-up
// note written before the proof, and the sign-in page asks "Create your password" right after the confirm link. Step 1 of a
// new studio account no longer asks for a password at all (a throwaway goes to Supabase; nobody sees or keeps it).
// Pure helpers + the create-password step run with stubs; the SQL is proven in tests/db/e2e-preaccount-0498.sql.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok - ' + name); } catch (e) { console.error('FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const API = read('public/store-api.js'), LG = read('public/login.html');
const MIG = read('supabase/migrations/0498_e2e_preaccount_takeover.sql'), APPLY = read('supabase/APPLY-0498.sql');
const MAN = read('supabase/migrations/MANIFEST'), RUNALL = read('scripts/db-test/run-all.sh'), PKG = read('package.json');
const block = (src, head) => {
  const at = src.indexOf(head); assert.ok(at >= 0, head + ' missing');
  let d = 0; for (let k = src.indexOf('{', at); k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}' && !--d) return src.slice(at, k + 1); }
  throw new Error(head + ' unterminated');
};
// the pure helpers, exactly as written in store-api.js
const helpers = vm.runInNewContext(
  'const SIGNUP_RESTORE_TTL = 2 * 24 * 3600 * 1000;\n' + block(API, 'function throwawayPassword(') + '\n' + block(API, 'function signupRestorePick(') +
  '\n({ throwawayPassword, signupRestorePick })', { global: { crypto: globalThis.crypto }, isFinite, JSON, Date, Number, String, Object, Uint8Array, Array });

await t('throwaway password: random, 52 characters, every character class (passes the rule), never the same twice', () => {
  const a = helpers.throwawayPassword(), b = helpers.throwawayPassword();
  assert.equal(a.length, 52); assert.notEqual(a, b);
  assert.match(a, /[a-z]/); assert.match(a, /[A-Z]/); assert.match(a, /[0-9]/); assert.match(a, /[^A-Za-z0-9]/);
});

await t('sign-up notes kept in this browser: only for the same e-mail, within 2 days, only full_name + helm_* (never the after-confirm flag)', () => {
  const now = Date.parse('2026-12-27T10:00:00Z');
  const raw = JSON.stringify({ email: 'owner@studio.test', t: now - 3600e3, data: { full_name: 'Priya', helm_signup_intent: 'trial',
    helm_terms_agreed_at: '2026-12-27T09:00:00Z', helm_pw_after_confirm: true, avatar_url: 'https://x.test/a.png', role: 'admin' } });
  assert.deepEqual(JSON.parse(JSON.stringify(helpers.signupRestorePick(raw, ' Owner@Studio.test ', now))),
    { full_name: 'Priya', helm_signup_intent: 'trial', helm_terms_agreed_at: '2026-12-27T09:00:00Z' });
  assert.equal(helpers.signupRestorePick(raw, 'stranger@x.test', now), null, 'another e-mail: nothing');
  assert.equal(helpers.signupRestorePick(raw, 'owner@studio.test', now + 3 * 864e5), null, 'older than 2 days: nothing');
  assert.equal(helpers.signupRestorePick('not json', 'owner@studio.test', now), null);
  assert.equal(helpers.signupRestorePick(null, 'owner@studio.test', now), null);
});

// store-api auth methods with a stub Supabase client
function authWith({ needs, meta = {}, providers = ['email'], updErr = null, stash = null }) {
  const calls = [], store = new Map(stash ? [['bp_signup_restore', stash]] : []);
  let user = { id: 'u1', email: 'owner@studio.test', user_metadata: meta, app_metadata: { provider: providers[0], providers } };
  const supa = {
    rpc: async (fn) => { calls.push(['rpc', fn]); return fn === 'my_needs_password' ? (needs === undefined ? { error: { code: 'PGRST202' } } : { data: needs, error: null }) : { error: null }; },
    auth: {
      getUser: async () => { calls.push(['getUser']); return { data: { user: { ...user, user_metadata: { sub: 'u1', email_verified: true } } } }; },
      updateUser: async (attrs) => { calls.push(['updateUser', attrs]); if (updErr) return { data: null, error: updErr }; user = { ...user, user_metadata: { ...user.user_metadata, ...attrs.data } }; return { data: { user }, error: null }; },
    },
  };
  const ctx = {
    supa, currentUser: user, calls, store, Date, JSON, Object, String, isFinite, Number, Array,
    localStorage: { getItem: (k) => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) },
    global: {}, SIGNUP_RESTORE_KEY: 'bp_signup_restore', SIGNUP_RESTORE_TTL: 2 * 864e5,
    passwordProblem: (p) => (String(p || '').length < 12 ? 'Too short. Use 12 or more characters.' : null),
    authError: (e) => Object.assign(new Error(e.message || 'auth'), { code: 'auth' }),
  };
  vm.createContext(ctx);
  vm.runInContext(block(API, 'function hasPasswordLogin(') + '\n' + block(API, 'function signupRestorePick('), ctx);
  const methods = ['async createPasswordPending()', 'signupNameHere()', 'async createPassword(newPassword, fullName)'].map((h) => block(API, h)).join(',\n');
  ctx.auth = vm.runInContext('({ ' + methods + ' })', ctx);
  return ctx;
}

await t('create-password step: asked when 0498 left the login with no password; the account is read again (no pre-proof notes)', async () => {
  const c = authWith({ needs: true, meta: { full_name: 'ATTACKER', helm_signup_ref: { code: 'EVIL1' } } });
  assert.equal(await c.auth.createPasswordPending(), true);
  assert.deepEqual(c.calls.map((x) => x[0]), ['rpc', 'getUser']);
  assert.equal(c.currentUser.user_metadata.full_name, undefined, 'the session copy of the notes is replaced by the account');
});
await t('create-password step: asked on a project without 0498 when the sign-up sent a throwaway; never for Google or a normal account', async () => {
  assert.equal(await authWith({ needs: false, meta: { helm_pw_after_confirm: true } }).auth.createPasswordPending(), true);
  assert.equal(await authWith({ needs: undefined, meta: { helm_pw_after_confirm: true } }).auth.createPasswordPending(), true, '0205 missing: the note decides');
  assert.equal(await authWith({ needs: false, meta: {} }).auth.createPasswordPending(), false, 'an account with its own password');
  assert.equal(await authWith({ needs: false, meta: { helm_pw_after_confirm: true }, providers: ['google'] }).auth.createPasswordPending(), false, 'Google');
  assert.equal(await authWith({ needs: false, meta: { helm_pw_after_confirm: null } }).auth.createPasswordPending(), false, 'after it was created');
});
await t('createPassword: saves password + name, puts THIS browser\'s sign-up notes back, clears the flag and the stash', async () => {
  const stash = JSON.stringify({ email: 'owner@studio.test', t: Date.now() - 1000, data: { full_name: 'Old', helm_signup_intent: 'direct', helm_adult_confirmed_at: '2026-12-27T00:00:00Z', helm_pw_after_confirm: true } });
  const c = authWith({ needs: true, stash });
  assert.equal(c.auth.signupNameHere(), 'Old');
  assert.equal(await c.auth.createPassword('Victim!Own-3333', '  Priya   Rao '), true);
  const up = c.calls.find((x) => x[0] === 'updateUser')[1];
  assert.equal(up.password, 'Victim!Own-3333');
  assert.deepEqual(JSON.parse(JSON.stringify(up.data)), { full_name: 'Priya Rao', helm_signup_intent: 'direct', helm_adult_confirmed_at: '2026-12-27T00:00:00Z', helm_pw_after_confirm: null });
  assert.equal(c.store.has('bp_signup_restore'), false, 'the stash is used up');
});
await t('createPassword: refuses an empty name or a weak password before calling Supabase; a re-auth error says what to do', async () => {
  const c = authWith({ needs: true });
  await assert.rejects(c.auth.createPassword('Victim!Own-3333', '  '), (e) => e.code === 'name_required');
  await assert.rejects(c.auth.createPassword('short', 'Priya'), (e) => e.code === 'weak_password');
  assert.equal(c.calls.filter((x) => x[0] === 'updateUser').length, 0);
  const r = authWith({ needs: true, updErr: { code: 'reauthentication_needed', message: 'Reauthentication required' } });
  await assert.rejects(r.auth.createPassword('Victim!Own-3333', 'Priya'), (e) => e.code === 'reauth_required' && /Forgot password/.test(e.message));
});

// the login page's "Create your password" step, run with a small stub page
await t('login page: "Create your password" shows the e-mail, checks name / strength / match, saves, then lets the sign-in go on', async () => {
  const els = {};
  const el = (id) => (els[id] = els[id] || { id, value: '', textContent: '', hidden: true, dataset: {}, focused: 0, listeners: {},
    focus() { this.focused++; }, select() {}, addEventListener(ev, fn) { this.listeners[ev] = fn; }, removeEventListener(ev) { delete this.listeners[ev]; } });
  const shown = [], saved = [], toasts = [];
  const ctx = {
    $: (s) => el(s.replace(/^#/, '')), setTimeout: (f) => f(), document: { getElementById: (id) => el(id) },
    showView: (id) => shown.push(id), showErr: (e, txt) => { e.textContent = txt; e.hidden = false; },
    nameProblem: (v) => (String(v).length > 50 ? 'too long' : null),
    pwProblem: (p) => (String(p).length < 12 ? 'Too short. Use 12 or more characters.' : null),
    window: {}, String,
    BPUI: { guard: async (_b, fn) => fn(), friendlyError: () => 'Something went wrong.', toast: (m) => toasts.push(m) },
    BPStore: { auth: { user: () => ({ email: 'owner@studio.test' }), signupNameHere: () => 'Priya', passwordRule: null,
      createPassword: async (pw, name) => { saved.push([pw, name]); return true; } } },
  };
  ctx.window.BPUI = ctx.BPUI;
  vm.createContext(ctx);
  vm.runInContext(block(LG, 'function createPasswordStep('), ctx);
  const done = vm.runInContext('createPasswordStep()', ctx);
  assert.deepEqual(shown, ['#createPwForm']);
  assert.equal(els.cpEmail.textContent, 'owner@studio.test'); assert.equal(els.cp_user.value, 'owner@studio.test');
  assert.equal(els.cp_name.value, 'Priya', 'the name typed at sign-up in this browser');
  ['cp_pw', 'cp_pw2', 'cpErr'].forEach(el);
  const submit = () => els.createPwForm.listeners.submit({ preventDefault() {} });
  els.cp_pw.value = 'short'; await submit();
  assert.match(els.cpErr.textContent, /stronger password/); assert.equal(saved.length, 0);
  els.cp_pw.value = 'Victim!Own-3333'; els.cp_pw2.value = 'Victim!Own-3334'; await submit();
  assert.match(els.cpErr.textContent, /don't match/); assert.equal(saved.length, 0);
  els.cp_pw2.value = 'Victim!Own-3333'; await submit();
  assert.equal(await done, true, 'the sign-in goes on only once the password is saved'); assert.equal(toasts.length, 1);
  assert.deepEqual(saved, [['Victim!Own-3333', 'Priya']]);
  assert.equal(els.cp_pw.value, '', 'the password boxes are emptied'); assert.equal(els.cp_pw2.value, '');
});

await t('login page wiring: step 1 of a new studio account has no password box; signUp defers it; the step runs after the confirm link', () => {
  assert.match(LG, /<form class="card" id="createPwForm" hidden novalidate>/);
  assert.match(LG, /"#accessOffCard","#createPwForm","#inboxCard"/, 'showView knows the new card');
  assert.match(LG, /document\.documentElement\.classList\.toggle\("su-nopw", owner\); \$\("#pw"\)\.required = !owner;/);
  assert.match(LG, /html\.su-nopw #pwLabel,html\.su-nopw \.pwwrap/);
  assert.match(LG, /id="pwLaterNote">You'll create your password after you confirm your e-mail/);
  assert.match(LG, /BPStore\.auth\.signUp\(email, null, \{[^}]*deferPassword:true/);
  assert.ok(!/BPStore\.auth\.signUp\(email, pw,/.test(LG), 'the typed password is never sent on a self sign-up');
  assert.match(LG, /if\(r\.session\)\{ await createPasswordIfNeeded\(\); await routeSignedIn\(\); return; \}/);
  const rs = block(LG, 'async function resumeSession(');
  assert.ok(rs.indexOf('inviteSetPassword()') < rs.indexOf('createPasswordIfNeeded()') && rs.indexOf('createPasswordIfNeeded()') < rs.indexOf('routeSignedIn()'),
    'after the invitation step, before the studio');
  assert.match(block(API, 'async signUp(email, password, opts)'), /if \(deferPw\) password = throwawayPassword\(\);/);
  assert.match(block(API, 'async signUp(email, password, opts)'), /helm_pw_after_confirm: true/);
});

await t('0498 SQL: additive, both triggers, the exemptions, wired (MANIFEST, APPLY, run-all, npm test)', () => {
  assert.match(MIG, /before update of email_confirmed_at on auth\.users/);
  assert.match(MIG, /before update of raw_user_meta_data on auth\.users/);
  assert.match(MIG, /if old\.confirmation_sent_at is null then return new; end if;/);
  assert.match(MIG, /coalesce\(old\.raw_app_meta_data ->> 'provider', 'email'\) <> 'email'/);
  assert.match(MIG, /new\.email is distinct from old\.email/);
  assert.match(MIG, /new\.encrypted_password := '';/);
  assert.ok(!/\b(drop table|delete from|truncate|alter table)\b/i.test(MIG.replace(/^--.*$/gm, '')), 'no destructive statement');
  assert.ok(/^[\x00-\x7F]*$/.test(MIG) && /^[\x00-\x7F]*$/.test(APPLY), 'ASCII only');
  assert.ok(APPLY.includes(MIG), 'APPLY carries the migration word for word');
  assert.match(APPLY, /^begin;\nset local lock_timeout = '5s';/m);
  assert.match(MAN, /^forward  supabase\/migrations\/0498_e2e_preaccount_takeover\.sql$/m);
  assert.match(RUNALL, /E2E-PREACCOUNT-0498: ALL PASS \\\(12\/12\\\)/);
  assert.match(RUNALL, /APPLY-0498: ALL OK/);
  assert.match(PKG, /node test\/e2e-preaccount-0498\.test\.mjs/);
});

console.log(`e2e-preaccount-0498: ${n} passed`);
