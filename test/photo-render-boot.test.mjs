// R317 (builder speed): photo-render-prompt.js + photo-render-ui.js leave builder.html's load path. builder.html keeps
// them as inert text/plain placeholders and loads photo-render-boot.js, which sets the same trial tooltip at load and,
// on the first Render click, loads both files in order (busy cursor meanwhile, retry after a failure) and opens the
// dialog once. Driven through a tiny fake DOM.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { buildTry } from '../scripts/gen-try.mjs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ✓ ' + name); };
const BOOT = rd('public/photo-render-boot.js'), UI = rd('public/photo-render-ui.js'), HTML = rd('public/builder.html');
const tick = () => new Promise((r) => setTimeout(r, 5));

function env({ trial = false, fail = 0 } = {}) {
  const listeners = {}, injected = [];
  const style = {}, rootClasses = new Set(trial ? ['helm-trial'] : []);
  const btn = { title: 'Ultra-realistic photo of this plan (AI photograph)', dataset: {}, style: {}, attrs: {}, ls: {},
    addEventListener(k, f) { (this.ls[k] = this.ls[k] || []).push(f); },
    setAttribute(k, v) { this.attrs[k] = String(v); }, removeAttribute(k) { delete this.attrs[k]; },
    fire(k) { (this.ls[k] || []).slice().forEach((f) => f({})); } };
  const tags = ['photo-render-prompt.js?v=13', 'photo-render-ui.js?v=15'].map((src) => ({ getAttribute: (k) => (k === 'src' ? src : null) }));
  const opens = [], toasts = [];
  let failLeft = fail;
  const G = { setTimeout, Promise, Error, Array, MutationObserver: class { observe() {} },
    addEventListener(k, f) { (listeners[k] = listeners[k] || []).push(f); },
    BPUI: { toast: (m, o) => toasts.push([m, o]) } };
  const doc = { readyState: 'complete', documentElement: { style, classList: { contains: (c) => rootClasses.has(c) } },
    querySelector: (s) => (s === '#viewSeg [data-v="render"]' ? btn : null),
    querySelectorAll: (s) => (s === 'script[type="text/plain"][data-lazy="photo-render"]' ? tags : []),
    createElement: () => ({ remove() {} }), addEventListener() {} };
  doc.head = { appendChild(s) {
    injected.push(s.src);
    setTimeout(() => {
      if (failLeft > 0) { failLeft--; s.onerror(); return; }
      if (/photo-render-ui/.test(s.src)) G.HelmPhotoRenderUI = { open: () => opens.push(1) };
      if (/photo-render-prompt/.test(s.src)) G.HelmPhotoPrompt = {};
      s.onload();
    }, 1);
  } };
  G.document = doc; G.window = G;
  vm.runInNewContext(BOOT, G);
  return { G, btn, style, injected, opens, toasts, listeners, rootClasses };
}

await t('builder.html: placeholders (never fetched) + the boot script in the old slot, same ?v= pins', () => {
  assert.match(HTML, /<script type="text\/plain" data-lazy="photo-render" src="photo-render-prompt\.js\?v=13"><\/script>\n<script type="text\/plain" data-lazy="photo-render" src="photo-render-ui\.js\?v=16"><\/script>\n<script src="photo-render-boot\.js\?v=1"><\/script>/);
  assert.doesNotMatch(HTML, /<script src="photo-render-(prompt|ui)\.js/);
});
await t('trial tooltip text is identical in the boot and in photo-render-ui.js', () => {
  const s = /'(Realistic 3D look of this plan \(AI photos come with a paid plan\))'/;
  assert.equal(BOOT.match(s)[1], UI.match(s)[1]);
});
await t('try.html (gen-try) has no photo-render scripts at all', () => {
  assert.doesNotMatch(buildTry(HTML).replace(/<!--[\s\S]*?-->/g, ''), /photo-render/);
});
await t('load: paid tooltip kept, trial tooltip swapped, nothing fetched', () => {
  const a = env(); assert.equal(a.btn.title, 'Ultra-realistic photo of this plan (AI photograph)'); assert.equal(a.injected.length, 0);
  const b = env({ trial: true }); assert.equal(b.btn.title, 'Realistic 3D look of this plan (AI photos come with a paid plan)');
  assert.equal(b.btn.dataset.paidTitle, 'Ultra-realistic photo of this plan (AI photograph)');
  b.rootClasses.delete('helm-trial'); b.listeners['helm:trial'][0]();
  assert.equal(b.btn.title, 'Ultra-realistic photo of this plan (AI photograph)');
});
await t('first click: loads prompt then ui (in order), busy cursor, opens once; later clicks left to the ui', async () => {
  const e = env();
  e.btn.fire('click'); e.btn.fire('click');   // double click while loading: one load, one open
  assert.equal(e.style.cursor, 'progress'); assert.equal(e.btn.attrs['aria-busy'], 'true');
  assert.deepEqual(e.injected, ['/photo-render-prompt.js?v=13', '/photo-render-ui.js?v=15']);
  await tick(); await tick();
  assert.equal(e.opens.length, 1); assert.equal(e.style.cursor, ''); assert.equal(e.btn.attrs['aria-busy'], undefined);
  e.btn.fire('click'); await tick();
  assert.equal(e.opens.length, 1); assert.equal(e.injected.length, 2);
});
await t('hover warms up; the click after it opens without a second fetch', async () => {
  const e = env(); e.btn.fire('pointerenter'); assert.equal(e.injected.length, 2);
  e.btn.fire('click'); await tick(); await tick();
  assert.equal(e.opens.length, 1); assert.equal(e.injected.length, 2);
});
await t('failed load: error toast, cursor back, next click retries and opens', async () => {
  const e = env({ fail: 2 });
  e.btn.fire('click'); await tick(); await tick();
  assert.equal(e.opens.length, 0); assert.equal(e.toasts.length, 1); assert.equal(e.toasts[0][1].type, 'err'); assert.equal(e.style.cursor, '');
  e.btn.fire('click'); await tick(); await tick();
  assert.equal(e.opens.length, 1); assert.equal(e.injected.length, 4);
});
console.log('\nphoto-render-boot: ' + n + ' passed.');
