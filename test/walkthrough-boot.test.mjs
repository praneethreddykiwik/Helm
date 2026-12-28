// R317 (builder speed): walkthrough.js leaves builder.html's load path. walkthrough-boot.js mounts the same Explore
// controls / floating button / overlay shell at load and a stand-in HelmWalkthrough._ui; the first use loads
// walkthrough.js, which takes those elements over (nothing built or mounted twice). Driven through a tiny fake DOM.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let checks = 0;
const ok = (c, m) => { assert.ok(c, m); checks++; };

function env() {
  class El {
    constructor(tag) { this.tagName = String(tag).toUpperCase(); this.children = []; this.attrs = {}; this.listeners = {}; this.style = {}; this.hidden = false; this.className = ''; this.textContent = ''; this.parent = null; this.dataset = {}; this.isConnected = true; this.offsetParent = {}; this.value = ''; this.id = ''; }
    get classList() { const self = this; const list = () => self.className.split(/\s+/).filter(Boolean);
      return { add: (...c) => { self.className = [...new Set([...list(), ...c])].join(' '); }, remove: (...c) => { self.className = list().filter((x) => !c.includes(x)).join(' '); },
        toggle: (c, on) => { const has = list().includes(c); const want = on == null ? !has : !!on; if (want) self.classList.add(c); else self.classList.remove(c); return want; }, contains: (c) => list().includes(c) }; }
    setAttribute(k, v) { this.attrs[k] = String(v); } getAttribute(k) { return this.attrs[k] ?? null; } removeAttribute(k) { delete this.attrs[k]; }
    append(...c) { for (const x of c) { if (x && typeof x === 'object') { x.parent = this; this.children.push(x); } } }
    prepend(...c) { for (const x of c.reverse()) { x.parent = this; this.children.unshift(x); } }
    appendChild(x) { this.append(x); return x; } remove() { if (this.parent) this.parent.children = this.parent.children.filter((y) => y !== this); this.parent = null; }
    replaceChildren(...c) { this.children = []; this.append(...c); }
    addEventListener(t, f) { (this.listeners[t] = this.listeners[t] || []).push(f); }
    click() { (this.listeners.click || []).forEach((f) => f({ target: this })); }
    matches(sel) { sel = sel.trim(); if (sel.startsWith('.')) return this.classList.contains(sel.slice(1)); if (sel.startsWith('#')) return this.id === sel.slice(1); return this.tagName === sel.toUpperCase(); }
    closest(sel) { let e = this; while (e) { if (e.matches && e.matches(sel)) return e; e = e.parent; } return null; }
    contains(x) { while (x) { if (x === this) return true; x = x.parent; } return false; }
    all() { return this.children.flatMap((c) => [c, ...c.all()]); }
    querySelectorAll(sel) { return this.all().filter((e) => e.matches(sel.split(' ').pop())); } querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
    getBoundingClientRect() { return { top: 0, left: 0, right: 0, bottom: 0, width: 0, height: 0 }; } focus() { doc.activeElement = this; }
  }
  const html = new El('html'), head = new El('head'), body = new El('body');
  html.append(head, body);
  const vp = new El('div'); vp.className = 'viewport'; const stack = new El('div'); stack.id = 'fabStack'; const slot = new El('div'); slot.id = 'viewMenuSlot';
  const other = new El('button'); other.className = 'fs-fab'; stack.append(other);
  body.append(slot, vp); vp.append(stack);
  const byId = (id) => html.all().find((e) => e.id === id) || null;
  const scriptTag = new El('script'); scriptTag.attrs['data-wt-src'] = 'walkthrough.js?v=99';
  const doc = { readyState: 'complete', documentElement: html, head, body, hidden: false, activeElement: body, currentScript: scriptTag,
    createElement: (t) => new El(t), getElementById: byId, querySelector: (s) => (s === '.viewport' ? vp : s.startsWith('meta') ? null : html.querySelector(s)),
    querySelectorAll: (s) => html.querySelectorAll(s), addEventListener() {} };
  const evening = { on: false };
  const win = { document: doc, location: { search: '' }, localStorage: { getItem: () => null, setItem() {} }, performance: { now: () => 0 }, addEventListener() {},
    matchMedia: () => ({ matches: true }), requestAnimationFrame: () => 0, cancelAnimationFrame() {},
    __helm3D: { isActive: () => true, getView: () => ({ pos: [0, 100, 100], target: [0, 0, 0], fov: 48, aspect: 1.6 }), setView() {}, setEvening: (on) => (evening.on = on), isEvening: () => evening.on } };
  const cx = { window: win, setTimeout, clearTimeout, URLSearchParams, console }; vm.createContext(cx);
  return { cx, win, doc, html, head, slot, vp, stack, other, evening };
}

