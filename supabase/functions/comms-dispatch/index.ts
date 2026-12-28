// comms-dispatch - delivers the messages queued by migration 0078 (comms_outbox):
//   * pay_reminder  client payment reminders (automatic + "Send reminder now")  e-mail / WhatsApp
//   * follow_up     polite client follow-ups after the booklet / quote was opened e-mail / WhatsApp
//   * trial reminders (0120) the studio's own 8-day free-trial reminders (day 5 / 7 / 8), e-mail only,
//                   claimed from trial_reminders via trial_reminder_email_claim (re-checked there)
//   * post-trial (0184) the deletion warnings 30 / 7 / 1 day before the trial data is deleted + the Day 7 follow-up,
//                   claimed via trial_retention_email_claim (re-checked there; warnings only while the owner switch
//                   helm_trial_retention.delete_enabled is on)
//   * trial files (R282, 0463) NOT a message: removes the uploaded Storage files of free-trial studios whose data the deletion has
//                   ALREADY deleted - only the names trial_retention_files_due lists (switch on, 'deleted', already_deleted,
//                   studio-upload buckets, first folder = studio id), each re-checked in trial-files.mjs; recorded with
//                   trial_retention_files_mark (counts only). Switching deletion off stops it.
//   * chat files (R284, 0465) NOT a message: removes team-chat photos / voice notes (bucket chat-media ONLY) of studios whose
//                   admin turned on "Automatically delete chat files older than 30 days / 90 days / 1 year" (Off by default,
//                   7-day grace) - only the names chat_file_retention_due lists, each re-checked in chat-files.mjs and recorded
//                   before (planned) and after (removed / failed) with chat_file_retention_record. Helm emergency stop:
//                   helm_env_settings chat_file_cleanup_stop = true. Counts only in the log.
//   * follow-ups (R124, 0333) the studio owner's Day 0 / 2 / 14 e-mails after the trial ended (Day 7 comes through the
//                   0184 claim), designed HTML + plain text, Helm unsubscribe applies, claimed via
//                   trial_followup_email_claim (re-checked there; works with deletion switched off)
//   * wa_forward    WhatsApp copies of a member's bell notifications (+ studio announcements),
//                   each with a short deep link that opens the exact page in Helm.
//   * invite_site   (0195) "Send to client" on the Invitation Studio: the published invitation
//                   website link, e-mail / WhatsApp (invite-site.mjs; host = APP_URL, path from the row)
//   * delivery reminders (0241) the vendor / staff member responsible for a delivery or arrival, at the reminder
//                   times set on the assignment (e.g. 60 / 30 / 0 min before), e-mail only, each with a fresh
//                   one-click status link APP_URL/delivery?t=<token>; claimed via delivery_reminder_claim (re-checked
//                   there: answered / cancelled / switched off / ended trial -> skipped). Free trial: the database
//                   applies the 0212 caps when it queues them.
//   * vendor requests (0256) a vendor asked to take part in an event (+ reminders 24 h / 48 h later while unanswered),
//                   e-mail only, each with a fresh link APP_URL/vendor-request?t=<token> (accept / decline / invoice);
//                   claimed via vendor_request_claim(limit, 'email') (re-checked there; trials / samples never queue)
//   * vendor bill reminders (R190, 0373) the studio's "who pays vendors" people: 3 days before a bill is due, on the day,
//                   every 3 days while overdue (studio settings); optional (OFF by default) one note to the vendor; claimed
//                   via vendor_bill_reminder_claim (re-checked there; free trials / samples never queue an e-mail)
//   * run-sheet reminders (0269) the owner of a run-sheet line (team member / staff / vendor with an e-mail), at the
//                   line's reminder times (studio default 15 / 0 min before), e-mail only (WhatsApp goes through the 0132
//                   lane above); claimed via runsheet_reminder_claim (re-checked there; trials / samples never queue)
//   * staff e-mails (R170, 0361) tasks given to a staff member (one e-mail per person per event, tasks given within a
//                   minute merged), the "Send by email" buttons, and every task reminder / late reminder / office alert that
//                   the 0338 timer queues for WhatsApp; staff-email.mjs; claimed via staff_email_claim (re-checked there:
//                   task still open, same person, studio not on a trial, event live); e-mail only
//   * day-before reminders (R280, 0460) "your event is tomorrow" to the confirmed vendors and the crew of an event, the studio's
//                   hour the day before (OFF by default); e-mail + WhatsApp (studio number, helm_event_reminder); eve-reminder.mjs;
//                   claimed via eve_reminder_claim(limit, channel) (re-checked there; trials / samples / closed events never queue)
//   * day-off e-mails (R187, 0370) a staff member asked for a day off (to the owner / admins / managers / Staff editors) and
//                   the office's answer (to the staff member); cantwork-email.mjs; claimed via cantwork_email_claim
//   * staff updates (R172, 0363) "your tasks changed" notices: office edits to a person's task (time, name, instructions,
//                   area, status, cancelled, given to someone else) or to the event (date, time, venue, cancelled) collect
//                   into one notice per person per event (5 quiet minutes, max 15); staff-email.mjs staffUpdateMessage;
//                   claimed via staff_update_claim (re-checked there); links to the person's permanent link; e-mail only
//                   R253 (0436): a notice with start_now facts goes out as "You can start now: Flowers (Rao wedding)" / "Please hold: ..."
//   * enquiry replies (0269) the instant thank-you to someone who used a studio's public enquiry form (/<studio>/enquiry),
//                   the studio's own words; claimed via enquiry_reply_claim (re-checked there; trials never queue)
//   * Helm notices (0244) a studio's plan request -> sales@helm.events, and "Ask my admin to upgrade" -> the
//                   studio's admins, claimed from helm_notice_outbox (helm-notices.mjs; transactional footer)
//   * booklet_link  (0200) "Send to client" in the Share booklet dialog: the live client booklet
//                   link (booklet-link.mjs; host = APP_URL, path added by the claim - no token in the row)
//   * quote_expiry  (0262) "your quote is valid until dd/mm/yyyy" reminder before the date (quote-expiry.mjs; the
//                   approval link path is added by the claim - no token in the row; re-checked there)
//   * welcome e-mails (0057 + R119 0327) "Welcome to Helm" for a new studio owner (the free-trial version for a trial
//                   studio) and "You've joined <studio>" for a new teammate, designed HTML through the shared mailer
//                   (welcome-mailer/send.ts). R154g: HELM_WELCOME_EMAILS_ENABLED "true" or unset -> lane on, any
//                   other value -> lane off (welcomeLaneOn). Nothing is claimed until the DATABASE switch is on
//                   (helm_welcome_mail_settings.enabled, default off; APPLY-0327-WELCOME-ON.sql); the 0327 claim hands
//                   out only rows queued in the last 48 hours, re-checked (studio / member / ended trial / duplicate).
// FREE TRIAL (0212): the database queues and hands out a free-trial studio's row ONLY for the invitation /
//   booklet link by e-mail of an ACTIVE trial, under caps (30 a day per studio, 5 a day per address); such a
//   row carries payload.trial_email = true. Checked once more here: a trial-marked row that is not exactly that
//   (any WhatsApp row, any other purpose) is marked skipped and never sent (trial-row.mjs).
// AUTO-ON: runs whenever it is called with the shared secret; each channel switches itself on
// when its secrets exist (e-mail: SMTP_HOST + SMTP_USER + SMTP_PASS, or RESEND_API_KEY;
// WhatsApp, R129 / 0337: the row's studio has connected its OWN WhatsApp number on the Integrations page).
// E-MAIL TRANSPORT (release 1018): SMTP first - the same shared mailer (_shared/mailer.ts + smtp.ts)
// as client-mailer / invite-mailer / welcome-mailer, e.g. Gmail smtp.gmail.com:465 + an App Password.
// Resend only when SMTP is NOT set and RESEND_API_KEY + RESEND_FROM are. Neither -> e-mail lanes are not claimed /
// e-mail rows are released for retry (R154g), never "skipped".
// Both transports get the identical body + compliance footer + List-Unsubscribe headers (0165).
// Kill switch: HELM_COMMS_ENABLED="false" -> every request is a no-op 200 and nothing is
// claimed (rows stay queued). Invoked ONLY by a cron / service caller presenting a
// shared secret. The database decides WHAT is due (comms_tick, pg_cron) and re-checks every row
// at claim time (paid / approved / member opt-in withdrawn -> skipped). WhatsApp STOP replies
// (whatsapp_opt_outs, recorded by wa-webhook) are skipped by the claim since 0155, and checked
// once more right before each WhatsApp send (wa_recipient_opted_out; a failed check -> retry later).
//
// Secrets / env:
//   HELM_COMMS_ENABLED="false"        kill switch (unset / anything else -> on)
//   HELM_COMMS_SECRET                 shared secret in the `x-helm-cron-secret` header; unset -> 401
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (injected)
//   SMTP_HOST, SMTP_USER, SMTP_PASS, SMTP_PORT (default 465), SMTP_FROM (default SMTP_USER)
//                                     preferred e-mail transport (shared mailer). Display name:
//                                     EMAIL_BRAND_MODE "helm" (default) -> "Helm Events"; "studio" ->
//                                     the studio's sender name (0150) or "<Studio> via Helm Events".
//   RESEND_API_KEY, RESEND_FROM       fallback transport, used only when SMTP is not set; same display-name rule
//                                     (EMAIL_BRAND_MODE) as SMTP - R154g. No fallback sender: RESEND_FROM must be set.
//   Neither set -> R154g: e-mail-only lanes are not claimed (rows wait untouched); e-mail rows of comms_outbox are
//                                     released for retry. Nothing is marked "skipped" for a missing provider. Reply-To = the studio's reply-to (0150), else (R107) the
//                                     studio's business e-mail, else the studio owner's e-mail - never Helm's
//                                     own sending address (a client reply there is lost); both transports.
//   WHATSAPP_API_VERSION (default GRAPH_API_VERSION in _shared/wa-studio.mjs, v27.0). R129 (0337): WhatsApp rows go out from the row's STUDIO's own connected
//                                     number with the templates Helm creates in the studio's account (helm_task_assigned,
//                                     helm_event_reminder, helm_notice; ONE body parameter {{1}} = the text, language en).
//                                     A studio without a connected number -> skipped. Helm's own number is never used.
//   APP_URL                           site origin for deep links (default https://www.helm.events)
//   COMMS_BATCH                       rows per run, 1..100 (default 25)
//   COMMS_FULL_SWEEP_MIN              R296 (0473): minutes between two runs that open EVERY queue, 1..60 (default 10). In
//                                     between, a run opens only the queues the database says have a message waiting
//                                     (comms_dispatch_due - one call instead of one claim per queue). 1 = every run opens
//                                     every queue (the behaviour before R296, and the call is not made). The uploaded-file
//                                     clean-ups (trial files, chat files) run with the full sweep.
//
// Idempotent: the database hands each row out once (claim + mark, UNIQUE dedupe key) and the
// row id is sent as the e-mail provider idempotency key. Logs carry only counts and status
// codes - never an address, a phone number, a name or message text. Outbound HTTP goes only
// to FIXED provider endpoints (shared mailer, wa-sender); no URL is ever taken from the database (deep links are built
// from ids by the same rule as the in-app bell and joined to APP_URL).
// R142: every provider call has a 10 s deadline (_shared/http.ts; SMTP connect too) - a timeout is a failed send, so the
// row goes back to "retry" exactly like a provider refusal. A run with failed rows (or a crash) sends ONE Sentry event
// (function name + tag only, only with SENTRY_DSN). Logs are JSON lines with the request id (_shared/log.ts).
// R236 (0402): (1) a "sent" mark that fails is retried; if it still fails the row is noted in ops_send_ledger and the next run
// marks it sent WITHOUT sending it again (no double send after the 10-minute lease). (2) Every run writes one heartbeat row
// (ops_heartbeat_beat: ok / no_provider / error + counts; "dormant" when switched off, only for the real cron caller) for
// HQ System health. (3) WhatsApp: a studio whose token Meta refused (account "error") -> its rows wait ("held" = retry with the
// growing wait, not a failure) until the studio reconnects or the row's age rule ends it, instead of being skipped for good.
import { createClient } from "npm:@supabase/supabase-js@2.119.0";
import { errTag, sentryOnce } from "../_shared/cors.ts";
import { isDocument } from "../_shared/email-from-text.mjs";
import { BodyTooLarge, clientIp, durableLimits, rateLimitAll, readBodyCapped } from "../_shared/limits.ts";
import { absoluteLink } from "./deeplink.js";
import { FOLLOWUP_KINDS, FOLLOWUP_REASON, FOLLOWUP_REPLY_TO, placeFooter, trialReminderEmail, trialRetentionEmail, RETENTION_NOTICE_KINDS, RETENTION_TX_REASON } from "./trial-reminders.mjs";
import { inviteSiteMessage } from "./invite-site.mjs";
import { trialRowAllowed } from "./trial-row.mjs";   // 0212: free trial = link e-mails only
import { removeTrialFiles } from "./trial-files.mjs";   // R282 (0463): files of already-deleted free trials
import { removeChatFiles } from "./chat-files.mjs";   // R284 (0465): chat files of studios that opted in
import { bookletMessage } from "./booklet-link.mjs";
import { quoteExpiryMessage } from "./quote-expiry.mjs";
import { payPageUrl, withPayLink } from "./pay-link.mjs";   // R269: the client's payment page in a payment reminder
import { deliveryMessage } from "./delivery-reminder.mjs";   // 0241: delivery / arrival reminders
import { vendorRequestMessage, vendorRequestHtml, vendorFlowMessage, vendorFlowHtml, VENDOR_TX_REASON } from "./vendor-request.mjs";   // 0256: vendor requests + reminders; R259 (0447): product list, change / confirmed / invoice e-mails
import { vendorBillMessage, vendorBillHtml, VENDOR_BILL_TX_REASON, VENDOR_BILL_VENDOR_TX_REASON } from "./vendor-bill-reminder.mjs";   // R190 (0373): vendor bill due reminders
import { helmNoticeEmail, noticeQuotes, NOTICE_TX_REASON } from "./helm-notices.mjs";   // 0244: sales requests + "ask my admin"
import { runsheetReminderMessage, enquiryReplyMessage, RUNSHEET_TX_REASON, ENQUIRY_TX_REASON } from "./r24-automation.mjs";   // 0269: run-sheet reminders + enquiry replies
import { staffEmailMessage, staffUpdateMessage, staffEmailHtml, staffUpdateHtml, STAFF_TX_REASON, OFFICE_TX_REASON, ESCALATION_TX_REASON } from "./staff-email.mjs";   // R170 (0361): tasks + task reminders e-mailed to staff
import { cantworkMessage, cantworkHtml, CANTWORK_OFFICE_REASON, CANTWORK_STAFF_REASON } from "./cantwork-email.mjs";   // R187 (0370): day-off requests + decisions
import { eveEmail, eveWhatsApp, EVE_VENDOR_TX_REASON, EVE_CREW_TX_REASON } from "./eve-reminder.mjs";   // R280 (0460): event tomorrow to vendors + crew
import { replyToOf } from "../integrations-test/logic.mjs";
import { listUnsubHeaders, mktFooter, postalAddress, TX_REASONS, txFooter, unsubLinks } from "../_shared/email-compliance.mjs";
import { brandMode, mailConfig, sendMail, type SmtpSend } from "../_shared/mailer.ts";
import { LANE_TABLES, rowReplyTo } from "../_shared/reply-to.mjs";   // R107: Reply-To fallback (business e-mail -> owner)
import { studioMailer, type OwnSender } from "../_shared/studio-mail.ts";   // R304 (0477): client + vendor e-mails from the studio's own Gmail
import { runWelcomeBatch } from "../welcome-mailer/send.ts";   // R119 (0327): welcome e-mails (database switch, 48 h)
import { orgOfRow, reconnectCache, senderCache, waPost, type WaSender } from "../_shared/wa-sender.ts";   // R129 (0337): the studio's own number
import { fieldContent, noticeContent } from "../_shared/wa-studio.mjs";
import { logger } from "../_shared/log.ts";
import { anyLane, duePlan, laneOn, sweepMinutes } from "./due-plan.mjs";   // R296 (0473): open only the queues that have something waiting
import { noteSkip, optOutAnswer, outboxOptOutAnswer, outboxReminderAnswer } from "../_shared/optional-mail.ts";   // R284 (0464): optional e-mail = topic opt-out + address-free links
const L = logger("comms-dispatch");

