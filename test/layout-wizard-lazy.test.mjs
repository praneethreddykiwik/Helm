// R317 (builder speed): layout-wizard.js (~85 KB) leaves builder.html's load path. builder.html keeps its tag as an inert
// <script type="text/plain" data-lazy-wizard> placeholder; builder.js's lazyWizard stand-in blocks the other Create layout
// handlers exactly as the wizard does, loads the file on the first click (busy cursor, retry after a failure) and opens
// the wizard once. builder-3d.js loads it beside three-boot so the event rules (flowers on stages) are there for 3D.
// Driven through a tiny fake DOM.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { buildTry } from '../scripts/gen-try.mjs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ✓ ' + name); };
const tick = () => new Promise((r) => setTimeout(r, 5));
const HTML = rd('public/builder.html'), BJS = rd('public/builder.js'), B3D = rd('public/builder-3d.js');
const a = BJS.indexOf('(function lazyWizard(){'), z = BJS.indexOf('(function wireEmptyState(){');
assert.ok(a > 0 && z > a, 'lazyWizard sits right before wireEmptyState');
const STUB = BJS.slice(a, z);

function env({ tag: tag0 = true, fail = 0 } = {}) {
  let tag = tag0 === 'late' ? 'late-pending' : tag0;
  const injected = [], opens = [], classic = [], cls = new Set();
  let failLeft = fail, mounted = false;
  const mk = (id) => ({ id, ls: [], addEventListener(k, f, cap) { this.ls.push([k, f, cap]); },
    fire() { const ev = { stopped: false, stopImmediatePropagation() { this.stopped = true; } }; this.ls.filter((l) => l[0] === 'click').forEach((l) => l[1](ev)); return ev; } });
  const btns = { customBtn: mk('customBtn'), es_custom: mk('es_custom') };
  const G = { setTimeout, Promise, openCustomModal: () => classic.push(1) };
  const doc = { readyState: 'complete', documentElement: { classList: { add: (c) => cls.add(c), remove: (c) => cls.delete(c) } },
    querySelector: (s) => (s === 'script[data-lazy-wizard]' && tag && tag !== 'late-pending' ? { getAttribute: (k) => (k === 'src' ? 'layout-wizard.js?v=22' : null) } : null),
    getElementById: (id) => (id === 'wizModal' ? (mounted ? {} : null) : btns[id] || null),
    createElement: () => ({ remove() {} }), addEventListener() {} };
  doc.head = { appendChild(s) {
    injected.push(s.src);
    setTimeout(() => {
      if (failLeft > 0) { failLeft--; s.onerror(); return; }
      G.HelmWizard = { allowsGroup: () => true, _ui: { open: (e) => opens.push(e.currentTarget.id) } }; mounted = true; s.onload();
    }, 1);
  } };
  G.document = doc; G.window = G;
  vm.runInNewContext(STUB, G);
  return { G, btns, injected, opens, classic, cls, late: () => { tag = true; } };
}

await t('builder.html: inert placeholder in the old slot, same ?v= pin, CSS stays eager', () => {
  assert.match(HTML, /<script src="walkthrough-boot\.js\?v=\d+" data-wt-src="walkthrough\.js\?v=\d+"><\/script>\n<script type="text\/plain" data-lazy-wizard src="layout-wizard\.js\?v=22"><\/script>\n<script src="fullscreen\.js/);
  assert.doesNotMatch(HTML, /<script src="layout-wizard\.js/);
  assert.match(HTML, /<link rel="stylesheet" href="layout-wizard\.css\?v=\d+">/);
  assert.match(rd('public/layout-wizard.css'), /html\.lw-loading,html\.lw-loading \*\{cursor:progress!important\}/);
});
await t('try.html still boots the wizard (data-try-boot); capture.html has none', () => {
  const tr = buildTry(HTML);
  assert.match(tr, /<script type="text\/plain" data-try-boot src="layout-wizard\.js\?v=22"><\/script>/);
  assert.doesNotMatch(tr, /data-lazy-wizard/);
  assert.doesNotMatch(rd('public/capture.html'), /layout-wizard/);
});
await t('no placeholder (capture / try): a click passes straight through, ensure() just reports', async () => {
  const e = env({ tag: false });
  const ev = e.btns.customBtn.fire(); await tick();
  assert.equal(ev.stopped, false); assert.equal(e.injected.length, 0); assert.equal(e.classic.length, 0);
  assert.equal(await e.G.HelmLazyWizard.ensure(), false); assert.equal(e.injected.length, 0);
});
await t('R317 real page order: builder.js runs BEFORE the browser has read the placeholder - the first click still loads the wizard', async () => {
  const e = env({ tag: 'late' });
  e.late(); const ev = e.btns.customBtn.fire(); await tick(); await tick();
  assert.equal(ev.stopped, true); assert.deepEqual(e.injected, ['/layout-wizard.js?v=22']); assert.deepEqual(e.opens, ['customBtn']);
});
await t('load: nothing fetched; capture-phase stub on both buttons', () => {
  const e = env();
  assert.equal(e.injected.length, 0);
  for (const b of Object.values(e.btns)) assert.deepEqual(b.ls.map((l) => [l[0], l[2]]), [['click', true]]);
});
await t('first click: blocks other handlers, busy cursor, one fetch on a double click, opens once from that button', async () => {
  const e = env();
  const ev1 = e.btns.customBtn.fire(), ev2 = e.btns.customBtn.fire();
  assert.ok(ev1.stopped && ev2.stopped); assert.ok(e.cls.has('lw-loading')); assert.deepEqual(e.injected, ['/layout-wizard.js?v=22']);
  await tick(); await tick();
  assert.deepEqual(e.opens, ['customBtn']); assert.ok(!e.cls.has('lw-loading')); assert.equal(e.classic.length, 0);
  const ev3 = e.btns.es_custom.fire();   // mounted: the wizard's own listener takes over
  assert.equal(ev3.stopped, false); await tick(); assert.deepEqual(e.opens, ['customBtn']); assert.equal(e.injected.length, 1);
});
await t('3D warm-up (ensure) then a click: no second fetch, the wizard handles it', async () => {
  const e = env();
  assert.equal(await e.G.HelmLazyWizard.ensure(), true);
  const ev = e.btns.customBtn.fire(); assert.equal(ev.stopped, false); assert.equal(e.injected.length, 1);
});
await t('failed load: classic dialog, cursor back, next click retries and opens the wizard', async () => {
  const e = env({ fail: 1 });
  e.btns.es_custom.fire(); await tick(); await tick();
  assert.equal(e.classic.length, 1); assert.equal(e.opens.length, 0); assert.ok(!e.cls.has('lw-loading'));
  e.btns.es_custom.fire(); await tick(); await tick();
  assert.deepEqual(e.opens, ['es_custom']); assert.equal(e.injected.length, 2);
});
await t('builder-3d.js loads the wizard beside three-boot (flower rules ready for the first 3D build)', () => {
  assert.match(B3D, /const wz = window\.HelmLazyWizard \? window\.HelmLazyWizard\.ensure\(\)\.catch\(\(\)=>false\) : null;\n\s*const mod = await import\(THREE_BOOT\);\n\s*if\(wz\) await wz;/);
  assert.equal(B3D.split('window.HelmWizard').length - 1, 1, 'gen-floor-view expects exactly one window.HelmWizard');
});
console.log('\nlayout-wizard-lazy: ' + n + ' passed.');
