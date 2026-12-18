// r311-mail.test.mjs - R311 (0491): "Stop these e-mails" in a studio's client payment / quote reminders.
// Behaviour of the shared footer + headers (email-compliance.mjs), the catalog, the sender wiring in comms-dispatch,
// the SQL file rules (additive, ASCII, service-only sender call) and the owner table. Fake values only, no network.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as C from '../supabase/functions/_shared/email-compliance.mjs';

const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0;
const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };
const V2 = 'v2.' + 'a'.repeat(32) + '.' + 'b'.repeat(64);

t('1 footer: "Stop these e-mails" when asked, "Unsubscribe" stays the default', () => {
  const f = C.mktFooter('https://www.helm.events/unsubscribe?t=' + V2, { sender: 'Sparkle', reason: 'a payment is due', linkText: 'Stop these e-mails' });
  assert.ok(f.text.includes('Stop these e-mails: https://www.helm.events/unsubscribe?t=' + V2));
  assert.match(f.html, />Stop these e-mails<\/a>/);
  assert.ok(!/Unsubscribe/.test(f.html));
  const d = C.mktFooter('https://www.helm.events/unsubscribe?t=' + V2, {});
  assert.match(d.html, />Unsubscribe<\/a>/);
  const evil = C.mktFooter('https://x', { linkText: '<b>x</b>' });
  assert.ok(!evil.html.includes('<b>x</b>'), 'link text escaped');
});
t('2 one-click headers: RFC 2369 + RFC 8058, POST target is the edge function', () => {
  const l = C.unsubLinks(V2, { functionsUrl: 'https://proj.supabase.co/functions/v1' });
  const h = C.listUnsubHeaders(l.oneClick);
  assert.equal(h['List-Unsubscribe-Post'], 'List-Unsubscribe=One-Click');
  assert.ok(h['List-Unsubscribe'].includes('<https://proj.supabase.co/functions/v1/email-unsubscribe?t=' + V2 + '>'));
});
t('3 catalog: client reminders are optional, topic "reminders" scoped to the studio; service mail stays must-send', () => {
  assert.equal(C.emailClass('pay_reminder'), 'optional');
  assert.equal(C.EMAIL_TOPICS.reminders.scope, 'studio');
  for (const id of ['auth', 'team_invite', 'client_link', 'otp', 'payment', 'billing', 'security', 'trial_deletion', 'work']) assert.equal(C.emailClass(id), 'must', id);
});
t('4 comms-dispatch: reminders ask the 0491 call, stopped = skipped + noted, no answer = sent as before', () => {
  const src = read('supabase/functions/comms-dispatch/index.ts');
  assert.match(src, /REMINDER_PURPOSES = new Set\(\["pay_reminder", "quote_expiry"\]\)/);
  assert.match(src, /linkText: "Stop these e-mails"/);
  assert.match(src, /if \(!u \|\| u\.ok !== true\) return \{ keep: true \}/);
  assert.match(src, /noteSkip\(admin, "comms", id, null, "reminders", "opted_out"\)/);
  assert.match(read('supabase/functions/_shared/optional-mail.ts'), /comms_outbox_reminder_unsub/);
});
t('5 the page: GET never unsubscribes (button), undo, no inline script', () => {
  const js = read('public/unsubscribe.js'), html = read('public/unsubscribe.html');
  assert.match(js, /addEventListener\("click", function \(\) \{ act\("unsubscribe"\); \}\)/);
  assert.match(js, /call\("status"\)/);
  assert.ok(html.includes('payment or quote reminders'));
  assert.ok(!/<script>(?!<\/script>)/.test(html));
  const edge = read('supabase/functions/email-unsubscribe/index.ts');
  assert.match(edge, /if \(req\.method === "GET"\)[\s\S]{0,300}status: 303/);
});
t('6 SQL 0491: additive, ASCII, comment lines without quotes, service-only sender call, registered', () => {
  const sql = read('supabase/migrations/0491_r311_mail_reminders.sql');
  assert.ok(/^[\x00-\x7F]*$/.test(sql), 'ASCII');
  assert.ok(!/\b(delete from|truncate|drop table|drop column|update public\.)/i.test(sql));
  for (const l of sql.split('\n')) if (/^\s*--/.test(l)) assert.ok(!/['";]/.test(l), 'comment: ' + l);
  assert.match(sql, /revoke all on function public\.comms_outbox_reminder_unsub\(uuid\) from public, anon, authenticated/);
  assert.match(read('supabase/migrations/MANIFEST'), /forward {2}supabase\/migrations\/0491_r311_mail_reminders\.sql/);
  assert.match(read('scripts/db-test/run-all.sh'), /tests\/db\/r311-unsubscribe\.sql/);
});
console.log('r311-mail: ' + n + ' passed');
