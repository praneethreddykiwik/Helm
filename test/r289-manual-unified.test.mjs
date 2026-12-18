// r289-manual-unified.test.mjs - R289 (0469): ONE manual - the full v6 manual inside the per-role manual, with every protection.
// Static + pure-function checks (no network, no DB); the database side: tests/db/r289-manual-unified-0469.sql (29 checks) and
// tests/db/r289-apply-order-0469.sh (the real production order).
//  1 the generator: 50 chapters from USER-MANUAL.html, parts, areas, admin-only, the 7-chapter trial manual, renamed keys, no <img>
//  2 SQL + APPLY paste rules (ASCII, comments without quotes / semicolons, begin / lock_timeout / commit, 8 check rows, no temp / SET)
//  3 pictures: the figure token -> an <img> only from a signed https URL of the private bucket (vm), store-api signs screenshots/NAME.webp
//  4 device id header + no-store (page headers + the kept chapter body behind the wrapper)
//  5 screenshot deterrents (vm): PrintScreen / Cmd+Shift+3-5 / Win+Shift+S blank the chapter briefly, never block a key, never throw;
//    a solid panel while the window is not in front, gone on focus / click; no text selection / dragging (CSS)
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const G = await import(new URL('../scripts/build-unified-manual.mjs', import.meta.url));
const SQL = rd('supabase/migrations/0469_r289_manual_unified.sql'), AP = rd('supabase/APPLY-0469.sql');
const MJS = rd('public/manual.js'), MCSS = rd('public/manual.css'), API = rd('public/store-api.js');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
const ta = async (name, fn) => { try { await fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}
const CH = G.chapters();
const DEF = { sales: ['crm', 'leads'],
  planner: 'calendar,closure,codes,command,crm,design,discovery,finance,inventory,issues,layouts,leads,logistics,media,nurture,plan,proposal,quotes,ready,resources,runsheet,settlement,staff,templates,vendors'.split(',') };

// ---------------------------------------------------------------- 1 the generator
t('1a 55 paid chapters (50 of 0469 + 5 of 0487) in page order, every one with a part; the 0467 keys never reused (4 renamed)', () => {
  assert.equal(CH.length, 55);
  assert.equal(CH[0].key, 'intro'); assert.equal(CH[0].part, 'Start here'); assert.equal(CH[54].key, 'help-faq'); assert.equal(CH[54].part, 'Help');
  assert.ok(CH.every((c) => c.part && c.title && /^[a-z][a-z0-9_-]{1,39}$/.test(c.key)));
  for (const k of G.R284_KEYS) assert.ok(!CH.some((c) => c.key === k), k);
  assert.deepEqual(G.KEYMAP, { leads: 'leads-crm', resources: 'covering-event', eventday: 'event-day', faq: 'help-faq' });
  assert.ok(CH.some((c) => c.body.includes('href="#event-day"')), 'links follow the renamed keys');
  assert.ok(CH.every((c) => !/href="#(leads|resources|eventday|faq)"/.test(c.body)));
});
t('1b the short trial manual = the 7 agreed chapters; admin-only = the 5 "admin" chapters; areas from data-areas', () => {
  assert.equal(CH.filter((c) => c.trial).map((c) => c.key).join(','), 'intro,trial,around,dashboard,leads-crm,quote,help-faq');
  assert.equal(CH.filter((c) => c.admin).map((c) => c.key).join(','), 'signup-flow,billing,team-members,data-compliance,studio-link');
  assert.deepEqual(CH.find((c) => c.key === 'leads-crm').areas, ['leads', 'crm', 'nurture']);
  assert.equal(G.chaptersFor(CH, 'admin', [], true).join(','), 'intro,trial,around,dashboard,leads-crm,quote,help-faq');
  const sales = G.chaptersFor(CH, 'sales', DEF.sales);
  assert.ok(sales.includes('leads-crm') && sales.includes('enquiry-form') && !sales.includes('quote') && !sales.includes('budget') && !sales.includes('billing'));
  const pl = G.chaptersFor(CH, 'planner', DEF.planner);
  assert.ok(pl.includes('quote') && pl.includes('builder') && !pl.includes('billing') && !pl.includes('signup-flow'));
  assert.equal(G.chaptersFor(CH, 'client', ['quotes']).length, 0, 'no-access fallback role reads nothing');
});
t('1c pictures only as the figure token (safe name, alt, caption); no <img>, script, style, handler; ASCII', () => {
  let figs = 0;
  for (const c of CH) {
    assert.doesNotMatch(c.html, /<img|<script|<style|<iframe|\son[a-z]+=|\sstyle=|javascript:/i, c.key);
    assert.match(c.html, /^[\x00-\x7f]*$/, c.key);
    for (const m of c.html.matchAll(/<figure[^>]*>/g)) { figs++; assert.match(m[0], /^<figure class="mshot" data-shot="[a-z0-9][a-z0-9-]{0,59}" data-alt="[^"<>]*">$/); }
  }
  assert.ok(figs >= 25, figs + ' pictures');
  assert.match(CH.find((c) => c.key === 'quote').html, /<figure class="mshot" data-shot="m-flow" data-alt="The quote flow with its steps and the right-hand rail"><figcaption>/);
  assert.throws(() => G.pictures('<img src="https://evil.example/x.png">', 't'), /not from screenshots/);
  assert.throws(() => G.pictures('<img src="screenshots/../x.webp">', 't'));
});
t('1d generator up to date (--check) and wired into npm run ci', () => {
  execFileSync(process.execPath, [new URL('../scripts/build-unified-manual.mjs', import.meta.url).pathname, '--check'], { stdio: 'pipe' });
  assert.match(rd('package.json'), /node scripts\/build-unified-manual\.mjs --check/);
  assert.match(rd('package.json'), /node test\/r289-manual-unified\.test\.mjs/);
});

// ---------------------------------------------------------------- 2 SQL + APPLY
t('2a SQL editor paste rules: ASCII, comments with no quote / double quote / semicolon, no temp table, no session SET', () => {
  for (const [f, s] of [['0469', SQL], ['APPLY-0469', AP]]) {
    assert.match(s, /^[\x00-\x7f]*$/, f + ' ASCII');
    for (const l of s.split('\n')) if (/^\s*--/.test(l)) assert.doesNotMatch(l, /['";]/, f + ': ' + l);
    assert.doesNotMatch(s, /create\s+temp|^set\s+(?!local\b)/im, f);
  }
  assert.match(AP, /^-- APPLY-0469 [\s\S]*?\nbegin;\nset local lock_timeout = '5s';\nset local statement_timeout = '5min';\n/);
  assert.match(AP, /\) c\(item, ok\);\ncommit;\n$/);
  assert.equal((AP.match(/^  \('0\d /gm) || []).length, 8);
  assert.ok(AP.includes(SQL.replace(/\n+$/, '\n')), 'APPLY = header + the migration + checks');
});
t('2b additive: no drop table / delete / truncate; renamed ONCE behind a guard; the 0467 rows never updated; widened check only', () => {
  const code = SQL.split('\n').filter((l) => !/^\s*--/.test(l)).join('\n');
  assert.doesNotMatch(code, /drop table|delete from|truncate|update public\.manual_chapters|update public\.helm_manual_settings/i);
  for (const f of ['_r467_visible', 'manual_status', 'manual_chapter'])
    assert.match(SQL, new RegExp('if to_regprocedure\\(\'public\\.' + f + '__pre0469\\([^)]*\\)\'\\) is null then\\s+alter function public\\.' + f + '\\('));
  assert.match(SQL, /check \(kind in \('burst', 'limit', 'shared_login'\)\)/);
  assert.match(SQL, /where public\.manual_chapters\.rev < excluded\.rev and public\.manual_chapters\.edition = 'v6'/);
});
t('2c shared_login: hashes only, > 2 devices or networks in 60 minutes, one flag per person per hour, never blocks, no bell', () => {
  const w = SQL.slice(SQL.indexOf('create or replace function public.manual_chapter(p_key text)'));
  assert.match(w, /r := public\.manual_chapter__pre0469\(p_key\);/);
  assert.match(w, /if v_dev > 2 or v_net > 2 then/);
  assert.match(w, /interval '60 minutes'/);
  assert.match(w, /'shared:' \|\| v_uid::text \|\| ':' \|\| to_char\(now\(\) at time zone 'UTC', 'YYYYMMDDHH24'\)/);
  assert.match(w, /exception when others then null;/);
  assert.doesNotMatch(SQL, /insert into public\.notifications/);
  assert.match(SQL, /sha256\(convert_to\('helm-manual-device:' \|\| v, 'UTF8'\)\)/);
  assert.match(SQL, /sha256\(convert_to\('helm-manual-net:' \|\| v, 'UTF8'\)\)/);
});

// ---------------------------------------------------------------- 3 pictures
function miniDom() {
  function El(tag) { this.tagName = tag.toUpperCase(); this.childNodes = []; this.attrs = {}; this.className = ''; this.hidden = false; this.id = ''; this.parentNode = null; this.listeners = {}; this._text = ''; }
  El.prototype.setAttribute = function (k, v) { this.attrs[k] = String(v); };
  El.prototype.getAttribute = function (k) { return k in this.attrs ? this.attrs[k] : null; };
  El.prototype.hasAttribute = function (k) { return k in this.attrs; };
  El.prototype.removeAttribute = function (k) { delete this.attrs[k]; };
  El.prototype.appendChild = function (c) { this.childNodes.push(c); c.parentNode = this; return c; };
  El.prototype.insertBefore = function (c, ref) { const i = ref ? this.childNodes.indexOf(ref) : -1; if (i < 0) this.childNodes.push(c); else this.childNodes.splice(i, 0, c); c.parentNode = this; return c; };
  El.prototype.removeChild = function (c) { this.childNodes.splice(this.childNodes.indexOf(c), 1); c.parentNode = null; return c; };
  El.prototype.addEventListener = function (e, f) { this.listeners[e] = f; };
  El.prototype.querySelectorAll = function (s) {
    const all = (x) => x.childNodes.flatMap((c) => [c, ...all(c)]);
    if (s === 'figure.mshot[data-shot]') return all(this).filter((x) => x.tagName === 'FIGURE' && x.className === 'mshot' && x.hasAttribute('data-shot'));
    return [];
  };
  Object.defineProperty(El.prototype, 'firstChild', { get() { return this.childNodes[0] || null; } });
  Object.defineProperty(El.prototype, 'textContent', { get() { return this._text; }, set(v) { this._text = String(v); } });
  const cls = new Set();
  const body = new El('body'); body.classList = { add: (c) => cls.add(c), remove: (c) => cls.delete(c), contains: (c) => cls.has(c) };
  const all = (x) => [x, ...x.childNodes.flatMap(all)];
  const dl = {}, wl = {};
  const document = { readyState: 'complete', body, visibilityState: 'visible', createElement: (tg) => new El(tg),
    getElementById: (id) => all(body).find((x) => x.id === id) || null, querySelector: () => null,
    addEventListener: (e, f) => { dl[e] = f; } };
  const fig = (name, alt) => { const f = new El('figure'); f.className = 'mshot'; f.setAttribute('data-shot', name); if (alt != null) f.setAttribute('data-alt', alt); const c = new El('figcaption'); f.appendChild(c); return f; };
  return { El, document, body, dl, wl, fig, cls };
}
function load(D, extra) {
  let H = null; const timers = [];
  const ctx = Object.assign({ document: D.document, Uint8Array, Math, Date, String, Array, Promise, Object, RegExp,
    setTimeout: (f, ms) => { timers.push([f, ms]); return timers.length; }, clearTimeout: () => {},
    addEventListener: (e, f) => { D.wl[e] = f; }, __helmManualTest: (h) => { H = h; } }, extra || {});
  ctx.window = ctx;
  vm.runInNewContext(MJS, ctx);
  return { H, ctx, timers };
}
await ta('3a token -> <img> only from a signed https URL (alt, no-referrer, lazy, not draggable); missing / unsafe / bad name = figure removed', async () => {
  const D = miniDom(); const host = new D.El('article');
  const a = D.fig('m-flow', 'The quote flow'), b = D.fig('m-chat', 'Chat'), c = D.fig('evil', 'x'), d = D.fig('../x', 'y'), e = D.fig('m-flow', 'again');
  [a, b, c, d, e].forEach((f) => host.appendChild(f));
  let asked = null;
  const { H } = load(D, { BPStore: { manual: { shots: async (names) => { asked = names; return { 'm-flow': 'https://x.supabase.co/storage/v1/object/sign/helm-manual/screenshots/m-flow.webp?token=t', evil: 'javascript:alert(1)' }; } } } });
  assert.equal(JSON.stringify(H.shotNames(host)), '["m-flow","m-chat","evil"]', 'names checked + de-duplicated');
  const shown = await H.pictures(host);
  assert.equal(JSON.stringify(asked), '["m-flow","m-chat","evil"]');
  assert.equal(shown, 2, 'the two m-flow figures');
  const img = a.firstChild;
  assert.equal(img.tagName, 'IMG'); assert.equal(img.getAttribute('src'), 'https://x.supabase.co/storage/v1/object/sign/helm-manual/screenshots/m-flow.webp?token=t');
  assert.equal(img.getAttribute('alt'), 'The quote flow'); assert.equal(img.getAttribute('referrerpolicy'), 'no-referrer');
  assert.equal(img.getAttribute('draggable'), 'false'); assert.equal(img.getAttribute('loading'), 'lazy');
  assert.equal(a.childNodes[1].tagName, 'FIGCAPTION', 'caption kept under the picture');
  assert.equal(b.parentNode, null, 'not uploaded -> left out'); assert.equal(c.parentNode, null, 'javascript: URL never used'); assert.equal(d.parentNode, null, 'bad name');
});
await ta('3b a failing / missing signer never breaks the chapter (no pictures, no throw)', async () => {
  const D = miniDom(); const host = new D.El('article'); host.appendChild(D.fig('m-flow', 'x'));
  let r = load(D, { BPStore: { manual: { shots: async () => { throw new Error('offline'); } } } });
  assert.equal(await r.H.pictures(host), 0);
  const host2 = new D.El('article'); host2.appendChild(D.fig('m-flow', 'x'));
  r = load(D, { BPStore: { manual: {} } });
  assert.equal(await r.H.pictures(host2), 0);
  assert.equal(r.H.fillPictures(null, {}), 0);
});
t('3c the page wires it: pictures after the sanitised chapter is in place; store-api signs screenshots/NAME.webp for 10 minutes', () => {
  const o = fnSrc(MJS, 'openChapter');
  assert.ok(o.indexOf('sanitize(doc)') < o.indexOf('pictures(host)'), 'sanitised first, pictures added by the page only');
  assert.match(fnSrc(MJS, 'sanitize'), /"script,style,iframe,frame,object,embed,link,meta,base,form,noscript,template,img,svg,video,audio"/, 'any <img> in the text is still removed');
  const sh = API.slice(API.indexOf('async shots(names) {'), API.indexOf('return out;', API.indexOf('async shots(names) {')));
  assert.match(sh, /\.filter\(\(n\) => \/\^\[a-z0-9\]\[a-z0-9-\]\{0,59\}\$\/\.test\(n\)\)\)\]\.slice\(0, 40\)/);
  assert.match(sh, /supa\.storage\.from\("helm-manual"\)\.createSignedUrls\(ok\.map\(\(n\) => "screenshots\/" \+ n \+ "\.webp"\), 600\)/);
  assert.doesNotMatch(sh, /getPublicUrl/);
});

// ---------------------------------------------------------------- 4 device id + no-store
t('4a the chapter call sends this browser\'s random device id (x-helm-device), never personal data', () => {
  const ch = API.slice(API.indexOf('async chapter(key) {'), API.indexOf('async shots(names) {'));
  assert.match(ch, /if \(dev && q && typeof q\.setHeader === "function"\) q = q\.setHeader\("x-helm-device", dev\);/);
  const md = fnSrc(API, 'manualDevice');
  assert.match(md, /getRandomValues\(a\)/); assert.match(md, /"helm\.manualDevice"/); assert.match(md, /catch \(e\) \{ return ""; \}/);
  assert.match(SQL, /v !~ '\^\[A-Za-z0-9_-\]\{16,64\}\$'/);
});
t('4b no-store: /manual page (vercel.json + _headers), the chapter answer (kept 0467 body behind the wrapper)', () => {
  const v = JSON.parse(rd('vercel.json')); const h = {};
  for (const r of v.headers) if (!r.has && new RegExp('^' + r.source + '$').test('/manual')) for (const x of r.headers) h[x.key.toLowerCase()] = x.value;
  assert.match(h['cache-control'] || '', /no-store/);
  assert.match(rd('public/_headers'), /^\/manual\n[\s\S]*?Cache-Control: no-store/m);
  assert.match(rd('supabase/migrations/0467_r284_role_manual.sql'), /set_config\('response\.headers', '\[\{"Cache-Control":"no-store, no-cache, max-age=0, private"\}/);
  assert.match(SQL, /r := public\.manual_chapter__pre0469\(p_key\);/);
});

// ---------------------------------------------------------------- 5 screenshot deterrents
t('5a shotKey: PrintScreen, Cmd+Shift+3/4/5, Win+Shift+S - nothing else', () => {
  const { H } = load(miniDom());
  assert.equal(H.shotKey({ key: 'PrintScreen' }), 'print'); assert.equal(H.shotKey({ code: 'PrintScreen' }), 'print');
  for (const c of ['Digit3', 'Digit4', 'Digit5']) assert.equal(H.shotKey({ code: c, key: '#', metaKey: true, shiftKey: true }), 'snip', c);
  assert.equal(H.shotKey({ key: '$', metaKey: true, shiftKey: true }), 'snip');
  assert.equal(H.shotKey({ code: 'KeyS', key: 'S', metaKey: true, shiftKey: true }), 'snip', 'Win+Shift+S');
  for (const e of [{ key: 's' }, { key: 'S', shiftKey: true }, { code: 'KeyS', ctrlKey: true, shiftKey: true }, { code: 'Digit3', shiftKey: true }, { code: 'Digit3', metaKey: true },
    { key: 'Tab' }, { key: 'Enter' }, { key: 'c', metaKey: true }, null]) assert.equal(H.shotKey(e), null, JSON.stringify(e));
});
await ta('5b a screenshot key blanks the chapter briefly (2 s / 1.5 s), puts the note on the clipboard, never blocks the key, never throws', async () => {
  const D = miniDom(); let put = null;
  const { H, timers } = load(D, { navigator: { clipboard: { writeText: (s) => { put = s; return Promise.resolve(); } } } });
  H.guardScreen();
  const ev = (o) => Object.assign({ preventDefault() { throw new Error('a key was blocked'); }, stopPropagation() { throw new Error('stopped'); } }, o);
  D.dl.keydown(ev({ key: 'PrintScreen' }));
  assert.ok(D.cls.has('mblank')); assert.equal(put, 'Copying from the Helm user manual is turned off.');
  assert.equal(timers[timers.length - 1][1], 2000); timers[timers.length - 1][0](); assert.ok(!D.cls.has('mblank'), 'back after the timer');
  D.dl.keyup(ev({ code: 'PrintScreen' })); assert.ok(D.cls.has('mblank'), 'key up too (Windows)'); timers[timers.length - 1][0]();
  put = null; D.dl.keydown(ev({ code: 'Digit4', key: '$', metaKey: true, shiftKey: true }));
  assert.ok(D.cls.has('mblank')); assert.equal(timers[timers.length - 1][1], 1500); assert.equal(put, null, 'snip: clipboard untouched');
  timers[timers.length - 1][0]();
  for (const k of ['Tab', 'Enter', 'ArrowDown', ' ', 'Escape']) D.dl.keydown(ev({ key: k }));
  assert.ok(!D.cls.has('mblank'), 'ordinary keys do nothing');
  // no clipboard API / a refusing clipboard / a broken body: still no throw
  const D2 = miniDom(); const r2 = load(D2, { navigator: { clipboard: { writeText: () => Promise.reject(new Error('denied')) } } });
  r2.H.onShotKey(ev({ key: 'PrintScreen' }));
  const D3 = miniDom(); D3.document.body = null; const r3 = load(D3, { navigator: {} });
  r3.H.onShotKey(ev({ key: 'PrintScreen' })); r3.H.blank(10); r3.H.cover(true);
  await new Promise((res) => setImmediate(res));
});
t('5c window not in front -> a solid "Manual hidden" button over the page; gone on focus or click; installed once', () => {
  const D = miniDom(); const { H } = load(D);
  H.guardScreen(); H.guardScreen();
  D.wl.blur();
  const c = D.document.getElementById('mCover');
  assert.ok(c && !c.hidden); assert.equal(c.tagName, 'BUTTON'); assert.equal(c.textContent, 'Manual hidden - click to continue'); assert.equal(c.className, 'mcover');
  D.wl.focus(); assert.ok(c.hidden, 'focus removes it');
  D.document.visibilityState = 'hidden'; D.dl.visibilitychange(); assert.ok(!c.hidden, 'tab hidden -> covered');
  c.listeners.click(); assert.ok(c.hidden, 'click removes it');
  D.document.visibilityState = 'visible'; D.dl.visibilitychange(); assert.ok(c.hidden);
  assert.equal(D.body.childNodes.filter((x) => x.id === 'mCover').length, 1, 'one panel');
});
t('5d both manuals: guardScreen on the new manual (boot) and the old / full one (protectOld); copy note + drag block kept', () => {
  assert.match(fnSrc(MJS, 'boot'), /document\.addEventListener\("dragstart", onDrag\);\s+guardScreen\(\);/);
  assert.match(fnSrc(MJS, 'protectOld'), /document\.addEventListener\("dragstart", onDrag\);\s+guardScreen\(\);/);
  assert.doesNotMatch(fnSrc(MJS, 'onShotKey'), /preventDefault|stopPropagation/);
  assert.doesNotMatch(MJS, /contextmenu|selectstart/);
});
t('5e CSS: no selection / dragging in either manual (form fields selectable), the blank, the panel, print still blocked', () => {
  assert.match(MCSS, /\.mdoc,#mOld\{user-select:none;-webkit-user-select:none;-webkit-touch-callout:none\}/);
  assert.match(MCSS, /\.mdoc img,#mOld img\{-webkit-user-drag:none\}/);
  assert.match(MCSS, /\.mdoc input,\.mdoc textarea,#mOld input,#mOld textarea\{user-select:text;-webkit-user-select:text\}/);
  assert.match(MCSS, /body\.mblank \.mdoc,body\.mblank #mOld\{visibility:hidden\}/);
  assert.match(MCSS, /\.mcover\{position:fixed;inset:0;z-index:100;/); assert.match(MCSS, /\.mcover\[hidden\]\{display:none\}/);
  assert.match(MCSS, /\.mcover:focus-visible\{outline/);
  assert.match(MCSS.slice(MCSS.indexOf('@media print')), /body>\*:not\(\.mprintoff\)\{display:none!important\}/);
});
t('5f contents grouped by part (a plain list item, not a button)', () => {
  assert.match(fnSrc(MJS, 'buildToc'), /if \(c\.part && c\.part !== lastPart\) \{ lastPart = c\.part; toc\.appendChild\(el\("li", "mtoc-part", c\.part\)\); \}/);
});
t('5g HQ - User manual flag list: shared_login in plain words', () => {
  const HQJ = rd('public/hq.js'); const c2 = { int: (v) => String(v) };
  vm.runInNewContext(fnSrc(HQJ, 'manualFlagText') + '\nglobalThis.f = manualFlagText;', c2);
  assert.equal(c2.f({ kind: 'shared_login', detail: { devices: 3, networks: 1, minutes: 60 } }), 'Possible shared login: 3 devices / 1 networks within 60 min');
});
console.log(`\nr289-manual-unified: ${n} passed`);
