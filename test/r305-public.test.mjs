// R305 (owner review, 16 Dec 2026): public pages, sign-in links, invitation, closure, media. The database side (0484) is proven in
// tests/db/r305-public.sql, the functions in tests/edge/r305-public.test.ts.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const tick = () => new Promise((s) => setTimeout(s, 0));

/* ---- /auth/confirm: every kind of e-mail link, run for real with a fake page ---- */
const CORE = require('../public/auth-confirm-core.js'), INV = 'a1'.repeat(24);
async function openLink(type, o = {}) {
  const els = {}, el = (id) => els[id] || (els[id] = { id, hidden: id === '#switchBtn', textContent: '', attrs: {}, on: {}, parentNode: { replaceChild(n) { els[id] = n; } },
    cloneNode() { const c = el('clone' + id); delete els['clone' + id]; c.id = id; c.parentNode = this.parentNode; return c; }, addEventListener(e, f) { this.on[e] = f; }, setAttribute(k, v) { this.attrs[k] = v; }, focus() {} });
  const out = { to: null, marks: [], signOuts: 0 };
  const next = o.next === undefined ? '/login?invite=' + INV : o.next;
  const auth = { enabled: () => true, user: () => o.signedIn || null, pendingUser: () => null,
    verifyEmailLink: async (h, t) => { out.verified = t; if (o.error) throw o.error; return { user: { id: 'u1', email: 'neha@studio.test' }, session: o.session !== false }; },
    needsPassword: async () => (o.np === undefined ? null : o.np), markInviteLinkSession: (need) => out.marks.push(need), signOut: async () => { out.signOuts++; }, signupStartedHere: () => !!o.here };
  const location = { search: '?token_hash=' + 'f'.repeat(56) + '&type=' + type + '&next=' + encodeURIComponent(next), origin: 'https://www.helm.events', pathname: '/auth/confirm', replace: (u) => { out.to = u; } };
  const win = { HelmAuthConfirm: CORE, location, history: { replaceState() {} }, addEventListener() {}, BPStore: { init: async () => {}, auth } };
  vm.runInNewContext(r('public/auth-confirm.js'), Object.assign(win, { window: win, document: { querySelector: el, addEventListener() {} }, URL, setTimeout, sessionStorage: { setItem() {} }, localStorage: { length: 0 }, console }));
  for (let i = 0; i < 6; i++) await tick();
  if (o.click !== false && els['#switchBtn'] && !els['#switchBtn'].hidden && els['#switchBtn'].on.click) { await els['#switchBtn'].on.click(); for (let i = 0; i < 6; i++) await tick(); }
  out.title = (els['#title'] || {}).textContent; out.btn = (els['#switchBtn'] || {}).textContent;
  return out;
}
test('invite link: the person ALWAYS chooses a password, also when one is already on the login', async () => {
  for (const np of [false, true, null]) {
    const x = await openLink('invite', { np });
    assert.deepEqual([x.to, x.marks], ['/login?invite=' + INV, [true]], 'np=' + np);
  }
});
test('magic link of an invitation: a real account is not asked again, one without a password is', async () => {
  assert.deepEqual((await openLink('magiclink', { np: false })).marks, [false]);
  assert.deepEqual((await openLink('magiclink', { np: true })).marks, [true]);
  assert.deepEqual((await openLink('magiclink', {})).marks, [false]);
  assert.equal((await openLink('magiclink', {})).to, '/login?invite=' + INV);
});
test('reset, sign-up and expired links go where they went before', async () => {
  assert.equal((await openLink('recovery', { next: '/reset-password' })).to, '/reset-password?via=confirm');
  assert.equal((await openLink('recovery', { next: '/reset-password', signedIn: { id: 'x', email: 'other@studio.test' } })).signOuts, 1);
  assert.equal((await openLink('signup', { next: '/login.html', here: true })).to, '/login.html');
  assert.equal((await openLink('email', { next: '/login.html' })).to, '/login.html');
  assert.match((await openLink('invite', { error: { code: 'otp_expired' } })).to, /^\/login\?invite=a1.*&error_code=otp_expired$/);
});
test('changing the e-mail: after the first of two links nobody is told it is done', async () => {
  assert.equal((await openLink('email_change', { next: '/login.html', session: false })).to, '/login?confirmed=email_change_half');
  assert.equal((await openLink('email_change', { next: '/login.html' })).to, '/login?confirmed=email_change');
  const l = r('public/login.html');
  assert.match(l, /"email_change_half"\?"One more step: also open the link we sent to your other address\. Until then, sign in with your old address\."/);
  assert.match(r('public/auth-ui.js'), /both your current and your new address/);
});
const fnSrc = (src, name) => { const i = src.search(new RegExp('(async )?function ' + name + '\\(')); assert.ok(i > 0, name); let d = 0, k = src.indexOf('{', src.indexOf(')', i)); const a = k; do { if (src[k] === '{') d++; if (src[k] === '}') d--; k++; } while (d); return src.slice(i, k) + (a ? '' : ''); };
test('invitation password step: typing the password the login already has still lets the person in, and saves the name', async () => {
  const s = r('public/store-api.js'), i = s.indexOf('async setInvitePassword('), body = s.slice(i, s.indexOf('\n    },', i) + 6);
  const mk = (answers) => { const calls = [], store = {}; const obj = vm.runInNewContext('({' + body + '})', { supa: { auth: { updateUser: async (a) => { calls.push(Object.keys(a)); return answers.shift(); } } }, invitePwPending: () => true, passwordProblem: () => null,
    global: {}, authError: (e) => Object.assign(new Error(e.message), { code: 'x' }), currentUser: { id: 'u' }, sessionStorage: { removeItem: (k) => { store.removed = k; } }, INVITE_SET_PW_KEY: 'k' }); return { obj, calls, store }; };
  let t = mk([{ data: { user: { id: 'u' } }, error: null }]); assert.equal(await t.obj.setInvitePassword('Abc!12345678', 'Neha'), true); assert.deepEqual(t.calls, [['password', 'data']]);
  t = mk([{ data: null, error: { code: 'same_password', message: 'New password should be different from the old password.' } }, { data: { user: { id: 'u' } }, error: null }]);
  assert.equal(await t.obj.setInvitePassword('Abc!12345678', 'Neha'), true); assert.deepEqual(t.calls, [['password', 'data'], ['data']]); assert.equal(t.store.removed, 'k');
  t = mk([{ data: null, error: { message: 'Current password required' } }]);
  await assert.rejects(t.obj.setInvitePassword('Abc!12345678', 'Neha'), /Forgot password/);
  t = mk([{ data: null, error: { code: 'weak_password', message: 'weak' } }]);
  await assert.rejects(t.obj.setInvitePassword('Abc!12345678', 'Neha'), /weak/); assert.equal(t.store.removed, undefined);
});
test('sign-in page: "access turned off" card before "Create your studio"; the temporary-password label hides with its box', () => {
  const l = r('public/login.html');
  const f = fnSrc(l, 'routeSignedIn');
  assert.ok(f.indexOf('accessTurnedOff()') > f.indexOf('operatorToHq()') && f.indexOf('accessTurnedOff()') < f.indexOf('showOnboarding()'));
  assert.match(l, /id="accessOffCard" hidden/); assert.match(l, /"#accessOffCard",/);
  assert.match(l, /curLbl\.style\.display=on\?"block":"none"/);
});

