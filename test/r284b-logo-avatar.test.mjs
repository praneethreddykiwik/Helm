// R284b: logo per theme + sidebar avatar.
//  1 the compass-H + ELM letters have slightly rounded corners everywhere Helm draws them itself (rail, sign-in /
//    marketing lockups, favicon, app / email SVGs); the brand-kit master SVGs stay byte-for-byte (logo-bare-mark test)
//  2 dark rail: H + ELM use the theme's own light ink (--hb-ink), not Emerald mint for every theme
//  3 the profile avatar reaches the rail on every app page, also those that never draw a "Log out" chip
import { readFileSync, readdirSync } from 'node:fs';
import assert from 'node:assert/strict';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok -', name); };
const SHARP = ['M148 153 H232 V284 H386 V153 H475 V486 H386 V363 H232 V486 H148 Z', 'M518 153 H790 V220', 'M822 153 H910 V416', 'M1060 486 V153 H1147'];
const KIT = new Set(['helm-primary', 'helm-on-dark', 'helm-monochrome', 'helm-symbol', 'helm-symbol-on-dark', 'helm-symbol-mono', 'helm-app-icon'].map((f) => f + '.svg'));

t('no sharp-cornered H / ELM left outside the kit master files', () => {
  const files = [...readdirSync(new URL('../public', import.meta.url)).filter((f) => /\.(html|js|svg)$/.test(f)).map((f) => 'public/' + f),
    ...readdirSync(new URL('../public/brand', import.meta.url)).filter((f) => f.endsWith('.svg') && !KIT.has(f)).map((f) => 'public/brand/' + f)];
  let rounded = 0;
  for (const f of files) { const s = read(f); for (const d of SHARP) assert.ok(!s.includes(d), f + ' still has ' + d.slice(0, 18)); assert.ok(!s.includes('M148 167 Q148 153 162 153'), f + ' still draws the pre-R295 logo'); if (s.includes('M291.48,576.66v130.58l')) rounded++; }
  assert.ok(rounded >= 25, 'R295 logo shape on ' + rounded + ' files');
});
t('the kit master files are untouched (sharp, as delivered)', () => {
  assert.ok(read('public/brand/helm-primary.svg').includes('M148 153 H232'));
});
t('rail logo colours follow the theme; graphite single ink; dark uses the theme ink', () => {
  const CSS = read('public/shell-b.css');
  assert.ok(CSS.includes('html[data-shell="b"][data-theme="dark"] { --hl-ink: var(--hb-ink); }'));
  assert.ok(!CSS.includes('--hl-ink: #e6f4ef'));
  assert.ok(CSS.includes('[data-hb-theme="graphite"] { --hl-ink: #111111; --hl-acc: #111111; --hl-ring: #111111; }'));
});

// ---- avatar fallback: run placeAccountButton's host choice against a tiny fake DOM ----
const AUI = read('public/auth-ui.js');
const fnSrc = (src, name) => {
  const at = src.indexOf(`function ${name}(`); assert.ok(at >= 0, name + ' missing');
  let i = src.indexOf('{', src.indexOf(')', at)), depth = 0;
  for (; i < src.length; i++) { if (src[i] === '{') depth++; else if (src[i] === '}' && --depth === 0) return src.slice(at, i + 1); }
  throw new Error(name + ' unterminated');
};
t('auth-ui: shell pages without #logoutBtn get the avatar in a hidden #account after a grace period', () => {
  const fb = fnSrc(AUI, 'fallbackHost');
  assert.match(fb, /if \(!acctFallback \|\| doc\.documentElement\.getAttribute\("data-shell"\) !== "b"\) return null;/);
  assert.match(fb, /a\.hidden = true;/);
  assert.doesNotMatch(fb, /logoutBtn|innerHTML/);   // never a second #logoutBtn (duplicate ids); no HTML strings (CSP)
  const place = fnSrc(AUI, 'placeAccountButton');
  assert.match(place, /var host = lo \? lo\.parentNode : fallbackHost\(\);/);
  assert.match(place, /host\.insertBefore\(root, lo \|\| null\);/);
  assert.match(fnSrc(AUI, 'mountAppChrome'), /setTimeout\(function \(\) \{ acctFallback = true; placeAccountButton\(\); \}, 2500\)/);
  // sign out still works without a page button
  assert.match(fnSrc(AUI, 'runItem'), /if \(st\) st\.auth\.signOut\(\)\.then/);
});
t('fallbackHost behaviour: off before the grace period, off outside the app layout, reuses / makes #account', () => {
  const made = [];
  const mk = (shell, existing) => {
    const header = { appendChild: (n) => made.push(n) };
    return { documentElement: { getAttribute: () => shell }, getElementById: (id) => (id === 'account' ? existing : null),
      querySelector: () => header, body: header, createElement: (tag) => ({ tag, setAttribute(k, v) { this[k] = v; } }) };
  };
  const run = (doc, on) => new Function('doc', 'acctFallback', fnSrc(AUI, 'el') + '\n' + fnSrc(AUI, 'fallbackHost') + '\nreturn fallbackHost();')(doc, on);
  assert.equal(run(mk('b', null), false), null);
  assert.equal(run(mk(null, null), true), null);
  const ex = { id: 'account' }; assert.equal(run(mk('b', ex), true), ex);
  const a = run(mk('b', null), true); assert.equal(a.id, 'account'); assert.equal(a.hidden, true); assert.equal(made.length, 1);
});
t('monitor: its Log out chip carries id="logoutBtn" so the avatar uses the page sign-out', () => {
  assert.match(read('public/monitor.js'), /h\("button", \{ type: "button", id: "logoutBtn", text: "Log out" \}\)/);
});
console.log(n + ' tests passed');
