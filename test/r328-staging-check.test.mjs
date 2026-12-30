// R328: two small things found in the signed-in staging check of R326/R327.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const rd = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('  ok ' + name); };
t('New lead: a message shown under a field is not also floated as a toast over that field', () => {
  const s = rd('public/leads.html');
  assert.match(s, /if\(!el&&window\.BPUI&&BPUI\.toast\) BPUI\.toast\(m,\{type:"err"\}\)/);
});
t('Ask a vendor: clearing the only product line fires input events so its old red message goes away', () => {
  const s = rd('public/vendor-flow.js');
  assert.match(s, /\[r\.n, r\.q, r\.p\]\.forEach\(function \(i\) \{ i\.dispatchEvent\(new Event\("input"/);
  new Function(s);   // the whole file still parses (no // comment swallowing code)
});
console.log('r328-staging-check: ' + n + ' passed');
