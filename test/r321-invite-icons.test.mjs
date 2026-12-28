// r321-invite-icons.test.mjs - R321 (owner 2026-12-22 "use cool icons like these to invite people"): the inviteIcons
// switch (on for staging / previews / localhost, off on helm.events), the shared line-icon set in shell-b.js
// (window.HelmIcons, built with createElementNS only), the person-plus "Invite" button in the top bar (studio admins only),
// the getting-started checklist line icons, and the trial invite card that holds its space / opens smoothly (no jump).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };

const CFG = read('public/config.js'), SB = read('public/shell-b.js'), SBC = read('public/shell-b.css');
const GS = read('public/getting-started.js'), TD = read('public/trial-demo.js');

function flagFor(host) {
  const line = CFG.split('\n').find((l) => l.includes('inviteIcons:'));
  const win = { HELM_FEATURES: {} };
  vm.runInNewContext(line, { window: win, location: { hostname: host } });
  return win.HELM_FEATURES.inviteIcons;
}
t('inviteIcons: ON on staging / previews / localhost, OFF on helm.events + www.helm.events', () => {
  assert.equal(flagFor('helm-v01.vercel.app'), true);
  assert.equal(flagFor('localhost'), true);
  assert.equal(flagFor('127.0.0.1'), true);
  assert.equal(flagFor('helm.events'), false);
  assert.equal(flagFor('www.helm.events'), false);
  assert.equal(flagFor('helm.events.evil.com'), true, 'only the exact live hosts are live');
});

// the shell's icon paths: { name: "d" } between "var P = {" and the closing "};"
const pStart = SB.indexOf('var P = {'), pEnd = SB.indexOf('\n  };', pStart);
const P = {}; SB.slice(pStart, pEnd).replace(/^\s*([A-Za-z]+):\s*"([^"]+)"/gm, (_, k, d) => { P[k] = d; return ''; });

t('shared icons: person-plus + the checklist set exist, path data only (no markup)', () => {
  for (const k of ['userPlus', 'user', 'building', 'tag', 'plan', 'send', 'lock', 'check', 'leads', 'chat', 'templates', 'calendar', 'star']) {
    assert.ok(P[k], 'icon ' + k);
    assert.match(P[k], /^[MmLlHhVvCcSsQqTtAaZz0-9 .,-]+$/, k + ' is plain path data');
  }
});

t('HelmIcons: frozen, createElementNS + setAttribute only, unknown name -> null', () => {
  const blk = SB.slice(SB.indexOf('window.HelmIcons = Object.freeze('), SB.indexOf('} catch (e) {}', SB.indexOf('window.HelmIcons')));
  assert.match(blk, /createElementNS\("http:\/\/www\.w3\.org\/2000\/svg", "svg"\)/);
  assert.match(blk, /hasOwnProperty\.call\(P, name\)\) return null/);
  assert.doesNotMatch(blk, /innerHTML|insertAdjacentHTML|outerHTML/);
  // run it against a tiny fake document
  const made = [];
  const fakeDoc = { createElementNS: (ns, tag) => { const n = { ns, tag, attrs: {}, kids: [], setAttribute(k, v) { this.attrs[k] = v; }, appendChild(c) { this.kids.push(c); } }; made.push(n); return n; } };
  const win = {};
  vm.runInNewContext('var P = ' + JSON.stringify(P) + ';\n' + 'try {' + blk + '} catch (e) {}', { window: win, document: fakeDoc });
  const I = win.HelmIcons;
  assert.ok(Object.isFrozen(I));
  assert.equal(I.el('nope'), null);
  assert.equal(I.has('userPlus'), true); assert.equal(I.has('toString'), false);
  const s = I.el('userPlus', 'x');
  assert.equal(s.tag, 'svg'); assert.equal(s.attrs['aria-hidden'], 'true'); assert.equal(s.attrs.class, 'hb-svg x');
  assert.equal(s.kids[0].tag, 'path'); assert.equal(s.kids[0].attrs.d, P.userPlus);
});

