// R285: quote PDF + preview show Service charge / Catering (additional) lines so they add up to the
// Subtotal, the print dialog fires once; Automations "#section" Settings links switch the section.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const flow = readFileSync(new URL("../public/flow.html", import.meta.url), "utf8");
const auto = readFileSync(new URL("../public/automations.js", import.meta.url), "utf8");
let n = 0; const t = (name, fn) => { fn(); n++; console.log("ok - " + name); };
t("PDF rows include service charge + additional catering", () => {
  assert.match(flow, /rows\.push\(line\('Catering \(additional\)', t\.cateringAmt\)\)/);
  assert.match(flow, /rows\.push\(line\('Service charge'/);
});
t("preview rows include service charge + additional catering", () => {
  assert.match(flow, /row\("Catering \(additional\)", inr\(t\.cateringAmt\)\)/);
  assert.match(flow, /row\("Service charge"/);
});
t("print fires once (onload + fallback, guarded)", () => {
  assert.match(flow, /let printed=false; const doPrint=\(\)=>\{ if\(printed\) return; printed=true;/);
  assert.match(flow, /w\.onload=doPrint/);
  assert.match(flow, /setTimeout\(doPrint, 600\)/);
});
t("Automations hash links set location.hash or re-fire hashchange", () => {
  assert.match(auto, /if \(!it\.card && !it\.href && it\.hash && link\) link\.addEventListener\("click"/);
  assert.match(auto, /location\.hash === it\.hash\) \{ try \{ window\.dispatchEvent\(new HashChangeEvent\("hashchange"\)\)/);
  assert.match(auto, /else location\.hash = it\.hash;/);
});
console.log(n + " checks passed");
