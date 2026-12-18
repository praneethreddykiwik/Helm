// R308 (17 Dec 2026): Settings put in order. Every old section, card and #hash is still reachable, the menu order is the agreed
// one, no id appears twice, folded parts open for search / links / errors, and nothing about saving changed.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const r = (p) => readFileSync(new URL('../public/' + p, import.meta.url), 'utf8');
const CTL = r('control.html'), CS = r('control-split.js'), CSS = r('control-split.css'), AUTH = r('auth-ui.js');
const CAT = createRequire(import.meta.url)('../public/search-catalog.js');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const J = (x) => JSON.parse(JSON.stringify(x));   // out of the vm's realm
const lit = (re) => J(vm.runInNewContext('(' + CS.match(re)[1] + ')'));
const SECTIONS = lit(/var SECTIONS=(\[[\s\S]*?\n  \]);/), LEGACY = lit(/Object\.assign\(HASH,(\{.*?\})\);/), CARDAT = lit(/var CARDAT=(\{.*?\});/);
const HASH = Object.assign({}, ...SECTIONS.map((s) => ({ [s.hash]: s.key })), LEGACY);
const body = CTL.slice(CTL.indexOf('<div id="pane-pricing">'), CTL.indexOf('</main>'));

// classify() run on every card of the page, with the few DOM calls it uses
const classify = (trial) => {
  const src = CS.slice(CS.indexOf('  function classify(c){'), CS.indexOf('  var PANES=['));
  return vm.runInNewContext(`(function(){ function h3(c){return c.h3;} function paneKey(c){return c.pane;} ${src} return classify; })()`,
    { document: { documentElement: { classList: { contains: () => trial } } } });
};
const cards = []; { let pane = '';
  for (const m of body.matchAll(/<div id="pane-(\w+)"|<div class="card([^"]*)"(?: id="(\w+)")?[^>]*>(?:\s*<h3[^>]*>([^<]*))?/g)) {
    if (m[1]) { pane = m[1]; continue; }
    const at = body.slice(m.index, m.index + 600);
    cards.push({ id: m[3] || '', h3: (m[4] || (/cx-title">([^<]*)/.exec(at) || [])[1] || '').replace(/&amp;/g, '&').trim(), pane, cls: m[2],
      querySelector: (s) => (s === '#o_name' ? m[3] === 'orgCard' || null : null), classList: { contains: (c) => m[2].includes(c) } });
  } }
const secOf = (id, trial = false) => classify(trial)(cards.find((c) => c.id === id));

t('the menu: 6 groups in the agreed order, every section with a label, an icon and one line of explanation', () => {
  assert.deepEqual([...new Set(SECTIONS.map((s) => s.group))], ['Studio', 'Quotes & money', 'Floor plans', 'Team', 'Messages & reminders', 'Data']);
  assert.deepEqual(SECTIONS.map((s) => s.label), ['General', 'Plan & billing', 'Hide amounts (privacy PIN)',
    'Pricing & coupons', 'Payment schedules', 'Money rules & event stages', 'Menus & catalog', 'Client links & packages',
    'Floor plan prices & limits', 'Layout rules', 'Layout templates', 'Venues', 'Photo renders',
    'Users & invites', 'Roles & access', 'Crew & shifts',
    'Notifications', 'Team reminders', 'Client messages & WhatsApp', 'Automations',
    'Import & custom fields', 'Links going out', 'Data & compliance']);
  const icons = lit(/var IC=(\{[\s\S]*?\n  \});/);
  for (const s of SECTIONS) { assert.ok(icons[s.icon], s.key + ' icon'); assert.ok(s.desc.length > 20 && s.desc.length < 170, s.key + ' line'); }
  assert.deepEqual(CAT.SECTIONS.map((s) => [s.key, s.label, s.hash]), SECTIONS.map((s) => [s.key, s.label, s.hash]), 'global search lists the same menu');
});

t('every old section key and every old #address still opens something', () => {
  const OLD = ['general', 'billing', 'privacy', 'links', 'outlinks', 'pricing', 'payments', 'catalog', 'rules', 'data', 'users', 'access', 'compliance', 'notify', 'reminders', 'automations', 'renders', 'crew', 'venues', 'ltemplates'];
  const keys = SECTIONS.map((s) => s.key); for (const k of OLD) assert.ok(keys.includes(k), k);
  const OLDHASH = '#general #billing #privacy-pin #client-links #links-going-out #pricing #payment-schedules #menu #layout-rules #data #users #access #compliance #notifications #reminders #automations #renders #crew #venues #layout-templates #account #studio #team #notify #security #link-expiry #pricing-packages #target-margin #catalog #event-reminders #client-reminders #payment-reminders #payment-schedule #quote-validity #whatsapp #enquiry-form #runsheet-reminders #privacy #hide-amounts #pin #ltemplates #storage #links-out #chat-files'.split(' ');
  for (const h of OLDHASH) assert.ok(keys.includes(HASH[h]), h + ' -> ' + HASH[h]);
  // the page tour opens the tour of the same section for each address
  const w = {}; vm.runInNewContext(r('page-tours.js'), { window: w, globalThis: w }); const TH = w.HelmPageTours.HASH;
  for (const h of Object.keys(TH)) assert.equal(TH[h], HASH[h], 'tour ' + h);
  for (const k of keys) assert.ok(w.HelmPageTours.TOURS['control.html'].sections[k], 'tour for ' + k);
});

t('every card has the right section; a #address for one card points at a real card of that section', () => {
  const WANT = { orgCard: 'general', tdControl: 'general', tuControl: 'general', subCard: 'billing', stoCard: 'billing', accCard: 'billing', privPinCard: 'privacy',
    pricingCard: 'pricing', itemPricingCard: 'pricing', tmCard: 'pricing', couponCard: 'pricing', pstCard: 'payments', mlkCard: 'money', smCard: 'money',
    chairCard: 'catalog', plateCard: 'catalog', dishCard: 'catalog', menuCard: 'catalog', lxCard: 'links', qvCard: 'links', pkgFlowCard: 'links',
    objCard: 'floorprices', capCard: 'floorprices', rulesCard: 'rules', ltemplatesCard: 'ltemplates', venuesCard: 'venues', prCard: 'renders',
    um_card: 'users', inv_card: 'users', ts_danger: 'users', accessCard: 'access', crewCfgCard: 'crew', nfCard: 'notify', npCard: 'notify', inboxCard: 'notify', sinCard: 'notify',
    eveCard: 'reminders', trmCard: 'reminders', rsrCard: 'reminders', dlvCard: 'reminders', commsCard: 'messages', lvCard: 'messages', enqCard: 'messages', autoCard: 'automations',
    impCard: 'data', cfCard: 'data', slCard: 'outlinks', expCard: 'compliance', cfrCard: 'compliance' };
  assert.deepEqual(cards.map((c) => c.id).sort(), Object.keys(WANT).sort(), 'the cards of the page');
  for (const id in WANT) assert.equal(secOf(id), WANT[id], id);
  assert.equal(secOf('tdControl', true), 'billing', 'free trial: the sample data card sits under Plan & billing');
  assert.equal(classify(false)({ id: 'evrCard', h3: 'Event reminders', pane: 'notify', querySelector: () => null, classList: { contains: () => false } }), 'reminders');
  for (const h in CARDAT) { const id = CARDAT[h]; if (id === 'evrCard') continue; assert.ok(CTL.includes('id="' + id + '"'), h);
    if (WANT[id] && HASH[h]) assert.equal(HASH[h], WANT[id], h); }
  for (const id of ['cm_wa_num', 'cm_pay_email']) assert.ok(CTL.indexOf('id="' + id + '"') > CTL.indexOf('id="commsCard"'));
});

t('no id twice; nothing that could be typed in is gone', () => {
  const html = CTL.slice(0, CTL.indexOf('<script src="/console-warning.js')), ids = [...html.matchAll(/\sid="([\w-]+)"/g)].map((m) => m[1]);
  assert.deepEqual(ids.filter((x, i) => ids.indexOf(x) !== i), []);
  for (const id of 'o_country o_name o_email o_phone o_location o_logo o_currency o_tz o_gst o_legal o_line1 o_line2 o_city o_locown o_state o_state_sel o_pin o_save lx_on lx_days lx_save qv_save pp_save p_chair p_plate p_gst p_cgst p_svc p_layout p_buffer savePricing tm_pct tm_save pst_save sm_save cap_guests cap_hall saveCaps itemPriceList saveItemPrices co_code co_add cf_add ch_add pl_add dc_add btn-export-gdpr cfr_save pr_save cm_pay_tpl cm_fu_tpl cm_roles cm_save nf_table np_user'.split(' ')) assert.ok(ids.includes(id), id);
});

t('free trial: the same cards are open as before (and only those)', () => {
  const off = lit(/TRIAL_OFF=(\{.*?\});/), offCards = lit(/TRIAL_OFF_CARDS=(\{.*?\});/);
  const open = cards.filter((c) => !off[classify(true)(c)] && !offCards[c.id]).map((c) => c.id).sort();
  assert.deepEqual(open, ['accessCard', 'autoCard', 'capCard', 'chairCard', 'couponCard', 'crewCfgCard', 'dishCard', 'enqCard', 'inv_card', 'itemPricingCard', 'menuCard', 'mlkCard',
    'objCard', 'plateCard', 'pricingCard', 'pstCard', 'rsrCard', 'rulesCard', 'slCard', 'smCard', 'subCard', 'tdControl', 'tmCard', 'ts_danger', 'um_card', 'venuesCard']);
  assert.ok(offCards.evrCard, 'event reminders stay closed'); assert.deepEqual(Object.keys(off).sort(), Object.keys(CAT.TRIAL_OFF_SECTIONS).sort());
  const e = (text, sec) => { const x = CAT.SETTINGS.find((s) => s[1] === text); assert.equal(x[0], sec, text); return { kind: 'setting', sec: x[0], text, noTrial: x[3] === 1 }; };
  for (const [x, s] of [['Payment reminders', 'messages'], ['File storage', 'billing'], ['Event reminders', 'reminders']]) assert.equal(CAT.trialOff(e(x, s)), true, x);
  for (const [x, s] of [['Run-sheet reminders', 'reminders'], ['Enquiry form', 'messages'], ['Subscription', 'billing']]) assert.equal(CAT.trialOff(e(x, s)), false, x);
});

t('folded parts open by themselves: search, links to one card, a field marked wrong, Go to Save; edits inside show a dot', () => {
  const src = CS.slice(CS.indexOf('  function reveal(n){'), CS.indexOf('  var goT=null'));
  const main = {}, outer = { tagName: 'DETAILS', open: false, parentElement: main }, inner = { tagName: 'DETAILS', open: false, parentElement: outer };
  const events = []; const row = { hidden: true, dispatchEvent: (e) => events.push(e.type) };
  const reveal = vm.runInNewContext(`(function(main){ ${src} return reveal; })`, { CustomEvent: class { constructor(x) { this.type = x; } } })(main);
  reveal({ parentElement: inner, closest: (s) => (s === '[data-cs-reveal]' ? row : null) });
  assert.ok(inner.open && outer.open, 'all folds around it'); assert.deepEqual(J(events), ['cs:reveal'], 'a folded matrix row asks its page');
  assert.match(CS, /goSeq\+\+; reveal\(node\); if\(target!==node\) reveal\(target\);/, 'search');
  assert.match(CS, /reveal\(e\); try\{ e\.scrollIntoView/, 'link to one card');
  assert.match(CS, /getAttribute\("aria-invalid"\)==="true"\) reveal\(m\.target\)/, 'error');
  assert.match(CS, /if\(!b\) return; reveal\(b\);/, 'Go to Save');
  assert.match(CS, /p\.classList\.add\("cs-has-edit"\)/); assert.match(CSS, /details\.cs-has-edit > summary::after/);
  assert.match(r('asset-price-grid.js'), /el\("details", "apg-group"\)/); assert.match(r('asset-price-grid.js'), /rec\.sec\.open = true;/);
  assert.match(CTL, /\$\("#nf_rows"\)\.addEventListener\("cs:reveal"/);
  assert.match(CTL, /<details class="cs-fold"><summary>Change the words of this message<\/summary>\s*<div class="fld"><label for="cm_pay_tpl">/);
});

t('the notification list comes back to a group several times: one fold per group, nothing dropped', () => {
  const f = CTL.slice(CTL.indexOf('  function npCat(){'), CTL.indexOf('  function npMatches(c){'));
  const g = vm.runInNewContext(`(function(NP){ ${f} return npCat(); })`)({ catalog: [{ group: 'A', t: 1 }, { group: 'B', t: 2 }, { group: 'A', t: 3 }] });
  assert.deepEqual([...g].map((x) => x.t), [1, 3, 2]);
});

t('Helm billing card: 27 fields (the saved list is unchanged); every one but timezone in one place on screen (R310: Copy from General is gone)', () => {
  const grab = (name) => vm.runInNewContext('(' + AUTH.match(new RegExp('var ' + name + ' = (\\[[\\s\\S]*?\\]\\]);'))[1].replace(/\]\]$/, ']]') + ')');
  const F = grab('ACC_FIELDS').map((x) => x[0]), G = vm.runInNewContext('(' + AUTH.match(/var ACC_GROUPS = (\[[\s\S]*?true\]\]);/)[1] + ')');
  const S = vm.runInNewContext('(' + AUTH.match(/var ACC_SYNC = (\[[^\]]*\]);/)[1] + ')');
  assert.equal(F.length, 27); assert.deepEqual([...G.flatMap((g) => g[1]), ...S, 'timezone'].sort(), [...F].sort(), 'each field in exactly one place');
  assert.doesNotMatch(AUTH, /Copy from General|acc_copy|accFromGeneral/);
});

