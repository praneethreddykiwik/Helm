// r327-quote.test.mjs - R327 quote group (round-3 tester findings): messages under the field in the Confirm / Re-price
// pop-up, BPStore.quotes.rebrandCode on the public object, Enter adds the highlighted dish, the busy Save button keeps its
// width, reasons under 5 characters keep the pop-up open, Record TDS asks first, a typed minus is refused (never dropped),
// Décor over its limit hides the live price, inline messages on Add / Record buttons, chair / plate types need a name and a
// price, the refund-over-paid rule is said before sending, and Send for approval focuses the first field.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };

await t('QUOTE-01: Confirm / Re-price checks put the message under the field, mark it and scroll to it', () => {
  const q = r('quotes.html');
  assert.match(q, /function cmFieldErr\(sel,msg\)\{/);
  assert.match(q, /inp\.setAttribute\("aria-invalid","true"\)/);
  assert.match(q, /inp\.scrollIntoView\(\{block:"center"\}\)/);
  for (const [sel, msg] of [['#c_name', 'Enter the client name before saving the quote.'], ['#c_name', 'Client name is required to confirm & lock the quote.'],
    ['#c_phone', 'Client phone is required to confirm & lock the quote.'], ['#c_date', "Event date can't be in the past."]])
    assert.ok(q.includes('cmFieldErr("' + sel + '", "' + msg + '")'), sel + ' ' + msg);
  assert.match(q, /cmFieldErr\("#c_email", r\.error\)/);
  assert.match(q, /cmFieldErr\("#c_phone", pv\.error\)/);
  assert.match(q, /cmFieldErr\("#c_trn", tv\.error\)/);
  assert.match(q, /if\(!r\.ok\)\{ cmFieldErr\(sel, r\.error\); return; \}/);
  // #cm_err is only for server errors / the "total changed" note now - no field check writes into it
  const sp = q.slice(q.indexOf('async function savePricing('), q.indexOf('/* ---------- download'));
  assert.doesNotMatch(sp, /errEl\.textContent=/);
  assert.match(q, /\$\("#cm_err"\)\.hidden=true; cmClearFieldErrs\(\);/, 'old field messages cleared when the pop-up opens');
});

await t('QUOTE-02: BPStore.quotes.rebrandCode exists on the public quotes object', () => {
  const s = r('store-api.js');
  const i = s.indexOf('  const quotes = {'), j = s.indexOf('\n  };', i);
  assert.ok(i > 0 && j > i);
  assert.match(s.slice(i, j), /rebrandCode: async \(id\) => \{ const q = qt\(\); return q && typeof q\.rebrandCode === "function" \? q\.rebrandCode\(id\) : null; \}/);
  assert.match(s, /async rebrandCode\(quoteId\) \{\s*if \(mode !== "supabase"\) return null;/);
});

await t('QUOTE-03: digits-only dish names refused; Enter adds the highlighted catalogue dish, not the typed letters', async () => {
  const E = require('../public/flow-dish-editor.js');
  assert.equal(E.validName('12345').ok, false);
  assert.match(E.validName('12345').error, /letters/);
  assert.equal(E.validName('Veg biryani').ok, true);
  assert.equal(E.validName('7 Up mocktail').ok, true);
  // fake DOM with attributes
  const doc = {
    createElement(tag) { const e = { tagName: tag.toUpperCase(), children: [], dataset: {}, attrs: {}, listeners: {}, ownerDocument: doc, className: '', value: '', hidden: false,
      appendChild(c) { this.children.push(c); c.parent = this; return c; },
      set textContent(x) { this.children = []; this._t = x; }, get textContent() { return (this._t || '') + this.children.map((c) => c.textContent).join(''); },
      setAttribute(k, v) { this.attrs[k] = String(v); }, getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }, removeAttribute(k) { delete this.attrs[k]; },
      querySelector() { return null; }, addEventListener(x, f) { (this.listeners[x] = this.listeners[x] || []).push(f); }, focus() {}, select() {} }; return e; },
    getElementById(id) { if (doc.extra[id]) return doc.extra[id]; const walk = (m) => { if (m.id === id) return m; for (const c of m.children || []) { const x = walk(c); if (x) return x; } return null; }; return walk(doc.root); },
    extra: {},
  };
  const host = doc.createElement('div'); doc.root = host;
  const catalog = [{ id: 'd1', name: 'Veg biryani', category: 'Mains' }];
  const menu = []; const toasts = [];
  const store = { eventMenu: { list: async () => menu.slice(), add: async (q, d) => { const c = catalog.find((x) => x.id === d); menu.push({ id: 'm' + menu.length, dish_id: d, dish_name: c.name, category: c.category }); } },
    dishCatalog: { list: async () => catalog.slice(), add: async (c, name) => { const d = { id: 'n' + catalog.length, name, category: c }; catalog.push(d); return d; } } };
  const ed = E.mount(host, { store, ui: { toast: (m) => toasts.push(m), friendlyError: String, guard: async (_b, f) => f() }, quoteId: 'q', editable: true });
  await ed.init();
  let inp = doc.getElementById('dishAddName');
  // the picker list is open with "Veg biryani" highlighted (ui-pickers sets these on the input)
  inp.value = 'veg'; inp.setAttribute('aria-expanded', 'true'); inp.setAttribute('aria-activedescendant', 'uip-lb-1-0');
  doc.extra['uip-lb-1-0'] = { textContent: 'Veg biryani', querySelector: () => ({ textContent: 'Veg biryani' }) };
  for (const f of inp.listeners.keydown) await f({ key: 'Enter', preventDefault() {} });
  await new Promise((res) => setTimeout(res, 0));
  assert.deepEqual(menu.map((m) => m.dish_name), ['Veg biryani'], 'the highlighted dish was added');
  assert.equal(catalog.length, 1, 'no new catalogue dish "veg"');
  // digits only: message under the Dish field, field marked, nothing added
  inp = doc.getElementById('dishAddName'); inp.value = '12345';
  for (const f of inp.listeners.keydown) await f({ key: 'Enter', preventDefault() {} });
  const fe = doc.getElementById('dishAddName_err');
  assert.equal(fe.hidden, false); assert.match(fe.textContent, /letters/); assert.equal(inp.getAttribute('aria-invalid'), 'true');
  assert.equal(menu.length, 1);
  const js = r('flow-dish-editor.js');
  assert.doesNotMatch(js.replace(/\/\*[\s\S]*?\*\//, ''), /innerHTML|style=|\.style\.|onclick/, 'CSP-safe DOM building');
});

await t('QUOTE-04: BPUI.guard keeps a busy button at its width (no button slides under a double click)', () => {
  const s = r('store-api.js'), g = s.slice(s.indexOf('  function guard(el, fn, o) {'), s.indexOf('/* ----------------------------------------------------------- loadError'));
  assert.match(g, /var w = el\.offsetWidth; if \(w > 0\) el\.style\.minWidth = w \+ "px";/);
  assert.match(g, /if \(minW != null && el\.style\) el\.style\.minWidth = minW;/);
});

await t('QUOTE-05: a reason under 5 characters keeps the pop-up open (validate) on every void / reverse', () => {
  assert.match(r('money-safety-ui.js'), /okLabel: ok, validate: function \(v\) \{ var t = String\(v \|\| ""\)\.trim\(\); return t\.length < 5 \? "Give a reason of at least 5 characters\."/);
  assert.match(r('budget-plan.js'), /okLabel: "Void", validate: function \(v\)/);
  assert.match(r('logistics.html'), /okLabel:ok,validate:\(v\)=>\{ const t=String\(v\|\|""\)\.trim\(\); return t\.length<5\?/);
  assert.match(r('settlement.html'), /okLabel:"Void",validate:\(v\)=>/);
  assert.match(r('money-lock-ui.js'), /okLabel: "Reverse",\s*validate: function \(v\)/);
});

await t('QUOTE-06: Record TDS asks before recording the pre-filled amount', () => {
  const s = r('money-lock-ui.js');
  assert.match(s, /okT = await global\.BPUI\.confirm\("Record " \+ fmt\(n\) \+ " TDS \(/);
  assert.match(s, /if \(!okT\) \{ busy\(sb, false\); return; \}/);
  const i = s.indexOf('busy(sb, true, sb.textContent)'), j = s.indexOf('B.moneyLock.recordTds(');
  assert.ok(i > 0 && j > i, 'the confirm comes before the save');
});

await t('QUOTE-07: a typed minus / "1e5" is refused and stays refused until the box is emptied', () => {
  const s = r('store-api.js');
  assert.match(s, /if \(e\.key === "-" && !allowNeg\) \{ e\.preventDefault\(\); refuse\(el, "negative"\); return; \}/);
  assert.match(s, /function refuse\(el, why\) \{\s*el\.setAttribute\("data-rejected", why\); el\.setAttribute\("aria-invalid", "true"\);/);
  assert.match(s, /if \(st\.refused\) \{ if \(v\.trim\(\) === "" && !\(el\.validity && el\.validity\.badInput\)\) unrefuse\(el\); \}/);
  assert.match(s, /if \(\/\\d\\s\*\[eE\]\\s\*\[\+\\-\]\?\\d\/\.test\(v\)\) \{ el\.value = ""; refuse\(el, "notnumber"\); return true; \}/);
  assert.match(s, /rejected: function \(el\) \{/);
  assert.match(s, /negHint\(el, "At most " \+ mx \+ " here \\u2014 changed to " \+ mx, 5000\)/, 'a clamp is never silent');
  // the "1e5" rule on its own
  const re = /\d\s*[eE]\s*[+\-]?\d/;
  assert.ok(re.test('1e5')); assert.ok(re.test('2E+3')); assert.ok(!re.test('15')); assert.ok(!re.test('1.5'));
  // every save that takes these numbers reads the refusal
  const f = r('flow.html');
  assert.match(f, /const QREFUSE=\["c_guests","q_chairs","q_guests","q_other","q_discount","q_discountPct"\];/);
  assert.match(f, /for\(const fid of QREFUSE\)\{ const el=\$\("#"\+fid\), m=el&&BPStore\.validate\.rejected\?BPStore\.validate\.rejected\(el\):""; if\(!m\) continue;/);
  assert.match(f, /BPStore\.validate\.rejected\(\$\("#pay_amount"\)\):""; if\(rj\)\{ BPUI\.fieldError\(\$\("#pay_amount"\),rj\); return; \}/);
  const st = r('settlement.html');
  assert.match(st, /if\(payNeg\|\|\(BPStore\.validate\.rejected&&BPStore\.validate\.rejected\(\$\("#pay_amt"\)\)\)\)\{ amtBlock\(/);   // merged with MONEY-10: banner + message under the box
  assert.match(st, /const amt=amtOf\(\$\("#e_amt"\),"Expense amount"\)/); assert.match(st, /BPStore\.validate\.rejected\(input\)/);   // merged with MONEY-10: expense goes through amtOf assert.match(st, /BPStore\.validate\.rejected\(\$\("#r_amt"\)\)/);
});

await t('QUOTE-08: Décor / setup over its limit hides the live price like plates', () => {
  const f = r('flow.html'), qb = f.slice(f.indexOf('function qtyBad(withHall){'), f.indexOf('function paintPriceFix('));
  assert.match(qb, /const r=FV\.money\(boxVal\("q_other"\),\{ label:"Décor \/ setup" \}\); if\(!r\.ok\) return \{ id:"q_other", msg:r\.error \};/);
  const FV = require('../public/flow-validate.js');
  assert.equal(FV.money('99999999999999999', { label: 'Décor / setup' }).ok, false);
  assert.equal(FV.money('50000', { label: 'Décor / setup' }).ok, true);
});

await t('QUOTE-09: Add / Record buttons put the message under the empty field (shared BPUI.fieldError)', () => {
  const s = r('store-api.js');
  assert.match(s, /function fieldError\(el, msg, o\) \{/);
  assert.match(s, /fieldError: fieldError,/);
  assert.match(s, /m\.className = "fv-msg bpui-ferr"; m\.id = \(el\.id \|\| "fe" \+ \(\+\+seq\)\) \+ "_fe"; m\.setAttribute\("role", "alert"\);/);
  const st = r('settlement.html');
  assert.match(st, /BPUI\.fieldError\(\$\("#e_who"\),"Enter who the expense is paid to\."\)/);
  assert.match(st, /BPUI\.fieldError\(\$\("#r_amt"\),av\.ok\?"Refund amount must be greater than zero\.":av\.error\)/);
  assert.match(r('closure.html'), /BPUI\.fieldError\(\$\("#r_name"\),"Enter who you're rating/);
  assert.match(r('logistics.html'), /BPUI\.fieldError\(\$\("#a_title"\),"Enter the item first\."\)/);
  assert.match(r('money-lock-ui.js'), /ferr\(am, "Enter the amount to add, or a minus amount to take off\."\)/);
  assert.match(r('flow.html'), /BPUI\.fieldError\(\$\("#pay_amount"\),vr\.ok\?"Enter the advance amount\.":vr\.error\)/);
  assert.match(r('control.html'), /BPUI\.fieldError\(\$\("#ch_name"\),ne\)/);
});

await t('QUOTE-10: refund over what was paid and long venue names get their own message', () => {
  const st = r('settlement.html');
  assert.match(st, /if\(amt\+open>paidG\+0\.5\)\{ BPUI\.fieldError\(\$\("#r_amt"\),"A refund can't be more than the client has paid/);
  assert.match(r('store-api.js'), /e\.hint === "refund_over_paid"/);
  const p = r('plan.html');
  assert.match(p, /<input id="v_name" maxlength="300"/);
  assert.match(p, /\["#v_name","Venue name",300\]/);
});

await t('QUOTE-11: chair / plate types need letters, no < >, and a price (0 is asked about)', () => {
  const c = r('control.html');
  const src = c.match(/function typeNameErr\(name, what\)\{[^\n]*\}/)[0];
  const typeNameErr = new Function('return (' + src.replace('function typeNameErr', 'function') + ')')();
  assert.match(typeNameErr('12345', 'chair type'), /letters/);
  assert.match(typeNameErr('<b>Veg</b>', 'plate type'), /< or >/);
  assert.match(typeNameErr('a', 'chair type'), /Enter a chair type name/);
  assert.equal(typeNameErr('Chiavari', 'chair type'), '');
  assert.match(c, /if\(raw===""\)\{ BPUI\.fieldError\(inp,"Enter the price per "\+what\+"\."\); return null; \}/);
  assert.match(c, /BPUI\.confirm\("Add this "\+what\+" type at "/);
});

await t('QUOTE-12: a valid number takes the old refusal note away', () => {
  assert.match(r('store-api.js'), /if \(!st\.refused && v\.trim\(\) !== "" && el\.__negHint && !el\.__negHint\.hidden\) \{ el\.__negHint\.hidden = true;/);
});

await t('QUOTE-14: Send for approval focuses the first missing field (client name before phone)', () => {
  const f = r('flow.html'), sa = f.slice(f.indexOf('async function sendApproval(){'), f.indexOf('if(window.HelmCapacity && !(await HelmCapacity.gate({ quoteId:id, quote:ev, why:"send" })))'));
  const iName = sa.indexOf('flag("#c_name"'), iPhone = sa.indexOf('flag("#c_phone"');
  assert.ok(iName > 0 && iPhone > iName, 'name is checked first');
  assert.match(sa, /const first=\$\(probs\[0\]\[0\]\);/);
});

console.log('r327-quote: ' + n + ' checks ok');
