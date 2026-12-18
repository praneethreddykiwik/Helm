// R296 (0473): comms-dispatch opens only the queues that have a message waiting.
// The REAL handler runs against the mocked database client; every database call is recorded. Proves:
//  1 a quiet run (nothing waiting): ONE "what is waiting?" call + the heartbeat - no claim, no ledger read, no file clean-up
//  2 one queue waiting: only that queue's claim is called, its message is sent and marked exactly as before
//  3 the safety net - a "sweep" answer, no answer, an error, an older database, an unknown lane name, a broken shape:
//    EVERY queue is claimed, exactly as before R296 (fail open)
//  4 COMMS_FULL_SWEEP_MIN=1: the call is not made at all and every queue is claimed (the switch back)
//  5 the first queue's claim error still answers 500 when that queue is opened
// Mock-only: no network, no real e-mail.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, resetSupaMock, supaLog, fetchLog, captureConsoleError } from "./harness.ts";

const g = globalThis as any;
const FN = "../../supabase/functions/comms-dispatch/index.ts";
const CRON = "comms-shared-secret-xyz";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_COMMS_SECRET: CRON, APP_URL: "https://www.helm.events" };
const RESEND = { RESEND_API_KEY: "re_test", RESEND_FROM: "Helm <hello@helm.events>" };
const D1 = "d0000000-0000-4000-8000-000000000001";
const TOK = "ab".repeat(32);

// every claim a full run makes (R296 changes none of them); eve_reminder_claim is called once per channel
const ALL_CLAIMS = ["comms_outbox_claim", "trial_reminder_email_claim", "trial_retention_email_claim", "trial_followup_email_claim",
  "assign_notify_claim", "task_wa_claim", "delivery_reminder_claim", "vendor_request_claim", "vendor_flow_claim",
  "vendor_bill_reminder_claim", "runsheet_reminder_claim", "staff_email_claim", "staff_update_claim", "eve_reminder_claim",
  "cantwork_email_claim", "enquiry_reply_claim", "helm_notice_outbox_claim", "welcome_email_outbox_claim"];
const due = (lanes: string[], sweep = false) => ({ data: { marker: "r296-0473", sweep, sweep_minutes: 10, lanes, at: "2026-12-14T10:00:00Z" }, error: null });

type Wire = { due: unknown; rows?: Record<string, unknown[]>; fail?: string };
async function run(w: Wire, env: Record<string, string> = {}) {
  resetSupaMock();
  const marks: Record<string, string> = {};
  g.__supaRpc = (name: string, args: any) => {
    if (name === "comms_dispatch_due") return typeof w.due === "function" ? (w.due as any)(args) : w.due;
    if (name === w.fail) return { data: null, error: { code: "XX000", message: "boom" } };
    if (name === "welcome_email_switch") return { data: true, error: null };
    if (/_mark$/.test(name)) { marks[args.p_id] = args.p_status; return { data: null, error: null }; }
    if (/_claim$/.test(name)) return { data: (w.rows && w.rows[name]) || [], error: null };
    return { data: null, error: null };
  };
  const restoreEnv = setEnv({ ...BASE, ...RESEND, ...env });
  const restoreFetch = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse({ id: "e1" }); throw new Error("unexpected fetch " + url); });
  try {
    const h = await loadHandler(FN);
    const { result } = await captureConsoleError(async () => await h(new Request("https://fn.local/", { method: "POST", headers: { "x-helm-cron-secret": CRON } })));
    const rpcs: string[] = supaLog().filter((x) => x.rpc).map((x) => x.rpc);
    const beat = supaLog().filter((x) => x.rpc === "ops_heartbeat_beat").pop();
    return { status: result.status, out: await result.json(), rpcs, claims: rpcs.filter((n) => /_claim$/.test(n)), marks, beat, sends: fetchLog().length, storage: supaLog().filter((x) => x.storage).length };
  } finally { restoreFetch(); restoreEnv(); }
}
const sorted = (a: string[]) => [...new Set(a)].sort();

