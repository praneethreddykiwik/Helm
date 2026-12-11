// R290: signed-in app polish (WEBSITE-AUDIT-APP.md) - theme contrast, skeletons, toasts, quotes / leads /
// notifications layout, phone fixes, bell count, trial wording. Static checks on the shipped files.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const R = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');

test('Resume setup (a.ob-cta) out-ranks ".hd-dash a { color: inherit }" and uses on-accent ink', () => {
  const css = R('public/shell-b-style.css');
  assert.match(css, /html\[data-shell="b"\] \.hd-dash a\.ob-cta/);
  assert.match(css, /a\.ob-cta[^{]*\{ background: var\(--hb-acc\); color: var\(--hb-acc-ink\);/);
  // every light theme's on-accent ink is white (AA on its accent)
  const sb = R('public/shell-b.css');
  for (const th of ['emerald', 'graphite']) assert.match(sb, new RegExp(`data-hb-theme="${th}"\\] \\{[^}]*--hb-acc-ink: #ffffff`));
});

test('#boot skeleton hides as soon as the page content / gate / not-found / error is on screen', () => {
  const css = R('public/theme.css');
  assert.match(css, /#boot:empty:has\(~ #app:not\(\[hidden\]\)\)/);
  assert.match(css, /#boot:empty:has\(~ #notfound:not\(\[hidden\]\)\)/);
  assert.match(css, /#boot:empty:has\(~ #loadErr:not\(:empty\)\)/);
});

test('boot() shows a "taking longer" note with Try again instead of an endless skeleton; cleared when data arrives', () => {
  const js = R('public/store-api.js');
  assert.match(js, /o\.slowMs == null \? 20000 : o\.slowMs/);
  assert.match(js, /This is taking longer than usual/);
  assert.match(js, /clearTimeout\(slowTimer\);[\s\S]{0,200}slowNote\.parentNode\.removeChild\(slowNote\)/);
  const sk = R('public/shell-b-style.js');
  assert.match(sk, /Couldn't load this yet\. /);
  assert.match(sk, /}, 25000\);/);
});

test('Settings: two-step notice sits in an in-page slot; the billing prompt is not copied into a toast', () => {
  assert.match(R('public/control-split.js'), /noteSlot\.setAttribute\("data-hau-notes-slot",""\)/);
  assert.match(R('public/control.html'), /id="billPrompt" class="msg warn" role="status" data-no-toast hidden/);
  assert.match(R('public/control-split.js'), /},15000\);/);
});

test('Notifications matrix fits its card; quotes actions tidy; Re-price follows the accent; leads columns share the row', () => {
  assert.match(R('public/control-split.css'), /#pane-notify \.ntable\{min-width:720px\}/);
  const q = R('public/quotes-polish.css');
  assert.match(q, /#rows td\.tm-actions \.row-actions\{display:grid;grid-template-columns:auto auto/);
  assert.match(q, /html\[data-shell="b"\] \.ic\.confirm\{color:var\(--hb-acc-text/);
  assert.match(q, /#rows tr\.is-attention\{border-left:4px solid #e5484d\}/);
  assert.match(R('public/leads-polish.css'), /#board\.board > \.col\{flex:1 1 0;min-width:200px\}/);
});

test('no old purple #7c5cff on the Leads Discovery stage or the dashboard illustration', () => {
  assert.doesNotMatch(R('public/leads.html'), /#7c5cff/i);
  assert.doesNotMatch(R('public/dashboard.html'), /#7c5cff/i);
});

test('bell: the panel heading and the badge use the same total', () => {
  const js = R('public/store-api.js');
  assert.match(js, /let badgeTotal = 0, panelUnread = 0;/);
  assert.match(js, /panelUnread = Math\.max\(0, v\.unread \|\| 0\); paintCount\(\);/);
  assert.doesNotMatch(js, /countEl\.textContent = \(v\.unread > 99 \? "99\+" : v\.unread\) \+ " new"/);
});

test('flow: event-group prompt becomes an in-page banner; phone titles may use two lines; staff grid is not stacked', () => {
  assert.match(R('public/flow.html'), /bar\.classList\.add\("egbar-inline"\)/);
  assert.match(R('public/flow-polish.css'), /\.egbar\.egbar-inline/);
  assert.match(R('public/shell-b.css'), /-webkit-line-clamp: 2/);
  assert.match(R('public/crew-shifts.js'), /h\("table", \{ cls: "cs-grid", "data-tm": "off" \}\)/);
});

test('free trial wording: nothing is sent to clients (no "30 a day" left in the two settings notes)', () => {
  for (const f of ['public/automations.js', 'public/delivery-settings.js']) {
    const s = R(f);
    assert.doesNotMatch(s, /30 a day/, f);
  }
  assert.match(R('public/automations.js'), /Free trial: nothing is sent to clients during the trial/);
  assert.match(R('public/delivery-settings.js'), /Free trial: nothing is sent during the trial/);
  assert.doesNotMatch(R('public/email-send.js').slice(0, 1500), /30 a day/);
});

test('integrations: a slow / failed status check reads "Couldn\'t check", not "Not connected"', async () => {
  assert.match(R('public/store-api.js'), /setTimeout\(\(\) => r\(\{ checkFailed: true \}\), 5000\)/);
  assert.match(R('public/integrations.js'), /if \(srv && srv\.checkFailed\) return \{ state: "wait", label: "Couldn't check"/);
});
