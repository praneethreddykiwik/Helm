// r284-manual.test.mjs - R284 (0467): the per-role user manual + protections, OFF until HQ turns it on.
// Static + pure-function checks (no network, no DB); the database side: tests/db/r284-manual-0467.sql (45 checks, local cluster).
//  1 role filtering: who reads which chapter under the DEFAULT access matrix (the studio can change it - the server decides live)
//  2 watermark: baked into the server HTML (0467) + the repeated overlay (manual.js) that comes back when removed
//  3 print = one blank page with one line; no download button; no-store; one chapter at a time; copy note; no key blocking
//  4 switch off = hidden: config "hq", every entry point asks the server; /manual says "coming soon"
//  5 SQL + APPLY paste rules (ASCII, no stray quotes in comments, 8 check rows), generator up to date, HQ card + tour, wiring
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const G = await import(new URL('../scripts/build-role-manual.mjs', import.meta.url));
const SQL = rd('supabase/migrations/0467_r284_role_manual.sql'), AP = rd('supabase/APPLY-0467.sql');
const MJS = rd('public/manual.js'), MHTML = rd('public/manual.html'), MCSS = rd('public/manual.css');
const HQJ = rd('public/hq.js'), HQH = rd('public/hq.html'), PT = rd('public/page-tours.js'), API = rd('public/store-api.js');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
// one SQL function body: from "function public.<name>(" to the end of its $$ ... $$ body
function sqlFn(name) {
  const i = SQL.indexOf('function public.' + name + '(');
  assert.ok(i >= 0, 'sql function ' + name + ' not found');
  const a = SQL.indexOf('$$', i), b = SQL.indexOf('$$', a + 2);
  return SQL.slice(i, b + 2);
}
const CH = G.collect();
// the default Roles & access matrix (_a49_default_matrix: areas each role can VIEW; a studio may change it)
const DEF = {
  manager: 'calendar,closure,codes,command,controls,crm,design,discovery,finance,inventory,issues,layouts,leads,logistics,media,nurture,plan,proposal,quotes,ready,resources,runsheet,settlement,staff,templates,vendors',
  planner: 'calendar,closure,codes,command,crm,design,discovery,finance,inventory,issues,layouts,leads,logistics,media,nurture,plan,proposal,quotes,ready,resources,runsheet,settlement,staff,templates,vendors',
  sales: 'crm,leads',
  supervisor: 'calendar,command,inventory,issues,layouts,logistics,media,plan,quotes,ready,resources,runsheet,staff,vendors',
  quality: 'calendar,command,inventory,issues,layouts,logistics,media,plan,quotes,ready,resources,runsheet,staff,templates,vendors',
  operations: 'calendar,command,inventory,issues,layouts,logistics,media,plan,quotes,resources,runsheet,staff,templates,vendors',
  crew: '',
};
const view = (r) => (DEF[r] || '').split(',').filter(Boolean);

