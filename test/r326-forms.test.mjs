// r326-forms.test.mjs - R326 forms group (round-2 findings): money rules never cut a number silently, quote validity
// says what it saved and refuses a reminder longer than the validity, the advance can be removed, Business needs Finance +
// Quotes, the bottom trial button saves the Terms, 72-byte passwords, phone / number notes, GSTIN state warning, studio and
// profile names.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

t('SETTINGS-01: every money-rule number box is data-no-clamp, named under its box, Save kept off while out of range', () => {
  const s = r('money-lock-ui.js');
  assert.match(s, /var i = input\("number", has\(c\[key\]\) \? c\[key\] : "", Object\.assign\(\{\}, attrs, \{ "data-no-clamp": "" \}\)\);/);
  assert.match(s, /var sh = input\("number", [^;]*Object\.assign\(\{\}, shA, \{ "data-no-clamp": "" \}\)\);/);
  assert.match(s, /rangeBox\(sh, "Standard day \(hours\)", shA, shF\);/);
  assert.match(s, /if \(sv && !sv\.__busy\) \{ sv\.disabled = !!first;/);   // R327 MONEY-04: plus a title and a visible fix line
  assert.match(s, /var out = checkRanges\(true\);\s*if \(out\) \{ msg\.className = "msg err"; msg\.textContent = out\.msg\.textContent \+ " Nothing was saved\."; return; \}/);
  // the sentence itself (same rule as rangeProblem)
  const src = s.match(/function rangeProblem\(r\) \{[\s\S]*?\n    \}/)[0];
  const rp = vm.runInNewContext('(' + src.replace('function rangeProblem', 'function') + ')');
  const box = (v, min, max, label) => ({ input: { value: v, validity: {} }, min, max, label });
  assert.equal(rp(box('6', 1, 5, 'Overtime multiplier')), 'Overtime multiplier can be 1 to 5.');
  assert.equal(rp(box('0.5', 1, 5, 'Overtime multiplier')), 'Overtime multiplier can be 1 to 5.');
  assert.equal(rp(box('25', 1, 24, 'Standard day (hours)')), 'Standard day (hours) can be 1 to 24.');
  assert.equal(rp(box('1001', 0, 1000, 'Gap')), 'Gap can be 0 to 1000.');
  assert.equal(rp(box('1.5', 1, 5, 'Overtime multiplier')), '');
  assert.equal(rp(box('', 1, 5, 'Overtime multiplier')), '');
  // the number-box guard leaves data-no-clamp boxes alone (both copies)
  for (const f of ['store-api.js', 'client-api.js']) assert.match(r(f), /if \(el\.hasAttribute\("data-no-clamp"\)\) return;/, f);
});

t('SETTINGS-02 / 03: saved line follows the switch; a reminder not shorter than the validity is refused', () => {
  const Q = require('../public/quote-validity.js');
  assert.equal(Q.savedText(false, 30), 'Saved. New quotes have no valid-until date.');
  assert.equal(Q.savedText(true, 30), 'Saved. New quotes are valid for 30 days.');
  assert.equal(Q.reminderFits([40, 1], 30).ok, false);
  assert.match(Q.reminderFits([40, 1], 30).error, /40 days are too early/);
  assert.equal(Q.reminderFits([30], 30).ok, false);
  assert.equal(Q.reminderFits([3, 1], 30).ok, true);
  assert.equal(Q.reminderFits([], 1).ok, true);
  const s = r('quote-validity.js');
  assert.match(s, /var rf = \$\("qv_on"\)\.checked \? reminderFits\(rv\.value, dv\.value\) : \{ ok: true \};/);
  assert.doesNotMatch(s, /say\("Saved\. New quotes are valid for " \+/);
});

t('SETTINGS-04: an emptied advance box asks, then removes the studio advance (saved as not set)', () => {
  const SET = r('payment-schedule-settings.js');
  const c = { setTimeout() {}, document: { readyState: 'x', getElementById: () => null } }; vm.createContext(c); vm.runInContext(SET, c);
  const k = c.HelmPayScheduleSettings.advCheck;
  const e = k('', 50);
  assert.equal(e.ok, false); assert.equal(e.clear, true); assert.equal(e.pct, null);
  assert.equal(k('', null).ok, true); assert.equal(k('', null).changed, false);
  assert.match(SET, /if \(!ac\.ok && ac\.clear\) \{[\s\S]*?U\.confirm\([\s\S]*?okLabel: "Remove advance" \}\)[\s\S]*?if \(!yes\) \{ paintAdvance\(\); return; \}\s*ac = \{ ok: true, changed: true, pct: null \};/);
  assert.match(r('control.html'), /Empty the box and save to remove the studio advance\.<\/p>/);
});

t('CTL-06: Business overview needs Budget & finance - Can see and Quotes - Can see', () => {
  const AD = require('../public/access-deps.js');
  assert.deepEqual(AD.DEPS.business.needs.map((x) => x.area + ':' + x.level), ['finance:view', 'quotes:view']);
});

t('DEVICES_A11Y-03: the bottom trial button saves the ticked Terms first', () => {
  const s = r('checkout.js');
  const fn = s.match(/async function switchToTrial\(\) \{[\s\S]*?\n  \}/)[0];
  assert.match(fn, /if \(!\(await recordTerms\(\)\)\) \{ if \(m\) m\.textContent = "Please accept the Terms first\."; return; \}/);
  assert.ok(fn.indexOf('recordTerms()') < fn.indexOf('S.checkout.switchToTrial()'));
});

t('MAIL_INPUTS-02: passwords over 72 bytes say "Use 72 characters or fewer", boxes have maxlength 72', () => {
  const s = r('store-api.js');
  const grab = (re) => { const m = s.match(re); assert.ok(m, String(re)); return m[0]; };
  const code = [grab(/const PW_MIN = 12;/), grab(/const PW_SYMBOLS = .*;/), grab(/function passwordChecks\(pw\) \{[\s\S]*?\n  \}/),
    grab(/const PW_MAX_BYTES = 72;/), grab(/const PW_TOO_LONG = .*;/), grab(/function passwordBytes\(pw\) \{[\s\S]*?\n  \}/),
    grab(/function passwordProblem\(pw\) \{[\s\S]*?\n  \}/)].join('\n') + '\n({ passwordProblem, passwordBytes })';
  const P = vm.runInNewContext(code, { TextEncoder });
  const ok = 'Correct Horse Battery Staple 2027!';
  assert.equal(P.passwordProblem(ok), null);
  assert.equal(P.passwordProblem('Correct Horse Battery Staple 2027! and a long passphrase that keeps going on'), 'Use 72 characters or fewer.');
  assert.equal(P.passwordProblem('Aa1!' + 'x'.repeat(68)), null);   // exactly 72 bytes
  assert.equal(P.passwordProblem('Aa1!' + 'é'.repeat(35)), 'Use 72 characters or fewer.');   // 39 characters, 74 bytes
  assert.match(s, /case "validation_failed": case "bad_json":\s*\/\/ R326[^\n]*\n\s*if \(\(ctx === "password" \|\| ctx === "signup"\) && \(error\.pwTooLong \|\| \/72\|too long/);
  for (const f of ['login.html', 'reset-password.html']) {
    const h = r(f); const news = h.match(/<input id="[a-z_0-9]+" type="password"[^>]*autocomplete="new-password"[^>]*>/g) || [];
    assert.ok(news.length >= 2, f); for (const i of news) assert.match(i, /maxlength="72"/, f + ': ' + i.slice(0, 40));
  }
});

t('MAIL_INPUTS-03: a GSTIN from another state is pointed out (warning only)', () => {
  const C = require('../public/cc-inputs.js');
  assert.equal(C.gstStateWarn('27AABCU9603R1ZM', 'Telangana', 'IN'), 'This GSTIN is for Maharashtra (27), but your studio is in Telangana (36). Check it before you save - you can still save it.');
  assert.equal(C.gstStateWarn('36AABCU9603R1ZM', 'Telangana', 'IN'), '');
  assert.equal(C.gstStateWarn('28AABCU9603R1ZM', 'Andhra Pradesh', 'IN'), '');   // old Andhra code still fine
  assert.equal(C.gstStateWarn('27AABCU9603R1ZM', 'Telangana', 'AE'), '');
  assert.equal(C.gstStateWarn('', 'Telangana', 'IN'), '');
  assert.equal(C.gstStateWarn('27AABCU9603R1ZM', '', 'IN'), '');
  const cc = r('cc-inputs.js'), ctl = r('control.html');
  assert.match(cc, /p\.className = "mnote gst-warn"; p\.setAttribute\("role", "status"\)/);
  assert.match(ctl, /HelmCCInputs\.gstWarnCheck\(\)/);
  // the save never reads the warning
  assert.doesNotMatch(ctl, /gstStateWarn\(/);
});

t('MAIL_INPUTS-04: number boxes name what they removed; phone with letters only blocks Save', () => {
  for (const f of ['store-api.js', 'client-api.js']) {
    const s = r(f);
    // R327 (QUOTE-07): an "e" after digits refuses the box ("1e5" was 15); otherwise the same note
    assert.match(s, /if \(e\.key === "e" \|\| e\.key === "E" \|\| e\.key === "\+"\) \{ e\.preventDefault\(\); (if \([^\n]*refuse\(el, "notnumber"\); return; \} )?negHint\(el, "Numbers only/, f);
    assert.match(s, /if \(gone\) negHint\(el, "Numbers only \\u2014 removed \\u201c" \+ gone\.slice\(0, 12\) \+ "\\u201d", 4000\);/, f);
    assert.match(s, /if \(!digits\) el\.setAttribute\("data-phone-junk", "1"\);/, f);
  }
  const p = r('phone-input.js');
  assert.match(p, /if \(!\/\[\\d\\s\\-\(\)\+\]\/\.test\(e\.key\)\) \{ e\.preventDefault\(\); if \(!nat\(\)\) markJunk\(true\); note\(/);
  assert.match(p, /validate: function \(extra\) \{ var x = extra \|\| \{\}; if \(keptSample\(\)\) return validate\(pristine\); if \(junk && !nat\(\)\) return \{ ok: false, error: "Enter a valid phone number - use digits only\." \};/);
  assert.match(p, /set: function \(v\) \{ markJunk\(false\); setFrom/);
  assert.match(r('leads.html'), /if\(!\$\("#f_phone"\)\.value\.trim\(\) && \$\("#f_phone"\)\.getAttribute\("data-phone-junk"\)==="1"\)\{ fail\("Enter a valid phone number - use digits only\.",\$\("#f_phone"\)\); return; \}/);
  assert.match(r('theme.css'), /\.hp-note\{display:block;[^}]*\}\.hp-note\[hidden\]\{display:none\}/);
  assert.doesNotMatch(p, /innerHTML/);
});

t('MAIL_INPUTS-05: studio name refuses < >, control and right-to-left marks; tabs collapse; at least 2 characters', () => {
  const F = require('../public/signup-flow.js');
  const base = { city: 'Hyderabad', country: 'IN', state: 'Telangana' };
  const nm = (name) => F.detailsCheck(Object.assign({ name }, base));
  assert.match(nm('<script>alert(1)</script>').errors.name, /< or >/);
  assert.match(nm('\u202Egnp.exe Ravi').errors.name, /hidden control characters/);
  assert.match(nm('Ravi\u0007Events').errors.name, /hidden control characters/);
  assert.match(nm('A').errors.name, /at least 2 characters/);
  assert.equal(nm('Ravi\tKumar\nEvents').clean.name, 'Ravi Kumar Events');
  assert.equal(nm('Ravi\tKumar\nEvents').errors.name, undefined);
  assert.equal(nm('Aurora Events').ok, true);
  const C = require('../public/cc-inputs.js');
  assert.equal(C.studioName('A').ok, false); assert.equal(C.studioName('Ab\u202eC').ok, false); assert.equal(C.studioName('Ravi\tKumar').value, 'Ravi Kumar');
  assert.equal(C.studioName('<b>x</b>').ok, false); assert.equal(C.studioName('Aurora Events').ok, true);
});

t('MAIL_INPUTS-06: profile full name box allows 80 (the server limit); a new name needs 2 characters', () => {
  const s = r('auth-ui.js');
  assert.match(s, /field\(sA, "full_name", "Full name", \{ req: setup \|\| hadName, core: true, ac: "name", max: 80,/);
  assert.match(s, /binds\.full_name = HV\.bind\(inputs\.full_name, \{ rule: "name", label: "full name", required: reqName, max: 80,/);
  assert.match(s, /Array\.from\(fields\.full_name\)\.length < 2 && fields\.full_name !== String\(P\.full_name \|\| ""\)\.trim\(\)/);
  assert.match(r('store-api.js'), /const MP_TEXT_MAX = 80,/);
});

console.log('r326-forms: ' + n + ' test(s) passed.');
