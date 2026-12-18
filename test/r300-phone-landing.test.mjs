// R300: phone message cards start under the header, quote-flow fields stay inside their card, landing page fixes.
import { readFileSync } from "node:fs"; import assert from "node:assert/strict"; import vm from "node:vm";
const rd = (p) => readFileSync(new URL("../public/" + p, import.meta.url), "utf8"); let n = 0; const ok = (name, v) => { assert.ok(v, name); n++; };
for (const f of ["store-api.js", "client-api.js"]) {
  const s = rd(f); const a = s.indexOf("function onPhone()"), b = s.indexOf("function mainAtTop()", a); if (f === "store-api.js" || a >= 0) {
    ok(f + ": the three helpers are there", a > 0 && b > a);
    const src = s.slice(a, s.indexOf("}", b) + 1);
    const run = (phone, dialog) => vm.runInNewContext(src + ";[onPhone(),dialogRuleOn(),mainAtTop()]", { global: { matchMedia: () => ({ matches: phone }) }, doc: { querySelector: () => (dialog ? {} : null) } });
    assert.deepEqual([...run(false, true)], [false, true, true]); assert.deepEqual([...run(true, true)], [true, true, false]); assert.deepEqual([...run(true, false)], [true, false, false]); n += 3;
    ok(f + ": the main stack starts under the header whenever the dialog rule lifts it (phone + desktop)", /toastRoot\.style\.top = dialogRuleOn\(\) \? Math\.max\(20, Math\.round\(headerBottom\(\)\) \+ \(onPhone\(\) \? 8 : 12\)\) \+ "px" : ""/.test(s));
    ok(f + ": the corner merge is still desktop only", /if \(mainAtTop\(\)\) return "main";/.test(s));
  }
}
const flow = rd("flow.html");
ok("flow: a wide drop-down cannot stretch the grid", flow.includes(".grid{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:12px} @media(max-width:620px){.grid{grid-template-columns:minmax(0,1fr)}}"));
ok("flow: fields may shrink", /\.fld\{display:flex;flex-direction:column;gap:4px;margin-bottom:10px;min-width:0\}/.test(flow));
const css = rd("home.css"), home = rd("index.html");
ok("landing: on phones the Helm column stays in view", /@media \(max-width:767px\)\{\s*\.cmp \.hc\{position:sticky;right:0;/.test(css));
ok("landing: Partly no longer has the drawing label's 10px", /\.cmp \.pt\{font:600 14px/.test(css) && css.indexOf(".cmp .pt{") > css.indexOf(".pt{fill:#fff"));
ok("landing: the badge has its own room", /\.lcard\.hot b\{padding-right:64px\}/.test(css) && /<div class="lcard hot"><span class="ui-badge">/.test(home));
ok("landing: the Helm cells are the ones pinned", (home.match(/class="[^"]*\bhc\b[^"]*"/g) || []).length >= 11);
console.log("R300 phone + landing: " + n + " checks passed");
