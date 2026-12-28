// r319-tour-cards.test.mjs - R319 (owner 2026-12-22, "cool animation" tour cards): every guided tour can show its steps
// as picture cards (a moving illustration, a progress bar, Back / Next, a close button) behind HELM_FEATURES.tourCards
// (on for staging / previews / localhost, off on helm.events). Same steps; the old card stays when the switch is off.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const CFG = read('public/config.js'), TJ = read('public/tour.js');

function flagFor(host) {
  const line = CFG.split('\n').find((l) => l.includes('tourCards:'));
  const win = { HELM_FEATURES: {} };
  vm.runInNewContext(line, { window: win, location: { hostname: host } });
  return win.HELM_FEATURES.tourCards;
}
t('tourCards: ON on staging / previews / localhost, OFF on helm.events + www.helm.events', () => {
  assert.equal(flagFor('helm-v01.vercel.app'), true);
  assert.equal(flagFor('localhost'), true);
  assert.equal(flagFor('helm.events'), false);
  assert.equal(flagFor('www.helm.events'), false);
});

// pull the pure helpers out of tour.js (artKind / artHtml / ARTS) and run them alone
const a = TJ.indexOf('  const ARTS = ['), b = TJ.indexOf('  const cardCss = `');
const H = new Function(TJ.slice(a, b) + '; return { ARTS, artKind, artHtml };')();
t('artKind: a picture that fits each kind of step; the first / last card without a target', () => {
  const k = (sel, title, f, l) => H.artKind({ sel, title }, !!f, !!l);
  assert.equal(k(undefined, 'Welcome to Helm', true, false), 'welcome');
  assert.equal(k(undefined, "You're all set", false, true), 'done');
  assert.equal(k(undefined, 'Only card', true, true), 'welcome');
  assert.equal(k(['[data-tour="search"]', '[data-tour="m-search"]'], 'Search anything'), 'search');
  assert.equal(k('[data-tour="privacy"]', 'Hide the money'), 'privacy');
  assert.equal(k(['[data-tour="bell"]'], 'Notifications'), 'bell');
  assert.equal(k('[data-tour="chat"]', 'Team chat'), 'chat');
  assert.equal(k('[data-tour="new"]', 'Create something new'), 'create');
  assert.equal(k('[data-tour="kpis"]', 'Key numbers'), 'chart');
  assert.equal(k('.hb-rail [data-nav="calendar"]', 'Calendar'), 'calendar');
  assert.equal(k('#viewSeg', 'Switch to 3D'), 'floor');
  assert.equal(k('[data-tour="pin"]', 'Keep the sidebar open'), 'nav');
  assert.equal(k('[data-tour="theme"]', 'Colour theme'), 'theme');
  assert.equal(k('[data-tour="account"]', 'Your profile menu'), 'account');
  assert.equal(k('#leadsBoard', 'Your board'), 'list');
  assert.equal(H.artKind({ sel: '#x', title: 'x', art: 'chart' }), 'chart', 'a step may name its picture');
  assert.equal(H.artKind({ sel: '#x', title: 'x', art: '<img>' }), 'list', 'an unknown name is ignored');
});
t('artHtml: every picture is plain boxes - no inline style (CSP), no images, no links, no scripts, no step text', () => {
  H.ARTS.concat(['unknown']).forEach((kind) => {
    const h = H.artHtml(kind);
    assert.match(h, /^<div class="ta ta-[a-z]+"><div class="ta-win">/, kind);
    assert.ok(!/style=|<img|<a |<script|on[a-z]+=|url\(/i.test(h), kind + ': CSP-safe static markup');
  });
});
t('tour.js: cards only with the switch; same buttons and keyboard; the close button ends the tour', () => {
  assert.match(TJ, /function cardsOn\(\) \{ try \{ return !!\(window\.HELM_FEATURES && window\.HELM_FEATURES\.tourCards === true\); \}/);
  assert.match(TJ, /cards = cardsOn\(\); artAt = -1;/);
  assert.match(TJ, /if \(cards\) root\.querySelector\("\.tx"\)\.onclick = end;/);
  assert.match(TJ, /<button type="button" class="tx" aria-label="Close the tour">×<\/button>/);
  assert.match(TJ, /<div class="tart" aria-hidden="true"><\/div>/, 'the picture is hidden from screen readers');
  assert.match(TJ, /<div class="tstep" id="htourS" aria-live="polite" aria-atomic="true"><\/div>/, '"Step n of N" is still read out');
  assert.match(TJ, /bar\.style\.width = Math\.round\(\(C\.n \/ Math\.max\(1, C\.total\)\) \* 100\) \+ "%"/);
  assert.match(TJ, /<button type="button" class="pri next">Next →<\/button><\/div><\/div>`;/, 'the old card is unchanged');
  assert.match(TJ, /@media \(prefers-reduced-motion:reduce\)\{\.htc \*,\.htc \*:before,\.htc \*:after\{animation:none!important/);
});
console.log(`\nR319 tour cards: ${n} groups passed`);
