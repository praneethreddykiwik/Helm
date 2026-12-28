// e2e-data-integrity-0499.test.mjs - E2E-1226 LINKS-01 / LINKS-06 / DB-03 / DB-04 (SQL 0499). The behaviour is proven on a
// disposable database by tests/db/e2e-data-integrity-0499.sql; this file pins the SQL shape and its wiring (MANIFEST, APPLY,
// run-all, the prod checker) and checks that the browser's own number rule agrees with the new server rule.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok - ' + name); } catch (e) { console.error('FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const MIG = read('supabase/migrations/0499_e2e_data_integrity.sql'), APPLY = read('supabase/APPLY-0499.sql');
const MAN = read('supabase/migrations/MANIFEST'), RUNALL = read('scripts/db-test/run-all.sh'), PKG = read('package.json');
const SUITE = read('tests/db/e2e-data-integrity-0499.sql'), CHK = read('supabase/CHECK-PROD-MIGRATIONS.sql');
const code = MIG.replace(/^\s*--.*$/gm, '');

// the server rule, written the same way as in 0499 (_r499_plain_number_ok), for a JSON value
const PLAIN = /^\s*[0-9]{1,15}([.][0-9]{1,6})?\s*$/;
const plainOk = (v) => v === undefined || v === null || typeof v === 'number' || (typeof v === 'string' && (/^\s*$/.test(v) || PLAIN.test(v)));

await t('LINKS-01 the rule in the SQL is the one pinned here (and the same text rule 0497 _r324_count reads)', () => {
  assert.ok(MIG.includes("(p #>> '{}') ~ '^\\s*[0-9]{1,15}([.][0-9]{1,6})?\\s*$'"), 'plain-number pattern');
  assert.ok(read('supabase/migrations/0497_r324_guest_limits.sql').includes("'^\\s*[0-9]{1,15}([.][0-9]{1,6})?\\s*$'"), '0497 reads the same text');
  for (const v of [250, '250', ' 250 ', '12.5', '', null, undefined]) assert.ok(plainOk(v), JSON.stringify(v) + ' is plain');
  for (const v of ['+200000', '2e5', '1e9', '0x30D40', 'Infinity', 'NaN', '-5', '1,000', true, [], {}]) assert.ok(!plainOk(v), JSON.stringify(v) + ' is not plain');
});

await t('LINKS-01 every odd value the reproduction used is one the browser reads as a big number - so the server must refuse it', () => {
  // Number() (the browser) and ::numeric (the price code) both read these as numbers; the old ceiling skipped them
  for (const v of ['+200000', '2e5', '0x30D40']) assert.equal(Number(v), 200000);
  assert.equal(Number('1e9'), 1e9);
  for (const v of ['+200000', '2e5', '1e9', '0x30D40']) assert.ok(!plainOk(v));
});

await t('LINKS-01 the trigger: 7 keys, only NEW or CHANGED values, before the range check and the ceiling', () => {
  assert.match(code, /array\['c:guests', 'c:chairs', 'p:guests', 'p:chairs', 'p:platePrice', 'p:chairPrice', 'p:other'\]/);
  assert.match(code, /if o is not distinct from v then continue; end if;/);
  assert.match(code, /using errcode = '22023', hint = 'r499_plain_number'/);
  assert.match(code, /create trigger ab_quote_numbers_plain before insert or update of client, pricing on public\.quotes/);
  assert.ok('ab_quote_numbers_plain' < 'ab_quote_pricing_bounds' && 'ab_quote_numbers_plain' < 'ab_r324_count_ceiling', 'fires first (name order)');
});

await t('LINKS-06 vendor bookings: closed + frozen freeze, same text and hints as expense_claims, money columns only', () => {
  assert.match(code, /create trigger aa_r499_resources_freeze before insert or update or delete on public\.event_resources/);
  assert.ok(code.includes("'This event is closed - re-open it first (an admin can re-open it from its Closure page).'") &&
    read('supabase/migrations/0282_r32_security_review.sql').includes("'This event is closed - re-open it first (an admin can re-open it from its Closure page).'"), 'same closed text as 0282');
  assert.match(code, /errcode = '42501', hint = 'event_closed'/);
  assert.match(code, /errcode = '42501', hint = 'money_frozen'/);
  assert.match(code, /array\['label', 'note', 'contract', 'need_id', 'updated_at'\]/);
  assert.match(code, /if not public\._r282_api_caller\(\) then return coalesce\(new, old\); end if;/);
});

await t('DB-03 + DB-04: revoked link in the shared helper, the 2FA / temp password / deactivated gates on naming yourself', () => {
  assert.match(code, /p_kind = 'quote' and exists \(select 1 from public\.quotes q\s+where q\.approval_token = p_ref and q\.approval_token_revoked_at is not null\)/);
  assert.match(code, /where q\.approval_token = p_token and q\.approval_token_revoked_at is null;/);
  assert.match(code, /if not public\.mfa_ok\(\) or public\._r282_temp_pw_pending\(\) or public\._r283_deactivated\(v_org\) then/);
});

await t('0499 SQL: additive, ASCII, wired (MANIFEST, APPLY, run-all, prod checker, npm test)', () => {
  assert.ok(!/\b(drop table|drop function|delete from|truncate|alter table)\b/i.test(code), "no destructive statement");
  assert.ok(/^[\x00-\x7F]*$/.test(MIG) && /^[\x00-\x7F]*$/.test(APPLY) && /^[\x00-\x7F]*$/.test(SUITE), 'ASCII only');
  assert.ok(APPLY.includes(MIG), 'APPLY carries the migration word for word');
  assert.match(APPLY, /^begin;\nset local lock_timeout = '5s';/m);
  assert.equal((APPLY.match(/^(union all )?select '0\d /gm) || []).length, 7, '7 check rows');
  assert.match(MAN, /^forward  supabase\/migrations\/0499_e2e_data_integrity\.sql$/m);
  assert.match(RUNALL, /E2E-DATA-INTEGRITY-0499: ALL PASS \\\(31\/31\\\)/);
  assert.match(RUNALL, /APPLY-0499: ALL OK/);
  assert.match(SUITE, /count\(\*\) = 31 then 'E2E-DATA-INTEGRITY-0499: ALL PASS/);
  assert.match(CHK, /\('0499_e2e_data_integrity', 'trg', 'public\.event_resources', 'aa_r499_resources_freeze', null\)/);
  assert.match(PKG, /node test\/e2e-data-integrity-0499\.test\.mjs/);
});

console.log(`e2e-data-integrity-0499: ${n} passed`);
