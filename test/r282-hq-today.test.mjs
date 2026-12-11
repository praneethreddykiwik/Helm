// r282-hq-today.test.mjs - R282 (0462): the HQ bell names each new studio and asks about once a minute while HQ is on
// screen; Overview -> Today (new sign-ups, trials ending within 3 days, free-trial deletions due within 7 days); one search
// box (pages, studios by name / link / city / e-mail, people); the address follows the page (#billing, #signups, #studio=<id>).
// Static + pure-function checks; the database side: tests/db/r282-hq-today-0462.sql (28 checks on a local cluster).
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const SQL = rd('supabase/migrations/0462_r282_hq_today_and_find.sql'), AP = rd('supabase/APPLY-0462.sql');
const MAN = rd('supabase/migrations/MANIFEST'), RUN = rd('scripts/db-test/run-all.sh'), CHK = rd('supabase/CHECK-PROD-MIGRATIONS.sql');
const J = rd('public/hq.js'), H = rd('public/hq.html'), D = rd('public/hq-demo.js'), CSS = rd('public/hq-responsive.css'), PT = rd('public/page-tours.js');
const SUB = rd('tests/db/hq-subscriptions.sql');
const code = (x) => x.replace(/--[^\n]*/g, '');   // SQL without its comments
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
function varSrc(src, name) { const m = new RegExp('var ' + name + ' = [\\s\\S]*?;\\n').exec(src); assert.ok(m, 'var ' + name); return m[0]; }
const cx = vm.createContext({});
vm.runInContext([
  'function num(v) { var n = Number(v); return isFinite(n) ? n : 0; }',
  'function int(v) { return num(v).toLocaleString("en-IN"); }',
  'function plural(n, one, many) { return int(n) + " " + (num(n) === 1 ? one : many); }',
  varSrc(J, 'SIGN_KIND_WORD'), varSrc(J, 'FIND_WHY'),
  'var PAGES = ' + /var PAGES = (\[[\s\S]*?\]\]);/.exec(J)[1] + ';',
  ...['hqTitle', 'signToastText', 'daysWord', 'signNames', 'pageMatches', 'findLine', 'hashStudio'].map((f) => fnSrc(J, f)),
].join('\n'), cx);

