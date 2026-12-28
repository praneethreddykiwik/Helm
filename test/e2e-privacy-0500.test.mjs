// e2e-privacy-0500.test.mjs - E2E-1226 PP-01 / TEN-01 / DB-04 follow-up (SQL 0500). The behaviour is proven on a disposable database by
// tests/db/e2e-privacy-0500.sql; this file pins the SQL shape and its wiring (MANIFEST, APPLY, run-all, the prod checker), and
// checks that every page that reads the item rate card copes with the hidden default card a non-price role now gets.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok - ' + name); } catch (e) { console.error('FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const MIG = read('supabase/migrations/0500_e2e_privacy.sql'), APPLY = read('supabase/APPLY-0500.sql');
const MAN = read('supabase/migrations/MANIFEST'), RUNALL = read('scripts/db-test/run-all.sh'), PKG = read('package.json');
const SUITE = read('tests/db/e2e-privacy-0500.sql'), CHK = read('supabase/CHECK-PROD-MIGRATIONS.sql');
const STORE = read('public/store-api.js');
const code = MIG.replace(/^\s*--.*$/gm, '');

await t('PP-01 a RESTRICTIVE read policy on audit_log: only crew_members rows, admin first, then the staff_pay_fields rule', () => {
  assert.match(code, /create policy r500_audit_staff_pay on public\.audit_log as restrictive for select to authenticated\s+using \(\(entity is distinct from 'crew_members' or \(select public\.is_admin\(\)\) or public\._r500_audit_crew_visible\(org_id, entity_id, changed\)\)\s+and \(entity is distinct from 'member_profiles' or \(select public\.is_admin\(\)\) or public\._r500_audit_member_pay_visible\(org_id, changed\)\)\);/);
  assert.match(code, /public\._r58_pay_key\(p_org, kk\)/, 'pay keys inside the extra fields use the Staff screen rule');
  assert.match(code, /public\._r58_pay_key\(p_org, k\)/, 'top-level pay columns (day_rate) use the same rule');
  assert.match(code, /if not coalesce\(public\.has_area\('staff', 'view'\), false\) then return false; end if;/, 'extra fields need Staff - Can see, like staff_pay_fields');
  assert.match(code, /c\.profile_id is null\);/, 'pay shows only for a member without a login, like staff_pay_fields');
  assert.match(code, /if p_org is null or p_org is distinct from public\.current_org_id\(\) then return false; end if;/);
  // the Staff screen rule this mirrors (0299)
  const r58 = read('supabase/migrations/0299_r58_crew_events_hardening.sql');
  assert.ok(r58.includes('case when c.profile_id is null or v_admin then c.day_rate end'), 'staff_pay_fields hides pay for a linked member');
});

await t('PP-01 member profiles: the day rate an admin saves through Team (_mp_apply -> member_profiles) follows the same pay rule', () => {
  // the writer this covers: _mp_apply logs {"day_rate": {"new": ...}} under entity member_profiles (0041)
  assert.match(read('supabase/migrations/0041_member_profile.sql'), /jsonb_build_object\('day_rate', jsonb_build_object\('new', v_admin -> 'day_rate'\)\)/);
  const f = code.slice(code.indexOf('create or replace function public._r500_audit_member_pay_visible('), code.indexOf('drop policy if exists r500_audit_staff_pay'));
  assert.match(f, /returns boolean language plpgsql stable security definer set search_path = ''/);
  assert.match(f, /if k in \('by', '_via', '_via_quote'\) or not public\._r58_pay_key\(p_org, k\) then continue; end if;/, 'the Staff screen pay rule, every pay key');
  assert.match(f, /jsonb_typeof\(v\) = 'object' and not exists \(select 1 from jsonb_each\(v\) y where y\.value <> 'null'::jsonb\)/, '{"new": null} is not pay');
  assert.match(f, /return false;/);
  assert.match(code, /'public\._r500_audit_member_pay_visible\(uuid,jsonb\)',/, 'signed-in only, like the other helpers');
});

