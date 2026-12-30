// r327-money.test.mjs - R327 MONEY group (round-3 findings MONEY-01..17): huge / negative amounts are refused or
// checked, messages sit under the box they are about, percentages are never hidden as money, pop-ups ask before
// dropping typing, the event picker reaches every event, names need letters, PAN has an example.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

const SET = r('settlement.html'), BUD = r('budget.html'), STORE = r('store-api.js'), CTRL = r('control.html');

t('MONEY-01: expense and cost lines have a Rs 100 crore cap and ask when bigger than the whole invoice', () => {
  assert.match(SET, /const MONEY_MAX=1e9;/);
  assert.match(SET, /async function bigOk\(input,amt,what\)\{\s*if\(amt>MONEY_MAX\)/);
  assert.match(SET, /if\(!\(await bigOk\(\$\("#e_amt"\),amt,"An expense"\)\)\) return;/);
  assert.match(SET, /is more than the whole invoice/);
  assert.match(BUD, /V\.money\(el\.value,\{field:label,max:MAX\}\)/);
  assert.match(BUD, /is more than the whole invoice \(\$\{inr\(inv\)\}\)/);
});

t('MONEY-02: WhatsApp number - letters are an error, removing asks first, nothing saved = "No number to remove"', () => {
  const s = r('integrations.js');
  assert.match(s, /data-phone-junk"\) === "1"\) p = \{ ok: false/);
  assert.match(s, /No number to remove\./);
  assert.match(s, /BPUI\.confirm\("Remove your studio WhatsApp number\?/);
});

t('MONEY-03: a % value box in the schedule editor is never masked as money', () => {
  const s = r('payment-schedule-settings.js');
  assert.match(s, /var pc = kind\.value === "percent"; val\.classList\.toggle\("hbp-skip", pc\);/);
  // the privacy masker skips anything inside / on .hbp-skip
  assert.match(r('shell-b-privacy.js'), /i\.closest\("#hbpModal, \.hbp-skip"\)/);
});

t('MONEY-04: a visible "Fix the fields marked in red" line beside a grey Save (pricing + money rules)', () => {
  assert.match(CTRL, /function pfFixLine\(b\)/);
  assert.match(CTRL, /Fix the \$\{bad===1\?"field":bad\+" fields"\} marked in red/);
  const m = r('money-lock-ui.js');
  assert.match(m, /fixBtn = btn\("", "pf-fix"\); fixBtn\.hidden = true;/);
  assert.match(m, /sv\.title = first \? "Fix the field marked in red to save\." : "";/);
  assert.match(r('control-polish.css'), /\.pf-fix,\.btn\.pf-fix\{/);
});

t('MONEY-05: schedule errors name the row + box; folds open for messages inside them', () => {
  const PS = require('../public/payment-schedule.js');
  let c = PS.cleanLines([{ label: 'Advance', kind: 'percent', value: '0' }]);
  assert.equal(c.ok, false); assert.equal(c.line, 0); assert.equal(c.field, 'value');
  c = PS.cleanLines([{ label: 'Advance', kind: 'fixed', value: '999999999999' }]);
  assert.match(c.error, /too big/);
  c = PS.cleanLines([{ label: 'A', kind: 'percent', value: '40' }, { label: 'B', kind: 'percent', value: '50' }]);
  assert.equal(c.ok, false); assert.equal(c.kindOf, 'percent');
  assert.equal(PS.cleanLines([{ label: 'Advance', kind: 'percent', value: '40' }, { label: 'Rest', kind: 'balance' }]).ok, true);
  const pss = r('payment-schedule-settings.js');
  assert.match(pss, /var bx = lineBox\(c\); if \(bx\) boxErr\(bx, c\.error\);/);
  assert.match(pss, /boxErr\(\$\("pst_name"\), "Give the schedule a name\."\)/);
  assert.match(r('cc-field-rules.js'), /if \(d\.tagName === "DETAILS" && !d\.open\) d\.open = true; \} \}\);/);
});

t('MONEY-06: a named money guard (23514 + hint) shows its own sentence; refund over paid is caught first', () => {
  assert.match(STORE, /if \(c === "23514" && e && e\.hint && m && \/\^\[A-Z\]\[\^\]\*\[\.!\?\]\$\/\.test\(m\) && !TECHNICAL\.test\(m\)\) return pre \+ clip\(m, 300\);/);
  const TECH = new RegExp(STORE.match(/var TECHNICAL = \/(.*)\/i;/)[1], 'i');
  const msg = "A refund can't be more than the client has paid (paid 37170.00, already refunded or pending 100.00).";
  assert.ok(/^[A-Z][^]*[.!?]$/.test(msg) && !TECH.test(msg));
  assert.ok(TECH.test('new row for relation "x" violates check constraint "y"'));
  assert.match(SET, /if\(amt\+open>paidG\+0\.5\)\{ BPUI\.fieldError\(\$\("#r_amt"\),"A refund can't be more than the client has paid/);   // merged with QUOTE-10 (open refunds count too)
});

t('MONEY-07: the event picker is sorted by date, searchable when long, no hard cut at 30', () => {
  const s = r('pick-event.js');
  assert.doesNotMatch(s, /slice\(0, 30\)/);
  assert.match(s, /if \(all\.length > 8\)/);
  const PE = vm.runInNewContext(s + ';HelmPickEvent', {});
  const rows = [{ code: 'P1', eventDate: '2026-01-05' }, { code: 'U2', eventDate: '2027-03-01' }, { code: 'N', eventDate: '' },
    { code: 'U1', eventDate: '2027-01-10' }, { code: 'P2', eventDate: '2026-06-01' }];
  assert.deepEqual(PE._sort(rows, '2026-12-30').map((x) => x.code), ['U1', 'U2', 'P2', 'P1', 'N']);
});

t('MONEY-08: a refused "-" keeps the box marked so "-50" is never saved as 50', () => {
  // merged with QUOTE-07: one refusal (refuse / unrefuse); a value a page puts in later lifts it (st.seen)
  assert.match(STORE, /if \(e\.key === "-" && !allowNeg\) \{ e\.preventDefault\(\); refuse\(el, "negative"\); return; \}/);
  assert.match(STORE, /if \(st\.refused && el\.value !== st\.seen\) unrefuse\(el\); \}\);/);
  assert.match(STORE, /if \(st && st\.refused && st\.seen !== el\.value\) return "";/);
  assert.match(STORE, /el\.__helmNum\.refused = why; el\.__helmNum\.selAll = false; el\.__helmNum\.seen = el\.value;/);
  const PF = require('../public/pricing-form-core.js');
  const key = Object.keys(PF.fields({})).find((k) => PF.fields({})[k].kind === 'money');
  const res = PF.checkField(key, '50', {}, { rejected: 'negative' });
  assert.equal(res.ok, false); assert.match(res.error, /Negative amounts/);
  assert.equal(PF.checkField(key, '50', {}, {}).ok, true);
  assert.match(r('money-lock-ui.js'), /getAttribute\("data-rejected"\) === "negative"\) return r\.label \+ " can't be negative\./);
  assert.match(r('payment-schedule-settings.js'), /Days can't be negative\./);
  assert.match(SET, /BPStore\.validate\.rejected\(input\)/);
  assert.match(BUD, /V\.rejected&&V\.rejected\(el\)/);
});

t('MONEY-09: Profile and Suggestion pop-ups ask before dropping typing', () => {
  const a = r('auth-ui.js');
  assert.match(a, /function requestClosePanel\(\)/);
  assert.match(a, /e\.preventDefault\(\); requestClosePanel\(\);/);
  assert.match(a, /onSaved: function \(row\) \{ sec\._hauDirty = false;/);
  const s = r('suggest.js');
  assert.match(s, /dlg\.addEventListener\("cancel", function \(e\) \{ e\.preventDefault\(\); requestClose\(\); \}\);/);
  assert.match(s, /Discard what you typed\? It will not be sent\./);
});

t('MONEY-10: amount problems sit under the box (shared BPUI.fieldError)', () => {
  assert.match(STORE, /function fieldError\(el, msg, o\) \{/);   // the one shared helper (QUOTE-09 / MONEY-10 / LEADS)
  assert.match(STORE, /fieldError: fieldError,/);
  assert.match(STORE, /cc-row-errs\|bpui-ferr\)\\s\/\.test\(cls\)\) return null;/);   // never floated into a toast
  assert.match(SET, /const amtBlock=\(txt\)=>\{ msg\.textContent=""; block\.hidden=true; block\.textContent=""; const pa=\$\("#pay_amt"\); if\(pa\.__negHint\) pa\.__negHint\.hidden=true; BPUI\.fieldError\(pa,txt\); \};/);   // R327 follow-up: said once
});

t('MONEY-11: digits-only names are refused (sender, expense who, schedule + payment names, main contact)', () => {
  const I = require('../public/integrations.js');
  assert.equal(I.validFromName('12345'), false); assert.equal(I.validFromName('Aurora Events'), true); assert.equal(I.validFromName(''), true);
  assert.match(SET, /if\(!\/\\p\{L\}\/u\.test\(who\)\)/);
  const PS = require('../public/payment-schedule.js');
  assert.match(PS.cleanLines([{ label: '999', kind: 'percent', value: '100' }]).error, /use a name with letters/);
  assert.match(r('payment-schedule-settings.js'), /Use a schedule name with letters/);
  assert.match(r('auth-ui.js'), /Enter the main contact's name with letters/);
});

t('MONEY-12: PAN gets a clear message with an example, under the box', () => {
  const a = r('auth-ui.js');
  assert.match(a, /\/\^\[A-Za-z\]\{5\}\[0-9\]\{4\}\[A-Za-z\]\$\/\.test\(pan\)/);
  assert.match(a, /Enter a 10-character PAN, e\.g\. ABCDE1234F\./);
  assert.match(a, /ferr\(m\.key, m\.msg\)/);
});

t('MONEY-13: change request - title message under its box, money-formatted limit, an x button', () => {
  assert.match(BUD, /<button type="button" class="ch-x" id="ch_x" aria-label="Close"/);
  assert.match(BUD, /\$\("#ch_x"\)\.addEventListener\("click",requestCloseChg\);/);
  assert.match(BUD, /BPUI\.fieldError\(\$\("#ch_title"\),"Enter a title for the change\."\)/);
  assert.match(BUD, /must be between \$\{inr\(-1e9\)\} and \$\{inr\(1e9\)\}/);
});

t('MONEY-14: the target-margin "not set yet" note stays in its card (no toast)', () => {
  assert.match(r('target-margin-settings.js'), /tm\.setAttribute\("data-no-toast", ""\)/);
  assert.match(STORE, /el\.closest\("\[data-no-toast\]"\)/);
});

t('MONEY-15: UPI / payment note placeholders read as hints', () => {
  assert.match(CTRL, /id="pst_upi"[^>]*placeholder="e\.g\. studio@okaxis"/);
  assert.match(CTRL, /id="pst_note"[^>]*placeholder="e\.g\. Bank:/);
  assert.match(r('control-polish.css'), /#pst_upi::placeholder,#pst_note::placeholder\{/);
});

t('MONEY-16: Set up two-step has a neutral intro unless a save was refused', () => {
  assert.match(r('integrations.js'), /reason: blockedSave \? "Changing the reply-to address needs two-step sign-in\./);
});

t('MONEY-17: phone - "Will be saved as", the letters note clears on a digit, no "+0" country code', () => {
  const HP = (() => { const m = { exports: {} }; vm.runInNewContext(r('phone-input.js'), { module: m, window: undefined, globalThis: {} }); return m.exports; })();
  const FV = (() => { const m = { exports: {} }; vm.runInNewContext(r('form-validate.js'), { module: m, window: { HelmPhone: HP } }); return m.exports; })();
  assert.equal(FV.rules.phoneShown('+919876543210'), 'Will be saved as +91 98765 43210 · India');
  const p = r('phone-input.js');
  assert.match(p, /if \(dd\.charAt\(0\) === "0"\) \{ NATIVE\.set\.call\(input, "\+"\); note\(/);
  assert.match(p, /ev\.data && \/\\d\/\.test\(ev\.data\) && !junk && noteEl && !noteEl\.hidden/);
});

console.log(`r327-money: ${n} passed`);
