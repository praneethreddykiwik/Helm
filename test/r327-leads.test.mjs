// r327-leads.test.mjs - R327 LEADS group: Esc in the phone country list closes only the list, form errors show under
// their field (lead, nurture, invitation, media), budget is refused instead of cut, a pasted non-number keeps the phone
// junk mark, names need letters, auto-greeting needs a date, invitations need name/date/venue to publish, media links
// must be real https links, and the Getting started chip scrolls to its list.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

t('LEADS-01: BPUI and the vendor dialog leave Esc to an open phone country list', () => {
  assert.match(r('store-api.js'), /if \(doc\.querySelector\("\.uip-pop, \.hp-pop:not\(\[hidden\]\)"\)\) return;/);
  // merged with VEND-03: the vendor dialog's Esc also leaves an open prompt / BPUI dialog alone, then cancels (asks first)
  assert.match(r('vendor-flow.js'), /if \(doc\.querySelector\("\.uip-pop, \.hp-pop:not\(\[hidden\]\)"\)[^\n]*\) return; e\.stopPropagation\(\); box\.cancel\(\);/);
  // the phone list hides its pop with the hidden attribute (so :not([hidden]) means "open")
  const p = r('phone-input.js');
  assert.match(p, /pop\.hidden = false; btn\.setAttribute\("aria-expanded", "true"\)/);
  assert.match(p, /pop\.hidden = true; btn\.setAttribute\("aria-expanded", "false"\)/);
});

t('LEADS-04: the paste handler\'s own input event does not clear the junk mark', () => {
  const p = r('phone-input.js');
  assert.match(p, /var junk = false, pasting = false, noteEl = null;/);
  assert.match(p, /if \(junk && \(nat\(\) \|\| \(!pasting && !NATIVE\.get\.call\(input\)\)\)\) markJunk\(false\);/);
  assert.match(p, /pasting = true; try \{ input\.dispatchEvent\(new Event\("input", \{ bubbles: true \}\)\); \} finally \{ pasting = false; \}/);
});

t('shared BPUI.fieldError: message under the field, aria-invalid, focus; clears on edit', () => {
  const s = r('store-api.js');
  assert.match(s, /function fieldError\(el, msg, o\) \{/);
  assert.match(s, /fieldError: fieldError,/);
  // small runtime check with a fake DOM
  const src = s.match(/  function fieldError\(el, msg, o\) \{[\s\S]*?\n  \}\n/)[0];
  const mk = (tag) => { const n = { tag, attrs: {}, cls: new Set(), parentNode: null, isConnected: true, kids: [], ls: {},
    setAttribute(k, v) { this.attrs[k] = String(v); }, getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }, removeAttribute(k) { delete this.attrs[k]; },
    classList: null, addEventListener(e, f) { (this.ls[e] = this.ls[e] || []).push(f); }, removeEventListener(e, f) { this.ls[e] = (this.ls[e] || []).filter((x) => x !== f); },
    insertBefore(c) { c.parentNode = this; this.kids.push(c); }, removeChild(c) { this.kids = this.kids.filter((x) => x !== c); c.parentNode = null; c.isConnected = false; },
    scrollIntoView() { this.scrolled = true; }, focus() { this.focused = true; }, closest() { return null; } };
    n.classList = { add: (c) => n.cls.add(c), remove: (c) => n.cls.delete(c) }; return n; };
  const parent = mk('div'), input = mk('input'); input.id = 'f_x'; input.parentNode = parent; input.nextSibling = null; input.ownerDocument = { createElement: mk };
  const fe = vm.runInNewContext('var seq=0;(' + src.trim().replace('function fieldError', 'function fieldError') + ')', { document: input.ownerDocument });
  fe(input, 'Enter a number.');
  assert.equal(input.getAttribute('aria-invalid'), 'true');
  assert.ok(input.cls.has('fv-error'));
  assert.equal(parent.kids.length, 1); assert.equal(parent.kids[0].textContent, 'Enter a number.');
  assert.match(input.getAttribute('aria-describedby'), /f_x_fe/);
  assert.ok(input.focused && input.scrolled);
  input.ls.input.slice().forEach((f) => f());
  assert.equal(input.getAttribute('aria-invalid'), null);
  assert.equal(parent.kids.length, 0);
  // a HelmValidate-bound field uses its own line
  let got = null; const bound = Object.assign(mk('input'), { _fv: { setError: (m) => { got = m; } } });
  fe(bound, 'Bad email.'); assert.equal(got, 'Bad email.'); assert.ok(bound.focused);
});