await t('DB-04 update_my_profile + complete_my_profile ask the same gates as set_my_display_name (0499)', () => {
  for (const fn of ['update_my_profile', 'complete_my_profile']) {
    const i = code.indexOf('create or replace function public.' + fn + '(p_profile jsonb)');
    assert.ok(i > 0, fn);
    const body = code.slice(i, code.indexOf('end $$;', i));
    assert.match(body, /returns jsonb language plpgsql security definer set search_path = ''/, fn);
    assert.match(body, /if public\._mp_pw_pending\(\) then raise exception 'set your own password first' using errcode = '42501'; end if;/, fn + ' keeps the 0041 gate');
    assert.match(body, /if not public\.mfa_ok\(\) or public\._r282_temp_pw_pending\(\) or public\._r283_deactivated\(v_org\) then\s+raise exception 'not authorized' using errcode = '42501'; end if;/, fn);
    assert.match(body, new RegExp("return public\\._mp_apply\\(auth\\.uid\\(\\), p_profile, 'self', " + (fn === 'complete_my_profile' ? 'true' : 'false') + '\\);'), fn + ' same call as 0041');
  }
  const d499 = read('supabase/migrations/0499_e2e_data_integrity.sql');
  assert.ok(d499.includes('if not public.mfa_ok() or public._r282_temp_pw_pending() or public._r283_deactivated(v_org) then'), 'the same gate line as set_my_display_name');
});

await t('PP-01 no stored row is touched: no update / delete of audit_log, the trigger and _audit_redact are not replaced', () => {
  assert.ok(!/\b(update|delete from|truncate)\s+public\.audit_log\b/i.test(code));
  assert.ok(!/function public\.tg_audit\(|function public\._audit_redact\(/i.test(code));
});

await t('TEN-01 the rate card: RESTRICTIVE table policy + get_item_rate_cards both ask _r500_sees_prices', () => {
  assert.match(code, /create policy r500_rate_cards_price_roles on public\.item_rate_cards as restrictive for select to authenticated\s+using \(\(select public\._r500_sees_prices\(\)\)\)/);
  for (const a of ['quotes', 'finance', 'templates', 'layouts', 'design', 'item_pricing']) assert.ok(code.includes(`public.has_area('${a}', 'view')`), a);
  assert.match(code, /if not public\._r500_sees_prices\(\) then\s+return jsonb_build_object\('rates', public\._a86_default_rates\(\), 'canEdit', false, 'custom', '\[\]'::jsonb, 'hidden', true\);/);
  assert.match(code, /coalesce\(public\.user_role\(\), ''\) = 'client' then raise exception 'not authorized' using errcode = '42501'/, 'client still refused');
});

await t('TEN-01 every reader of the rate card copes with the hidden default card (rates present, no error)', () => {
  // store-api: itemRates() -> loadItemRates() sets the rates only when r.rates exists; getPricing() swallows a rate-card failure
  assert.match(STORE, /config\._itemRatesP = config\.itemRates\(\)\.then\(\(r\) => \{ if \(r && r\.rates\) pricing\.setItemRates\(r\.rates\); return r; \}\)/);
  assert.match(STORE, /config\.loadItemRates\(\)\.catch\(\(\) => null\)\]\)/);
  // the Settings card shows only to item_pricing viewers; onboarding / flow read custom[] as an array
  assert.match(read('public/item-pricing.js'), /A\.canView\("item_pricing"\)/);
  assert.match(read('public/onboarding.js'), /Array\.isArray\(ir\.custom\)/);
  assert.match(read('public/flow.html'), /Array\.isArray\(ir\.custom\)/);
  // page start: the bootstrap fills the per-tab cache from parts.get_item_rate_cards exactly like the RPC answer
  assert.ok(STORE.includes('["get_item_rate_cards", "rates"]'));
});