const enc = new TextEncoder();
const EMAIL = /^[^\s@<>"',;:\\]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}$/;
const PHONE = /^[0-9]{8,15}$/;
const UUIDISH = /^[0-9a-f-]{36}$/i;

export async function secretMatches(given: string, expected: string): Promise<boolean> {
  if (!expected || !given) return false;
  const [a, b] = await Promise.all([crypto.subtle.digest("SHA-256", enc.encode(given)), crypto.subtle.digest("SHA-256", enc.encode(expected))]);
  const x = new Uint8Array(a), y = new Uint8Array(b);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

// "held" (R236, MSG-01): the studio's WhatsApp token stopped working - the row waits (retry with the growing wait) until
// the studio reconnects or the row's own age rule ends it, instead of being skipped for good
type Res = "sent" | "skipped" | "failed" | "no_provider" | "held";
// what a lane's *_mark gets for a result: failed / no provider / held -> retry later
export function markStatus(res: Res): string { return res === "failed" || res === "no_provider" || res === "held" ? "retry" : res; }

function appOrigin(): string {
  const v = (Deno.env.get("APP_URL") || "https://www.helm.events").trim();
  return /^https:\/\/[A-Za-z0-9.-]{1,190}(:[0-9]{1,5})?\/?$/.test(v) ? v.replace(/\/+$/, "") : "https://www.helm.events";
}

// 0150: the studio's own sender name / reply-to (Integrations page), when set
export type Identity = { from_name?: string | null; reply_to?: string | null };
// Compliance (docs/ops/EMAIL-COMPLIANCE.md): every e-mail carries a footer; non-transactional
// mail (follow-ups, trial nudges) also carries a visible Unsubscribe link + RFC 8058 headers.
export type Extra = { footer: { text: string; html: string }; headers?: Record<string, string> };
// which e-mail transport this run uses: SMTP when its three secrets are set (and a valid sender), else Resend when
// RESEND_API_KEY + RESEND_FROM are set, else none (rows skipped). R154g: the shared mailer's own rule (mailConfig).
export function emailTransport(e: (k: string) => string | undefined = (k) => Deno.env.get(k)): "smtp" | "resend" | null {
  return mailConfig(e, "smtp").provider;
}
// Every e-mail goes through the shared mailer (SMTP first, else Resend - R154g: the Resend lane used to build its own
// request, ignored EMAIL_BRAND_MODE and fell back to "onboarding@resend.dev"; now both transports are identical).
// `extra.footer` is the footer (transactional or marketing with Unsubscribe); `extra.headers` the RFC 8058
// List-Unsubscribe headers - passed through as is. Display name (EMAIL_BRAND_MODE, both transports): "helm" (default)
// -> "Helm Events"; "studio" -> the studio's sender name (0150) or "<Studio> via Helm Events". Helm's own mails (trial /
// retention, studio "Helm") always go out as "Helm Events". opts.idempotencyKey -> Resend Idempotency-Key ("comms-<id>").
export async function sendEmailSmtp(to: string, subject: string, text: string, studio: string, ident: Identity, extra: Extra,
  opts: { env?: (k: string) => string | undefined; smtp?: SmtpSend; html?: string; idempotencyKey?: string; quotes?: string[]; own?: OwnSender | null } = {}): Promise<Res> {
  const e = opts.env || ((k: string) => Deno.env.get(k));
  const own = studio === "Helm";
  const fromName = !own && brandMode(e) === "studio" ? (String(ident.from_name ?? "").trim() || null) : null;
  const r = await sendMail({ to, subject: subject.slice(0, 150), text, html: opts.html && isDocument(opts.html) ? opts.html : undefined, quotes: opts.quotes,   // R301: no html -> the mailer makes the Helm card
    studio: own ? null : studio, fromName, replyTo: replyToOf(ident.reply_to) || null, footer: extra.footer,
    ...(extra.headers && Object.keys(extra.headers).length ? { headers: extra.headers } : {}) },
    { env: e, prefer: "smtp", own: opts.own, ...(opts.smtp ? { smtp: opts.smtp } : {}), ...(opts.idempotencyKey ? { idempotencyKey: opts.idempotencyKey } : {}) });
  if (r.status === "sent") return "sent";
  if (r.status === "not_configured") return "skipped";
  L.error("email failed", r.provider || "unknown");
  return "failed";
}
// html (R124): a designed message with its footer already placed (placeFooter); default = the Helm card made from the text (R301)
async function sendEmail(id: string, to: string, subject: string, text: string, studio: string, ident: Identity = {}, extra?: Extra, html?: string, quotes?: string[], own?: OwnSender | null): Promise<Res> {
  if (!EMAIL.test(to) || !text || !extra) return "skipped";
  return await sendEmailSmtp(to, subject, text, studio, ident, extra, { html, quotes, own, idempotencyKey: "comms-" + id });
}

// purposes that are NOT transactional (need consent + unsubscribe); pay_reminder is transactional
export const NON_TRANSACTIONAL = new Set(["follow_up"]);
// R284 (0464): Helm notice kinds that are optional (topic "activity"): the inbox digest the person chose in Inbox -> E-mail
export const OPTIONAL_NOTICE_KINDS = new Set(["inbox_digest"]);
// R311 (0491): a studio's client reminders carry "Stop these e-mails" (topic "reminders", that studio only)
export const REMINDER_PURPOSES = new Set(["pay_reminder", "quote_expiry"]);
// reminder answer -> { extra } (link + one-click headers), { skip } (the client stopped this studio's reminders) or
// { keep } (no answer: a database without 0491 -> the service footer as before, never blocks a payment reminder)
export function reminderExtra(u: any, studio: string, app: string, purpose = "pay_reminder", e: (k: string) => string | undefined = env): { extra?: Extra; skip?: true; keep?: true } {
  if (!u || u.ok !== true) return { keep: true };
  if (u.opted_out === true) return { skip: true };
  const links = unsubLinks(String(u.token ?? ""), { app, functionsUrl: String(e("SUPABASE_URL") || "").replace(/\/+$/, "") + "/functions/v1" });
  if (!links) return { keep: true };
  return { extra: { footer: mktFooter(links.page, { app, address: postalAddress(e), sender: studio || "your event planner",
             reason: purpose === "quote_expiry" ? TX_REASONS.client_link : TX_REASONS.pay_reminder, linkText: "Stop these e-mails" }), headers: listUnsubHeaders(links.oneClick, e("UNSUB_MAILTO")) } };
}
const env = (k: string) => Deno.env.get(k);
// footer + headers for a non-transactional e-mail, or null (= do not send: opted out, or no token
// because 0165 is not applied yet - fail closed, never send marketing mail without an unsubscribe)
export function marketingExtra(u: any, sender: string, reason: string, app: string, e: (k: string) => string | undefined = env): Extra | null {
  if (!u || u.ok !== true || u.opted_out === true) return null;
  const links = unsubLinks(String(u.token ?? ""), { app, functionsUrl: String(e("SUPABASE_URL") || "").replace(/\/+$/, "") + "/functions/v1" });
  if (!links) return null;
  return { footer: mktFooter(links.page, { app, address: postalAddress(e), sender, reason }),
           headers: listUnsubHeaders(links.oneClick, e("UNSUB_MAILTO")) };
}

// R154g: the welcome lane follows welcome-mailer's switch HELM_WELCOME_EMAILS_ENABLED without silently turning a live
// feature off: exactly "true" -> on; UNSET (or blank) -> on, decided by the DATABASE switch alone
// (helm_welcome_mail_settings.enabled, 0327 - that is how production runs today); any other value ("false", "off",
// "0", "TRUE" ...) -> off, nothing claimed. In every "on" case the 0327 claim still answers only while the database
// switch is on (runWelcomeBatch -> welcome_email_switch), so the database stays the final word.
export function welcomeLaneOn(v: string | undefined): boolean {
  const s = String(v ?? "").trim();
  return s === "" || s === "true";
}

// kill switch only: anything but an explicit "false" keeps the dispatcher on
export function commsOn(v: string | undefined): boolean {
  return String(v ?? "").trim().toLowerCase() !== "false";
}

// R236 (0402, JOB-03): never send a message twice because its "mark as sent" failed. A "sent" mark is retried (every
// *_mark only changes a row that is not marked yet, so a repeat is harmless); other marks are tried once as before. If the
// mark still fails, the row is noted in ops_send_ledger (lane + row id + provider id, never an address or text) and the
// next run - when the 10-minute lease hands the row out again - marks it sent WITHOUT sending it again.
// COMMS_MARK_RETRY_MS (tests): the waits before each try, e.g. "0,0,0". A database without 0402: no ledger, as before.
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
export function markWaits(v: string | undefined): number[] {
  const s = String(v ?? "").trim();
  return /^[0-9]{1,4}(,[0-9]{1,4}){0,4}$/.test(s) ? s.split(",").map(Number) : [0, 400, 1500];
}
// deno-lint-ignore no-explicit-any
export async function markWithRetry(call: () => PromiseLike<{ error: any }>, sent: boolean, waits: number[]): Promise<any> {
  // deno-lint-ignore no-explicit-any
  let err: any = null;
  for (const w of sent ? waits : [0]) {
    if (w) await sleep(w);
    try { const { error } = await call(); if (!error) return null; err = error; } catch (e) { err = e; }
  }
  return err;
}
// the rows already sent at the provider whose mark failed earlier, as "lane:id" (empty on any problem)
// deno-lint-ignore no-explicit-any
export async function ledgerOpen(admin: any): Promise<Set<string>> {
  try {
    const { data, error } = await admin.rpc("ops_send_ledger_open");
    if (error || !Array.isArray(data)) return new Set();
    return new Set(data.filter((x: any) => x && /^[a-z_]{1,20}$/.test(String(x.lane ?? "")) && UUIDISH.test(String(x.id ?? "")))
      .map((x: any) => String(x.lane) + ":" + String(x.id)));
  } catch (_) { return new Set(); }
}
// deno-lint-ignore no-explicit-any
export async function ledgerNote(admin: any, lane: string, id: string, ref: string | null, waits: number[]): Promise<boolean> {
  for (const w of waits) {
    if (w) await sleep(w);
    try { const { error } = await admin.rpc("ops_send_ledger_note", { p_lane: lane, p_id: id, p_ref: ref }); if (!error) return true; } catch (_) { /* next try */ }
  }
  return false;
}
// R236 (0402, JOB-01): one heartbeat row per run (ok / dormant / no_provider / error + counts) for HQ System health
// deno-lint-ignore no-explicit-any
export async function beat(admin: any, status: "ok" | "dormant" | "no_provider" | "error", counts: Record<string, number> = {}): Promise<void> {
  try { await admin.rpc("ops_heartbeat_beat", { p_name: "comms-dispatch", p_status: status, p_detail: counts }); } catch (_) { /* never blocks a run */ }
}

export type WaKind = "task_assigned" | "event_reminder" | "general";
const TPL_ENV: Record<WaKind, string> = {
  task_assigned: "WHATSAPP_TPL_TASK_ASSIGNED", event_reminder: "WHATSAPP_TPL_EVENT_REMINDER", general: "COMMS_WHATSAPP_TEMPLATE",
};
const TPL_NAME = /^[a-z0-9_]{1,64}$/;
// the approved template for this kind (falls back to the general one), or "" for none
export function templateFor(kind: WaKind, env: (k: string) => string | undefined): string {
  const own = String(env(TPL_ENV[kind]) || "").trim();
  if (TPL_NAME.test(own)) return own;
  const gen = String(env(TPL_ENV.general) || "").trim();
  return TPL_NAME.test(gen) ? gen : "";
}
// Meta's template text parameter may not contain newlines / tabs / 4+ spaces in a row
export function tplParam(text: string): string {
  return String(text || "").replace(/[\r\n\t]+/g, " ").replace(/ {4,}/g, "   ").trim().slice(0, 1000);
}
export function waContent(kind: WaKind, text: string, env: (k: string) => string | undefined): Record<string, unknown> | null {
  const tpl = templateFor(kind, env);
  if (tpl) {
    const lang = /^[a-z]{2}(_[A-Z]{2})?$/.test(String(env("WHATSAPP_TPL_LANG") || "")) ? String(env("WHATSAPP_TPL_LANG")) : "en";
    return { type: "template", template: { name: tpl, language: { code: lang }, components: [{ type: "body", parameters: [{ type: "text", text: tplParam(text) }] }] } };
  }
  if (env("WHATSAPP_ALLOW_TEXT") === "1") return { type: "text", text: { preview_url: false, body: text.slice(0, 1000) } };
  return null;
}

// R129 (0337): from the row's STUDIO's own connected number (Helm's helm_notice / helm_task_assigned / helm_event_reminder
// templates in the studio's account). No connected number -> "skipped" (as before when WhatsApp was not configured).
// A refused token marks the studio's account "error" (waPost); other refusals are retried ("failed" -> retry).
// deno-lint-ignore no-explicit-any
let waAdmin: any = null;
async function sendWhatsApp(to: string, text: string, kind: WaKind = "general", sender: WaSender | null = null): Promise<Res> {
  if (!sender || !PHONE.test(to) || !text) return "skipped";
  const content = noticeContent(kind, text);
  if (!content) return "skipped";
  const r = await waPost(waAdmin, sender, { to, ...content });
  if (r.ok) return "sent";
  // R236 (MSG-01): a refused token / permission marks the studio's account "error" (waPost) - the row waits for the reconnect
  return r.kind === "recipient" ? "skipped" : r.kind === "token" || r.kind === "permission" ? "held" : "failed";
}

// 0155: last STOP check right before a WhatsApp send. "skipped" = the number replied STOP,
// "failed" = could not check (the row is retried later), null = OK to send.
// deno-lint-ignore no-explicit-any
async function waStopped(admin: any, to: string, org: string | null = null): Promise<Res | null> {
  try {
    // R305 (0485): a STOP to one studio stops that studio only (or Helm-wide), the rule the queue already follows. No studio,
    // or a database without 0485 -> the older, stricter check (any studio's STOP).
    let r = org ? await admin.rpc("wa_recipient_opted_out_for", { p_phone: to, p_org: org }) : null;
    if (!r || (r.error && /PGRST202|42883/.test(String(r.error.code || ""))) || (!r.error && typeof r.data !== "boolean")) r = await admin.rpc("wa_recipient_opted_out", { p_phone: to });
    const { data, error } = r;
    if (error) { L.error("stop check failed", errTag(error)); return "failed"; }
    return data === true ? "skipped" : null;
  } catch (e) { L.error("stop check error", errTag(e)); return "failed"; }
}

// R130 (0338): an assign row's studio + template + fields (service role reads; null when the row / columns are missing)
// deno-lint-ignore no-explicit-any
async function assignMeta(admin: any, id: string): Promise<{ org_id: string; template: string | null; params: unknown } | null> {
  try {
    const { data, error } = await admin.from("assign_notify_outbox").select("org_id, template, params").eq("id", id).maybeSingle();
    return error || !data ? null : { org_id: String(data.org_id || ""), template: data.template || null, params: data.params };
  } catch (_) { return null; }
}
// deno-lint-ignore no-explicit-any
async function assignWa(admin: any, id: string, wamid: string | null, status: "sent" | "failed" | "not_set_up"): Promise<void> {
  try { const { error } = await admin.rpc("assign_notify_wamid", { p_id: id, p_wamid: wamid, p_status: status }); if (error && !/PGRST202|42883/.test(String(error.code || ""))) L.error("wamid not saved", errTag(error)); }
  catch (e) { L.error("wamid error", errTag(e)); }
}

// 0132: assignment text from the database + the person's own task link (path is validated
// against the one shape the database writes; the host is always APP_URL, never the database)
const ASSIGN_LINK = /^work\.html\?token=[0-9a-f-]{36}$/;
export function assignMessage(text: string, linkPath: string, origin: string): string {
  const t = String(text || "").slice(0, 880).trim();
  if (!t) return "";
  return ASSIGN_LINK.test(linkPath) ? t + " " + origin + "/" + linkPath : t;
}

// the message for one claimed row (text from the database + the deep link for forwards)
export function messageFor(purpose: string, payload: Record<string, unknown>, origin: string): { subject: string; text: string } {
  if (purpose === "invite_site") return inviteSiteMessage(payload, origin);   // 0195: no link / bad row -> "" -> skipped
  if (purpose === "booklet_link") return bookletMessage(payload, origin);     // 0200: same rule
  if (purpose === "quote_expiry") return quoteExpiryMessage(payload, origin); // 0262: same rule
  const text = String(payload?.text ?? "").slice(0, 900);
  if (purpose === "wa_forward") {
    const link = absoluteLink(origin, payload);
    return { subject: "", text: link ? text + "\n" + link : text };
  }
  return { subject: String(payload?.subject ?? "A message from your planner"), text };
}

// R269: the client page of the reminder's event (service role; the token never leaves the server except in the client's own message)
async function payPageLink(admin: any, id: string, origin: string): Promise<string> {
  try {
    const { data: o } = await admin.from("comms_outbox").select("quote_id").eq("id", id).maybeSingle();
    if (!o || !o.quote_id) return "";
    const { data: q } = await admin.from("quotes").select("approval_token,approval_token_expires_at,approval_token_revoked_at,status").eq("id", o.quote_id).maybeSingle();
    return payPageUrl(origin, q);
  } catch (_) { return ""; }
}
// R284 (0468): the invitation's CURRENT passcode for a "Send to client" row (service role; a changed passcode is the one sent; off, no
// Vault or a database without 0468 -> "" and the plain link goes out as before)
async function invitePasscode(admin: any, id: string): Promise<string> {
  try {
    const { data, error } = await admin.rpc("invite_site_send_passcode", { p_outbox: id });
    return !error && typeof data === "string" ? data : "";
  } catch (_) { return ""; }
}
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const log = logger("comms-dispatch", req);   // R142: JSON log lines with the request id
  const report = sentryOnce(req);              // R142: one Sentry event per run at most
  try {
    if (!commsOn(Deno.env.get("HELM_COMMS_ENABLED"))) {
      // R236: tell HQ System health it is switched off - only for the real cron caller (secret matches), nobody else
      try {
        if (req.method === "POST" && await secretMatches(req.headers.get("x-helm-cron-secret") || "", Deno.env.get("HELM_COMMS_SECRET") || "")) {
          await beat(createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } }), "dormant");
        }
      } catch (_) { /* the answer stays dormant */ }
      return json({ status: "dormant" });
    }
    if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
    // E2E-1226 EDGE-05: the cheap in-memory limit first (no database write), the shared secret next (constant-time),
    // and the durable (rate_hit) limit only for a caller that holds the secret
    const limits: Array<[string, number, number]> = [["comms:ip:" + clientIp(req), 30, 60_000]];
    const wait = await rateLimitAll(limits);
    if (wait) return new Response(JSON.stringify({ error: "too many requests" }), { status: 429, headers: { "Content-Type": "application/json", "Retry-After": String(wait) } });
    await readBodyCapped(req);
    const ok = await secretMatches(req.headers.get("x-helm-cron-secret") || "", Deno.env.get("HELM_COMMS_SECRET") || "");
    if (!ok) return json({ error: "unauthorized" }, 401);
    const dWait = await durableLimits(limits);
    if (dWait) return new Response(JSON.stringify({ error: "too many requests" }), { status: 429, headers: { "Content-Type": "application/json", "Retry-After": String(dWait) } });

    const batch = Math.min(100, Math.max(1, Number(Deno.env.get("COMMS_BATCH")) || 25));
    // R168: overall soft time budget (100 s, matching wa-template-worker). Checked BETWEEN messages (each lane's
    // loop) and BETWEEN lanes (before each claim): once exceeded we stop cleanly and return a normal 200 summary.
    // Rows already claimed but not yet processed are simply left unmarked - comms_outbox_claim's 10-minute lease
    // hands them out again on the next tick, so nothing is marked sent and nothing is lost. Per-lane batch sizes
    // are unchanged - this only stops starting new work when the run is close to the platform's wall-clock limit.
    const started = Date.now();
    const overBudget = () => Date.now() - started > 100_000;
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    waAdmin = admin;
    const waSenderOf = senderCache(admin);   // R129: one studio-number lookup per studio per run
    const waHeld = reconnectCache(admin);    // R236 (MSG-01): the studio's WhatsApp needs reconnecting -> rows wait
    // R236 (JOB-03): rows the provider already accepted whose mark failed before -> marked sent now, never sent again
    const waits = markWaits(Deno.env.get("COMMS_MARK_RETRY_MS"));
    // R296 (0473): ONE call names the queues with a message waiting; this run opens only those. Every COMMS_FULL_SWEEP_MIN
    // minutes (10; 1 = every run, the behaviour before R296) - and whenever the answer is missing / not understood - it opens
    // every queue as before. A queue that is not opened is not claimed: its rows stay exactly as they are.
    const plan = await duePlan(admin, sweepMinutes(Deno.env.get("COMMS_FULL_SWEEP_MIN")));
    const on = (lane: string) => laneOn(plan, lane);
    // deno-lint-ignore no-explicit-any
    const NOCLAIM = { data: [] as any[], error: null as any };
    const sentBefore = anyLane(plan) ? await ledgerOpen(admin) : new Set<string>();   // nothing waiting -> nothing to replay
    const already = (lane: string, id: string) => sentBefore.has(lane + ":" + id);
    const mark = async (lane: string, id: string, sent: boolean, rpc: string, args: Record<string, unknown>, ref: string | null = null) => {
      const err = await markWithRetry(() => admin.rpc(rpc, args), sent, waits);
      if (err && sent && !await ledgerNote(admin, lane, id, ref, waits)) log.error("ledger note failed", lane);
      return err;
    };
    const { data: rows, error } = !on("comms") ? NOCLAIM : await admin.rpc("comms_outbox_claim", { p_limit: batch });
    if (error) { log.error("claim failed", errTag(error)); report.error(error); await beat(admin, "error"); return json({ error: "internal error" }, 500); }

    const origin = appOrigin();
    const counts = { sent: 0, skipped: 0, failed: 0, invalid: 0, no_provider: 0, held: 0 };
    // R154g: no e-mail provider (or no valid sender) -> nothing e-mail is lost: the e-mail-only lanes below are NOT
    // claimed at all (rows stay queued untouched, no attempt used up), and an e-mail row of the mixed comms_outbox
    // lane (it also carries WhatsApp rows, so it is still claimed) is released for retry - never marked "skipped".
    const mailOn = !!emailTransport();
    if (!mailOn) log.warn("no e-mail provider - e-mail lanes not claimed", undefined, { why: mailConfig(env, "smtp").note ? "sender" : "unset" });
    // R107: a studio row's Reply-To - its own reply-to (0150), else business e-mail, else the owner's (one lookup per studio)
    const rtCache = new Map<string, string>();
    const withReply = async (lane: string, rowId: string, ident: Identity): Promise<Identity> =>
      ({ ...ident, reply_to: (await rowReplyTo(admin, lane, rowId, ident.reply_to, { env, cache: rtCache })) || null });
    // R304 (0477): e-mails to a studio's clients and vendors go out from the studio's own Gmail when it connected one (staff,
    // trial and Helm's own mails never do). Google's secrets not set -> no call; no studio connected -> one call per run.
    const mailbox = studioMailer(admin, { env });
    const ownOf = (lane: string, rowId: string) => mailbox.ofRow((LANE_TABLES as Record<string, string>)[lane], rowId);
    for (const r of (Array.isArray(rows) ? rows : [])) {
      if (overBudget()) break;   // R168: stop cleanly - the rest stay claimed (lease) and go out next tick
      const id = String(r?.id ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const purpose = String(r?.purpose ?? ""), channel = String(r?.channel ?? ""), to = String(r?.to ?? "");
      const payload = (r?.payload && typeof r.payload === "object") ? r.payload : {};
      let msg: { subject: string; text: string; html?: string } = messageFor(purpose, payload, origin);
      if (purpose === "pay_reminder" && !sentBefore.has("comms:" + id)) msg = withPayLink(msg, await payPageLink(admin, id, origin));   // R269
      if (purpose === "invite_site" && msg.text) { const pc = await invitePasscode(admin, id); if (pc) msg = inviteSiteMessage(payload, origin, pc); }   // R284 (0468)
      let res: Res = "skipped";
      if (already("comms", id)) res = "sent";   // R236: went out before, only the mark was missing
      else if (!trialRowAllowed(purpose, channel, payload)) res = "skipped";   // 0212: free trial = link e-mails only
      else if (channel === "email" && purpose !== "wa_forward" && !mailOn) res = "no_provider";   // R154g: retry later
      else if (channel === "email" && purpose !== "wa_forward") {
        // 0150: sender name / reply-to of the row's studio (a database without 0150 -> defaults)
        let ident: Identity = {};
        try { const { data } = await admin.rpc("comms_outbox_email_identity", { p_id: id }); if (data && typeof data === "object") ident = data as Identity; } catch (_) { /* defaults */ }
        ident = await withReply("outbox", id, ident);
        let extra: Extra | null = { footer: txFooter(purpose === "invite_site" || purpose === "booklet_link" ? "client_link" : "pay_reminder", { app: origin, address: postalAddress(env) }) };
        if (purpose === "quote_expiry") extra = { footer: txFooter("client_link", { app: origin, address: postalAddress(env) }) };   // 0262: a client-link reminder
        if (REMINDER_PURPOSES.has(purpose)) {
          const rx = reminderExtra(await outboxReminderAnswer(admin, id), String(payload.studio ?? ""), origin, purpose);
          if (rx.extra) extra = rx.extra;
          else if (rx.skip) { extra = null; await noteSkip(admin, "comms", id, null, "reminders", "opted_out"); }
        }
        if (NON_TRANSACTIONAL.has(purpose)) {
          // R284 (0464): this studio's follow-up topic (or everything from it); a database without 0464 -> the 0165 call
          const u: any = await outboxOptOutAnswer(admin, id);
          extra = marketingExtra(u, String(payload.studio ?? "") || "your event planner", "you asked " + (String(payload.studio ?? "") || "this planner") + " about an event", origin);
          if (!extra) await noteSkip(admin, "comms", id, null, "follow_up", u && u.ok === true && u.opted_out === true ? "opted_out" : "no_link");
        }
        res = extra ? await sendEmail(id, to, msg.subject, msg.text, String(payload.studio ?? ""), ident, extra, msg.html, undefined, await ownOf("outbox", id)) : "skipped";
      }
      else if (channel === "whatsapp") {
        const org = await orgOfRow(admin, "comms_outbox", id), snd = await waSenderOf(org);
        res = !snd && await waHeld(org) ? "held"   // R236 (MSG-01): token broken -> wait for the reconnect
          : (await waStopped(admin, to, org)) ?? await sendWhatsApp(to, msg.text, purpose === "wa_forward" && String(payload.type ?? "") === "event_reminder" ? "event_reminder" : "general", snd);
      }
      const mErr = await mark("comms", id, res === "sent", "comms_outbox_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0184: retention settings once per run, so the day 5 / 7 / 8 copy can say how long data is kept
    // (a database without 0184, or the switch off -> null / off -> the original "nothing is deleted" copy)
    let retention: { delete_enabled?: boolean; retention_days?: number } | null = null;
    if (on("trial_reminder")) try { const { data, error } = await admin.rpc("trial_retention_mail_settings"); if (!error && data && typeof data === "object") retention = data; } catch (_) { retention = null; }
    // 0120: free-trial reminder e-mails (a database without 0120 just has nothing to claim)
    const { data: trows, error: tErr } = on("trial_reminder") && mailOn && !overBudget() ? await admin.rpc("trial_reminder_email_claim", { p_limit: batch }) : NOCLAIM;
    if (tErr) log.error("trial claim skipped", errTag(tErr));
    for (const r of (Array.isArray(trows) ? trows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = trialReminderEmail(String(r?.milestone ?? ""), String(r?.studio ?? ""), String(r?.ends_at ?? ""), String(r?.timezone ?? ""), origin, retention);
      // trial nudges are Helm's own optional mail: topic "trial" for this address (R284 / 0464; org null = Helm)
      const wentOut = already("trial_reminder", id);   // R236: went out before, only the mark was missing
      const u: any = msg && !wentOut ? await optOutAnswer(admin, null, to, "trial") : null;
      const extra = msg ? marketingExtra(u, "Helm", "you started a free trial of Helm", origin) : null;
      if (msg && !extra && !wentOut) await noteSkip(admin, "trial_reminder", id, null, "trial", u && u.ok === true && u.opted_out === true ? "opted_out" : "no_link");
      const res: Res = wentOut ? "sent" : msg && extra ? await sendEmail(id, to, msg.subject, msg.text, "Helm", {}, extra) : "skipped";
      const mErr = await mark("trial_reminder", id, res === "sent", "trial_reminder_email_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("trial mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0184: post-trial mails to the studio owner (a database without 0184 just has nothing to claim).
    // Deletion warnings are service notices (transactional footer); the follow-ups are nudges (Helm unsubscribe).
    const { data: rrows, error: rErr } = on("trial_retention") && mailOn && !overBudget() ? await admin.rpc("trial_retention_email_claim", { p_limit: batch }) : NOCLAIM;
    if (rErr) log.error("retention claim skipped", errTag(rErr));
    // R124 (0333): Day 0 / 2 / 14 have their own claim, so an older dispatcher can never mark them skipped; same mark.
    const { data: frows, error: fErr } = on("trial_retention") && mailOn && !overBudget() ? await admin.rpc("trial_followup_email_claim", { p_limit: batch }) : NOCLAIM;
    if (fErr) log.error("follow-up claim skipped", errTag(fErr));
    for (const r of [...(Array.isArray(rrows) ? rrows : []), ...(Array.isArray(frows) ? frows : [])]) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? ""), kind = String(r?.kind ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = trialRetentionEmail(kind, String(r?.studio ?? ""), { deleteOn: String(r?.delete_on ?? ""), expiredAt: String(r?.expired_at ?? ""),
        timeZone: String(r?.timezone ?? ""), retentionDays: Number(r?.retention_days) }, origin);
      let extra: Extra | null = null;
      const wentOut = already("trial_retention", id);   // R236: went out before, only the mark was missing
      // deletion warnings are must-send (the person's data): no unsubscribe, a "Manage e-mail preferences" link (R284)
      if (msg && RETENTION_NOTICE_KINDS.includes(kind)) extra = { footer: txFooter(RETENTION_TX_REASON, { app: origin, address: postalAddress(env), prefs: true }) };
      else if (msg && !wentOut) {
        const u: any = await optOutAnswer(admin, null, to, "trial");   // R284 (0464): the trial follow-ups are topic "trial"
        extra = marketingExtra(u, "Helm", FOLLOWUP_REASON, origin);
        if (!extra) await noteSkip(admin, "trial_retention", id, null, "trial", u && u.ok === true && u.opted_out === true ? "opted_out" : "no_link");
      }
      const follow = FOLLOWUP_KINDS.includes(kind);
      // R175: some retention kinds return text only; the `in` check narrows the union (same behaviour as before)
      const html = msg && extra && "html" in msg && msg.html ? placeFooter(msg.html, extra.footer) : undefined;
      const res: Res = wentOut ? "sent" : msg && extra ? await sendEmail(id, to, msg.subject, msg.text, "Helm", follow ? { reply_to: FOLLOWUP_REPLY_TO } : {}, extra, html) : "skipped";
      const mErr = await mark("trial_retention", id, res === "sent", "trial_retention_email_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("retention mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R282 (0463): uploaded files of free-trial studios whose data the deletion has ALREADY deleted. The database lists them
    // (only while deletion is switched on; status 'deleted' + _trial_retention_block 'already_deleted'; studio-upload buckets;
    // first folder = the studio id), trial-files.mjs re-checks every row and removes ONLY those names; the result goes back
    // with trial_retention_files_mark. Counts only in the log. Any error: logged, the files wait for the next run.
    if (plan.full && !overBudget()) {   // R296: with the full sweep (every COMMS_FULL_SWEEP_MIN minutes), not every minute
      try {
        const f = await removeTrialFiles(admin, { overBudget });
        for (const e of f.errors) { log.error("trial files step failed", errTag(e)); report.error(e); }
        if (f.refused > 0) { log.warn("trial files refused", undefined, { refused: f.refused }); report.fail("trial_files_refused"); }
        if (f.due > 0 || f.empty > 0) log.info("trial files", { due: f.due, planned: f.planned, removed: f.removed, left: f.left, failed: f.failed, refused: f.refused, studios: f.studios, marked: f.marked, empty: f.empty });
      } catch (e) { log.error("trial files step failed", errTag(e)); report.error(e); }
    }
    // R284 (0465): team-chat files of studios that opted in (Off by default). The database lists them (emergency stop off, the
    // studio's 7-day grace over, never sample / held studios, chat-media only, first folder = the studio id, one live message
    // older than the cutoff); chat-files.mjs re-checks every row, records it BEFORE the delete, removes ONLY the names the
    // database accepted, records the result AFTER. Counts only in the log. Any error: logged, the files wait for the next run.
    if (plan.full && !overBudget()) {   // R296: with the full sweep
      try {
        const c = await removeChatFiles(admin, { overBudget });
        for (const e of c.errors) { log.error("chat files step failed", errTag(e)); report.error(e); }
        if (c.refused > 0) { log.warn("chat files refused", undefined, { refused: c.refused }); report.fail("chat_files_refused"); }
        if (c.due > 0) log.info("chat files", { due: c.due, planned: c.planned, accepted: c.accepted, removed: c.removed, recorded: c.recorded, failed: c.failed, refused: c.refused, studios: c.studios });
      } catch (e) { log.error("chat files step failed", errTag(e)); report.error(e); }
    }
    // 0132: "you've been assigned ..." WhatsApp to staff (a database without 0132 has nothing to claim)
    const { data: arows, error: aErr } = !on("assign_notify") || overBudget() ? NOCLAIM : await admin.rpc("assign_notify_claim", { p_limit: batch });
    if (aErr) log.error("assign claim skipped", errTag(aErr));
    for (const r of (Array.isArray(arows) ? arows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const text = assignMessage(String(r?.text ?? ""), String(r?.link_path ?? ""), origin);
      // R130 (0338): the row's own template + fields (task assigned / open shift / run-sheet reminder); older rows or a
      // failed lookup -> the one-box notice as before. The WhatsApp id is kept so Meta's ticks show Delivered / Read.
      const meta = await assignMeta(admin, id);
      const sender = await waSenderOf(meta?.org_id ?? await orgOfRow(admin, "assign_notify_outbox", id));
      const linkPath = String(r?.link_path ?? "");
      const link = ASSIGN_LINK.test(linkPath) ? origin + "/" + linkPath : "";
      let res: Res = "skipped";
      if (already("assign", id)) res = "sent";   // R236: went out before, only the mark was missing
      else if (!text) res = "skipped";
      else if (!sender && await waHeld(meta?.org_id ?? await orgOfRow(admin, "assign_notify_outbox", id))) res = "held";   // R236 (MSG-01)
      else if (!sender) { res = "skipped"; await assignWa(admin, id, null, "not_set_up"); }
      else if (meta && meta.template && fieldContent(meta.template, meta.params, link)) {
        const stop = await waStopped(admin, to, meta.org_id);
        if (stop) res = stop;
        else {
          const w = await waPost(admin, sender, { to, ...fieldContent(meta.template, meta.params, link)! });
          // R236 (MSG-01): token / permission -> held (waits for the reconnect); recipient / template stay skipped
          res = w.ok ? "sent" : (w.kind === "token" || w.kind === "permission") ? "held" : (w.kind === "recipient" || w.kind === "template") ? "skipped" : "failed";
          if (w.ok || res === "skipped") await assignWa(admin, id, w.wamid, w.ok ? "sent" : "failed");
        }
      }
      else res = (await waStopped(admin, to, sender.orgId)) ?? await sendWhatsApp(to, text, "task_assigned", sender);
      const mErr = await mark("assign", id, res === "sent", "assign_notify_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("assign mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R130 (0338): task reminders, late reminders and office alerts (task_reminder_tick queues them every minute).
    // From the studio's own number only; not connected -> "not_set_up" (the Live Status line says so). A database
    // without 0338 just has nothing to claim.
    const { data: rmRows, error: trErr } = !on("task_wa") || overBudget() ? NOCLAIM : await admin.rpc("task_wa_claim", { p_limit: batch });
    if (trErr && !/PGRST202|42883/.test(String(trErr.code || ""))) log.error("reminder claim skipped", errTag(trErr));
    for (const r of (Array.isArray(rmRows) ? rmRows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const sender = await waSenderOf(String(r?.org_id ?? ""));
      const lp = String(r?.link_path ?? "");
      const content = fieldContent(String(r?.template ?? ""), r?.params, /^(work\.html\?token=|ops\.html\?quote=)[0-9a-f-]{36}$/.test(lp) ? origin + "/" + lp : "");
      let st = "skipped", wamid: string | null = null, reason: string | null = null;
      if (already("task_wa", id)) st = "sent";   // R236: went out before, only the mark was missing
      else if (!sender && await waHeld(String(r?.org_id ?? ""))) { st = "retry"; reason = "whatsapp_needs_reconnect"; }   // R236 (MSG-01)
      else if (!sender) { st = "not_set_up"; reason = "whatsapp_not_connected"; }
      else if (!content || !PHONE.test(to)) { st = "skipped"; reason = "bad_fields"; }
      else {
        const w = await waPost(admin, sender, { to, ...content });
        if (w.ok) { st = "sent"; wamid = w.wamid; }
        else if (w.kind === "recipient" || w.kind === "template") { st = "failed"; reason = w.kind; }   // R236: token / permission wait (retry)
        else { st = "retry"; reason = w.kind; }
      }
      const tmErr = await mark("task_wa", id, st === "sent", "task_wa_mark", { p_id: id, p_status: st, p_wamid: wamid, p_reason: reason }, wamid);
      if (tmErr) { log.error("reminder mark failed", errTag(tmErr)); report.error(tmErr); counts.failed++; continue; }
      counts[st === "sent" ? "sent" : st === "retry" && /^(whatsapp_needs_reconnect|token|permission)$/.test(String(reason)) ? "held" : st === "retry" || st === "failed" ? "failed" : "skipped"]++;
    }
    // 0241: delivery / arrival reminders (a database without 0241 just has nothing to claim). E-mail only.
    const { data: drows, error: dErr } = on("delivery_reminder") && mailOn && !overBudget() ? await admin.rpc("delivery_reminder_claim", { p_limit: batch }) : NOCLAIM;
    if (dErr) log.error("delivery claim skipped", errTag(dErr));
    for (const r of (Array.isArray(drows) ? drows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = deliveryMessage(r, origin);
      const ident: Identity = await withReply("delivery", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter("delivery", { app: origin, address: postalAddress(env) }) };
      const res: Res = already("delivery", id) ? "sent" : msg.text ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra) : "skipped";
      const mErr = await mark("delivery", id, res === "sent", "delivery_reminder_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("delivery mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0256: vendor requests + "still waiting" reminders (e-mail lane only; WhatsApp rows stay queued for a future
    // lane; a database without 0256 just has nothing to claim). The claim re-checks each row and mints a fresh link.
    const { data: vrows, error: vErr } = on("vendor_request") && mailOn && !overBudget() ? await admin.rpc("vendor_request_claim", { p_limit: batch, p_channel: "email" }) : NOCLAIM;
    if (vErr) log.error("vendor request claim skipped", errTag(vErr));
    for (const r of (Array.isArray(vrows) ? vrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = vendorRequestMessage(r, origin);
      const ident: Identity = await withReply("vendor", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(VENDOR_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const vqhtml = msg.text ? vendorRequestHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;   // R259: "" on a database without 0447
      const res: Res = already("vendor_request", id) ? "sent" : msg.text ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, vqhtml, undefined, await ownOf("vendor", id)) : "skipped";
      const mErr = await mark("vendor_request", id, res === "sent", "vendor_request_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("vendor request mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R259 (0447): "can you change your offer", "booking confirmed" and "please send your invoice" (by hand + the automatic ones). Same table and
    // mark as above, its own claim: vendor_request_claim never hands these out, so an older version of this function leaves them waiting. A
    // database without 0447 has nothing to claim. Every row is re-checked there (invoice in, cancelled, switched off, trial / sample).
    const { data: vfrows, error: vfErr } = on("vendor_request") && mailOn && !overBudget() ? await admin.rpc("vendor_flow_claim", { p_limit: batch }) : NOCLAIM;
    if (vfErr && !/PGRST202|42883/.test(String(vfErr.code || ""))) log.error("vendor flow claim skipped", errTag(vfErr));
    for (const r of (Array.isArray(vfrows) ? vfrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = vendorFlowMessage(r, origin);
      const ident: Identity = await withReply("vendor", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(VENDOR_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const vfhtml = msg.text ? vendorFlowHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;
      const res: Res = already("vendor_request", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, vfhtml, undefined, await ownOf("vendor", id)) : "skipped";
      const mErr = await mark("vendor_request", id, res === "sent", "vendor_request_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("vendor flow mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R190 (0373): vendor bill due reminders - to the studio's "who pays vendors" people (and, only when the studio turned
    // it on, to the vendor). vendor_bill_reminder_claim re-checks each row (bill still open, still a payer / still the
    // vendor's address, studio may send). A database without 0373 has nothing to claim.
    const { data: vbrows, error: vbErr } = on("vendor_bill") && mailOn && !overBudget() ? await admin.rpc("vendor_bill_reminder_claim", { p_limit: batch }) : NOCLAIM;
    if (vbErr && !/PGRST202|42883/.test(String(vbErr.code || ""))) log.error("vendor bill claim skipped", errTag(vbErr));
    for (const r of (Array.isArray(vbrows) ? vbrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = vendorBillMessage(r, origin);
      const ident: Identity = await withReply("vendorBill", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(String(r?.audience ?? "") === "vendor" ? VENDOR_BILL_VENDOR_TX_REASON : VENDOR_BILL_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const vhtml = msg.text ? vendorBillHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;
      const res: Res = already("vendor_bill", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, vhtml, undefined, String(r?.audience ?? "") === "vendor" ? await ownOf("vendorBill", id) : null) : "skipped";
      const mErr = await mark("vendor_bill", id, res === "sent", "vendor_bill_reminder_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("vendor bill mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0269: run-sheet reminders (e-mail lane; a database without 0269 just has nothing to claim)
    const { data: rsrows, error: rsErr } = on("runsheet") && mailOn && !overBudget() ? await admin.rpc("runsheet_reminder_claim", { p_limit: batch }) : NOCLAIM;
    if (rsErr) log.error("run-sheet claim skipped", errTag(rsErr));
    for (const r of (Array.isArray(rsrows) ? rsrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = runsheetReminderMessage(r, origin);
      const ident: Identity = await withReply("runsheet", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(RUNSHEET_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const res: Res = already("runsheet", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra) : "skipped";
      const mErr = await mark("runsheet", id, res === "sent", "runsheet_reminder_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("run-sheet mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R170 (0361): tasks given to staff + task reminders / late / office alerts by e-mail (staff_email_claim re-checks each
    // row: task still open, same person, studio not on a trial, event live). A database without 0361 has nothing to claim.
    const { data: srows, error: sErr } = on("staff_email") && mailOn && !overBudget() ? await admin.rpc("staff_email_claim", { p_limit: batch }) : NOCLAIM;
    if (sErr && !/PGRST202|42883/.test(String(sErr.code || ""))) log.error("staff e-mail claim skipped", errTag(sErr));
    for (const r of (Array.isArray(srows) ? srows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = staffEmailMessage(r, origin);
      const ident: Identity = await withReply("staff", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      // R186 (0369): escalation e-mails (task_escalation) carry their own reason line
      const sk = String(r?.kind ?? "");
      const extra: Extra = { footer: txFooter(sk === "office_alert" ? OFFICE_TX_REASON : sk === "task_escalation" ? ESCALATION_TX_REASON : STAFF_TX_REASON, { app: origin, address: postalAddress(env) }) };
      // R185: the designed HTML part (its own compliance footer, so the mailer adds the text footer only)
      const shtml = msg.text ? staffEmailHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;
      const res: Res = already("staff_email", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, shtml) : "skipped";
      const mErr = await mark("staff_email", id, res === "sent", "staff_email_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("staff e-mail mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R172 (0363): "your tasks changed" notices to staff - change lines collected per person per event (5 quiet minutes,
    // max 15), re-checked by staff_update_claim (studio may send, switch on, same person, event live or the cancel notice).
    // A database without 0363 has nothing to claim.
    const { data: urows, error: uErr } = on("staff_update") && mailOn && !overBudget() ? await admin.rpc("staff_update_claim", { p_limit: batch }) : NOCLAIM;
    if (uErr && !/PGRST202|42883/.test(String(uErr.code || ""))) log.error("staff update claim skipped", errTag(uErr));
    for (const r of (Array.isArray(urows) ? urows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = staffUpdateMessage(r, origin);
      const ident: Identity = await withReply("staffUpdate", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(STAFF_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const uhtml = msg.text ? staffUpdateHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;   // R185
      const res: Res = already("staff_update", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, uhtml) : "skipped";
      const mErr = await mark("staff_update", id, res === "sent", "staff_update_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("staff update mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R280 (0460): "your event is tomorrow" to the vendors and crew of an event (eve_reminders_tick queues them every hour from the
    // studio's hour the day before; OFF until the studio switches it on in Automations). eve_reminder_claim re-checks each row (event
    // still tomorrow and live, studio not on a trial / sample, vendor still confirmed, person still has open tasks) and builds the
    // facts + a fresh vendor link. E-mail lane only with a provider; WhatsApp only from the studio's own connected number (the
    // existing helm_event_reminder template). A database without 0460 has nothing to claim.
    for (const ch of ["email", "whatsapp"] as const) {
      if (ch === "email" && !mailOn) continue;   // R154g: rows wait untouched
      const { data: evrows, error: evErr } = !on("eve_" + ch) || overBudget() ? NOCLAIM : await admin.rpc("eve_reminder_claim", { p_limit: batch, p_channel: ch });
      if (evErr && !/PGRST202|42883/.test(String(evErr.code || ""))) log.error("eve reminder claim skipped", errTag(evErr));
      for (const r of (Array.isArray(evrows) ? evrows : [])) {
        if (overBudget()) break;   // R168
        const id = String(r?.id ?? ""), to = String(r?.to ?? ""), org = String(r?.org_id ?? "");
        if (!UUIDISH.test(id)) { counts.invalid++; continue; }
        let res: Res = "skipped", wamid: string | null = null, reason: string | null = null;
        if (already("eve_reminder", id)) res = "sent";   // R236: went out before, only the mark was missing
        else if (ch === "email") {
          const msg = eveEmail(r, origin);
          const ident: Identity = await withReply("eve", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
          const extra: Extra = { footer: txFooter(String(r?.audience ?? "") === "vendor" ? EVE_VENDOR_TX_REASON : EVE_CREW_TX_REASON, { app: origin, address: postalAddress(env) }) };
          res = msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, undefined, undefined, String(r?.audience ?? "") === "vendor" ? await ownOf("eve", id) : null) : "skipped";
          if (res === "skipped" && !msg.text) reason = "bad_fields";
        } else {
          const sender = await waSenderOf(org);
          const text = eveWhatsApp(r, origin);
          const content = text ? noticeContent("event_reminder", text) : null;
          if (!sender && await waHeld(org)) { res = "held"; reason = "whatsapp_needs_reconnect"; }   // R236 (MSG-01)
          else if (!sender) { res = "skipped"; reason = "whatsapp_not_connected"; }
          else if (!content || !PHONE.test(to)) { res = "skipped"; reason = "bad_fields"; }
          else {
            const stop = await waStopped(admin, to, org);
            if (stop) { res = stop; reason = stop === "skipped" ? "opted_out" : "stop_check"; }
            else {
              const w = await waPost(admin, sender, { to, ...content });
              if (w.ok) { res = "sent"; wamid = w.wamid; }
              else if (w.kind === "recipient" || w.kind === "template") { res = "skipped"; reason = w.kind; }
              else { res = w.kind === "token" || w.kind === "permission" ? "held" : "failed"; reason = w.kind; }
            }
          }
        }
        const eErr = await mark("eve_reminder", id, res === "sent", "eve_reminder_mark", { p_id: id, p_status: markStatus(res), p_wamid: wamid, p_reason: reason }, wamid);
        if (eErr) { log.error("eve reminder mark failed", errTag(eErr)); report.error(eErr); counts.failed++; continue; }
        counts[res]++;
      }
    }
    // R187 (0370): day-off requests to the office + the decision to the staff member (cantwork_email_claim re-checks each
    // row: still waiting / still decided, same person, studio not on a trial). A database without 0370 has nothing to claim.
    const { data: cwrows, error: cwErr } = on("cantwork") && mailOn && !overBudget() ? await admin.rpc("cantwork_email_claim", { p_limit: batch }) : NOCLAIM;
    if (cwErr && !/PGRST202|42883/.test(String(cwErr.code || ""))) log.error("day-off e-mail claim skipped", errTag(cwErr));
    for (const r of (Array.isArray(cwrows) ? cwrows : [])) {
      if (overBudget()) break;
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = cantworkMessage(r, origin);
      const ident: Identity = await withReply("cantwork", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(String(r?.kind ?? "") === "request" ? CANTWORK_OFFICE_REASON : CANTWORK_STAFF_REASON, { app: origin, address: postalAddress(env) }) };
      const chtml = msg.text ? cantworkHtml(r, origin, { address: postalAddress(env) }) || undefined : undefined;
      const res: Res = already("cantwork", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, chtml) : "skipped";
      const mErr = await mark("cantwork", id, res === "sent", "cantwork_email_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("day-off e-mail mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0269: instant replies to the public enquiry form (a database without 0269 has nothing to claim)
    const { data: eqrows, error: eqErr } = on("enquiry_reply") && mailOn && !overBudget() ? await admin.rpc("enquiry_reply_claim", { p_limit: batch }) : NOCLAIM;
    if (eqErr) log.error("enquiry reply claim skipped", errTag(eqErr));
    for (const r of (Array.isArray(eqrows) ? eqrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), to = String(r?.to ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const msg = enquiryReplyMessage(r);
      const ident: Identity = await withReply("enquiry", id, (r?.identity && typeof r.identity === "object") ? r.identity as Identity : {});
      const extra: Extra = { footer: txFooter(ENQUIRY_TX_REASON, { app: origin, address: postalAddress(env) }) };
      const res: Res = already("enquiry", id) ? "sent" : msg.text && EMAIL.test(to) ? await sendEmail(id, to, msg.subject, msg.text, String(r?.studio ?? ""), ident, extra, undefined, undefined, await ownOf("enquiry", id)) : "skipped";
      const mErr = await mark("enquiry", id, res === "sent", "enquiry_reply_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("enquiry reply mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // 0244: Helm's own notices - a plan request to sales@helm.events, "Ask my admin to upgrade" to the studio's
    // admins (recipients resolved by the claim, never from the row; a database without 0244 has nothing to claim)
    const { data: hrows, error: hErr } = on("helm_notice") && mailOn && !overBudget() ? await admin.rpc("helm_notice_outbox_claim", { p_limit: batch }) : NOCLAIM;
    if (hErr) log.error("notice claim skipped", errTag(hErr));
    for (const r of (Array.isArray(hrows) ? hrows : [])) {
      if (overBudget()) break;   // R168
      const id = String(r?.id ?? ""), kind = String(r?.kind ?? "");
      if (!UUIDISH.test(id)) { counts.invalid++; continue; }
      const data = (r?.data && typeof r.data === "object") ? r.data : {};
      const msg = helmNoticeEmail(kind, data, origin);
      const tos = (Array.isArray(r?.to) ? r.to : []).map((x: unknown) => String(x ?? "")).filter((x: string) => EMAIL.test(x)).slice(0, 20);
      let res: Res = "skipped";
      if (already("helm_notice", id)) res = "sent";   // R236: went out before, only the mark was missing
      else if (msg && tos.length) {
        // R284: plan activation also links to the person's e-mail preferences (must-send, no unsubscribe)
        const extra: Extra = { footer: txFooter((NOTICE_TX_REASON as Record<string, string>)[kind] || "you use Helm", { app: origin, address: postalAddress(env), prefs: kind === "plan_active" }) };
        // a sales request / a Contact sales enquiry / a suggestion (0271): replying goes straight to the person who asked
        const ident: Identity = (kind === "sales_request" || kind === "sales_enquiry" || kind === "suggestion") ? { reply_to: String(data.email ?? "") || null } : {};
        const outs: Res[] = [];
        for (let i = 0; i < tos.length; i++) {
          // R284 (0464): the inbox digest is optional (topic "activity", per person): Unsubscribe + one-click, opted out -> not sent
          let ex: Extra | null = extra;
          if (OPTIONAL_NOTICE_KINDS.has(kind)) {
            const u: any = await optOutAnswer(admin, null, tos[i], "activity");
            ex = marketingExtra(u, "Helm", (NOTICE_TX_REASON as Record<string, string>)[kind] || "you use Helm", origin);
            if (!ex) { await noteSkip(admin, "helm_notice", id, null, "activity", u && u.ok === true && u.opted_out === true ? "opted_out" : "no_link"); outs.push("skipped"); continue; }
          }
          outs.push(await sendEmail(id + "-" + i, tos[i], msg.subject, msg.text, "Helm", ident, ex, undefined, noticeQuotes(kind, data)));
        }
        res = outs.includes("sent") ? "sent" : outs.includes("failed") ? "failed" : "skipped";
      }
      const mErr = await mark("helm_notice", id, res === "sent", "helm_notice_outbox_mark", { p_id: id, p_status: markStatus(res) });
      if (mErr) { log.error("notice mark failed", errTag(mErr)); report.error(mErr); counts.failed++; continue; }
      counts[res]++;
    }
    // R119 (0327): welcome e-mails - only while the database switch is on; a database without 0327 -> nothing claimed.
    // R154g: HELM_WELCOME_EMAILS_ENABLED set to anything but "true" -> the lane is off (nothing claimed, rows stay queued).
    if (on("welcome") && mailOn && !overBudget() && welcomeLaneOn(Deno.env.get("HELM_WELCOME_EMAILS_ENABLED"))) try {   // R154g: no provider -> not claimed; R168: skip when over budget
      const w = await runWelcomeBatch(admin, batch, { env });
      if (w.error) log.error("welcome claim skipped", errTag(w.error));
      counts.sent += w.counts.sent; counts.skipped += w.counts.skipped; counts.failed += w.counts.failed; counts.invalid += w.counts.invalid;
    } catch (e) { log.error("welcome lane failed", errTag(e)); report.error(e); }
    log.info("run", counts);
    if (counts.failed > 0) report.fail("send_failed");   // failed sends (retried) or rows that could not be marked
    await beat(admin, mailOn ? "ok" : "no_provider", { ...counts, replayed: sentBefore.size, full_run: plan.full ? 1 : 0, lanes_due: plan.full ? 0 : plan.lanes.size });   // R236: HQ System health
    return json({ status: "ok", ...counts });
  } catch (e) {
    if (e instanceof BodyTooLarge) return json({ error: "payload too large" }, 413);
    log.error("comms-dispatch error", errTag(e));
    report.error(e);
    return json({ error: "internal error" }, 500);
  }
});
