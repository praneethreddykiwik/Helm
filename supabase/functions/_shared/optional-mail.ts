// optional-mail.ts - R284 (0464): the one check every OPTIONAL e-mail makes right before it is sent.
// Asks the database for { opted_out, token } for this address + sender + topic (email_unsub_link, or a lane's own call
// such as comms_outbox_unsub2), then builds the visible Unsubscribe footer + RFC 8058 one-click headers
// (email-compliance.mjs optionalExtra). Opted out / no link -> no extra: the caller marks the row "skipped" (never
// retried) and notes why with noteSkip (lane + row + topic + reason; never the address).
// A database without 0464 (function missing) falls back to the 0165 calls (v1 link, everything-from-this-sender opt-out),
// so a function deployed before APPLY-0464 still sends with a working unsubscribe link.
// Logs: none here (no address, no token ever logged).
import { appBase, optionalExtra, postalAddress } from "./email-compliance.mjs";

export type Extra = { footer: { text: string; html: string }; headers?: Record<string, string> };
export type Topic = "trial" | "welcome" | "activity" | "follow_up" | "greetings" | "reminders";
export type Answer = { ok?: boolean; opted_out?: boolean; token?: string } | null;
type Env = (k: string) => string | undefined;
type Rpc = { data: unknown; error: unknown };
// deno-lint-ignore no-explicit-any
type Admin = { rpc: (fn: string, args?: Record<string, unknown>) => any };

// PostgREST "function not found" (PGRST202) / Postgres undefined_function (42883) = 0464 not applied yet
export function missingFn(e: unknown): boolean {
  const c = String((e as { code?: unknown } | null)?.code ?? "");
  return c === "PGRST202" || c === "42883";
}

async function call(admin: Admin, fn: string, args: Record<string, unknown>): Promise<Rpc> {
  try { const r = await admin.rpc(fn, args); return { data: r?.data, error: r?.error ?? null }; }
  catch (e) { return { data: null, error: e ?? new Error("rpc failed") }; }
}

// { ok, opted_out, token } for an address + sender (org null = Helm itself) + topic
export async function optOutAnswer(admin: Admin, org: string | null, to: string, topic: Topic): Promise<Answer> {
  const r = await call(admin, "email_unsub_link", { p_org: org, p_email: to, p_topic: topic });
  if (!r.error) return (r.data && typeof r.data === "object") ? r.data as Answer : null;
  if (!missingFn(r.error)) return null;
  const [o, t] = await Promise.all([call(admin, "email_is_opted_out", { p_org: org, p_email: to }), call(admin, "email_unsub_token", { p_org: org, p_email: to })]);
  if (o.error || t.error) return null;
  return { ok: true, opted_out: o.data === true, token: String(t.data ?? "") };
}

// the follow-up lane (claim output has no org id): comms_outbox_unsub2, else 0165's comms_outbox_unsub
export async function outboxOptOutAnswer(admin: Admin, id: string): Promise<Answer> {
  const r = await call(admin, "comms_outbox_unsub2", { p_id: id });
  if (!r.error) return (r.data && typeof r.data === "object") ? r.data as Answer : null;
  if (!missingFn(r.error)) return null;
  const v1 = await call(admin, "comms_outbox_unsub", { p_id: id });
  return !v1.error && v1.data && typeof v1.data === "object" ? v1.data as Answer : null;
}

// R311 (0491): a studio's payment / quote reminder row -> { ok, opted_out (this studio's reminders only), token }.
// A database without 0491 (or any error) -> null: the reminder goes out exactly as before 0491 (service footer, no link).
export async function outboxReminderAnswer(admin: Admin, id: string): Promise<Answer> {
  const r = await call(admin, "comms_outbox_reminder_unsub", { p_id: id });
  return !r.error && r.data && typeof r.data === "object" ? r.data as Answer : null;
}

// footer + headers from an answer, or why not (pure apart from env)
export function extraFrom(u: Answer, o: { sender: string; reason: string; app?: string; env: Env }):
  { extra: Extra | null; why: "ok" | "opted_out" | "no_link" } {
  const fn = String(o.env("SUPABASE_URL") || "").replace(/\/+$/, "");
  const r = optionalExtra(u, { app: appBase(o.app ?? o.env("APP_URL")), functionsUrl: fn ? fn + "/functions/v1" : "",
    address: postalAddress(o.env), sender: o.sender, reason: o.reason, mailto: o.env("UNSUB_MAILTO") }) as { extra?: Extra; skip?: "opted_out" | "no_link" };
  return r.extra ? { extra: r.extra, why: "ok" } : { extra: null, why: r.skip || "no_link" };
}

export async function optionalMail(admin: Admin, o: { org: string | null; to: string; topic: Topic; sender: string; reason: string; app?: string; env: Env }) {
  return extraFrom(await optOutAnswer(admin, o.org, o.to, o.topic), o);
}

// best effort: a skipped optional send, with its reason (a database without 0464 -> nothing noted)
export async function noteSkip(admin: Admin, lane: string, rowId: string | null, org: string | null, topic: Topic, why: "opted_out" | "no_link" | "ok") {
  if (why === "ok") return;
  await call(admin, "email_optout_note_skip", { p_lane: lane, p_row: rowId, p_org: org, p_topic: topic, p_reason: why });
}
