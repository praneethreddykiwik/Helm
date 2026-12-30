// r327-vend.test.mjs - R327 VEND group: vendor pop-ups show the server's own reason, check dates / totals / quantities before
// sending, say "Request saved" when nothing was e-mailed, keep a short reason inside the prompt, ask "Discard changes?" on
// Esc / × / outside click, put messages under the field, inventory boxes refuse 0 / 20 instead of changing them, names need
// letters, category is capped, venue phone is checked, phone search and a search on Requests & invoices.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

const VF = require('../public/vendor-flow.js');
const P = VF._pure;
const VC = require('../public/vendor-charges.js');

t('VEND-01: the server reason (22023 / 23514) is shown with a capital letter; technical text is not', () => {
  assert.equal(P.said({ code: '22023', message: 'the time must be within the next 400 days' }), 'The time must be within the next 400 days.');
  assert.equal(P.said({ code: '22023', message: 'TDS cannot be more than the invoice' }), 'TDS cannot be more than the invoice.');
  assert.equal(P.said({ code: '23514', message: 'This quote is not confirmed yet - confirm the booking before adding a vendor bill.' }), 'This quote is not confirmed yet - confirm the booking before adding a vendor bill.');
  assert.equal(P.said({ code: '23514', message: 'new row for relation "vendors" violates check constraint "vendors_category_len425"' }), '');
  assert.equal(P.said({ code: '42501', message: 'permission denied' }), '');
  assert.equal(P.said({ code: 'P0001', message: 'x' }), '');
  assert.equal(VC._pure.said({ code: '23514', message: 'this quote is not confirmed yet' }), 'This quote is not confirmed yet.');
  // used by all three friendly() helpers
  assert.match(r('vendor-flow.js'), /if \(said\(e\)\) return said\(e\);/);
  assert.match(r('vendor-charges.js'), /if \(said\(e\)\) return said\(e\);/);
  assert.match(r('vendor-requests-ui.js'), /F\(\)\._pure\.said \? F\(\)\._pure\.said\(e\) : ""; if \(t\) return t;/);
});

t('VEND-01: Needed on / Reply by are checked before sending', () => {
  const now = Date.parse('2026-12-30T10:00:00Z'), today = '2026-12-30';
  assert.equal(P.checkDates('2020-01-01', null, '', now, today).error, 'Needed on cannot be in the past.');
  assert.equal(P.checkDates('2028-06-01', null, '', now, today).error, 'The date must be within the next 400 days.');
  assert.equal(P.checkDates('2027-01-20', null, '', now, today), null);
  assert.equal(P.checkDates('2027-06-20', Date.parse('2027-06-01T14:30:00Z'), '2027-06-01', now, today).field, 'rb');
  assert.equal(P.checkDates('2027-01-20', now + 10 * 60000, '2026-12-30', now, today).error, 'Reply by must be between 30 minutes and 30 days from now.');
  assert.equal(P.checkDates('2027-01-05', Date.parse('2027-01-10T14:30:00Z'), '2027-01-10', now, today).error, 'Reply by cannot be after the Needed on date.');
  assert.equal(P.checkDates('2027-01-20', Date.parse('2027-01-10T14:30:00Z'), '2027-01-10', now, today), null);
  const s = r('vendor-flow.js');
  assert.match(s, /dc = checkDates\(day\.value, rbIso \? Date\.parse\(rbIso\) : null, rb\.value, Date\.now\(\), today\(\)\);/);
});

t('VEND-01: Record answer needs a quantity and a price above 0 before sending', () => {
  const s = r('vendor-flow.js');
  assert.match(s, /"Enter a quantity for at least one product, or press Not available\."/);
  assert.match(s, /"Enter the price \(above 0\)\."/);
});

