// R119 (0327): one welcome batch - claim, render, send through the SHARED mailer (_shared/mailer.ts: SMTP first when
// it is set up, else Resend - the same path the invitation and trial-reminder e-mails already use), mark.
// Used by comms-dispatch (runs every few minutes already) and by welcome-mailer (its own cron, optional).
//
// Safety (the database decides, this file double-checks):
//   * welcome_email_switch() must answer true (one row, default OFF; APPLY-0327-WELCOME-ON.sql turns it on). A database
//     without 0327 has no such function -> error -> nothing is claimed, nothing is sent.
//   * the 0327 claim hands out only rows queued in the last 48 hours, re-checked (studio / member / trial ended / dup)
//     and marked safe = "r119-0327"; a row without that marker (an older claim body) is released, never sent.
// R242 (0410): a "sent" mark that fails is retried; if it still fails the row is noted in ops_send_ledger and the next run
// marks it sent WITHOUT sending it again (_shared/send-ledger.ts, the comms-dispatch rule of 0402).
// Logs carry only counts and SQLSTATE codes - never an address or a name.
import { mailConfig, sendMail, EMAIL_RE, type SmtpSend } from "../_shared/mailer.ts";
import { render } from "./templates.ts";
import { sendLedger } from "../_shared/send-ledger.ts";   // R242 (0410): no double send when the "sent" mark fails
import { noteSkip, optionalMail } from "../_shared/optional-mail.ts";   // R284 (0464): welcome = optional (topic "welcome")

export const SAFE_MARK = "r119-0327";
const UUIDISH = /^[0-9a-f-]{36}$/i;
// why the recipient got it (compliance footer, _shared/email-compliance.mjs)
export const WELCOME_TX_REASON: Record<string, string> = {
  studio_owner: "welcome",
  member: "you joined a studio's team on Helm",
};
// R284 (0464): the welcome is OPTIONAL mail (owner: "welcome / nurture series" may be stopped): Unsubscribe link + one-click
// headers (topic "welcome", sender Helm); an address that left it -> "skipped" (never retried, skip noted with the reason);
// no link could be made -> released ("retry"), never sent without one
export const WELCOME_REASON: Record<string, string> = {
  studio_owner: "you created a Helm studio account",
  member: "you joined a studio's team on Helm",
};

export type WelcomeCounts = { sent: number; skipped: number; failed: number; invalid: number };
type Env = (k: string) => string | undefined;

// deno-lint-ignore no-explicit-any
export async function runWelcomeBatch(admin: any, batch: number, opts: { env?: Env; smtp?: SmtpSend } = {}):
  Promise<{ counts: WelcomeCounts; off?: boolean; noProvider?: boolean; error?: unknown }> {
  const counts: WelcomeCounts = { sent: 0, skipped: 0, failed: 0, invalid: 0 };
  // R154g: no e-mail provider (or no valid sender) -> claim nothing, so no welcome is ever marked "skipped" for it
  // (the 0327 claim only hands out rows queued in the last 48 h - set e-mail up within that window)
  if (!mailConfig(opts.env || ((k: string) => Deno.env.get(k)), "smtp").provider) return { counts, noProvider: true };
  const sw = await admin.rpc("welcome_email_switch");
  if (sw?.error) return { counts, error: sw.error };   // no 0327 -> never claim with an older (unsafe) body
  if (sw?.data !== true) return { counts, off: true };
  const { data: rows, error } = await admin.rpc("welcome_email_outbox_claim", { p_limit: batch });
  if (error) return { counts, error };
  // R242: rows already accepted by the provider whose mark failed before -> marked sent now, never sent again
  const env = opts.env || ((k: string) => Deno.env.get(k));
  const led = await sendLedger(admin, "welcome", env("WELCOME_MARK_RETRY_MS"));
  for (const r of (Array.isArray(rows) ? rows : [])) {
    const id = String(r?.id ?? "");
    if (!UUIDISH.test(id)) { counts.invalid++; continue; }
    let status: "sent" | "skipped" | "retry";
    if (led.already(id)) status = "sent";          // R242: went out before, only the mark was missing
    else if (r?.safe !== SAFE_MARK) status = "retry";   // not re-checked by 0327 -> release, never send
    else {
      const kind = String(r?.kind ?? ""), to = String(r?.to ?? "").trim();
      const mail = render(kind, { name: r?.name, studio: r?.studio, trial: r?.trial === true, trialEndsAt: r?.trial_ends_at });
      const opt = mail && EMAIL_RE.test(to)
        ? await optionalMail(admin, { org: null, to, topic: "welcome", sender: "Helm", reason: WELCOME_REASON[kind] || WELCOME_REASON.member, env })
        : null;
      if (!mail || !EMAIL_RE.test(to)) status = "skipped";
      else if (opt?.why === "opted_out") { status = "skipped"; await noteSkip(admin, "welcome", id, null, "welcome", "opted_out"); }
      else if (!opt?.extra) status = "retry";   // no unsubscribe link right now (database busy) -> release, try next run (48 h window)
      else {
        const res = await sendMail({ to, subject: mail.subject, html: mail.html, text: mail.text, studio: null, footer: opt.extra.footer,
            ...(opt.extra.headers ? { headers: opt.extra.headers } : {}) },
          { prefer: "smtp", ...(opts.env ? { env: opts.env } : {}), ...(opts.smtp ? { smtp: opts.smtp } : {}) });
        // not_configured cannot normally happen here (checked before the claim); if it does, release - never skip
        status = res.status === "sent" ? "sent" : "retry";
      }
    }
    const { error: mErr } = await led.mark(id, status === "sent", () => admin.rpc("welcome_email_outbox_mark", { p_id: id, p_status: status }));
    if (mErr) { counts.failed++; continue; }
    if (status === "retry") counts.failed++; else counts[status]++;
  }
  return { counts };
}
