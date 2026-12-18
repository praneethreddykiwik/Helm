#!/usr/bin/env node
// r23 manual: the user manual is back for every signed-in studio role, PER ROLE, and built from one file per section.
//  1. config.js HELM_FEATURES.manual = true (one flag) - the gated private-bucket page itself is unchanged.
//  2. manual.js hides chapters whose <h2 data-areas> the role can't view (admin sees all; "admin" = admin only),
//     and their sidebar / contents links; fails open when the role can't be read.
//  3. scripts/build-manual.mjs assembles docs/manual/sections/*.md + soon/*.md + r23-*.md between the @gen markers;
//     a feature branch's r23-<feature>.md replaces its "Coming soon" placeholder; --check is up to date.
//  4. the manual covers every feature shipped in R22/R23 and lists the in-flight ones as Coming soon.
// Pure Node, no deps, no network.
import { readFileSync, mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import vm from 'node:vm';
const root = new URL('..', import.meta.url);
const read = (p) => readFileSync(new URL(p, root), 'utf8');
let n = 0; const t = async (name, fn) => { await fn(); n++; console.log('ok -', name); };
const B = await import(new URL('scripts/build-manual.mjs', root));
const MAN = read('docs/manual/USER-MANUAL.html'), MJS = read('public/manual.js');
// strip HTML comments until none are left (a single pass can leave a re-formed "<!--"; CodeQL js/incomplete-multi-character-sanitization)
const stripComments = (s) => { let prev; do { prev = s; s = s.replace(/<!--[\s\S]*?-->/g, ''); } while (s !== prev); const open = s.indexOf('<!--'); return open < 0 ? s : s.slice(0, open); };
const MARKUP = stripComments(MAN);

// R284 (0467): the flag is "hq" - every signed-in role gets the manual once HQ switches it on (per role, from the database)
await t('1 config.js: HELM_FEATURES.manual is "hq" (declared once) - every signed-in role once the HQ switch is on', () => {
  const CFG = read('public/config.js');
  const ctx = { window: {}, location: { hostname: 'helm.events' } };
  vm.runInNewContext(CFG, ctx);
  assert.equal(ctx.window.HELM_FEATURES.manual, 'hq');
  assert.equal((CFG.match(/manual: "hq" \}/g) || []).length, 1);
  // R287: switch off = /manual shows the OLD manual (as before R284), so the link stays for every role
  for (const r of ['admin', 'manager', 'sales', 'crew']) assert.equal(ctx.window.helmManualFor(r), true, r + ' (switch off: the old manual)');
  ctx.window.__helmManualOn = true;
  for (const r of ['admin', 'manager', 'sales', 'crew']) assert.equal(ctx.window.helmManualFor(r), true, r);
});

// R284 (0467): the per-role filter moved to the DATABASE (manual_status / manual_chapter check the role from the studio's own
// Roles & access matrix) - see test/r284-manual.test.mjs + tests/db/r284-manual-0467.sql. The page only shows what the server sends.
await t('2 manual.js: chapters come from the server per role, sanitised before they are shown; no innerHTML', () => {
  assert.doesNotMatch(MJS, /filterForRole|data-areas/);
  assert.match(MJS, /BPStore\.manual\.status\(\)/);
  assert.ok(MJS.indexOf('sanitize(doc);') < MJS.indexOf('host.appendChild(document.importNode(n, true))'));
  assert.doesNotMatch(MJS, /innerHTML/);
  assert.match(read('public/manual.css'), /\.mapp\[hidden\]\{display:none\}/);
});

// R289 (v6): one page in parts - a body marker per part, plus the generated sidebar (nav) and contents (toc)
await t('3 build-manual: USER-MANUAL.html is up to date (--check) and has every marker once', () => {
  execFileSync(process.execPath, [new URL('scripts/build-manual.mjs', root).pathname, '--check'], { stdio: 'pipe' });
  for (const k of ['nav', 'toc', ...B.PARTS.map(([p]) => 'body-' + p), 'body-soon']) {
    assert.equal((MAN.match(new RegExp(`<!-- @gen:${k} -->`, 'g')) || []).length, 1, k);
    assert.equal((MAN.match(new RegExp(`<!-- /@gen:${k} -->`, 'g')) || []).length, 1, k);
  }
});

await t('3b md(): safe subset - escapes HTML, steps lists, nested bullets, tables, notes, safe links only', () => {
  const h = B.md('## Hi <x>\n1. one\n2. two\n   - sub\n- a\n\n| A | B |\n| --- | --- |\n| 1 | **2** |\n\n> [!SOON] later\n\n[ok](#x) [js](javascript:alert(1)) [web](https://helm.events/a) <script>');
  assert.match(h, /<h3>Hi &lt;x&gt;<\/h3>/);
  assert.match(h, /<ol class="steps"><li>one<\/li><li>two<ul><li>sub<\/li><\/ul><\/li><\/ol>\n<ul><li>a<\/li><\/ul>/);
  assert.match(h, /<table><tr><th>A<\/th><th>B<\/th><\/tr><tr><td>1<\/td><td><b>2<\/b><\/td><\/tr><\/table>/);
  assert.match(h, /<div class="note soonbox">later<\/div>/);
  assert.match(h, /<a class="inl" href="#x">ok<\/a>/);
  assert.doesNotMatch(h, /javascript:|<script/);
  assert.match(h, /href="https:\/\/helm\.events\/a" target="_blank" rel="noopener noreferrer"/);
  assert.equal(B.inline('a - b -> c **x - y**'), 'a — b → c <b>x - y</b>');
});