t('top-bar Invite: behind the switch, admins only, opens Settings -> Users & invites, not on phones', () => {
  const fn = SB.slice(SB.indexOf('function inviteTop('), SB.indexOf('function quickCreate('));
  assert.match(fn, /HELM_FEATURES\.inviteIcons === true\)\) return;/);
  assert.match(fn, /String\(rl \|\| ""\) !== "admin"/, 'only the studio admin role');
  assert.match(fn, /control\.html\?cs=Invite%20by%20email%20link#users/);
  assert.match(fn, /setAttribute\("aria-label", "Invite people"\)/);
  assert.match(fn, /tools\.querySelector\("\.hb-invite"\)\) return/, 'never drawn twice');
  assert.match(fn, /if \(page === "dashboard\.html"\) return;/, 'owner: not on the home page');
  assert.match(SB, /inviteTop\(tools, split\)/);
  assert.match(SBC, /@media \(max-width: 767\.98px\) \{ html\[data-shell="b"\] \.hb-tools \.hb-invite \{ display: none; \} \}/);
  assert.match(SB, /sel: "\[data-tour='invite'\]", title: "Invite people"/, 'the shell tour explains it (skipped when not drawn)');
});

t('checklist icons: every step has a line icon that exists; emoji stay as the fallback', () => {
  const m = GS.match(/const GS_ICO = \{([\s\S]*?)\};/);
  assert.ok(m);
  const map = {}; m[1].replace(/([a-z_]+): "([A-Za-z]+)"/g, (_, k, v) => { map[k] = v; return ''; });
  const steps = [...GS.matchAll(/^\s{4}([a-z_]+):\s*\{ icon: "/gm)].map((x) => x[1]);
  assert.ok(steps.length >= 15);
  for (const k of steps) { assert.ok(map[k], 'icon for step ' + k); assert.ok(P[map[k]], 'shell icon ' + map[k]); }
  assert.match(GS, /data-k="\$\{esc\(s\.key\)\}"/, 'the key goes through esc()');
  assert.match(GS, /esc\(s\.icon\)/, 'emoji still in the markup (no shell / switch off)');
  assert.match(GS, /card\.innerHTML = gsMarkup\(m, collapsed\);\n\s*try \{ iconize\(card\); \} catch \(e\) \{\}/);
  const iz = GS.slice(GS.indexOf('function iconize('), GS.indexOf('function placeNudge('));
  assert.doesNotMatch(iz, /innerHTML/);
});

t('invite card: space held from the first paint, filled in place, folded away when not needed', () => {
  assert.match(GS, /const NUDGE_SLOT = "bp_trial_invite_slot";/);
  const mount = GS.slice(GS.indexOf('async function mount('), GS.indexOf('async function mountInner('));
  assert.match(mount, /holdInviteSlot\(card\)/);
  assert.match(mount, /finally \{ try \{ dropInviteSlot\(\); \} catch \(e\) \{\} \}/, 'every early exit clears a held space');
  const hold = GS.slice(GS.indexOf('function holdInviteSlot('), GS.indexOf('function dropInviteSlot('));
  assert.match(hold, /lsGet\(NUDGE_SLOT\) !== "1" \|\| lsGet\(NUDGE_KEY\) === dayKey\(\)/, 'only when shown last time and not hidden today');
  assert.match(hold, /aria-hidden", "true"/);
  const drop = GS.slice(GS.indexOf('function dropInviteSlot('), GS.indexOf('function renderInviteNudge('));
  assert.match(drop, /prefers-reduced-motion: reduce/);
  assert.match(drop, /lsSet\(NUDGE_SLOT, null\)/);
  const r = GS.slice(GS.indexOf('function renderInviteNudge('), GS.indexOf('// stroke-dashoffset'));
  assert.match(r, /lsSet\(NUDGE_SLOT, show \? "1" : null\)/);
  assert.match(r, /if \(!held\) placeNudge\(box, card, 0\);/, 'a held box is filled where it already sits');
  assert.match(r, /lsSet\(NUDGE_KEY, dayKey\(\)\); lsSet\(NUDGE_SLOT, null\); box\.remove\(\);/, '"Not now" also forgets the space');
  assert.match(GS, /@media \(prefers-reduced-motion:reduce\)\{\.gs-inv-wait,\.gs-inv-in,\.gs-inv-out/);
});

t('welcome invite step: person-plus badge behind the switch, no markup strings', () => {
  const b = TD.slice(TD.indexOf('function inviteBadge('), TD.indexOf('function step2('));
  assert.match(b, /HELM_FEATURES\.inviteIcons === true/);
  assert.match(b, /I\.el\("userPlus"/);
  assert.doesNotMatch(b, /innerHTML/);
  assert.match(TD, /const bd = inviteBadge\(\); if \(bd\) body\.appendChild\(bd\);/);
});

t('checklist card: lines up with the column, the live board keeps a gap below it, white button text, no clipping', () => {
  const DC = read('public/shell-b-dash.css');
  assert.match(DC, /html\[data-shell="b"\]\.hd-gs-open main > #gsCard:not\(\[hidden\]\) \+ #liveHome\.lb-home \{ margin-top: 16px; \}/);
  assert.match(DC, /html\[data-shell="b"\]\.hd-gs-open main > #gsCard \{ --lb-px: 32px;/);
  assert.match(GS, /"#gsCard \.gs-go,#gsCard a\.gs-go:visited,#gsCard \.gs-go:hover\{color:#fff\}"/);
  assert.match(GS, /\.gs-inv-in\{animation:gsInvIn \.38s cubic-bezier\(\.2,\.8,\.2,1\) backwards\}/, 'no lasting max-height after the opening');
});

t('black line icons on white: no accent colour on the new icons, no party emoji when the switch is on', () => {
  assert.match(GS, /#gsCard \.gs-ico-l\{color:var\(--ink,#1b1930\);background:#fff;/);
  assert.match(GS, /\.gs-inv-ic\{[^"]*background:#fff;[^"]*color:var\(--ink,#1b1930\)\}/);
  assert.match(GS, /\$\{iconsOn\(\) \? "" : "🎉 "\}You're all set up/);
  assert.match(TD, /background:#fff;border:1px solid var\(--line,#e8e3db\);color:var\(--ink,#1b1930\)/);
  assert.match(SBC, /\.hb-uic-h \{[^}]*background: #fff;[^}]*color: var\(--hb-ink, #111\);/);
});

t('visible-only emoji swap: behind the switch, builder top bar only, capture page never touched', () => {
  const SS = read('public/shell-b-style.js'), BH = read('public/builder.html'), BC = read('public/builder.css');
  assert.match(SS, /var LINE = !!\(window\.HELM_FEATURES && window\.HELM_FEATURES\.inviteIcons === true\);/);
  assert.match(SS, /if \(\/\^\\\/capture\(\\\.html\)\?\\\/\?\$\/\.test\(p\)\) return;/, 'exact capture path only (a studio slug may contain capture)');
  assert.match(SS, /UNSAFE \+= ", #emojiBar, \.emojibar, \.reacts";/, 'chat emoji keyboard + reactions never swapped');
  assert.match(SS, /if \(LINE && el\.matches\(HEAD_SEL\) && !el\.matches\(BASE_SEL\) && !HEAD_OK\[rest\.trim\(\)\]\) return;/, 'headings: only Helm\'s own titles');
  assert.doesNotMatch(SS, /ICON_SEL \+= "[^"]*\.rowline > span,/, 'no broad user-text selectors');
  assert.match(SS, /#activityList \.rowline > span:first-child:not\(\.g\)/);
  assert.match(SS, /if \(BUILDER && !LINE\) return;/, 'switch off -> builder exactly as before');
  assert.match(SS, /if \(LINE\) \{\n\s+Object\.assign\(P, P_LINE\);/, "new icons only with the switch on");
  assert.match(SS, /ICON_SEL \+= ", " \+ HEAD_SEL/);
  assert.match(SS, /var hd = document\.querySelector\("body > header"\); if \(!hd\) return;/, 'builder: header only, never the canvas');
  for (const e of ['🛡', '🏁', '🧮', '🌱', '🏷', '📺', '🍽', '⭐', '💼', '⏰', '🎉', '💍']) assert.ok(SS.includes('"' + e + '":'), 'mapped ' + e);
  assert.match(BH, /<script src="\/shell-b-style\.js\?v=\d+" defer><\/script>/);
  assert.match(BC, /header \.sb-ico \{[^}]*fill: none; stroke: currentColor;/);
  assert.doesNotMatch(read('public/insights.html'), /No losses recorded 🎉/);
  assert.match(read('public/shell-b-privacy.js'), /tap the eye to show/);
});

console.log(`\n${n} passed`);