t('SQL 0462: ASCII, STOPs before anything when 0459 (or the HQ gate) is missing, new functions only', () => {
  assert.ok(/^[\x00-\x7f]*$/.test(SQL), 'ASCII only');
  assert.match(SQL, /raise exception 'STOP 0462: 0459 \(HQ sign-up notices\) is not applied - paste APPLY-0459 first'/);
  assert.match(SQL, /raise exception 'STOP 0462: 0277 \/ 0332 \(_hq27_require\) is not applied'/);
  assert.doesNotMatch(code(SQL), /\bdrop\s|\bdelete\s+from\b|\btruncate\b|\balter\s+table\b|\bcreate\s+table\b|\bupdate\s+public\./i);
  assert.doesNotMatch(code(SQL).replace(/insert into public\.(audit_log|helm_schema_markers)/g, ''), /insert\s+into/i, 'the only inserts: the audit_log view row + the schema marker');
});
t('SQL 0462: every function definer + empty search_path; the three HQ calls check "See studios" first; grants revoke then grant', () => {
  const fns = SQL.match(/create or replace function public\.\w+\([^)]*\)\s*\nreturns[^\n]*/g) || [];
  assert.equal(fns.length, 4);
  for (const f of fns) assert.match(f, /security definer set search_path = ''/, f);
  for (const f of ['hq_signup_pulse', 'hq_today_panel', 'hq_find']) {
    const i = SQL.indexOf('function public.' + f + '('), b = SQL.slice(i, SQL.indexOf('end $$;', i));
    assert.match(b, /begin\n\s+perform public\._hq27_require\('studios\.read', false\);/, f + ' gate first');
  }
  assert.match(SQL, /execute 'revoke all on function ' \|\| f \|\| ' from public'/);
  assert.match(SQL, /foreach f in array array\['public\.hq_signup_pulse\(timestamp with time zone\)', 'public\.hq_today_panel\(\)', 'public\.hq_find\(text,integer\)'\] loop\n\s+execute 'grant execute on function ' \|\| f \|\| ' to authenticated';/);
  assert.doesNotMatch(SQL, /grant execute on function public\._r462_brief/);
});
t('SQL 0462: no e-mail / phone leaves the database (bell + Today: name and dates; search says WHY, not the address)', () => {
  const brief = SQL.slice(SQL.indexOf('function public._r462_brief('), SQL.indexOf('end $$;', SQL.indexOf('function public._r462_brief(')));
  assert.doesNotMatch(brief.slice(brief.indexOf('return jsonb_build_object')), /owner_email|phone|city|email/);
  const find = SQL.slice(SQL.indexOf('function public.hq_find('));
  const out = /jsonb_build_object\('org_id', m\.id[\s\S]*?\)\n/.exec(find)[0];
  assert.doesNotMatch(out, /email/, 'hq_find never returns an e-mail');
  assert.match(find, /when char_length\(v_q\) >= 3 and \(strpos\(lower\(coalesce\(cu\.email::text/, 'e-mail search needs 3+ characters');
  assert.match(find, /where not o\.is_sample_master/);
  assert.match(SQL, /v_since := greatest\(coalesce\(p_since, now\(\)\), now\(\) - interval '1 day'\)/, 'the bell looks back one day at most');
});
t('SQL 0462: doubled quotes only in the usual search_path; the APPLY file = the migration + begin / commit + 6 checks', () => {
  assert.equal((code(SQL).match(/''/g) || []).length, 4, 'four set search_path = \'\'');
  assert.equal((code(AP).match(/''/g) || []).length, 4);
  const body = SQL.slice(SQL.indexOf('-- ---- 0) preflight'));
  assert.ok(AP.includes(body.trim()), 'APPLY holds the migration text');
  assert.match(AP, /^-- APPLY-0462 /); assert.match(AP, /\nbegin;\nset local lock_timeout = '5s';/); assert.match(AP, /\) c\("check", ok\);\ncommit;\n$/);
  assert.equal((AP.match(/^ {2}\('0\d /gm) || []).length, 6);
  assert.match(AP, /Needs 0459 \(HQ sign-up notices\) FIRST/);
});
t('wiring: MANIFEST, run-all (28 checks + APPLY twice), prod checker, and the 0459 guard test classifies the HQ record', () => {
  assert.match(MAN, /\nforward {2}supabase\/migrations\/0462_r282_hq_today_and_find\.sql\n/);
  assert.match(RUN, /run "r282-hq-today-0462" "R282-HQ-TODAY-0462: ALL PASS \\\(28\/28\\\)"/);
  assert.match(RUN, /run "r282-apply-0462" "APPLY-0462: ALL OK"/);
  assert.match(CHK, /\('0462_r282_hq_today_and_find', 'fn', 'public', 'hq_find', 'text,integer'\)/);
  assert.match(SUB, /'hq_signup_notices',\s+-- 0459: HQ-only sign-up record/);
});
t('bell: about once a minute while HQ is on screen, after the idle check; back to the tab asks again (never when idle)', () => {
  const ps = fnSrc(J, 'pollSign');
  assert.match(ps, /t - signPolled < 60000/);
  assert.match(ps, /call\("hq_signup_pulse", \{ p_since: signSince \}\)/);
  assert.match(ps, /if \(!signPulse\) \{ call\("hq_signup_unread"\)/, 'a database without 0462 keeps the 0459 ask');
  assert.match(ps, /setSignUnread\(r\.unread, first \? \[\] :/, 'the first ask never pops a toast');
  const sw = fnSrc(J, 'startWatch');
  const idle = sw.indexOf('sessionOver(S ? S.friendly("idle")'), vis = sw.indexOf('if (document.visibilityState !== "visible") return;'), poll = sw.indexOf('pollSign(false);');
  assert.ok(idle > 0 && vis > idle && poll > vis, 'idle sign-out first, then visible only, then the bell');
  assert.match(sw, /Date\.now\(\) - lastInput < 120000\) beat\(curTab, false\)/, 'the heartbeat still needs a recent click / key');
  assert.match(sw, /addEventListener\("visibilitychange"/);
  assert.match(sw, /Math\.max\(lastInput, sharedRead\(\)\) > Math\.max\(5, Number\(ME\.idle_minutes\) \|\| 30\) \* 60000\) return;/);
});
t('toast + title (pure): names the studio and free trial / paid plan; "(3) Helm HQ"', () => {
  assert.equal(cx.signToastText([{ kind: 'signup', studio: 'Lotus Lane', plan_type: 'free_trial' }], 1), 'New studio: Lotus Lane (free trial)');
  assert.equal(cx.signToastText([{ kind: 'signup', studio: 'Utsav', plan_type: 'paid' }, { kind: 'signup', studio: 'B', plan_type: 'free_trial' }], 3), 'New studio: Utsav (paid plan) and 2 more');
  assert.equal(cx.signToastText([{ kind: 'upgraded', studio: 'Mehndi & Co.', plan_type: 'paid' }], 1), 'Paid plan started: Mehndi & Co. (paid plan)');
  assert.equal(cx.signToastText([{ kind: 'signup', studio: '', plan_type: null }], 0), 'New studio: A studio (plan not known yet)');
  assert.equal(cx.signToastText([], 4), ''); assert.equal(cx.signToastText(null), '');
  assert.equal(cx.hqTitle(0), 'Helm HQ'); assert.equal(cx.hqTitle(3), '(3) Helm HQ'); assert.equal(cx.hqTitle(250), '(99+) Helm HQ');
  assert.match(H, /<div id="signToast" class="signtoast" role="status" aria-live="polite" hidden>/);
  assert.match(H, /id="signToastGo" type="button">See new sign-ups</);
  assert.match(fnSrc(J, 'showSignToast'), /tx\.textContent = text;/, 'text only, never HTML');
});
t('Today (pure + layout): plain words, first on Overview, deletions link to the deletion list', () => {
  assert.equal(cx.daysWord(0), 'today'); assert.equal(cx.daysWord(1), 'tomorrow'); assert.equal(cx.daysWord(5), 'in 5 days'); assert.equal(cx.daysWord(-2), 'today');
  assert.equal(cx.signNames([{ studio: 'A', plan_type: 'free_trial' }, { studio: 'B', kind: 'upgraded' }], 4), 'A (free trial), B (paid plan started) and 2 more');
  assert.equal(cx.signNames([], 0), '');
  const ov = H.slice(H.indexOf('<section id="pane-overview">'), H.indexOf('<section id="pane-studios"'));
  assert.ok(ov.indexOf('id="hAtt">Today: needs attention<') > 0 && ov.indexOf('id="hAtt"') < ov.indexOf('id="hcSign"'), 'Today above the charts');
  const rt = fnSrc(J, 'renderToday');
  assert.match(rt, /you haven't opened/); assert.match(rt, /free trial ends/); assert.match(rt, /free-trial data deleted/);
  assert.match(rt, /goTrialDel\("scheduled", x\.studio\)/);
  assert.match(J, /canSign\(\) \? call\("hq_today_panel"\)\.catch\(function \(\) \{ return null; \}\) : null/, 'only for See studios roles; older database: the old list');
  assert.match(fnSrc(J, 'renderAttention'), /if \(seen\[x\.org_id\]\) return;/, 'a trial is listed once');
});
t('search (pure): pages by word, studios with why they matched, hidden pages left out', () => {
  const pm = (q, allow) => JSON.parse(JSON.stringify(cx.pageMatches(q, allow)));
  assert.deepEqual(pm('bill').map((p) => p.label), ['Billing']);
  assert.deepEqual(pm('trial del').map((p) => p.label), ['Free-trial deletion']);
  assert.ok(pm('sign').some((p) => p.label === 'New sign-ups'));
  assert.ok(pm('invoice').some((p) => p.tab === 'billing'));
  assert.deepEqual(pm('b'), []);
  assert.deepEqual(pm('billing', (tab) => tab !== 'billing'), []);
  assert.ok(pm('a').length === 0 && pm('se').length <= 4);
  assert.equal(cx.findLine({ slug: 'lotus', city: 'Mysuru', country: 'IN', why: 'place' }), 'helm.events/lotus · Mysuru, IN · matched the place');
  assert.equal(cx.findLine({ slug: 'lotus', why: 'name' }), 'helm.events/lotus');
  assert.equal(cx.findLine({ why: 'email' }), 'matched an e-mail');
  const fs = fnSrc(J, 'findStudios');
  assert.match(fs, /call\("hq_find", \{ p_q: q, p_limit: 6 \}\)/); assert.match(fs, /findOff = true; return old\(\);/);
  assert.match(J, /document\.addEventListener\("keydown", function \(e\) \{\n\s+if \(e\.key !== "\/" \|\| e\.ctrlKey \|\| e\.metaKey \|\| e\.altKey \|\| typingIn\(e\.target\)\) return;/);
  assert.match(H, /placeholder="Search studios, cities, people or pages"/);
});
t('deep links (pure): #studio=<uuid> only; the address follows the page with replaceState', () => {
  assert.equal(cx.hashStudio('#studio=00000064-0000-4000-8000-000000000064'), '00000064-0000-4000-8000-000000000064');
  assert.equal(cx.hashStudio('#studio=abc'), null); assert.equal(cx.hashStudio('#studio=<script>'), null); assert.equal(cx.hashStudio('#billing'), null);
  assert.match(fnSrc(J, 'setHash'), /history\.replaceState\(null, "", "#" \+ h\)/);
  assert.match(fnSrc(J, 'showTab'), /setHash\(name\)/);
  assert.match(J, /else if \(location\.hash === "#signups" && canTab\("requests"\)\)/);
  assert.match(J, /else if \(hashStudio\(location\.hash\) && canTab\("studios"\)\)/);
});
t('CSS lives in hq-responsive.css (the inline <style> is pinned by a CSP hash); toast above the phone bottom bar', () => {
  assert.match(CSS, /\.signtoast\{position:fixed;/); assert.doesNotMatch(H, /\.signtoast\{/);
  assert.match(CSS, /\.signtoast\{left:var\(--s4\);right:var\(--s4\);max-width:none;bottom:calc\(128px/);
  assert.match(CSS, /#vApp \.bellbtn\.has-new\{/);
  assert.doesNotMatch(H, /<script>(?!<\/script>)|<script(?![^>]*\bsrc=)[^>]*>[^<]/, 'no inline script');
});
t('demo (localhost only) answers the three new calls with made-up data and no network', () => {
  for (const f of ['hq_signup_pulse', 'hq_today_panel', 'hq_find']) assert.match(D, new RegExp('\\n {4}' + f + ': function \\('));
  assert.doesNotMatch(D, /fetch\(|XMLHttpRequest|supabase|createClient|sendBeacon/);
  assert.match(D, /Lotus Lane Events/);
});
t('page tour: HQ keeps 8 steps; the search, bell and Today steps say what is new', () => {
  const s = PT.slice(PT.indexOf('"hq.html": ['), PT.indexOf('],', PT.indexOf('"hq.html": [')));
  assert.equal((s.match(/\{ sel: /g) || []).length, 8);
  assert.match(s, /sel: "#gSearch", title: "Search studios and people", desc: "[^"]*an HQ page \(billing, sign-ups, trial deletion\)\. Press \/ from anywhere\./);
  assert.match(s, /sel: "#btnSignBell", title: "New sign-ups bell"/);
  assert.match(s, /sel: "#attList", title: "Today: needs attention"/);
});
console.log(process.exitCode ? 'r282-hq-today: FAILED' : 'r282-hq-today: ALL PASS (' + n + ' checks)');
