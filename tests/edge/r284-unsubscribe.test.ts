// R284 (0464): optional e-mail = topic opt-out + address-free links. Mock-only, no network, no real e-mail.
//   * _shared/optional-mail.ts: the 0464 call first, the 0165 calls only when 0464 is missing, any other error -> no send
//   * comms-dispatch follow-up lane: comms_outbox_unsub2 opted out -> skipped + skip noted (reason, no address); not opted
//     out -> Unsubscribe link + RFC 8058 headers with the v2 token (no address in the URL)
//   * comms-dispatch inbox digest (topic activity): opted out -> not sent, skipped
//   * welcome (send.ts): opted out -> skipped + noted; no link right now -> released (retry), never sent without one
//   * email-unsubscribe: v2 tokens go to email_unsub2_status / email_unsub2_set (one-click = source one_click); v1 unchanged
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { setEnv, installFetch, jsonResponse, loadHandler, resetSupaMock, fetchLog, captureConsoleError } from "./harness.ts";
import { extraFrom, missingFn, optOutAnswer, outboxOptOutAnswer } from "../../supabase/functions/_shared/optional-mail.ts";
import { runWelcomeBatch, SAFE_MARK } from "../../supabase/functions/welcome-mailer/send.ts";

const g = globalThis as any;
const V2 = "v2." + "d".repeat(32) + "." + "e".repeat(64);
const V1 = "v1." + "1".repeat(32) + ".616e61406578616d706c652e636f6d." + "c".repeat(64);
const MISSING = { data: null, error: { code: "PGRST202", message: "not found" } };
const CRON = "comms-shared-secret-xyz";
const BASE = { SUPABASE_URL: "https://proj.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-role-secret", HELM_COMMS_SECRET: CRON,
  APP_URL: "https://www.helm.events", RESEND_API_KEY: "re_test", RESEND_FROM: "Helm <hello@helm.events>" };
const ID = "a0000000-0000-4000-8000-000000000284";
const env = (k: string) => (BASE as Record<string, string>)[k];
function admin(answers: Record<string, unknown>) {
  const log: { name: string; args: any }[] = [];
  return { log, rpc: (name: string, args: any) => { log.push({ name, args }); return Promise.resolve(name in answers ? answers[name] : { data: null, error: null }); } };
}

Deno.test("optional-mail: 0464 first; 0165 only when 0464 is missing; other errors -> no answer", async () => {
  const a = admin({ email_unsub_link: { data: { ok: true, opted_out: false, token: V2 }, error: null } });
  assertEquals(await optOutAnswer(a, null, "a@example.com", "trial"), { ok: true, opted_out: false, token: V2 });
  assertEquals(a.log.map((x) => x.name), ["email_unsub_link"]);
  assertEquals(a.log[0].args, { p_org: null, p_email: "a@example.com", p_topic: "trial" });
  const old = admin({ email_unsub_link: MISSING, email_is_opted_out: { data: true, error: null }, email_unsub_token: { data: V1, error: null } });
  assertEquals(await optOutAnswer(old, null, "a@example.com", "trial"), { ok: true, opted_out: true, token: V1 });
  const broken = admin({ email_unsub_link: { data: null, error: { code: "57014", message: "timeout" } } });
  assertEquals(await optOutAnswer(broken, null, "a@example.com", "trial"), null);
  assertEquals(broken.log.length, 1, "a timeout never falls back to the address-carrying v1 link");
  const ob = admin({ comms_outbox_unsub2: MISSING, comms_outbox_unsub: { data: { ok: true, opted_out: false, token: V1 }, error: null } });
  assertEquals((await outboxOptOutAnswer(ob, ID))?.token, V1);
  assert(missingFn({ code: "42883" }) && !missingFn({ code: "42501" }) && !missingFn(null));
});

