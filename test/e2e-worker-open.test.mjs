// e2e-worker-open.test.mjs - E2E-1226 (low): the dashboard "My next shift" card showed a worker an Open button to
// runsheet.html?id=..., but a worker has no Run-sheet access, so it opened "No access". Now the card (and every other
// crew event link on the dashboard) asks canView("runsheet"): with it, Open -> the run-sheet as before (crew); without
// it, a "My tasks" button to the worker's own task list on the same page (only when there is a task), never the run-sheet.
// The two helpers are also run here (extracted from public/shell-b-dash.js) for crew with and without Run-sheet access.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const SRC = readFileSync(new URL('../public/shell-b-dash.js', import.meta.url), 'utf8');
let n = 0;
const t = (name, fn) => { try { fn(); n++; console.log('ok - ' + name); } catch (e) { console.error('FAIL ' + name + '\n' + (e && e.stack || e)); process.exitCode = 1; } };

t('crew roles ask canView("runsheet") once the role is known', () => {
  assert.match(SRC, /var isCrew = role === "crew" \|\| role === "worker"; crewLinks = isCrew;\n    if \(isCrew\) crewRunsheet = await canView\("runsheet"\);/);
  assert.match(SRC, /var crewRunsheet = true;/, 'default true: non-crew roles and the signed-out preview are unchanged');
});

t('My next shift: Open -> run-sheet only with Run-sheet access; otherwise "My tasks" (own list) or nothing', () => {
  assert.match(SRC, /if \(id && crewRunsheet\) \{ var go = link\("runsheet\.html\?id=" \+ encodeURIComponent\(id\), "hd-btn hd-primary hd-sm", "Open"\);/);
  assert.match(SRC, /else if \(nextT\) \{ var mine = link\("#mytasksSection", "hd-btn hd-primary hd-sm", "My tasks"\);/);
  // the old unconditional run-sheet button is gone
  assert.doesNotMatch(SRC, /if \(id\) \{ var go = link\("runsheet\.html\?id="/);
});

t('evHref: crew with Run-sheet -> run-sheet, crew without -> own task list, everyone else -> event page', () => {
  const decl = SRC.slice(SRC.indexOf('  var crewLinks = false;'), SRC.indexOf('\n', SRC.indexOf('  function evHref(id)')));
  const run = (crew, rs) => {
    const ctx = { encodeURIComponent };
    vm.createContext(ctx);
    vm.runInContext(decl + `\ncrewLinks = ${crew}; crewRunsheet = ${rs};\nvar out = evHref("q 1");`, ctx);
    return ctx.out;
  };
  assert.equal(run(true, true), 'runsheet.html?id=q%201');
  assert.equal(run(true, false), '#mytasksSection');
  assert.equal(run(false, true), 'event.html?id=q%201');
  assert.equal(run(false, false), 'event.html?id=q%201', 'crewRunsheet only matters for crew');
});

t('the run-sheet page is gated on the "runsheet" area - the one the dashboard now asks', () => {
  const S = readFileSync(new URL('../public/runsheet.html', import.meta.url), 'utf8');
  assert.match(S, /requireView\("runsheet"\)/);
});

console.log(`e2e-worker-open: ${n} passed`);
