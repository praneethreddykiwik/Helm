// R310 (17 Dec 2026): Settings > General has no accent colour box any more (a stored colour is kept, never cleared),
// and Plan & billing no longer asks the company details a second time: name, address, city, state, country and GSTIN
// come from General unless "Use a different name or address on Helm's invoices" is ticked (ticked by itself when the
// stored values already differ). Required: main contact name + e-mail, billing e-mail.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const r = (p) => readFileSync(new URL('../public/' + p, import.meta.url), 'utf8');
const CTL = r('control.html'), AUTH = r('auth-ui.js'), OB = r('onboarding.js'), CAT = r('search-catalog.js'), TOURS = r('page-tours.js');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const J = (x) => JSON.parse(JSON.stringify(x));
const P = vm.runInNewContext('(function(){' + AUTH.slice(AUTH.indexOf('  var ACC_SYNC = '), AUTH.indexOf('  // B12: human labels for the tax-ID'))
  + ' return { ACC_SYNC, ACC_REQ, accGeneral, accDiffers, accSyncPatch, accRequired }; })()');

const ORG = { gst_number: '36abcde1234f1z5', timezone: 'Asia/Kolkata', brand: { accent: '#123456', billing: { legal_name: 'Aurora Events LLP', line1: '12 Road', line2: '', city: 'Hyderabad', state: 'Telangana', pin: '500034', country: 'IN' } } };