Deno.test("optional-mail: extra = visible Unsubscribe + RFC 8058 headers, the link carries no address; opted out / no link -> none", () => {
  const ok = extraFrom({ ok: true, opted_out: false, token: V2 }, { sender: "Helm", reason: "you started a free trial of Helm", env });
  assertEquals(ok.why, "ok");
  assert(ok.extra!.footer.text.includes("Unsubscribe: https://www.helm.events/unsubscribe?t=" + V2));
  assertEquals(ok.extra!.headers!["List-Unsubscribe"], "<mailto:unsubscribe@helm.events?subject=unsubscribe>, <https://proj.supabase.co/functions/v1/email-unsubscribe?t=" + V2 + ">");
  assertEquals(ok.extra!.headers!["List-Unsubscribe-Post"], "List-Unsubscribe=One-Click");
  assert(!JSON.stringify(ok.extra).includes("@example.com"));
  assertEquals(extraFrom({ ok: true, opted_out: true, token: V2 }, { sender: "Helm", reason: "x", env }), { extra: null, why: "opted_out" });
  assertEquals(extraFrom(null, { sender: "Helm", reason: "x", env }), { extra: null, why: "no_link" });
  assertEquals(extraFrom({ ok: true, opted_out: false, token: "v2.bad" }, { sender: "Helm", reason: "x", env }), { extra: null, why: "no_link" });
  assertEquals(extraFrom({ ok: false }, { sender: "Helm", reason: "x", env }), { extra: null, why: "no_link" });
});

// ---- comms-dispatch ------------------------------------------------------------------------------------------------
const FU = { id: ID, purpose: "follow_up", channel: "email", to: "lead@example.com", payload: { subject: "Following up", text: "Just checking in.", studio: "Sparkle Events" } };
function wire(o: { unsub2?: unknown; notices?: unknown[]; digest?: unknown } = {}) {
  resetSupaMock();
  const marks: Record<string, string> = {}, calls: { name: string; args: any }[] = [];
  g.__supaRpc = (name: string, args: any) => {
    calls.push({ name, args });
    if (name === "comms_outbox_claim") return { data: o.notices ? [] : [FU], error: null };
    if (name === "comms_outbox_unsub2") return o.unsub2;
    if (name === "comms_outbox_mark" || name === "helm_notice_outbox_mark") { marks[args.p_id] = args.p_status; return { data: null, error: null }; }
    if (name === "helm_notice_outbox_claim") return { data: o.notices ?? [], error: null };
    if (name === "email_unsub_link") return o.digest;
    if (name === "email_optout_note_skip") return { data: true, error: null };
    return { data: [], error: null };
  };
  return { marks, calls };
}
const run = async () => {
  const r = setEnv(BASE);
  try {
    const h = await loadHandler("../../supabase/functions/comms-dispatch/index.ts");
    const { result, logs } = await captureConsoleError(async () => await h(new Request("https://fn.local/", { method: "POST", headers: { "x-helm-cron-secret": CRON } })));
    return { out: await result.json(), logs };
  } finally { r(); }
};

Deno.test("comms-dispatch follow-up: v2 link (no address), one-click headers; opted out -> skipped + noted", async () => {
  let w = wire({ unsub2: { data: { ok: true, opted_out: false, token: V2 }, error: null } });
  let f = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse({ id: "e1" }); throw new Error("unexpected " + url); });
  try {
    const { out } = await run();
    assertEquals(out.sent, 1); assertEquals(w.marks[ID], "sent");
    const body = JSON.parse(String(fetchLog()[0].init?.body));
    assert(body.text.includes("https://www.helm.events/unsubscribe?t=" + V2));
    assert(body.headers["List-Unsubscribe"].includes("<https://proj.supabase.co/functions/v1/email-unsubscribe?t=" + V2 + ">"));
    assertEquals(body.headers["List-Unsubscribe-Post"], "List-Unsubscribe=One-Click");
    assert(!body.headers["List-Unsubscribe"].includes("lead"), "no address in the unsubscribe URL");
    assert(!w.calls.some((c) => c.name === "comms_outbox_unsub"), "0464 present -> the 0165 call is not used");
  } finally { f(); }
  w = wire({ unsub2: { data: { ok: true, opted_out: true, token: V2 }, error: null } });
  f = installFetch((url) => { throw new Error("unexpected " + url); });
  try {
    const { out, logs } = await run();
    assertEquals(out.skipped, 1); assertEquals(out.sent, 0); assertEquals(w.marks[ID], "skipped");
    const note = w.calls.find((c) => c.name === "email_optout_note_skip");
    assertEquals(note?.args, { p_lane: "comms", p_row: ID, p_org: null, p_topic: "follow_up", p_reason: "opted_out" });
    assert(!logs.join(" ").includes("lead@example.com"));
  } finally { f(); }
});

