// r292-trial-manual.test.mjs - R292 (0471): a SEPARATE free-trial manual (owner, 14 Dec 2026).
// Static + pure-function checks (no network, no DB); the database side: tests/db/r292-trial-manual-0471.sql (22 checks).
//  1 the generator: 14 trial chapters from docs/manual/trial/*.md, t- keys, parts, areas, pictures only as the figure token
//    (every name exists in docs/manual/screenshots), links only to trial chapters, ASCII, no unsafe HTML
//  2 the trial text states the real limits (2 quotes, 2 records, you + 2, previews, 000000, TEST receipts, 60 days, 8 days)
//  3 SQL + APPLY paste rules (ASCII, comments without quotes / semicolons, begin / lock_timeout / commit, 6 check rows) and the
//    generated block is up to date
//  4 the manual page: edition name + the trial note (vm)
import { readFileSync, readdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const G = await import(new URL('../scripts/build-trial-manual.mjs', import.meta.url));
const SQL = rd('supabase/migrations/0471_r292_trial_manual.sql'), AP = rd('supabase/APPLY-0471.sql');
const MJS = rd('public/manual.js');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const CH = G.collect();
const SHOTS = new Set(readdirSync(new URL('../docs/manual/screenshots/', import.meta.url)).filter((f) => f.endsWith('.webp')).map((f) => f.replace(/\.webp$/, '')));

// ---------------------------------------------------------------- 1 the generator
t('1a 14 trial chapters, t- keys, known parts, in order, welcome first and the FAQ last', () => {
  assert.equal(CH.length, 14);
  assert.equal(CH[0].key, 't-welcome'); assert.equal(CH[CH.length - 1].key, 't-faq');
  assert.ok(CH.every((c) => /^t-[a-z0-9][a-z0-9_-]{0,37}$/.test(c.key) && G.PARTS.includes(c.part) && c.title));
  for (let i = 1; i < CH.length; i++) assert.ok(CH[i - 1].order <= CH[i].order);
});
t('1b pictures: only the figure token, every name exists in docs/manual/screenshots; ASCII; no unsafe HTML', () => {
  let figs = 0;
  for (const c of CH) {
    assert.ok(!/<img|<script|<style|<iframe|\son[a-z]+=|\sstyle=|javascript:/i.test(c.html), c.key);
    assert.ok(/^[\x00-\x7f]*$/.test(c.html), c.key + ' not ASCII');
    for (const m of c.html.matchAll(/<figure class="mshot" data-shot="([a-z0-9-]+)"/g)) { figs++; assert.ok(SHOTS.has(m[1]), c.key + ': ' + m[1]); }
  }
  assert.ok(figs >= 10, 'pictures ' + figs);
  assert.throws(() => G.parseTrialChapter('x.md', '---\nkey: t-x\npart: Help\n---\n# X\n@shot not-a-real-shot | y\n', () => false), /does not exist/);
  assert.throws(() => G.parseTrialChapter('x.md', '---\nkey: leads\npart: Help\n---\n# X\n'), /start with t-/);
});
t('1c links only to trial chapters; role filter: sales gets leads, not quotes / money / settings / team', () => {
  const keys = new Set(CH.map((c) => c.key));
  for (const c of CH) for (const m of c.html.matchAll(/href="#([\w-]+)"/g)) assert.ok(keys.has(m[1]), c.key + ' -> ' + m[1]);
  const sales = G.trialChaptersFor(CH, 'sales', ['leads', 'crm']);
  assert.ok(sales.includes('t-leads') && sales.includes('t-welcome') && sales.includes('t-after'));
  for (const k of ['t-quotes', 't-money', 't-settings', 't-builder']) assert.ok(!sales.includes(k), k);
  assert.equal(G.trialChaptersFor(CH, 'admin', []).length, 14);
  assert.deepEqual(G.trialChaptersFor(CH, 'nobody', ['leads']), []);
});

// ---------------------------------------------------------------- 2 the trial text
t('2a the trial manual states the real trial rules', () => {
  const all = CH.map((c) => c.html).join('\n');
  for (const s of ['8 days', '2 new quotes', '2 new records', '2 teammates', 'preview', '000000', 'TEST', '60 days', 'read-only', '7 days'])
    assert.ok(all.includes(s), 'missing: ' + s);
  assert.ok(CH.some((c) => c.key === 't-after' && /What changes when you pay/.test(c.html)));
  assert.deepEqual(G.PAID_HIDDEN, ['trial', 'after']);
});

// ---------------------------------------------------------------- 3 SQL
t('3a paste rules: ASCII, comments without quotes / semicolons, APPLY = begin + lock_timeout + 6 checks + commit, no temp table', () => {
  for (const [name, s] of [['migration', SQL], ['APPLY', AP]]) {
    assert.ok(/^[\x00-\x7f]*$/.test(s), name + ' not ASCII');
    s.split('\n').forEach((l, i) => { if (/^\s*--/.test(l)) assert.ok(!/['";]/.test(l), name + ' comment line ' + (i + 1) + ': ' + l); });
    assert.ok(!/create temp|temporary table/i.test(s), name);
  }
  assert.ok(/^begin;$/m.test(AP) && /set local lock_timeout = '5s';/.test(AP) && /^commit;\s*$/m.test(AP));
  assert.equal((AP.match(/\('0\d [^']+', /g) || []).length, 6);
  assert.ok(AP.includes(SQL.slice(SQL.indexOf('-- ---- 0) preflight'), SQL.indexOf('notify pgrst'))), 'APPLY = the migration body');
});
t('3b the generated chapters (now in 0489) are up to date; 0471 itself stays as released; the wrapper renames once and keeps the 0469 body', () => {
  execFileSync(process.execPath, [new URL('../scripts/build-trial-manual.mjs', import.meta.url).pathname, '--check'], { stdio: 'pipe' });
  assert.equal((SQL.match(/_r471_trial_put\('t-/g) || []).length, 14);
  assert.ok(SQL.includes("rename to _r467_visible__pre0471") && SQL.includes("rename to _r467_hq_state__pre0471"));
  assert.ok(/if to_regprocedure\('public\._r467_visible__pre0471\(text,uuid,text,boolean\)'\) is null then/.test(SQL));
  assert.ok(SQL.includes("check (edition in ('r284', 'v6', 'v6t'))") && SQL.includes("check (audience in ('both', 'trial', 'none'))"));
  assert.ok(!/\bdelete from\b|\bdrop table\b|\btruncate\b/i.test(SQL));
});

// ---------------------------------------------------------------- 4 the page
t('4a manual.js: the edition name and the trial note', () => {
  let api = null;
  const sb = { window: {}, document: { addEventListener() {}, querySelector() { return null; }, getElementById() { return null; } }, navigator: {}, console, setTimeout, clearTimeout };
  sb.window.__helmManualTest = (x) => { api = x; };
  sb.window.document = sb.document; sb.self = sb.window;
  try { vm.runInNewContext(MJS, sb); } catch (e) { /* the page needs a DOM - only the test hook matters */ }
  if (api && api.editionName) {
    assert.equal(api.editionName({ trial: true }), 'Free-trial manual');
    assert.equal(api.editionName({ trial: false }), 'Helm user manual');
    assert.ok(/free trial/.test(api.TRIAL_NOTE) && /chooses a plan/.test(api.TRIAL_NOTE));
  } else {
    assert.ok(MJS.includes('function editionName(st) { return st && st.trial ? "Free-trial manual" : "Helm user manual"; }'));
  }
  assert.ok(MJS.includes('brand.textContent = editionName(st)') && MJS.includes('tn.textContent = TRIAL_NOTE'));
});

console.log(process.exitCode ? 'R292-TRIAL-MANUAL: FAILED' : 'R292-TRIAL-MANUAL: ALL PASS (' + n + ')');
