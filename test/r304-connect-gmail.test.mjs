// R304 (0477): Connect Gmail. The page's own rules, which e-mails may use a studio's mailbox, and the migration / APPLY file.
// The database: tests/db/r304-studio-gmail-0477.sql. The Google side: tests/edge/r304-studio-gmail.test.ts.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const G = require('../public/gmail-connect-ui.js');
const ST = 'ab'.repeat(32);

test("Google's answer is read and taken out of the address", () => {
  assert.deepEqual(G.readReturn('?state=' + ST + '&code=4/0Ab&scope=x'), { state: ST, code: '4/0Ab', error: '' });
  assert.equal(G.readReturn('?state=' + ST + '&error=access_denied').error, 'access_denied');
  assert.equal(G.readReturn('?code=4/0Ab'), null); assert.equal(G.readReturn('?state=evil&code=1'), null); assert.equal(G.readReturn(''), null);
  assert.equal(G.cleanSearch('?state=' + ST + '&code=4/0Ab&scope=a&authuser=0&prompt=consent&keep=1'), '?keep=1'); assert.equal(G.cleanSearch('?code=1'), '');
  const h = r('public/integrations.html');
  assert.ok(h.indexOf('gmail-connect-ui.js') < h.indexOf('telemetry.js') && h.indexOf('gmail-connect-ui.js') < h.indexOf('store-api.js'), 'runs before anything that could record the address');
});
test('what the box offers', () => {
  const m = (o) => ({ status: 'none', is_admin: true, trial: false, ...o });
  assert.equal(G.view(null, true), null); assert.equal(G.view(m(), false), null, 'not switched on at Helm = no box');
  assert.equal(G.view(m(), true).connect, true);
  assert.deepEqual([G.view(m({ is_admin: false }), true).connect, G.view(m({ is_admin: false }), true).adminNote], [false, true]);
  assert.equal(G.view(m({ trial: true }), true).connect, false); assert.match(G.view(m({ trial: true }), true).text, /paid plan/);
  const c = G.view(m({ status: 'connected', email: 'a@b.in' }), true); assert.deepEqual([c.state, c.connect, c.disconnect], ['on', false, true]); assert.match(c.text, /a@b\.in/);
  assert.equal(G.view(m({ status: 'connected', email: 'a@b.in', paused: true }), true).label, 'Paused');
  const e = G.view(m({ status: 'error', email: 'a@b.in', error: 'access_removed' }), true);
  assert.deepEqual([e.label, e.connect, e.disconnect], ['Needs reconnecting', true, true]); assert.match(e.text, /Helm's address/);
  assert.ok(G.view(m({ status: 'connected', email: 'a@b.in' }), false), 'a connected studio can always see and disconnect');
  assert.match(G.friendly(new Error('MAIL_TRIAL: x')), /paid plan/); assert.match(G.friendly(new Error('HTTP 500')), /Try again/);
});
test('only e-mails to clients and vendors can use a studio mailbox', () => {
  const c = r('supabase/functions/comms-dispatch/index.ts');
  const lanes = [...c.matchAll(/await ownOf\("(\w+)", id\)/g)].map((m) => m[1]).sort();
  assert.deepEqual(lanes, ['enquiry', 'eve', 'outbox', 'vendor', 'vendor', 'vendorBill']);
  for (const l of ['eve', 'vendorBill']) assert.match(c, new RegExp('=== "vendor" \\? await ownOf\\("' + l + '", id\\) : null'), l + ': the vendor copy only');
  for (const f of ['send-otp', 'invite-mailer', 'invite-signup', 'billing-reminder', 'security-alert-mailer', 'ops-alert', 'welcome-mailer'])
    assert.doesNotMatch(r('supabase/functions/' + f + '/' + (f === 'welcome-mailer' ? 'send' : 'index') + '.ts'), /studio-mail/, f + " stays on Helm's address");
});
test('the function asks for SEND only, needs a signed-in admin, and never hands out a secret', () => {
  const f = r('supabase/functions/gmail-connect/index.ts'), s = r('supabase/functions/_shared/studio-mail.ts');
  assert.match(s, /GMAIL_SCOPE = "https:\/\/www\.googleapis\.com\/auth\/gmail\.send"/);
  assert.doesNotMatch(f + s, /gmail\.readonly|gmail\.modify|gmail\.compose|mail\.google\.com\//);
  assert.match(r('supabase/config.toml'), /\[functions\.gmail-connect\][^\n]*\nverify_jwt = true/);
  assert.ok(f.indexOf('studio_mail_org') < f.indexOf('studio_mail_state_open'));
  assert.doesNotMatch(r('public/gmail-connect-ui.js'), /innerHTML|insertAdjacentHTML|client_secret|refresh_token/);
});
test('0477 + APPLY: additive, ASCII, paste-safe, every check row', () => {
  const m = r('supabase/migrations/0477_r304_studio_gmail.sql'), a = r('supabase/APPLY-0477.sql');
  assert.ok(/^[\x00-\x7F]*$/.test(m + a), 'ASCII');
  assert.doesNotMatch(m, /drop table|drop column|truncate/i);
  assert.ok(a.includes(m.slice(m.indexOf('do $$')).trim()), 'the migration verbatim');
  assert.match(a, /^[\s\S]*\nbegin;/); assert.match(a, /\ncommit;\s*$/); assert.doesNotMatch(a, /create temp|^\\/m);
  assert.match(r('supabase/migrations/MANIFEST'), /forward {2}supabase\/migrations\/0477_r304_studio_gmail\.sql/);
  assert.match(r('scripts/db-test/run-all.sh'), /r304-studio-gmail-0477/);
});
