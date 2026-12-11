// R282 (0463) comms-dispatch: the uploaded files of free-trial studios whose data the deletion has ALREADY deleted.
// The handler removes ONLY the names trial_retention_files_due lists AND trial-files.mjs re-checks (allowlisted bucket,
// first folder exactly the studio id, no "..", never the template / sample master), at most 100 per Storage call, then
// records removed / left per studio with trial_retention_files_mark. Errors never stop the run. Logs carry counts only.
// Mock-only: mocked Supabase (rpc + storage.remove); no network, nothing is deleted anywhere.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, loadHandler, resetSupaMock, supaLog } from "./harness.ts";

const g = globalThis as any;
const FN = "../../supabase/functions/comms-dispatch/index.ts";
const CRON = "comms-shared-secret-xyz";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_COMMS_SECRET: CRON,
  APP_URL: "https://www.helm.events" };
const D = "d0000000-0000-4000-8000-000000000463", D2 = "d0000000-0000-4000-8000-000000000464";
const OTHER = "e0000000-0000-4000-8000-000000000001";
const ALLOW = ["booklet-snapshots", "chat-media", "event-docs", "invite-media", "member-avatars", "task-proof", "vendor-invoices"];
const req = () => new Request("https://fn.local/", { method: "POST", headers: { "Content-Type": "application/json", "x-helm-cron-secret": CRON }, body: "{}" });
const u = (i: number) => "00000000-0000-4000-8000-" + String(i).padStart(12, "0");

// the good rows: 150 chat files of D (two Storage calls), 1 file in every other allowlisted bucket, 2 files of D2
function goodRows() {
  const rows: any[] = [];
  for (let i = 0; i < 150; i++) rows.push({ org_id: D, bucket: "chat-media", name: D + "/" + u(1) + "/" + u(i) + ".png" });
  for (const b of ALLOW.filter((x) => x !== "chat-media")) rows.push({ org_id: D, bucket: b, name: D + "/" + u(2) + "/" + b + ".png" });
  rows.push({ org_id: D2, bucket: "event-docs", name: D2 + "/" + u(3) + "/a.pdf" }, { org_id: D2, bucket: "invite-media", name: D2 + "/" + u(3) + "/b.png" });
  return rows;
}
// rows the database should never send - each must be refused, never removed
const TAMPERED = [
  { org_id: D, bucket: "helm-manual", name: D + "/manual.pdf" },                   // not a studio-upload bucket
  { org_id: D, bucket: "upload-quarantine", name: D + "/q.png" },
  { org_id: D, bucket: "chat-media", name: OTHER + "/" + u(9) + "/x.png" },         // another studio's folder
  { org_id: D, bucket: "chat-media", name: D + "x/look.png" },                      // look-alike folder
  { org_id: D, bucket: "chat-media", name: D + "-copy/look.png" },
  { org_id: D, bucket: "chat-media", name: "otherorg/" + D + "/nested.png" },       // nested
  { org_id: D, bucket: "chat-media", name: D + "/../" + OTHER + "/up.png" },        // climbs out
  { org_id: D, bucket: "chat-media", name: D + "/" },                               // the folder itself
  { org_id: D, bucket: "chat-media", name: D },                                     // bare id
  { org_id: D.toUpperCase(), bucket: "chat-media", name: D.toUpperCase() + "/x.png" },
  { org_id: "00000000-0000-4000-8000-000000000001", bucket: "chat-media", name: "00000000-0000-4000-8000-000000000001/x.png" },   // template
  { org_id: "a5a5a5a5-0166-4000-8000-000000000001", bucket: "chat-media", name: "a5a5a5a5-0166-4000-8000-000000000001/x.png" },   // sample master
  { org_id: "not-a-uuid", bucket: "chat-media", name: "not-a-uuid/x.png" },
  { org_id: D, bucket: "chat-media", name: 42 },
  null,
];

