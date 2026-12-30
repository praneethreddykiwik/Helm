// r326-sql.test.mjs - R326 round 2 (SQL group, 0502): source checks that the migration, its paste file, MANIFEST, the prod
// checker, the DB suite and run-all.sh agree, and that each finding's rule is in the SQL. The behaviour itself is proved on a
// disposable database by tests/db/r326-round2-0502.sql (33 checks, run by scripts/db-test/run-all.sh).
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
const r = (f) => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

const MIG = r('supabase/migrations/0502_r326_round2.sql');
const APPLY = r('supabase/APPLY-0502.sql');
const code = (s) => s.split('\n').filter((l) => !/^\s*--/.test(l)).join('\n');

t('0502: listed in MANIFEST (after 0501, before 0503), in the prod checker, in run-all.sh, with its DB suite', () => {
  const fwd = r('supabase/migrations/MANIFEST').split('\n').filter((l) => /^forward\s/.test(l)).map((l) => l.trim());
  const k = fwd.indexOf('forward  supabase/migrations/0502_r326_round2.sql');   // R329: 0503 comes after it
  assert.ok(k > 0 && fwd[k - 1] === 'forward  supabase/migrations/0501_e2e_link_ip.sql' && (k === fwd.length - 1 || /0503_r329_regression/.test(fwd[k + 1])));
  assert.match(r('supabase/CHECK-PROD-MIGRATIONS.sql'), /0502_r326_round2/);
  const ra = r('scripts/db-test/run-all.sh');
  assert.match(ra, /run "r326-round2-0502" "R326-ROUND2-0502: ALL PASS \\\(40\/40\\\)" psql -q -f tests\/db\/r326-round2-0502\.sql/);
  assert.match(ra, /supabase\/APPLY-0502\.sql/);
  assert.ok(existsSync(new URL('../tests/db/r326-round2-0502.sql', import.meta.url)));
});
t('0502: ASCII only, additive (no drop / truncate / delete of data), safe to run twice', () => {
  assert.ok(!/[^\x00-\x7F]/.test(MIG), 'ASCII only');
  const c = code(MIG).toLowerCase();
  assert.ok(!/\bdrop\s+(table|column|function|trigger|policy|index)\b/.test(c), 'no drop');
  assert.ok(!/\btruncate\b/.test(c) && !/\bdelete\s+from\b/.test(c), 'no delete / truncate');
  assert.match(c, /on conflict \(from_stage, to_stage\) do nothing/);
  for (const tg of ['zz_r502_plan_lock', 'zz_r502_menu_lock', 'zz_r502_closed']) {
    assert.match(c, new RegExp("if not exists \\(select 1 from pg_trigger where tgname = '" + tg + "'"));
  }
});
t('APPLY-0502 = one transaction around the migration text, with a lock timeout and 7 check rows', () => {
  assert.match(APPLY, /^-- APPLY-0502/);
  assert.match(APPLY, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.ok(APPLY.includes(MIG), 'the migration text is pasted whole');
  assert.match(APPLY, /\ncommit;\n/);
  assert.equal((APPLY.match(/^(select|union all select) '0[1-7] /gm) || []).length, 7);
});
t('CTL-01: a never-closed event cannot be re-opened; re-open goes back to the stage before closing', () => {
  assert.match(MIG, /raise exception 'This event is not closed\.' using errcode = '22023', hint = 'event_not_closed'/);
  assert.match(MIG, /Only an admin can re-open a closed event \(use Re-open and give a reason\)\./);
  assert.match(MIG, /\$o\$else 'settlement' end\$o\$, \$n\$else public\._r502_reopen_stage\(p_quote_id\) \/\* r326-0502 \*\/ end\$n\$/);
  assert.match(MIG, /a\.changed -> 'lifecycle_stage' ->> 1 = 'closed'/);
  // review fix: no record = Settlement (the old behaviour); an early stage before closing is put back as it was
  assert.match(MIG, /return case when v_was = any \(v_known\) then v_was else 'settlement' end;\nend \$\$;/);
  assert.match(MIG, /v_known text\[\] := array\['lead', 'discovery', 'proposal', 'quote', 'confirmed'/);
  assert.ok(!/else 'event_day' end/.test(code(MIG)), 'no Event day fallback');
  for (const st of ['event_day', 'in_progress', 'confirmed', 'approved', 'advance_paid']) {
    assert.match(MIG, new RegExp("\\('closed', '" + st + "', 're-opened \\(r326-0502\\)'\\)"));
  }
  // the early stages are NOT global moves: legal only inside the admin re-open (helm.a156_reopen), so a direct
  // Closed -> Draft stays illegal (r23 state machine #29)
  for (const st of ['lead', 'draft', 'sent', 'viewed', 'expired', 'lost']) {
    assert.ok(!new RegExp("\\('closed', '" + st + "', 're-opened").test(MIG), st);
  }
  assert.match(MIG, /or \(p_from = 'closed' and p_to in \('lead', 'draft', 'sent', 'viewed', 'expired', 'lost'\)\n\s+and coalesce\(current_setting\('helm\.a156_reopen', true\), ''\) <> ''\);/);
});
t('CTL-07 / CTL-04: no new approval / booklet link for a cancelled or closed event', () => {
  assert.match(MIG, /This event is cancelled - restore it first\./);
  assert.match(MIG, /This event is closed - re-open it first/);
  assert.equal((code(MIG).match(/perform public\._r502_link_guard\(p_quote_id\);/g) || []).length, 2);
});
t('CTL-03 / CTL-04: menu lock + closed lock triggers use the plan-lock rule and the 0441 closed guard', () => {
  assert.match(MIG, /perform set_config\('helm\.r502_menu_lock', coalesce\(p_quote_id::text, ''\), true\);/);
  assert.equal((code(MIG).match(/if not public\._r397_enforce\(\) then return/g) || []).length, 3);
  assert.match(MIG, /The menu is locked - unlock it to change dishes\./);
  assert.match(MIG, /The menu is locked - unlock it to change the package or menu\./);
  assert.match(MIG, /The menu can only be locked or unlocked with the Lock menu button\./);
  assert.match(MIG, /perform public\._r441_closed_guard\(v_q, 'venue and menu plan'\);/);
  // review fix: a stored package / menu sent back with only space differences is not a change
  assert.match(MIG, /v_menu := nullif\(btrim\(regexp_replace\(coalesce\(new\.package, ''\), '\\s\+', ' ', 'g'\)\), ''\)/);
  // review fix: photos (event_media) are never locked by closing an event
  assert.ok(!/event_media/.test(code(MIG)), 'event_media is not touched by 0502');
  assert.ok(!/tgrelid = 'public\.event_media'::regclass\) then\n\s+create trigger/.test(APPLY));
});
t('ROLES-02: client / crew / worker see only notices addressed to them; the bell copy is made again', () => {
  assert.match(MIG, /\(coalesce\(p\.role, ''\) in \('client', 'crew', 'worker'\)\) as own_only/);
  assert.match(MIG, /and \(not me\.own_only\n\s+or \(jsonb_typeof\(n\.detail -> 'notify'\) = 'array' and \(n\.detail -> 'notify'\) \? p_uid::text\)/);
  assert.match(MIG, /s := public\._r401_sync\(\);/);
  // review fixes: no removed 'coordinator' role (0400); crew task notices addressed by phone / task id still reach crew
  assert.ok(!/'coordinator'/.test(code(MIG)), 'no coordinator role');
  assert.match(MIG, /\(coalesce\(p\.role, ''\) in \('admin', 'manager'\) or public\._r23_area\(p_org, p\.role, 'closure', 'view'\)\) as cl,/);
  assert.match(MIG, /\), crew as materialized \(/);
  assert.match(MIG, /c\.ph = right\(regexp_replace\(n\.recipient, '\[\^0-9\]', '', 'g'\), 10\)/);
  assert.match(MIG, /t\.id::text = n\.detail ->> 'task_id'/);
  // the bell window copy anchors of _r401_vis_def appear once each
  for (const a of ['  ), pairs as materialized (', 'select distinct n.kind, n.channel from public.notifications n where n.org_id = p_org',
    '    join public.notifications n on n.org_id = p_org\n']) {
    assert.equal(MIG.split(a).length - 1, 1, a);
  }
});
t('ROLES-07: event brief answers 42501 not allowed; SETTINGS-06 limits; CTL-08 plain OTP message', () => {
  assert.match(MIG, /raise exception 'not allowed' using errcode = '42501';/);
  assert.ok(!/errcode = 'P0002'/.test(code(MIG)));
  assert.match(MIG, /perform public\._r502_pricing_limits\(v_new, v_old\);/);
  assert.match(MIG, /continue when p_old is not null and jsonb_typeof\(p_old\) = 'object' and \(p_old -> k\) is not distinct from x;/);
  assert.match(MIG, /% can be 1 to 1,00,000 \(a whole number\)\./);
  assert.match(MIG, /Max hall length \/ breadth can be 20 to 2,000 ft \(a whole number\)\./);
  assert.match(MIG, /Advance %% can be 0 to 100\./);
  assert.match(MIG, /We couldn''t send a text message code right now\. Please use the e-mail code instead\./);
});
t('SETTINGS-05: the privacy PIN card says a forgotten-PIN reset needs two-step, before the PIN is changed', () => {
  assert.match(r('public/control.html'), /If the PIN is ever forgotten, putting it back to 0000 needs two-step verification on your account, so set up two-step before you change the PIN\./);
});
console.log('r326-sql: ' + n + ' passed');
