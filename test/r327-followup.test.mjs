// r327-followup.test.mjs - R327 follow-up (independent re-test of the round-3 fixes): the hour box starts over on a new
// typing run and 20-23 can be typed, the "no negative" note sits under the box (never squeezing it), the Re-price pop-up
// refuses a typed minus, the suggestion box survives a native close, a refused number box lifts its mark when the whole
// value is replaced, old venue phones still save, live invitations save small edits, request search matches word starts,
// huge Ask-a-vendor totals are not shown imprecisely, < > refused in shift notes, field messages under Staff / Assign
// vendor, the phone country search is not a form change, one payment message, zeros in a phone box, wording.
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('  ok ' + name); };

await t('1 when-picker: a new typing run starts over even on a one-digit box; a first 2 waits for 20-23', () => {
  const s = r('when-picker.js');
  assert.match(s, /var fresh = lastKeyIn !== sg; lastKeyIn = sg;/);
  assert.match(s, /\(String\(sg\.value\)\.length >= 2 \|\| \(fresh && String\(sg\.value\)\.length >= 1\)\)/);
  assert.match(s, /v\.length === 1 && \+v > 2\)\) \{ mm\.focus\(\)/);
  assert.match(s, /sgm\.addEventListener\("blur", function \(\) \{ if \(lastKeyIn === sgm\) lastKeyIn = null; \}\);/);
});

await t('1 when-picker (runtime, Chrome if installed): from a box showing "9" with the caret after it', async () => {
  const pw = new URL('../node_modules/playwright/index.mjs', import.meta.url).pathname;
  if (!existsSync(pw)) { console.log('    (skipped: no playwright)'); return; }
  const { chromium } = await import(pw);
  let b; try { b = await chromium.launch({ channel: 'chrome', headless: true }); } catch (e) { try { b = await chromium.launch({ headless: true }); } catch (e2) { console.log('    (skipped: no browser)'); return; } }
  try {
    const p = await b.newPage();
    await p.setContent('<label for="w">Start</label><input id="w" type="datetime-local"><button id="away">x</button>');
    await p.addScriptTag({ content: r('when-picker.js') });
    await p.evaluate(() => HelmWhen.attach(document.getElementById('w'), { zoneNote: false }));
    // the verifier's case: Event day put 9:00 in, the hour box shows "9" with nothing selected
    const run = async (keys) => {
      await p.evaluate(() => { const i = document.getElementById('w'); i.value = '2027-01-10T09:00'; i.dispatchEvent(new Event('input'));
        const h = document.querySelector('.whenp-hh'); h.focus(); h.setSelectionRange(1, 1); });
      for (const k of keys) await p.keyboard.type(k); await p.click('#away');
      return p.evaluate(() => document.getElementById('w').value);
    };
    assert.equal(await run(['1']), '2027-01-10T01:00', '"1" on "9" is 1, not 19');
    assert.equal(await run(['1', '1']), '2027-01-10T11:00');
    assert.equal(await run(['1', '2']), '2027-01-10T00:00', '12 with AM kept = 12 AM');
    assert.equal(await run(['1', '8', '3', '2']), '2027-01-10T18:32');
    assert.equal(await run(['2', '0', '3', '0']), '2027-01-10T20:30');
    assert.equal(await run(['2', '3', '1', '5']), '2027-01-10T23:15');
    assert.equal(await run(['4', '30', 'p']), '2027-01-10T16:30');
    assert.equal(await run(['6:32 pm']), '2027-01-10T18:32');
    assert.equal(await run(['2', '4', '5']), '2027-01-10T02:45', '"24" is hour 2 and the 4 starts the minutes');
    assert.equal(await run(['7']), '2027-01-10T07:00');
  } finally { await b.close(); }
});

