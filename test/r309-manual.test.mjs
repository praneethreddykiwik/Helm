// r309-manual.test.mjs - R309 (0489): both user manuals name the Settings places of the current menu (public/control-split.js).
// Static checks, no network, no DB. The database side: tests/db/r309-manual-0489.sql.
import { readFileSync, existsSync } from 'node:fs';
import assert from 'node:assert/strict';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const U = await import(new URL('../scripts/build-unified-manual.mjs', import.meta.url));
const T = await import(new URL('../scripts/build-trial-manual.mjs', import.meta.url));
const R = await import(new URL('../scripts/manual-release.mjs', import.meta.url));
const PAID = U.chapters(), TRIAL = T.collect();
const dec = (h) => h.replace(/<[^>]+>/g, '').replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n)).replace(/&gt;/g, '>').replace(/&lt;/g, '<').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
const SECT = [...rd('public/control-split.js').matchAll(/\{key:"\w+",\s*group:"([^"]+)",\s*label:"([^"]+)"/g)].map((m) => ({ group: m[1], label: m[2] }));
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

t('1 every "Settings -> X" of both manuals is a section of the menu', () => {
  assert.equal(SECT.length, 23);
  const labels = SECT.map((s) => s.label).sort((a, b) => b.length - a.length); let seen = 0;
  for (const c of [...PAID, ...TRIAL]) for (const m of dec(c.html).matchAll(/Settings (?:→|->|>|-) ?([A-Z][^\n]{0,60})/g)) {
    if (/Settings - [A-Z]/.test(m[0])) continue;
    seen++; assert.ok(labels.some((l) => m[1].startsWith(l)), c.key + ': ' + m[0]);
  }
  assert.ok(seen > 40, 'found ' + seen);
});
t('2 the table of the Settings chapter = the menu: the same 6 groups and 23 sections in the same order', () => {
  const h = PAID.find((c) => c.key === 'control').html, rows = [...h.matchAll(/<tr>(?:<td rowspan="(\d+)">([^<]+)<\/td>)?<td>([^<]+)<\/td><td>/g)]; let g = '';
  assert.deepEqual(rows.map((m) => { if (m[2]) g = dec(m[2]); return g + ' / ' + dec(m[3]); }), SECT.map((s) => s.group + ' / ' + s.label));
  for (const m of rows) if (m[2]) assert.equal(+m[1], SECT.filter((s) => s.group === dec(m[2])).length);
  for (const x of ['Use a different name or address', 'Folded lists', 'Unsaved changes in']) /* R310: Copy from General is gone */ assert.ok(h.includes(x), x);
});
t('3 the trial chapter never offers a section the trial does not have', () => {
  const off = [...(/var TRIAL_OFF=\{([^}]+)\}/.exec(rd('public/control-split.js'))[1]).matchAll(/(\w+):1/g)].map((m) => m[1]).sort();
  assert.deepEqual(off, ['compliance', 'data', 'general', 'links', 'ltemplates', 'notify', 'privacy', 'renders']);
});
t('4 the new pictures exist and 0489 asks for them', () => {
  for (const f of ['control', 'm-automations', 'm-cc-users', 'm-cc-access', 'm-settings-copy', 'm-settings-messages', 'm-settings-reminders', 'm-settings-trial'])
    { assert.ok(existsSync(new URL('../docs/manual/screenshots/' + f + '.webp', import.meta.url)), f); assert.ok(rd('supabase/migrations/' + R.FILE + '.sql').includes('data-shot="' + f + '"'), f); }
});
t('5 0489 stands alone after 0487: listed after it, paste file = migration + read-only checks, nothing but text calls', () => {
  assert.ok(R.NUM >= 489);   // R310: the newest release is 0490; 0489 stays as it was
  const man = rd('supabase/migrations/MANIFEST'), a = man.indexOf('0487_r307_manual_dec.sql'), b = man.indexOf('forward  supabase/migrations/0489_r309_manual_settings.sql'); assert.ok(a > 0 && b > a);
  const sql = rd('supabase/migrations/0489_r309_manual_settings.sql'), ap = rd('supabase/APPLY-0489.sql'); assert.ok(ap.includes(sql));
  for (const s of [sql, ap]) { assert.match(s, /^[\x00-\x7f]*$/); const own = s.replace(/\$\$[\s\S]*?\$\$/g, '$$$$'); for (const l of own.split('\n')) if (/^\s*--/.test(l)) assert.doesNotMatch(l, /['";]/, l);
    assert.doesNotMatch(own.split('\n').filter((l) => !/^\s*--/.test(l)).join('\n'), /\b(create|alter|drop|grant|revoke|truncate|delete|update)\b/i); }
});
console.log(process.exitCode ? 'r309-manual: FAILED' : 'r309-manual: ' + n + ' checks passed');
