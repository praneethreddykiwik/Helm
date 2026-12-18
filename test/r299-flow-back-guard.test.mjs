// R299: the quote flow asks before the browser's Back leaves with unsaved work (public/flow-leave-guard.js);
// field messages sit under the whole control; pop-up cards do not repeat or overlap (owner screenshots 15 Dec).
// The guard is run here against a small model of a tab's history (entries, Back, Forward, #hash steps, reload).
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
const require = createRequire(import.meta.url);
const G = require('../public/flow-leave-guard.js');
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ✓ ' + name); };

// ---- a tab: entries = { doc, hash, state }. Entries with the same `doc` are the same page (only the #hash differs).
function tab(start) {
  const T = { entries: (start || []).map((d) => ({ doc: d, hash: '', state: null })), at: 0, listeners: [], unloaded: null, calls: [] };
  T.entries.push({ doc: 'flow', hash: '', state: null }); T.at = T.entries.length - 1;
  const here = () => T.entries[T.at];
  const move = (to) => {
    if (to < 0 || to >= T.entries.length) return;                     // nowhere to go: the browser does nothing
    const from = here(); T.at = to;
    if (here().doc !== from.doc) { T.unloaded = here().doc; return; }  // a different page: this one is gone
    T.listeners.forEach((f) => f());                                   // same page: popstate
  };
  T.history = {
    get state() { return here().state; },
    replaceState(s) { T.calls.push('replace'); here().state = JSON.parse(JSON.stringify(s)); },
    pushState(s) { T.calls.push('push'); T.entries.length = T.at + 1; T.entries.push({ doc: here().doc, hash: here().hash, state: JSON.parse(JSON.stringify(s)) }); T.at++; },
    back() { move(T.at - 1); }, forward() { move(T.at + 1); }, go(d) { move(T.at + d); },
  };
  T.hashTo = (h) => { T.entries.length = T.at + 1; T.entries.push({ doc: here().doc, hash: h, state: null }); T.at++; T.listeners.forEach((f) => f()); };
  T.here = here;
  return T;
}
function setup(start, o) {
  const T = tab(start); const S = { unsaved: false, asked: 0, leave: null, stay: null, fell: 0, timers: [] };
  const g = G.create(Object.assign({ history: T.history, isUnsaved: () => S.unsaved,
    ask: (leave, stay) => { S.asked++; S.leave = leave; S.stay = stay; },
    fallback: () => { S.fell++; }, setTimeout: (f) => { S.timers.push(f); } }, o || {})).init();
  T.listeners.push(() => g.sync());
  return { T, S, g };
}
const mark = (T) => (T.here().state || {})[G.KEY];