Deno.test("R296: a quiet run = one 'what is waiting?' call + the heartbeat; no claim, no ledger read, no file clean-up", async () => {
  const r = await run({ due: due([]) });
  assertEquals(r.status, 200); assertEquals(r.out.status, "ok");
  assertEquals(r.rpcs, ["comms_dispatch_due", "ops_heartbeat_beat"]);
  assertEquals(r.claims.length, 0); assertEquals(r.sends, 0); assertEquals(r.storage, 0);
  assertEquals(r.beat.args.p_status, "ok");
  assertEquals(r.beat.args.p_detail.full_run, 0); assertEquals(r.beat.args.p_detail.lanes_due, 0);
  // the default sweep interval goes to the database
  const first = supaLog().find((x) => x.rpc === "comms_dispatch_due");
  assertEquals(first.args, { p_sweep_minutes: 10 });
});

Deno.test("R296: one queue waiting -> only that queue is claimed; the message goes out and is marked as before", async () => {
  const row = { id: D1, kind: "party", to: "orders@deccan.test", offset_min: 60, token: TOK, what: "Chairs", qty: 120, party_name: "Deccan Rentals",
    due_text: "20/10/2026, 04:30 PM", event: "Wedding A", event_date: "20/10/2026", quote_id: "a0000000-0000-4000-8000-00000000da01",
    studio: "Sparkle Events", status: "reminded", identity: { from_name: "Sparkle", reply_to: "ops@sparkle.in" } };
  const r = await run({ due: due(["delivery_reminder"]), rows: { delivery_reminder_claim: [row] } });
  assertEquals(r.claims, ["delivery_reminder_claim"]);
  assertEquals(r.out.sent, 1); assertEquals(r.marks[D1], "sent"); assertEquals(r.sends, 1);
  assert(r.rpcs.includes("ops_send_ledger_open"), "something waiting -> the replay ledger is read as before");
  assertEquals(r.beat.args.p_detail.lanes_due, 1); assertEquals(r.beat.args.p_detail.sent, 1);
});

Deno.test("R296: each lane name opens exactly its own claim(s)", async () => {
  const want: Record<string, string[]> = {
    comms: ["comms_outbox_claim"], trial_reminder: ["trial_reminder_email_claim"],
    trial_retention: ["trial_followup_email_claim", "trial_retention_email_claim"],
    assign_notify: ["assign_notify_claim"], task_wa: ["task_wa_claim"], delivery_reminder: ["delivery_reminder_claim"],
    vendor_request: ["vendor_flow_claim", "vendor_request_claim"], vendor_bill: ["vendor_bill_reminder_claim"],
    runsheet: ["runsheet_reminder_claim"], staff_email: ["staff_email_claim"], staff_update: ["staff_update_claim"],
    eve_email: ["eve_reminder_claim"], eve_whatsapp: ["eve_reminder_claim"], cantwork: ["cantwork_email_claim"],
    enquiry_reply: ["enquiry_reply_claim"], helm_notice: ["helm_notice_outbox_claim"], welcome: ["welcome_email_outbox_claim"],
  };
  const { LANES } = await import("../../supabase/functions/comms-dispatch/due-plan.mjs");
  assertEquals(sorted(Object.keys(want)), sorted([...LANES]), "every lane the sender knows is covered here");
  const seen = new Set<string>();
  for (const [lane, claims] of Object.entries(want)) {
    const r = await run({ due: due([lane]) });
    assertEquals(sorted(r.claims), claims, lane);
    if (lane === "eve_email" || lane === "eve_whatsapp") {
      const ch = supaLog().filter((x) => x.rpc === "eve_reminder_claim").map((x) => x.args.p_channel);
      assertEquals(ch, [lane === "eve_email" ? "email" : "whatsapp"], lane + " channel");
    }
    for (const c of claims) seen.add(c);
  }
  assertEquals(sorted([...seen]), sorted(ALL_CLAIMS), "all lanes together open every claim of a full run");
});

