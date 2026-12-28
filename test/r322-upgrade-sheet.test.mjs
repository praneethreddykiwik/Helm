// r322-upgrade-sheet.test.mjs - R322 (monday-style trial plan round 8, no SQL): the upgradeSheet switch and the
// "Before you choose" panel on checkout.html for a free-trial studio - what you keep (own work only), a suggested plan
// from the sign-up team size, and the request status line after Contact sales.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

const CFG = read('public/config.js'), CO = read('public/checkout.js'), COH = read('public/checkout.html'), US = read('public/upgrade-sheet.js');
const U = require('../public/upgrade-sheet.js');

function flagFor(host) {
  const line = CFG.split('\n').find((l) => l.includes('upgradeSheet:'));
  const win = { HELM_FEATURES: {} };
  vm.runInNewContext(line, { window: win, location: { hostname: host } });
  return win.HELM_FEATURES.upgradeSheet;
}
t('upgradeSheet: ON on staging / previews / localhost, OFF on helm.events + www', () => {
  assert.equal(flagFor('helm-v01.vercel.app'), true);
  assert.equal(flagFor('localhost'), true);
  assert.equal(flagFor('helm.events'), false);
  assert.equal(flagFor('www.helm.events'), false);
  assert.equal(flagFor('helm.events.evil.com'), true);
});

t('what you keep: own work counted, zeros and junk left out, plain sentence', () => {
  assert.deepEqual(U.keepItems({ used: { quotes: 2, leads: 1, venues: 0, vendors: -3, crew_members: 'x' } }), ['2 quotes', '1 lead']);
  assert.deepEqual(U.keepItems(null), []);
  assert.deepEqual(U.keepItems({ used: { inventory_items: 1, crew_members: 3 } }), ['1 inventory item', '3 staff members']);
  assert.equal(U.keepText(['2 quotes', '1 lead']), 'You made 2 quotes and 1 lead in your trial. Everything in your studio stays when you upgrade: your work, prices, settings and team. Afterwards you choose whether to keep the sample data.');
  assert.match(U.keepText(['2 quotes', '1 lead', '4 vendors']), /^You made 2 quotes, 1 lead and 4 vendors in your trial\./);
  assert.match(U.keepText([]), /^Everything in your studio stays when you upgrade/);
  assert.doesNotMatch(U.keepText(['2 quotes']), /kept: 2|Nothing is lost/, 'counts are what was made, never promised as kept');
});

t('suggested plan: from the sign-up team size, only when that plan is on offer', () => {
  const all = ['starter', 'studio', 'enterprise'];
  assert.equal(U.suggestPlan('1', all).code, 'starter');
  assert.match(U.suggestPlan('2-5', all).why, /choose Studio if you will be more than 3/);
  assert.equal(U.suggestPlan('6-15', all).code, 'studio');
  assert.equal(U.suggestPlan('16-50', all).code, 'enterprise');
  assert.equal(U.suggestPlan('51+', all).code, 'enterprise');
  assert.equal(U.suggestPlan('6-15', ['starter']), null, 'not on offer -> no suggestion');
  assert.equal(U.suggestPlan('', all), null);
  assert.equal(U.suggestPlan('lots', all), null);
});

t('status line: date in India time, plan name cleaned, stale / future / bad data -> nothing', () => {
  const now = Date.parse('2026-12-23T06:00:00Z');
  assert.equal(U.statusText({ at: '2026-12-22T20:00:00Z', plan: 'Studio' }, now), 'Requested 23 Dec: Studio plan. We\'ll be in touch within one working day.');
  assert.equal(U.statusText({ at: '2026-12-01T05:00:00Z', plan: 'Studio' }, now), 'You asked for the Studio plan on 1 Dec. Haven\'t heard from us? Use Contact sales again or write to sales@helm.events.', 'no stale promise');
  assert.equal(U.statusText({ at: '2026-12-23T05:00:00Z', plan: '<b>x</b>' }, now), 'Requested 23 Dec: bx/b plan. We\'ll be in touch within one working day.');
  assert.equal(U.statusText({ at: '2026-11-01T00:00:00Z', plan: 'Studio' }, now), '', 'older than 30 days');
  assert.equal(U.statusText({ at: '2027-01-01T00:00:00Z' }, now), '', 'in the future');
  assert.equal(U.statusText({ at: 'nope' }, now), '');
  assert.equal(U.statusText(null, now), '');
  assert.equal(U.keyFor('16726301-cec7-479f-9d25-9d5ec8c6c369'), 'helm_plan_request_16726301-cec7-479f-9d25-9d5ec8c6c369');
  assert.equal(U.keyFor('../x'), '', 'only a real studio id makes a storage key');
});

t('wiring: trial upgrade only, behind the switch, no markup strings, request noted after a saved request', () => {
  assert.match(CO, /if \(st\.upgrade && window\.HelmUpgradeSheet && window\.HelmUpgradeSheet\.on\(\)\)/);
  assert.ok(CO.indexOf('if (pick.plan) st.plan = pick.plan;') < CO.indexOf('if (sug && !pick.plan) st.plan = sug;'), 'suggestion after the pick');
  assert.ok(CO.indexOf('st.interval = "yearly"') < CO.indexOf('var sug = window.HelmUpgradeSheet.render'), 'suggestion after the billing period is known');
  assert.match(CO, /if \(!offered\(p\)\) setInterval_\("monthly"\);/, '"Show" never selects a plan that is off for the period');
  assert.match(CO, /\$\("#coSalesForm"\)\.hidden = true; \$\("#sdDone"\)\.hidden = false;\n\s+try \{ if \(window\.HelmUpgradeSheet\) window\.HelmUpgradeSheet\.noteRequest\(st\.org/, 'only after the server said received');
  assert.match(COH, /<section class="card uk" id="coKeep" aria-labelledby="ukH" hidden><\/section>/);
  assert.match(COH, /<script src="captcha\.js\?v=\d+"><\/script>\n<script src="upgrade-sheet\.js\?v=\d+"><\/script>\n<script src="\/plan-cards\.js/);
  assert.doesNotMatch(US, /innerHTML|insertAdjacentHTML|outerHTML/);
  assert.match(US, /function on\(\) \{ return !!\(global\.HELM_FEATURES && global\.HELM_FEATURES\.upgradeSheet === true\); \}/);
});

console.log(`\n${n} passed`);
