// r318-trial-onboarding.test.mjs - R318 (owner 2026-12-22, monday-style trial plan, batch 1, no SQL): the trialV2
// switch (on for staging / previews / localhost, off on helm.events), the welcome's "Your first 3 minutes" step
// (pickSample / sampleHref / sampleLabel), the trial meter under the strip (meterRows), the dashboard invite nudge
// (inviteNudgeOn), "See plans" on the trial notice for admins, and the stale "e-mail limit" trial text.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

const CFG = read('public/config.js'), TD = read('public/trial-demo.js'), TJS = read('public/trial.js'), TL = read('public/trial-lock.js');
const GS = read('public/getting-started.js'), API = read('public/store-api.js'), DASH = read('public/dashboard.html'), ISS = read('public/invite-site-share.js');

// ---- the switch: evaluate config.js's trialV2 line for a few host names ------------------------------------------
function flagFor(host) {
  const line = CFG.split('\n').find((l) => l.includes('trialV2:'));
  const win = { HELM_FEATURES: {} };
  vm.runInNewContext(line, { window: win, location: { hostname: host } });
  return win.HELM_FEATURES.trialV2;
}
t('trialV2: ON on staging / previews / localhost, OFF on helm.events + www.helm.events', () => {
  assert.equal(flagFor('helm-v01.vercel.app'), true);
  assert.equal(flagFor('helm-git-feat-x.vercel.app'), true);
  assert.equal(flagFor('localhost'), true);
  assert.equal(flagFor('127.0.0.1'), true);
  assert.equal(flagFor('helm.events'), false);
  assert.equal(flagFor('www.helm.events'), false);
  assert.equal(flagFor('WWW.HELM.EVENTS'), false, 'case-insensitive');
  assert.equal(flagFor('helm.events.evil.com'), true, 'only the exact live hosts are live');
});