t('links in Automations go to the card they talk about', () => {
  const win = {}; vm.runInNewContext(r('automations.js'), { window: win, document: {}, location: { origin: 'x' } });
  for (const a of win.HelmAutomations.registry()) if (a.hash) assert.ok(HASH[a.hash], a.key + ' ' + a.hash);
  for (const p of ['payment-schedule.js', 'payment-schedule-settings.js', 'delivery-tracker.js', 'integrations.html', 'ops.html', 'link-views.js', 'staff.html', 'chat.html']) assert.doesNotMatch(r(p), /Reminders & client messages|Settings → Users &(amp;)? access|Settings → User control/, p);
});
t('older database messages name the new places (display only)', () => {
  for (const f of ['store-api.js', 'client-api.js']) { const a = r(f), i = a.indexOf('const SETTINGS_NAME = ['), j = a.indexOf('return s; }', i);
    const fn = vm.runInNewContext('(function(){' + a.slice(i, j) + 'return s; } return settingsName; })()');
    assert.equal(fn('Add your studio WhatsApp number first (Settings -> Reminders & client messages).'), 'Add your studio WhatsApp number first (Settings -> Client messages & WhatsApp).');
    assert.equal(fn("They can't open this event (Settings -> Users & access)."), "They can't open this event (Settings -> Roles & access)."); }
});
console.log(`r308-settings: ${n} checks passed`);
