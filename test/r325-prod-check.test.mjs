// r325-prod-check.test.mjs - R325 (owner 2026-12-28, from the live check): the dashboard's next event skips closed /
// cancelled events, no "Reverse" on a closed event's receipts, no floating Tour on a not-found screen, line icons live.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const r = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };

t('dashboard: the next event comes from open future events (closed / cancelled left out)', () => {
  const s = r('shell-b-dash.js');
  assert.match(s, /var openFuture = future\.filter\(function \(e\) \{ var q = e\.q \|\| \{\}; return \(q\.lifecycleStage \|\| q\.lifecycle_stage\) !== "closed" && q\.status !== "cancelled"; \}\);/);
  assert.match(s, /for \(var nk = 0; nk < openFuture\.length; nk\+\+\)/);
  assert.match(s, /if \(!nextEv\) nextEv = openFuture\[0\] \|\| null;/);
  // the rule itself, run on sample rows
  const future = [{ name: 'A', q: { status: 'confirmed', lifecycleStage: 'closed' } }, { name: 'B', q: { status: 'cancelled' } },
    { name: 'C', q: { status: 'quote' } }, { name: 'D', q: { status: 'confirmed', lifecycleStage: 'planning' } }];
  const openFuture = future.filter(function (e) { var q = e.q || {}; return (q.lifecycleStage || q.lifecycle_stage) !== 'closed' && q.status !== 'cancelled'; });
  assert.deepEqual(openFuture.map((e) => e.name), ['C', 'D']);
});
t('settlement: Reverse is not offered on a closed event', () => {
  assert.match(r('money-safety-ui.js'), /p\.method !== "credit" && canFinEdit && !fr\.closed\)/);
});
t('tour: no floating Tour button on a visible not-found screen; HQ not-found removes one already shown', () => {
  assert.match(r('tour.js'), /const nf = document\.getElementById\("vNotFound"\); if \(nf && !nf\.hidden\) return;/);
  assert.match(r('hq.js'), /var tf = document\.querySelector\("\.htour-fab"\); if \(tf\) tf\.remove\(\);/);
});
t('config: inviteIcons (line icons instead of colour emoji) is ON on the live hosts too', () => {
  const line = r('config.js').split('\n').find((l) => l.includes('inviteIcons:'));
  for (const h of ['helm.events', 'www.helm.events', 'helm-v01.vercel.app']) {
    const win = { HELM_FEATURES: {} }; vm.runInNewContext(line, { window: win, location: { hostname: h } });
    assert.equal(win.HELM_FEATURES.inviteIcons, true, h);
  }
});
console.log('r325-prod-check: ' + n + ' passed');
