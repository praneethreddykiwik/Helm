// r320-short-signup.test.mjs - R320 (owner 2026-12-22 "start the shorter sign-up screens"): behind
// HELM_FEATURES.signupSteps (on for staging / previews / localhost, off on helm.events) the sign-up asks the password
// once and "Your studio" is 3 short screens (name / where you work / events + team size, Skip). Same fields, same checks,
// same server calls; the old single form stays when the switch is off.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const CFG = read('public/config.js'), SF = read('public/signup-flow.js'), LG = read('public/login.html');
const F = require('../public/signup-flow.js');

function flagFor(host) {
  const line = CFG.split('\n').find((l) => l.includes('signupSteps:'));
  const win = { HELM_FEATURES: {} };
  vm.runInNewContext(line, { window: win, location: { hostname: host } });
  return win.HELM_FEATURES.signupSteps;
}
t('signupSteps: ON on staging / previews / localhost, OFF on helm.events + www.helm.events', () => {
  assert.equal(flagFor('helm-v01.vercel.app'), true);
  assert.equal(flagFor('localhost'), true);
  assert.equal(flagFor('helm.events'), false);
  assert.equal(flagFor('www.helm.events'), false);
});
t('spPageOf: an error goes back to the screen that asks it', () => {
  assert.equal(F.spPageOf({ name: 'x' }), 1);
  assert.equal(F.spPageOf({ name: 'x', city: 'y' }), 1, 'the first screen first');
  assert.equal(F.spPageOf({ state: 'x' }), 2);
  assert.equal(F.spPageOf({ country: 'x' }), 2);
  assert.equal(F.spPageOf({ city: 'x' }), 2);
  assert.equal(F.spPageOf({}), 0);
  assert.equal(F.spPageOf(null), 0);
  const v = F.detailsCheck({ name: 'Aurora Events', city: 'H', state: '' }, ['Telangana']);
  assert.equal(F.spPageOf(v.errors), 2, 'detailsCheck errors map onto the screens');
});
t('the screens: Next checks only that screen; the last screen is the old Continue; Back / Skip; back from step 4 = screen 3', () => {
  assert.match(SF, /function shortOn\(\) \{ return !!\(global\.HELM_FEATURES && global\.HELM_FEATURES\.signupSteps === true\); \}/);
  assert.match(SF, /if \(SP\.on && SP\.page < 3\) \{ spNext\(\); return; \}/);
  assert.match(SF, /var spBack = SP\.on && !v\.ok \? \(spPageOf\(v\.errors\) \|\| 3\) : 0;/);
  assert.match(SF, /if \(spBack\) \{ spGo\(spBack, f\); return; \}/, 'back to that screen, cursor in the field with the error');
  assert.match(SF, /\[\["", "Not sure"\]\]\.concat\(TEAM_SIZES\)/, 'the team size can be cleared again');
  assert.match(SF, /if \(shortOn\(\)\) \{ spBuild\(\); spGo\(1\); \}/);
  assert.match(SF, /if \(SP\.on\) spGo\(3\);   \/\/ R320: back from "How to start"/);
  assert.match(SF, /skip\.addEventListener\("click", function \(\) \{ if \(f\.requestSubmit\) f\.requestSubmit\(sub\); else sub\.click\(\); \}\);/, 'Skip = Continue with what is picked');
  assert.match(SF, /sel\.value = t\[0\]; sel\.dispatchEvent\(new Event\("change", \{ bubbles: true \}\)\);/, 'team chips set the same dropdown the save reads');
  const sp = SF.slice(SF.indexOf('function spBuild()'), SF.indexOf('var draftWired = false;'));
  assert.ok(!/innerHTML|\.rpc\(|fetch\(/.test(sp), 'DOM only, no new server calls');
});
t('password once: the hidden confirm box always holds the same password, so every old check still runs', () => {
  assert.match(SF, /doc\.documentElement\.classList\.add\("su-pw1"\);/);
  assert.match(SF, /if \(pw2\.value !== pw\.value\) \{ pw2\.value = pw\.value;/);
  assert.match(SF, /if \(lf\) lf\.addEventListener\("submit", sync, true\);/, 'synced before the form checks run');
  assert.match(SF, /if \(row && row\.hidden\) return;   \/\/ sign-up only/, 'sign-in never fills the hidden box');
  assert.match(LG, /if\(!\/\^\(www\\\.\)\?helm\\\.events\$\/i\.test\(l\.hostname\)\)c\.add\("su-pw1"\);/, 'no flash of the confirm box on staging');
  assert.match(LG, /html\.su-pw1 #pw2Row,html\.su-pw1\.is-signup #pw2Row\[hidden\]\{display:none!important\}/);
  assert.match(LG, /if\(String\(\$\("#pw2"\)\.value\)\.normalize\("NFC"\)!==String\(pw\)\.normalize\("NFC"\)\)/, 'the match check is unchanged');
});
t('login.html CSS: only the current screen shows; nothing uses inline styles', () => {
  assert.match(LG, /#onboardForm\[data-page="1"\] \[data-sp="2"\]/);
  assert.match(LG, /#onboardForm\[data-page\] \[data-sp="0"\]/);
  assert.match(LG, /@media \(prefers-reduced-motion:reduce\)\{\.sp-page\{animation:none\}/);
});
console.log(`\nR320 short sign-up: ${n} groups passed`);
