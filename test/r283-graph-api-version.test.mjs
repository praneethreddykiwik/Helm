// r283-graph-api-version.test.mjs - R283: Meta removes Graph API v21.0 on 21 Jan 2027. Helm's WhatsApp calls move to v27.0
// (released 4 Nov 2026, the newest). The version lives in ONE constant (GRAPH_API_VERSION in _shared/wa-studio.mjs), so the
// next upgrade is a one-line change; every edge function builds its Meta URL from graphVersion(env). Also: the messaging
// limit is read from whatsapp_business_manager_messaging_limit (messaging_limit_tier is deprecated), with the old field as
// a fallback. Edge behaviour: tests/edge/wa-template-worker.test.ts, wa-connect, send-whatsapp, pkg-client-notify, r59-audit.
import assert from 'node:assert/strict';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as W from '../supabase/functions/_shared/wa-studio.mjs';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const FN = join(ROOT, 'supabase/functions');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exit(1); } };
const env = (o) => (k) => o[k];

t('the shared version is v27.0 and is the default', () => {
  assert.equal(W.GRAPH_API_VERSION, 'v27.0');
  assert.equal(W.graphVersion(env({})), 'v27.0');
  assert.equal(W.graphVersion(null), 'v27.0');
});

t('WHATSAPP_API_VERSION still overrides when it looks like a version; junk is ignored', () => {
  assert.equal(W.graphVersion(env({ WHATSAPP_API_VERSION: 'v28.0' })), 'v28.0');
  for (const bad of ['', '27.0', 'v27', 'v27.0/../x', 'latest', 'v100.0'])
    assert.equal(W.graphVersion(env({ WHATSAPP_API_VERSION: bad })), 'v27.0', bad);
});

function walk(dir, out = []) {
  for (const f of readdirSync(dir)) {
    const p = join(dir, f);
    if (statSync(p).isDirectory()) walk(p, out);
    else if (/\.(ts|mjs|js)$/.test(f)) out.push(p);
  }
  return out;
}

t('no edge function hard-codes a Graph API version (only GRAPH_API_VERSION names one)', () => {
  const bad = [];
  for (const p of walk(FN)) {
    const code = readFileSync(p, 'utf8').split('\n').filter((l) => !/^\s*\/\//.test(l)).join('\n');
    if (/graph\.facebook\.com\/v[0-9]/.test(code)) bad.push(p + ': graph.facebook.com/vNN');
    if (/["'`]v[0-9]{1,2}\.[0-9]["'`]/.test(code) && !p.endsWith('_shared/wa-studio.mjs')) bad.push(p + ': version literal');
  }
  assert.deepEqual(bad, []);
});

t('send-phone-code (Helm\'s own number) uses the shared graphVersion too', () => {
  // R284 combined release: since R284 (0466) send-phone-code (and wa-auth-hook) build their Graph client from
  // _shared/wa-auth-code.mjs senderConfig(), which takes the version from the shared graphVersion()
  const s = readFileSync(join(FN, 'send-phone-code/index.ts'), 'utf8');
  assert.match(s, /import \{ graphClient, senderConfig \} from "\.\.\/_shared\/wa-auth-code\.mjs";/);
  assert.match(s, /const SENDER = senderConfig\(\(k: string\) => Deno\.env\.get\(k\)\);/);
  assert.doesNotMatch(s, /\|\| "v21\.0"/);
  const a = readFileSync(join(FN, '_shared/wa-auth-code.mjs'), 'utf8');
  assert.match(a, /import \{ graphVersion \} from "\.\/wa-studio\.mjs";/);
  assert.match(a, /version: graphVersion\(g\),/);
  assert.doesNotMatch(a, /"v21\.0"/);
});

t('the messaging limit: new field first, deprecated field as fallback', () => {
  const h1 = W.healthOf({ quality_rating: 'GREEN' }, { whatsapp_business_manager_messaging_limit: 'TIER_2K', messaging_limit_tier: 'TIER_250' }, null);
  assert.equal(h1.tier, 'TIER_2K');
  assert.deepEqual(h1.warnings, []);
  const h2 = W.healthOf({ quality_rating: 'GREEN' }, { messaging_limit_tier: 'TIER_250' }, null);
  assert.equal(h2.tier, 'TIER_250');
  assert.deepEqual(h2.warnings, ['limit_low']);
  const h3 = W.healthOf({ quality_rating: 'GREEN', whatsapp_business_manager_messaging_limit: 'TIER_250' }, null, null);
  assert.equal(h3.tier, 'TIER_250');
  const wk = readFileSync(join(FN, 'wa-template-worker/index.ts'), 'utf8');
  assert.match(wk, /fields=whatsapp_business_manager_messaging_limit`\);\s*if \(!ok\(tier\) \|\| !tier\.body\?\.whatsapp_business_manager_messaging_limit\) \{\s*tier = await graph\(token, `\$\{encodeURIComponent\(phoneId\)\}\?fields=messaging_limit_tier`\);/);
});

t('the setup docs no longer tell the owner to pin v21.0', () => {
  for (const d of ['docs/ops/WHATSAPP-SETUP.md', 'docs/INTEGRATIONS-WHATSAPP-RAZORPAY.md', 'docs/project/API.md', 'scripts/staging/EDGE-SECRETS-INVENTORY.md', 'FUTURE-INTEGRATION-CHECKLIST.md'])
    assert.doesNotMatch(readFileSync(join(ROOT, d), 'utf8'), /WHATSAPP_API_VERSION="v21\.0"|defaults? `?v21\.0/, d);
});

console.log(`r283-graph-api-version: ${n} passed`);