await t('0500 SQL: additive, ASCII, wired (MANIFEST, APPLY, run-all, prod checker, npm test)', () => {
  assert.ok(!/\b(drop table|drop function|delete from|truncate|alter table)\b/i.test(code), 'no destructive statement');
  assert.ok(/^[\x00-\x7F]*$/.test(MIG) && /^[\x00-\x7F]*$/.test(APPLY) && /^[\x00-\x7F]*$/.test(SUITE), 'ASCII only');
  assert.ok(APPLY.includes(MIG), 'APPLY carries the migration word for word');
  assert.match(APPLY, /^begin;\nset local lock_timeout = '5s';/m);
  assert.equal((APPLY.match(/^(union all )?select '0\d /gm) || []).length, 8, '8 check rows');
  assert.match(MAN, /^forward  supabase\/migrations\/0500_e2e_privacy\.sql$/m);
  assert.match(RUNALL, /E2E-PRIVACY-0500: ALL PASS \\\(34\/34\\\)/);
  assert.match(RUNALL, /APPLY-0500: ALL OK/);
  assert.match(RUNALL, /\[ "\$n" -eq 8 \] \|\| \{ echo "only \$n check rows"; exit 1; \}; done; \[ "\$u0" = "\$\(h\)" \] \|\| \{ echo "rows changed"; exit 1; \}; echo "APPLY-0500/);
  assert.match(SUITE, /count\(\*\) = 34 then 'E2E-PRIVACY-0500: ALL PASS/);
  assert.match(CHK, /\('0500_e2e_privacy', 'pol', 'public\.audit_log', 'r500_audit_staff_pay', null\)/);
  assert.match(CHK, /\('0500_e2e_privacy', 'pol', 'public\.item_rate_cards', 'r500_rate_cards_price_roles', null\)/);
  assert.match(PKG, /node test\/e2e-privacy-0500\.test\.mjs/);
});

await t('DB-01 run-all waits for the r324 suite\'s real count (13/13) and APPLY-0497\'s 11 check rows; test 11 no longer compares leads with the start', () => {
  assert.match(RUNALL, /R324-GUEST-LIMITS-0497: ALL PASS \\\(13\/13\\\)/);
  assert.match(RUNALL, /APPLY-0497\.sql[^\n]*\[ "\$n" -eq 11 \]/);
  const R324 = read('tests/db/r324-guest-limits-0497.sql');
  assert.ok(!/= \(select leads from _md5\)/.test(R324), 'no comparison with the start snapshot');
  assert.equal((read('supabase/APPLY-0497.sql').match(/^(union all )?select '\d\d /gm) || []).length, 11);
});

await t('DB-02 rescore2 gives back the anon grants + function bodies its 0032 / 0033 re-apply took; the prod-order builds leave 0499 out with 0404', () => {
  const R2 = read('tests/db/rescore2-fixes.sql');
  assert.ok(R2.indexOf('create temp table _r2_anon_before') < R2.indexOf('\\i supabase/migrations/0032_rescore2_fixes.sql'), 'snapshot before the re-apply');
  assert.ok(R2.indexOf('create temp table _r2_fn_before') < R2.indexOf('\\i supabase/migrations/0032_rescore2_fixes.sql'));
  assert.match(R2, /execute 'grant execute on function ' \|\| f\.sig \|\| ' to anon';/);
  assert.match(R2, /where p\.prosrc is distinct from x\.src loop\s+execute f\.def;/);
  assert.match(read('tests/db/e2e-data-integrity-0499.sql'), /update public\.quotes set approval_token = tok, approval_token_revoked_at = null where id = 'a0000000-0000-4000-8000-00000000da01';/,
    'the 0499 suite sets the fixture link token itself (shared run-all database)');
  for (const f of ['tests/db/r239-order-prod-0404.sh', 'tests/db/r242-p5-order.sh']) assert.match(read(f), /\*0499_e2e_data_integrity\.sql\) continue;; esac/, f);
});

console.log(`e2e-privacy-0500: ${n} passed`);