// ---- trial-demo.js pure helpers (loaded without a page) ------------------------------------------------------------
const win = { location: { pathname: '/quotes', search: '' }, localStorage: { getItem: () => null, setItem() {}, removeItem() {} } };
vm.runInNewContext(TD.replace('(typeof window !== "undefined" ? window : globalThis)', '(window)'), { window: win, globalThis: win, setTimeout, clearTimeout, Promise, console });
const D = win.HelmTrialDemo;
const L = [
  { id: '11111111-1111-1111-1111-111111111111', eventType: 'Wedding', title: 'Demo · Ananya & Vikram Wedding' },
  { id: '22222222-2222-2222-2222-222222222222', eventType: 'Engagement', title: 'Demo · Rohit & Meera Engagement' },
  { id: '33333333-3333-3333-3333-333333333333', eventType: 'Corporate', title: 'Demo · TechNova Annual Day' },
];
t('pickSample: the studio\'s own kind of event first, else the first sample, none -> null', () => {
  assert.equal(D.pickSample(L, ['corporate']).id, L[2].id);
  assert.equal(D.pickSample(L, ['conference']).id, L[2].id, 'conference -> corporate sample');
  assert.equal(D.pickSample(L, ['reception']).id, L[0].id, 'reception -> wedding sample');
  assert.equal(D.pickSample(L, ['concert', 'engagement']).id, L[1].id, 'the first ticked type that HAS a sample wins');
  assert.equal(D.pickSample(L, ['concert']).matched, false);
  assert.equal(D.pickSample(L, ['concert']).id, L[0].id, 'nothing matches -> the first (booked) sample');
  assert.equal(D.pickSample(L, null).id, L[0].id);
  assert.equal(D.pickSample([], ['wedding']), null);
  assert.equal(D.pickSample(null, null), null);
  assert.equal(D.pickSample([{ id: '' }, null, { eventType: 'Wedding' }], ['wedding']), null, 'rows without an id are ignored');
  assert.equal(D.pickSample(L, ['WEDDING']).id, L[0].id, 'case-insensitive');
});
t('sampleHref: only a real uuid becomes a builder link, opened in 3D; sampleLabel names the kind of event', () => {
  assert.equal(D.sampleHref(L[0].id), 'builder.html?quote=11111111-1111-1111-1111-111111111111&mode=3d');
  assert.equal(D.sampleHref('javascript:alert(1)'), null);
  assert.equal(D.sampleHref('../x'), null);
  assert.equal(D.sampleHref(null), null);
  assert.equal(D.sampleLabel({ eventType: 'Wedding' }), 'Open the sample wedding in 3D');
  assert.equal(D.sampleLabel({ eventType: 'Political rally' }), 'Open the sample political rally in 3D');
  assert.equal(D.sampleLabel({ eventType: 'Corporate' }), 'Open the sample corporate event in 3D');
  assert.equal(D.sampleLabel({ eventType: 'Product launch' }), 'Open the sample product launch in 3D');
  assert.equal(D.sampleLabel({ eventType: '<b>x</b>' }), 'Open a sample event in 3D', 'odd values are never shown');
  assert.equal(D.sampleLabel(null), 'Open a sample event in 3D');
});
t('welcome: the invite step + "Your first 3 minutes" only with trialV2; the old flow stays as it was without it', () => {
  assert.match(TD, /function v2\(\) \{ return !!\(global\.HELM_FEATURES && global\.HELM_FEATURES\.trialV2 === true\); \}/);
  assert.match(TD, /function afterInvite\(\) \{ if \(v2\(\)\) stepFirstWin\(\); else finishWelcome\(dlg\); \}/);
  assert.match(TD, /btn\(v2\(\) \? "I’ll do it later" : "Skip", "btn", \(\) => afterInvite\(\)\)/);
  assert.ok(!/=> finishWelcome\(dlg\)\);\n\s*row\.appendChild\(skip\)/.test(TD), 'Skip no longer finishes directly');
  // the first-win step: marks the welcome done, never sends anything, opens only the builder link it built itself
  const fw = TD.slice(TD.indexOf('function stepFirstWin()'), TD.indexOf('keepOpen(dlg);   // finish or skip'));
  assert.match(fw, /st\.trialOrg\.welcomeDone\(\)/);
  assert.match(fw, /sampleHref\(p\.id\)/);
  assert.match(fw, /Promise\.race\(\[doneP, new Promise\(\(r\) => setTimeout\(r, 4000\)\)\]\)\.then\(\(\) => \{ finishDlg\(dlg\); global\.location\.assign\(href\); \}\)/, 'the welcome is saved before leaving');
  assert.match(fw, /"Show me the dashboard first"/);
  assert.match(fw, /Go to my dashboard/, 'no sample with a floor plan -> the dashboard');
  assert.ok(!/invitations|sendNow|rpc\(|fetch\(|innerHTML/.test(fw), 'no sending, no raw HTML in the step');
});
t('store: trialFacts also lists every sample floor plan (booked first) with its event type and title', () => {
  assert.match(API, /out = \{ eventId: null, layoutQuoteId: null, ownQuoteSent: false, layouts: \[\] \}/);
  assert.match(API, /select\("id,title,event_type,lifecycle_stage,event_date,deleted_at"\)\.eq\("is_demo", true\)/);
  assert.match(API, /out\.layouts = demo\.filter\(has\)/);
});

// ---- trial.js: the meter -----------------------------------------------------------------------------------------
const trial = require('../public/trial.js');
t('meterRows: last day, each list "x of 2 used" (never above the cap), the team; nothing -> day + team only', () => {
  const r = trial.meterRows({ trial: true, cap: 2, used: { quotes: 1, leads: 2, inventory_items: 0, vendors: 5, crew_members: 0, venues: 0 } }, '27 Oct 2026');
  assert.deepEqual(r.map((x) => x.k), ['end', 'quotes', 'leads', 'inventory_items', 'vendors', 'crew_members', 'venues', 'team']);
  assert.equal(r[0].value, '27 Oct 2026');
  assert.equal(r[1].value, '1 of 2 used'); assert.equal(r[1].full, false);
  assert.equal(r[2].value, '2 of 2 used'); assert.equal(r[2].full, true);
  assert.equal(r[4].value, '2 of 2 used', 'an old over-the-cap count shows as the cap'); assert.equal(r[4].full, true);
  assert.equal(r[7].value, 'You + up to 2 teammates');
  assert.equal(trial.meterRows(null, '', false)[0].value, 'The studio admin + up to 2 teammates', 'a teammate is not "You + 2"');
  assert.equal(trial.meterRows(null, '', true)[0].value, 'You + up to 2 teammates');
  assert.deepEqual(trial.meterRows(null, '').map((x) => x.k), ['team']);
  assert.deepEqual(trial.meterRows({ trial: false }, '1 Jan 2027').map((x) => x.k), ['end', 'team'], 'paid studio: no counts');
  assert.deepEqual(trial.meterRows({ trial: true, used: { quotes: 'x' } }, '').map((x) => x.k), ['team'], 'bad numbers left out');
});
t('trial.js: the strip title is a button only with trialV2 and only while the trial runs (ended = plain text)', () => {
  assert.match(TJS, /if \(!spec\.locked && v2On\(\)\) \{/);
  assert.match(TJS, /b\.setAttribute\("aria-expanded", "false"\);/);
  assert.match(TJS, /btn\.setAttribute\("aria-expanded", "true"\); btn\.setAttribute\("aria-controls", "helmTrialMeter"\)/, 'aria-controls only while open');
  assert.match(TJS, /doc\.addEventListener\("keydown", escKey, true\)/, 'Escape closes it from anywhere');
  assert.match(TJS, /bar\.parentNode\.insertBefore\(box, bar\.nextSibling\)/, 'outside the live status strip');
  const tm = TJS.slice(TJS.indexOf('function toggleMeter('), TJS.indexOf('function render(spec)'));
  assert.ok(!/innerHTML/.test(tm), 'textContent only');
  assert.match(tm, /st\.subscription\.limits\(\)/);
  assert.match(API, /const TRIAL_BANNER_VERSION = "22";/);
});

// ---- getting-started.js: the invite nudge ----------------------------------------------------------------------------
const G = require('../public/getting-started.js');
const M = (done, admin = true) => ({ trial: true, admin, steps: [{ key: 't_event', done: true }, { key: 't_team', done }] });
const T = (left, state = 'trial') => ({ state, days_left: left });
t('inviteNudgeOn: trial admin, from day 2, nobody invited yet, not hidden today', () => {
  assert.equal(G.inviteNudgeOn(M(false), T(6), 8, false), true);
  assert.equal(G.inviteNudgeOn(M(false), T(0), 8, false), true, 'last day still nudges');
  assert.equal(G.inviteNudgeOn(M(false), T(8), 8, false), false, 'not on the first day');
  assert.equal(G.inviteNudgeOn(M(false), T(7), 8, false), true, 'day 2 (7 left: day 1 = 8 left in my_trial_status)');
  assert.equal(G.inviteNudgeOn(M(true), T(5), 8, false), false, 'someone invited -> gone');
  assert.equal(G.inviteNudgeOn(M(false, false), T(5), 8, false), false, 'teammates never see it');
  assert.equal(G.inviteNudgeOn(M(false), T(5), 8, true), false, '"Not now" hides it today');
  assert.equal(G.inviteNudgeOn(M(false), T(5, 'ended'), 8, false), false, 'ended trial');
  assert.equal(G.inviteNudgeOn({ trial: true, admin: true, steps: [{ key: 't_event', done: false }] }, T(5), 8, false), false, 'no team step (role cannot invite)');
  assert.equal(G.inviteNudgeOn({ trial: false, admin: true, steps: [{ key: 't_team', done: false }] }, T(5), 8, false), false, 'paid list');
  assert.equal(G.inviteNudgeOn(M(false), null, 8, false), false);
  assert.equal(G.inviteNudgeOn(M(false), T(6), undefined, false), true, 'default 8 days');
});
t('getting-started.js: the nudge is DOM-only, behind trialV2, links to Users & invites only', () => {
  const rn = GS.slice(GS.indexOf('function renderInviteNudge('), GS.indexOf('// stroke-dashoffset'));
  assert.match(rn, /HELM_FEATURES\.trialV2 === true/);
  assert.match(rn, /go\.href = "control\.html#users"/);
  assert.ok(!/innerHTML/.test(rn));
  assert.ok(!/e-mail works in the trial/.test(GS), 'stale comment fixed');
});

// ---- trial-lock.js: "See plans" for admins only, behind trialV2 ---------------------------------------------------------
t('trial-lock.js: the "Not available" notice offers See plans to an admin (same-site /checkout link)', () => {
  const no = TL.slice(TL.indexOf('function noteOpts()'), TL.indexOf('function note(msg)'));
  assert.match(no, /HELM_FEATURES\.trialV2 === true/);
  assert.match(no, /if \(role === "admin"\) \{ o\.href = plansHref\(\); o\.linkLabel = "See plans";/);
  assert.match(TL, /return "\/checkout\?next=" \+ encodeURIComponent\(pg \+ "\.html"\);/);
  assert.match(TL, /BPUI\.toast\(msg, noteOpts\(\)\)/);
});

// ---- wording + tour -----------------------------------------------------------------------------------------------------
t('wording: no trial text promises sending to clients; the dashboard tour explains the meter', () => {
  assert.ok(!/30 a day, 5 to one address/.test(ISS));
  assert.match(ISS, /nothing is sent to clients during the free trial/);
  assert.match(DASH, /HELM_FEATURES\|\|\{\}\)\.trialV2===true\?" Tap the “Free trial” strip at the top any time to see what you have used\.":""/);
});

console.log(`\nR318 trial onboarding: ${n} groups passed`);