t('accent: no box in General or the setup wizard; the stored colour is kept by both saves', () => {
  assert.doesNotMatch(CTL, /id="o_accent"|Accent colour/);
  assert.doesNotMatch(OB.slice(OB.indexOf('if (kind === "brand")'), OB.indexOf('if (kind === "payment")')), /sfld\(kind, "accent"|ob_s_accent_pick/);
  // General: the brand object is the SAVED one (orgBrand, re-read just before) with only logo + phone set over it
  assert.match(CTL, /brand:Object\.assign\(\{\}, orgBrand, \{ logo:logo\|\|null, phone:phone\?phone\.slice\(0,40\):null \}\)/);
  const win = {}; vm.runInNewContext(r('onboarding-wizard.js'), { window: win, globalThis: win, self: win });
  const W = win.HelmOnbWizard || vm.runInNewContext('this', win).HelmOnbWizard;
  assert.equal(W.brandPatch({ brand: { accent: '#123456', phone: '1' } }, { logo: 'https://x.io/a.png', accent: '' }).brand.accent, '#123456');
  assert.ok(!('accent' in W.brandPatch({ brand: {} }, { logo: '' }).brand), 'a new studio gets no colour written (stays on Helm green)');
  assert.doesNotMatch(CAT, /Accent colour|accent colour/);
});

t('General row -> account fields (address joined, country code, GSTIN upper case)', () => {
  assert.deepEqual(J(P.accGeneral(ORG)), { legal_business_name: 'Aurora Events LLP', billing_address: '12 Road, 500034', city: 'Hyderabad', state: 'Telangana', country: 'IN', gstin: '36ABCDE1234F1Z5', timezone: 'Asia/Kolkata' });
  assert.deepEqual(J(P.accGeneral({})), { legal_business_name: '', billing_address: '', city: '', state: '', country: '', gstin: '', timezone: '' });
});

t('the tick box starts ticked only when a stored value differs from General (nothing stored is hidden)', () => {
  const g = P.accGeneral(ORG);
  assert.equal(P.accDiffers({}, g), false, 'new studio: empty account');
  assert.equal(P.accDiffers({ legal_business_name: 'aurora events llp', billing_address: '12 Road,500034', city: 'Hyderabad' }, g), false, 'same, other spelling');
  assert.equal(P.accDiffers({ billing_address: '9 Other Street' }, g), true);
  assert.equal(P.accDiffers({ city: 'Pune' }, P.accGeneral({})), true, 'General empty, account filled');
  assert.equal(P.accDiffers({}, null), true, 'General not readable: show the boxes');
});

t('Save when not ticked writes General values; empty never clears; only what the server accepts', () => {
  const g = P.accGeneral(ORG);
  assert.deepEqual(J(P.accSyncPatch({}, g)), { legal_business_name: 'Aurora Events LLP', billing_address: '12 Road, 500034', city: 'Hyderabad', state: 'Telangana', country: 'IN', gstin: '36ABCDE1234F1Z5', timezone: 'Asia/Kolkata' });
  assert.deepEqual(J(P.accSyncPatch({ city: 'Hyderabad', state: 'Telangana', country: 'IN', gstin: '36ABCDE1234F1Z5', timezone: 'Asia/Kolkata', legal_business_name: 'Aurora Events LLP', billing_address: '12 Road, 500034' }, g)), {}, 'nothing changes');
  const empty = P.accSyncPatch({ city: 'Pune', gstin: '36ABCDE1234F1Z5' }, P.accGeneral({}));
  assert.deepEqual(J(empty), {}, 'an empty General value never clears a stored one');
  const ae = P.accSyncPatch({}, P.accGeneral({ gst_number: '100123456700003', brand: { billing: { country: 'AE' } } }));
  assert.ok(!('gstin' in ae) && ae.country === 'AE', 'a non-Indian tax number is not put in the GSTIN box (the server would refuse it)');
  assert.deepEqual(J(P.accSyncPatch({}, g, ['timezone'])), { timezone: 'Asia/Kolkata' }, 'ticked: only the timezone follows General');
  // the card: ticked -> the six fields are never taken from General
  const card = AUTH.slice(AUTH.indexOf('  function accountCard(st) {'), AUTH.indexOf('  function subscriptionStatus() {'));
  assert.match(card, /accSyncPatch\(a, gg, ticked \? \["timezone"\] : ACC_SYNC\.concat\("timezone"\)\)/);
  assert.match(card, /if \(!ticked && ACC_SYNC\.indexOf\(f\[0\]\) >= 0\) return;/);
  assert.match(card, /if \(!\(k in patch\)\) patch\[k\] = add\[k\];/, 'never over a box the person typed');
});

t('required: main contact name + e-mail and billing e-mail, with clear messages', () => {
  const em = (v) => (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v) ? { ok: true } : { ok: false, error: 'Enter a valid email address' });
  assert.deepEqual(J(P.accRequired({}, em)).map((x) => x.key), ['primary_contact_name', 'primary_contact_email', 'billing_contact_email']);
  assert.match(P.accRequired({ primary_contact_name: 'A', primary_contact_email: 'a@b.in' }, em)[0].msg, /billing e-mail/);
  assert.match(P.accRequired({ primary_contact_name: 'A', primary_contact_email: 'bad', billing_contact_email: 'a@b.in' }, em)[0].msg, /valid email.*main contact/);
  assert.deepEqual(J(P.accRequired({ primary_contact_name: 'A', primary_contact_email: 'a@b.in', billing_contact_email: 'x@b.in' }, em)), []);
  const card = AUTH.slice(AUTH.indexOf('  function accountCard(st) {'), AUTH.indexOf('  function subscriptionStatus() {'));
  assert.match(card, /if \(miss\.length\) \{[\s\S]*?return;\s*\}/, 'nothing is sent while a required box is empty');
  assert.match(card, /class: "acc-req", "aria-hidden": "true" \}, " \*"/);
  assert.match(card, /if \(mirror && String\(pe\.value\)\.trim\(\)\) be\.value = pe\.value\.trim\(\);/, 'billing e-mail starts from the contact e-mail');
});

t('card: no Copy from General, no timezone box, plain intro, roles without rights see nothing, tour + search updated', () => {
  assert.doesNotMatch(AUTH, /Copy from General|acc_copy/);
  const card = AUTH.slice(AUTH.indexOf('  function accountCard(st) {'), AUTH.indexOf('  function subscriptionStatus() {'));
  assert.match(card, /if \(f\[0\] === "timezone"\) return;/);
  assert.match(CTL.slice(CTL.indexOf('id="accCard"'), CTL.indexOf('id="accBody"')), /Helm uses these to bill your studio and reach you\. Clients never see them\./);
  assert.match(card, /if \(!a \|\| !a\.can_edit\) \{ box\.hidden = true; return; \}/);
  assert.match(card, /Use a different name or address on Helm's invoices/); assert.match(card, /href: "#general"[^)]*\}, "Change in General"\)/);
  assert.doesNotMatch(TOURS, /Copy from General/);
});

console.log(`r310-billing: ${n} passed`);
