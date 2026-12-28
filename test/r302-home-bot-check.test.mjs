// R302: the home page ("/") must be allowed to show the Cloudflare Turnstile check on the live site.
// Vercel does not match "/" with the shared "/(login|...|index|...)?" rule, so "/" kept the strict catch-all policy on
// www.helm.events and the check was blocked there. The staging host rule (a union) hid it on helm-v01.vercel.app.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const V = JSON.parse(readFileSync(new URL('../vercel.json', import.meta.url), 'utf8'));
const csp = (r) => (r.headers.find((h) => h.key === 'Content-Security-Policy') || {}).value;
const rules = V.headers.map((r, i) => ({ r, i })).filter((x) => csp(x.r) && !x.r.has);
const dir = (v, name) => v.split(';').map((s) => s.trim()).find((s) => s.startsWith(name + ' ')) || '';

test('the home page has its own rule after the catch-all, with the public-forms policy', () => {
  const home = rules.filter((x) => x.r.source === '/');
  assert.equal(home.length, 1, 'exactly one policy rule for "/"');
  const all = rules.find((x) => x.r.source.startsWith('/((?!'));   // R323: the base policy is the documents-only rule
  const forms = rules.find((x) => x.r.source.startsWith('/(login|reset-password|signup|contact-sales|'));
  assert.ok(home[0].i > all.i, 'the later rule wins on Vercel');
  assert.equal(csp(home[0].r), csp(forms.r), 'same policy as /contact-sales');
});

test('Turnstile may load its script and frame on the home page, and nothing is framed by strangers', () => {
  const v = csp(rules.find((x) => x.r.source === '/').r);
  assert.match(dir(v, 'script-src'), /https:\/\/challenges\.cloudflare\.com/);
  assert.match(dir(v, 'frame-src'), /https:\/\/challenges\.cloudflare\.com/);
  assert.match(v, /frame-ancestors 'none'/);
  assert.doesNotMatch(dir(v, 'script-src'), /'unsafe-inline'|\s\*/);
});