/* ---- invitation: two people editing ---- */
const ST = r('public/invite-studio.html');
async function merge(base, mine, fresh, baseUp = 'old') {
  const g = (d) => ({ title: d.names || 'Invitation', template: d.t || 'eternal', event_type: 'wedding', data: Object.assign({}, d, { t: undefined }) });
  const ctx = { form: JSON.parse(JSON.stringify(mine)), qid: 'q', site: { id: 's' }, BPStore: { sites: { forQuote: async () => fresh } }, netRetry: (f) => f(), paintSettings() {}, preview() {} };
  ctx.gather = () => g(ctx.form); ctx.fill = (s) => { ctx.form = Object.assign({}, s.data, { t: s.template }); ctx.site = s; };
  vm.createContext(ctx);
  vm.runInContext('let BASE, BASE_UP; ' + ST.match(/const ONE_CHOICE=.*/)[0] + '\n' + fnSrc(ST, 'takeOthersChanges') + '\nfunction setB(b,u){ BASE=b; BASE_UP=u; }', ctx);
  ctx.setB(base && g(base), baseUp);
  const kept = await ctx.takeOthersChanges(); return { kept, form: JSON.parse(JSON.stringify(ctx.gather().data)) };
}
test('two editors: each keeps the other one\'s change; the own change wins on the same field', async () => {
  const base = { names: 'A', venue: '', message: '', photos: [], photoPlaces: [] };
  const row = (d) => ({ id: 's', updated_at: 'new', template: 'eternal', event_type: 'wedding', data: Object.assign({}, base, d) });
  assert.deepEqual(await merge(base, { ...base, message: 'Welcome' }, row({ venue: 'Palm' })), { kept: true, form: { ...base, message: 'Welcome', venue: 'Palm' } });
  assert.equal((await merge(base, { ...base, venue: 'Mine' }, row({ venue: 'Theirs' }))).form.venue, 'Mine');
  assert.equal((await merge({ ...base, venue: 'Old' }, { ...base, venue: '' }, row({ venue: 'Old', message: 'x' }))).form.venue, '', 'a field emptied here stays empty');
  assert.deepEqual((await merge(base, { ...base, photos: ['p1'], photoPlaces: ['cover'] }, row({ photos: ['q'], photoPlaces: ['gallery'] }))).form.photos, ['p1']);
  assert.equal((await merge(base, { ...base, venue: 'V' }, { ...row({}), updated_at: 'old' })).kept, false, 'nothing new: the form is not touched');
  assert.deepEqual((await merge(base, { ...base, venue: 'V' }, { id: 's', updated_at: 'n', data: {} }, null)).form.venue, 'V', 'a row this page just made');
});
test('guest replies: hidden ones are not in the CSV, the button is only for editors', () => {
  assert.match(fnSrc(ST, 'downloadCsv'), /\.filter\(x=>!x\.hidden\)/);
  assert.match(fnSrc(ST, 'paintReplies'), /const canHide=!readOnly && rows\.some/);
  assert.match(r('public/store-api.js'), /rsvpHide: \(id, hidden\) => rpc\("event_site_rsvp_hide"/);
});

/* ---- closure + media ---- */
test('closure: typed feedback is saved before closing, approving or re-opening; a failed save stops it', async () => {
  const c = r('public/closure.html');
  for (const [f, call] of [['finishClose', 'setClosed('], ['approveReq', 'decideClose('], ['reopenEvent', 'closure.reopen(']]) { const s = fnSrc(c, f); assert.ok(s.indexOf('flushFeedback(') > 0 && s.indexOf('flushFeedback(') < s.indexOf(call), f); }
  const run = async (dirtyAfter, start = true) => { let d = start, saved = 0, toast = ''; const ctx = { dirty: { isDirty: () => d }, save: async () => { saved++; d = dirtyAfter; }, BPUI: { toast: (t) => { toast = t; } } };
    vm.createContext(ctx); vm.runInContext(fnSrc(c, 'flushFeedback'), ctx); return [await ctx.flushFeedback('closed'), saved, toast]; };
  assert.deepEqual(await run(false), [true, 1, '']); assert.deepEqual(await run(false, false), [true, 0, '']);
  const bad = await run(true); assert.equal(bad[0], false); assert.match(bad[2], /the event was not closed/);
});
test('media: private until ticked; a share page is a link, a direct picture stays a picture', () => {
  const m = r('public/media.html'), p = r('public/portal.html');
  assert.match(m, /<input type="checkbox" id="m_gal"> Show in client gallery/); assert.match(m, /in_gallery:inGal/); assert.doesNotMatch(m, /in_gallery:true \}/);
  const re = (s) => eval(s.match(/const isSharePage=.*?(\/\^https.*\/i)\.test/)[1]);
  assert.equal(String(re(m)), String(re(p)), 'same rule on both pages');
  for (const u of ['https://drive.google.com/file/d/1AbC/view?usp=sharing', 'https://drive.google.com/open?id=1', 'https://www.dropbox.com/scl/fi/x/a.jpg?rlkey=1&dl=0', 'https://photos.app.goo.gl/abc', 'https://1drv.ms/i/s!x']) assert.ok(re(m).test(u), u);
  for (const u of ['https://cdn.example.com/a.jpg', 'https://www.dropbox.com/s/x/a.jpg?raw=1', 'https://lh3.googleusercontent.com/x', 'https://drive.google.com/uc?id=1', 'https://example.com/drive.google.com/file/a.jpg']) assert.ok(!re(m).test(u), u);
});

