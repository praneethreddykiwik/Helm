// R284 (0465) comms-dispatch: team-chat files of studios whose admin turned on "Automatically delete chat files older than ..."
// The handler records every listed + re-checked row as 'planned' BEFORE the delete, removes ONLY the names the database
// accepted, from chat-media ONLY, <= 100 per Storage call, then records 'removed' / 'failed'. Errors never stop the run.
// Logs carry counts only. Mock-only: mocked Supabase (rpc + storage.remove); no network, nothing is deleted anywhere.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, loadHandler, resetSupaMock } from "./harness.ts";

const g = globalThis as any;
const FN = "../../supabase/functions/comms-dispatch/index.ts";
const CRON = "comms-shared-secret-xyz";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_COMMS_SECRET: CRON,
  HELM_COMMS_ENABLED: "true", APP_URL: "https://www.helm.events" };
const A = "a0000000-0000-4000-8000-000000000465", B = "b0000000-0000-4000-8000-000000000465";
const CONV = "c0000000-0000-4000-8000-000000000465";
const req = () => new Request("https://fn.local/", { method: "POST", headers: { "Content-Type": "application/json", "x-helm-cron-secret": CRON }, body: "{}" });
const u = (i: number) => "00000000-0000-4000-8000-" + String(i).padStart(12, "0");
const good = (org: string, i: number) => ({ org_id: org, message_id: u(i), bucket: "chat-media", name: org + "/" + CONV + "/f" + i + ".jpg", size_bytes: 10, days: 30, planned: false, in_storage: true });
const TAMPERED = [
  { ...good(A, 900), bucket: "event-docs" },
  { ...good(A, 901), name: B + "/" + CONV + "/x.jpg" },
  { ...good(A, 902), name: A + "x/" + CONV + "/x.jpg" },
  { ...good(A, 903), name: A + "/" + CONV + "/../x.jpg" },
  { ...good("00000000-0000-4000-8000-000000000001", 904), name: "00000000-0000-4000-8000-000000000001/" + CONV + "/x.jpg" },
  null,
];

type Env = { due: any; dueErr?: any; refuse?: Set<string>; removeErr?: any };
async function run(env: Env) {
  resetSupaMock(); setEnv(BASE);
  const records: any[] = [], removes: { bucket: string; names: string[] }[] = [], order: string[] = [];
  g.__supaRpc = (name: string, args: any) => {
    if (name === "comms_outbox_claim") return { data: [], error: null };
    if (name === "chat_file_retention_due") { order.push("due"); return env.dueErr ? { data: null, error: env.dueErr } : { data: env.due, error: null }; }
    if (name === "chat_file_retention_record") {
      order.push(args.p_stage); records.push(args);
      const ok = (args.p_items as any[]).filter((x) => !(env.refuse && env.refuse.has(x.name)));
      return { data: ok.map((x) => ({ message_id: x.message_id, name: x.name })), error: null };
    }
    return { data: null, error: null };
  };
  g.__supaStorage = (bucket: string, op: string, paths: string[]) => {
    assertEquals(op, "remove");
    order.push("remove"); removes.push({ bucket, names: paths.slice() });
    if (env.removeErr) return { data: null, error: env.removeErr };
    return { data: paths.map((name) => ({ name, bucket_id: bucket })), error: null };
  };
  const logs: string[] = [];
  const o = { log: console.log, warn: console.warn, error: console.error };
  console.log = (...a: unknown[]) => logs.push(a.join(" ")); console.warn = (...a: unknown[]) => logs.push(a.join(" ")); console.error = (...a: unknown[]) => logs.push(a.join(" "));
  let res: Response;
  try { const h = await loadHandler(FN); res = await h(req()); } finally { console.log = o.log; console.warn = o.warn; console.error = o.error; }
  return { res, records, removes, order, logs };
}

Deno.test("r284 chat files: planned BEFORE, only accepted chat-media names removed (<= 100 per call), removed AFTER; tampered rows refused", async () => {
  const rows = [...Array.from({ length: 150 }, (_, i) => good(A, i)), good(B, 500), ...TAMPERED];
  const refused = good(A, 7).name;
  const r = await run({ due: rows, refuse: new Set([refused]) });
  assertEquals(r.res.status, 200);
  assert(r.removes.length >= 2 && r.removes.every((x) => x.bucket === "chat-media" && x.names.length <= 100));
  const removed = r.removes.flatMap((x) => x.names);
  assertEquals(removed.length, 150);   // 149 of A (one refused by the database) + 1 of B
  assert(!removed.includes(refused));
  for (const t of TAMPERED) if (t) assert(!removed.includes(t.name));
  assert(removed.every((n) => n.startsWith(A + "/") || n.startsWith(B + "/")));
  assertEquals(r.order[0], "due");
  assert(r.order.indexOf("planned") < r.order.indexOf("remove") && r.order.lastIndexOf("removed") > r.order.indexOf("remove"));
  const joined = r.logs.join("\n");
  assert(joined.includes("\"refused\":6"));
  assert(!joined.includes(A) && !joined.includes(CONV) && !joined.includes(".jpg"), "counts only in the log");
});

Deno.test("r284 chat files: a due error or a Storage error never stops the run", async () => {
  const a = await run({ due: null, dueErr: { code: "XX000", message: "boom" } });
  assertEquals(a.res.status, 200); assertEquals(a.removes.length, 0);
  const b = await run({ due: [good(A, 1)], removeErr: { message: "denied" } });
  assertEquals(b.res.status, 200);
  assert(b.records.some((x) => x.p_stage === "failed"));
  assert(!b.records.some((x) => x.p_stage === "removed"));
});

Deno.test("r284 chat files: the database accepts nothing -> Storage is never called", async () => {
  const r = await run({ due: [good(A, 1), good(A, 2)], refuse: new Set([good(A, 1).name, good(A, 2).name]) });
  assertEquals(r.res.status, 200); assertEquals(r.removes.length, 0);
});
