// R311 (18 Dec 2026): Settings pass. "Change in Automations" links land on their own row, the Automations list has a
// filter, the Roles & access groups fold (nothing saved differently), "Links going out" is only listed for admins,
// chat-file retention is only asked for by admins, Plan & billing boxes carry the database limits, and the
// Integrations page names the right places.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const r = (p) => readFileSync(new URL('../public/' + p, import.meta.url), 'utf8');
const AU = r('automations.js'), SPLIT = r('control-split.js'), CTL = r('control.html'), ITG = r('integrations.html'), AUTH = r('auth-ui.js'),
  CFR = r('chat-retention-settings.js'), TOURS = r('page-tours.js'), CSS = r('automations.css');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

// automations.js in a sandbox: the registry + the one document click handler
const handlers = [];
const win = { BPStore: null };
vm.runInNewContext(AU, { window: win, document: { addEventListener: (k, f) => handlers.push([k, f]), getElementById: () => null }, location: { hash: '' }, setTimeout });
const KEYS = win.HelmAutomations.registry().map((x) => x.key);

t('every "data-au-go" link names a real automation row', () => {
  const src = ['control.html', 'link-views.js', 'delivery-settings.js', 'crew-shifts.js', 'inbox-settings.js', 'eve-reminders-ui.js'].map(r).join('\n');
  const keys = [...src.matchAll(/data-au-go"?\s*[=:,]\s*"([a-z_]+)"/g)].map((m) => m[1]);
  assert.ok(keys.length >= 9, 'found ' + keys.length);
  keys.forEach((k) => assert.ok(KEYS.includes(k), k + ' is not an automation'));
  // the [data-au-key] boxes ("Change in Automations" line) also name real rows
  [...CTL.matchAll(/data-au-key="([a-z_]+)"/g)].forEach((m) => assert.ok(KEYS.includes(m[1]), m[1]));
});

t('one click handler opens Automations and goes to the row; it never switches anything', () => {
  assert.equal(handlers.filter((h) => h[0] === 'click').length, 1);
  const body = AU.slice(AU.indexOf('function goRow('), AU.indexOf('var filterReset = null;'));
  assert.match(body, /scrollIntoView\(\{ block: "center"/);
  assert.match(body, /au-hit/);
  assert.doesNotMatch(body, /switchOn|automation_switch|\.checked\s*=/);
  // a click that does nothing to an unrelated link
  let prevented = false; handlers[0][1]({ target: { closest: () => null }, preventDefault: () => { prevented = true; } });
  assert.equal(prevented, false);
  // the "Change in Automations" line has no second listener (one hashchange, not two)
  assert.doesNotMatch(AU, /a\.addEventListener\("click", goAutomations\)/);
});

t('the filter only hides rows on screen', () => {
  const f = AU.slice(AU.indexOf('function applyFilter()'), AU.indexOf('filterReset = function'));
  assert.match(f, /r\.el\.hidden = !ok/);
  assert.doesNotMatch(f, /switchOn|\.checked|A\./);
  assert.match(AU, /id: "au_q"[^}]*maxlength: "60"/);
  assert.match(CSS, /\.au-row\[hidden\]/);
});

t('Roles & access: groups fold, the first starts open, the save path is untouched', () => {
  const m = CTL.slice(CTL.indexOf('const rmOpen=new Set()'), CTL.indexOf('if(locked) return;\n    { const sb=$("#mtxSuggest")'));
  assert.match(m, /<details class="cs-fold rm-fold" data-rm-grp=/);
  assert.match(m, /rmSeeded=true; const f=sectionsFor\(\)\[0\]; if\(f\) rmOpen\.add\(f\.title\)/);
  assert.match(m, /addEventListener\("toggle"/);
  assert.doesNotMatch(m, /admin_set_role_access|setCell\(/);
  assert.match(TOURS, /#matrix \.rm-fold\[data-rm-grp="Money & closing events"\] > summary/);
});

t('Links going out is listed only when the admin tab is open', () => {
  assert.match(SPLIT, /key:"outlinks"[^}]*need:"users"/);
  const fn = SPLIT.slice(SPLIT.indexOf('function available(s)'), SPLIT.indexOf('function firstOpen()'));
  const tabs = { 'tab-pricing': { hidden: false }, 'tab-users': { hidden: true } };
  const available = vm.runInNewContext('(function(){ function locked(){return false;} function tabFor(p){ return tabs["tab-"+p]; } ' + fn + ' return available; })()', { tabs });
  assert.equal(available({ key: 'outlinks', pane: 'pricing', need: 'users' }), false);
  tabs['tab-users'].hidden = false;
  assert.equal(available({ key: 'outlinks', pane: 'pricing', need: 'users' }), true);
  assert.equal(available({ key: 'pricing', pane: 'pricing' }), true);
});

t('chat-file retention is only read for admins', () => {
  const i = CFR.indexOf('started = true;');
  assert.ok(CFR.indexOf('if (role !== "admin") return;', i) > i && CFR.indexOf('if (role !== "admin") return;', i) < CFR.indexOf('B.chatRetention.get()', i));
});

t('Plan & billing boxes carry the database limits (typing only)', () => {
  const P = vm.runInNewContext('(function(){' + AUTH.slice(AUTH.indexOf('  var ACC_MAX = '), AUTH.indexOf('  var ACC_REQ = ')) + ' return { ACC_MAX, ACC_AC }; })()');
  assert.equal(P.ACC_MAX.legal_business_name, 160); assert.equal(P.ACC_MAX.website, 200); assert.equal(P.ACC_MAX.pan, 10);
  assert.equal(P.ACC_MAX.referred_by, 80); assert.equal(P.ACC_AC.primary_contact_email[1], 'email');
  assert.match(CTL, /id="ch_name" maxlength="80"/); assert.match(CTL, /id="pl_name" maxlength="80"/); assert.match(CTL, /id="o_location" maxlength="120"/);
});

t('Integrations page names the right places', () => {
  assert.doesNotMatch(ITG, /or the Staff page/);
  assert.match(ITG, /<a href="control\.html#automations">Settings → Automations<\/a>, switch on the messages you want/);
  assert.match(ITG, /control\.html#client-messages/);   // the WhatsApp number itself stays in Client messages & WhatsApp
});

console.log(`r311-settings: ${n} passed`);
