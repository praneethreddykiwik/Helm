// R288: the enquiry form button font rule is valid (no "inherit" inside the font shorthand); once the
// On/Off pill shows on a Reminders card, the older "On / off: Automations -> ..." words are hidden.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const r = (f) => readFileSync(new URL("../public/" + f, import.meta.url), "utf8");
const css = r("enquiry.css"), auto = r("automations.js"), acss = r("automations.css"), ctl = r("control.html");
let n = 0; const t = (name, fn) => { fn(); n++; console.log("ok - " + name); };
t("enquiry button: no invalid font shorthand, 16px semibold", () => {
  assert.doesNotMatch(css.match(/\.eq-btn\{[^}]*\}/)[0], /font:[^;]*inherit/);
  assert.match(css, /\.eq-btn\{[^}]*font-family:inherit;font-size:16px;font-weight:600/);
});
t("status line marks its card, CSS hides the repeated words", () => {
  assert.match(auto, /box\.classList\.add\("au-has-ref"\)/);
  assert.match(acss, /\.au-has-ref \.au-onoff-l\{display:none\}/);
  assert.match(acss, /\.au-has-ref \.au-onoff-only\{display:none\}/);
});
t("all four reminder notes wrap the On/off words", () => {
  assert.equal((ctl.match(/<span class="au-onoff-l">/g) || []).length, 4);
  assert.equal((ctl.match(/au-onoff-only/g) || []).length, 2);
});
console.log(n + " checks passed");
