// r280-eve-reminders.test.mjs - R280 (0460): the day before an event, "your event is tomorrow" to its confirmed vendors and crew.
// Static + pure-function checks; the database side: tests/db/r280-eve-reminders-0460.sql (51 checks on a local cluster).
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { eveEmail, eveWhatsApp, eveParts, clockText, crewLink, vendorLink, EVE_VENDOR_TX_REASON, EVE_CREW_TX_REASON } from '../supabase/functions/comms-dispatch/eve-reminder.mjs';
import { noticeContent, templateCatalogue } from '../supabase/functions/_shared/wa-studio.mjs';
import { LANE_TABLES } from '../supabase/functions/_shared/reply-to.mjs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0460_r280_eve_reminders.sql'), AP = rd('supabase/APPLY-0460.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh'), CD = rd('supabase/functions/comms-dispatch/index.ts');
const UI = rd('public/eve-reminders-ui.js'), API = rd('public/store-api.js'), AU = rd('public/automations.js'), DB = rd('public/day-before.js');
const CTL = rd('public/control.html'), PT = rd('public/page-tours.js'), PK = JSON.parse(rd('package.json'));
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const O = 'https://www.helm.events', TOK = 'a'.repeat(64), Q = '0f0e0d0c-0b0a-4000-8000-000000000001';
const crew = { id: 'x', audience: 'crew', channel: 'email', to: 'ravi@example.org', name: 'Ravi', studio: 'Aurora Events', event: 'Rao Wedding', date: '12 Dec 2026',
  time: '18:00', venue: 'Grand Hall', tasks: [{ title: 'Stage lights', time: '4:00 PM', pending: true }, { title: 'Sound check', time: '5:00 PM', pending: false }],
  link_path: 'work.html?staff=' + 'b'.repeat(64) + '&event=' + Q };
const vend = { id: 'y', audience: 'vendor', channel: 'email', to: 'sri@example.org', name: 'Sri', studio: 'Aurora Events', event: 'Wedding', date: '12 Dec 2026', time: '6 pm',
  venue: 'Grand Hall', items: [{ what: 'Stage flowers', lines: [{ name: 'Roses', qty: 200, unit: 'stems' }, { name: 'Garlands', qty: 12, unit: null }],
    when_day: '12 Dec 2026', when_time: '2:00 PM', where: 'Hall B gate', token: TOK }] };

