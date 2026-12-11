// r287-settings-ux-manual-fallback.test.mjs - R287: Settings clarity + /manual keeps the old manual while the new one is off.
//  1 Automations -> Enquiry form card: On / Off pill, "Turn on form" (asks first) while off, no "Open" while off, same-height buttons
//  2 Reminders & client messages: every card / fieldset mapped to an Automations key shows On / Off + "Change in Automations"
//    (read from the ONE shared automation overview; nothing shown when it is unavailable; read-only - never saves)
//  3 Data & compliance -> Chat files: the label on one line, a ~220px select, stacked on phones
//  4 /manual: new manual when HQ has it on; otherwise the OLD manual exactly as before R284 (bucket copy, sanitised, signed
//    screenshot URLs, per-role chapters, "isn't available yet"); watermark / print block / copy note for the new manual only;
//    the "User manual" links show again as before R284
// Static + pure-function checks (no network, no DB).
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const AJS = rd('public/automations.js'), ACSS = rd('public/automations.css'), CTL = rd('public/control.html');
const EVR = rd('public/event-reminders.js'), CSPL = rd('public/control-split.css');
const MJS = rd('public/manual.js'), MOLD = rd('public/manual-old.js'), MHTML = rd('public/manual.html'), MCSS = rd('public/manual.css');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('  ok ' + name); } catch (e) { console.error('  FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };
function fnSrc(src, name) {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i >= 0, 'function ' + name + ' not found');
  let d = 0; const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) { if (src[k] === '{') d++; else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); } }
  throw new Error('unbalanced ' + name);
}