type Env = { due: any; dueErr?: any; removeErr?: Record<string, any>; keep?: Set<string>; dueThrows?: boolean; empty?: any };
async function run(env: Env) {
  resetSupaMock(); setEnv(BASE);
  const marks: any[] = [], removes: { bucket: string; names: string[] }[] = [], rpcs: string[] = [];
  g.__supaRpc = (name: string, args: any) => {
    rpcs.push(name);
    if (name === "comms_outbox_claim") return { data: [], error: null };
    if (name === "trial_retention_files_mark_empty") { if (env.empty === "throw") throw new Error("boom " + D); return env.empty ?? { data: 0, error: null }; }
    if (name === "trial_retention_files_due") { if (env.dueThrows) throw new Error("boom " + D); return env.dueErr ? { data: null, error: env.dueErr } : { data: env.due, error: null }; }
    if (name === "trial_retention_files_mark") { marks.push(args); return { data: true, error: null }; }
    return { data: null, error: null };
  };
  g.__supaStorage = (bucket: string, op: string, paths: string[]) => {
    assertEquals(op, "remove");
    removes.push({ bucket, names: paths.slice() });
    if (env.removeErr && env.removeErr[bucket]) return { data: null, error: env.removeErr[bucket] };
    return { data: paths.filter((p) => !(env.keep && env.keep.has(p))).map((name) => ({ name, bucket_id: bucket })), error: null };
  };
  const logs: string[] = [];
  const o = { log: console.log, warn: console.warn, error: console.error };
  console.log = (...a: unknown[]) => logs.push(a.join(" ")); console.warn = (...a: unknown[]) => logs.push(a.join(" ")); console.error = (...a: unknown[]) => logs.push(a.join(" "));
  let res: Response;
  try { const h = await loadHandler(FN); res = await h(req()); } finally { console.log = o.log; console.warn = o.warn; console.error = o.error; }
  return { res, marks, removes, rpcs, logs };
}

Deno.test("r282 trial files: removes ONLY the planned names (batches of <= 100, allowlisted buckets), marks removed / left per studio", async () => {
  const good = goodRows();
  const keep = new Set([good[0].name]);   // Storage did not remove one file (e.g. already gone) -> left 1 for D
  const { res, marks, removes, rpcs, logs } = await run({ due: [...good, ...TAMPERED], keep });
  assertEquals(res.status, 200);
  const removed = removes.flatMap((r) => r.names);
  assertEquals(new Set(removed).size, removed.length, "each name once");
  assertEquals([...removed].sort(), good.map((r) => r.name).sort(), "exactly the good names, nothing else");
  for (const r of removes) {
    assert(ALLOW.includes(r.bucket), r.bucket);
    assert(r.names.length >= 1 && r.names.length <= 100, "batch size " + r.names.length);
    for (const n of r.names) { const org = n.split("/")[0]; assert(org === D || org === D2, n); assert(!n.includes("..")); }
    for (const n of r.names) assert(good.some((x) => x.bucket === r.bucket && x.name === n), "name removed from its own bucket only: " + n);
  }
  assertEquals(removes.filter((r) => r.bucket === "chat-media").length, 2, "150 chat files = 2 calls");
  const md = marks.find((m) => m.p_org === D), md2 = marks.find((m) => m.p_org === D2);
  assertEquals(marks.length, 2, "one mark per studio with planned files");
  assertEquals(md, { p_org: D, p_removed: 155, p_left: 1 });
  assertEquals(md2, { p_org: D2, p_removed: 2, p_left: 0 });
  assert(rpcs.indexOf("trial_retention_files_due") < rpcs.indexOf("trial_retention_files_mark"));
  assert(rpcs.includes("assign_notify_claim"), "the run goes on to the next lanes");
  const line = logs.find((l) => l.includes('"msg":"trial files"'));
  assert(line, "a counts line");
  const o = JSON.parse(line!);
  assertEquals([o.due, o.planned, o.removed, o.left, o.refused, o.studios, o.marked], [good.length + TAMPERED.length, good.length, good.length - 1, 1, TAMPERED.length, 2, 2]);
  assert(logs.some((l) => l.includes("trial files refused")), "refused rows are reported");
  for (const l of logs) { assert(!l.includes(D) && !l.includes(D2) && !l.includes(".png"), "no studio id / file name in the log: " + l); }
  assert(supaLog().filter((x) => x.storage).every((x) => x.op === "remove" && x.key === "service-role-secret"), "service-role client only");
});

