// R311 dashboard period filter: every period-aware tile names its period (Upcoming included), the dashboard tour mentions the control.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const js = readFileSync(new URL("../public/shell-b-dash.js", import.meta.url), "utf8");
const html = readFileSync(new URL("../public/dashboard.html", import.meta.url), "utf8");
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; console.log("ok - " + m); };
const blk = js.slice(js.indexOf("/* DP:start"), js.indexOf("/* DP:end */"));
const H = new Function("localStorage", blk + "; return { dpName, dpLoad };")({ getItem: () => null, setItem() {} });
const up = js.slice(js.indexOf('dpTile(tiles[0], "up"'), js.indexOf("var pc0 = mStage"));
const sub = /sub: (nx0 \?[^\n]*?), dots: dots7/.exec(up)[1];
const render = (k, nx0) => new Function("nx0", "nextBooked", "dpName", "k", "today", "fmtDay", "return " + sub)(nx0, true, H.dpName, k, "2026-12-18", (d) => "D" + d);
ok(render("7d", { name: "Wedding A", date: "2026-12-21" }) === "In the next 7 days · Next booked: Wedding A, D2026-12-21", "Upcoming names its period when there is a next event");
ok(render("1y", null) === "Nothing in the next year", "Upcoming names its period when empty");
for (const k of ["conf", "quotes", "leads"]) ok(new RegExp('dpTile\\(tiles\\[\\d\\], "' + k + '"[\\s\\S]{0,900}?dpName\\(k\\)').test(js), k + " tile names its period");
ok(H.dpLoad("nobody", "1m") === "1m", "default is 1 month (unchanged behaviour)");
ok(/title:"Key numbers", desc:"Your headline counts at a glance\. Pick 7D, 1M, 6M or 1Y above them/.test(html), "tour step mentions the period control");
console.log("r311-dash: " + n + " checks passed");
