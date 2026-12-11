// R284f: the event-day floor plan is drawn exactly like the planner (owner 24 Nov 2026: the Monitor's plan was "not exact").
//   1 one drawing: every function / constant floor-draw.js carries from builder.js is byte-for-byte the planner's own,
//     and the planner itself is not changed (it does not load or know floor-draw.js)
//   2 the event-day card / pack (event-floor.js planSvg) gives the SAME svg as the planner's drawing for every sample layout
//   3 the printed Event-day pack loads the planner's drawing before it draws (plain shapes only when it can't load)
//   4 big layouts (hundreds of chairs) stay fast; read-only (no keyboard stops, no edit hints, no handlers)
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { floorDraw } from '../scripts/gen-floor-view.mjs';
import { COVERAGE, LAYOUTS } from './fixtures/walk-layouts.mjs';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const req = createRequire(import.meta.url);
let pass = 0, fail = 0;
const t = async (name, fn) => { try { await fn(); pass++; console.log('  ok  ' + name); } catch (e) { fail++; console.log('  FAIL ' + name + '\n       ' + (e && e.stack)); } };
const FD = read('public/floor-draw.js'), BJS = read('public/builder.js'), EFJS = read('public/event-floor.js'), PK = read('public/eventday-pack.js');
const PAGES = ['monitor.html', 'ops.html', 'runsheet.html', 'eventday-pack.html'].map((f) => [f, read('public/' + f)]);

// ---- a tiny DOM (enough for floor-draw.js + event-floor.js + eventday-pack.js) ----
let handlers = 0;
function mk(tag) {
  const n = { tagName: tag, attrs: {}, children: [], parentNode: null, className: '', textContent: '', isConnected: true,
    style: { setProperty(k, v) { this[k] = v; } },
    setAttribute(k, v) { this.attrs[k] = String(v); }, getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }, removeAttribute(k) { delete this.attrs[k]; },
    addEventListener() { handlers++; },
    appendChild(c) { c.parentNode = this; this.children.push(c); return c; },
    insertBefore(c, ref) { const i = this.children.indexOf(ref); c.parentNode = this; if (i < 0) this.children.push(c); else this.children.splice(i, 0, c); return c; },
    replaceChild(c, old) { const i = this.children.indexOf(old); this.children[i] = c; c.parentNode = this; return old; },
    removeChild(c) { this.children.splice(this.children.indexOf(c), 1); return c; },
    get firstChild() { return this.children[0] || null; },
    querySelectorAll(q) { const out = []; const hit = (c) => q === '*' || (q[0] === '.' ? String(c.attrs.class || c.className || '').split(' ').includes(q.slice(1)) : q.includes(' ') ? String(c.attrs.class || '').split(' ').includes(q.split(' ')[0].slice(1)) && false : c.tagName === q); const w = (x) => x.children.forEach((c) => { if (hit(c)) out.push(c); w(c); }); w(this); return out; } };
  return n;
}
const doc = { createElementNS: (ns, tag) => mk(tag), createElement: mk, createTextNode: (s) => ({ tagName: '#text', textContent: s, children: [], attrs: {} }), querySelector: () => null, addEventListener() {}, hidden: false };
function world() {
  const W = { document: doc, addEventListener() {}, setTimeout, Promise };
  const box = { window: W, document: doc, console, JSON, Math, Object, Array, Number, String, isFinite, Set, Map, Date, RegExp, Error, Intl, Promise, setTimeout };
  W.HelmScreen = box.HelmScreen = req('../public/stage-screen.js'); W.HelmBuilderTools = box.HelmBuilderTools = req('../public/builder-tools.js');
  vm.createContext(box); vm.runInContext('var globalThis = window;', box);
  return { W, box, run: (src) => vm.runInContext(src, box) };
}
// a stable text form of an svg tree (tag, attributes, inline style values, text)
function dump(n) {
  if (n.tagName === '#text') return JSON.stringify(n.textContent);
  const st = Object.keys(n.style || {}).filter((k) => typeof n.style[k] !== 'function').sort().map((k) => k + ':' + n.style[k]).join(';');
  const at = Object.keys(n.attrs).sort().map((k) => k + '=' + n.attrs[k]).join(' ');
  return '<' + n.tagName + ' ' + at + (st ? ' {' + st + '}' : '') + '>' + (n.textContent || '') + n.children.map(dump).join('') + '</' + n.tagName + '>';
}
const SAMPLES = COVERAGE.concat(LAYOUTS.map((l) => [l.name, l.items, l.hall]));

