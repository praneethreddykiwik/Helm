// r284-phone-otp.test.mjs - R284 (0466): WhatsApp phone verification + optional WhatsApp two-step, BUILT BUT SWITCHED OFF.
// A. _shared/wa-auth-code.mjs with a FAKE WhatsApp client (no network): the AUTHENTICATION template (5 minutes, copy code),
//    Helm's own sender only (WABA id required), template approval cached / never cached when refused, the Supabase Send SMS
//    hook signature (Standard Webhooks), only the two-step kind, deliverCode fail-closed order (template before the gate,
//    gate refusals mapped, the code never in any answer).
// B. SQL 0466 + APPLY-0466 + MANIFEST + run-all: one switch default OFF, every path checks it, paste-safe.
// C. The pages: no second switch (config.liveChannels.whatsappHelm no longer read), nothing drawn while off, HQ card Owner
//    only, staff tick, sign-in "WhatsApp instead", config.toml + docs for the new hook function.
// Database behaviour: tests/db/r284-phone-otp-0466.sql (42 checks). Edge handlers: tests/edge/wa-auth-hook.test.ts +
// tests/edge/send-phone-code.test.ts (deno).
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import * as W from '../supabase/functions/_shared/wa-auth-code.mjs';
import { lintTemplate } from '../supabase/functions/_shared/wa-studio.mjs';

const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0466_r284_phone_otp.sql'), AP = rd('supabase/APPLY-0466.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh'), TOML = rd('supabase/config.toml');
const API = rd('public/store-api.js'), AUI = rd('public/auth-ui.js'), LOGIN = rd('public/login.html'), CC = rd('public/control.html');
const HQJ = rd('public/hq.js'), HQH = rd('public/hq.html'), PT = rd('public/page-tours.js');
const HOOK = rd('supabase/functions/wa-auth-hook/index.ts'), SPC = rd('supabase/functions/send-phone-code/index.ts');
let n = 0;
const tests = [];
const t = (name, fn) => tests.push([name, fn]);

/* ------------------------------------------------------------------ A. pure helpers + a fake WhatsApp client */
const ENV = { WHATSAPP_TOKEN: 'tok', WHATSAPP_PHONE_ID: '1234567', WHATSAPP_WABA_ID: '7654321' };
const env = (o) => (k) => o[k];
function fakeMeta(status = 'APPROVED') {
  const calls = [];
  const fetchFn = async (url, init) => {
    calls.push({ url, method: init.method, body: init.body ? JSON.parse(init.body) : null });
    if (init.method === 'GET') return { ok: true, status: 200, json: async () => ({ data: [{ name: 'helm_auth_code', language: 'en', status: fakeMeta.status || status }] }), text: async () => '' };
    return { ok: true, status: 200, text: async () => '{"messages":[{"id":"wamid.1"}]}' };
  };
  return { calls, fetchFn };
}