Deno.test("R296: safety net - sweep / no answer / error / older database / unknown lane / broken shape -> EVERY queue, as before", async () => {
  const cases: [string, unknown][] = [
    ["sweep", due([], true)],
    ["sweep with lanes", due(["comms"], true)],
    ["no data", { data: null, error: null }],
    ["function missing (older database)", { data: null, error: { code: "PGRST202", message: "Could not find the function" } }],
    ["database error", { data: null, error: { code: "57014", message: "timeout" } }],
    ["throws", () => { throw new Error("network"); }],
    ["wrong marker", { data: { marker: "something-else", sweep: false, lanes: [] }, error: null }],
    ["lanes not a list", { data: { marker: "r296-0473", sweep: false, lanes: "comms" }, error: null }],
    ["unknown lane (newer database)", due(["comms", "a_new_queue"])],
    ["sweep flag missing", { data: { marker: "r296-0473", lanes: [] }, error: null }],
    ["an array", { data: [], error: null }],
  ];
  for (const [name, answer] of cases) {
    const r = await run({ due: answer });
    assertEquals(r.status, 200, name);
    assertEquals(sorted(r.claims), sorted(ALL_CLAIMS), name + ": every claim");
    assertEquals(r.claims.filter((c) => c === "eve_reminder_claim").length, 2, name + ": both reminder channels");
    assert(r.rpcs.includes("ops_send_ledger_open"), name + ": ledger read");
    assertEquals(r.beat.args.p_detail.full_run, 1, name);
  }
});

Deno.test("R296: COMMS_FULL_SWEEP_MIN=1 -> the call is not made, every queue is claimed (the switch back); 5 is passed through; junk -> 10", async () => {
  const r1 = await run({ due: due([]) }, { COMMS_FULL_SWEEP_MIN: "1" });
  assert(!r1.rpcs.includes("comms_dispatch_due"), "no extra call");
  assertEquals(sorted(r1.claims), sorted(ALL_CLAIMS));
  await run({ due: due([]) }, { COMMS_FULL_SWEEP_MIN: "5" });
  assertEquals(supaLog().find((x) => x.rpc === "comms_dispatch_due").args, { p_sweep_minutes: 5 });
  for (const junk of ["0", "-3", "abc", "61", "2.5", ""]) {
    await run({ due: due([]) }, { COMMS_FULL_SWEEP_MIN: junk });
    assertEquals(supaLog().find((x) => x.rpc === "comms_dispatch_due").args, { p_sweep_minutes: 10 }, "junk " + junk);
  }
});

Deno.test("R296: the first queue's claim error still answers 500 when it is opened; not opened -> the run goes on", async () => {
  const bad = await run({ due: due(["comms"]), fail: "comms_outbox_claim" });
  assertEquals(bad.status, 500); assertEquals(bad.beat.args.p_status, "error");
  const ok = await run({ due: due(["task_wa"]), fail: "comms_outbox_claim" });
  assertEquals(ok.status, 200); assertEquals(ok.claims, ["task_wa_claim"]);
});

Deno.test("R296: plan helpers - only a complete, understood 'not a sweep' answer narrows the run", async () => {
  const m = await import("../../supabase/functions/comms-dispatch/due-plan.mjs");
  assertEquals(m.sweepMinutes(undefined), 10); assertEquals(m.sweepMinutes("1"), 1); assertEquals(m.sweepMinutes(" 15 "), 15);
  assertEquals(m.sweepMinutes("60"), 60); assertEquals(m.sweepMinutes("61"), 10); assertEquals(m.sweepMinutes("1e1"), 10);
  const p = m.planFrom({ marker: "r296-0473", sweep: false, lanes: ["comms", "welcome"] });
  assertEquals(p.full, false); assert(m.laneOn(p, "comms")); assert(m.laneOn(p, "welcome")); assert(!m.laneOn(p, "task_wa")); assert(m.anyLane(p));
  const idle = m.planFrom({ marker: "r296-0473", sweep: false, lanes: [] });
  assertEquals(idle.full, false); assert(!m.anyLane(idle)); assert(!m.laneOn(idle, "comms"));
  for (const bad of [null, undefined, "x", 3, [], {}, { marker: "r296-0473", sweep: "false", lanes: [] }, { marker: "r296-0473", sweep: false, lanes: [1] }]) {
    const q = m.planFrom(bad); assertEquals(q.full, true); assert(m.laneOn(q, "comms")); assert(m.anyLane(q));
  }
  assert(m.laneOn(null, "comms")); assert(m.anyLane(undefined));
});
