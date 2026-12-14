// r291-hq-manual-log.test.mjs - R291 (0470): HQ sees the full user-manual reading log (filters, pages, CSV).
// Static + pure-function checks (no network, no DB); the database side: tests/db/r291-hq-manual-reads-0470.sql (23 checks).
//  1 SQL: hq_manual_reads checks HQ settings.read, clamps, no wildcards, masked e-mail, audit row, grants, marker; APPLY paste rules
//  2 HQ page: filter bar, count line, Load more, CSV button; CSV = quoted cells + formula guard; result words; fallback before 0470
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0470_r291_hq_manual_reads.sql'), AP = rd('supabase/APPLY-0470.sql');
const HQJ = rd('public/hq.js'), HQH = rd('public/hq.html'), PT = rd('public/page-tours.js');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
const pure = (names, extra = {}) => { const ctx = { ...extra }; vm.runInNewContext(names.map((x) => fnSrc(HQJ, x)).join('\n') + '\nglobalThis.F = {' + names.join(',') + '};', ctx); return ctx.F; };

t('1a SQL: HQ settings.read first, security definer, empty search path, marker', () => {
  assert.match(SQL, /create or replace function public\.hq_manual_reads\(p_limit integer default 100, p_offset integer default 0, p_studio text default null,\s+p_person text default null, p_outcome text default null, p_days integer default 30\)/);
  assert.match(SQL, /returns jsonb language plpgsql volatile security definer set search_path = '' as \$\$/);
  const body = SQL.slice(SQL.indexOf('begin\n  perform public._hq27_require'));
  assert.match(body, /^begin\n  perform public\._hq27_require\('settings\.read', false\);/);
  assert.match(SQL, /'marker', 'r291-0470'/);
});
t('1b SQL: clamps (1-500 rows, offset 0-100000, 1-366 days), unknown result refused, substring match without LIKE wildcards', () => {
  assert.match(SQL, /least\(greatest\(coalesce\(p_limit, 100\), 1\), 500\)/);
  assert.match(SQL, /least\(greatest\(coalesce\(p_offset, 0\), 0\), 100000\)/);
  assert.match(SQL, /least\(greatest\(coalesce\(p_days, 30\), 1\), 366\)/);
  assert.match(SQL, /v_outcome not in \('ok', 'limited', 'hidden'\)/);
  assert.doesNotMatch(SQL, /\bi?like\b/i);
  assert.match(SQL, /position\(v_studio in lower/);
});
t('1c SQL: masked e-mail only, no chapter text, one hq.view audit row, read only', () => {
  assert.match(SQL, /'email', public\._r57_mask_email\(z\.email\)/);
  assert.doesNotMatch(SQL, /body_html/);
  assert.match(SQL, /'hq\.view', 'hq_manual', 'reads'/);
  assert.doesNotMatch(SQL, /\b(update|delete from|drop|truncate|alter table)\b/i);
  assert.equal((SQL.match(/insert into/gi) || []).length, 2);   // the audit row + the schema marker
});
t('1d SQL: execute for signed-in people only (revoked from public / anon)', () => {
  assert.match(SQL, /revoke all on function public\.hq_manual_reads\(integer,integer,text,text,text,integer\) from public/);
  assert.match(SQL, /revoke all on function public\.hq_manual_reads\(integer,integer,text,text,text,integer\) from %I/);
  assert.match(SQL, /grant execute on function public\.hq_manual_reads\(integer,integer,text,text,text,integer\) to authenticated/);
  assert.doesNotMatch(SQL, /to anon/);
});
t('1e APPLY-0470 = the migration in one transaction + 5 read-only checks; paste rules (ASCII, no quotes or semicolons in comments)', () => {
  assert.ok(AP.includes(SQL), 'APPLY-0470 holds the whole migration');
  assert.match(AP, /^-- APPLY-0470 /);
  assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';/);
  assert.match(AP, /\ncommit;\n$/);
  assert.equal((AP.match(/^  \('0\d /gm) || []).length, 5);
  for (const [name, s] of [['migration', SQL], ['APPLY', AP]]) {
    assert.ok(/^[\x00-\x7F]*$/.test(s), name + ' is ASCII only');
    for (const line of s.split('\n')) {
      const c = line.indexOf('--');
      if (c >= 0 && !/'[^']*--/.test(line.slice(0, c + 2))) assert.doesNotMatch(line.slice(c), /['";]/, name + ' comment: ' + line);
    }
  }
});
t('1f MANIFEST + DB runner know 0470', () => {
  assert.match(MAN, /\nforward  supabase\/migrations\/0470_r291_hq_manual_reads\.sql\n/);
  assert.match(RUN, /run "r291-hq-manual-reads-0470" "R291-HQ-MANUAL-READS-0470: ALL PASS \\\(23\/23\\\)"/);
  assert.match(RUN, /APPLY-0470\.sql/);
});

t('2a HQ card: filter bar, count line, Load more, CSV - inside the settings.read card', () => {
  const card = HQH.slice(HQH.indexOf('id="manCard"'), HQH.indexOf('</section>', HQH.indexOf('id="manCard"')));
  for (const id of ['manLogStudio', 'manLogPerson', 'manLogResult', 'manLogDays', 'btnManLog', 'btnManLogCsv', 'manLogCount', 'tManRecent', 'btnManLogMore'])
    assert.match(card, new RegExp('id="' + id + '"'), id);
  assert.match(card, /<option value="ok">Opened<\/option><option value="limited">Paused \(too fast\)<\/option><option value="hidden">Not for their role<\/option>/);
  assert.match(card, /<option value="30" selected>Last 30 days<\/option>/);
  assert.doesNotMatch(card, /\sstyle=|\son[a-z]+=/i);
});
t('2b result words', () => {
  const F = pure(['manualResultText']);
  assert.equal(F.manualResultText({ outcome: 'ok' }), 'Opened');
  assert.equal(F.manualResultText({ outcome: 'ok', trial: true }), 'Opened (trial)');
  assert.equal(F.manualResultText({ outcome: 'limited' }), 'Paused (too fast)');
  assert.equal(F.manualResultText({ outcome: 'hidden' }), 'Not for their role');
});
t('2c CSV: header, quoted cells, formula guard (= + - @), quotes doubled, India time column', () => {
  const F = pure(['csvCell', 'manualResultText', 'manualLogCsv']);
  const csv = F.manualLogCsv([
    { at: '2026-12-14T10:00:00Z', studio: '=HYPERLINK("x")', slug: 'a', person: '+Asha', email: '@a***@a.test', role: '-admin', chapter: 'leads', title: 'Say "hi"', outcome: 'ok', trial: true },
  ], (v) => 'IST ' + v);
  const lines = csv.split('\r\n');
  assert.equal(lines.length, 2);
  assert.equal(lines[0], '"when_india_time","at_utc","studio","studio_link","person","email_masked","role","chapter","chapter_title","result","trial"');
  assert.equal(lines[1], '"IST 2026-12-14T10:00:00Z","2026-12-14T10:00:00Z","\'=HYPERLINK(""x"")","a","\'+Asha","\'@a***@a.test","\'-admin","leads","Say ""hi""","Opened (trial)","yes"');
  assert.equal(F.manualLogCsv([]).split('\r\n').length, 1);
});
t('2d before APPLY-0470: the 50 latest, filtered on the page; the RPC missing switches to that (never an error box)', () => {
  const F = pure(['manualLogLocal']);
  const now = new Date().toISOString(), old = new Date(Date.now() - 40 * 86400000).toISOString();
  const rows = [{ at: now, studio: 'Studio Alpha', slug: 'alpha', person: 'Asha', outcome: 'ok' }, { at: now, studio: 'Beta', slug: 'b', person: 'Bala', outcome: 'limited' },
    { at: old, studio: 'Studio Alpha', slug: 'alpha', person: 'Asha', outcome: 'ok' }];
  assert.equal(F.manualLogLocal(rows, { p_studio: 'ALPHA', p_person: null, p_outcome: null, p_days: 30 }).length, 1);
  assert.equal(F.manualLogLocal(rows, { p_studio: null, p_person: 'bal', p_outcome: null, p_days: 90 }).length, 1);
  assert.equal(F.manualLogLocal(rows, { p_studio: null, p_person: null, p_outcome: 'ok', p_days: 90 }).length, 2);
  const L = fnSrc(HQJ, 'loadManualLog');
  assert.match(L, /call\("hq_manual_reads", \{ p_limit: 100, p_offset: off, p_studio: f\.p_studio, p_person: f\.p_person, p_outcome: f\.p_outcome, p_days: f\.p_days \}\)/);
  assert.match(L, /\/hq_manual_reads\|PGRST202\|does not exist\|schema cache\|not find the function\/i/);
  assert.match(L, /if \(manLog\.ask !== ask\) return;/);
  assert.match(fnSrc(HQJ, 'loadManual'), /paintManual\(await call\("hq_manual_admin"\)\); await loadManualLog\(false\);/);
});
t('2e paging: Load more only while more rows exist; CSV of the rows shown with a UTF-8 BOM', () => {
  const P = fnSrc(HQJ, 'paintManualLog');
  assert.match(P, /\$\("#btnManLogMore"\)\.hidden = !\(manLog\.live && manLog\.rows\.length < manLog\.total\);/);
  assert.match(P, /"Showing " \+ int\(manLog\.rows\.length\) \+ " of " \+ int\(manLog\.total\)/);
  assert.match(fnSrc(HQJ, 'downloadManualLog'), /new Blob\(\["\\uFEFF" \+ csv\], \{ type: "text\/csv;charset=utf-8" \}\)/);
  assert.match(HQJ, /on\("#btnManLogMore", "click", function \(\) \{ busy\(\$\("#btnManLogMore"\), function \(\) \{ return loadManualLog\(true\); \}\); \}\);/);
  assert.match(HQJ, /on\("#btnManLogCsv", "click", downloadManualLog\);/);
});
t('2f shared-login flags (0469) still in plain words; the HQ tour mentions the reading log', () => {
  const F = pure(['manualFlagText'], { int: (v) => String(v) });
  assert.equal(F.manualFlagText({ kind: 'shared_login', detail: { devices: 3, networks: 1, minutes: 60 } }), 'Possible shared login: 3 devices / 1 networks within 60 min');
  assert.match(PT, /Settings > User manual turns the studio manual on \(off by default\) and lists every opening: filter, load more, CSV\./);
});

// ---- R291 (owner 14 Dec): organised, responsive HQ ------------------------------------------------------------------------
const CSS = rd('public/hq-responsive.css');
t('3a quiet queues: nothing waiting / failed / sent, no error, green = quiet; order kept; anything else always shows', () => {
  const F = pure(['opsQueueNote', 'opsSplitQueues'], { num: (v) => { const n = Number(v); return isFinite(n) ? n : 0; }, int: (v) => String(v), ago2: () => '1 h ago' });
  const q = [{ name: 'a', waiting: 0, failed_24h: 0, sent_24h: 0, level: 'green' }, { name: 'b', waiting: 0, failed_24h: 0, sent_24h: 5, level: 'green' },
    { name: 'c', waiting: 2, failed_24h: 0, sent_24h: 0, level: 'amber', oldest_waiting: 'x' }, { name: 'd', waiting: 0, failed_24h: 1, sent_24h: 0, level: 'green' },
    { name: 'e', error: true }, { name: 'f' }, { name: 'g', waiting: 0, failed_24h: 0, sent_24h: 0, level: 'red' }];
  const r = F.opsSplitQueues(q);
  assert.equal(JSON.stringify(r.busy.map((x) => x.name)), JSON.stringify(['b', 'c', 'd', 'e', 'g']));
  assert.equal(JSON.stringify(r.quiet.map((x) => x.name)), JSON.stringify(['a', 'f']));
  assert.equal(JSON.stringify(F.opsSplitQueues(null)), '{"busy":[],"quiet":[]}');
});
t('3b health summary line in plain words', () => {
  const F = pure(['opsHealthSummary'], { plural: (n, a, b) => n + ' ' + (n === 1 ? a : b) });
  assert.equal(F.opsHealthSummary(5, 1, 5, 15), '1 check needs a look · 5 queues with activity · 15 quiet queues');
  assert.equal(F.opsHealthSummary(5, 0, 1, 0), 'All 5 checks fine · 1 queue with activity · 0 quiet queues');
});
t('3c System health: only problems shown, fine checks + quiet queues folded behind real buttons (aria-expanded / aria-controls); tiles grid', () => {
  const R = fnSrc(HQJ, 'renderOpsHealth');
  assert.match(R, /if \(probs\.length\) box\.appendChild/);
  assert.match(R, /foldBox\("check", "checks that are fine"/);
  assert.match(R, /foldBox\("queue", "quiet queue", "quiet queues"/);
  const B = fnSrc(HQJ, 'foldBox');
  assert.match(B, /"aria-expanded": "false", "aria-controls": id/);
  assert.match(B, /tg\.setAttribute\("aria-expanded", open \? "true" : "false"\)/);
  assert.match(CSS, /#health \.qgrid\{display:grid;grid-template-columns:repeat\(auto-fill,minmax\(300px,1fr\)\)/);
});
t('3d Overview order: KPIs, Today, System health (full width), charts, plan mix / funnel, most active / by status, two-step, Switches last', () => {
  const ov = HQH.slice(HQH.indexOf('<section id="pane-overview">'), HQH.indexOf('<section id="pane-studios"'));
  const order = ['id="kpis"', 'id="hAtt"', 'id="hHealth"', 'id="hcSign"', 'id="hcMrr"', 'id="hcMix"', 'id="hcFun"', 'id="hTop"', 'Studios by plan status', 'Two-step verification (all users)', 'id="hMfaR"', 'id="hSwitches"'];
  let last = -1; for (const k of order) { const i = ov.indexOf(k); assert.ok(i > last, k + ' in order'); last = i; }
  assert.match(ov, /<div class="ovstack">\s*<section class="card" aria-labelledby="hAtt">/);
  assert.match(CSS, /\.ovstack\{display:grid;grid-template-columns:minmax\(0,1fr\)/);
  assert.match(HQJ, /"Nothing needs attention today"/);
});
t('3e Settings: jump list + group headings (no URL hash), ids and data-perm kept; manual 7-day tiles', () => {
  const st = HQH.slice(HQH.indexOf('<section id="pane-settings"'), HQH.indexOf('<section id="pane-privacy"'));
  assert.match(st, /<nav class="jump" aria-label="Settings sections">/);
  for (const g of ['sgMail', 'sgManual', 'sgBill']) { assert.match(st, new RegExp('data-jump="' + g + '"')); assert.match(st, new RegExp('<h2 class="grp" id="' + g + '"')); }
  assert.match(st, /<h2 class="grp" id="sgManual" data-perm="settings\.read">/);
  assert.match(st, /<h2 class="grp" id="sgBill" data-perm="billing\.write">/);
  assert.doesNotMatch(st, /href="#sg/);
  assert.match(HQJ, /t\.scrollIntoView\(\{ behavior: "smooth", block: "start" \}\)/);
  assert.match(st, /<div class="kpis mtiles" id="manTiles"/);
  assert.match(fnSrc(HQJ, 'paintManual'), /\[\["Openings", w\.opens\], \["People", w\.people\], \["Studios", w\.studios\], \["Paused \(too fast\)", w\.limited\]\]/);
});
t('3f responsive: kpis 4 -> 2 -> 1, phone tables scroll inside their card, header actions on one line, nothing under 13px added', () => {
  assert.match(CSS, /@media \(max-width:479px\)\{\s*\.kpis\{grid-template-columns:minmax\(0,1fr\)\}/);
  assert.match(CSS, /#vApp \.scroll:has\(>table\.rq\)\{overflow-x:auto/);
  assert.match(CSS, /\.tb-acts\{display:flex;align-items:center;gap:var\(--s2\);flex:none;flex-wrap:nowrap\}/);
  const r291 = CSS.slice(CSS.indexOf('R291'));
  for (const m of r291.matchAll(/font-size:(\d+(?:\.\d+)?)px/g)) assert.ok(Number(m[1]) >= 13, 'font-size ' + m[1]);
});

console.log('r291-hq-manual-log: ' + n + ' passed');