await t('2 number guard: the note goes under the box (grid row of its own / below a side-by-side row)', () => {
  const s = r('store-api.js');
  assert.match(s, /function negPlace\(el, h\) \{/);
  assert.match(s, /if \(\/grid\/\.test\(d\)\) \{ h\.style\.gridColumn = "1 \/ -1"; break; \}/);
  assert.match(s, /negPlace\(el, h\); el\.__negHint = h;/);
  assert.doesNotMatch(s.slice(s.indexOf('function negHint(el, text, ms)'), s.indexOf('function negPlace')), /el\.insertAdjacentElement\("afterend", h\)/);
});

await t('3 quotes Re-price pop-up: a refused minus / emptied count blocks Save with the message under the box', () => {
  const s = r('quotes.html');
  assert.match(s, /const rj=\(BPStore\.validate\.rejected&&BPStore\.validate\.rejected\(inp\)\)\|\|"";/);
  assert.match(s, /const msg=rj\?rj:/);
  assert.match(s, /"Enter the number of "\+label\.toLowerCase\(\)\+" \(0 if none\)\."/);
  assert.match(s, /setAttribute\("data-open-val",String\(\$\(sel\)\.value\)\)/);
  assert.match(s, /const rj=V\.rejected\?V\.rejected\(sel\):""; if\(rj\)\{ cmFieldErr\(sel, rj\); return; \}/);
});

await t('4 suggest.js: a native <dialog> close keeps the draft and cleans up, so the box opens again', () => {
  const s = r('suggest.js');
  assert.match(s, /dlg\.addEventListener\("close", function \(\) \{\s*if \(!open \|\| open\.dlg !== dlg\) return;\s*if \(open\.view === "send"\) saveDraft\(\);\s*close\(\);/);
});

await t('5 number guard: a valid value put in the box in one step lifts the refusal; one typed key does not', () => {
  const s = r('store-api.js');
  assert.match(s, /\/\^insert\(FromPaste\|ReplacementText\|FromDrop\|FromYank\)\$\/\.test\(e\.inputType\)/);
  assert.match(s, /e\.inputType === "insertText" && String\(e\.data \|\| ""\)\.length >= 2 && String\(e\.data\) === String\(el\.value\)/);
});

await t('6 venues-core: an unchanged legacy phone saves; a changed or new bad phone is refused', () => {
  globalThis.window = undefined; require('../public/venues-core.js'); const V = globalThis.HelmVenues;
  const f = { name: 'Palm Hall', seated_capacity: '100', length: '20', width: '10', contact_phone: 'Ravi 98765 43210' };
  assert.equal(V.validate(f, 'm', { existing: true, prevPhone: 'Ravi 98765 43210' }).ok, true);
  assert.equal(V.validate(f, 'm', { existing: true, prevPhone: '98765 43210' }).ok, false);
  assert.equal(V.validate(f, 'm', {}).ok, false);
  assert.equal(V.validate(Object.assign({}, f, { contact_phone: '+91 98765 43210' }), 'm', {}).ok, true);
  assert.match(r('venues-admin.js'), /\{ existing: !!v\.id, prevPhone: v\.id \? \(v\.contact_phone \|\| ""\) : null \}/);
});

await t('7 invitation: Save on a live invitation only refuses a field that was emptied; Publish names all that is missing', () => {
  const s = r('invite-studio.html');
  const src = s.match(/  function inputProblem\(g,publish\)\{[\s\S]*?\n  \}\n/)[0];
  const els = {}; const $ = (sel) => (els[sel] = els[sel] || { id: sel.slice(1), a: {}, setAttribute(k, v) { this.a[k] = v; } });
  const ctx = { $, MAP_RE: /^https:\/\/[^\s"'<>\\]+$/i, mapUrlOk: () => false, BASE: { data: { names: 'A & B', date: '', venue: '' } } };
  const ip = vm.runInNewContext('(' + src.trim() + ')', ctx);
  const g = (d) => ({ data: Object.assign({ names: 'A & B', date: '', venue: '' }, d) });
  assert.equal(ip(g({ message: 'typo fixed' }), 'live'), '', 'an old live invitation without date / venue still saves');
  assert.equal(ip(g({ names: '' }), 'live'), 'Add the name or headline - guests see this invitation.');
  ctx.BASE = { data: { names: 'A & B', date: '2027-02-01', venue: 'Palm' } };
  assert.equal(ip(g({ names: 'A & B', date: '', venue: 'Palm' }), 'live'), 'Add the event date - guests see this invitation.');
  assert.equal(ip(g({}), true), 'To publish, add the event date and the venue name - guests see this invitation.'); assert.equal(ip.at.id, 'f_date');
  assert.equal(ip(g({ names: '', headline: '' }), true), 'To publish, add the name or headline, the event date and the venue name - guests see this invitation.');
  assert.match(s, /const live=\(\)=>\(site&&site\.status==="published"\)\?"live":false;/);
});

await t('8 requests search: words match word starts, so "Partner D" is not every card', () => {
  const s = r('vendor-requests-ui.js');
  const src = s.match(/  function found\(r, q\) \{[\s\S]*?\n  \}\n/)[0];
  const found = vm.runInNewContext('(' + src.trim() + ')', {});
  const a = { vendor_name: 'Partner A Rentals', what: 'Chairs', event_code: 'VND-001', event_title: 'Vend Event', invoices: [{ invoice_no: 'INV-A2' }] };
  const d = Object.assign({}, a, { vendor_name: 'Partner D Decor', invoices: [] });
  assert.equal(found(a, 'Partner D'), false); assert.equal(found(d, 'Partner D'), true);
  assert.equal(found(a, 'INV-A2'), true); assert.equal(found(a, 'inv-a'), true); assert.equal(found(a, 'rent'), true);
  assert.equal(found(a, 'ent'), false); assert.equal(found(a, ''), true);
});

await t('9 Ask a vendor: a total past the cap shows "Too large", never an imprecise figure', () => {
  const s = r('vendor-flow.js');
  assert.match(s, /var big = has && \(l\.qty > MAXQ \|\| r2\(l\.qty \* l\.price\) >= MAXT\); r\.t\.textContent = big \? "Too large"/);
  assert.match(s, /tBig \? h\("b", \{ text: "Too large" \}\)/);
});

await t('10 shifts: < > in the note and the reason boxes is refused with a message', () => {
  const s = r('crew-shifts.js');
  assert.match(s, /if \(\/\[<>\]\/\.test\(noteIn\.value\)\) \{ bad\(noteIn, "Leave out < and > in the note\."\); return; \}/);
  assert.match(s, /function noAngle\(v\) \{ return \/\[<>\]\/\.test\(String\(v \|\| ""\)\) \? "Leave out < and >\." : null; \}/);
  assert.equal((s.match(/validate: noAngle/g) || []).length, 4);
  assert.match(r('crew-self.js'), /maxLength: 120, validate: function \(v\) \{ return \/\[<>\]\/\.test/);
});

await t('11 Add staff / Assign vendor: messages under the fields (shared BPUI.fieldError)', () => {
  const s = r('staff.html');
  assert.match(s, /FE\(inp,msg,\{focus:false,after:m\}\)/);
  assert.match(s, /const bad=\(sel,msg\)=>\{ const el=\$\(sel\); if\(!\(el&&el\.__fe&&el\.__fe\.isConnected\)\) fail\(msg\);/);
  const rs = r('resources.html');
  assert.match(rs, /const bmFieldErr=\(el,m\)=>\{ if\(window\.BPUI&&BPUI\.fieldError&&el\)\{ \$\("#bm_err"\)\.hidden=true; BPUI\.fieldError\(el,m\); return; \}/);
  assert.equal((rs.match(/bmFieldErr\(\$\("#bk_vendor"\),"Choose the vendor\."\)/g) || []).length, 2);
});

await t('12 trackDirty: typing in the phone country search (.hp-pop) is not a change', () => {
  const s = r('store-api.js');
  assert.match(s, /mark: function \(e\) \{ var g = e && e\.target; if \(g && g\.closest && g\.closest\("\.hp-pop,\[data-dirty-ignore\]"\)\) return; dirty = true; \},/);
});

await t('13 settlement: a negative payment is said once, under the box', () => {
  assert.match(r('settlement.html'), /const amtBlock=\(txt\)=>\{ msg\.textContent=""; block\.hidden=true;/);
});

await t('14 phone box: zeros stay as typed (no wipe to "+"); profile Save says the required message once', () => {
  const s = r('phone-input.js');
  assert.match(s, /if \(!\/\^\\s\*\\\+\/\.test\(raw\) && \/\^\\s\*0\[\\s0\]\*\$\/\.test\(raw\)\)/);
  assert.match(s, /if \(\/\^\\s\*\(\\\+\|00\(\?=\[\\s0\]\*\[1-9\]\)\)\/\.test\(raw\)\)/);
  assert.match(r('auth-ui.js'), /showAlert\(bad\.length > 1 \? "Please check the " \+ bad\.length \+ " highlighted fields\." : "Please check the highlighted field\."\);/);
});

await t('15 wording: "Write the name in words", limits with separators, lead messages the same under the field and below', () => {
  assert.match(r('form-validate.js'), /"Write " \+ \(\/\^\(the\|your\|a\|an\) \/i\.test/);
  const s = r('store-api.js');
  assert.match(s, /error: "must be at most " \+ fmtLim\(opt\.max\)/);
  assert.match(r('inventory.html'), /imFail\("#i_qty",\/\[\.!\?\]\$\/\.test\(qr\.error\)\?qr\.error:qr\.error\+"\."\)/);
  assert.match(r('leads.html'), /const fr=el&&el\._fv&&el\._fv\.check\?el\._fv\.check\(true\):null; if\(fr&&!fr\.ok&&fr\.error\) m=fr\.error;/);
});

console.log('r327-followup: ' + n + ' passed');