/* ---- package messages that are not sent yet ---- */
test('package messages: while the sender is off the screens say so', () => {
  const ctx = { SUPABASE_CONFIG: { liveChannels: { pkgNotify: false } } };
  const P = r('public/pkg-review.js'), src = fnSrc(P, 'notifyOff') + '\n' + fnSrc(P, 'reviewOutcome');
  const out = (cfg) => vm.runInNewContext('const global=this;' + src + ';reviewOutcome({}, "decline").msg', cfg);
  assert.match(out(ctx), /please let them know too/); assert.match(out({ SUPABASE_CONFIG: { liveChannels: { pkgNotify: true } } }), /we are telling the client/);
  assert.match(r('public/config.js'), /pkgNotify: false,/, 'the switch stays off');
  assert.match(P, /if \(!s\.pkg_require_otp\) cb\.disabled = true;/, 'a studio that has it on can still turn it off');
});

/* ---- website ---- */
test('pricing page: Enterprise stays when HQ has no such plan; a plan HQ removed still hides', async () => {
  const card = (code) => ({ hidden: false, getAttribute: () => code, querySelector: () => null });
  const cards = ['starter', 'studio', 'enterprise'].map(card), plans = [{ code: 'starter', name: 'Starter' }];
  vm.runInNewContext(r('public/pricing-live.js'), { window: { SUPABASE_CONFIG: { url: 'https://abc.supabase.co', anonKey: 'k' } }, document: { querySelectorAll: () => cards }, fetch: async () => ({ ok: true, json: async () => plans }), setTimeout: () => 1, clearTimeout() {}, AbortController });
  await tick(); await tick();
  assert.deepEqual(cards.map((c) => c.hidden), [false, true, false]);
});
test('website words match the product: trial, reminders', () => {
  for (const f of ['home-guide.js', 'pricing.html', 'services.html', 'index.html']) assert.doesNotMatch(r('public/' + f), /with the full product|send a client a proposal|try every feature|two hours before call|run a real event (end to end|through it)/i, f);
  assert.match(r('public/home-guide.js'), /Sending to clients, downloads, imports and photo renders unlock on a paid plan/);
  assert.match(r('public/pricing.html'), /Sending to clients, downloads, imports and photo renders unlock on a paid plan/);
});
test('demo studio: the client pays the proposal total with GST', () => {
  const d = r('public/demo.js'), n = (re) => Number(d.match(re)[1]), total = n(/clientTotal: (\d+)/);
  const lines = [...d.match(/lines: (\[\[.*?\]\]),\n/)[1].matchAll(/, (\d+), (\d+)\]/g)].reduce((a, m) => a + m[1] * m[2], 0);
  assert.equal(total, Math.round(lines * 1.18)); assert.equal(n(/settlement: \{\s+quote: (\d+)/), lines);
  assert.equal([...d.match(/payments: \[(.*)\],\n/)[1].matchAll(/, (\d{5,}), [01]\]/g)].reduce((a, m) => a + Number(m[1]), 0), total);
});
test('no script looks for the old year element on Services and About; phone menu locks <html>; home opens on its section', () => {
  for (const f of ['services', 'about']) assert.doesNotMatch(r('public/' + f + '.html'), /getElementById\("yr"\)/);
  assert.match(r('public/site-header.css'), /body\.sh-lock\{overflow:visible\}html:has\(body\.sh-lock\)\{overflow:hidden\}/);
  const h = r('public/home.js'); assert.match(h, /window\.addEventListener\('load', landOnLoad\)/); assert.match(h, /navs\[0\]\.type !== 'navigate'/);
});