t('SQL 0460: ASCII, preflight STOP, additive (no drop table / delete / truncate / drop column), idempotent creates', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII only');
  assert.match(SQL, /raise exception 'STOP 0460:/);
  assert.doesNotMatch(SQL, /\bdrop\s+table\b|\bdelete\s+from\b|\btruncate\b|\bdrop\s+column\b|\bdrop\s+policy\b/i);
  for (const tb of ['eve_reminder_settings', 'eve_reminder_outbox', 'eve_reminder_events']) assert.match(SQL, new RegExp('create table if not exists public\\.' + tb));
  // the only constraint dropped is the send-ledger lane list, re-added wider in the same block
  assert.deepEqual(SQL.match(/drop constraint[^;]*/g), ['drop constraint ops_send_ledger_lane_chk410']);
  assert.doesNotMatch(SQL, /create temp|set_config\(|^\s*set\s/im, 'no session state (paste rules)');
});
t('SQL 0460: OFF by default; trials / samples / closed events never queue; one row per person + channel + date', () => {
  assert.match(SQL, /enabled\s+boolean not null default false/);
  assert.match(SQL, /wa_vendors\s+boolean not null default false/);
  assert.match(SQL, /_r361_live\(p_org, p_quote\)/);
  assert.match(SQL, /_sample_outbound_blocked\(p_org, null\)/);
  assert.match(SQL, /if not public\._r460_may_send\(r\.org_id, r\.quote_id\) then continue/);
  assert.match(SQL, /'evr460:' \|\| p_quote::text \|\| ':' \|\| to_char\(p_date, 'YYYY-MM-DD'\)/);
  assert.match(SQL, /on conflict \(dedupe_key\) do nothing/);
  assert.match(SQL, /o\.person_key = left\(p_person, 340\)\) then return false/);
  assert.match(SQL, /cron\.schedule\('helm-eve-reminders', '5 \* \* \* \*', 'select public\.eve_reminders_tick\(\)'\)/);
});
t('SQL 0460: comments are paste-safe (no quote / double quote / semicolon in a comment); APPLY = migration verbatim in one transaction', () => {
  for (const [i, l] of SQL.split('\n').entries()) {
    let q = false;
    for (let j = 0; j < l.length; j++) {
      if (l[j] === "'") q = !q;
      else if (!q && l.startsWith('--', j)) { assert.ok(!/['";]/.test(l.slice(j)), 'line ' + (i + 1) + ': ' + l.slice(j, j + 60)); break; }
    }
  }
  assert.match(AP, /^-- APPLY-0460[^\n]*\n[\s\S]*?\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n-- 0460_r280_eve_reminders\.sql/);
  assert.ok(AP.trimEnd().endsWith('commit;'));
  const body = SQL.split('-- ---- CHECK (read only)')[0];
  assert.ok(AP.includes(body.trim()), 'migration verbatim');
  assert.match(AP, /notify pgrst, 'reload schema';\n\n-- ---- CHECK \(read only\)/);
});
t('MANIFEST + run-all + package know 0460', () => {
  assert.match(MAN, /\nforward  supabase\/migrations\/0460_r280_eve_reminders\.sql/);
  assert.match(RUN, /run "r280-eve-reminders-0460" "R280-EVE-REMINDERS-0460: ALL PASS \\\(51\/51\\\)"/);
  assert.match(RUN, /run "r280-apply-0460" "APPLY-0460: ALL OK"/);
  assert.match(PK.scripts.test, /node test\/r280-eve-reminders\.test\.mjs/);
});
t('renderer: crew e-mail - tasks with times, pending ones asked to accept, the permanent link, never a phone', () => {
  const m = eveEmail(crew, O);
  assert.equal(m.subject, 'Tomorrow: Rao Wedding - please check your tasks (Aurora Events)');
  assert.match(m.text, /^Hello Ravi,\n\nRao Wedding is tomorrow, 12 Dec 2026 at 6:00 PM, at Grand Hall\./);
  assert.match(m.text, /- Stage lights - 4:00 PM \(please accept\)\n- Sound check - 5:00 PM\n/);
  assert.match(m.text, /1 of your tasks still waits for your Accept\. Please check your tasks again and accept any that are still pending:\nhttps:\/\/www\.helm\.events\/work\.html\?staff=b{64}&event=/);
});
t('renderer: vendor e-mail - products + quantities, delivery time + place, the event TYPE, their link; never a price', () => {
  const m = eveEmail(vend, O);
  assert.equal(m.subject, 'Tomorrow: Wedding on 12 Dec 2026 - your booking with Aurora Events');
  assert.match(m.text, /the Wedding is tomorrow, 12 Dec 2026 at 6:00 PM, at Grand Hall\./);
  assert.match(m.text, /- Roses: 200 stems\n- Garlands: 12\nDelivery: 12 Dec 2026, 2:00 PM at Hall B gate\nYour booking: https:\/\/www\.helm\.events\/vendor-request\?t=a{64}/);
  const withPrice = eveEmail({ ...vend, items: [{ ...vend.items[0], lines: [{ name: 'Roses', qty: 200, price: 50 }] }] }, O);
  assert.doesNotMatch(withPrice.text, /50\b(?! )|price|INR|₹/i);
});
t('renderer: fails closed - bad origin, bad link, no tasks, no vendor link, bad date, unknown audience', () => {
  assert.equal(eveEmail(crew, 'http://evil.test').text.includes('evil'), false);
  assert.equal(crewLink({ link_path: 'https://evil.test/x' }, O), '');
  assert.equal(crewLink({ link_path: 'work.html?token=' + Q }, O), O + '/work.html?token=' + Q);
  assert.equal(vendorLink('xyz', O), '');
  assert.equal(eveEmail({ ...crew, tasks: [] }, O).text, '');
  assert.equal(eveEmail({ ...vend, items: [{ ...vend.items[0], token: null }] }, O).text, '');
  assert.equal(eveEmail({ ...crew, date: '2026-12-12' }, O).text, '');
  assert.equal(eveEmail({ ...crew, audience: 'client' }, O).text, '');
  assert.equal(eveParts(null, O), null);
  // a crew member without a link still gets their tasks, and is told to ask the office
  assert.match(eveEmail({ ...crew, link_path: null }, O).text, /ask the office for your task link/);
  // markup / line breaks in a field never reach the message
  assert.doesNotMatch(eveEmail({ ...crew, event: 'Rao <b>Wedding</b>\nX' }, O).text, /<b>|Wedding<\/b>/);
});
t('renderer: times - 24h / am-pm read, free text left out', () => {
  assert.equal(clockText('18:00'), '6:00 PM'); assert.equal(clockText('09:30'), '9:30 AM'); assert.equal(clockText('00:15'), '12:15 AM');
  assert.equal(clockText('6 pm'), '6:00 PM'); assert.equal(clockText('7:45am'), '7:45 AM'); assert.equal(clockText('evening'), ''); assert.equal(clockText(null), '');
});
t('WhatsApp: one line for the existing helm_event_reminder template (no new Meta template), at most 1000 characters', () => {
  const c = eveWhatsApp(crew, O), v = eveWhatsApp(vend, O);
  assert.match(c, /^Ravi, Rao Wedding is tomorrow, 12 Dec 2026 at 6:00 PM, at Grand Hall\. Your tasks: Stage lights 4:00 PM \(please accept\), Sound check 5:00 PM\. Please check your tasks and accept any still pending: https:\/\/www\.helm\.events\/work\.html\?staff=/);
  assert.match(v, /^Sri, the Wedding is tomorrow, 12 Dec 2026 at 6:00 PM, at Grand Hall\. Your booking: Roses x 200 stems, Garlands x 12\. Delivery: 12 Dec 2026, 2:00 PM at Hall B gate\. Details: https:\/\/www\.helm\.events\/vendor-request\?t=a{64}$/);
  assert.ok(!/[\r\n\t]/.test(c + v));
  const many = eveWhatsApp({ ...crew, tasks: Array.from({ length: 30 }, (_, i) => ({ title: 'Task number ' + i + ' with a long name for the line', time: '4:00 PM', pending: true })) }, O);
  assert.ok(many.length <= 1000 && /and 22 more/.test(many));
  const content = noticeContent('event_reminder', c);
  assert.equal(content.template.name, 'helm_event_reminder');
  assert.ok(templateCatalogue(O).some((x) => x.name === 'helm_event_reminder'), 'already in every studio catalogue');
});
t('comms-dispatch: the day-before lane - both channels, studio number only, STOP check, retried mark + ledger, own footer + reply-to', () => {
  assert.match(CD, /import \{ eveEmail, eveWhatsApp, EVE_VENDOR_TX_REASON, EVE_CREW_TX_REASON \} from "\.\/eve-reminder\.mjs";/);
  assert.match(CD, /for \(const ch of \["email", "whatsapp"\] as const\) \{\n\s+if \(ch === "email" && !mailOn\) continue;/);
  assert.match(CD, /admin\.rpc\("eve_reminder_claim", \{ p_limit: batch, p_channel: ch \}\)/);
  assert.match(CD, /if \(already\("eve_reminder", id\)\) res = "sent";/);
  assert.match(CD, /await mark\("eve_reminder", id, res === "sent", "eve_reminder_mark", \{ p_id: id, p_status: markStatus\(res\), p_wamid: wamid, p_reason: reason \}, wamid\)/);
  assert.match(CD, /const sender = await waSenderOf\(org\);/);
  assert.match(CD, /noticeContent\("event_reminder", text\)/);
  assert.match(CD, /const stop = await waStopped\(admin, to, org\);/);
  assert.match(CD, /await withReply\("eve", id,/);
  assert.equal(LANE_TABLES.eve, 'eve_reminder_outbox');
  assert.ok(EVE_VENDOR_TX_REASON.length < 200 && EVE_CREW_TX_REASON.length < 200);
});
t('page: Settings card + Automations switch + Day before line + store calls + tour', () => {
  assert.match(API, /eveReminders = \{\n\s+settings: \(\) => \(supa \? rpc\("eve_reminder_settings_get", \{\}\)/);
  assert.match(API, /status: \(quoteId\) => \(supa && quoteId \? rpc\("eve_reminder_status", \{ p_quote: quoteId \}\)/);
  assert.match(AU, /\{ key: "eve_reminders", group: "outside", name: "Event tomorrow - vendors & crew", sends: \["vendors", "crew"\]/);
  assert.match(CTL, /<div class="card" id="eveCard" hidden><\/div>/);
  assert.match(CTL, /HelmEveReminders\.settingsCard\(\$\("#eveCard"\)\)/);
  assert.match(CTL, /<script src="eve-reminders-ui\.js\?v=\d+"><\/script>/);
  for (const p of ["ops.html", "monitor.html", "ready.html"]) assert.match(rd("public/" + p), /<script src="eve-reminders-ui\.js\?v=\d+"><\/script>\n<script src="task-status\.js\?v=\d+"><\/script>/, p);
  assert.match(DB, /if \(!pre && ctx\.quoteId && global\.HelmEveReminders && global\.HelmEveReminders\.line\)/);
  assert.match(PT, /\{ sel: "#eveCard", title: "Event tomorrow - vendors & crew"/);
  assert.doesNotMatch(UI, /innerHTML|insertAdjacentHTML|document\.write/);
});
t('page: the Day before line words (pure)', () => {
  const ctx = { window: {}, document: undefined };
  ctx.globalThis = ctx.window; vm.createContext(ctx); vm.runInContext(UI.replace('typeof window !== "undefined" ? window : globalThis', 'window'), ctx);
  const E = ctx.window.HelmEveReminders;
  assert.equal(E.hourText(10), '10:00 AM'); assert.equal(E.hourText(13), '1:00 PM'); assert.equal(E.hourText(0), '12:00 AM'); assert.equal(E.hourText(99), '');
  assert.equal(E.statusText({ enabled: false }), 'Event tomorrow reminders to vendors and crew are off - switch them on in Settings → Automations.');
  assert.equal(E.statusText({ enabled: true, send_hour: 10, to_vendors: true, to_crew: true, vendor: {}, crew: {} }), 'Confirmed vendors and crew get an event tomorrow reminder at 10:00 AM the day before.');
  assert.equal(E.statusText({ enabled: true, vendor: { people: 3, sent: 3 }, crew: { people: 5, sent: 4, waiting: 1 }, first_sent_text: '10:05 AM, 3 Dec' }),
    'Event tomorrow reminders: 3 of 3 vendors reminded · 4 of 5 crew reminded, 1 waiting (first at 10:05 AM, 3 Dec).');
  assert.equal(E.statusText({ trial_no_send: true, enabled: true }), 'Event tomorrow reminders to vendors and crew: not sent during the free trial.');
  assert.equal(E.statusText(null), '');
});
console.log(`r280-eve-reminders: ${n} checks OK`);