await t('3c a feature branch drop-in (r23-<feature>.md, no front matter) replaces its placeholder; unknown ones are added', () => {
  const dir = mkdtempSync(join(tmpdir(), 'man-'));
  try {
    mkdirSync(join(dir, 'sections')); mkdirSync(join(dir, 'soon'));
    writeFileSync(join(dir, 'sections', '10-a.md'), '---\nid: a\norder: 10\n---\n# Live A\ntext');
    writeFileSync(join(dir, 'soon', '10-v.md'), '---\nid: quote-validity\ntitle: Valid until\norder: 5\nareas: quotes\nreplaced-by: r23-quote-validity.md\n---\nsoon');
    writeFileSync(join(dir, 'soon', '20-w.md'), '---\nid: crew-shifts\ntitle: Crew\norder: 6\nreplaced-by: r23-crew.md, r23-state-machine.md\n---\nsoon');
    writeFileSync(join(dir, 'soon', '30-x.md'), '---\nid: stages\ntitle: Stages\norder: 7\nreplaced-by: r23-state-machine.md\n---\nsoon');
    let c = B.collect({ dir });
    assert.deepEqual(c.live.map((s) => s.id), ['a']); assert.deepEqual(c.soon.map((s) => s.id), ['quote-validity', 'crew-shifts', 'stages']);
    writeFileSync(join(dir, 'r23-quote-validity.md'), '# Quote validity ("Valid until")\n\nEvery new quote...');
    writeFileSync(join(dir, 'r23-state-machine.md'), '# States\nx');
    writeFileSync(join(dir, 'r23-brand-new.md'), '# Brand new\nx');
    c = B.collect({ dir });
    const v = c.live.find((s) => s.src === 'r23-quote-validity.md');
    assert.equal(v.id, 'quote-validity'); assert.deepEqual(v.areas, ['quotes']); assert.equal(v.title, 'Quote validity ("Valid until")');
    assert.equal(c.live.find((s) => s.src === 'r23-state-machine.md').id, 'crew-shifts', 'a drop-in replaces ONE placeholder only');
    assert.deepEqual(c.soon.map((s) => s.id), ['stages']);
    assert.equal(c.live.find((s) => s.src === 'r23-brand-new.md').id, 'brand-new');
    const only = B.collect({ dir, only: new Set(['r23-quote-validity.md']) });
    assert.deepEqual(only.skipped.sort(), ['r23-brand-new.md', 'r23-state-machine.md'], '--check reports new drop-ins instead of failing');
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

await t('4 manual covers what shipped (R22-R289) in its own chapters', () => {
  const LIVE = { 'signup-flow': ['Pay now', 'Start your free 8-day trial', 'Contact sales', 'Payment pending', 'UTR', 'plus GST', '₹4,999'],
    'two-step': ['Scan this QR code', 'Verify &amp; turn on', 'not shown during the free trial', 'security@helm.events', 'Helm support (HQ)'],
    'quotes-list': ['Cancelled', 'Filter by event date', 'Next 30 days', 'Smart search', '+ Save view', 'Share with studio'],
    'share-approval': ['Share with client &amp; approval', 'Send for approval →', 'Ask the client to approve', 'Record advance payment', 'Event-day command'],
    'invitation-studio': ['Helm music library (free to use)', 'Festive Dhol', 'Full background', 'Behind names', '7 days after the event'],
    'closing-event': ['Closure summary', 'Before you close', 'Request to close anyway…', 'Approve &amp; close', 'Withdraw my request'],
    'profit-wages': ['staff &amp; crew wages', 'Replaced by crew wages', 'Recorded numbers (legacy)'],
    'team-members': ['Role updated.', 'Incomplete profile', 'Pending invites', 'team invites are used'],
    'on-your-phone': ['Quotes', 'More', 'Thu, 29 Oct 2026'],
    // R289 (v6): chapters for what shipped since 19 Oct
    'automations': ['Each one is off until you switch it on here.', 'Switch on', 'Event tomorrow - vendors &amp; crew', 'Change in Automations'],
    'enquiry-form': ['Turn on form', '<b>On</b> / <b>Off</b>', 'Enquiry form → Leads'],
    'reminders-messages': ['Change in Automations', 'Save automatic messages'],
    'event-tomorrow': ['Go out at 10:00 AM the day before', 'Also on WhatsApp to vendors'],
    'email-preferences': ['E-mail preferences', 'Unsubscribe', 'Stop all optional e-mails', 'Undo'],
    'data-compliance': ['30 days', '90 days', '1 year', 'Nothing is deleted for 7 days'],
    'invitation-studio': ['Passcode (optional)', '4 to 20 characters', '#passcode=', 'Turn passcode off'],
    'vendor-requests': ['Please send your invoice', 'Requests &amp; invoices'],
    'cancelled-links': ['↺ Restore event', '🔗 Re-share links'],
    'studio-link': ['Contact Helm support'] };
  for (const [id, words] of Object.entries(LIVE)) {
    const at = MARKUP.indexOf(`<h2 id="${id}"`); assert.ok(at > 0, id);
    const sec = MARKUP.slice(at, MARKUP.indexOf('</section>', at));
    assert.doesNotMatch(sec.slice(0, 300), /Coming soon/, id + ' is live');
    for (const w of words) assert.ok(sec.includes(w), `${id} mentions ${w}`);
  }
  // r23 staging: a chapter is live once its branch's docs/manual/r23-*.md is in; the rest stay "Coming soon"
  const R23_LIVE = { 'link-views': 'r23-link-views.md', 'quote-validity': 'r23-quote-validity.md', 'quote-stages': 'r23-state-machine.md',
    'payment-schedules': 'r23-payment-schedules.md', 'crew-shifts': 'r23-crew.md', 'notification-inbox': 'r23-inbox.md' };
  for (const [id, src] of Object.entries(R23_LIVE)) {
    const at = MARKUP.indexOf(`<h2 id="${id}"`); assert.ok(at > 0, id);
    assert.doesNotMatch(MARKUP.slice(at, at + 400), /Coming soon/, id + ' is live');
    assert.ok(MAN.includes(`data-src="${src}"`), id + ' built from ' + src);
  }
  // R289: the three former "Coming soon" chapters shipped; nothing built-but-off is described as available
  for (const id of ['vendor-requests', 'studio-link', 'cancelled-links']) {
    const at = MARKUP.indexOf(`<h2 id="${id}"`); assert.ok(at > 0, id);
    assert.doesNotMatch(MARKUP.slice(at, at + 400), /Coming soon/, id + ' is live');
  }
  assert.match(MARKUP, /<b>Not switched on yet\.<\/b>[^<]*<b>verifying your phone number by WhatsApp code<\/b>/);
  assert.match(MARKUP, /<span class="ver">Updated 17 Dec 2026 · Version 2\.1<\/span>/);
  // every part has a heading, chapters and its place in the sidebar + contents
  const nav = MARKUP.slice(MARKUP.indexOf('<nav'), MARKUP.indexOf('</nav>')), toc = MARKUP.slice(MARKUP.indexOf('<div class="toc">'));
  for (const [k, label] of B.PARTS) {
    assert.match(MARKUP, new RegExp(`<div class="part" id="part-${k}">`), k);
    assert.ok(nav.includes(`<div class="grp">${label}</div>`) && toc.includes(`</span>${label}</p>`), label);
  }
  for (const m of MARKUP.matchAll(/<h2 id="([\w-]+)"/g)) assert.ok(nav.includes(`href="#${m[1]}"`) && toc.includes(`href="#${m[1]}"`), 'listed: ' + m[1]);
  // per-role tags on the core chapters + generated ones; admin-only where it should be
  for (const [id, a] of [['control', 'controls'], ['billing', 'admin'], ['quote', 'quotes'], ['budget', 'finance'], ['signup-flow', 'admin'], ['team-members', 'admin'], ['data-compliance', 'admin']])
    assert.match(MARKUP, new RegExp(`<h2 id="${id}" data-areas="${a}"`), id);
  // R289: the "For Helm HQ" part is OUT of the studio manual (owner, 11 Dec 2026) - its text is kept in docs/manual/hq/HQ-NOTES.md
  assert.ok(!B.PARTS.some(([k]) => k === 'hq'), 'no HQ part');
  assert.doesNotMatch(MARKUP, /id="part-hq"|<h2 id="hq"|For Helm HQ|Free-trial deletion|earlier look/);
  assert.match(readFileSync(new URL('../docs/manual/hq/HQ-NOTES.md', import.meta.url), 'utf8'), /# Helm HQ: Today panel and free-trial deletion[\s\S]*Put on hold/);
  for (const id of ['intro', 'around', 'dashboard', 'faq', 'two-step', 'on-your-phone', 'email-preferences', 'event-tomorrow']) assert.match(MARKUP, new RegExp(`<h2 id="${id}">`), id + ' is for everyone');
  assert.doesNotMatch(MARKUP, /<script|\son\w+=|javascript:/i);
  for (const m of MARKUP.matchAll(/href="#([\w-]+)"/g)) assert.ok(MARKUP.includes(`id="${m[1]}"`), 'dangling #' + m[1]);
});
console.log(`\nr23-manual: ${n} passed`);