t('LEADS-02/03/08: lead form - every error names its field, budget not clamped, name needs a letter', () => {
  const s = r('leads.html');
  assert.match(s, /<input id="f_budget" type="number" min="0" max="10000000000" step="any" data-no-clamp /);
  assert.match(s, /const fail=\(m,el\)=>\{/);
  assert.match(s, /if\(el&&window\.BPUI&&BPUI\.fieldError\) BPUI\.fieldError\(el,m\);/);
  for (const f of ['Contact name is required.",\\$\\("#f_name"\\)', 'Guest count: enter a valid number.",\\$\\("#f_guests"\\)',
    'fail\\(bv\\.error,\\$\\("#f_budget"\\)\\)', 'fail\\(gv\\.error,\\$\\("#f_guests"\\)\\)', 'fail\\(gl\\.error,\\$\\("#f_guests"\\)\\)',
    'Event date can\'t be in the past.",de\\)', 'Birthday can\'t be in the future.",\\$\\("#f_bday"\\)', 'Anniversary can\'t be in the future.",\\$\\("#f_anniv"\\)',
    'fail\\(ev\\.error,\\$\\("#f_email"\\)\\)', 'fail\\(pv\\.error,\\$\\("#f_phone"\\)\\)', 'use digits only.",\\$\\("#f_phone"\\)\\)'])
    assert.match(s, new RegExp(f), f);
  // the only fail() without a field is the server error after the save
  const plain = (s.match(/fail\([^;]*?\);/g) || []).filter((x) => !/,\$\(|,de\)|^fail\(\(m,el\)/.test(x));
  assert.deepEqual(plain.map((x) => x.slice(0, 30)), ['fail(BPUI.friendlyError(err,{a']);
  assert.match(s, /if\(!\/\\p\{L\}\/u\.test\(name\)\)\{ fail\("Write the contact name in letters, not only numbers\.",\$\("#f_name"\)\); return; \}/);
  assert.match(s, /HV\.bind\(\$\("#f_name"\),\{rule:"leadName",label:"Contact name",max:80,required:true\}\)/);
  assert.match(s, /if\(i\._fv\) i\._fv\.reset\(\); else if\(i\.__fe&&window\.BPUI&&BPUI\.fieldError\) BPUI\.fieldError\(i,""\);/);
  const letter = /\p{L}/u; assert.ok(!letter.test('12345')); assert.ok(letter.test('Priya')); assert.ok(letter.test('\u092A\u094D\u0930\u093F\u092F\u093E'));
});

t('LEADS-05/06/07: nurture Add - junk phone, auto-send without date, digits-only name, future birthday; under the field', () => {
  const s = r('nurture.html');
  assert.match(s, /const bad=\(id,m,t\)=>\{ const el=\$\("#"\+id\); if\(BPUI\.fieldError\) BPUI\.fieldError\(el,m\);/);
  assert.match(s, /if\(!v\.n_phone\.trim\(\) && \$\("#n_phone"\)\.getAttribute\("data-phone-junk"\)==="1"\)\{ bad\("n_phone","Enter a valid phone number - use digits only\."\); return; \}/);
  assert.match(s, /if\(v\.n_auto && !v\.n_occd\)\{ bad\("n_occd","Pick the occasion date to auto-send a greeting\."\); return; \}/);
  assert.match(s, /bad\("n_name","Write the name in letters, not only numbers\."\)/);
  assert.match(s, /\/\^\(birthday\|anniversary\|client_anniversary\)\$\/\.test\(v\.n_type\) && v\.n_occd>BPStore\.todayLocal\(\)/);
  // every check runs before the form is reset and the row is queued
  const add = s.slice(s.indexOf('function addOne()'), s.indexOf('resetForm(); $("#n_name").focus();'));
  assert.ok(add.includes('n_auto && !v.n_occd') && add.includes('data-phone-junk'));
});

t('LEADS-09/10/11: invitation - publish needs name or headline, date, venue; https song; error at the field', () => {
  const s = r('invite-studio.html');
  const src = s.match(/  function inputProblem\(g,publish\)\{[\s\S]*?\n  \}\n/)[0];
  const els = {}; const $ = (sel) => (els[sel] = els[sel] || { id: sel.slice(1), a: {}, setAttribute(k, v) { this.a[k] = v; } });
  const ip = vm.runInNewContext('(' + src.trim().replace('function inputProblem', 'function inputProblem') + ')', { $, MAP_RE: /^https:\/\/[^\s"'<>\\]+$/i, mapUrlOk: () => false, BASE: null });
  const g = (d) => ({ data: Object.assign({ names: 'A & B', date: '2027-02-01', venue: 'Palm' }, d) });
  assert.equal(ip(g({}), true), '');
  assert.equal(ip(g({ names: '', headline: '' }), true), 'To publish, add the name or headline - guests see this invitation.'); assert.equal(ip.at.id, 'f_names');
  assert.equal(ip(g({ names: '', headline: 'Annual day' }), true), '');
  assert.equal(ip(g({ date: '' }), true), 'To publish, add the event date - guests see this invitation.'); assert.equal(ip.at.id, 'f_date');
  assert.equal(ip(g({ venue: '' }), true), 'To publish, add the venue name - guests see this invitation.'); assert.equal(ip.at.id, 'f_venue');
  assert.equal(ip(g({ names: '', venue: '', date: '' })), '', 'a draft may be incomplete');
  assert.match(ip(g({ music: 'http://x.com/a.mp3' })), /Song link must start with https:\/\//); assert.equal(ip.at.id, 'f_musicUrl');
  assert.equal(ip(g({ music: 'https://x.com/a.mp3' })), '');
  assert.match(ip(g({ mapUrl: 'maps.google.com/x' })), /Map link/); assert.equal(ip.at.id, 'f_mapUrl');
  assert.match(ip(g({ rsvpBy: '2027-03-01' })), /Reply by/); assert.equal(ip.at.id, 'f_rsvpBy'); assert.equal(els['#f_date'].a['aria-invalid'], 'true');
  assert.match(s, /if\(publish\)\{ const bad=inputProblem\(gather\(\),true\); if\(bad\)\{ showProblem\(bad\); return; \} \}/);
  assert.match(s, /bad=publish\?inputProblem\(g,true\):""; if\(bad\)\{ showProblem\(bad\); return; \}/);
  assert.equal((s.match(/setMsg\(bad,"err"\)/g) || []).length, 1, 'only showProblem calls setMsg for input problems');
  assert.match(s, /const live=\(\)=>\(site&&site\.status==="published"\)\?"live":false;/);
  assert.match(s, /\{ const bad=inputProblem\(gather\(\),live\(\)\); if\(bad\)\{ showProblem\(bad\); return; \} \}/);
});

t('LEADS-12: media + Add - empty says so, only real https links with a host', () => {
  const s = r('media.html');
  assert.match(s, /if\(!url\)\{ bad\("Paste a full https:\/\/ link\."\); return; \}/);
  const ok = (url) => { let u = null; try { u = /\s/.test(url) ? null : new URL(url); } catch (_) {} return !!(u && u.protocol === 'https:' && /^[^.]+\..+[^.]$/.test(u.hostname)); };
  assert.match(s, /let u=null; try\{ u=\/\\s\/\.test\(url\)\?null:new URL\(url\); \}catch\(_\)\{\}/);
  assert.match(s, /if\(!u\|\|u\.protocol!=="https:"\|\|!\/\^\[\^\.\]\+\\\.\.\+\[\^\.\]\$\/\.test\(u\.hostname\)\)/);
  assert.equal(ok('https://'), false); assert.equal(ok('https://exa mple.com/x.jpg'), false); assert.equal(ok('http://example.com/x.jpg'), false);
  assert.equal(ok('https://localhost/x'), false); assert.equal(ok('https://example.com/x.jpg'), true); assert.equal(ok('https://cdn.a.b.co/p?q=1'), true);
});

t('LEADS-13: the Getting started chip scrolls its list into view when it opens', () => {
  assert.match(r('shell-b-dash.js'), /if \(open\) \{ try \{ gs\.scrollIntoView\(\{ block: "start", behavior: "smooth" \}\); \}/);
});

console.log(`r327-leads: ${n} checks passed`);