Deno.test("r282 trial files: a Storage error leaves those files for the next run; the run still answers 200", async () => {
  const good = goodRows();
  const { res, marks, removes, rpcs, logs } = await run({ due: good, removeErr: { "chat-media": { statusCode: "500", message: "boom " + D } } });
  assertEquals(res.status, 200);
  assertEquals(removes.length, 8, "every batch tried once: 2 chat-media + 6 other buckets (D2 shares event-docs / invite-media with D)");
  assertEquals(marks.find((m) => m.p_org === D), { p_org: D, p_removed: 6, p_left: 150 });
  assertEquals(marks.find((m) => m.p_org === D2), { p_org: D2, p_removed: 2, p_left: 0 });
  assert(rpcs.includes("assign_notify_claim"));
  assert(logs.some((l) => l.includes("trial files step failed")));
  for (const l of logs) assert(!l.includes("boom") && !l.includes(D), "the error message / studio id never logged: " + l);
});

Deno.test("r282 trial files: nothing due / switch off / an older database / an error / a throw -> nothing removed, nothing marked, 200", async () => {
  for (const env of [{ due: [] }, { due: null }, { due: null, dueErr: { code: "PGRST202", message: "not found" } },
                     { due: null, dueErr: { code: "42501", message: "permission denied" } }, { due: null, dueThrows: true }] as Env[]) {
    const { res, marks, removes, rpcs, logs } = await run(env);
    assertEquals(res.status, 200);
    assertEquals(removes.length, 0); assertEquals(marks.length, 0);
    assert(rpcs.includes("assign_notify_claim"));
    const failed = logs.some((l) => l.includes("trial files step failed"));
    assertEquals(failed, !!(env.dueThrows || (env.dueErr && env.dueErr.code === "42501")), JSON.stringify(env.dueErr || env.due));
  }
});

Deno.test("r282 trial files: only tampered rows -> no Storage call at all, no mark", async () => {
  const { res, marks, removes } = await run({ due: TAMPERED });
  assertEquals(res.status, 200);
  assertEquals(removes.length, 0); assertEquals(marks.length, 0);
});

Deno.test("r284 review: due studios with no file left are recorded first (mark_empty, no Storage call); errors never stop the run", async () => {
  // nothing to remove, two empty studios recorded: one counts line, no Storage call, no per-studio mark
  const a = await run({ due: [], empty: { data: 2, error: null } });
  assertEquals(a.res.status, 200);
  assertEquals(a.removes.length, 0); assertEquals(a.marks.length, 0);
  assert(a.rpcs.indexOf("trial_retention_files_mark_empty") >= 0 && a.rpcs.indexOf("trial_retention_files_mark_empty") < a.rpcs.indexOf("trial_retention_files_due"),
    "mark_empty runs before the list");
  const line = a.logs.find((l) => l.includes('"msg":"trial files"'));
  assert(line, "a counts line when studios were recorded empty");
  assertEquals(JSON.parse(line!).empty, 2);
  // an older database (function missing): quiet; a refused call or a throw: logged as a step error, the clean-up still runs
  for (const [empty, failed] of [[{ data: null, error: { code: "PGRST202", message: "nf" } }, false], [{ data: null, error: { code: "42501", message: "denied " + D } }, true],
                                 ["throw", true]] as [any, boolean][]) {
    const good = goodRows();
    const r = await run({ due: good, empty });
    assertEquals(r.res.status, 200);
    assertEquals(r.removes.flatMap((x) => x.names).length, good.length, "the files are still removed");
    assertEquals(r.marks.length, 2);
    assertEquals(r.logs.some((l) => l.includes("trial files step failed")), failed, JSON.stringify(empty));
    for (const l of r.logs) assert(!l.includes("boom") && !l.includes("denied") && !l.includes(D), "no message / studio id in the log: " + l);
    assert(r.rpcs.includes("assign_notify_claim"));
  }
});