// ---------------------------------------------------------------- 1 role filtering
t('1a 13 short chapters, generic: every chapter points at "Tour this page" or is a basic one; no screenshots', () => {
  assert.equal(CH.length, 13);
  assert.deepEqual(CH.map((c) => c.key), ['start', 'daily', 'where', 'leads', 'quotes', 'planning', 'resources', 'eventday', 'money', 'crew', 'settings', 'admin', 'faq']);
  for (const c of CH) { assert.ok(c.html.length < 4000, c.key + ' stays short'); assert.doesNotMatch(c.html, /<img|data-shot/); }
  assert.ok(CH.filter((c) => /Tour this page/.test(c.html)).length >= 9);
});
t('1b role -> chapters (default matrix): admin all; sales no money / settings / admin / crew; crew only basics + crew', () => {
  const k = (r, trial) => G.chaptersFor(CH, r, view(r), trial).join(',');
  assert.equal(k('admin'), CH.map((c) => c.key).join(','));
  assert.equal(k('manager'), 'start,daily,where,leads,quotes,planning,resources,eventday,money,settings,faq');
  assert.equal(k('planner'), 'start,daily,where,leads,quotes,planning,resources,eventday,money,faq');
  assert.equal(k('sales'), 'start,daily,where,leads,faq');
  assert.equal(k('supervisor'), 'start,daily,where,quotes,planning,resources,eventday,crew,faq');
  assert.equal(k('quality'), 'start,daily,where,quotes,planning,resources,eventday,faq');
  assert.equal(k('operations'), 'start,daily,where,quotes,planning,resources,eventday,faq');
  assert.equal(k('crew'), 'start,daily,where,crew,faq');
  assert.equal(k('worker'), 'start,daily,where,crew,faq', 'worker = crew');
  assert.equal(k('client'), '', 'no-access fallback role'); assert.equal(k(null), ''); assert.equal(k('designer'), '', 'unknown / retired role');
  for (const r of Object.keys(DEF)) assert.ok(!G.chaptersFor(CH, r, view(r)).includes('admin'), r + ': no admin chapter');
  for (const r of ['sales', 'crew', 'operations', 'quality', 'supervisor']) assert.ok(!G.chaptersFor(CH, r, view(r)).includes('money'), r + ': no money chapter');
});
t('1c free trial = the short manual (6 core chapters) for every role, the admin included', () => {
  assert.equal(G.chaptersFor(CH, 'admin', [], true).join(','), 'start,daily,where,leads,quotes,faq');
  assert.equal(G.chaptersFor(CH, 'sales', view('sales'), true).join(','), 'start,daily,where,leads,faq');
  assert.ok(!G.chaptersFor(CH, 'manager', view('manager'), true).some((k) => ['money', 'settings', 'admin', 'planning'].includes(k)));
});
t('1d the server mirrors the same rules (_r467_visible): admin all, team roles only (no-access fallback / unknown role: none), roles, admin_only, areas any-of, trial', () => {
  const v = sqlFn('_r467_visible');
  for (const s of ["not (v_role = any (array['admin', 'manager', 'planner', 'sales', 'supervisor', 'quality', 'operations', 'crew']::text[]))", 'if coalesce(p_trial, false) and not c.in_trial then return false', "if v_role = 'admin' then return true",
    'if c.admin_only then return false', 'not (v_role = any (c.roles))', 'ra.org_id = p_org and ra.role = v_role and ra.area = any (c.areas) and ra.can_view'])
    assert.ok(v.includes(s), s);
  assert.match(SQL, /case when p_role = 'worker' then 'crew' else p_role end/);
});

