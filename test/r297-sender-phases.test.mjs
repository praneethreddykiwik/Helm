// r297-sender-phases.test.mjs - R297: sender efficiency phase D (0474, the HQ health alert) and phase B (0475, the gate).
// No network, no database. The two migrations + APPLY files (additive, ASCII, paste-safe, who may call what), the same
// queue list as 0473, the ops-alert function's guards, the pure message builder, and the wiring.
// Behaviour: tests/edge/r297-ops-alert.test.ts (the real handler), tests/db/r297-ops-alert-0474.sql,
// tests/db/r297-dispatch-kick-0475.sql.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const M = await import(new URL('../supabase/functions/ops-alert/message.mjs', import.meta.url));
const P = await import(new URL('../supabase/functions/comms-dispatch/due-plan.mjs', import.meta.url));
const S473 = rd('supabase/migrations/0473_r296_dispatch_due.sql');
const S474 = rd('supabase/migrations/0474_r297_ops_alert.sql'), A474 = rd('supabase/APPLY-0474.sql');
const S475 = rd('supabase/migrations/0475_r297_dispatch_kick.sql'), A475 = rd('supabase/APPLY-0475.sql');
const FN = rd('supabase/functions/ops-alert/index.ts'), CFG = rd('supabase/config.toml'), MF = rd('supabase/migrations/MANIFEST');
const RA = rd('scripts/db-test/run-all.sh'), API = rd('docs/project/API.md'), GUIDE = rd('docs/ops/SENDER-EFFICIENCY.md');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const code = (s) => s.replace(/^\s*--.*$/gm, '');
const body = (sql, fn) => { const i = sql.indexOf('create or replace function public.' + fn + '('); assert.ok(i >= 0, fn); return sql.slice(i, sql.indexOf('end $$;', i)); };

