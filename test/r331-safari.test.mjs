// r331-safari.test.mjs - R331 Safari (WebKit) + phone-size round: an empty time box no longer shows Safari's made-up
// "12:30 PM", an empty phone date box no longer shows today's date (and fills its column), the calendar keeps Esc / arrows
// after a month change in Safari, the ResizeObserver writes wait a frame, the Settings menu
// stops below the top bar, the phone country search is not a Settings change, Ask a vendor Quantity checks as you type and
// says a problem once, Esc in the Tasks "Search staff or vendor" box empties it first, the chat keeps no empty band under
// the message box, the staff Day rate Save honours a refused minus, and the builder's "Editing is locked" bar is readable
// on a phone. Source-level checks (each fix was verified in WebKit + Chromium, desktop and 390x844, against the lab).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };

const UP = r('ui-pickers.js'), UPC = r('ui-pickers.css');

await t('S1 time: every <input type=time> gets a see-through "--:--" label while it is empty and not being edited', () => {
  assert.match(UP, /function enhanceTime\(inp\) \{/);
  assert.match(UP, /else if \(root\.matches && root\.matches\('input\[type="time"\]'\)\) enhanceTime\(root\);/);
  assert.match(UP, /Array\.prototype\.forEach\.call\(root\.querySelectorAll\('input\[type="time"\]'\), enhanceTime\);/);
  assert.match(UP, /ph\.textContent = inp\.getAttribute\("placeholder"\) \|\| "--:--";/);
  assert.match(UP, /var ph = el\("span", "uip-time-ph"\); ph\.setAttribute\("aria-hidden", "true"\);/);
  // the value is never changed - only read; programmatic sets are followed
  assert.match(UP, /var blank = !desc\.get\.call\(inp\);/);
  assert.match(UP, /set: function \(v\) \{ desc\.set\.call\(this, v\); sync\(\); \}/);
  assert.match(UPC, /\.uip-time-wrap\.uip-blank:not\(:focus-within\) > \.uip-time-ph \{ display: flex; \}/);
  assert.match(UPC, /\.uip-time-wrap\.uip-blank:not\(:focus-within\) > input\.uip-time \{ color: transparent !important; -webkit-text-fill-color: transparent !important; \}/);
  assert.match(UPC, /\.uip-time-ph \{[^}]*pointer-events: none;/, 'clicks / taps reach the real time box');
  assert.match(UP, /version: 4,/);
});

await t('S2 + X7 phone dates: an empty native date box shows the "Select date" face over it (taps go through) and fills its column', () => {
  assert.match(UP, /wrap\.classList\.toggle\("uip-blank", !v\);/);
  assert.match(UP, /if \(touch\) \{ face\.tabIndex = -1; face\.setAttribute\("aria-hidden", "true"\); \}/);
  assert.match(UPC, /\.uip-date-wrap\.uip-native\.uip-blank:not\(:focus-within\) > \.uip-date-face \{\s*display: flex; position: absolute; inset: 0; min-height: 0; pointer-events: none;/);
  assert.match(UPC, /\.uip-date-wrap\.uip-native\.uip-blank:not\(:focus-within\) > input\.uip-date,/);
  assert.match(UPC, /\.uip-date-wrap\.uip-native > input\.uip-date \{ width: 100%; max-width: 100%; box-sizing: border-box; \}/);
  // still native on touch phones (the wheels), desktop face unchanged
  assert.match(UP, /\(pointer: coarse\) and \(max-width: 639\.98px\)/);
  assert.match(UPC, /\.uip-date-wrap\.uip-native > \.uip-date-face \{ display: none; \}/);
});

await t('S3 calendar: a month change keeps the focus inside the calendar; Esc closes it from anywhere; arrows go to the days', () => {
  assert.match(UP, /function navTo\(dir, btn\) \{/);
  assert.match(UP, /prev\.addEventListener\("click", function \(\) \{ navTo\(-1, prev\); \}\);/);
  assert.match(UP, /next\.addEventListener\("click", function \(\) \{ navTo\(1, next\); \}\);/);
  assert.match(UP, /if \(!pop\.contains\(a\) \|\| a === doc\.body\) \{ if \(!btn\.disabled\) btn\.focus\(\);/);
  assert.match(UP, /function docKey\(e\) \{ if \(e\.key !== "Escape" \|\| !pop\.isConnected \|\| pop\.contains\(e\.target\)\) return; e\.preventDefault\(\); e\.stopPropagation\(\); close\(true\); \}/);
  assert.match(UP, /doc\.addEventListener\("keydown", docKey, true\);/);
  assert.match(UP, /doc\.removeEventListener\("keydown", docKey, true\);/, 'the document listener goes when the calendar closes');
  assert.match(UP, /if \(\/\^Arrow\/\.test\(k\) && e\.target !== clear && e\.target !== tbtn\)/);
});

// S4 (Safari "Fetch API cannot load .../rpc/my_profile due to access control checks" when a loading page is left): checked
// in WebKit with window 'error' + 'unhandledrejection' listeners - they saw NOTHING while Playwright logged the lines. They
// are WebKit's own console messages for requests the navigation cancelled, not page errors; page code cannot catch or
// silence them, and Sentry never receives them. The R102 guard (rejections stay quiet once the page is being left) is kept.
await t('S4 leaving a page: the R102 guard is still in place (no app change needed - see note above)', () => {
  const s = r('store-api.js');
  assert.match(s, /if \(isLeavingAbort\(err\)\) return new Promise\(\(\) => \{\}\);/);
  assert.match(s, /global: \{ fetch: authAwareFetch \}/);
});

await t('S5 ResizeObserver: the rail edge shadows and the full-screen resize run on the next frame, not inside the observer', () => {
  assert.match(r('shell-b.js'), /new ResizeObserver\(function \(\) \{ if \(edgesQ\) return; edgesQ = \(window\.requestAnimationFrame \|\| setTimeout\)\(function \(\) \{ edgesQ = 0; edges\(\); \}\); \}\)\.observe\(scroll\);/);
  assert.match(r('fullscreen.js'), /\(G\.requestAnimationFrame \|\| setTimeout\)\(\(\) => \{ if \(isOn\(\)\) \{ try \{ G\.dispatchEvent\(new G\.Event\('resize'\)\); \} catch \(_\) \{\} \} \}\);/);
  assert.match(r('telemetry.js'), /if \(\/ResizeObserver loop\/i\.test\(m\)\) return true;/, 'the reporter still ignores the benign message');
});

await t('S6 Settings: the sticky menu stops below the top bar (its height variable), not 16px from the window top', () => {
  assert.match(r('control-split.css'), /html\[data-shell="b"\] \.cs-aside\{top:calc\(var\(--hb-top,60px\) \+ var\(--sp-4,16px\)\);max-height:calc\(100vh - var\(--hb-top,60px\) - 32px\)\}/);
});

await t('X1 Settings: the phone country search (and any picker list) is not counted as an unsaved change', () => {
  assert.match(r('control-split.js'), /!\(t\.closest&&t\.closest\("\.hp-pop,\.uip-pop,\[data-dirty-ignore\]"\)\); \}/);
});

await t('X2 Ask a vendor: Quantity names removed letters, keeps a typed minus red with a message (never -3 -> 3); Send says it once', () => {
  const s = r('vendor-flow.js');
  assert.match(s, /function liveQty\(i\) \{/);
  assert.match(s, /liveQty\(r\.q\);\n\s*\[r\.n, r\.q, r\.p\]\.forEach\(function \(i\) \{ i\.addEventListener\("input", sum\); \}\);/, 'checked before the totals read it');
  assert.match(s, /if \(v\.indexOf\("-"\) >= 0\) \{ say\("The quantity can\\u2019t be negative \\u2014 take out the minus\.", "neg"\); return; \}/, 'the minus is not removed');
  assert.match(s, /say\("Numbers only \\u2014 removed \\u201c" \+ \(gone \|\| "\."\)\.slice\(0, 12\) \+ "\\u201d\.", "strip"\)/);
  assert.match(s, /if \(\/-\/\.test\(String\(rows\[i\]\.qty == null \? "" : rows\[i\]\.qty\)\)\) return \{ error: "The quantity of " \+ n \+ " can\\u2019t be negative\.", at: i, field: "qty" \};/);
  assert.match(s, /unmark\(\); box\.err\.textContent = m; box\.err\.hidden = !!\(f && f\.isConnected\);/);
});

await t('X3 Tasks: Esc in "Search staff or vendor" empties it first (whole list back), the next Esc closes the drawer', () => {
  const s = r('store-api.js');
  assert.match(s, /if \(et && et\.hasAttribute && et\.hasAttribute\("data-esc-clears"\) && top\.el\.contains\(et\) && String\(et\.value \|\| ""\) !== ""\) \{/);
  assert.match(s, /e\.preventDefault\(\); e\.stopPropagation\(\); et\.value = ""; try \{ et\.dispatchEvent\(new Event\("input", \{ bubbles: true \}\)\); \} catch \(x\) \{\} return;/);
  assert.match(r('ops.html'), /<input id="pickQ" type="search"[^>]*data-esc-clears>/);
  assert.match(r('client-api.js'), /hasAttribute\("data-esc-clears"\)/, 'generated client copy is in step');
});

await t('X4 chat on a phone: no empty band under the message box while the tab bar is hidden', () => {
  assert.match(r('shell-b.css'), /html\[data-shell="b"\]\.hb-kb body\.hb-chatpage \{ padding-bottom: env\(safe-area-inset-bottom, 0px\) !important; \}/);
  // the send arrow is its own button with its own label; the mic button is hidden while there is text
  const c = r('chat.html');
  assert.match(c, /id="sendBtn" type="button" title="Send" aria-label="Send" hidden/);
  assert.match(c, /\$\("#sendBtn"\)\.hidden=!has; \$\("#micBtn"\)\.hidden=has;/);
});

await t('X5 Add staff: Save refuses a Day rate whose minus was refused, with ONE message under the box', () => {
  const s = r('staff.html');
  assert.match(s, /const rj=\(BPStore\.validate&&BPStore\.validate\.rejected\)\?BPStore\.validate\.rejected\(el\):"";/);
  assert.match(s, /if\(rj\)\{ const nh=el\.__negHint; if\(!\(nh&&nh\.isConnected&&!nh\.hidden\)\) fieldMsg\("s_rate",rj\); return \{ok:false,value:null\}; \}/);
});

await t('X6 builder on a phone: the "Editing is locked" / view-only bar floats at the bottom, clear of the floating buttons', () => {
  const s = r('builder.css');
  assert.match(s, /html:not\(\.helm-sandbox\) \.robanner\{position:fixed;z-index:49;left:calc\(12px \+ env\(safe-area-inset-left,0px\)\);right:calc\(64px \+ env\(safe-area-inset-right,0px\)\);/);
  assert.match(s, /html\.bim-nav-open:not\(\.helm-sandbox\) \.robanner\{bottom:calc\(80px \+ env\(safe-area-inset-bottom,0px\)\)\}/);
  // the lock itself is unchanged
  assert.match(r('builder.js'), /function applyReadonly\(role, customMsg\)\{/);
});

console.log(`r331-safari: ${n} checks passed`);
