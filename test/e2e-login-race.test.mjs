// e2e-login-race.test.mjs - E2E-1226 login race. The sign-in page loads supabase-js lazily; pressing "Sign in" about 300 ms
// after /login opened used to fail with "Couldn't sign you in. Supabase not configured." because BPStore.auth.signIn threw while
// the client was still null. Now every sign-in-page entry point waits for the client (authClientReady). public/store-api.js runs
// in a vm sandbox with real timers and a stub Supabase library that "arrives" later (no network, no real credentials).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const SRC = readFileSync(new URL('../public/store-api.js', import.meta.url), 'utf8');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok - ' + name); } catch (e) { console.error('FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

function memStore() { const m = new Map(); return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k) }; }
// the library script is NOT there at start: init() appends a <script>; the test decides when (and whether) it loads
function makeEnv() {
  const calls = []; const scripts = [];
  let session = null;
  const user = { id: 'u-race', email: 'owner@a.test' };
  const client = {
    auth: {
      async getSession() { return { data: { session } }; },
      onAuthStateChange() { return { data: { subscription: { unsubscribe() {} } } }; },
      async signInWithPassword(c) { calls.push(['signInWithPassword', c.email]); session = { user, access_token: 'x.y.z', expires_at: 0 }; return { data: { user, session }, error: null }; },
      async signUp(c) { calls.push(['signUp', c.email]); return { data: { user: null, session: null }, error: null }; },
      async resetPasswordForEmail(em) { calls.push(['resetPasswordForEmail', em]); return { data: {}, error: null }; },
      async resend(c) { calls.push(['resend', c.email]); return { data: {}, error: null }; },
      async signInWithOAuth(c) { calls.push(['signInWithOAuth', c.provider]); return { data: { url: 'x' }, error: null }; },
      async signOut() { session = null; return { error: null }; },
      async refreshSession() { return { data: { session }, error: session ? null : { message: 'no' } }; },
      mfa: { async getAuthenticatorAssuranceLevel() { return { data: { currentLevel: 'aal1', nextLevel: 'aal1' }, error: null }; }, async listFactors() { return { data: { totp: [], all: [] }, error: null }; } },
    },
    async rpc(name) { calls.push(['rpc', name]); return { data: null, error: null }; },
    from() { const q = { select: () => q, eq: () => q, order: () => q, limit: () => q, maybeSingle: async () => ({ data: null, error: null }), single: async () => ({ data: null, error: null }) }; return q; },
  };
  const el = (tag) => { const o = { tag, style: {}, attrs: {}, setAttribute(k, v) { this.attrs[k] = v; }, appendChild() {}, addEventListener() {}, querySelector: () => null, remove() {} }; return o; };
  const doc = {
    readyState: 'complete', addEventListener() {}, removeEventListener() {}, currentScript: { src: 'https://www.helm.events/store-api.js?v=1' },
    createElement: el, head: { appendChild(s) { if (s && s.tag === 'script') scripts.push(s); } },
    body: { appendChild() {}, removeChild() {}, insertBefore() {}, firstChild: null },
    documentElement: { setAttribute() {}, getAttribute() { return 'light'; }, classList: { contains: () => false, add() {}, remove() {} } },
    querySelector: () => null, querySelectorAll: () => [], getElementById: () => null,
  };
  const loc = { pathname: '/login', search: '', hash: '', origin: 'https://www.helm.events', href: '', hostname: 'www.helm.events', replace(u) { calls.push(['location.replace', u]); }, reload() {} };
  const win = {
    SUPABASE_CONFIG: { url: 'https://abcdefghijklmnopqrst.supabase.co', anonKey: 'anon' },
    localStorage: memStore(), sessionStorage: memStore(), location: loc, document: doc, navigator: { onLine: true },
    fetch: async () => ({ ok: false, status: 503, json: async () => ({}) }),
    addEventListener() {}, removeEventListener() {},
    setTimeout, clearTimeout, setInterval: () => 0, clearInterval() {},
    atob: (b) => Buffer.from(b, 'base64').toString('binary'),
    console: { log() {}, info() {}, warn() {}, error() {} }, Date, Promise, URLSearchParams, URL, JSON, Math, Object, Array, String, Number, RegExp, Error, Map, Set,
  };
  win.window = win; win.globalThis = win;
  vm.createContext(win);
  vm.runInContext(SRC, win, { filename: 'store-api.js' });
  return {
    S: win.BPStore, calls, scripts,
    // the lazily loaded library arrives (onload) or fails (onerror)
    libLoads() { win.supabase = { createClient: () => client }; for (const s of scripts) if (s.onload) s.onload(); },
    libFails() { for (const s of scripts) if (s.onerror) s.onerror(); },
  };
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const withTimeout = (p, ms) => Promise.race([p, sleep(ms).then(() => { throw new Error('timed out after ' + ms + ' ms'); })]);

await t('the wait lives in ONE separate function (authClientReady) with a timeout and a plain-English error', () => {
  assert.match(SRC, /const AUTH_CLIENT_WAIT_MS = 15000;\n  async function authClientReady\(\) \{/);
  assert.match(SRC, /e\.code = "auth_not_ready"; e\.authMapped = true;/, 'authMapped: friendlyError shows the message as written');
  assert.match(SRC, /if \(!supaConfigured\(\)\) throw new Error\("Supabase not configured"\);/, 'not configured at all = the old answer at once');
});

await t('every sign-in-page entry point waits for the client instead of throwing', () => {
  for (const m of ['signIn(email, password, opts)', 'signUp(email, password, opts)', 'signInWithGoogle(redirectTo)', 'signInWithGoogleIdToken(token, nonce)',
                   'requestPasswordReset(email, opts)', 'resendSignup(email, opts)', 'verifyEmailLink(tokenHash, type)']) {
    const i = SRC.indexOf('    async ' + m + ' {\n');
    assert.ok(i > 0, m);
    assert.match(SRC.slice(i, i + 200), /^    async [^\n]+\n      await authClientReady\(\);/, m + ' starts with await authClientReady()');
  }
});

await t('race: signIn pressed before supabase-js has loaded waits and signs in (was "Supabase not configured")', async () => {
  const e = makeEnv();
  e.S.init().catch(() => {});
  const p = e.S.auth.signIn('owner@a.test', 'correct horse battery', {});
  let state = 'pending'; p.then(() => { state = 'ok'; }, (x) => { state = 'err:' + x.message; });
  await sleep(250);
  assert.equal(state, 'pending', 'signIn waits while the library is still loading');
  assert.ok(e.scripts.length >= 1, 'init() asked for the library');
  e.libLoads();
  const u = await withTimeout(p, 5000);
  assert.equal(u && u.id, 'u-race');
  assert.ok(e.calls.some((c) => c[0] === 'signInWithPassword' && c[1] === 'owner@a.test'));
});

await t('race: forgot password, resend and Google pressed early also wait for the client', async () => {
  const e = makeEnv();
  const ps = [e.S.auth.requestPasswordReset('owner@a.test', {}), e.S.auth.resendSignup('owner@a.test', {}), e.S.auth.signInWithGoogle('https://www.helm.events/login.html')];
  await sleep(120);
  e.libLoads();
  const r = await withTimeout(Promise.allSettled(ps), 5000);
  assert.deepEqual(r.map((x) => x.status), ['fulfilled', 'fulfilled', 'fulfilled'], JSON.stringify(r.map((x) => x.reason && x.reason.message)));
  assert.ok(e.calls.some((c) => c[0] === 'signInWithOAuth'));
});

await t('the library never arrives (blocked / offline): a plain-English error, not "Supabase not configured"', async () => {
  const e = makeEnv();
  const p = e.S.auth.signIn('owner@a.test', 'pw-pw-pw-pw', {});
  await sleep(50);
  e.libFails();
  const err = await withTimeout(p.then(() => null, (x) => x), 5000);
  assert.ok(err, 'signIn must fail');
  assert.equal(err.code, 'auth_not_ready');
  assert.equal(err.authMapped, true);
  assert.match(err.message, /still loading the sign-in\. Check your internet connection, then try again\./);
  assert.doesNotMatch(err.message, /Supabase/);
});

await t('once the client exists, signIn goes straight on (no wait)', async () => {
  const e = makeEnv();
  const ip = e.S.init(); await sleep(10); e.libLoads(); await withTimeout(ip, 5000);
  const t0 = Date.now();
  await withTimeout(e.S.auth.signIn('owner@a.test', 'correct horse battery', {}), 2000);
  assert.ok(Date.now() - t0 < 1000);
});

console.log(`e2e-login-race: ${n} passed`);