await t('both migrations + APPLY files: ASCII, paste-safe comments, no temp tables, nothing dropped / deleted / unscheduled', () => {
  for (const [f, s] of [['0474', S474], ['APPLY-0474', A474], ['0475', S475], ['APPLY-0475', A475]]) {
    assert.ok(/^[\x09\x0a\x0d\x20-\x7e]*$/.test(s), f + ' ASCII');
    assert.ok(!/\bcreate\s+(temp|temporary)\s+table\b/i.test(s), f);
    for (const l of s.split('\n').filter((x) => /^\s*--/.test(x))) assert.ok(!/['";]/.test(l), f + ' paste-safe comment: ' + l);
    assert.ok(!/\b(drop\s+(table|function|trigger|policy|index|schema)|truncate|delete\s+from|unschedule)\b/i.test(code(s)), f + ': nothing dropped / deleted / unscheduled');
  }
  assert.ok(A474.includes(S474.trim()) && A475.includes(S475.trim()), 'APPLY carries each migration unchanged');
  for (const a of [A474, A475]) { assert.match(a, /\nbegin;\n/); assert.match(a, /\ncommit;\n$/); assert.equal((a.match(/^\s*\('0[1-5] /gm) || []).length, 5); }
  assert.match(A474, /^-- APPLY-0474 /); assert.match(A475, /^-- APPLY-0475 /);
});

await t('0475: the queue list is the 0473 list, row for row (too many calls are possible, too few are not)', () => {
  const rows = (s) => [...s.matchAll(/^\s+\('([a-z_]+)',\s+'([a-z_]+)',\s+'((?:[^']|'')+)'\)/gm)].map((m) => m.slice(1).join(' | '));
  const a = rows(S473), b = rows(S475);
  assert.equal(a.length, 17); assert.deepEqual(b, a, '0475 list = 0473 list');
  assert.deepEqual(a.map((r) => r.split(' | ')[0]).sort(), [...P.LANES].sort(), '= the lanes the sender knows');
  const due = body(S475, '_r475_anything_due');
  assert.match(due, /if to_regclass\('public\.' \|\| q\.tbl\) is null then return true; end if;/, 'a missing queue table = waiting');
  assert.match(due, /exception when query_canceled or others then[^\n]*\n\s+return true;/, 'a failing or timed-out check = waiting');
  assert.ok(!/\b(insert|update|delete)\b/i.test(code(due)), 'the check only reads');
});

await t('0475: the gate - nothing until adopted, the old command is what it runs, never shown; owner tools only by hand', () => {
  const kick = body(S475, 'comms_dispatch_kick');
  assert.match(S475, /create or replace function public\.comms_dispatch_kick\(\)\nreturns text language plpgsql volatile security definer set search_path = ''/, 'definer + empty search path like every comms function (tests/db/comms-automation.sql check 05)');
  assert.match(kick, /raise exception 'comms_dispatch_kick: not adopted[^']*' using errcode = '55000';/);
  assert.match(kick, /v_call := s\.mode <> 'on' or v_need;/, 'off and shadow pass every run on');
  assert.match(kick, /v_floor := s\.gate_call_at is null or s\.gate_call_at <= now\(\) - make_interval\(mins => s\.floor_minutes\) \+ interval '20 seconds';/);
  assert.match(kick, /perform set_config\('search_path', '"\$user", public, extensions', true\);\s+execute s\.prev_command;/);
  assert.equal((code(S475).match(/execute s\.prev_command/g) || []).length, 1, 'the kept command is run in one place only');
  const adopt = body(S475, 'comms_kick_adopt'), rel = body(S475, 'comms_kick_release'), rep = body(S475, 'comms_kick_report');
  assert.match(adopt, /if position\('comms_dispatch_kick' in coalesce\(j\.command, ''\)\) > 0 then return 'already adopted - nothing changed'; end if;/);
  assert.match(adopt, /position\('\/functions\/v1\/comms-dispatch' in coalesce\(j\.command, ''\)\) = 0\s+and position\('ops_kick_mailer\(''comms-dispatch''\)' in coalesce\(j\.command, ''\)\) = 0/);
  assert.match(adopt, /set job_name = p_job, prev_command = j\.command, adopted_at = now\(\), mode = 'off'/);
  assert.match(adopt, /cron\.alter_job\(job_id := \$1, command := \$2\)' using j\.jobid, v_kick;/);
  assert.match(rel, /cron\.alter_job\(job_id := \$1, command := \$2\)' using j\.jobid, s\.prev_command;/);
  assert.ok(!/active\s*:=|schedule\s*:=/.test(code(S475)), 'schedule and active are never passed to alter_job');
  assert.ok(!/prev_command/.test(rep.slice(rep.indexOf('return jsonb_build_object')).replace("coalesce(s.prev_command, '') <> ''", '')) && !/'command'/.test(rep), 'the report only says adopted yes / no - it never returns the command');
  assert.ok(!/cron\.schedule/.test(code(S475)), '0475 creates no job');
  assert.match(S475, /constraint comms_kick_state_floor_chk check \(floor_minutes between 2 and 12\)/, 'floor below the 15-minute HQ heartbeat limit');
  assert.match(S475, /mode\s+text\s+not null default 'off'/);
  assert.ok(!/grant\s+execute[^;]*to\s+(anon|authenticated|service_role)/i.test(code(S475)) && !/execute 'grant/.test(code(S475)), 'no API role gets anything');
});

await t('0474: the alert - off by default, service role only, red lines only, one alert per window, the job only added when set up', () => {
  assert.match(S474, /enabled\s+boolean\s+not null default false/);
  assert.match(S474, /alert_email\s+text\s+not null default 'notifications@helm\.events'/);
  const claim = body(S474, 'ops_alert_claim'), mark = body(S474, 'ops_alert_mark'), red = body(S474, '_r474_red_checks');
  for (const f of [claim, mark]) assert.match(f, /if coalesce\(auth\.jwt\(\) ->> 'role', ''\) <> 'service_role' then\s+raise exception 'not authorized' using errcode = '42501';/);
  assert.match(red, /exception when query_canceled or others then/); assert.match(red, /where c ->> 'level' = 'red';/);
  assert.match(red, /jsonb_build_object\('key', left\(coalesce\(c ->> 'key', ''\), 40\), 'label', left\(coalesce\(c ->> 'label', ''\), 80\),\s+'text', left\(coalesce\(c ->> 'text', ''\), 300\)\)/);
  const order = ['if not s.enabled then', "'too_soon'", "'sent_recently'", "'in_progress'", "'send', true"].map((x) => claim.indexOf(x));
  assert.ok(order.every((x, i) => x > 0 && (i === 0 || x > order[i - 1])), 'off, too soon, sent recently, in progress are all checked before an alert is handed out');
  assert.match(S474, /execute 'grant execute on function public\.ops_alert_claim\(\) to service_role';\s+execute 'grant execute on function public\.ops_alert_mark\(boolean\) to service_role';/);
  assert.equal((code(S474).match(/execute 'grant /g) || []).length, 2, 'only those two grants');
  assert.match(S474, /execute 'select exists \(select 1 from cron\.job where jobname = \$1\)' into v_has using 'helm_ops_alert';\s+if v_has then return; end if;/, 'an existing job is left alone');
  assert.match(S474, /execute 'select cron\.schedule\(\$1, \$2, \$3\)' using 'helm_ops_alert', '\*\/5 \* \* \* \*', 'select public\.ops_alert_kick\(\)';/);
  assert.ok(!/alter_job/.test(code(S474)), '0474 alters no job');
  assert.match(body(S474, 'ops_alert_kick'), /v_base \|\| '\/ops-alert'/);
});

await t('ops-alert function: timer secret first, nothing claimed without a provider, one e-mail, mark either way, no recipient in the answer', () => {
  assert.match(CFG, /\[functions\.ops-alert\][^\n]*\nverify_jwt = false/);
  const i = (s) => { const k = FN.indexOf(s); assert.ok(k > 0, s); return k; };
  assert.ok(i('if (req.method !== "POST")') < i('secretMatches(req.headers.get("x-helm-cron-secret") || "", Deno.env.get("HELM_OPS_ALERT_SECRET") || "")'));
  assert.ok(i('if (!ok) return json({ error: "unauthorized" }, 401);') < i('createClient('), 'refused before any database client');
  assert.ok(i('if (!mc.provider)') < i('admin.rpc("ops_alert_claim")'), 'no provider -> nothing claimed');
  assert.match(FN, /if \(d\.send !== true\) return json\(\{ status: "ok", sent: 0, reason:/);
  assert.match(FN, /await admin\.rpc\("ops_alert_mark", \{ p_sent: sent \}\);/);
  assert.equal((FN.match(/await sendMail\(/g) || []).length, 1);
  assert.match(FN, /import \{ mailConfig, sendMail \} from "\.\.\/_shared\/mailer\.ts";/);
  assert.ok(!/comms-dispatch\/|comms_outbox|helm_notice/.test(FN.replace(/^\/\/.*$/gm, '')), 'does not go through the normal sender');
  for (const m of FN.matchAll(/return json\(([^;]*)\);/g)) assert.ok(!/\bto\b\s*[,:}]/.test(m[1]) && !/d\.to/.test(m[1]), 'no recipient in an answer: ' + m[1]);
  assert.ok(!/console\.log|log\.(info|warn|error)\([^)]*\bto\b[,)]/.test(FN), 'the address is never logged');
});

await t('alert message: red lines only, cut + escaped, HQ link, a bad site address falls back', () => {
  const m = M.alertMessage([{ label: 'Message queues', text: '1 queue(s) waiting <b>over</b> an hour' }, { label: 'Scheduled jobs', text: 'x' }], '2026-12-14T10:05:00Z', 'https://helm-v01.vercel.app/');
  assert.equal(m.subject, 'Helm system alert: Message queues (+1 more)');
  assert.ok(m.text.includes('since 14 Dec 2026, 10:05 UTC') && m.text.includes('https://helm-v01.vercel.app/hq'));
  assert.ok(m.html.includes('&lt;b&gt;over&lt;/b&gt;') && !m.html.includes('<b>over</b>'));
  assert.equal(M.alertMessage([], 'x', 'y'), null);
  assert.ok(M.alertMessage([{ label: 'A', text: 'b' }], null, 'http://evil.test').text.includes('https://www.helm.events/hq'));
  assert.equal(M.alertLines(Array.from({ length: 40 }, (_, k) => ({ label: 'L' + k, text: 't' }))).length, M.MAX_LINES);
});

await t('wiring: MANIFEST (0474 then 0475, last), DB suites + APPLY in run-all, API.md, the guide, the e-mail catalogue, the test list', () => {
  const a = MF.indexOf('forward  supabase/migrations/0474_r297_ops_alert.sql'), b = MF.indexOf('forward  supabase/migrations/0475_r297_dispatch_kick.sql');
  assert.ok(a > MF.indexOf('0473_r296_dispatch_due.sql') && b > a);
  assert.match(RA, /run "r297-ops-alert-0474" "R297-OPS-ALERT-0474: ALL PASS \\\(19\/19\\\)" psql -q -f tests\/db\/r297-ops-alert-0474\.sql/);
  assert.match(RA, /run "r297-dispatch-kick-0475" "R297-DISPATCH-KICK-0475: ALL PASS \\\(19\/19\\\)" psql -q -f tests\/db\/r297-dispatch-kick-0475\.sql/);
  assert.match(RA, /run "r297-apply-0474" "APPLY-0474: ALL OK"/); assert.match(RA, /run "r297-apply-0475" "APPLY-0475: ALL OK"/);
  assert.match(API, /\| `ops-alert` \| POST \| false \|/);
  for (const w of ['comms_kick_adopt', "comms_kick_mode('shadow')", "comms_kick_mode('on')", 'comms_kick_release', 'ops_alert_set(true)', 'ops_alert_report', 'COMMS_FULL_SWEEP_MIN=1', 'helm_ops_alert_secret', 'HELM_OPS_ALERT_SECRET'])
    assert.ok(GUIDE.includes(w), 'owner guide names ' + w);
  const C = rd('supabase/functions/_shared/email-compliance.mjs');
  assert.match(C, /\{ id: "ops_alert", name: "System alert to the Helm HQ address \(System health stays red\)", sender: "ops-alert", cls: "must" \}/);
  assert.ok(JSON.parse(rd('package.json')).scripts.test.includes('node test/r297-sender-phases.test.mjs'));
});

if (process.exitCode) console.error('r297-sender-phases: FAILED'); else console.log('r297-sender-phases: ' + n + ' passed');