t('VEND-01: Approve invoice checks TDS and Pay by; Reassign note has no < or >', () => {
  const s = r('vendor-requests-ui.js');
  assert.match(s, /TDS cannot be more than the invoice \(/);
  assert.match(s, /Pay by must be within a year of the invoice date/);
  assert.match(s, /Leave out < and > in the note\./);
});

t('VEND-07: a huge quantity or total is refused on the client', () => {
  assert.match(P.checkLines([{ name: 'Chairs', qty: '9999999999', price: '999999999999' }]).error, /^Up to /);
  assert.equal(P.checkLines([{ name: 'Chairs', qty: '1000', price: '999999999999' }]).error, 'The total of Chairs is too large.');
  assert.equal(P.checkLines([{ name: 'Chairs', qty: '600000', price: '1000000' }, { name: 'Tables', qty: '600000', price: '1000000' }]).error, 'The total is too large.');
  assert.ok(P.checkLines([{ name: 'Chairs', qty: '3', price: '100' }]).lines);
});

t('VEND-02: "Request saved" and "Nothing was e-mailed" when the e-mail box was unticked', () => {
  const row = { vendor_name: 'Partner A', contact_email: 'a@x.test' };
  assert.equal(P.sentText(row, true).title, 'Request sent');
  assert.equal(P.sentText(row, false).title, 'Request saved');
  assert.match(P.sentText(row, false).text, /^Nothing was e-mailed\. Share this link:/);
  assert.equal(P.sentText(Object.assign({ mail: { queued: false } }, row), true).title, 'Request saved');
  assert.equal(P.sentText({ vendor_name: 'B' }, true).title, 'Request saved');
  assert.match(r('vendor-flow.js'), /sent\(row, p\.send\);/);
  assert.match(r('vendor-requests-ui.js'), /shareFromRow\(row, !!send\.checked\)/);
});

t('VEND-03: short reasons are refused inside the prompt', () => {
  const s = r('vendor-requests-ui.js');
  const src = s.match(/function reason3\(v\) \{[^\n]*\}/)[0];
  const f = vm.runInNewContext('(' + src.replace('function reason3', 'function') + ')');
  assert.equal(f('ab'), 'Write at least 3 characters.');
  assert.equal(f('<b>no</b>'), 'Leave out < and >.');
  assert.equal(f('busy'), null);
  assert.equal((s.match(/validate: reason3/g) || []).length, 3);
  assert.match(r('vendor-charges.js'), /required: true, validate: function \(x\)/);
});

t('VEND-04: Esc / × / outside click ask before throwing typing away', () => {
  const f = r('vendor-flow.js');
  assert.match(f, /box\.cancel = function \(\) \{/);
  assert.match(f, /x\.addEventListener\("click", function \(\) \{ box\.cancel\(\); \}\);/);
  assert.match(f, /if \(e\.target === wrap\) box\.cancel\(\);/);
  assert.doesNotMatch(f, /btn\("Cancel", function \(\) \{ d\.close\(null\); \}\)/);
  const u = r('vendor-requests-ui.js');
  assert.match(u, /closeBtn\.addEventListener\("click", ask\);/);
  assert.match(u, /U\(\)\.confirmDiscard\(function \(\) \{ return typed; \}\)/);
  assert.match(r('venues-admin.js'), /BPUI\.confirmDiscard\(function \(\) \{ return typed; \}\)/);
});

t('VEND-05: inventory boxes keep 0 / 20 so the page refuses them with a message', () => {
  const s = r('inventory.html');
  for (const id of ['rv_qty', 'co_qty', 'ss_buffer', 'i_qty']) assert.match(s, new RegExp('<input id="' + id + '"[^>]*data-no-clamp'), id);
});

t('VEND-06: messages under the field (partner, item, sheets)', () => {
  assert.match(r('vendors.html'), /failAt\("#v_name","Name is required\."\)/);
  assert.match(r('inventory.html'), /imFail\("#i_name","Name is required\."\)/);
  const u = r('vendor-requests-ui.js');
  assert.match(u, /function fieldFail\(errEl, el, msg\)/);
  assert.match(u, /return fieldFail\(errEl, amt, "Enter an amount above 0/);
});

t('VEND-08 / VEND-12: events sorted by date, unconfirmed marked, Needed on filled from the event', () => {
  const s = r('vendor-flow.js');
  assert.match(s, /\.sort\(byDate\)\.slice\(0, 200\)/);
  assert.match(s, /" · not confirmed yet"/);
  assert.match(s, /if \(q && q\.eventDate && !day\.value\) day\.value = String\(q\.eventDate\)\.slice\(0, 10\);/);
  const src = s.match(/function byDate\(a, b\) \{[^\n]*\}/)[0];
  const f = vm.runInNewContext('(' + src.replace('function byDate', 'function') + ')');
  const l = [{ code: 'VND-012', eventDate: '2027-02-01' }, { code: 'VND-013' }, { code: 'VND-011', eventDate: '2027-01-10' }, { code: 'VND-010', eventDate: '2027-01-10' }].sort(f);
  assert.deepEqual(l.map((x) => x.code), ['VND-010', 'VND-011', 'VND-012', 'VND-013']);
});

t('VEND-09: names need letters; inventory quantity at most 1,000,000', () => {
  assert.match(VC._pure.check({ label: '12345', amount: '5', state: 'asked' }).error, /in words/);
  const HV = require('../public/form-validate.js');
  assert.equal(HV.rules.text('12345', { label: 'Name', letters: true }).ok, false);
  assert.equal(HV.rules.text('12345', { label: 'Name' }).ok, true);
  assert.match(r('inventory.html'), /field:"Total quantity",max:Math\.max\(1000000,/);
  const cx = vm.createContext({}); cx.globalThis = cx; vm.runInContext(r('venues-core.js'), cx);
  const V = cx.HelmVenues, base = { seated_capacity: '100', length: '10', width: '10' };
  assert.ok(V.validate(Object.assign({ name: '12345' }, base), 'm').errors.some((e) => e.field === 'name'));
  assert.ok(V.validate(Object.assign({ name: 'Lotus Hall' }, base), 'm').ok);
});

t('VEND-10: category maxlength 200; venue contact phone checked', () => {
  assert.match(r('vendors.html'), /<input id="v_cat" maxlength="200"/);
  const cx = vm.createContext({}); cx.globalThis = cx; vm.runInContext(r('venues-core.js'), cx);
  const V = cx.HelmVenues, base = { name: 'Lotus Hall', seated_capacity: '100', length: '10', width: '10' };
  assert.ok(V.validate(Object.assign({ contact_phone: '12' }, base), 'm').errors.some((e) => e.field === 'contact_phone'));
  assert.ok(V.validate(Object.assign({ contact_phone: '+91 98765 43210' }, base), 'm').ok);
});

t('VEND-11: Paid on required; phone search by digits; a search on Requests & invoices', () => {
  const u = r('vendor-requests-ui.js');
  assert.match(u, /if \(!day\.value \|\| day\.value > td\) return fieldFail\(errEl, day, "Pick the day it was paid, today or before\."\);/);
  const v = r('vendors.html');
  const src = v.match(/function searchText\(f\)\{[^\n]*\}/)[0];
  const f = vm.runInNewContext('(' + src.replace('function searchText', 'function') + ')');
  assert.equal(f('98765 00003'), '9876500003');
  assert.equal(f('+91 98765-00003'), '9876500003');
  assert.equal(f('Spotlight'), 'Spotlight');
  assert.match(v, /id="vrqSearch"/);
  const fs = u.match(/function found\(r, q\) \{[\s\S]*?\n  \}/)[0];
  const g = vm.runInNewContext('(' + fs.replace('function found', 'function') + ')');
  assert.equal(g({ vendor_name: 'Partner B', what: 'Chairs', event_code: 'VND-012' }, 'chairs vnd-012'), true);
  assert.equal(g({ vendor_name: 'Partner B', what: 'Chairs' }, 'tables'), false);
});

console.log('r327-vend: ' + n + ' passed');