// ---------------------------------------------------------------- 1 enquiry form card
t('1a enquiry card: On / Off pill from ov.on.enquiry, plain words, "Turn on form" asks first and uses automation_switch', () => {
  const f = fnSrc(AJS, 'enquiryCard');
  assert.match(f, /var known = !!\(ov && ov\.on && \("enquiry" in ov\.on\)\), isOn = !!\(known && ov\.on\.enquiry\)/);
  assert.match(f, /h\("span", \{ cls: "au-state " \+ \(isOn \? "au-on" : "au-off"\), text: isOn \? "On" : "Off" \}\)/);
  assert.match(f, /if \(!isOn && canEdit\) \{/);
  assert.match(f, /Promise\.resolve\(askFirst\(it\)\)\.then\(function \(yes\) \{\s+if \(!yes\) \{ turn\.disabled = false; return; \}/);
  assert.match(f, /A\.switchOn\("enquiry", true\)/);
  assert.match(f, /if \(known && !isOn\) open\.hidden = true;/, 'no "Open" while the form is off');
  assert.match(ACSS, /#enqCard \.au-link \.btn\{height:36px;min-height:36px;display:inline-flex;align-items:center/);
});

// ---------------------------------------------------------------- 2 reminders cards show on / off
t('2a ONE overview per page load, shared by the list, the enquiry card and the status lines', () => {
  assert.match(AJS, /function overviewOnce\(A\) \{\s+if \(!ovOnce\) ovOnce = Promise\.resolve\(\)\.then\(function \(\) \{ return A && A\.overview \? A\.overview\(\) : null; \}\)\.catch\(function \(\) \{ return null; \}\);/);
  const init = fnSrc(AJS, 'init');
  assert.match(init, /ov = await overviewOnce\(A\);\s+statusLines\(ov\);/);
  assert.equal((AJS.match(/A\.overview\(\)/g) || []).length, 2, 'overviewOnce + the refresh after the enquiry switch only');
});
t('2b the cards / fieldsets of "Reminders & client messages" carry their Automations key (all keys exist in the registry)', () => {
  const keys = { pay_reminders: 'Payment reminders', client_followups: 'Client follow-ups', low_stock: 'Inventory', wa_forward: 'WhatsApp forwarding' };
  for (const [k, leg] of Object.entries(keys)) assert.match(CTL, new RegExp('<fieldset class="cmset" data-au-key="' + k + '">\\n\\s+<legend>' + leg + '</legend>'));
  assert.match(EVR, /card\.id = "evrCard";\s+card\.setAttribute\("data-au-key", "event_reminders"\);/);
  const reg = fnSrc(AJS, 'registry');
  for (const k of [...Object.keys(keys), 'event_reminders']) assert.match(reg, new RegExp('key: "' + k + '"'));
});
t('2c status line: pill + "Change in Automations" (#automations via hashchange), under the heading; nothing without an overview', () => {
  const p = fnSrc(AJS, 'statusPaint'), s = fnSrc(AJS, 'statusLines');
  assert.match(s, /if \(!ov \|\| !ov\.on \|\| typeof ov\.on !== "object"\) return;/);
  assert.match(p, /if \(!\(key in liveOn\)\) return;/, 'an unknown key shows nothing');
  assert.match(p, /h\("a", \{ cls: "au-ref-go", href: "#automations", text: "Change in Automations" \}\)/);
  assert.match(p, /t === "H3" \|\| t === "LEGEND"/);
  assert.match(p, /p\.textContent = on \? "On" : "Off";/);
  const go = fnSrc(AJS, 'goAutomations');
  assert.match(go, /location\.hash = "#automations"/);
  assert.match(go, /new HashChangeEvent\("hashchange"\)/);
  assert.match(rd('public/control-split.js'), /addEventListener\("hashchange"/, 'the Settings page follows the hash');
  assert.match(ACSS, /\.au-ref \.au-state\.au-on\{/);
});
t('2d read-only: the status code never saves; a switch in the list repaints the pills', () => {
  for (const f of ['statusPaint', 'statusLines', 'statusSet', 'goAutomations']) assert.doesNotMatch(fnSrc(AJS, f), /switchOn|\.save\(|rpc\(/);
  assert.match(fnSrc(AJS, 'init'), /var onSw = function \(key, on\) \{ statusSet\(key, on\);/);
});
t('2e status line in a DOM-less sandbox: paints On / Off from the overview, skips unknown keys, nothing without an overview (vm)', () => {
  // a tiny fake DOM, just enough for h(), querySelectorAll("[data-au-key]") and insertBefore
  function El(tag) { this.tagName = tag.toUpperCase(); this.children = []; this.attrs = {}; this.className = ''; this.textContent = ''; this.listeners = {};
    const self = this; this.classList = { contains: (c) => self.className.split(' ').includes(c), add() {}, remove() {}, toggle() {} }; }
  El.prototype.setAttribute = function (k, v) { this.attrs[k] = String(v); };
  El.prototype.getAttribute = function (k) { return k in this.attrs ? this.attrs[k] : null; };
  El.prototype.appendChild = function (c) { if (typeof c === 'object') { this.children.push(c); c.parentNode = this; } return c; };
  El.prototype.insertBefore = function (c, ref) { const i = ref ? this.children.indexOf(ref) : -1; if (i < 0) this.children.push(c); else this.children.splice(i, 0, c); c.parentNode = this; return c; };
  El.prototype.addEventListener = function (e, f) { this.listeners[e] = f; };
  Object.defineProperty(El.prototype, 'firstChild', { get() { return this.children[0] || null; } });
  Object.defineProperty(El.prototype, 'nextSibling', { get() { const s = this.parentNode.children; return s[s.indexOf(this) + 1] || null; } });
  const fs = new El('fieldset'); fs.setAttribute('data-au-key', 'pay_reminders'); fs.appendChild(new El('legend'));
  const card = new El('div'); card.setAttribute('data-au-key', 'event_reminders'); card.appendChild(new El('h3'));
  const odd = new El('div'); odd.setAttribute('data-au-key', 'not_a_key');
  const document = { readyState: 'complete', createElement: (t) => new El(t), createTextNode: (x) => ({ text: x }),
    getElementById: () => null, body: new El('body'), querySelectorAll: (s) => (s === '[data-au-key]' ? [fs, card, odd] : []) };
  const ctx = { window: null, document, location: { hash: '' }, setTimeout };
  ctx.window = ctx; vm.runInNewContext(AJS, ctx);
  ctx.HelmAutomations.statusLines({ on: { pay_reminders: true, event_reminders: false } });
  const line = (b) => b.children.find((c) => c.className === 'au-ref');
  assert.equal(line(fs).children[0].textContent, 'On'); assert.equal(fs.children.indexOf(line(fs)), 1, 'right under the legend');
  assert.equal(line(card).children[0].textContent, 'Off'); assert.equal(line(card).children[1].textContent, 'Change in Automations');
  assert.equal(line(odd), undefined, 'unknown key: nothing');
  ctx.HelmAutomations.statusLines(null);
  assert.equal(fs.children.length, 2, 'no overview: nothing added, nothing removed');
});

// ---------------------------------------------------------------- 3 chat files layout
t('3a Chat files: one-line label above a ~220px select (own row, not the 3-column grid); full width on phones', () => {
  assert.match(CTL, /<div class="fld cfr-row"><label for="cfr_days">Automatically delete chat files older than<\/label>\s+<select id="cfr_days">/);
  assert.doesNotMatch(CTL, /<div class="grid">\s+<div class="fld"><label for="cfr_days">/);
  assert.match(CSPL, /#cfrCard \.cfr-row label\{white-space:nowrap;margin:0\}/);
  assert.match(CSPL, /#app #cfrCard \.cfr-row select,#cfrCard \.cfr-row select\{width:220px;max-width:100%;/);
  assert.match(CSPL, /@media \(max-width:560px\)\{\s+#cfrCard \.cfr-row\{align-items:stretch\}\s+#cfrCard \.cfr-row label\{white-space:normal\}\s+#app #cfrCard \.cfr-row select,#cfrCard \.cfr-row select\{width:100%\}/);
});

// ---------------------------------------------------------------- 4 /manual fallback to the old manual
t('4a /manual: new manual while HQ has it on; off (or the call failing) = the OLD manual; no renderer = "coming soon"', () => {
  const boot = fnSrc(MJS, 'boot');
  assert.match(boot, /try \{ st = await BPStore\.manual\.status\(\); \} catch \(e\) \{ st = null; \}\s+if \(!st \|\| !st\.enabled\) \{ await oldManual\(\); return; \}/);
  assert.match(fnSrc(MJS, 'openChapter'), /if \(\/manual_off\|not available\/i\.test\(hint\)\) \{ oldManual\(\); return; \}/);
  assert.match(fnSrc(MJS, 'oldManual'), /if \(!O \|\| typeof O\.render !== "function"\) \{ comingSoon\(\); return; \}\s+return O\.render\(\);/);
  assert.match(MHTML, /<script src="manual-old\.js\?v=\d+"><\/script>\n<script src="manual\.js\?v=\d+"><\/script>/, 'the old renderer loads first');
  assert.match(MHTML, /<div id="mOld" hidden><\/div>/);
});
t('4b the old renderer is the pre-R284 one: private bucket, signed screenshot URLs, sanitised, per-role, "isn\'t available yet"', () => {
  // The pre-R284 manual.js is read from git history when it is there (the dev repo). The live repo gets one
  // squashed release commit without that history, so the byte-for-byte comparison is skipped there.
  let pre = null;
  try { pre = execFileSync('git', ['show', '69b90abc0^:public/manual.js'], { cwd: new URL('..', import.meta.url).pathname, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); } catch (e) { pre = null; }
  if (pre) {
    for (const f of ['sanitize', 'chapterRun', 'filterForRole']) assert.equal(fnSrc(MOLD, f), fnSrc(pre, f), f + ' unchanged');
    assert.equal(fnSrc(MOLD, '__helmAdoptCss'), fnSrc(pre, '__helmAdoptCss'));
  }
  const r = fnSrc(MOLD, 'render');
  assert.match(r, /res = await BPStore\.manual\.load\(3600\);/);
  assert.match(r, /state\("The manual isn't available yet", "Your studio's copy of the Helm user manual hasn't been published\. Please check back soon, or ask your studio admin\."/);
  assert.match(r, /res\.files\["screenshots\/" \+ name\]/);
  assert.match(r, /img\.setAttribute\("referrerpolicy", "no-referrer"\)/);
  assert.ok(r.indexOf('sanitize(doc)') < r.indexOf('host.appendChild(document.importNode'), 'sanitised before it is shown');
  assert.ok(!/innerHTML/.test(MOLD), 'no innerHTML sinks');
  assert.match(rd('public/store-api.js'), /const \{ data: d, error \} = await b\.download\("USER-MANUAL\.html"\);/);
});
t('4c watermark / no print / copy note stay with the NEW manual only', () => {
  assert.doesNotMatch(MOLD, /paintWatermark|watchWatermark|onCopy|addEventListener\("copy"/);
  assert.match(MOLD, /document\.body\.classList\.add\("mold"\)/);
  const pr = MCSS.slice(MCSS.indexOf('@media print'));
  assert.match(pr, /body:not\(\.mold\)>\*:not\(\.mprintoff\)\{display:none!important\}/);
  assert.match(pr, /body:not\(\.mold\) \.mprintoff\{display:block!important/);
  assert.match(MCSS, /#mOld \[hidden\]\{display:none!important\}/);
  // the new manual still watermarks + blocks copy
  assert.match(fnSrc(MJS, 'openChapter'), /paintWatermark\(\); watchWatermark\(\);/);
  assert.match(fnSrc(MJS, 'boot'), /document\.addEventListener\("copy", onCopy\);/);
});
t('4d "User manual" links show again as before R284 (profile menu, Settings Help, search, tour texts) with config "hq"', () => {
  const ctx = { window: {}, location: { hostname: 'helm.events' } };
  vm.runInNewContext(rd('public/config.js'), ctx);
  assert.equal(ctx.window.HELM_FEATURES.manual, 'hq');
  for (const r of ['admin', 'sales', 'crew']) assert.equal(ctx.window.helmManualFor(r), true, r);
  assert.match(rd('public/auth-ui.js'), /if \(manualFlag === true \|\| manualFlag === "hq" \|\| \(manualFlag === "admin" && role === "admin"\)\)\n\s+items\.push\(\{ id: "manual", label: "User manual", href: "manual\.html", newTab: true \}\);/);
  assert.match(rd('public/control-split.js'), /if\(f===true\|\|f==="hq"\)\{ aside\.appendChild\(help\); return; \}/);
  assert.match(rd('public/search-catalog.js'), /if \(g\.feature === "manual" && features && features\.manual === "hq"\) return Promise\.resolve\(true\);/);
});
t('4e html-sinks allowlist: the old renderer\'s DOMParser input is reviewed', () => {
  const a = JSON.parse(rd('scripts/html-sinks-allowlist.json'));
  const list = a.sites;
  assert.ok(list.some((x) => x.file === 'public/manual-old.js' && x.expr === 'res.html'));
});
t('4f page tours: the reminders On / Off line + the enquiry card switch are explained', () => {
  const PT = rd('public/page-tours.js');
  assert.match(PT, /\{ sel: "\.au-ref", title: "On or off\?", desc: "[^"]*Change in Automations[^"]*" \}/);
  assert.match(PT, /\{ sel: "#enqCard", title: "Enquiry form", desc: "[^"]*Turn on form\." \}/);
});
console.log(`\nr287-settings-ux-manual-fallback: ${n} passed`);