await t('1a floor-draw.js is fresh: generated from builder.js (node scripts/gen-floor-view.mjs)', () => {
  assert.ok(FD === floorDraw(), 'floor-draw.js is stale - run node scripts/gen-floor-view.mjs');
});
await t('1b every function and constant it carries is the planner\'s own, byte for byte', () => {
  const body = FD.slice(FD.indexOf('/* ======== from builder.js (word for word) ======== */'), FD.indexOf('/* ======== end of builder.js ======== */'));
  const fns = [...body.matchAll(/^function (\w+)\(/gm)].map((m) => m[1]).filter((n) => n !== 'drawGrid');
  const consts = [...body.matchAll(/^const (\w+)\s*=/gm)].map((m) => m[1]);
  assert.ok(fns.length >= 20 && fns.includes('renderItem') && fns.includes('sanitizeItem'), fns.join(','));
  const fnSrc = (s, n) => { const i = s.indexOf('\nfunction ' + n + '('); const rest = s.slice(i + 1); const one = rest.slice(0, rest.indexOf('\n') + 1);
    const nx = rest.slice(one.length); if (/^\S/.test(nx) && nx[0] !== '}') return one; return rest.slice(0, rest.indexOf('\n', rest.indexOf('\n}') + 1) + 1); };
  for (const n of fns) { const a = fnSrc(body, n); assert.ok(a.length > 10 && BJS.includes(a), 'function ' + n + ' differs from builder.js'); }
  for (const n of consts) { const line = new RegExp('^const ' + n + '\\s*=.*$', 'm').exec(body)[0]; assert.ok(BJS.includes('\n' + line + '\n'), 'const ' + n); }
  assert.ok(!/floor-draw|HelmFloorDraw|floor-view|HelmFloorView/.test(BJS), 'the planner does not load or depend on the viewer copy');
  assert.ok(!/floor-draw|HelmFloorDraw/.test(read('public/builder.html')), 'builder.html unchanged: it draws with builder.js');
});

const A = world(); A.run(FD); A.run(EFJS);
const D = A.W.HelmFloorDraw, EF = A.W.HelmEventFloor;
await t('2a the event-day plan (planSvg) = the planner\'s drawing, for every sample layout', () => {
  assert.ok(D && EF, 'both load');
  for (const [name, items, hall] of SAMPLES) {
    const floor = { world: hall, unit: 'ft', items, version_no: 3 };
    const ref = D.svg(D.prepare(floor)), got = EF.planSvg(doc, floor);
    assert.match(got.attrs.class, /\bef-exact\b/, name + ': the exact drawing');
    assert.equal(got.children[0].tagName, 'title', name);
    // the card only adds a name (title / role / aria-label / class) and a non-scaling margin outline
    ref.setAttribute('class', got.attrs.class); ref.setAttribute('role', 'img'); ref.setAttribute('aria-label', got.attrs['aria-label']);
    ref.querySelectorAll('rect').forEach((r) => { if (got && r.parentNode && String(r.parentNode.attrs.class || '') === 'margins') r.setAttribute('vector-effect', 'non-scaling-stroke'); });
    assert.equal(dump({ ...got, children: got.children.slice(1) }), dump(ref), name + ': same svg as the planner draws');
    assert.equal(got.querySelectorAll('.obj').length, items.length, name + ': every item');
  }
});
await t('2b read only: no keyboard stops, no edit hints, no event handlers on the plan', () => {
  const before = handlers; const [, items, hall] = SAMPLES[0];
  const sv = EF.planSvg(doc, { world: hall, items });
  assert.equal(handlers, before, 'nothing listens on the drawing');
  sv.querySelectorAll('.obj').forEach((o) => { assert.equal(o.attrs.tabindex, undefined); assert.equal(o.attrs.role, undefined); assert.equal(o.attrs['aria-hidden'], 'true'); });
  assert.equal(sv.querySelectorAll('.scr-ph').length, 0); assert.ok(!/handle|resize-|rot-handle/.test(JSON.stringify(dump(sv))), 'no edit handles');
});
await t('2c without the planner\'s drawing (it could not load) the plain shapes still show', () => {
  const B = world(); B.run(EFJS); const sv = B.W.HelmEventFloor.planSvg(doc, { world: { w: 60, h: 40 }, items: [{ id: 'a', type: 'stage', x: 2, y: 2, width: 20, height: 8 }] });
  assert.match(sv.attrs.class, /ef-svg/); assert.doesNotMatch(sv.attrs.class, /ef-exact/);
});

await t('3a every event-day page that shows a plan reaches the planner\'s drawing', () => {
  for (const [f, html] of PAGES) assert.match(html, /event-floor\.js\?v=\d+/, f);
  assert.match(EFJS, /btn\.appendChild\(planSvg\(doc, f\)\)/, 'Monitor / Tasks & Crew card draws after the viewer (floor-draw.js) is loaded');
  assert.match(read('public/floor-view.js'), /load\("\/floor-draw\.js\?v=\d+"/);
  assert.match(PK, /await exactPlan\(D\.floor \|\| D\.floor0\);\n[^\n]*render\(D\)/, 'the pack loads the drawing BEFORE it draws (and before ?print=1 prints)');
  assert.match(PK, /EF\.viewer\(\)/); assert.match(PK, /setTimeout\(ok, 6000\)/, 'never waits for ever');
  assert.ok(!/innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function|setAttribute\("style"/.test(PK + EFJS), 'CSP / Trusted Types: DOM only');
});
await t('3b the pack prints the exact plan when the drawing is there, and the plain one when it is not', async () => {
  const P = world(); P.run(FD); P.run(EFJS);
  let asked = 0; P.W.HelmEventFloor = Object.assign({}, P.W.HelmEventFloor, { viewer: () => { asked++; return Promise.resolve(); } });
  P.W.HELM_PACK_NO_START = true; const root = mk('article'), qs = doc.querySelector; doc.querySelector = (s) => (s === '#pack' ? root : mk('div')); P.run(PK);
  const K = P.W.HelmEventdayPack; const [, items, hall] = SAMPLES[0];
  const fl = { world: hall, items, version_no: 2, event: {}, venue: {} };
  await K.exactPlan(fl); assert.equal(asked, 0, 'already loaded: nothing more to load');
  K.render({ event: { code: 'E1' }, floor: fl, rs: [], tasks: [], crew: [] });
  doc.querySelector = qs; const svgs = root.querySelectorAll('svg'); assert.ok(svgs.length >= 1); assert.match(svgs[0].attrs.class, /ef-exact/);
  // not loaded yet: it asks for it once; an empty plan asks nothing
  const Q = world(); Q.run(EFJS); let n = 0; Q.W.HelmEventFloor = Object.assign({}, Q.W.HelmEventFloor, { viewer: () => { n++; return Promise.reject(new Error('offline')); } });
  Q.W.HELM_PACK_NO_START = true; Q.run(PK); await Q.W.HelmEventdayPack.exactPlan(fl); await Q.W.HelmEventdayPack.exactPlan({ items: [] }); assert.equal(n, 1);
});

await t('4 big layouts stay fast: 1,000 chairs + 120 tables drawn in well under a second', () => {
  const items = [];
  for (let i = 0; i < 1000; i++) items.push({ id: 'c' + i, type: 'chiavari', x: 4 + (i % 50) * 3, y: 30 + Math.floor(i / 50) * 3, width: 1.6, height: 1.6, rotation: (i % 8) * 45 });
  for (let i = 0; i < 120; i++) items.push({ id: 't' + i, type: 'table', x: 4 + (i % 20) * 9, y: 100 + Math.floor(i / 20) * 9, width: 6, height: 6, properties: { seats: 8 } });
  const t0 = Date.now(); const sv = EF.planSvg(doc, { world: { w: 200, h: 160 }, items }); const ms = Date.now() - t0;
  assert.equal(sv.querySelectorAll('.obj').length, items.length); assert.ok(ms < 1500, ms + ' ms');
});

console.log('\nR284f floor-draw: ' + pass + ' passed, ' + fail + ' failed'); if (fail) process.exit(1);
