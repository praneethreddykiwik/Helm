// R297 (0474): ops-alert e-mails the HQ alert address when HQ System health stays red - without going through comms-dispatch.
// The REAL handler runs against the mocked database client and a mocked e-mail provider. Proves:
//  1 only the timer may call it (secret); wrong method / no secret / wrong secret are refused before any database call
//  2 nothing to send (green / off / too soon / sent recently / in progress): no e-mail, no mark
//  3 an alert: ONE e-mail to the address the database gave, the red lines in it, the HQ link, a transactional footer, no
//    unsubscribe header; then ops_alert_mark(true). The answer never names the recipient.
//  4 the provider fails / a bad address / no lines: ops_alert_mark(false) so the next run tries again
//  5 no e-mail provider: nothing is claimed at all; SQL 0474 not run yet: a calm "not_set_up"; a database error: 500
// Mock-only: no network, no real e-mail.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, resetSupaMock, supaLog, fetchLog, captureConsoleError } from "./harness.ts";

const g = globalThis as any;
const FN = "../../supabase/functions/ops-alert/index.ts";
const CRON = "ops-alert-shared-secret-xyz";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_OPS_ALERT_SECRET: CRON, APP_URL: "https://www.helm.events" };
const RESEND = { RESEND_API_KEY: "re_test", RESEND_FROM: "Helm <hello@helm.events>" };
const CHECKS = [
  { key: "dispatcher", label: "E-mail / WhatsApp sender (comms-dispatch)", text: "last run 14 Dec 10:02 UTC - not running every 5 minutes" },
  { key: "queues", label: "Message queues", text: "1 queue(s) with messages waiting over an hour - the sender may be off" },
];
const ALERT = { marker: "r297-0474", send: true, to: "notifications@helm.events", since: "2026-12-14T10:05:00Z", checks: CHECKS };

async function run(claim: unknown, o: { env?: Record<string, string>; secret?: string | null; method?: string; provider?: number } = {}) {
  resetSupaMock();
  const marks: boolean[] = [];
  g.__supaRpc = (name: string, args: any) => {
    if (name === "ops_alert_claim") return typeof claim === "function" ? (claim as any)() : claim;
    if (name === "ops_alert_mark") { marks.push(args.p_sent); return { data: true, error: null }; }
    return { data: null, error: null };
  };
  const restoreEnv = setEnv({ ...BASE, ...RESEND, ...(o.env || {}) });
  const restoreFetch = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse(o.provider && o.provider >= 400 ? { message: "nope" } : { id: "e1" }, o.provider || 200); throw new Error("unexpected fetch " + url); });
  try {
    const h = await loadHandler(FN);
    const headers: Record<string, string> = {};
    if (o.secret !== null) headers["x-helm-cron-secret"] = o.secret === undefined ? CRON : o.secret;
    const { result } = await captureConsoleError(async () => await h(new Request("https://fn.local/", { method: o.method || "POST", headers })));
    const body = await result.text();
    return { status: result.status, out: JSON.parse(body), raw: body, rpcs: supaLog().filter((x) => x.rpc).map((x) => x.rpc) as string[], marks, mails: fetchLog() };
  } finally { restoreFetch(); restoreEnv(); }
}

Deno.test("R297 ops-alert: only the timer may call it - method, missing secret, wrong secret, unset secret are refused before any database call", async () => {
  const a = await run({ data: ALERT, error: null }, { method: "GET" }); assertEquals(a.status, 405); assertEquals(a.rpcs, []);
  const b = await run({ data: ALERT, error: null }, { secret: null }); assertEquals(b.status, 401); assertEquals(b.rpcs, []);
  const c = await run({ data: ALERT, error: null }, { secret: "wrong" }); assertEquals(c.status, 401); assertEquals(c.rpcs, []); assertEquals(c.mails.length, 0);
  const d = await run({ data: ALERT, error: null }, { env: { HELM_OPS_ALERT_SECRET: "" } }); assertEquals(d.status, 401); assertEquals(d.rpcs, []);
});

Deno.test("R297 ops-alert: nothing to send (green / off / too soon / sent recently / in progress / odd answers) -> no e-mail, no mark", async () => {
  for (const reason of ["green", "off", "too_soon", "sent_recently", "in_progress"]) {
    const r = await run({ data: { marker: "r297-0474", send: false, reason }, error: null });
    assertEquals(r.status, 200); assertEquals(r.out, { status: "ok", sent: 0, reason }); assertEquals(r.rpcs, ["ops_alert_claim"]); assertEquals(r.mails.length, 0); assertEquals(r.marks, []);
  }
  for (const odd of [null, [], "x", { send: "true", to: "a@b.test", checks: CHECKS }, { send: 1 }, { reason: "<b>nope</b>" }]) {
    const r = await run({ data: odd, error: null });
    assertEquals(r.status, 200); assertEquals(r.out.sent, 0); assertEquals(r.mails.length, 0); assertEquals(r.marks, []);
    assert(/^[a-z_]{1,20}$/.test(r.out.reason), "reason is a plain word");
  }
});