t('opening the page numbers its entry and adds nothing to the history', () => {
  const { T, g } = setup(['list']);
  assert.deepEqual(mark(T), { i: 0 }); assert.equal(T.entries.length, 2); assert.deepEqual(g.current(), { i: 0 });
});
t('until the person types, Back is untouched (no spare entry, no question)', () => {
  const { T, S } = setup(['list']);
  T.history.back();
  assert.equal(T.unloaded, 'list'); assert.equal(S.asked, 0);
});
t('typing adds ONE spare entry, however many keystrokes follow', () => {
  const { T, g } = setup(['list']);
  assert.equal(g.arm(), true); for (let i = 0; i < 50; i++) assert.equal(g.arm(), false);
  assert.equal(T.entries.length, 3);
  assert.deepEqual(T.entries[1].state[G.KEY], { i: 0, b: 1 }); assert.deepEqual(mark(T), { i: 1, t: 1 });
});
t('Back with unsaved work asks, and the page is still open', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back();
  assert.equal(S.asked, 1); assert.equal(T.unloaded, null); assert.equal(T.here().doc, 'flow'); assert.equal(g.asking(), true);
});
t('"Stay" puts the spare entry back, so the next Back asks again', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back(); S.stay();
  assert.equal(g.asking(), false); assert.deepEqual(mark(T), { i: 1, t: 1 }); assert.equal(T.entries.length, 3);
  T.history.back(); assert.equal(S.asked, 2); assert.equal(T.unloaded, null);
});
t('"Leave" goes to the page before the quote', () => {
  const { T, S, g } = setup(['home', 'list']); g.arm(); S.unsaved = true;
  T.history.back(); S.leave();
  assert.equal(T.unloaded, 'list'); g.left(); S.timers.forEach((f) => f()); assert.equal(S.fell, 0);
});
t('nothing unsaved (it all saved by itself): Back leaves in one press, no question', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = false;
  T.history.back();
  assert.equal(S.asked, 0); assert.equal(T.unloaded, 'list');
});
t('step links (#hash) before typing: "Leave" still walks out past all of them', () => {
  const { T, S, g } = setup(['list']);
  T.hashTo('#sec-discovery'); T.hashTo('#sec-venue');
  assert.deepEqual(mark(T), { i: 2 });
  g.arm(); S.unsaved = true;
  assert.deepEqual(T.entries[3].state[G.KEY], { i: 2, b: 1 }); assert.deepEqual(mark(T), { i: 3, t: 1 });
  T.history.back(); assert.equal(S.asked, 1); assert.equal(T.unloaded, null);
  S.leave(); assert.equal(T.unloaded, 'list');
});
t('step links after typing: Back steps through them first, then asks', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.hashTo('#sec-menu'); assert.deepEqual(mark(T), { i: 2, g: 1 });
  assert.equal(g.arm(), false); assert.equal(T.entries.length, 4);          // no second spare entry above the first
  T.history.back(); assert.equal(S.asked, 0);                              // back to the step before: no question
  T.history.back(); assert.equal(S.asked, 1); assert.equal(T.unloaded, null);
});
t('Forward onto the spare entry never asks', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back(); S.stay(); T.history.back(); S.stay();
  S.unsaved = false; T.hashTo('#a'); T.history.back(); T.history.forward();
  assert.equal(S.asked, 2);
});
t('a tab with no earlier page: "Leave" uses the fallback instead of doing nothing', () => {
  const { T, S, g } = setup([]); g.arm(); S.unsaved = true;
  T.history.back(); S.leave();
  assert.equal(T.unloaded, null); assert.equal(S.fell, 0);
  S.timers.forEach((f) => f()); assert.equal(S.fell, 1);
});
t('the fallback never fires after the page was really left (page cache)', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back(); S.leave(); g.left(); S.timers.forEach((f) => f());
  assert.equal(S.fell, 0);
});
t('a second Back while the question is open does not open a second one', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back(); g.sync(); g.sync();
  assert.equal(S.asked, 1);
});
t('leave / stay answer once only', () => {
  const { T, S, g } = setup(['list']); g.arm(); S.unsaved = true;
  T.history.back(); S.stay(); S.stay(); S.leave();
  assert.equal(T.entries.length, 3); assert.equal(T.unloaded, null);
});
t('reload: the numbers already on the entries are kept', () => {
  const { T, S } = setup(['list']); const g1 = G.create({ history: T.history, isUnsaved: () => true, ask: () => {} }).init();
  g1.arm();
  const g2 = G.create({ history: T.history, isUnsaved: () => S.unsaved, ask: (l, s) => { S.asked++; S.leave = l; S.stay = s; }, setTimeout: () => {} }).init();
  assert.deepEqual(g2.current(), { i: 1, t: 1 }); assert.equal(g2.arm(), false);
  T.listeners.length = 0; T.listeners.push(() => g2.sync()); S.unsaved = true;
  T.history.back(); assert.equal(S.asked, 1);
});
t('other state on the entry is kept; a cleared mark is put back', () => {
  const { T, g } = setup(['list']);
  T.here().state = { keep: 'me', [G.KEY]: { i: 0 } };
  g.arm(); assert.equal(T.entries[1].state.keep, 'me');
  const { T: T2, g: g2 } = setup(['list']);
  T2.here().state = null;                                    // another script: history.replaceState(null, ...)
  assert.equal(g2.arm(), true); assert.deepEqual(T2.entries[1].state[G.KEY], { i: 0, b: 1 });
});
t('a browser that refuses history calls: nothing breaks, Back behaves as before', () => {
  const H = { get state() { throw new Error('no'); }, replaceState() { throw new Error('no'); }, pushState() { throw new Error('no'); }, back() { throw new Error('no'); }, go() { throw new Error('no'); } };
  const g = G.create({ history: H, isUnsaved: () => true, ask: () => { throw new Error('ask'); } }).init();
  assert.equal(g.arm(), false); g.sync(); g.left(); g.shown();
});
t('the guard only touches history: no storage, network or page writes', () => {
  const src = read('public/flow-leave-guard.js').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  for (const bad of ['localStorage', 'sessionStorage', 'fetch(', 'XMLHttpRequest', 'innerHTML', 'document.', 'BPStore', 'eval(', 'location']) assert.equal(src.includes(bad), false, bad);
});

