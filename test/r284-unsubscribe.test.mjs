// r284-unsubscribe.test.mjs - R284 (0464): e-mail unsubscribe "according to the laws".
//   1. classification: every e-mail Helm sends is must-send or optional (EMAIL_CATALOG), optional ones have a topic the
//      database knows, the doc table (docs/ops/EMAIL-COMPLIANCE.md section 2) lists the same e-mails with the same class
//   2. footers + headers: optional = visible Unsubscribe + RFC 8058 one-click headers built from an address-free v2 token;
//      opted out / no token = not sent; must-send = never an unsubscribe link, "Manage e-mail preferences" only when asked
//   3. senders: every optional lane asks for the topic opt-out right before sending and notes a skip with its reason
//   4. /unsubscribe page: noindex, no inline script / handlers, external JS, text only, one Unsubscribe button + Undo,
//      calls the public_ database functions with the token only (edge function only as the fallback)
//   5. Account settings: store-api emailPrefs + auth-ui section + search entry + #email-preferences deep link + tour text
//   6. release files: migration in MANIFEST, APPLY-0464 paste rules (ASCII, no temp tables / session settings / doubled
//      quotes inside strings, check rows), DB suite in run-all.sh
// Behaviour of the database side: tests/db/r284-unsubscribe-0464.sql. Edge behaviour: tests/edge/r284-unsubscribe.test.ts.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const ROOT = new URL('..', import.meta.url);
const read = (p) => readFileSync(new URL(p, ROOT), 'utf8');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

const C = await import(new URL('supabase/functions/_shared/email-compliance.mjs', ROOT));
const MIG = read('supabase/migrations/0464_r284_email_unsubscribe.sql');
const DOC = read('docs/ops/EMAIL-COMPLIANCE.md');
const V2 = 'v2.' + 'd'.repeat(32) + '.' + 'e'.repeat(64);
const V1 = 'v1.' + '1'.repeat(32) + '.616e61406578616d706c652e636f6d.' + 'c'.repeat(64);

