// ops-alert - R297 (0474): e-mails the HQ alert address when HQ System health STAYS red (the message sender not running,
// a queue waiting over an hour, a scheduled job missing, calls refused ...).
// Why its own function: the normal sender (comms-dispatch) may be the thing that is broken, so this alert must not depend
// on it. It shares only the e-mail provider.
// OFF BY DEFAULT: the database switch (ops_alert_state.enabled, 0474) is off until the owner runs
//   select public.ops_alert_set(true)
// Invoked ONLY by the timer job helm_ops_alert (every 5 minutes) presenting a shared secret.
//
// What a run does: ops_alert_claim() (service role) reads the same health answer HQ shows. Nothing red / off / red for less
// than the wait / already sent in the repeat window -> nothing is sent. Otherwise it answers with the red lines (labels +
// plain sentences only) and the HQ address; this function sends ONE e-mail through the shared mailer and reports back with
// ops_alert_mark(true) - or ops_alert_mark(false) so the next run tries again.
//
// Secrets / env:
//   HELM_OPS_ALERT_SECRET             shared secret; the caller sends it in the `x-helm-cron-secret` header. Unset -> every call 401.
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (injected)
//   SMTP_HOST / SMTP_USER / SMTP_PASS (+ SMTP_PORT, SMTP_FROM) or RESEND_API_KEY + RESEND_FROM - the shared mailer;
//                                     neither set -> nothing is sent, the alert stays due
//   APP_URL                           site origin for the HQ link (default https://www.helm.events)
//
// Logs carry only counts, reasons, SQLSTATE codes and HTTP status - never an address. The answer never names the recipient.
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { errTag, sentryOnce } from "../_shared/cors.ts";
import { BodyTooLarge, clientIp, durableLimits, rateLimitAll, readBodyCapped } from "../_shared/limits.ts";
import { postalAddress, txFooter } from "../_shared/email-compliance.mjs";
import { logger } from "../_shared/log.ts";
import { mailConfig, sendMail } from "../_shared/mailer.ts";
import { alertMessage } from "./message.mjs";

const enc = new TextEncoder();
const EMAIL = /^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/;

export async function secretMatches(given: string, expected: string): Promise<boolean> {
  if (!expected || !given) return false;
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(given)),
    crypto.subtle.digest("SHA-256", enc.encode(expected)),
  ]);
  const x = new Uint8Array(a), y = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const log = logger("ops-alert", req);   // R142: JSON log lines with the request id
  const report = sentryOnce(req);   // R142: one Sentry event per run at most (function name + tag only)
  try {
    if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
    // E2E-1226 EDGE-05: the cheap in-memory limit first (no database write), the shared secret next (constant-time),
    // and the durable (rate_hit) limit only for a caller that holds the secret
    const limits: Array<[string, number, number]> = [["opsalert:ip:" + clientIp(req), 30, 60_000]];
    const wait = await rateLimitAll(limits);
    if (wait) return new Response(JSON.stringify({ error: "too many requests" }), { status: 429, headers: { "Content-Type": "application/json", "Retry-After": String(wait) } });
    await readBodyCapped(req);   // body unused; drained under the 16 KB cap (413 above it)
    const ok = await secretMatches(req.headers.get("x-helm-cron-secret") || "", Deno.env.get("HELM_OPS_ALERT_SECRET") || "");
    if (!ok) return json({ error: "unauthorized" }, 401);
    const dWait = await durableLimits(limits);
    if (dWait) return new Response(JSON.stringify({ error: "too many requests" }), { status: 429, headers: { "Content-Type": "application/json", "Retry-After": String(dWait) } });

    const env = (k: string) => Deno.env.get(k);
    // no e-mail provider -> do not claim (a claim would start the 10-minute lease for nothing); the alert stays due
    const mc = mailConfig(env);
    if (!mc.provider) { log.warn("no e-mail provider - nothing claimed", undefined, { why: mc.note ? "sender" : "unset" }); return json({ status: "no_provider" }); }
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

    const { data, error } = await admin.rpc("ops_alert_claim");
    if (error) {
      if (/PGRST202|42883/.test(String(error.code || ""))) return json({ status: "not_set_up" });   // SQL 0474 not run yet
      log.error("claim failed", errTag(error)); report.error(error); return json({ error: "internal error" }, 500);
    }
    // deno-lint-ignore no-explicit-any
    const d: any = data && typeof data === "object" && !Array.isArray(data) ? data : {};
    if (d.send !== true) return json({ status: "ok", sent: 0, reason: /^[a-z_]{1,20}$/.test(String(d.reason ?? "")) ? String(d.reason) : "none" });

    const to = String(d.to ?? "").trim().toLowerCase();
    const msg = alertMessage(d.checks, d.since, env("APP_URL"));
    let sent = false;
    if (EMAIL.test(to) && msg) {
      const footer = txFooter("you receive Helm system alerts at this address", { app: env("APP_URL"), address: postalAddress(env) });
      const r = await sendMail({ to, subject: msg.subject, html: msg.html, text: msg.text, fromName: "Helm Alerts", studio: null, footer },
        { env, idempotencyKey: "ops-alert-" + String(d.since ?? "").replace(/[^0-9A-Za-z]/g, "").slice(0, 40) });
      sent = r.status === "sent";
      if (!sent) log.error("provider failed", r.provider || "unknown");
    } else {
      log.error("alert not sendable", !msg ? "no_lines" : "bad_address");
    }
    const { error: mErr } = await admin.rpc("ops_alert_mark", { p_sent: sent });
    if (mErr) { log.error("mark failed", errTag(mErr)); report.error(mErr); }
    log.info("run", { sent: sent ? 1 : 0, failed: sent ? 0 : 1 });
    if (!sent) report.fail("send_failed");   // tried again on the next run
    return json({ status: "ok", sent: sent ? 1 : 0, ...(sent ? {} : { reason: "send_failed" }) });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    log.error("ops-alert error", errTag(e));
    report.error(e);
    return json({ error: "internal error" }, 500);
  }
});