// ---- the page wiring
const F = read('public/flow.html');
t('flow.html loads the guard and wires Back to the existing "Save this quote?" dialog', () => {
  assert.match(F, /<script src="flow-leave-guard\.js\?v=\d+"><\/script>/);
  assert.ok(F.indexOf('flow-leave-guard.js') < F.indexOf('HelmFlowLeaveGuard.create('));
  assert.match(F, /isUnsaved:\(\)=>unsaved\(\) && !leaving/);
  assert.match(F, /ask:\(leave,stay\)=>\{ if\(pendingLeave\)\{ stay\(\); return; \} backStay=stay; requestLeave\(leave\); \}/);
  assert.match(F, /window\.addEventListener\("popstate",\(\)=>\{ backGuard\.sync\(\); \}\)/);
  assert.match(F, /window\.addEventListener\("hashchange",\(\)=>\{ backGuard\.sync\(\); \}\)/);
});
t('only a real edit by someone who may edit arms it (never the page filling itself in)', () => {
  assert.match(F, /const armBack=\(e\)=>\{ if\(loading \|\| !canEdit \|\| leaving \|\| \(e && e\.isTrusted===false\)\) return; backGuard\.arm\(\); \}/);
});
t('"Stay on this page" (and a failed save that closes the dialog) puts the spare entry back', () => {
  assert.match(F, /function leaveStay\(\)\{ pendingLeave=null; \$\("#leaveModal"\)\.hidden=true; const s=backStay; backStay=null; if\(s\) s\(\); \}/);
  assert.match(F, /\$\("#lv_stay"\)\.addEventListener\("click",leaveStay\)/);
  assert.equal((F.match(/if\(!ok\)\{ leaveStay\(\);/g) || []).length, 2);
});
t('"Leave without saving" still clears the kept draft; the browser prompt stays as the last fallback', () => {
  assert.match(F, /draftClear\(\); \$\("#leaveModal"\)\.hidden=true; backStay=null;/);
  assert.match(F, /window\.addEventListener\("beforeunload",\(e\)=>\{ if\(unsaved\(\) && !leaving\)\{ e\.preventDefault\(\); e\.returnValue=""; \} \}\)/);
});

// ---- R299 (same round): field messages sit under the whole control; pop-up cards do not repeat or overlap
// a very small DOM: enough for flow-validate.js setMsg (ids, parent / next sibling, closest by class)
function dom() {
  const byId = {};
  const node = (tag, cls) => { const x = { tag, className: cls || '', children: [], parentNode: null, attrs: {},
    get nextSibling() { const c = x.parentNode.children; return c[c.indexOf(x) + 1] || null; },
    appendChild(c) { if (c.parentNode) c.remove(); x.children.push(c); c.parentNode = x; return c; },
    insertBefore(c, ref) { if (c.parentNode) c.remove(); const a = x.children; a.splice(ref ? a.indexOf(ref) : a.length, 0, c); c.parentNode = x; return c; },
    remove() { const a = x.parentNode.children; a.splice(a.indexOf(x), 1); x.parentNode = null; },
    contains(o) { for (let k = o; k; k = k.parentNode) if (k === x) return true; return false; },
    closest(sel) { const c = sel.slice(1); for (let k = x; k; k = k.parentNode) if ((' ' + k.className + ' ').includes(' ' + c + ' ')) return k; return null; },
    getAttribute(k) { return k in x.attrs ? x.attrs[k] : null; }, setAttribute(k, v) { x.attrs[k] = String(v); }, removeAttribute(k) { delete x.attrs[k]; },
    set id(v) { x._id = v; byId[v] = x; }, get id() { return x._id; }, textContent: '' };
    return x; };
  return { node, doc: { getElementById: (i) => (byId[i] && (byId[i].parentNode || byId[i].tag === 'root') ? byId[i] : null), createElement: (t) => node(t) } };
}
const FV = require('../public/flow-validate.js');
t('date field: the message goes AFTER the calendar control, not between the label and the box', () => {
  const { node, doc } = dom(); const fld = node('div', 'fld'), label = node('label'), wrap = node('span', 'uip-date-wrap'), inp = node('input'), face = node('button', 'uip-date-face');
  fld.appendChild(label); fld.appendChild(wrap); wrap.appendChild(inp); wrap.appendChild(face); inp.id = 'c_date';
  FV.setMsg(doc, 'c_date', 'Pick the event date.', 'err');
  assert.deepEqual(fld.children.map((c) => c.tag), ['label', 'span', 'span']); assert.equal(wrap.children.length, 2);
  assert.equal(fld.children[2].id, 'c_date_fv'); assert.equal(fld.children[2].textContent, 'Pick the event date.');
  assert.equal(inp.getAttribute('aria-invalid'), 'true'); assert.equal(inp.getAttribute('aria-describedby'), 'c_date_fv');
});
t('a message already sitting inside the control (older page state) is moved out on the next paint', () => {
  const { node, doc } = dom(); const fld = node('div', 'fld'), wrap = node('span', 'uip-date-wrap'), inp = node('input'), face = node('button'), old = node('span', 'fv-msg');
  fld.appendChild(wrap); wrap.appendChild(inp); wrap.appendChild(old); wrap.appendChild(face); inp.id = 'c_date'; old.id = 'c_date_fv';
  FV.setMsg(doc, 'c_date', 'Pick the event date.', 'err');
  assert.equal(wrap.children.length, 2); assert.equal(fld.children[1], old);
});
t('an ordinary field is unchanged: the message is the next thing after the box; clearing removes it', () => {
  const { node, doc } = dom(); const fld = node('div', 'fld'), inp = node('input'), hint = node('p');
  fld.appendChild(inp); fld.appendChild(hint); inp.id = 'c_name';
  FV.setMsg(doc, 'c_name', 'Client name is required.', 'err');
  assert.equal(fld.children[1].id, 'c_name_fv'); assert.equal(fld.children[2], hint);
  FV.setMsg(doc, 'c_name', ''); assert.equal(fld.children.length, 2); assert.equal(inp.getAttribute('aria-invalid'), null);
});
t('the shared validator (other pages) puts a date message after the control too, styling target unchanged', () => {
  const V = read('public/form-validate.js');
  assert.match(V, /var box = o\.box \|\| \(input\.helmPhone \? input\.helmPhone\.wrap : input\);/);
  assert.match(V, /var after = \(box === input && input\.closest && input\.closest\("\.uip-date-wrap"\)\) \|\| box; after\.parentNode\.insertBefore\(msg, after\.nextSibling\);/);
});
const API = read('public/store-api.js'), CAPI = read('public/client-api.js');
const fnSrc = (src, name) => { const a = src.indexOf('  function ' + name + '('); assert.ok(a > 0, name); let d = 0, i = src.indexOf('{', a);
  for (; i < src.length; i++) { if (src[i] === '{') d++; else if (src[i] === '}' && --d === 0) break; } return src.slice(a, i + 1); };
// toastPlace + mainAtTop run from the shipped source: wide = a desktop screen, dialog = a role=dialog[aria-modal] without [hidden] exists
const place = (o, wide, dialog) => new Function('global', 'doc', fnSrc(API, 'onPhone') + fnSrc(API, 'dialogRuleOn') + fnSrc(API, 'mainAtTop') + fnSrc(API, 'toastPlace') + '\nreturn toastPlace;')(
  { matchMedia: () => ({ matches: !wide }) }, { querySelector: (s) => { assert.equal(s, '[role=dialog][aria-modal=true]:not([hidden]), dialog[open]'); return dialog ? {} : null; } })(o);
t('pop-up cards: when the main stack is at the top, page-message copies join it (one stack - nothing to overlap)', () => {
  assert.equal(place({ place: 'top' }, true, true), 'main');
  assert.equal(place({ place: 'top' }, true, false), 'top', 'no dialog element: the two stacks are in different corners, as before');
  assert.equal(place({ place: 'top' }, false, true), 'main', 'phones: one bottom stack, as before');
  assert.equal(place({}, true, true), 'main'); assert.equal(place(null, true, false), 'main');
});
t('pop-up cards: the main stack at the top starts under the header (it covered the bell and New quote)', () => {
  assert.match(API, /if \(place === "main"\) \{ try \{ toastRoot\.style\.top = dialogRuleOn\(\) \? Math\.max\(20, Math\.round\(headerBottom\(\)\) \+ \(onPhone\(\) \? 8 : 12\)\) \+ "px" : ""; \} catch \(e\) \{\} \}/);
  assert.match(API, /if \(place === "top"\) \{ try \{ topRoot\.style\.top = Math\.max\(16, Math\.round\(headerBottom\(\)\) \+ 12\) \+ "px";/, 'the top stack rule is unchanged');
  assert.match(fnSrc(API, 'mainAtTop'), /return !onPhone\(\) && dialogRuleOn\(\)/, 'phones keep one stack (R300: it starts under the header too)');
});
t('pop-up cards: a message already inside a card on screen is not copied into another card', () => {
  const shows = (cards, text) => new Function('doc', fnSrc(API, 'toastShows') + '\nreturn toastShows;')({ querySelectorAll: (s) => { assert.equal(s, '.bpui-toasts .bpui-toast'); return cards; } })(text);
  const summary = { __bpuiSame: '|Fix step 1 before saving: Client name is required. Email is required. Pick the event date.' };
  assert.equal(shows([summary], 'Pick the event date.'), true);
  assert.equal(shows([summary], 'Hall length must be at least 3 m.'), false, 'a different problem still floats');
  assert.equal(shows([], 'Pick the event date.'), false); assert.equal(shows([summary], ''), false); assert.equal(shows([{}], 'x'), false);
  const m = fnSrc(API, 'mirrorBanner');
  assert.ok(m.indexOf('if (toastShows(spec.text)) return;') > m.indexOf('bannerToastSpec(bannerInfo(el))'));
  assert.ok(m.indexOf('if (toastShows(spec.text)) return;') < m.indexOf('bannerSeen.set('), 'not remembered as shown: it may float later if it is still off screen');
});
t('the client pages carry the same card code (client-api.js is generated from store-api.js)', () => {
  for (const f of ['onPhone', 'dialogRuleOn', 'mainAtTop', 'toastPlace', 'toastShows', 'mirrorBanner']) assert.equal(fnSrc(CAPI, f), fnSrc(API, f), f);
});
t('suggestion box: the same text sent twice says it is kept once (not "Thank you"), and keeps what was typed', () => {
  const S = read('public/suggest.js'), dup = S.indexOf('if (res.data.duplicate === true) {');
  assert.ok(dup > S.indexOf('res.data.ok === true') && dup < S.indexOf('class: "sgd-h3" }, "Thank you!"'));
  assert.match(S.slice(dup, dup + 400), /open\.draft = \{ text: ta\.value, kind: body\.category, share: shBox\.checked \}/);
  assert.match(read('supabase/migrations/0271_contact_sales.sql'), /jsonb_build_object\('ok', true, 'duplicate', true\)/);
});
console.log(`r299 quote flow (back guard, field messages, pop-up cards): ${n} checks passed`);