// ---- 1. classification --------------------------------------------------------------------------------------------
t('1a every catalog entry is must or optional; optional ones carry a known topic, must-send ones none', () => {
  const ids = new Set();
  for (const e of C.EMAIL_CATALOG) {
    assert.ok(!ids.has(e.id), 'duplicate ' + e.id); ids.add(e.id);
    assert.ok(e.cls === 'must' || e.cls === 'optional', e.id);
    if (e.cls === 'optional') assert.ok(C.EMAIL_TOPICS[e.topic], e.id + ' needs a topic');
    else assert.equal(e.topic, undefined, e.id);
  }
});
t('1b the owner list: sign-in, reset, invitations, security, receipts, plan activation, trial deletion = must-send', () => {
  for (const id of ['auth', 'team_invite', 'security', 'payment', 'billing', 'plan_active', 'trial_deletion', 'otp', 'client_link'])
    assert.equal(C.emailClass(id), 'must', id);
  for (const id of ['welcome', 'trial_nudge', 'trial_followup', 'inbox_digest', 'follow_up', 'greetings'])
    assert.equal(C.emailClass(id), 'optional', id);
  assert.equal(C.emailClass('nope'), null);
  assert.deepEqual(C.EMAIL_CATALOG.filter((e) => e.prefs).map((e) => e.id).sort(), ['billing', 'plan_active', 'trial_deletion']);
});
t('1c topics: same list in code and database (Helm vs studio scope)', () => {
  const topics = Object.keys(C.EMAIL_TOPICS).sort();
  assert.deepEqual(topics, ['activity', 'follow_up', 'greetings', 'reminders', 'trial', 'welcome']);   // R311 (0491): + reminders
  assert.match(MIG, /topic in \('trial', 'welcome', 'activity', 'follow_up', 'greetings'\)/);
  for (const k of topics) assert.equal(C.EMAIL_TOPICS[k].scope, ['follow_up', 'greetings', 'reminders'].includes(k) ? 'studio' : 'helm', k);
  assert.match(MIG, /when p_topic in \('trial', 'welcome', 'activity'\) then p_key = public._r284_zero\(\)/);
});
t('1d the doc table lists every catalog e-mail with the same class', () => {
  const sec = DOC.slice(DOC.indexOf('## 2. Classification'), DOC.indexOf('## 3. How unsubscribe works'));
  assert.ok(sec.length > 500, 'section 2 found');
  for (const e of C.EMAIL_CATALOG) {
    const line = sec.split('\n').find((l) => l.startsWith('| ' + e.name.replace(/\\"/g, '"') + ' |'));
    assert.ok(line, 'doc row for ' + e.id + ': ' + e.name);
    assert.ok(e.cls === 'must' ? /\| Must-send \|/.test(line) : /\| \*\*Optional\*\* \|/.test(line), e.id + ' class in doc');
    if (e.topic) assert.ok(line.includes('`' + e.topic + '`'), e.id + ' topic in doc');
  }
  for (const w of ['Must-send', 'Optional', 'Manage e-mail preferences', 'email_consent_events', 'v2.', 'Undo', '30 days']) assert.ok(DOC.includes(w), w);
});

// ---- 2. footers + headers -----------------------------------------------------------------------------------------
const OPT = { app: 'https://www.helm.events', functionsUrl: 'https://proj.supabase.co/functions/v1', address: 'Helm Events HQ', sender: 'Helm', reason: 'you started a free trial of Helm', mailto: '' };
t('2a optional: visible Unsubscribe + RFC 8058 headers from an address-free v2 token', () => {
  const r = C.optionalExtra({ ok: true, opted_out: false, token: V2 }, OPT);
  assert.ok(r.extra && !r.skip);
  assert.match(r.extra.footer.html, />Unsubscribe<\/a>/);
  assert.ok(r.extra.footer.text.includes('Unsubscribe: https://www.helm.events/unsubscribe?t=' + V2));
  assert.equal(r.extra.headers['List-Unsubscribe'], '<mailto:unsubscribe@helm.events?subject=unsubscribe>, <https://proj.supabase.co/functions/v1/email-unsubscribe?t=' + V2 + '>');
  assert.equal(r.extra.headers['List-Unsubscribe-Post'], 'List-Unsubscribe=One-Click');
  assert.doesNotMatch(JSON.stringify(r.extra), /@example|616e61/);
});
t('2b optional: opted out -> skip opted_out; no / bad token -> skip no_link (never sent without a way out)', () => {
  assert.deepEqual(C.optionalExtra({ ok: true, opted_out: true, token: V2 }, OPT), { skip: 'opted_out' });
  assert.deepEqual(C.optionalExtra(null, OPT), { skip: 'no_link' });
  assert.deepEqual(C.optionalExtra({ ok: false }, OPT), { skip: 'no_link' });
  assert.deepEqual(C.optionalExtra({ ok: true, opted_out: false, token: 'v2.' + 'd'.repeat(32) }, OPT), { skip: 'no_link' });
  assert.deepEqual(C.optionalExtra({ ok: true, opted_out: false, token: 'v3.x' }, OPT), { skip: 'no_link' });
});
t('2c token shapes: v2 (no address) and v1 (kept for old inboxes) accepted, anything else refused', () => {
  assert.ok(C.UNSUB_TOKEN_RE.test(V2) && C.UNSUB_TOKEN_RE.test(V1) && C.UNSUB_TOKEN_V2_RE.test(V2) && !C.UNSUB_TOKEN_V2_RE.test(V1));
  for (const bad of ['', 'v2.' + 'd'.repeat(31) + '.' + 'e'.repeat(64), 'v2.' + 'D'.repeat(32) + '.' + 'e'.repeat(64), V2 + '.x', 'v2.<script>'])
    assert.ok(!C.UNSUB_TOKEN_RE.test(bad), bad);
  assert.equal(C.unsubLinks(V2, { app: 'https://www.helm.events' }).page, 'https://www.helm.events/unsubscribe?t=' + V2);
});
t('2d must-send: never an unsubscribe link; "Manage e-mail preferences" only when asked, never on link-free alerts', () => {
  for (const k of Object.keys(C.TX_REASONS)) {
    assert.doesNotMatch(C.txFooter(k).html, /unsubscribe/i, k);
    assert.doesNotMatch(C.txFooter(k).text, /Manage e-mail preferences/, k);
  }
  const p = C.txFooter('billing', { prefs: true });
  assert.match(p.html, /href="https:\/\/www\.helm\.events\/dashboard#email-preferences"[^>]*>Manage e-mail preferences</);
  assert.ok(p.text.includes('Manage e-mail preferences: https://www.helm.events/dashboard#email-preferences'));
  assert.doesNotMatch(p.html, /unsubscribe/i);
  assert.doesNotMatch(C.txFooter('security', { noLinks: true, prefs: true }).html, /href|Manage/);
  assert.equal(C.prefsUrl('https://staging.example.com'), 'https://staging.example.com/dashboard#email-preferences');
});

// ---- 3. senders -------------------------------------------------------------------------------------------------------
t('3a every optional lane checks its topic right before sending and notes a skip', () => {
  const cd = read('supabase/functions/comms-dispatch/index.ts');
  assert.match(cd, /outboxOptOutAnswer\(admin, id\)/);
  assert.match(cd, /noteSkip\(admin, "comms", id, null, "follow_up"/);
  assert.match(cd, /optOutAnswer\(admin, null, to, "trial"\)[\s\S]*noteSkip\(admin, "trial_reminder", id, null, "trial"/);
  assert.match(cd, /noteSkip\(admin, "trial_retention", id, null, "trial"/);
  assert.match(cd, /OPTIONAL_NOTICE_KINDS = new Set\(\["inbox_digest"\]\)/);
  assert.match(cd, /optOutAnswer\(admin, null, tos\[i\], "activity"\)/);
  assert.match(cd, /RETENTION_TX_REASON, \{ app: origin, address: postalAddress\(env\), prefs: true \}/);
  assert.match(cd, /prefs: kind === "plan_active"/);
  const br = read('supabase/functions/billing-reminder/index.ts');
  assert.match(br, /optionalMail\(admin, \{ org: null, to, topic: "trial"/);
  assert.match(br, /txFooter\("billing", \{ app: env\("APP_URL"\), address: postalAddress\(env\), prefs: true \}\)/);
  const wl = read('supabase/functions/welcome-mailer/send.ts');
  assert.match(wl, /optionalMail\(admin, \{ org: null, to, topic: "welcome"/);
  assert.match(wl, /opt\?\.why === "opted_out"\) \{ status = "skipped"; await noteSkip\(admin, "welcome", id, null, "welcome", "opted_out"\)/);
  const om = read('supabase/functions/_shared/optional-mail.ts');
  assert.match(om, /"email_unsub_link"/); assert.match(om, /"comms_outbox_unsub2"/); assert.match(om, /"email_optout_note_skip"/);
  assert.match(om, /PGRST202/);
  assert.doesNotMatch(om, /console\.|log\./, 'no logging of addresses / tokens');
});
t('3b email-unsubscribe: v2 tokens use the 0464 calls, GET never changes anything, deployed without JWT', () => {
  const eu = read('supabase/functions/email-unsubscribe/index.ts');
  assert.match(eu, /v2 \? "email_unsub2_status" : "email_unsub_status"/);
  assert.match(eu, /v2 \? "email_unsub2_set" : "email_unsub_set"/);
  assert.match(eu, /status: 303/);
  assert.match(read('supabase/config.toml'), /\[functions\.email-unsubscribe\][^\n]*\nverify_jwt = false/);
});

// ---- 4. the public page -------------------------------------------------------------------------------------------
t('4a /unsubscribe: noindex, no referrer, no inline script / handlers / styles, external JS + CSS', () => {
  const h = read('public/unsubscribe.html');
  assert.match(h, /<meta name="robots" content="noindex,nofollow,noarchive">/);
  assert.match(h, /<meta name="referrer" content="no-referrer">/);
  assert.doesNotMatch(h, /<script>(?!<\/script>)|<script(?![^>]*src=)[^>]*>/);
  assert.doesNotMatch(h, /\son[a-z]+=/i); assert.doesNotMatch(h, /style=/);
  assert.match(h, /<script src="\/unsubscribe\.js\?v=\d+"><\/script>/);
  assert.equal((h.match(/>Unsubscribe<\/button>/g) || []).length, 1, 'one Unsubscribe button');
  assert.match(h, /id="us-resub"[^>]*>Undo<\/button>/);
  assert.match(h, /id="us-what"/);
  assert.match(h, /href="\/dashboard#email-preferences"/);
});
t('4b unsubscribe.js: token only, public_ database calls, edge fallback, text only, never logs', () => {
  const js = read('public/unsubscribe.js');
  assert.match(js, /rest\/v1\/rpc\//); assert.match(js, /"public_email_prefs_get"/); assert.match(js, /"public_email_prefs_set"/);
  assert.match(js, /p_unsubscribe: action === "unsubscribe"/);
  assert.match(js, /r\.status === 404\) \{ useEdge = true/);
  assert.match(js, /credentials: "omit"/);
  assert.doesNotMatch(js, /innerHTML|insertAdjacentHTML|document\.write|console\./);
  assert.ok(js.includes('v2\\.[0-9a-f]{32}\\.[0-9a-f]{64}'));
  assert.match(js, /can_undo === true/);
});
t('4c the database side: anon gets exactly the two page calls; they are rate-limited and see a masked address only', () => {
  assert.match(MIG, /foreach f in array array\['public\.public_email_prefs_get\(text\)', 'public\.public_email_prefs_set\(text, boolean\)'\] loop/);
  assert.equal((MIG.match(/to anon/g) || []).length, 1, 'one anon grant line (the loop above)');
  assert.match(MIG, /_r284_allow\('get', p_token\)/); assert.match(MIG, /_r284_allow\('set', p_token\)/);
  assert.match(MIG, /'email', public\._r284_mask\(p_email_lc\)/);
  assert.match(MIG, /interval '30 days'/);
  const sa = read('public/store-api.js');
  const m = sa.match(/const ANON_RPCS = \/\^\(\?:([^)]*)\)\$\//);
  assert.ok(m && m[1].split('|').includes('public_[a-z0-9_]+'), 'public_ functions pass the signed-out gate');
});

// ---- 5. Account settings ------------------------------------------------------------------------------------------
t('5a store-api emailPrefs: own preferences only, known topics only', () => {
  const sa = read('public/store-api.js');
  assert.match(sa, /const EMAIL_PREF_TOPICS = \["all", "trial", "welcome", "activity"\];/);
  assert.match(sa, /rpc\("my_email_prefs", \{\}\)/);
  assert.match(sa, /rpc\("set_my_email_pref", \{ p_topic: t, p_opt_out: optedOut === true \}\)/);
  assert.match(sa, /emailPrefs,\s+\/\/ R284 \(0464\)/);
});
t('5b auth-ui: E-mail preferences section, search entry, #email-preferences deep link; page tour mentions it', () => {
  const ui = read('public/auth-ui.js');
  assert.match(ui, /function emailPrefsSection\(st\)/);
  assert.match(ui, /secHead\(sec, "mail", "E-mail preferences"\)/);
  assert.match(ui, /emailprefs: ep/);
  assert.match(ui, /hash === "#email-preferences"[\s\S]{0,200}openAccount\(\{ section: "settings", focus: "emailprefs" \}\)/);
  const sec = ui.slice(ui.indexOf('function emailPrefsSection'), ui.indexOf('function emailSection'));
  assert.doesNotMatch(sec, /innerHTML/);
  assert.match(read('public/search-catalog.js'), /id: "emailprefs"[^\n]*focus: "emailprefs"/);
  assert.match(read('public/page-tours.js'), /#ibxMail[^\n]*Unsubscribe[^\n]*E-mail preferences/);
});

// ---- 6. release files ---------------------------------------------------------------------------------------------
t('6a MANIFEST + run-all + APPLY-0464 paste rules', () => {
  assert.match(read('supabase/migrations/MANIFEST'), /\nforward  supabase\/migrations\/0464_r284_email_unsubscribe\.sql\n/);
  const ra = read('scripts/db-test/run-all.sh');
  assert.match(ra, /run "r284-unsubscribe-0464" "R284-UNSUBSCRIBE-0464: ALL PASS \\\(\d+\/\d+\\\)" psql -q -f tests\/db\/r284-unsubscribe-0464\.sql/);
  assert.match(ra, /run "r284-apply-0464" "APPLY-0464: ALL OK"/);
  const ap = read('supabase/APPLY-0464.sql');
  assert.ok(/^[\x00-\x7f]*$/.test(ap), 'ASCII only');
  assert.ok(/^[\x00-\x7f]*$/.test(MIG), 'migration ASCII only');
  // only the transaction-local DB-05 template (lock_timeout + statement_timeout); no session setting, no temp table
  assert.match(ap.replace(/^--.*\n/gm, ''), /^begin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.doesNotMatch(ap.replace(/^--.*$/gm, '').replace(/^set local (lock|statement)_timeout = '[0-9a-z]+';$/gm, ''), /\btemp(orary)? table|^\s*set (local |session )?[a-z_.]+ *(=|to)|set_config\(/im);
  assert.doesNotMatch(ap.replace(/= ''/g, ''), /''/, 'no doubled single quotes inside strings');
  assert.ok(ap.includes(MIG.trim()), 'same content as the migration');
  assert.match(ap, /^begin;$/m); assert.match(ap, /^commit;$/m);
  assert.equal((ap.match(/^ {2}\('\d{2} /gm) || []).length, 9, 'nine check rows');
  assert.match(ap, /\) c\(item, ok\);/);
});
t('6b additive only: no drop / delete / truncate of data, no change to a 0165 function body', () => {
  const body = MIG.replace(/--[^\n]*/g, '');
  assert.doesNotMatch(body, /\bdrop (table|function|trigger|index|column)\b/i);
  assert.doesNotMatch(body, /\bdelete from\b|\btruncate\b/i);
  assert.equal((body.match(/drop constraint/gi) || []).length, 1, 'only the email_optouts source check is widened');
  for (const f of ['email_unsub_token', 'email_unsub_status', 'email_unsub_set', 'email_is_opted_out', 'comms_outbox_unsub', '_eu165_parse'])
    assert.doesNotMatch(body, new RegExp('create or replace function public\\.' + f + '\\('), f + ' untouched');
});

console.log(`r284-unsubscribe: ${n} passed`);