Deno.test("comms-dispatch inbox digest (topic activity): opted out -> not sent; else Unsubscribe + headers", async () => {
  const notice = { id: ID, kind: "inbox_digest", to: ["staff@example.com"], data: { name: "Ravi", studio: "Sparkle", mode: "daily", items: [{ title: "Quote approved" }] } };
  let w = wire({ notices: [notice], digest: { data: { ok: true, opted_out: true, token: V2 }, error: null } });
  let f = installFetch((url) => { throw new Error("unexpected " + url); });
  try {
    await run();
    assertEquals(fetchLog().length, 0);
    assertEquals(w.marks[ID], "skipped");
    assertEquals(w.calls.find((c) => c.name === "email_unsub_link")?.args, { p_org: null, p_email: "staff@example.com", p_topic: "activity" });
    assertEquals(w.calls.find((c) => c.name === "email_optout_note_skip")?.args.p_reason, "opted_out");
  } finally { f(); }
  w = wire({ notices: [notice], digest: { data: { ok: true, opted_out: false, token: V2 }, error: null } });
  f = installFetch((url) => { if (url === "https://api.resend.com/emails") return jsonResponse({ id: "e1" }); throw new Error("unexpected " + url); });
  try {
    await run();
    assertEquals(fetchLog().length, 1); assertEquals(w.marks[ID], "sent");
    const body = JSON.parse(String(fetchLog()[0].init?.body));
    assertEquals(body.headers["List-Unsubscribe-Post"], "List-Unsubscribe=One-Click");
    assert(body.text.includes("Unsubscribe: https://www.helm.events/unsubscribe?t=" + V2));
  } finally { f(); }
});

// ---- welcome (send.ts) ---------------------------------------------------------------------------------------------
Deno.test("welcome: opted out -> skipped + noted, no send; no link right now -> released (retry); else Unsubscribe + headers", async () => {
  const row = { id: ID, kind: "studio_owner", to: "owner@example.com", studio: "Studio A", name: "Asha", trial: false, safe: SAFE_MARK };
  const wenv = (k: string) => ({ SMTP_HOST: "smtp.gmail.com", SMTP_USER: "owner@gmail.com", SMTP_PASS: "app-pass", APP_URL: "https://www.helm.events",
    SUPABASE_URL: "https://proj.supabase.co", WELCOME_MARK_RETRY_MS: "0" } as Record<string, string>)[k];
  const mk = (link: unknown) => admin({ welcome_email_switch: { data: true, error: null }, welcome_email_outbox_claim: { data: [row], error: null },
    ops_send_ledger_open: { data: [], error: null }, email_unsub_link: link, welcome_email_outbox_mark: { data: "ok", error: null },
    email_optout_note_skip: { data: true, error: null } });
  const sent: any[] = [];
  const smtp = async (_c: unknown, m: unknown) => { sent.push(m); };
  let a = mk({ data: { ok: true, opted_out: true, token: V2 }, error: null });
  let out = await runWelcomeBatch(a, 5, { env: wenv, smtp });
  assertEquals(out.counts.skipped, 1); assertEquals(sent.length, 0);
  assertEquals(a.log.find((x) => x.name === "welcome_email_outbox_mark")?.args.p_status, "skipped");
  assertEquals(a.log.find((x) => x.name === "email_optout_note_skip")?.args, { p_lane: "welcome", p_row: ID, p_org: null, p_topic: "welcome", p_reason: "opted_out" });
  a = mk({ data: null, error: { code: "57014", message: "timeout" } });
  out = await runWelcomeBatch(a, 5, { env: wenv, smtp });
  assertEquals(sent.length, 0); assertEquals(a.log.find((x) => x.name === "welcome_email_outbox_mark")?.args.p_status, "retry");
  a = mk({ data: { ok: true, opted_out: false, token: V2 }, error: null });
  out = await runWelcomeBatch(a, 5, { env: wenv, smtp });
  assertEquals(out.counts.sent, 1); assertEquals(sent.length, 1);
  assertEquals(sent[0].headers["List-Unsubscribe-Post"], "List-Unsubscribe=One-Click");
  assert(sent[0].text.includes("Unsubscribe: https://www.helm.events/unsubscribe?t=" + V2));
  assertEquals(a.log.find((x) => x.name === "email_unsub_link")?.args, { p_org: null, p_email: "owner@example.com", p_topic: "welcome" });
});