const boot = rd('public/walkthrough-boot.js'), full = rd('public/walkthrough.js');
ok(!/innerHTML|insertAdjacentHTML/.test(boot), 'no innerHTML in the stand-in');
ok(/helm-capture/.test(boot), 'the stand-in is inert inside the capture host');

{ // a load that works: same controls at page load, the real file takes them over on the first click
  const E = env();
  vm.runInContext(boot, E.cx);
  const W = () => E.win.HelmWalkthrough;
  ok(W()._ui.__stub === true && typeof W()._ui.start === 'function', 'stand-in _ui.start (the phone rail Walk button shows)');
  ok(Array.isArray(W().eveningLightPoints()) && W().eveningLightPoints().length === 0, 'stand-in eveningLightPoints never throws');
  ok(W()._ui.viewFor(16 / 9) === null && W()._ui.state() === null, 'no walk running: viewFor / state are null');
  const field = E.slot.children[0];
  ok(field && field.className === 'field wt-field tm-group', 'Explore field mounted first in the View menu slot');
  const btns = field.children[1].children;
  ok(btns.map((b) => b.textContent).join('|') === '⌾ Walkthrough|↗ Overview|▧ Floor plan|☾ Evening|Labels off', 'same buttons, same order');
  ok(btns.every((b) => b.attrs.role === 'menuitem' && b.type === 'button'), 'menu items');
  ok(btns[0].id === 'wtStart' && field.children[0].id === 'wtLbl' && btns[3].attrs['aria-pressed'] === 'false' && btns[4].attrs['aria-pressed'] === 'false', 'ids + pressed state');
  ok(E.stack.children[0].className === 'wt-fab' && E.stack.children[1] === E.other && E.stack.children[0].hidden === true, 'fab prepended to the stack, hidden');
  const ov = E.vp.children.find((c) => c.className === 'wt-overlay');
  ok(ov && ov.hidden && ov.attrs.role === 'region' && ov.children.length === 0, 'empty, hidden overlay shell in the viewport');
  ok(!E.head.children.length, 'walkthrough.js is not fetched at load');
  // first click: loads walkthrough.js?v= from data-wt-src, busy cursor meanwhile
  E.doc.activeElement = btns[0];
  btns[0].click();
  const sc = E.head.children[0];
  ok(sc && sc.src === '/walkthrough.js?v=99', 'first click loads walkthrough.js (version from data-wt-src)');
  ok(E.html.classList.contains('wt-loading') && field.children[1].attrs['aria-busy'] === 'true', 'busy cursor + aria-busy while loading');
  btns[3].click();
  ok(E.head.children.length === 1, 'one fetch for any number of clicks');
  vm.runInContext(full, E.cx); sc.onload();
  await new Promise((r) => setTimeout(r, 0)); await new Promise((r) => setTimeout(r, 0));
  ok(!E.html.classList.contains('wt-loading') && field.children[1].attrs['aria-busy'] == null, 'busy cursor cleared');
  ok(!W()._ui.__stub && typeof W()._ui.go === 'function' && typeof W().walkthroughStops === 'function', 'the real engine + UI replaced the stand-in');
  ok(E.html.all().filter((e) => e.id === 'wtStart').length === 1 && E.html.all().filter((e) => e.className && e.className.includes('wt-fab')).length === 1 &&
     E.html.all().filter((e) => e.className && e.className.includes('wt-field')).length === 1, 'nothing mounted twice');
  ok(ov.children.length === 3 && ov.children[1].className.includes('wt-card'), 'the overlay shell got the zone list, card and live region');
  ok(btns[3].attrs['aria-pressed'] === 'true' && E.evening.on === true, 'the Evening click made during the load ran on the real preset (pressed state on the stand-in button)');
  await W()._ui.preset('evening'); ok(btns[3].attrs['aria-pressed'] === 'false', 'later presets flip the same button');
}
{ // a failed load: no stuck busy cursor, the next click tries again
  const E = env();
  vm.runInContext(boot, E.cx);
  const btn = E.slot.children[0].children[1].children[1];
  btn.click(); const sc = E.head.children[0]; sc.onerror();
  await new Promise((r) => setTimeout(r, 0));
  ok(!E.html.classList.contains('wt-loading') && E.head.children.length === 0, 'failed load: busy cursor cleared, tag removed');
  btn.click(); ok(E.head.children.length === 1, 'the next click retries');
}
{ // without the stand-in (try.html, the other tests) walkthrough.js still builds + mounts everything itself
  const E = env();
  vm.runInContext(full, E.cx);
  ok(E.slot.children[0] && E.slot.children[0].className.includes('wt-field') && E.stack.children[0].className === 'wt-fab', 'no stand-in: walkthrough.js mounts its own controls');
}
console.log(`walkthrough-boot: ${checks} checks passed`);
