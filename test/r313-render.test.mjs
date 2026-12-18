// R313 (0493): photo renders limited by the studio's Helm plan - Settings card words + Get more pictures, builder "limit
// reached" message before anything is captured, HQ plan field + studio renders card, the SQL rules in the migration.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const R = (f) => readFileSync(new URL("../" + f, import.meta.url), "utf8");
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; console.log("ok - " + m); };

// Settings card: the pure words() helper (loaded without a page)
globalThis.document = undefined;
const win = {};
new Function("window", "globalThis", "document", R("public/photo-render-settings.js").replace(/if \(document\.readyState[\s\S]*$/, "})(window);"))(win, win, { getElementById: () => null, readyState: "complete" });
const W = win.HelmPhotoRenderSettings.words;
let w = W({ used_this_month: 23, monthly_quota: 30, plan_allowance: 30, max_monthly_quota: 30, own_limit: null });
ok(w.line === "23 of 30 pictures used this month (your plan includes 30)." && !w.full && w.quota === 30 && w.max === 30, "23 of 30 used, plan includes 30");
w = W({ used_this_month: 30, monthly_quota: 30, plan_allowance: 30, max_monthly_quota: 30 });
ok(w.full && /ask Helm for more pictures/.test(w.fullMsg), "used up -> clear message");
w = W({ used_this_month: 4, monthly_quota: 10, plan_allowance: 30, max_monthly_quota: 30, own_limit: 10 });
ok(w.own === "Your studio's own lower limit: 10 a month." && w.quota === 10, "own lower limit shown");
w = W({ used_this_month: 0, monthly_quota: 30, plan_allowance: 30, max_monthly_quota: 30, own_limit: 5000 });
ok(w.own === "" && w.quota === 30, "an old saved number above the plan shows the plan number (row not changed)");
w = W({ used_this_month: 31, monthly_quota: 35, plan_allowance: 30, topup_this_month: 5, max_monthly_quota: 35 });
ok(/plus 5 extra from Helm/.test(w.line) && w.max === 35, "extra pictures from Helm shown");

const ps = R("public/photo-render-settings.js"), ctl = R("public/control.html");
ok(ctl.includes('id="pr_more"') && ctl.includes(">Get more pictures<") && ctl.includes('id="pr_more_n"'), "Settings card has Get more pictures");
ok(/BPStore\.photoRender\.requestMore\(n,/.test(ps) && !/razorpay|checkout|payment_link/i.test(ps), "Get more pictures sends a request to Helm only (no payment call)");
ok(/render_above_plan/.test(ps) && /q > lastMax/.test(ps), "studio cannot save above its plan (page + server hint)");
const st = R("public/store-api.js");
ok(/requestMore: \(images, note\) => rpc\("photo_render_request_more"/.test(st), "store: requestMore -> photo_render_request_more");

// builder: message when the limit is reached, before capture
const ui = R("public/photo-render-ui.js");
ok(/render_quota: 'Your studio has used all the photo renders for this month\. To get more, a studio admin can open Settings → Photo renders → Get more pictures\.'/.test(ui), "builder limit-reached message");
const qb = ui.slice(ui.indexOf("  function quotaBlock(n) {"), ui.indexOf("  // R242 (0411): the plain reason"));
const qline = ui.slice(ui.indexOf("  function quotaLine("), ui.indexOf("  // R313 (0493): the plan limit is already reached"));
const F = new Function("state", "PLAIN", qline + qb + "; return { quotaBlock, quotaLine };");
const PL = { render_quota: "FULL" };
ok(F({ cfg: { used_this_month: 30, monthly_quota: 30 } }, PL).quotaBlock(1) === "FULL", "30 of 30 -> refused before capture");
ok(F({ cfg: { used_this_month: 28, monthly_quota: 30 } }, PL).quotaBlock(2) === "" && F({ cfg: { used_this_month: 28, monthly_quota: 30 } }, PL).quotaBlock(4) === "FULL", "exactly at the limit passes, over it does not");
ok(F({ cfg: null }, PL).quotaBlock(1) === "", "no settings (older server) -> server decides");
ok(F({}, PL).quotaLine(23, 30, 30) === "23 of 30 pictures used this month (your plan includes 30).", "builder quota line");
ok(/var capMsg = quotaBlock\(params\.n\) \|\| await capBlock\(params\.n\);/.test(ui), "plan check runs with the Helm-wide check");

// HQ
const hq = R("public/hq.js"), hqh = R("public/hq.html");
ok(hqh.includes('id="plRenders"') && /hq_set_plan_renders/.test(hq), "HQ Plans: photo renders per month field");
ok(/call\("hq_render_studio"/.test(hq) && /call\("hq_render_topup"/.test(hq) && /call\("hq_render_override_set"/.test(hq), "HQ studio page: usage, extra pictures, per-studio number");
ok(/if \(!can\("billing\.write"\)\) return;/.test(hq.slice(hq.indexOf("async function loadRenders"))), "HQ grant controls only with Billing edit");

// SQL rules
const sql = R("supabase/migrations/0493_r313_render_allowance.sql");
ok(/when 'starter' then 30 when 'studio' then 100 when 'enterprise' then 300 else 30/.test(sql), "plan defaults 30 / 100 / 300");
ok(/revoke all on public\.photo_render_topups from public, anon, authenticated/.test(sql) && /revoke all on public\.photo_render_hq_limits from public, anon, authenticated/.test(sql), "studios cannot touch top-ups / overrides");
ok(/_hq27_require\('billing\.write', true\)/.test(sql) && /'hq\.render\.topup'/.test(sql), "HQ grant: Billing edit + audit row");
ok(/zz_r0_r493_render_allowance before insert on public\.photo_render_usage/.test(sql) && /pg_advisory_xact_lock\(hashtextextended\('photo_render:' \|\| NEW\.org_id::text, 0\)\)/.test(sql), "database trigger with the per-studio lock");
const upd = [...sql.matchAll(/\b(update|delete from)\s+public\.(photo_render_settings|studio_subscriptions|organizations)\b[^;]*/gi)].map((m) => m[0]);
ok(upd.length === 1 && /set own_limit_set = true where org_id = public\.current_org_id\(\) and not own_limit_set/.test(upd[0]) && !/drop (table|column)/i.test(sql),
  "no stored row changed by the migration; only a studio's own save marks its own row, nothing dropped");
ok(/add column if not exists own_limit_set boolean not null default false/.test(sql) && /where s\.org_id = p_org and s\.own_limit_set;/.test(sql), "numbers saved before 0493 are ignored (flag defaults false)");
ok(!/[^\x00-\x7f]/.test(sql), "SQL is ASCII only");
console.log(`R313-RENDER: ALL PASS (${n})`);