// ---- email-unsubscribe -----------------------------------------------------------------------------------------------
Deno.test("email-unsubscribe: v2 one-click -> email_unsub2_set (one_click); v2 JSON -> topic + undo; v1 keeps the 0165 calls", async () => {
  resetSupaMock();
  const calls: { name: string; args: any }[] = [];
  g.__supaRpc = (name: string, args: any) => {
    calls.push({ name, args });
    if (name === "email_unsub2_set") return { data: { ok: true, sender: "Helm", email: "a***@example.com", topic: "trial", topic_label: "free-trial reminders and follow-ups", opted_out: args.p_opt_out, can_undo: args.p_opt_out }, error: null };
    if (name === "email_unsub2_status") return { data: { ok: true, sender: "Helm", email: "a***@example.com", topic: "trial", topic_label: "free-trial reminders and follow-ups", opted_out: true, can_undo: false }, error: null };
    if (name === "email_unsub_status") return { data: { ok: true, sender: "Helm", email: "a***@example.com", opted_out: false }, error: null };
    return { data: null, error: null };
  };
  const r = setEnv(BASE); const f = installFetch((u) => { throw new Error("unexpected " + u); });
  try {
    const h = await loadHandler("../../supabase/functions/email-unsubscribe/index.ts");
    const { result, logs } = await captureConsoleError(async () => await h(new Request("https://fn.local/email-unsubscribe?t=" + V2,
      { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: "List-Unsubscribe=One-Click" })));
    assertEquals(await result.text(), "unsubscribed");
    assertEquals(calls[0], { name: "email_unsub2_set", args: { p_token: V2, p_opt_out: true, p_source: "one_click" } });
    assert(!logs.join(" ").includes(V2));
    const post = (b: unknown) => new Request("https://fn.local/email-unsubscribe", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(b) });
    const s = await (await h(post({ t: V2, action: "status" }))).json();
    assertEquals(s, { ok: true, sender: "Helm", email: "a***@example.com", opted_out: true, topic: "trial", topic_label: "free-trial reminders and follow-ups", can_undo: false });
    const s1 = await (await h(post({ t: V1, action: "status" }))).json();
    assertEquals(calls[calls.length - 1].name, "email_unsub_status");
    assertEquals(s1, { ok: true, sender: "Helm", email: "a***@example.com", opted_out: false });
    const g2 = await h(new Request("https://fn.local/email-unsubscribe?t=" + V2));
    assertEquals(g2.status, 303); assertEquals(g2.headers.get("Location"), "https://www.helm.events/unsubscribe?t=" + V2);
  } finally { f(); r(); }
});
