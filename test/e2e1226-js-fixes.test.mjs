// E2E-1226: the small JS / CI fixes from the 26 Dec end-to-end round (UNIT-01, SYS-02, SYS-06, PP-05, EDGE-04).
import assert from 'node:assert/strict'; import vm from 'node:vm'; import { readFileSync, readdirSync } from 'node:fs';
const r = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8'); let pass = 0, fail = 0;
const t = async (n, f) => { try { await f(); pass++; console.log('  ok  ' + n); } catch (e) { fail++; console.log('  FAIL ' + n + '\n       ' + e.message); } };

// ---- UNIT-01: CI installs a browser before npm test, and a browser check can no longer be skipped there
await t('UNIT-01 ci.yml installs Playwright Chromium (from the lockfile, no scripts) before npm test; every uses: stays SHA-pinned', () => {
  const ci = r('.github/workflows/ci.yml'), i = ci.indexOf('npx playwright install --with-deps chromium'), j = ci.indexOf('run: npm test');
  assert.ok(i > 0 && j > i, 'the install step comes before npm test');
  assert.match(ci, /npm ci --ignore-scripts --no-audit --no-fund\n\s+npx playwright install --with-deps chromium/);
  for (const l of ci.split('\n').filter((x) => /^\s*(-\s*)?uses:/.test(x))) assert.match(l, /@[0-9a-f]{40} # v\d/);
});
await t('UNIT-01 the six headless tests fail in CI instead of skipping; the control.html markers exist', () => {
  for (const f of ['cc-general-billing', 'f-billing-stale-errors', 'phone-font', 'la-theme-cleanup', 'r152-forgot-link', 'r284-invite-passcode']) {
    const s = r('test/' + f + '.test.mjs'); assert.match(s, /import \{ skipBrowser \} from '\.\/_need-browser\.mjs';/, f);
    assert.doesNotMatch(s, /console\.log\('  - [^']*skipped/, f + ': no silent skip left');
  }
  { const nb = r('test/_need-browser.mjs'), i = nb.indexOf('if (process.env.CI) {'); assert.ok(i > 0); assert.ok(nb.indexOf('process.exit(1); }', i) > i); }
  const ctl = r('public/control.html'); assert.notEqual(ctl.indexOf('<h3>Studio profile</h3>'), -1); assert.notEqual(ctl.indexOf('<div class="s-e3ae377" id="slugBox"'), -1);
  for (const f of ['cc-general-billing', 'f-billing-stale-errors']) { const s = r('test/' + f + '.test.mjs'); assert.doesNotMatch(s, /Organization \/ studio/); assert.match(s, /assert\.notEqual\(c0, -1/); }
});

// ---- SYS-06 / SYS-02: Settlement
const S = r('public/settlement.html');
await t('SYS-06 the over-payment question follows Hide amounts (HelmAdvance.ask, no reveal:true) and asks again for a credit above the invoice total', () => {
  const b = S.slice(S.indexOf('    if(over>0.5){\n      const canCredit'), S.indexOf('const cScope="settle-credit:"'));
  assert.ok(b.length > 200); assert.doesNotMatch(b, /reveal:true/);
  assert.match(b, /HelmAdvance\.ask\(kind,q,o\) : BPUI\[kind\]\(q,o\)/); assert.match(b, /ask\("confirm",/); assert.match(b, /ask\("alert",/);
  assert.match(b, /if\(ok && over>Math\.max\(evTotal,0\)\+0\.5\) ok=await ask\("confirm",`The credit/);
  assert.match(S, /<script src="\/advance-percent\.js\?v=\d+"><\/script>/);
});
await t('SYS-06 HelmAdvance.ask with amounts hidden: the question is asked WITHOUT reveal (masked), and a No saves nothing', async () => {
  const seen = []; const W = { BPUI: { confirm: async (q, o) => { seen.push(o); return false; } }, HelmPrivacy: { isHidden: () => true, show() {}, hide() {} } };
  const G = { window: W, document: { querySelectorAll: () => [] }, setTimeout: () => 0, Promise, Number, String, Math, Object, Array }; W.document = G.document;
  vm.runInNewContext(r('public/advance-percent.js'), G);
  assert.equal(await W.HelmAdvance.ask('confirm', 'Keep ₹99,96,90,001 as a credit?', { title: 'x', okLabel: 'Record with credit' }), false);
  assert.equal(seen.length, 1); assert.ok(!seen[0].reveal);
});
await t('SYS-02 a closed event: the payment, cost and refund forms stay hidden and a note says why', () => {
  assert.match(S, /<div id="closedNote" class="pwarn" role="status" hidden>This event is closed/);
  assert.match(S, /evClosed=String\(ev\.lifecycleStage\|\|""\)==="closed";/);
  assert.match(S, /const showForms=\(\)=>\{ const ok=!summaryFailed && !evClosed; \$\("#payLine"\)\.hidden=!\(ok&&canEdit\); \$\("#expAdd"\)\.hidden=!\(ok&&canClaims\); \$\("#closedNote"\)\.hidden=!evClosed; \};/);
  assert.equal((S.match(/\$\("#refAdd"\)\.hidden=!canEdit \|\| evClosed;/g) || []).length, 2);
  assert.doesNotMatch(S, /\$\("#payLine"\)\.hidden=!canEdit;/); assert.doesNotMatch(S, /\$\("#expAdd"\)\.hidden=!canClaims;/);
  assert.match(S, /function act\(btn,fn,action\)\{ return BPUI\.guard\(btn,async\(\)=>\{ try\{ await fn\(\); \}catch\(e\)\{ BPUI\.toast\(BPUI\.friendlyError\(e,\{action\}\),\{type:"err"\}\);/, 'a refusal is still shown');
});

// ---- PP-05: Sentry scrubber
const win = { HELM_TELEMETRY: {}, addEventListener() {}, location: { hostname: 'localhost', pathname: '/x' } };
const ctx = { window: win, document: { createElement() { return {}; }, head: { appendChild() {} } }, location: win.location, navigator: {}, console, setTimeout, String, Error, JSON };
ctx.self = win; vm.createContext(ctx); vm.runInContext(r('public/telemetry.js'), ctx); const T = win.HelmTelemetry;
await t('PP-05 names after a person word, street addresses with their PIN, PAN and GSTIN are scrubbed', () => {
  assert.equal(T.redact('Client Priya Sharma, 12 MG Road Hyderabad 500032'), 'Client [NAME_REDACTED], [ADDRESS_REDACTED]');
  assert.equal(T.redact('PAN ABCDE1234F'), 'PAN [PAN_REDACTED]'); assert.equal(T.redact('GSTIN 36ABCDE1234F1Z5'), 'GSTIN [GSTIN_REDACTED]');
  assert.equal(T.redact('Dear Mrs. Rao'), 'Dear Mrs. [NAME_REDACTED]');
  assert.equal(T.redact('{"client_name":"Asha Rao","venue_address":"Plot 4, Jubilee Hills"}'), '{"client_name":"[REDACTED]","venue_address":"[REDACTED]"}');
  assert.equal(T.redact('flat 4B/2 3rd Cross road, Indiranagar'), 'flat [ADDRESS_REDACTED]');
});
await t('PP-05 conservative: ordinary error text is unchanged', () => {
  for (const s of ['TypeError: Cannot read properties of null (reading \'value\')', 'Failed to fetch', 'Client error 403 on save', 'Retry 3 of 5 on the main list',
    'HELM-SETTLE-RPC-MISSING', 'Guests 120', 'name is required', 'Step 12 of 14']) assert.equal(T.redact(s), s, s);
});
await t('PP-05 ui.* breadcrumbs keep the selector but lose attribute values; logged objects lose name / address fields', () => {
  const c = T.redactBreadcrumb({ category: 'ui.click', message: 'div.row > button#del.btn[aria-label="Delete Priya Sharma"][title=\'Priya\']' });
  assert.equal(c.message, 'div.row > button#del.btn[aria-label][title]');
  const k = T.redactBreadcrumb({ category: 'console', message: 'x', data: { arguments: [{ name: 'Asha', address: '1 Lake View', count: 3 }] } });
  assert.equal(JSON.stringify(k.data.arguments[0]), '{"name":"[REDACTED]","address":"[REDACTED]","count":3}');
});

// ---- EDGE-04
await t('EDGE-04 hq-system-health logs the metrics error code as a string (an object was logged as "?")', () => {
  const s = r('supabase/functions/hq-system-health/index.ts');
  assert.match(s, /log\.error\("metrics read failed", String\(m\.code \|\| "unknown"\)\);/); assert.doesNotMatch(s, /log\.error\("metrics read failed", \{ code: m\.code \}\)/);
});
console.log(`e2e1226-js-fixes: ${pass} passed, ${fail} failed`); if (fail) process.exit(1);