t('A1 the authentication template: AUTHENTICATION, copy-code button, security line, expires in 5 minutes, lint-clean', () => {
  const tp = W.authTemplate();
  assert.equal(tp.name, 'helm_auth_code'); assert.equal(tp.language, 'en'); assert.equal(tp.category, 'AUTHENTICATION');
  assert.equal(tp.message_send_ttl_seconds, 300);
  assert.deepEqual(tp.components[0], { type: 'BODY', add_security_recommendation: true });
  assert.deepEqual(tp.components[1], { type: 'FOOTER', code_expiration_minutes: 5 });
  assert.deepEqual(tp.components[2].buttons, [{ type: 'OTP', otp_type: 'COPY_CODE', text: 'Copy code' }]);
  assert.deepEqual(lintTemplate(tp), []);
});
t('A2 Helm\'s own sender only: token + phone id + WABA id needed, studio settings never read', () => {
  assert.equal(W.senderConfig(env(ENV)).ok, true);
  assert.equal(W.senderConfig(env({ ...ENV, WHATSAPP_WABA_ID: '' })).ok, false, 'no WABA id -> off');
  assert.equal(W.senderConfig(env({ ...ENV, WHATSAPP_TOKEN: '' })).ok, false);
  assert.equal(W.senderConfig(env({ ...ENV, WHATSAPP_VERIFY_TEMPLATE: 'Bad Name' })).ok, false);
  const src = rd('supabase/functions/_shared/wa-auth-code.mjs');
  assert.doesNotMatch(src, /org_whatsapp|STUDIO_LANG/, 'never a studio number');
  assert.match(src, /WHICH SENDER and why: Helm's own WhatsApp Business number/);
});
t('A3 the message: code in the body AND the copy button, number without +', () => {
  const m = W.codeMessage('+919800000001', '123456', 'helm_auth_code', 'en');
  assert.equal(m.to, '919800000001'); assert.equal(m.type, 'template');
  assert.equal(m.template.components[0].parameters[0].text, '123456');
  assert.equal(m.template.components[1].parameters[0].text, '123456');
});
t('A4 fake client: approval read once and cached 10 minutes; a refusal is never cached', async () => {
  let now = 1000;
  const f = fakeMeta('PENDING'); fakeMeta.status = 'PENDING';
  const c = W.graphClient(f.fetchFn, W.senderConfig(env(ENV)).cfg, () => now);
  assert.equal(await c.templateApproved(), false);
  assert.equal(await c.templateApproved(), false);
  assert.equal(f.calls.length, 2, 'refusal asked again');
  fakeMeta.status = 'APPROVED';
  assert.equal(await c.templateApproved(), true);
  assert.equal(await c.templateApproved(), true);
  assert.equal(f.calls.length, 3, 'approval cached');
  now += 600_001;
  assert.equal(await c.templateApproved(), true); assert.equal(f.calls.length, 4);
  assert.match(f.calls[0].url, /\/7654321\/message_templates\?.*name=helm_auth_code/);
  const r = await c.send('+919800000001', '654321');
  assert.equal(r.ok, true);
  assert.match(f.calls[4].url, /\/1234567\/messages$/); assert.equal(f.calls[4].body.to, '919800000001');
  assert.equal(W.templateApprovedIn({ data: [{ name: 'helm_auth_code', language: 'en_US', status: 'APPROVED' }] }, 'helm_auth_code', 'en'), false, 'other language');
  fakeMeta.status = undefined;
});
async function sign(secretB64, id, ts, body) {
  const k = await webcrypto.subtle.importKey('raw', Buffer.from(secretB64, 'base64'), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return 'v1,' + Buffer.from(await webcrypto.subtle.sign('HMAC', k, new TextEncoder().encode(id + '.' + ts + '.' + body))).toString('base64');
}
t('A5 Send SMS hook signature: right key + fresh timestamp only; tampered body / old / wrong key / missing refused', async () => {
  const key = Buffer.from('helm-test-key-0123456789abcdef').toString('base64'), body = '{"a":1}', now = 1_800_000_000;
  const hdr = async (o = {}) => { const h = { 'webhook-id': 'm1', 'webhook-timestamp': String(o.ts ?? now), 'webhook-signature': await sign(o.key || key, 'm1', o.ts ?? now, o.body || body) }; return (k) => h[k]; };
  const v = (secret, get, b) => W.verifyHookSignature(secret, get, b, now, webcrypto.subtle);
  assert.equal(await v('v1,whsec_' + key, await hdr(), body), true);
  assert.equal(await v('v1,whsec_' + key, await hdr(), '{"a":2}'), false, 'tampered');
  assert.equal(await v('v1,whsec_' + key, await hdr({ ts: now - 301 }), body), false, 'old');
  assert.equal(await v('v1,whsec_' + key, await hdr({ key: Buffer.from('another-key-entirely-000000').toString('base64') }), body), false, 'wrong key');
  assert.equal(await v('', await hdr(), body), false, 'no secret');
  assert.equal(await v('v1,whsec_' + key, () => '', body), false, 'no headers');
});
t('A6 hook payload: only the two-step kind ("mfa"), the factor number, a 6-digit code', () => {
  const u = 'a0000000-0000-4000-8000-000000000001';
  assert.deepEqual(W.hookTarget({ user: { id: u }, sms: { otp: '123456', phone: '919800000001', sms_type: 'mfa' } }), { ok: true, user: u, phone: '+919800000001', code: '123456' });
  for (const ty of ['', 'otp', 'phone_change', 'signup']) assert.equal(W.hookTarget({ user: { id: u }, sms: { otp: '123456', phone: '919800000001', sms_type: ty } }).ok, false, ty);
  assert.equal(W.hookTarget({ user: { id: 'x' }, sms: { otp: '123456', phone: '919800000001', sms_type: 'mfa' } }).ok, false);
  assert.equal(W.hookTarget({ user: { id: u }, sms: { otp: '12', phone: '919800000001', sms_type: 'mfa' } }).ok, false);
  assert.equal(W.hookTarget({ user: { id: u }, sms: { otp: '123456', phone: '12', sms_type: 'mfa' } }).ok, false);
});
t('A7 deliverCode with a fake client: fail closed, template before the gate, gate refusals mapped, code never in an answer', async () => {
  const mk = (approved, sendOk = true) => { const log = []; return { log, templateApproved: async () => { log.push('tpl'); return approved; }, send: async (to, code) => { log.push('send:' + to + ':' + code); return { ok: sendOk, status: sendOk ? 200 : 400 }; } }; };
  const gateOk = async () => ({ ok: true }); const base = { user: 'u', phone: '+919800000001', code: '777777' };
  assert.deepEqual(await W.deliverCode({ ...base, configured: false, client: mk(true), gate: gateOk }), { status: 503, error: 'unavailable' });
  let gated = 0; const c1 = mk(false);
  assert.deepEqual(await W.deliverCode({ ...base, configured: true, client: c1, gate: async () => { gated++; return { ok: true }; } }), { status: 503, error: 'unavailable' });
  assert.equal(gated, 0, 'a send that cannot go out is never counted');
  for (const [code, want] of [['HL503', [503, 'unavailable']], ['HL429', [429, 'too_many']], ['42501', [403, 'not_allowed']], ['XX000', [500, 'failed']]]) {
    const c = mk(true);
    const r = await W.deliverCode({ ...base, configured: true, client: c, gate: async () => ({ error: { code } }) });
    assert.deepEqual([r.status, r.error], want, code); assert.ok(!c.log.some((x) => x.startsWith('send')), code + ' nothing sent');
  }
  const ok = mk(true); const r = await W.deliverCode({ ...base, configured: true, client: ok, gate: gateOk });
  assert.deepEqual(r, { status: 200 }); assert.deepEqual(ok.log, ['tpl', 'send:+919800000001:777777']);
  const bad = await W.deliverCode({ ...base, configured: true, client: mk(true, false), gate: gateOk });
  assert.deepEqual(bad, { status: 502, error: 'send_failed' });
  assert.ok(!JSON.stringify([r, bad]).includes('777777'));
});

/* ------------------------------------------------------------------ B. SQL + paste file */
t('B1 0466: one switch, default OFF, every new path checks it; codes 5 minutes; hash-only send log; HQ refused', () => {
  assert.match(SQL, /add column if not exists phone_otp_on boolean not null default false/);
  for (const f of ['phone_verify_request', 'phone_verify_check', 'phone_mfa_send_gate', 'phone_verified_ids']) {
    const i = SQL.indexOf('create or replace function public.' + f + '(');
    assert.ok(i > 0, f);
    assert.match(SQL.slice(i, SQL.indexOf('end $$;', i)), /public\._r284_on\(\)/, f + ' checks the switch');
  }
  assert.match(SQL, /now\(\) \+ interval '5 minutes'/); assert.match(SQL, /'expires_in', 300/);
  assert.match(SQL, /phone_hash text not null check \(phone_hash ~ '\^\[0-9a-f\]\{64\}\$'\)/);
  assert.doesNotMatch(SQL.slice(SQL.indexOf('create table if not exists public.phone_mfa_sends'), SQL.indexOf('create index if not exists phone_mfa_sends_user_idx')), /\bcode\b|\botp\b/);
  assert.match(SQL, /if public\._r284_is_hq\(p_user\) then raise exception 'not allowed'/);
  assert.match(SQL, /perform public\._hq_wgate\('hq\.phone_otp\.set'/);
  assert.match(SQL, /me\.role <> 'owner'/);
  assert.doesNotMatch(SQL, /\bdrop table\b|\btruncate\b|\bdelete from\b/i);
});
t('B2 APPLY-0466: ASCII, no doubled quotes, no session settings beyond set local, the migration verbatim, 8 check rows, commit', () => {
  assert.doesNotMatch(AP, /[^\x00-\x7f]/); assert.doesNotMatch(SQL, /[^\x00-\x7f]/);
  assert.doesNotMatch(AP.replace(/= ''|, ''\)/g, ''), /''/, 'no doubled single quotes (empty literals only)');
  assert.doesNotMatch(AP, /\btemp(orary)? table\b/i);
  assert.doesNotMatch(AP.replace(/set local (lock|statement)_timeout = '[^']+';/g, ''), /^\s*set\s/im);
  assert.match(AP, /^-- APPLY-0466 /); assert.ok(AP.includes(SQL), 'migration verbatim');
  assert.equal((AP.match(/^ {2}\('0[1-8] /gm) || []).length, 8); assert.match(AP, /\ncommit;\n$/);
  assert.match(MAN, /\nforward {2}supabase\/migrations\/0466_r284_phone_otp\.sql\n/);
  assert.match(RUN, /run "r284-phone-otp-0466" "R284-PHONE-OTP-0466: ALL PASS \\\(42\/42\\\)"/);
  assert.match(RUN, /run "r284-apply-0466" "APPLY-0466: ALL OK"/);
});
t('B3 OTP safety guard still green (no fixed PIN in any SQL)', () => {
  const r = spawnSync(process.execPath, [new URL('../scripts/check-otp-safety.mjs', import.meta.url).pathname], { encoding: 'utf8' });
  assert.equal(r.status, 0, r.stdout + r.stderr);
});

/* ------------------------------------------------------------------ C. functions + pages */
t('C1 wa-auth-hook: verify_jwt false with an in-code signature check BEFORE parsing; only mfa; code never logged', () => {
  assert.match(TOML, /\[functions\.wa-auth-hook\][^\n]*\nverify_jwt = false/);
  const iSig = HOOK.indexOf('verifyHookSignature(secret'), iParse = HOOK.indexOf('JSON.parse(raw)');
  assert.ok(iSig > 0 && iParse > iSig, 'signature first');
  assert.match(HOOK, /if \(!secret\) return answer\(503/);
  assert.doesNotMatch(HOOK, /log\.[a-z]+\([^)]*\b(t\.code|code)\b/);
  assert.match(HOOK, /admin\.rpc\("phone_mfa_send_gate"/);
});
t('C2 send-phone-code: the HQ switch is read first; template approved before a code is minted; HL503 -> 503', () => {
  const iSw = SPC.indexOf('asCaller.rpc("phone_verify_status")'), iLim = SPC.indexOf('const userWait'), iTpl = SPC.indexOf('WA.templateApproved()'), iMint = SPC.indexOf('admin.rpc("phone_verify_request"');
  assert.ok(iSw > 0 && iSw < iLim && iTpl > 0 && iTpl < iMint, 'order: switch, limits, template, mint');
  assert.match(SPC, /if \(code === "HL503"\) return \[503,/);
});
t('C3 pages: ONE switch (server) - the old browser flag is not read; nothing drawn while off', () => {
  assert.match(API, /available: \(\) => mode === "supabase" && pvOn === true,/);
  assert.doesNotMatch(API.slice(API.indexOf('phoneVerify: {'), API.indexOf('// pure helpers (exported for tests)')), /LIVE\.whatsappHelm/);
  assert.match(API, /async phoneTwoStep\(\)/); assert.match(API, /factorType: "phone", phone: st\.phone/);
  assert.match(API, /if \(!st\.available \|\| !st\.phone\) \{ const e = new Error\("WhatsApp codes aren't available for this account/);
  assert.match(AUI, /if \(!w \|\| \(!w\.available && !w\.factor\)\) return;/, 'WhatsApp two-step section drawn only when offered or already on');
  assert.match(AUI, /It expires in 5 minutes\./);
  assert.match(LOGIN, /<p class="hint" id="mfaWaRow" hidden>/);
  assert.match(LOGIN, /if\(fs&&fs\.length\) \$\("#mfaWaRow"\)\.hidden=false;/);
});
t('C4 staff record tick + HQ card (Owner only, tick box before ON) + page tour', () => {
  assert.match(CC, /ucPhoneOk=new Set\(await pvP\);/);
  assert.match(CC, /o\.phoneOk&&o\.phoneOk\.has\(ucId\(u\)\)\?' <span class="ucpv"/);
  assert.match(CC, /if\(ucPhoneOk&&ucPhoneOk\.size\) tb\.querySelectorAll\("tr\[data-id\]"\)/);
  assert.match(HQH, /<section class="card" id="poCard"[^>]*hidden>/);
  assert.match(HQJ, /if \(!ME \|\| ME\.role !== "owner"\) \{ card\.hidden = true; return; \}\n    var r;\n    try \{ r = await call\("hq_phone_otp"\)/);
  assert.match(HQJ, /if \(!\$\("#poReady"\)\.checked\)/);
  assert.match(PT, /WhatsApp codes turns phone codes on or off/); 
});

for (const [name, fn] of tests) {
  try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; }
}
console.log(`r284-phone-otp: ${n}/${tests.length} checks OK`);