// ---------------------------------------------------------------- 2 watermark
t('2a server: the watermark (escaped name | studio | studio time | ref = log row) is baked between the blocks, aria-hidden', () => {
  const f = sqlFn('manual_chapter');
  assert.match(f, /v_label := public\._r467_esc\(left\(v_name, 60\)\) \|\| ' \| ' \|\| public\._r467_esc\(left\(coalesce\(v_studio, repeat\('x', 0\)\), 60\)\)/);
  assert.match(f, /' \| ref ' \|\| left\(v_id::text, 8\)/);
  assert.match(f, /v_mark := '<span class="mwm" aria-hidden="true">' \|\| v_label \|\| '<\/span>'/);
  assert.match(f, /regexp_replace\(c\.body_html, '\(<\/\(p\|ul\|ol\|table\|h3\|h4\)>\)', '\\1' \|\| v_mark, 'gi'\)/);
  assert.match(f, /'<div class="mw-body" data-wm="' \|\| v_label \|\| '">' \|\| v_mark/);
  assert.match(sqlFn('_r467_esc'), /'&', '&amp;'\), '<', '&lt;'\), '>', '&gt;'\), '"', '&quot;'\),\s+chr\(39\), '&#39;'\), chr\(92\), '&#92;'\)/);
});
t('2b client: the overlay label (vm) + 60 copies, aria-hidden, clicks pass through; repainted when removed / hidden / restyled', () => {
  let H = null;
  const ctx = { window: { __helmManualTest: (h) => { H = h; } }, document: { readyState: 'complete' } };
  vm.runInNewContext(MJS, ctx);
  assert.ok(H, 'test hook');
  assert.equal(H.wmLabel({ name: ' Asha  K ', studio: 'Studio A', at: '10 Dec 2026 14:05', ref: '3f2a9c1b' }), 'Asha K  ·  Studio A  ·  10 Dec 2026 14:05  ·  ref 3f2a9c1b');
  assert.equal(H.wmLabel({ name: 'x'.repeat(90) }).length, 60);
  assert.equal(H.wmLabel(null), '');
  assert.match(MJS, /var WM_COPIES = 60;/);
  assert.match(fnSrc(MJS, 'watchWatermark'), /new MutationObserver[\s\S]*if \(!layer \|\| layer\.hidden \|\| layer\.hasAttribute\("style"\) \|\| layer\.className !== "mwm-layer" \|\| layer\.childNodes\.length !== WM_COPIES\) paintWatermark\(\);/);
  assert.match(fnSrc(MJS, 'watchWatermark'), /attributeFilter: \["style", "class", "hidden"\]/);
  assert.match(MHTML, /<div id="mWm" class="mwm-layer" aria-hidden="true"><\/div>/);
  assert.match(MCSS, /\.mwm-layer\{position:absolute;inset:0;z-index:2;pointer-events:none;/);
  assert.match(MCSS, /\.mdoc \.mwm\{display:block;[^}]*user-select:none/);
});

// ---------------------------------------------------------------- 3 no print / download, one chapter, copy, accessibility
t('3a print: everything but one line is hidden - "Printing the manual is turned off."', () => {
  assert.match(MHTML, /<div id="mPrintOff" class="mprintoff" aria-hidden="true">Printing the manual is turned off\.<\/div>/);
  const pr = MCSS.slice(MCSS.indexOf('@media print'));
  // R289: the OLD / full manual (body.mold, the fallback while this one is off) is blocked from printing too
  assert.match(pr, /\n  body>\*:not\(\.mprintoff\)\{display:none!important\}/);
  assert.match(pr, /body \.mprintoff\{display:block!important/);
  assert.match(MCSS, /^\.mprintoff\{display:none\}$/m, 'hidden on screen');
});
t('3b no download: no download / print button or link, no blob / file URL, no bucket, no public URL', () => {
  for (const s of [MHTML, MJS]) { assert.doesNotMatch(s, /download|window\.print|createObjectURL|helm-manual|getPublicUrl|\.pdf/i); }
  assert.doesNotMatch(MHTML, /<button[^>]*>[^<]*(Download|Print)/i);
});
t('3c no-store: the page (vercel.json + _headers) and every chapter answer (PostgREST response.headers)', () => {
  const v = JSON.parse(rd('vercel.json')); const h = {};
  for (const r of v.headers) if (!r.has && new RegExp('^' + r.source + '$').test('/manual')) for (const x of r.headers) h[x.key.toLowerCase()] = x.value;
  assert.match(h['cache-control'] || '', /no-store/);
  assert.match(rd('public/_headers'), /^\/manual\n  X-Robots-Tag: noindex, nofollow, noarchive\n  ! Cache-Control\n  Cache-Control: no-store/m);
  assert.match(sqlFn('manual_chapter'), /set_config\('response\.headers', '\[\{"Cache-Control":"no-store, no-cache, max-age=0, private"\},\{"Pragma":"no-cache"\}\]', true\)/);
});
t('3d chapters are loaded on open, one at a time (no "load everything" call); the previous one is cleared', () => {
  // R289 (0469): the chapter call also sends this browser's device id (header) - still one chapter per call
  assert.match(API, /let q = supa\.rpc\("manual_chapter", \{ p_key: String\(key \|\| ""\)\.slice\(0, 40\) \}\);/);
  const o = fnSrc(MJS, 'openChapter');
  assert.match(o, /r = await BPStore\.manual\.chapter\(key\)/);
  assert.ok(o.indexOf('clear(host)') < o.indexOf('host.appendChild(document.importNode'), 'old chapter removed first');
  assert.equal((MJS.match(/manual\.chapter\(/g) || []).length, 1);
  assert.doesNotMatch(sqlFn('manual_status'), /body_html/, 'the contents list carries no chapter text');
});
t('3e copy deterrence keeps accessibility: copy -> a note, no key / right-click blocking, watermark aria-hidden, focus moves to the title', () => {
  assert.match(fnSrc(MJS, 'onCopy'), /e\.clipboardData\.setData\("text\/plain", "Copying from the Helm user manual is turned off\."\); e\.preventDefault\(\);/);
  // R289: key handlers only WATCH for screenshot shortcuts (never preventDefault on a key); no right-click / selectstart blocking
  assert.doesNotMatch(MJS, /contextmenu|selectstart/);
  assert.doesNotMatch(fnSrc(MJS, 'onShotKey'), /preventDefault/);
  assert.match(MJS, /h\.tabIndex = -1/); assert.match(MJS, /if \(focus\) \{ var h = \$\("#mTitle"\); if \(h\) h\.focus\(\); \}/);
  assert.match(MHTML, /<a class="mskip" href="#mMain">Skip to the chapter<\/a>/);
  assert.match(MHTML, /<nav id="mNav" class="mnav" aria-label="Manual chapters">/);
  assert.match(fnSrc(MJS, 'buildToc'), /b\.type = "button"/);
  assert.match(fnSrc(MJS, 'setCurrent'), /setAttribute\("aria-current", "true"\)/);
  assert.match(MHTML, /<p id="mMsg" class="mmsg" role="status" aria-live="polite"><\/p>/);
});
t('3f rate limit + hidden chapter: plain words on the page, never an error page', () => {
  const o = fnSrc(MJS, 'openChapter');
  assert.match(o, /r\.reason === "rate_limited"\s+\? "Slow down a little: "/);
  assert.match(SQL, /'reason', 'rate_limited', 'retry_after', v_wait/);
  assert.match(SQL, /'reason', 'not_for_you'/);
});

// ---------------------------------------------------------------- 4 switch off = hidden
t('4a config "hq": links shown (R287: the old manual while off) (vm); /manual = the old manual while off', () => {
  const ctx = { window: {}, location: { hostname: 'helm.events' } };
  vm.runInNewContext(rd('public/config.js'), ctx);
  assert.equal(ctx.window.HELM_FEATURES.manual, 'hq');
  assert.equal(ctx.window.helmManualFor('admin'), true);
  ctx.window.__helmManualOn = false; assert.equal(ctx.window.helmManualFor('sales'), true);
  assert.match(fnSrc(MJS, 'boot'), /if \(!st \|\| !st\.enabled\) \{ await oldManual\(\); return; \}/);
});
t('4b BPStore.manual.on(): "hq" asks manual_status once per 5 minutes; any error = off; sets window.__helmManualOn', () => {
  const on = API.slice(API.indexOf('      async on() {'), API.indexOf('    },', API.indexOf('      async on() {')));
  assert.match(on, /if \(f !== "hq"\) return f === true;/);
  assert.match(on, /Date\.now\(\) - manualOnCache\.at < 300000/);
  assert.match(on, /catch \(e\) \{ manualOnCache = \{ on: false, at: Date\.now\(\) \}; if \(typeof window !== "undefined"\) window\.__helmManualOn = false; return false; \}/);
  assert.match(API, /window\.__helmManualOn = manualOnCache\.on;/);
  // R287: the profile menu no longer asks (the link shows for "hq" - the new or the old manual)
  assert.doesNotMatch(rd('public/auth-ui.js'), /st\.manual\.on\(\)/);
});
t('4c the server: switch OFF by default, preview studios only, then everyone; manual_chapter refuses while off', () => {
  assert.match(SQL, /enabled\s+boolean\s+not null default false,/);
  assert.match(SQL, /insert into public\.helm_manual_settings\(id\) values \(true\) on conflict \(id\) do nothing;/);
  assert.match(sqlFn('_r467_on'), /s\.enabled or \(p_org is not null and p_org = any \(s\.preview_orgs\)\)/);
  assert.match(sqlFn('manual_chapter'), /if not public\._r467_on\(v_org\) then\s+raise exception 'The manual is not available yet' using errcode = 'P0001', hint = 'manual_off'; end if;/);
  assert.doesNotMatch(SQL, /update public\.helm_manual_settings[^;]*enabled = true/i, 'never switched on by SQL');
});

// ---------------------------------------------------------------- 5 SQL, APPLY, generator, HQ, wiring
const comments = (s) => s.split('\n').filter((l) => /^\s*--/.test(l));
t('5a SQL 0467: ASCII, preflight STOPs, additive (no drop table / delete / truncate / column drop), no doubled quotes, clean comments', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII');
  assert.match(SQL, /raise exception 'STOP 0467:/);
  assert.doesNotMatch(SQL, /\bdrop\s+table\b|\bdelete\s+from\b|\btruncate\b|\bdrop\s+column\b|\bdrop\s+function\b/i);
  assert.deepEqual(SQL.match(/drop (policy|trigger) if exists \w+/g), ['drop policy if exists manual_reads_admin_read']);
  assert.equal(SQL.replace(/set search_path = ''/g, '').indexOf("''"), -1, "no '' outside set search_path = ''");
  for (const l of comments(SQL)) assert.doesNotMatch(l, /['";]/, 'comment: ' + l);
  assert.match(SQL, /on conflict \(key\) do update[\s\S]*?where public\.manual_chapters\.rev < excluded\.rev;/, 'only a higher revision replaces a chapter');
});
t('5b APPLY-0467: header, one transaction + timeouts, the migration verbatim, 8 (item, ok) checks, commit; paste-safe', () => {
  assert.match(AP, /^-- APPLY-0467 /);
  assert.ok(/^[\x00-\x7f]*$/.test(AP), 'ASCII');
  assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.ok(AP.includes(SQL.replace(/\n+$/, '\n')), 'migration verbatim');
  assert.equal((AP.match(/^  \('0\d /gm) || []).length, 8);
  assert.match(AP, /\) c\(item, ok\);\ncommit;\n$/);
  assert.doesNotMatch(AP, /create temp|\\[a-z]+ /i);
  assert.equal(AP.replace(/set search_path = ''/g, '').indexOf("''"), -1);
  for (const l of comments(AP)) assert.doesNotMatch(l, /['";]/, 'comment: ' + l);
});
t('5c generator: 0467 + APPLY-0467 up to date (--check); chapters ASCII, no script, text in $$ quotes', () => {
  execFileSync(process.execPath, [new URL('../scripts/build-role-manual.mjs', import.meta.url).pathname, '--check'], { stdio: 'pipe' });
  for (const c of CH) { assert.ok(/^[\x00-\x7f]*$/.test(c.html)); assert.doesNotMatch(c.html, /<script|\son\w+=|'|\$\$/); }
  assert.throws(() => G.parseChapter('x.md', '---\nkey: Bad Key\n---\n# T\nx'), /bad key/);
  assert.throws(() => G.parseChapter('x.md', '---\nkey: ok\nroles: client\n---\n# T\nx'), /unknown role/);
  assert.match(rd('package.json'), /node scripts\/build-role-manual\.mjs --check/);
});
t('5d HQ: Settings > User manual card (settings.read; save = settings.write), switch + preview + flags + recent; pure helpers', () => {
  assert.match(HQH, /<section class="card" id="manCard" aria-labelledby="manH" data-perm="settings\.read">/);
  assert.match(HQH, /<button class="btn" id="btnManSave" type="button" data-perm="settings\.write">Save manual settings<\/button>/);
  for (const id of ['manOn', 'manPreview', 'manState', 'tManFlags', 'tManRecent']) assert.match(HQH, new RegExp('id="' + id + '"'));
  const ctx = {}; vm.runInNewContext(fnSrc(HQJ, 'manualSlugs') + '\nglobalThis.f = manualSlugs;', ctx);
  assert.deepEqual(Array.from(ctx.f(' Sparkv-Final, demo  demo\nabc ')), ['sparkv-final', 'demo', 'abc']);
  assert.deepEqual(Array.from(ctx.f('')), []);
  assert.throws(() => ctx.f('bad/slug'), /letters, numbers/);
  assert.throws(() => ctx.f(Array.from({ length: 21 }, (_, i) => 's' + i).join(',')), /At most 20/);
  const c2 = { int: (v) => String(v) }; vm.runInNewContext(fnSrc(HQJ, 'manualFlagText') + '\nglobalThis.f = manualFlagText;', c2);
  assert.equal(c2.f({ kind: 'burst', detail: { chapters: 7, seconds: 20 } }), 'Opened 7 chapters within 20 seconds');
  assert.match(c2.f({ kind: 'limit', detail: { opens: 30, minutes: 10 } }), /^Reached the limit \(30 openings in 10 min\)/);
  assert.match(fnSrc(HQJ, 'saveManual'), /window\.confirm\("Show the user manual to EVERY studio now\?/);
  assert.match(HQJ, /if \(t === "settings" && can\("settings\.read"\)\) loadManual\(\)\.catch\(manualErr\);/);
  assert.match(sqlFn('hq_manual_set'), /perform public\._hq27_require\('settings\.write', true\);/);
  assert.match(sqlFn('hq_manual_admin'), /perform public\._hq27_require\('settings\.read', false\);/);
});
t('5e page tours + wiring: HQ Settings step; MANIFEST once; run-all runs the suite + APPLY twice; release list', () => {
  assert.match(PT, /\{ sel: "#navgBiz", side: "right", title: "Helm HQ", desc: "[^"]*Settings > User manual turns the studio manual on \(off by default\)[^"]*" \}/);
  const man = rd('supabase/migrations/MANIFEST');
  assert.equal((man.match(/^forward\s+supabase\/migrations\/0467_r284_role_manual\.sql$/gm) || []).length, 1);
  const run = rd('scripts/db-test/run-all.sh');
  assert.match(run, /run "r284-manual-0467" "R284-MANUAL-0467: ALL PASS \\\(45\/45\\\)" psql -q -f tests\/db\/r284-manual-0467\.sql/);
  assert.match(run, /run "r284-apply-0467" "APPLY-0467: ALL OK"/);
  assert.match(rd('test/release-1020.test.mjs'), /'0459', ('046[0-6]', )*'0467'[,\]]/);   // R284 combined release: 0460-0466 / 0468 sit around it
});
console.log(`\nr284-manual: ${n} passed`);
