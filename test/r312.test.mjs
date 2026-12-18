// R312: the last open review rows - suggestion draft kept in the browser (142), country words on the vendor pay sheet and
// the money header (84/86), the dashboard / Business read only the lead columns they count with (211), Plan & billing says
// "Not filled in yet" instead of a bare "IN" (small), and nothing about online payment changed (82).
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const R = (f) => readFileSync(new URL("../public/" + f, import.meta.url), "utf8");
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; console.log("ok - " + m); };

// 142: the suggestion box keeps what was typed in sessionStorage until it is sent
const sg = R("suggest.js");
const blk = sg.slice(sg.indexOf('var DRAFT_KEY'), sg.indexOf("  function close() {"));
const mem = {}, ss = { setItem: (k, v) => { mem[k] = String(v); }, getItem: (k) => (k in mem ? mem[k] : null), removeItem: (k) => { delete mem[k]; } };
const D = new Function("sessionStorage", blk + "; return { keepDraft, keptDraft };")(ss);
D.keepDraft({ text: "Please add a dark calendar", kind: "idea", share: true });
ok(D.keptDraft().text === "Please add a dark calendar" && D.keptDraft().share === true, "typed suggestion survives closing the box (kept in this tab)");
D.keepDraft({ text: "   ", kind: "idea" }); ok(D.keptDraft() === null, "an empty box keeps nothing");
D.keepDraft({ text: "x" }); D.keepDraft(null); ok(D.keptDraft() === null, "sent = draft removed");
ok(/open\.draft \|\| keptDraft\(\)/.test(sg) && /saveDraft\(\); \}\);/.test(sg) && /open\.draft = null; open\.data = null; keepDraft\(null\);/.test(sg), "box restores the draft, saves on typing, clears after a good send");

// 84/86: TDS only in Indian studios on the vendor pay sheet and the money header
const vr = R("vendor-requests-ui.js");
const opts = (india, tds) => new Function("india", "i", 'return ["UPI", "Bank transfer", "Cheque", "Cash"].concat(india || Number(i.tds_amount) > 0 ? ["TDS deducted"] : []);')(india, { tds_amount: tds });
ok(vr.includes('["UPI", "Bank transfer", "Cheque", "Cash"].concat(india || Number(i.tds_amount) > 0 ? ["TDS deducted"] : [])'), "pay sheet builds its methods from the country");
ok(opts(true, 0).includes("TDS deducted") && !opts(false, 0).includes("TDS deducted") && opts(false, 500).includes("TDS deducted"), "India keeps TDS; UAE / US do not see it unless the bill already holds TDS");
const mh = R("money-header-ui.js");
ok(/TW\("GST"\) === "GST" \? " · TDS " : " · tax kept by the client "/.test(mh), "Received tile: TDS in India, plain words elsewhere");

// 211: dashboard + Business read only the lead columns they use, same rows and order
const st = R("store-api.js"), dash = R("shell-b-dash.js"), biz = R("shell-b-money.js");
const cols = /async listLite\(\)[\s\S]{0,400}?select\("([^"]+)"\)\.order\("updated_at", \{ ascending: false \}\)\.order\("id", \{ ascending: false \}\)/.exec(st);
ok(!!cols, "listLite keeps the order of list()");
const have = new Set(cols[1].split(","));
for (const [name, src] of [["dashboard", dash], ["Business", biz]]) {
  ok(src.includes("S().leads.listLite ? S().leads.listLite() : S().leads.list()"), name + " uses the lighter lead list (falls back to the old one)");
  const used = new Set([...src.matchAll(/\bl\.([a-z_]+)\b/g)].map((m) => m[1]).filter((f) => !["length", "reduce", "indexOf", "filter", "forEach", "map"].includes(f)));
  const miss = [...used].filter((f) => !have.has(f));
  ok(miss.length === 0, name + " reads only columns the light list has (" + [...used].join(",") + ")" + (miss.length ? " missing " + miss : ""));
}
ok(/READ_NAME = \/\^\(list\|/.test(st), "listLite is a read (not wrapped as a write)");

// small: Plan & billing with empty billing details in General
const au = R("auth-ui.js");
const pred = /if \(g && !\[g\.legal_business_name, g\.billing_address, g\.city, g\.state, g\.gstin\]\.some\(function \(t\) \{ return String\(t \|\| ""\)\.trim\(\); \}\)\)/;
ok(pred.test(au) && au.includes("Not filled in yet - add your billing details in General."), "empty General shows the plain note, not only the country");
const empty = (g) => ![g.legal_business_name, g.billing_address, g.city, g.state, g.gstin].some((t) => String(t || "").trim());
ok(empty({ country: "IN" }) && !empty({ country: "IN", legal_business_name: "Aurora Events" }), "only the country = not filled in; a name = shown as before");
ok(au.indexOf('"Change in General"') > au.indexOf("Not filled in yet - add your billing details"), "the Change in General link stays under the note");

// 82: online payment untouched
ok(/pkgNotify: false/.test(R("config.js")), "package messages switch still off (49)");
console.log("r312: " + n + " checks passed");