Deno.test("R297 ops-alert: an alert -> ONE e-mail to the address from the database with the red lines + HQ link, then marked sent; the answer never names the recipient", async () => {
  const r = await run({ data: ALERT, error: null });
  assertEquals(r.status, 200); assertEquals(r.out, { status: "ok", sent: 1 }); assertEquals(r.rpcs, ["ops_alert_claim", "ops_alert_mark"]); assertEquals(r.marks, [true]);
  assertEquals(r.mails.length, 1);
  const init = r.mails[0].init!; const mail = JSON.parse(String(init.body));
  assertEquals(mail.to, ["notifications@helm.events"]);
  assert(mail.subject.startsWith("Helm system alert: E-mail / WhatsApp sender (comms-dispatch)"), mail.subject); assert(mail.subject.includes("(+1 more)"));
  assert(mail.text.includes("Helm System health has been red since 14 Dec 2026, 10:05 UTC."));
  assert(mail.text.includes("- Message queues: 1 queue(s) with messages waiting over an hour - the sender may be off"));
  assert(mail.text.includes("https://www.helm.events/hq"), "HQ link");
  assert(mail.text.includes("You received this because you receive Helm system alerts at this address"), "transactional footer");
  assert(/<li[^>]*><strong[^>]*>Message queues:<\/strong> 1 queue/.test(mail.html), "R301: the Helm card, the label in bold");
  assert(!/unsubscribe/i.test(JSON.stringify(mail.headers || {})), "must-send: no unsubscribe header");
  assert(String((init.headers as any)["Idempotency-Key"] || "").startsWith("ops-alert-20261214T100500Z"), "one alert = one provider key");
  assert(!r.raw.includes("notifications@helm.events"), "the answer never names the recipient");
});

Deno.test("R297 ops-alert: provider failure / bad address / no red lines -> marked NOT sent (the next run tries again), answer says send_failed", async () => {
  const a = await run({ data: ALERT, error: null }, { provider: 500 });
  assertEquals(a.out, { status: "ok", sent: 0, reason: "send_failed" }); assertEquals(a.marks, [false]); assertEquals(a.mails.length, 1);
  const b = await run({ data: { ...ALERT, to: "not an address" }, error: null });
  assertEquals(b.out.sent, 0); assertEquals(b.marks, [false]); assertEquals(b.mails.length, 0);
  const c = await run({ data: { ...ALERT, checks: [] }, error: null });
  assertEquals(c.out.sent, 0); assertEquals(c.marks, [false]); assertEquals(c.mails.length, 0);
  const d = await run({ data: { ...ALERT, checks: [{ key: "x", label: "<script>alert(1)</script>", text: "a\nb <img src=x>" }] }, error: null });
  assertEquals(d.out.sent, 1); const m = JSON.parse(String(d.mails[0].init!.body));
  assert(!m.html.includes("<script>") && !/<img src=x/.test(m.html) && m.html.includes("&lt;img src=x&gt;"), "lines are escaped in the HTML part (the only picture is the Helm logo)");
  assert(m.html.includes("&lt;script&gt;"));
});

Deno.test("R297 ops-alert: no e-mail provider -> nothing claimed; SQL 0474 not run -> not_set_up; a database error -> 500; a claim that throws -> 500", async () => {
  const a = await run({ data: ALERT, error: null }, { env: { RESEND_API_KEY: "", RESEND_FROM: "" } });
  assertEquals(a.out, { status: "no_provider" }); assertEquals(a.rpcs, []); assertEquals(a.marks, []);
  const b = await run({ data: null, error: { code: "PGRST202", message: "Could not find the function" } });
  assertEquals(b.status, 200); assertEquals(b.out, { status: "not_set_up" }); assertEquals(b.marks, []);
  const c = await run({ data: null, error: { code: "42501", message: "not authorized" } });
  assertEquals(c.status, 500); assertEquals(c.out, { error: "internal error" }); assertEquals(c.mails.length, 0);
  const d = await run(() => { throw new Error("network"); });
  assertEquals(d.status, 500); assertEquals(d.mails.length, 0);
});

Deno.test("R297 ops-alert message: at most 12 lines, cut and flattened, a bad date is left out, a bad site address falls back", async () => {
  const m = await import("../../supabase/functions/ops-alert/message.mjs");
  assertEquals(m.alertMessage([], "2026-12-14T10:05:00Z", "https://www.helm.events"), null);
  assertEquals(m.alertMessage(null, null, null), null);
  const many = Array.from({ length: 30 }, (_, i) => ({ key: "k" + i, label: "Label " + i, text: "t".repeat(500) }));
  const a = m.alertMessage(many, "not a date", "javascript:alert(1)");
  assertEquals(m.alertLines(many).length, 12); assert(a.subject.includes("(+11 more)")); assert(a.subject.length <= 150);
  assert(a.text.startsWith("Helm System health has been red.")); assert(a.text.includes("https://www.helm.events/hq")); assert(!a.text.includes("javascript:"));
  assertEquals(m.alertLines([{ label: " A\n\tB ", text: " x  y " }, { label: "", text: "z" }, { label: "L" }, null, 3]), [{ label: "A B", text: "x y" }]);
  assertEquals(m.sinceText("2026-01-02T03:04:05Z"), "2 Jan 2026, 03:04 UTC"); assertEquals(m.sinceText(""), "");
});
