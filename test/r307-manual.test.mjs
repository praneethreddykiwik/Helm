// r307-manual.test.mjs - R307 (0487): the December text of the paid and the free-trial manual. Static checks, no network, no DB.
// The database side: tests/db/r307-manual-0487.sql.
import { readFileSync, readdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const U = await import(new URL('../scripts/build-unified-manual.mjs', import.meta.url));
const T = await import(new URL('../scripts/build-trial-manual.mjs', import.meta.url));
const SQL = rd('supabase/migrations/0487_r307_manual_dec.sql'), AP = rd('supabase/APPLY-0487.sql');
const PAID = U.chapters(), TRIAL = T.collect();
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

t('1 the released files 0469 / 0471 / 0487 and their paste copies are frozen', () => {
  const want = JSON.parse(rd('test/fixtures/r307-manual-frozen.json'));
  for (const [f, h] of Object.entries(want)) assert.equal(createHash('sha256').update(rd(f)).digest('hex'), h, f + ' was changed - ship a new migration instead');
});
t('2 both generators write the newest content migration (now 0489) and it is up to date', () => {
  for (const s of ['build-unified-manual', 'build-trial-manual']) execFileSync(process.execPath, [new URL('../scripts/' + s + '.mjs', import.meta.url).pathname, '--check'], { stdio: 'pipe' });
});
t('3 every paid chapter has a higher revision than 0469; a changed trial chapter has a higher revision than 0471', () => {
  assert.ok(U.REV > 1);
  const old = rd('supabase/migrations/0471_r292_trial_manual.sql');
  for (const c of TRIAL) if (!old.includes('$$' + c.html + '$$')) assert.ok(c.rev > 1, c.key + ': text changed, raise rev');
});
t('4 every picture of both manuals exists in docs/manual/screenshots, no unused picture', () => {
  const have = new Set(readdirSync(new URL('../docs/manual/screenshots/', import.meta.url)).filter((f) => f.endsWith('.webp')).map((f) => f.slice(0, -5))), used = new Set();
  for (const c of [...PAID, ...TRIAL]) for (const m of c.html.matchAll(/data-shot="([a-z0-9-]+)"/g)) { used.add(m[1]); assert.ok(have.has(m[1]), c.key + ': ' + m[1]); }
  assert.deepEqual([...have].filter((x) => !used.has(x)), []);
});
t('5 paste rules: ASCII, comment lines without quotes or semicolons, one transaction, only text calls - no function, table, right or switch', () => {
  for (const s of [SQL, AP]) {
    assert.match(s, /^[\x00-\x7f]*$/);
    const own = s.replace(/\$\$[\s\S]*?\$\$/g, "$$$$");
    for (const l of own.split('\n')) if (/^\s*--/.test(l)) assert.doesNotMatch(l, /['";]/, l);
    const code = own.split('\n').filter((l) => !/^\s*--/.test(l)).join('\n');
    assert.doesNotMatch(code, /\b(create|alter|drop|grant|revoke|truncate|delete|update)\b/i);
  }
  assert.doesNotMatch(SQL, /update public\.helm_manual_settings|enabled\s*=/i);
  assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';[\s\S]*\ncommit;\n$/);
  assert.ok(AP.includes(SQL));
});
t('6 nothing that is switched off is described as working', () => {
  const faq = PAID.find((c) => c.key === 'help-faq').html;
  assert.match(faq, /Not switched on yet\.[\s\S]*your own Gmail address[\s\S]*online payment/);
  for (const c of PAID) if (c.key !== 'help-faq') assert.doesNotMatch(c.html, /Connect Gmail|your own Gmail/i, c.key);
  assert.match(PAID.find((c) => c.key === 'share-approval').html, /Codes by SMS are not switched on/);
});
t('7 the reader sees Version 2 (owner, 17 Dec 2026) - never the internal edition name v6 / v6t or a v7', () => {
  const page = rd('docs/manual/USER-MANUAL.html').replace(/<!--[\s\S]*?-->|<style[\s\S]*?<\/style>/g, '');
  assert.equal((page.match(/Version 2\b/g) || []).length, 2);
  for (const h of [page, ...PAID.map((c) => c.html), ...TRIAL.map((c) => c.html)]) assert.doesNotMatch(h, /\bv[67]t?\b|version [67]\b/i);
});
console.log(process.exitCode ? 'r307-manual: FAILED' : 'r307-manual: ' + n + ' checks passed');
